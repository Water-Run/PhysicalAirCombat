# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify every registered scenery sector, optionally checking each zlib stream.

Counts describe the cooked source inventory, before visual exclusions and
the additional authored landmarks and grouped residences. A mapped outline
does not imply that a building height was surveyed. The digest covers the
seven named assets in each sector, never unpublished cache files.
"""
import argparse
import csv
import hashlib
import io
import json
import re
import struct
import zlib
from collections import Counter
from pathlib import Path

import numpy as np
import street_pages

SUFFIXES=("blocks","walls","roads","cells","sfc","spans","json")
CITY=Path(__file__).resolve().parents[1]/"data/city"


def read(path):
    return json.loads(path.read_text("utf8"))


def meshes(data,deep):
    f=io.BytesIO(street_pages.classic(data))
    tag,count=struct.unpack("<4sI",f.read(8))
    if tag!=b"WL01":raise ValueError("Expected WL01 mesh pages")
    for _ in range(count):
        _,_,nv,ni,raw,size=struct.unpack("<ii4I",f.read(24))
        body=f.read(size)
        if raw!=nv*40+ni*4 or len(body)!=size or ni%3:raise ValueError("Malformed mesh page")
        if deep and len(zlib.decompress(body))!=raw:raise ValueError("Incomplete mesh")
    if f.read(1):raise ValueError("Unexpected bytes following page table")
    return count


def verify(city,r,hashes,deep,masks,neighbourhoods):
    key=r["key"]
    if not re.fullmatch(r"[a-z]+[0-9]*",key):raise ValueError("Invalid district code")
    files={}
    size=0
    for ext in SUFFIXES:
        name=key+"."+ext
        blob=(city/name).read_bytes()
        hashes[name]=hashlib.sha256(blob).hexdigest()
        files[ext]=blob
        size+=len(blob)
    info=json.loads(files["json"])
    if max(abs(a-b) for a,b in zip(info["origin"],[r["lat"],r["lon"]]))>1.e-7:
        raise ValueError("District origin drift "+key)
    b=files["blocks"]
    tag,n,lon,lat,east,north=struct.unpack_from("<4sI4d",b)
    if tag!=b"BL01" or n!=r["boxes"] or len(b)!=40+n*40:
        raise ValueError("Block count "+key)
    if abs(lon-r["lon"])+abs(lat-r["lat"])>1.e-7 or not min(east,north)>80_000.:
        raise ValueError("Block projection "+key)
    tag,s=struct.unpack_from("<4sI",files["spans"])
    if tag!=b"SP01" or s!=r["spans"] or len(files["spans"])!=8+s*100:
        raise ValueError("Bridge count "+key)
    tag,edge,cells=struct.unpack_from("<4sII",files["cells"])
    if tag!=b"CX01" or edge!=1600 or len(files["cells"])!=12+28*cells:
        raise ValueError("Cell index "+key)
    tag,w,h=struct.unpack_from("<4sII",files["sfc"])
    if tag!=b"SF01" or (w*info["cell_m"],h*info["cell_m"])!=(r["width"],r["height"]):
        raise ValueError("Ground dimensions "+key)
    if deep and len(zlib.decompress(files["sfc"][12:]))!=2*w*h:
        raise ValueError("Ground channels "+key)
    streets=meshes(files["roads"],deep)
    walls=meshes(files["walls"],deep)
    sources=info["extract"]
    sources=sources if isinstance(sources,list) else [sources]
    values=info["stats"]
    # Count ordinary facades that can show the parallax window material.
    # A permit for close rendering is not a promise of a room behind each
    # window. Group replacement counts are given separately, before LOD.
    blocks=np.frombuffer(b,offset=40,dtype="<f4").reshape(-1,10)
    allowed=np.ones(n,dtype=bool)
    for table in masks:
        if key not in table:continue
        if table[key]["count"]!=n:raise ValueError("Stale clearance mask "+key)
        skip=np.array(table[key]["skip"],dtype=int)
        if (skip<0).any() or (skip>=n).any():raise ValueError("Mask index "+key)
        allowed[skip]=False
    mapped=allowed&(blocks[:,9]==0.)
    infill=allowed&(blocks[:,9]==1.)&(blocks[:,7]<1.5)
    estates=neighbourhoods.get(key,[])
    return dict(key=key,latitude=r["lat"],longitude=r["lon"],
                width_m=r["width"],height_m=r["height"],sources="+".join(sources),
                mapped=r["buildings"],estimated=r["infill"],blocks=n,bridges=s,
                mapped_window_sites=int(mapped.sum()),infill_window_candidates=int(infill.sum()),
                estate_groups=len(estates),retired_infill=sum(v[2] for v in estates),
                estate_roofs=sum(v[3] for v in estates),
                road_m=round(values.get("road_m",0.),2),bridge_m=round(values.get("bridge_m",0.),2),
                wall_pages=walls,road_pages=streets,cells=cells,bytes=size)


def audit(city,report=None,digests=None,deep=False):
    registry=read(city/"districts.json")
    if len({r["key"] for r in registry})!=len(registry):raise ValueError("Duplicate district")
    sources={row.split()[1] for row in (city/"source.sha256").read_text("ascii").splitlines()}
    masks=[read(city/"landmarks.json")["zones"],read(city/"rail-clearance.json")]
    neighbourhoods=read(city/"neighbourhoods.json")["records"]
    hashes={}
    records=[]
    total=Counter()
    for i,r in enumerate(sorted(registry,key=lambda r:r["key"])):
        entry=verify(city,r,hashes,deep,masks,neighbourhoods)
        if not set(entry["sources"].split("+"))<=sources:
            raise ValueError("Unrecorded public extract "+r["key"])
        records.append(entry)
        total.update({k:entry[k] for k in ("mapped","estimated","blocks","bridges","wall_pages","road_pages","cells","bytes")})
        if (i+1)%100==0:print(i+1,"sectors checked",flush=True)
    if report:
        with report.open("w",encoding="utf8",newline="") as out:
            writer=csv.DictWriter(out,fieldnames=list(records[0]),lineterminator="\n")
            writer.writeheader()
            writer.writerows(records)
    if digests:
        with digests.open("w",encoding="ascii",newline="\n") as out:
            for name,digest in sorted(hashes.items()):out.write(f"{digest}  {name}\n")
    print(len(records),"districts",len(hashes),"files",dict(total))


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--city",type=Path,default=CITY)
    cli.add_argument("--report",type=Path)
    cli.add_argument("--digests",type=Path)
    cli.add_argument("--deep",action="store_true")
    args=cli.parse_args()
    audit(args.city,args.report,args.digests,args.deep)
