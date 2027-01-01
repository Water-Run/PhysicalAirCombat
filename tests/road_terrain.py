# SPDX-License-Identifier: GPL-3.0-or-later
"""Trace the installed WL01 roads against the ACD1 terrain using a native probe.

The temporary file contains positions and elevations derived from the local
OSM/terrain archives. It is never part of a release, test log or Git commit.
"""
import argparse
from pathlib import Path
import json
import struct
import sys
import zlib

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from civic_geometry import tile
import street_pages
from strait_pages import WEST, SOUTH, WIDTH, HEIGHT


def series(city,key):
    with street_pages.open_pages(city/(key+".roads")) as f:
        tag,n=struct.unpack("<4sI",f.read(8))
        if tag!=b"WL01":raise ValueError(key)
        for _ in range(n):
            x,z,nv,ni,size,length=struct.unpack("<iiIIII",f.read(24))
            buf=zlib.decompress(f.read(length))
            if nv%4 or len(buf)!=size or nv*40+ni*4!=size:raise ValueError(key)
            v=np.frombuffer(buf,"<f4",nv*3).reshape(-1,4,3)
            uv=np.frombuffer(buf,"<f4",nv*2,32*nv).reshape(-1,4,2)
            take=uv[:,0,0]>0
            if not take.any():continue
            # Corner order is A-left, A-right, B-right, B-left. Both
            # corners in each station have the same road and base height.
            out=np.empty((int(take.sum()),12),dtype="<f4")
            out[:,0:8]=v[take,:,::2].reshape(-1,8)
            out[:,8:10]=v[take,::2,1]
            out[:,10:12]=uv[take,::2,1]
            yield out


def pack(output):
    city=ROOT/"data/city"
    registry=json.loads((city/"districts.json").read_text("utf8"))
    with output.open("wb") as f:
        f.write(struct.pack("<4sI4I",b"CR02",len(registry),WEST,SOUTH,WIDTH,HEIGHT))
        # The native atlas and clipmap use the same 900 intervals/degree.
        height=np.zeros((HEIGHT*900+1,WIDTH*900+1),dtype="<f4")
        for z in range(HEIGHT):
            for x in range(WIDTH):
                height[z*900:z*900+901,x*900:x*900+901]=tile(SOUTH+z,WEST+x)
        # Include the same sparse shore supports used in flight.
        grades=(city/"shore-grades.bin").read_bytes()
        if struct.unpack_from("<4s5H",grades)!=(b"SG01",WEST,SOUTH,WIDTH,HEIGHT,900):
            raise ValueError("Incompatible shore grid")
        rows=np.frombuffer(grades,dtype=[("id","<u4"),("before","i1"),("after","u1")],offset=18)
        if not np.all(height.ravel()[rows["id"]]==rows["before"]):
            raise ValueError("Stale shore grade")
        height.ravel()[rows["id"]]=rows["after"]
        height.tofile(f)
        del height
        count=0
        empty=0
        for k,record in enumerate(registry):
            key=record["key"]
            archive=json.loads((city/(key+".json")).read_text("utf8"))
            pages=list(series(city,key))
            total=sum(len(page) for page in pages)
            f.write(struct.pack("<24sI4d",key.encode(),total,*archive["origin"],*archive["scale"]))
            for page in pages:page.tofile(f)
            count+=total
            empty+=int(total==0)
            if k%100==0:print(k,count,flush=True)
        print("districts",len(registry),"without surface roads",empty,"road faces",count,"bytes",f.tell())
        if count!=json.loads((city/"transport.json").read_text("utf8"))["total_segments"]:
            raise ValueError("Road total differs from archive")


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("file",type=Path)
    args=cli.parse_args()
    pack(args.file)
