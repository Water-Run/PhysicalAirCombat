# SPDX-License-Identifier: GPL-3.0-or-later
"""Fit synthetic residential rows inside selected mapped development boundaries.

The source parcels and the resulting optional layout table are derived ODbL
geodata. Neither their floor counts nor the generated lot plans are surveys.
"""
from __future__ import annotations
import argparse
from collections import Counter
from functools import lru_cache
import json
from math import atan2, cos, degrees, floor, radians, sin
from pathlib import Path

import numpy as np
import shapely as sp
from shapely import affinity

from civic_geometry import CITY, scales, surface
from civic_clearance import Municipal, rectangles


@lru_cache(maxsize=4)
def municipality(key):
    return Municipal(CITY/key,{})


def parcels(row):
    parcel=sp.Polygon(row["outline"])
    if not parcel.is_valid:return []
    cell=municipality(row["area"])
    east,north=scales(row["lat"])
    sx,sz=cell.east/east,cell.north/north
    dx=(row["lon"]-cell.lon)*cell.east
    dz=(cell.lat-row["lat"])*cell.north
    forward=[sx,0,0,sz,dx,dz]
    area=affinity.affine_transform(parcel,forward)
    x0,z0,x1,z1=area.bounds
    blocks=cell.blocks
    reach=(blocks[:,3]+blocks[:,5])*.5+6.
    sample=blocks[(blocks[:,0]+reach>=x0)&(blocks[:,0]-reach<=x1)&
                  (blocks[:,1]+reach>=z0)&(blocks[:,1]-reach<=z1)]
    selected=sp.contains_xy(area,sample[:,0],sample[:,1])
    retain=sample[(sample[:,9]!=1) | ~selected]
    original=sample[selected & (sample[:,9]==1)]
    if len(original)<3:return []
    keep=rectangles(retain)
    nearby=[]
    for i in range(floor((x0-110.)/2000.),floor((x1+110.)/2000.)+1):
        for j in range(floor((z0-110.)/2000.),floor((z1+110.)/2000.)+1):
            index=cell.road_edges((i,j))
            if index:
                ids=index.query(area)
                nearby.extend(index.geometries[ids])
    avoid=sp.STRtree([*keep,*nearby])
    edge=np.diff(np.asarray(parcel.minimum_rotated_rectangle.exterior.coords),axis=0)[0]
    yaw=round((degrees(atan2(edge[1],edge[0]))+45.)%90.-45.,2)
    theta=radians(yaw)
    local=affinity.rotate(parcel,-yaw,origin=(0.,0.))
    lo,down,hi,up=local.bounds
    profile=row["profile"]
    old=profile=="walkup"
    spread=profile=="tower"
    base={"walkup":6,"county":12,"tower":24,"garden":16}[profile]
    # Vary whole rows first. Adjacent buildings share a development's
    # dimensions and palette. North rows can grow taller toward the back.
    scale=np.clip(float(np.mean(original[:,4]))/32.,.79,1.29)
    floors=base if old else int(round(min(30.,base*scale)))
    width=41.2 if old else 26.9 if spread else 33.8
    depth=11.2 if old else 15.5 if spread else 13.2
    gap=10. if old else 14.
    spacing=30. if old else 49. if spread else 43.
    target=max(3,min(round(parcel.area/(1500 if old else 2300)),round(len(original)*.86)))
    transform=[cos(theta)*sx,-sin(theta)*sx,sin(theta)*sz,cos(theta)*sz,dx,dz]
    best=[]
    sp.prepare(local)
    for shrink in (1.,.86,.712):
        w=width*shrink;d=depth*max(.84,shrink)
        nx=max(1,int((hi-lo-3.+gap)/(w+gap)))
        nz=max(1,int((up-down-5.)/spacing)+1)
        if nz>1 and (up-down-d-8.)/(nz-1)<spacing*.81:nz-=1
        for shift in (-.16,.0,.19):
            group=[]
            for m in range(nz):
                z=down+(m+.5)*(up-down)/nz
                for k in range(nx):
                    x=lo+(k+.5+shift*(1. if m%2 else -1.))*(hi-lo)/nx
                    if not old and nx>=3 and nz>=3 and abs(x)<.15*(hi-lo) and abs(z)<.13*(up-down):continue
                    shape=sp.box(x-w*.5-1.8,z-d*.5-2.,x+w*.5+1.8,z+d*.5+2.)
                    if not sp.contains(local,shape):continue
                    physical=affinity.affine_transform(shape,transform)
                    if len(avoid.query(physical,predicate="intersects")):continue
                    u,v=x*cos(theta)-z*sin(theta),x*sin(theta)+z*cos(theta)
                    terrain=surface(row["lat"]-v/north,row["lon"]+u/east)
                    if terrain<1.5:continue
                    levels=max(4,floors+((k+m*3+row["key"])%3)-1+(1 if m==0 and not old else 0))
                    group.append([round(u,2),round(v,2),round(w,2),round(d,2),yaw,levels])
            if len(group)>len(best):best=group
            if len(best)>=target:break
        if len(best)>=target or len(best)>=6:break
    return best


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out",type=Path,default=Path(__file__).with_name("estates.json"))
    parser.add_argument("--source",type=Path,default=Path(__file__).with_name("estates.json"))
    args=parser.parse_args()
    doc=json.loads(args.source.read_text("utf8"))
    lookup={}
    for row in sorted(doc["features"],key=lambda r:r["area"]):
        cells=parcels(row)
        if len(cells)<3:continue
        row["rows"]=cells
        lookup[row["key"]]=row
    doc["features"]=[lookup[r["key"]] for r in doc["features"] if r["key"] in lookup]
    print(len(doc["features"]),"estates",sum(len(r["rows"]) for r in doc["features"]),"building groups")
    print(Counter(r["area"] for r in doc["features"]))
    args.out.write_text(json.dumps(doc,ensure_ascii=False,separators=(",",":"))+"\n",encoding="utf8",newline="\n")


if __name__=="__main__":
    main()
