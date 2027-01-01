# SPDX-License-Identifier: GPL-3.0-or-later
"""Fit public halls and open running tracks to surveyed plan geometry.
The output is ODbL geodata. No reference photography is embedded.
"""
from collections import Counter
import json
from math import atan2,cos,sin,degrees,radians
from functools import lru_cache
import civic_geometry
import numpy as np
import shapely as sp
from shapely.affinity import affine_transform
from grounds import catalogue,ROOT,CITY
from civic_geometry import scales,surface
from housing import rail_index
from map_edges import AREA,contains,owned

GROUPS={
    "train_station":"rail","station":"rail","bus_station":"bus","ferry_terminal":"port",
    "university":"education","college":"education","school":"education","hospital":"medical",
    "library":"library","theatre":"arts","arts_centre":"arts","exhibition_centre":"expo",
    "museum":"museum","sports_hall":"hall","stadium":"hall","office":"tower","track":"oval"}
HIGHEST={"tower":120,"rail":110,"bus":22,"port":14,"oval":170,"arts":54,"museum":52,
         "medical":122,"education":148,"expo":19,"hall":72,"library":76}
FLOORS={"tower":19,"rail":3,"bus":2,"port":2,"arts":4,"museum":4,"medical":7,"education":5,
        "expo":3,"hall":3,"library":5}
EXCLUDE=("福州站","福州火车南站","长乐国际机场","厦门站","厦门北","厦门大学","厦门国际会议",
         "厦门高崎","海峡文化艺术","福建省图书馆","海峡奥体","三坊七巷","福州南站","海峡国际会展",
         "厦门奥林匹克","台北101","臺北101")
def scalar(t,k):
    try:return float(str(t.get(k,0)).strip().replace("公尺","").removesuffix("m").split(";")[0])
    except ValueError:return 0.


def plan(item):
    kind,ident,name,x,y,area,tags,body=item
    section=GROUPS.get(kind)
    if not section or any(s in name for s in EXCLUDE):return
    if abs((x-119.29160)*100100)<840. and abs((y-26.08559)*110790)<765.:return
    if section!="oval" and (not tags.get("building") or not name):return
    if section=="oval" and tags.get("sport") not in ("athletics","running","multi",None):return
    if area<800 or area>43500:return
    if section=="tower" and scalar(tags,"height")<34 and scalar(tags,"building:levels")<10:return
    if section=="education" and area<1560:return
    if section=="medical" and area<1200:return
    if section in ("arts","museum","library") and area<950:return
    if section=="hall" and ("运动场" in name or "運動場" in name or "棒球" in name):return
    e,n=scales(y)
    obj=sp.from_geojson(body)
    contours=[g for g in sp.get_parts(obj) if g.geom_type=="Polygon"]
    if not contours:return
    base=affine_transform(max(contours,key=lambda p:p.area),[e,0.,0.,-n,-x*e,y*n])
    box=base.minimum_rotated_rectangle
    if box.geom_type!="Polygon":return
    u,v=box.centroid.x,box.centroid.y
    a,b,c=np.array(box.exterior.coords)[:3]
    side=b-a; w,d=np.linalg.norm(side),np.linalg.norm(c-b)
    if w<d:w,d,side=d,w,c-b
    rot=atan2(side[1],side[0])
    angle=(degrees(rot)+90.)%180.-90.
    ratio=base.area/box.area
    if section=="oval":
        if w<96 or w>212 or d<53 or d>117 or w/d>2.9 or w/d<1.46:return
        if sp.Polygon(base.exterior).area/box.area<.77:return
    elif d<13. or w>274. or w/d>6.1 or ratio<.721:return
    if section=="hall" and max(w,d)>152:return
    x+=u/e;y-=v/n
    extent=sp.Polygon(np.array(box.exterior.coords)*[1/e,-1/n]+[x-u/e,y+v/n])
    if not all(contains(u,v) for u,v in extent.exterior.coords):return
    z=surface(y,x)
    if z<.7:return
    heights=[surface(t,s) for s,t in list(extent.exterior.coords)[:4]]
    if min(heights)<.35 or max(heights)-min(heights)>(9. if section=="oval" else 13.):return
    height=scalar(tags,"height")
    floors=scalar(tags,"building:levels")
    source="height" if height>2 else "levels" if floors>0 else "estimate"
    if height<=2:
        height=0. if section=="oval" else (floors or FLOORS[section])*(4.8 if section in ("hall","arts","expo","rail") else 3.52)+.9
    if section!="oval" and (height<4 or height>322):return
    if section=="tower" and height/d>11:return
    # Rectangular massing retains a setback inside an irregular footprint.
    if section!="oval":
        scale=min(.998,(ratio+.01)**.5)
        w*=scale;d*=scale
    return dict(group=section,id=ident,name=name,lat=round(y,7),lon=round(x,7),
                w=round(w,2),d=round(d,2),angle=round(angle,2),
                height=round(height,2),evidence=source,low=round(min(heights)-z,2),
                high=round(max(heights)-z,2)),extent


