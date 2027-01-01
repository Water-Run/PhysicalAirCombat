# SPDX-License-Identifier: GPL-3.0-or-later
"""Extend the strait's municipal grid to the map edge, across province lines.

Keep earlier district names stable. At an overlapping border rebuild the
whole shared sector with both public extracts, deduplicating complete ways.
The transport pass owns the road mesh. This step writes building geometry,
land-use masks and the district registry for that pass. No network calls.
Inputs and derived geography © OpenStreetMap contributors, ODbL 1.0.
"""
from __future__ import annotations

import argparse
from collections import OrderedDict, defaultdict
import hashlib
import json
import math
from pathlib import Path
import shutil

import numpy as np
from rasterio.features import rasterize
import shapely as sp
from shapely.affinity import affine_transform

import city
import filter_estates
import metro_source
import municipal
import strait_municipal as original
from civic_geometry import scales
import strait_pages
from strait_pages import CITY, ROOT, verify_source
from map_edges import AREA, CHART, EXTRACTS, PROVINCES

WEST, SOUTH, EAST, NORTH = CHART

CACHE = ROOT/"local/cache"
STAGE = ROOT/"local/bake/outer"
OUT = STAGE/"districts"
ORIGINAL = ("fujian","taiwan")
NEIGHBOURS = tuple(k for k in PROVINCES if k not in ORIGINAL)
REGIONS = ORIGINAL+NEIGHBOURS
SUFFIXES = ("blocks","walls","sfc","json")


def extract_path(name):
    return CACHE/(name+"-261225.osm.pbf")


def public(name):
    return STAGE.parent/name/"public.jsonl"


def extract(names):
    for name in names:
        pbf=extract_path(name)
        verify_source(pbf)
        metro_source.extract(pbf,folder=public(name).parent,
            bounds=(strait_pages.WEST-.003,strait_pages.SOUTH-.003,strait_pages.EAST+.003,strait_pages.NORTH+.003),
            fuzhou=False)


def ground():
    """What the county bakes of the first map own. New sectors never overlap it."""
    return sp.Polygon() if AREA else original.coverage()


def sector(i,j):
    """Continue the existing 0.20 × 0.16 degree lattice.

    The northern row stops at 29° N. A regular-width last district
    would be anchored outside the map, silently losing its edge roads.
    """
    x,y=original.WEST+original.DX*i,original.SOUTH+original.DY*j
    lo=max(WEST,x)
    hi=min(EAST,x+original.DX)
    bottom=max(SOUTH,y)
    top=min(NORTH,y+original.DY)
    if hi<=lo or top<=bottom:
        raise ValueError("Out-of-map district")
    row=original.district(i,j)
    lon,lat=round(.5*(lo+hi),6),round(.5*(bottom+top),6)
    east,north=scales(lat)
    row.update(lon=lon,lat=lat,width=math.ceil((hi-lo)*east/8)*8,
               height=math.ceil((top-bottom)*north/8)*8)
    if j<0:row["key"]=row["key"][:-2]+f"{59-j:02}"
    return row,sp.box(*[round(k,8) for k in (lo,bottom,hi,top)])


