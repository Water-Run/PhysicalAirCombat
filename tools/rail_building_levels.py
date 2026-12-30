# SPDX-License-Identifier: GPL-3.0-or-later
"""Find above-ground proxy boxes attached to passenger stations with no floors above ground.

Use the same public OpenStreetMap extract and oriented envelope as the
municipal cook. No inferred opening or hidden geometry is added. The
screening requires an explicit underground location or zero above-ground
levels on a public transport station. Conflicting height data is retained.
"""
from collections import Counter
import argparse
import json
import math
from pathlib import Path
import struct

import numpy as np

from map_edges import SOURCES,contains
from strait_pages import CITY,verify_source,ROOT

OUTPUT=ROOT/"tools/below_grade_stations.json"


def below(tags):
    import city
    building=tags.get("building","")
    if not building or building in city.EXCLUDE or building in ("no","roof","ruins","construction"):return False
    if tags.get("access") in ("private","no") or tags.get("military") or tags.get("landuse")=="military":return False
    railway=tags.get("railway") in ("station","halt","subway_entrance","platform")
    is_station=building in ("train_station","transportation","station") or railway or tags.get("public_transport")=="station"
    if not is_station:return False
    if city.number(tags.get("height"))>0. or city.number(tags.get("building:levels"))>0.:return False
    buried=tags.get("location")=="underground" or tags.get("tunnel")=="yes"
    zero=tags.get("building:levels") in ("0","0.0")
    if not zero and not buried:return False
    if not buried and tags.get("location") in ("overground","outdoor","surface","rooftop"):return False
    return True


def survey():
    import city
    import osmium
    regions=json.loads((CITY/"districts.json").read_text("utf8"))
    cache={}
    for source in SOURCES:
        verify_source(source)
        chain=osmium.FileProcessor(str(source)).with_locations().with_areas(osmium.filter.KeyFilter("building"))
        for entity in chain.with_filter(osmium.filter.KeyFilter("building")):
            if not entity.is_area():continue
            tags=entity.tags
            if not below(tags):continue
            ref=("w" if entity.from_way() else "r")+str(entity.orig_id())
            for ring in entity.outer_rings():
                if not all(p.location.valid() for p in ring):continue
                points=[(p.lon,p.lat) for p in ring]
                if len(points)<4:continue
                x,y=points[0]
                if not contains(x,y):continue
                for district in regions:
                    if abs(district["lon"]-x)*96500.>district["width"]*.5+490.:continue
                    if abs(district["lat"]-y)*110000.>district["height"]*.5+490.:continue
                    key=district["key"]
                    if key not in cache:
                        with (CITY/(key+".blocks")).open("rb") as file:
                            mark,n,lon,lat,east,north=struct.unpack("<4sI4d",file.read(40))
                            if mark!=b"BL01":raise ValueError("No block archive")
                            boxes=np.memmap(CITY/(key+".blocks"),'<f4','r',offset=40,shape=(n,10))
                            cache[key]=(boxes,lon,lat,east,north)
                    boxes,lon,lat,east,north=cache[key]
                    outline=[(round((xx-lon)*east,2),round((lat-yy)*north,2))for xx,yy in points]
                    for poly in city.pieces(city.polygon(outline,[])):
                        box=city.rectangle(poly.simplify(.37,preserve_topology=True))
                        if not box:continue
                        q,z,w,d,_=box
                        match=(np.abs(boxes[:,0]-q)<.12)&(np.abs(boxes[:,1]-z)<.12)&(boxes[:,9]==0.)
                        match&=(np.abs(boxes[:,3]-w)<.12)&(np.abs(boxes[:,5]-d)<.12)
                        hits=np.flatnonzero(match)
                        if len(hits)!=1:continue
                        idx=int(hits[0])
                        record=dict(zone=key,index=idx,seed=float(boxes[idx,8]),osm=ref,
                                    reason="underground" if tags.get("location")=="underground" or tags.get("tunnel")=="yes" else "zero_storeys")
                        yield record
        print(source.name,"checked",flush=True)


def hidden(data=CITY):
    """Share the exact footprint exclusion with rendering and contacts.

    A separately calibrated clearance roof over a track takes precedence.
    Preserve the visible entrances and explicitly elevated structures.
    """
    rows=json.loads(OUTPUT.read_text("utf8"))["excluded"]
    covers=json.loads((data/"rail-clearance.json").read_text("utf8"))
    result={}
    key=None
    for record in rows:
        if key!=record["zone"]:
            key=record["zone"]
            blocks=np.memmap(data/(key+".blocks"),dtype="<f4",offset=40,mode="r").reshape(-1,10)
        index=record["index"]
        if not 0<=index<len(blocks) or blocks[index,9]!=0 or float(blocks[index,8])!=record["seed"]:
            raise ValueError("Stale subway footprint in "+key)
        if any(cover[0]==index for cover in covers.get(key,{}).get("covers",[])):continue
        result.setdefault(key,{})[index]=record["osm"]
    return result


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check",action="store_true")
    args=cli.parse_args()
    all_rows={(item["zone"],item["index"]):item for item in survey()}
    rows=[all_rows[k] for k in sorted(all_rows)]
    doc='{\n "credit": "© OpenStreetMap contributors · ODbL 1.0",\n "excluded": [\n'
    doc+=',\n'.join('  '+json.dumps(r,separators=(',',':'))for r in rows)+'\n ]\n}\n'
    print(len(rows),Counter(r["reason"]for r in rows))
    if args.check:
        if OUTPUT.read_text("utf8")!=doc:raise ValueError("Stale station references")
    else:OUTPUT.write_text(doc,"utf8",newline="\n")


if __name__=="__main__":main()
