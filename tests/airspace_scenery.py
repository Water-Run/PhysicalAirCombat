# SPDX-License-Identifier: GPL-3.0-or-later
"""Start real simulator frames around Heyuan and across the entire chart.

The optional county sample is the public OSM city area at the same date as
the packaged districts. No outline or live query is needed at runtime.
"""
import argparse
import json
import math
from pathlib import Path
import sys
from collections import Counter

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator
from civic_geometry import scales
from strait_pages import verify_source

SEATS=("河源市","源城区","东源县","龙川县","和平县","连平县","紫金县")
ANCHORS=("香港","深圳市","高雄市","臺北市","石垣市","衢州市","温州市","南昌市","赣州市",
         "萍乡市","福州市","三明市","厦门市","汕头市")
SAMPLE=10000.


def sample_heyuan(pbf):
    """Grid plus edge samples. Use the source outline before any clipping."""
    import osmium
    import numpy as np
    import shapely as sp
    verify_source(pbf)
    geometry=osmium.geom.GeoJSONFactory()
    select=osmium.filter.TagFilter(("name","河源市"),("name:zh","河源市"))
    stream=osmium.FileProcessor(str(pbf)).with_locations().with_areas(select)
    choices=[]
    for area in stream.with_filter(osmium.filter.TagFilter(("name","河源市"),("name:zh","河源市"))):
        if not area.is_area() or area.tags.get("boundary")!="administrative":continue
        p=sp.from_geojson(geometry.create_multipolygon(area))
        if not p.is_valid:p=sp.make_valid(p)
        choices.append(p)
    if not choices:raise ValueError("Missing municipal outline")
    source=max(choices,key=lambda p:p.area)
    config=json.loads((ROOT/"data/strait.json").read_text("utf8"))
    bounds=config.get("chart_bounds_deg",config["bounds_deg"])
    assert sp.box(bounds["west"],bounds["south"],bounds["east"],bounds["north"]).contains(source)
    print("Unclipped municipal bounds",source.bounds,flush=True)
    base=np.array([114.695448,23.746777])
    metric=np.array(scales(base[1]))
    region=sp.transform(source,lambda p:(p-base)*metric)
    x0,y0,x1,y1=region.bounds
    a=np.arange(math.floor(x0/SAMPLE),math.ceil(x1/SAMPLE)+1)*SAMPLE
    b=np.arange(math.floor(y0/SAMPLE),math.ceil(y1/SAMPLE)+1)*SAMPLE
    vertices=np.stack(np.meshgrid(a,b),axis=-1).reshape(-1,2)
    inside=vertices[sp.contains_xy(region,*vertices.T)]
    edges=[]
    for poly in sp.get_parts(region):
        if poly.geom_type!="Polygon":continue
        ring=poly.exterior
        for d in np.arange(0.,ring.length,SAMPLE):edges.append(ring.interpolate(d).coords[0])
        coords=np.asarray(ring.coords)
        for k in range(2):
            edges.extend([coords[coords[:,k].argmax()],coords[coords[:,k].argmin()]])
    points={tuple(np.round(q/metric+base,7)) for q in np.vstack((inside,edges))}
    print("Heyuan grid",len(inside),"grid + perimeter",len(points),"area km2",round(region.area/1.e6),flush=True)
    return [(float(y),float(x)) for x,y in sorted(points)]


def check(library,cache,out):
    names=json.loads((ROOT/"data/city/place-names.json").read_text("utf8"))
    centres={v[3]:(v[1],v[2]) for v in names if v[0]==0}
    points=[(k,*centres[k]) for k in SEATS+ANCHORS]
    grid=sample_heyuan(cache/"guangdong-261225.osm.pbf") if cache else []
    points.extend([("west",23.77,113.776),("coast",21.18,118.13),("north",28.961,121.167),
                   ("east",24.39,124.947),("island",26.157795,119.951976)])
    weather=[]
    count=Counter()
    worst=0.
    horizontal=0.
    least=1.e9
    with Simulator(library) as sim:
        def run(name,lat,lon,heading,preset):
            nonlocal worst,least,horizontal
            site=dict(latitude=lat,longitude=lon,heading=heading,height=1350.,speed=184.)
            config=dict(aircraft="F-15C",scenario=0,runway=0,airStart=site,seed=7319,
                        weatherSeed=7319,weather=preset,physicsHz=480,loadout=3,assist=False)
            p=sim.request("departure",config=config)
            assert p["allowed"],(name,p["minimumMSL"])
            f=sim.start(**config)
            q=f["own"]["position"]
            assert abs(lat-p["position"][0])+abs(lon-p["position"][1])<1.e-6
            # First-frame aircraft reference and centre of mass can differ
            # slightly. Use the same lateral bound as departure_grid.py.
            error=math.hypot((lat-q[0])*110790.,(lon-q[1])*100120.)
            horizontal=max(horizontal,error)
            assert error<3. and f["own"]["end"]==0,(name,q)
            delta=abs(q[2]-p["position"][2])
            worst=max(worst,delta)
            assert delta<.2,(name,delta)
            local=f["state"]["atmosphere"]
            assert all(math.isfinite(v)for v in local.values()) and 0.<=local["cover"]<=1.
            assert all(math.isfinite(v)for v in f["state"]["wind"])
            if preset<3:assert local["rain"]==0.
            if name!="grid":
                weather.append([name,q[0],q[1],preset,*[local[k]for k in ("base","top","cover","convection","rain")],q[2]])
            tail=sim.frame(steps=120)
            assert tail["tick"]>=120 and tail["own"]["end"]==0,(name,tail["tick"])
            last=tail["own"]["position"]
            assert math.hypot((q[0]-last[0])*110790.,(q[1]-last[1])*100120.)>24.,(name,q,last)
            assert tail["state"]["agl"]>1000.,(name,last)
            least=min(least,tail["state"]["agl"])
            count[preset]+=1
        for preset in range(6):
            for i,(name,lat,lon) in enumerate(points):
                heading={"west":90.,"east":270.,"north":180.,"coast":0.,"衢州市":180.}.get(name,float((37*i+128)%360))
                run(name,lat,lon,heading,preset)
            print("Weather",preset,len(points),"checked",flush=True)
        if out:out.write_text(json.dumps(weather,ensure_ascii=False,separators=(",",":")),"utf8")
        for k,(lat,lon) in enumerate(grid):
            run("grid",lat,lon,float((71*k)%360),k%6)
            if k%50==0:print(k,"of",len(grid),flush=True)
    print(sum(count.values()),"pilotable starts",dict(count),"max spawn delta m",round(worst,4),
          "max horizontal m",round(horizontal,4),"lowest frame AGL m",round(least,2))


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library",type=Path)
    parser.add_argument("--cache",type=Path)
    parser.add_argument("--weather-out",type=Path)
    args=parser.parse_args()
    check(args.library.resolve(),args.cache,args.weather_out)
