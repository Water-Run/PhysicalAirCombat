# SPDX-License-Identifier: GPL-3.0-or-later
"""Cache municipal public scenery, preserving complete water polygons at tile edges."""
from pathlib import Path
from collections import defaultdict
import json
import math
import osmium
import shapely
from shapely.geometry import Polygon, mapping, box
from shapely.geometry import LineString
from shapely.ops import polygonize
import city

ROOT=city.ROOT
STAGE=ROOT/"local/bake/metro"
ZONE=3263977

def admin_area():
    # Geofabrik sometimes clips the maritime boundary. Resolve the missing
    # ways with the same OpenStreetMap relation and attribution.
    file=STAGE/"fuzhou-osm.json"
    if not file.exists():
        import urllib.request
        request=urllib.request.Request("https://api.openstreetmap.org/api/0.6/relation/3263977/full.json",
                                      headers={"User-Agent":"AirCombat-offline-civil-geometry/0.3"})
        with urllib.request.urlopen(request,timeout=45) as response:file.write_bytes(response.read())
    data=json.loads(file.read_text("utf8"))["elements"]
    pts={j["id"]:(j["lon"],j["lat"]) for j in data if j["type"]=="node"}
    ways={q["id"]:q for q in data if q["type"]=="way"}
    rel=next(z for z in data if z["type"]=="relation" and z["id"]==ZONE)
    def loops(role):
        lines=[LineString([pts[p] for p in ways[m["ref"]]["nodes"]])
              for m in rel["members"] if m["type"]=="way" and m["role"]==role]
        return shapely.union_all(list(polygonize(lines)))
    area=loops("outer").difference(loops("inner"))
    if area.is_empty or not area.contains(shapely.Point(119.31,26.04)):raise ValueError("Incomplete municipal boundary")
    return area

def points(seq):
    return [(round(p.lon,7),round(p.lat,7)) for p in seq if p.location.valid()]

def extract(source=city.SOURCE, *, folder=STAGE, bounds=(117.9,24.7,120.9,27.2), fuzhou=True):
    west,south,east,north=bounds
    folder.mkdir(exist_ok=True,parents=True)
    factory=osmium.geom.GeoJSONFactory()
    municipal=None
    boundary=[]
    count=defaultdict(int)
    def close(seq):
        return seq and west<seq[0][0]<east and south<seq[0][1]<north
    with (folder/"public.jsonl").open("w",encoding="utf8") as stream:
        def remember(kind,pts,*rest):
            count[kind]+=1
            stream.write(json.dumps([kind,pts,*rest],separators=(",",":"))+"\n")
        for obj in osmium.FileProcessor(str(source)).with_locations().with_areas():
            tags=obj.tags
            if obj.is_area():
                if fuzhou and not obj.from_way() and obj.orig_id()==ZONE:
                    municipal=shapely.make_valid(shapely.from_geojson(factory.create_multipolygon(obj)))
                    print("Boundary",obj.orig_id(),municipal.bounds,flush=True)
                kind=None
                house=tags.get("building")
                use=tags.get("landuse")
                if house in city.EXCLUDE or tags.get("military") or use=="military" or tags.get("aeroway"):
                    kind="restricted"
                elif house and house not in ("no","roof","ruins","construction"):
                    kind="buildings"
                elif tags.get("natural")=="water" or tags.get("waterway")=="riverbank" or use in ("reservoir","basin"):
                    kind="water"
                elif tags.get("leisure") in ("park","pitch","golf_course","garden","stadium","track","nature_reserve") or use in ("forest","cemetery","grass"):
                    kind="parks"
                elif use in ("residential","commercial","retail","industrial"):kind="urban"
                if not kind:continue
                for outer in obj.outer_rings():
                    p=points(outer)
                    if len(p)<4 or not (close(p) or (kind=="water" and any(close([k]) for k in p))):continue
                    holes=[q for h in obj.inner_rings(outer) if len(q:=points(h))>=4]
                    if kind=="buildings":remember(kind,p,holes,house,city.number(tags.get("height")),city.number(tags.get("building:levels")))
                    elif kind=="restricted":remember(kind,p,holes)
                    else:remember(kind,p,holes,use)
            elif obj.is_way():
                if tags.get("tunnel") in ("yes","building_passage","culvert") or tags.get("access")=="private":continue
                road=tags.get("highway")
                flow=tags.get("waterway")
                if road not in city.ROAD and flow not in ("river","canal","stream"):continue
                p=points(obj.nodes)
                if len(p)<2 or not (close(p) or close(p[-1:])):continue
                width=city.number(tags.get("width"))
                if road in city.ROAD:
                    w=width or (city.number(tags.get("lanes"))*3.4) or city.ROAD[road]
                    bridge=tags.get("bridge","no")!="no" or city.number(tags.get("layer"))>0
                    remember("roads",p,round(min(32.,max(w,2.8)),1),int(bridge),road)
                else:
                    width=width or {"river":14.,"canal":8.,"stream":3.}[flow]
                    remember("line_water",p,min(width,300.))
    print("Extracted",dict(count),flush=True)
    if not fuzhou:return
    if municipal is None:municipal=admin_area()
    (folder/"boundary.geojson").write_text(shapely.to_geojson(municipal),encoding="utf8")
if __name__=="__main__":extract()
