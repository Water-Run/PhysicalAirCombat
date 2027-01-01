# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare both actual WL01 edges against every continuous cross-district way.

The optional local section spool is the reference, not the draw list. An
absent triangle on one side of the seam cannot pass as a correct projection.
"""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import struct
import zlib

import numpy as np
import street_pages

import outer_municipal as towns
from road_furniture import Reservations
from road_network import ELEVATED, FORMAT, START, SPOOLS
from road_surface import heights
from strait_pages import CITY
from transport_source import BUS, STAGE, SX, SZ


def boundaries(records):
    targets=defaultdict(list)
    def signature(row,idx):
        return (*row["xy"][2*idx:2*idx+2],*row["normal"][2*idx:2*idx+2],
                row["arc"][idx],row["width"],int(row["code"])&511)
    def jumps(rows):
        return (np.any(rows["xy"][1:,:2]!=rows["xy"][:-1,2:],axis=1) |
                (rows["arc"][1:,0]!=rows["arc"][:-1,1]))
    for record in records:
        key=record["key"]
        rows=np.fromfile(SPOOLS/(key+".bin"),FORMAT)
        if not len(rows):continue
        start=(rows["code"]&START)!=0
        broken=np.r_[True,jumps(rows)]
        for row in rows[broken & ~start]:
            targets[signature(row,0)].append((key,row.copy()))
    pairs=[]
    for record in records:
        key=record["key"]
        rows=np.fromfile(SPOOLS/(key+".bin"),FORMAT)
        if not len(rows):continue
        jump=np.r_[jumps(rows),True]
        for row in rows[jump]:
            position=signature(row,1)
            candidates=targets.get(position)
            if not candidates:continue
            other,outgoing=candidates[-1]
            if other==key:continue
            if row["width"]!=outgoing["width"] or (row["code"]&511)!=(outgoing["code"]&511):
                continue
            if not np.array_equal(row["normal"][2:],outgoing["normal"][:2]):continue
            if row["height"][1]!=outgoing["height"][0]:
                raise ValueError(f"Different approach elevation at {key}/{other}")
            pairs.append((key,row.copy(),other,outgoing))
            candidates.pop()
            if not candidates:del targets[position]
    if targets:raise ValueError(f"No matching owner for {len(targets)} cross-district segments")
    return pairs


def checks(records):
    pairs=boundaries(records)
    if not pairs:raise ValueError("No cross-district joins")
    seams=json.loads((STAGE/"seams.json").read_text("utf8"))
    if len(pairs)!=seams["bridge_seams"]+seams["flat_seams"]:
        raise ValueError(f"Recovered {len(pairs)} of {seams} transitions")
    xy=np.asarray([row["xy"] for a,b,c,d in pairs for row in (b,d)])
    active=Reservations([towns.public(name) for name in towns.REGIONS]).available(xy).reshape(-1,2)
    grade=heights(xy[::2,2:])
    pending=defaultdict(list)
    report=Counter()
    for i,(old,row,new,forward) in enumerate(pairs):
        if not active[i].all():
            report["excluded"]+=1
            continue
        flags=row["code"]
        report["bridges" if flags&ELEVATED else "roads"]+=1
        if flags&3==BUS:report["busways"]+=1
        x,z=row["xy"][2:]
        nx,nz=row["normal"][2:].astype(float)*float(row["width"])*.5
        height=row["height"][1] if flags&ELEVATED else grade[i]
        expected=np.array([[x-nx,height,z-nz],[x+nx,height,z+nz]])
        pending[old].append((i,row,expected,False))
        pending[new].append((i,forward,expected,True))
    return pending,report


def verify(folder):
    records=json.loads((folder/"districts.json").read_text("utf8"))
    pending,totals=checks(records)
    actual={}
    errors=[]
    for key,requests in pending.items():
        with (folder/(key+".blocks")).open("rb") as src:
            _,_,lon,lat,east,north=struct.unpack("<4sI4d",src.read(40))
        offset=np.array([(lon-119.)*SX,0.,(26.-lat)*SZ])
        scale=np.array([east/SX,1.,north/SZ])
        keys=defaultdict(list)
        for i,row,expected,at_start in requests:
            mid=row["xy"].reshape(2,2).mean(axis=0)
            centre=((mid-offset[::2])*scale[::2]).astype(np.float64)
            page=tuple(np.floor(centre/2000.).astype(int))
            keys[page].append((i,expected,at_start))
        with street_pages.open_pages(folder/(key+".roads")) as src:
            mark,count=struct.unpack("<4sI",src.read(8))
            if mark!=b"WL01":raise ValueError(key)
            for _ in range(count):
                x,z,n,_,_,size=struct.unpack("<iiIIII",src.read(24))
                query=keys.pop((x,z),None)
                if not query:
                    src.seek(size,1)
                    continue
                data=zlib.decompress(src.read(size))
                style=np.frombuffer(data,"<f4",n*2,n*32).reshape(-1,4,2)[:,0,0]
                xyz=np.frombuffer(data,"<f4",n*3).reshape(-1,4,3)[style>0]
                for i,goal,at_start in query:
                    edges=xyz[:,0:2] if at_start else xyz[:,3:1:-1]
                    err=np.max(np.abs(edges-(goal-offset)*scale),axis=(1,2))
                    k=int(np.argmin(err))
                    if err[k]>.006:raise ValueError(f"Missing endpoint in {key} join {i} ({err[k]} m)")
                    observed=edges[k]/scale+offset
                    if i in actual:
                        errors.append(float(np.linalg.norm(observed-actual.pop(i),axis=1).max()))
                    else:actual[i]=observed
            if keys:raise ValueError(f"Missing road pages in {key}")
    if actual or len(errors)!=totals["bridges"]+totals["roads"]:
        raise ValueError("Unpaired road edges")
    worst=max(errors)
    if worst>.006:raise ValueError(f"Cross-district gap {worst} m")
    print(dict(totals),"worst separation",round(worst*1000.,4),"mm",flush=True)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--city",type=Path,default=CITY)
    args=cli.parse_args()
    verify(args.city)