def main():
    from map_edges import PROVINCES
    target=CITY/"civic-plans.json"
    civic_geometry.tile=lru_cache(maxsize=96)(civic_geometry.tile.__wrapped__)
    candidates=[]
    blocked=[sp.box(site["lon"]-.0008,site["lat"]-.0008,site["lon"]+.0008,site["lat"]+.0008)
             for site in json.loads((ROOT/"data/airfields.json").read_text("utf8"))]
    for runway in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
        x,y=runway["lon"],runway["lat"]
        a=radians(runway["heading"]);e,n=scales(y)
        line=sp.LineString([(x+sin(a)*m/e,y+cos(a)*m/n)for m in (-2500,runway["length"]+2500)])
        blocked.append(line.buffer(.0048))
    # Preserve the existing Fujian and Taiwan pass. Give neighbouring
    # cells a separate allowance, so a high concentration of stations
    # in one new city cannot remove facilities elsewhere in the strait.
    seen=set()
    kept=[]
    batches=(PROVINCES[:2],PROVINCES[2:])
    if AREA:
        # Sites outside the new sectors stay as they are. The new ones have
        # an allowance of their own, for the same reason.
        kept=[s for s in json.loads(target.read_text("utf8")) if not owned(s["lon"],s["lat"])]
        batches=(PROVINCES,)
    for batch,regions in enumerate(batches):
        for item in catalogue(regions):
            if item[1] in seen or not owned(item[3],item[4]):continue
            seen.add(item[1])
            fit=plan(item)
            if fit is not None:candidates.append((batch,*fit))
    print(len(candidates),"candidate footprints",flush=True)
    route=rail_index()
    limits=sp.STRtree(blocked)
    cells=Counter()
    totals=Counter()
    selected=[]
    counts=Counter()
    bins={}
    for batch,site,shape in sorted(candidates,key=lambda r:(r[0],-r[1]["w"]*r[1]["d"])):
        x,y=site["lon"],site["lat"]
        kind=site["group"]
        if counts[batch,kind]>=HIGHEST[kind]:continue
        key=kind, int(x*8),int(y*8)
        if cells[key]>=3:continue
        if len(limits.query(shape,predicate="intersects")):continue
        poly=affine_transform(shape,[100120.,0.,0.,-110790.,-119.*100120.,26.*110790.])
        if len(route.query(poly,predicate="dwithin",distance=4.)):continue
        # A candidate is at most 274 m long. A 1/50-degree local
        # neighbourhood is sufficient for every potential overlap.
        i,j=int(50*x),int(50*y)
        near=[a for u in range(i-1,i+2) for v in range(j-1,j+2) for a in bins.get((u,v),())]
        if any(a.intersects(shape) for a in near):continue
        cells[key]+=1
        totals[kind]+=1
        counts[batch,kind]+=1
        bins.setdefault((i,j),[]).append(shape)
        selected.append(site)
    data=sorted(kept+selected,key=lambda r:(r["group"],r["id"]))
    print(len(data),totals,Counter(s["evidence"] for s in data),flush=True)
    target.write_text(json.dumps(data,ensure_ascii=False,separators=(",",":")).replace("},{","},\n{")+"\n",
                      encoding="utf8",newline="\n")

if __name__=="__main__":
    main()