def partition(names,west_only=False):
    STAGE.mkdir(exist_ok=True,parents=True)
    files=OrderedDict()
    owners=defaultdict(set)
    selected=set()
    covered=ground()
    sp.prepare(covered)
    targets={}
    # -1 is the clipped southern edge. The original row 0 starts at 21.1°.
    first=math.floor((WEST-original.WEST)/original.DX+1.e-8)
    last=original.NX
    if west_only:
        registered=json.loads((CITY/"districts.json").read_text("utf8"))
        columns=[math.floor((item["lon"]-original.WEST)/original.DX)
                 for item in registered if item["key"].startswith("st")]
        last=min([original.MIN_X,*columns])
    start_row=math.floor((SOUTH-original.SOUTH)/original.DY+1.e-8)
    end_row=math.ceil((NORTH-original.SOUTH)/original.DY-1.e-8)
    if AREA:
        # Whole sectors between the given edges, which follow the lattice.
        first=max(first,round((AREA[0]-original.WEST)/original.DX-.49))
        last=min(original.NX,round((AREA[2]-original.WEST)/original.DX))
        start_row=max(start_row,round((AREA[1]-original.SOUTH)/original.DY-.49))
        end_row=min(end_row,round((AREA[3]-original.SOUTH)/original.DY+.49))
    for i in range(first,last):
        for j in range(start_row,end_row):
            row,area=sector(i,j)
            if not covered.covers(area):targets[i,j]=row
    existing={r["key"]:r for r in json.loads((CITY/"districts.json").read_text("utf8"))}
    touched=set()
    for name in (*names,*ORIGINAL):
        base=name in ORIGINAL
        if base and not any(name in item for item in touched):continue
        with public(name).open("rb") as stream:
            for raw in stream:
                kind,points,*_=json.loads(raw)
                if not points:continue
                xs,ys=zip(*points)
                left=math.floor((min(xs)-original.WEST-.0004)/original.DX)
                right=math.floor((max(xs)-original.WEST+.0004)/original.DX)
                bottom=math.floor((min(ys)-original.SOUTH-.0004)/original.DY)
                top=math.floor((max(ys)-original.SOUTH+.0004)/original.DY)
                for i in range(max(first,left),min(original.NX,right+1)):
                    for j in range(max(start_row,bottom),min(end_row,top+1)):
                        if (i,j) not in targets:continue
                        key=targets[i,j]["key"]
                        if base and key not in selected:continue
                        if key not in files:
                            if len(files)>=48:files.popitem(last=False)[1].close()
                            files[key]=(STAGE/(key+".data")).open("ab" if key in owners else "wb")
                        files.move_to_end(key)
                        files[key].write(raw)
                        owners[key].add(extract_path(name).name)
                        if kind in ("roads","buildings","urban") and not base:
                            selected.add(key)
        if not base:
            # An existing sector is regenerated only if the new source
            # adds urban or road fabric to it. Re-include every old owner.
            for key in selected.intersection(existing):
                src=json.loads((CITY/(key+".json")).read_text("utf8"))["extract"]
                touched.update(src if isinstance(src,list) else [src])
        print(name,len(selected),"occupied sectors",flush=True)
    for handle in files.values():handle.close()
    index=[]
    for (i,j),item in sorted(targets.items()):
        key=item["key"]
        if key not in selected:continue
        index.append(dict(item,sources=sorted(owners[key]),i=i,j=j))
    original.write_json(STAGE/"targets.json",index)
    print(len(index),"staged,",len(selected.intersection(existing)),"within previous sectors")


def stage():
    return json.loads((STAGE/"targets.json").read_text("utf8"))


def bake(division=0,total=1):
    """The initial road mesh is intentionally deferred to road_network.

    Even an empty road district is retained if it owns part of a route.
    This also keeps construction of the chart independent of whether a
    forested district happens to contain a mapped building.
    """
    if not 0<=division<total:raise ValueError("Invalid shard")
    OUT.mkdir(parents=True,exist_ok=True)
    municipal.STAGE=STAGE
    city.OUTPUT=OUT
    covered=ground()
    sp.prepare(covered)
    rows=stage()
    for idx in range(division,len(rows),total):
        spec=rows[idx]
        i,j=spec["i"],spec["j"]
        item,nominal=sector(i,j)
        key=item["key"]
        raw=STAGE/(key+".data")
        names=spec["sources"]
        if len(names)>1:
            payload=raw.read_bytes()
            merged=b"".join(dict.fromkeys(payload.splitlines(keepends=True)))
            if merged!=payload:raw.write_bytes(merged)
        stamp=OUT/(key+".done")
        identity=hashlib.sha256(raw.read_bytes()+
            (ROOT/"data/airfields.json").read_bytes()+json.dumps(spec,sort_keys=True).encode()).hexdigest()
        if stamp.is_file() and json.loads(stamp.read_text("utf8"))["digest"]==identity:
            continue
        area=municipal.extent(item)
        reserved=area.intersection(covered).union(area.difference(nominal))
        city.set_region(item)
        city.OVERRIDDEN.clear()
        data=municipal.read_tile(key)
        masks=city.surface(data)
        if reserved.area:
            shape=affine_transform(reserved,[city.EAST,0.,0.,-city.NORTH,
                                           -city.LON*city.EAST,city.LAT*city.NORTH])
            blocked=rasterize([(shape,1)],out_shape=masks[-1].shape,
                              transform=city.TRANSFORM,dtype="uint8")[::-1]
            masks[4][blocked>0]=255
        xx,yy=np.meshgrid(np.arange(0,city.W,36),np.arange(0,city.H,36))
        core=float(np.mean((municipal.cover(xx,yy)&31)>=10))>.085
        scene=city.District()
        scene.rand=np.random.default_rng(350100+sum((k+1)*ord(ch) for k,ch in enumerate(key)))
        scene.measured(data,masks[4],masks[1])
        municipal.add_blocks(scene,data,masks,core)
        census={"model":filter_estates.MODEL}
        scene.boxes=filter_estates.refine(
            np.asarray(scene.boxes,dtype="<f4").reshape(-1,10),city.LON,city.LAT,city.EAST,city.NORTH,census)
        scene.stats["infill"]=int(np.count_nonzero(scene.boxes[:,9]==1))
        scene.write(census)
        path=OUT/(key+".json")
        report=json.loads(path.read_text("utf8"))
        report["extract"]=names[0] if len(names)==1 else names
        path.write_text(json.dumps(report,indent=2)+"\n","utf8",newline="\n")
        record=dict(item,boxes=len(scene.boxes),spans=0,buildings=int(scene.stats["buildings"]),
                    infill=int(scene.stats["infill"]))
        original.write_json(stamp,{"digest":identity,"region":record})
        print(f"{idx+1}/{len(rows)} {key} {record['buildings']} mapped {record['infill']} fitted",flush=True)
        del scene,masks,data


def registry():
    result={r["key"]:r for r in json.loads((CITY/"districts.json").read_text("utf8"))}
    for spec in stage():
        key=spec["key"]
        result[key]={k:spec[k] for k in ("key","lon","lat","width","height")}
    return list(result.values())


def install():
    """Stage for transport_bake. The final district registry is written
    once the block, contact, bridge and road indices have been rebuilt.
    """
    rows={r["key"]:r for r in registry()}
    for spec in stage():
        key=spec["key"]
        record=json.loads((OUT/(key+".done")).read_text("utf8"))["region"]
        if record["key"]!=key:raise ValueError("Invalid district")
        for ext in SUFFIXES:
            path=OUT/f"{key}.{ext}"
            if not 0<path.stat().st_size<100_000_000:raise ValueError(path.name)
            shutil.copyfile(path,CITY/path.name)
        rows[key]=record
    original.write_json(CITY/"districts.json",list(rows.values()))


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--extract",nargs="+",choices=EXTRACTS)
    cli.add_argument("--partition",nargs="*",choices=NEIGHBOURS)
    cli.add_argument("--bake",action="store_true")
    cli.add_argument("--west-only",action="store_true",help="Add western columns to the 115E regional bake")
    cli.add_argument("--shard",type=int,nargs=2,default=(0,1),metavar=("INDEX","COUNT"))
    cli.add_argument("--install",action="store_true")
    args=cli.parse_args()
    if args.extract:extract(args.extract)
    if args.partition is not None:partition(args.partition or NEIGHBOURS,args.west_only)
    if args.bake:bake(*args.shard)
    if args.install:install()
