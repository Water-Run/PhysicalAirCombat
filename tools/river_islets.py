# SPDX-License-Identifier: GPL-3.0-or-later
"""Restore the dry interior edges of mapped river islands below sea level.

Municipal water holes come from the dated OSM extracts used for WT03.
Use the flight DEM to detect a lost edge and verify the retained land.
Cap a recovered bank at 1.25 m; existing terrain above it still controls
elevation. Footings, runway zones and rail contacts are excluded.
"""
from collections import defaultdict
import argparse
import json
import math
from pathlib import Path
import struct

import numpy as np
import shapely as sp

from map_edges import PROVINCES
from shore_grades import fixed_cells,runways,samples,wet
from strait_islets import HEADER,triangulate
from strait_pages import CITY,ROOT,WEST,SOUTH,EAST,NORTH


def candidates(folder):
    seen=set()
    for name in PROVINCES:
        with (folder/name/"public.jsonl").open("rb") as file:
            for line in file:
                if not line.startswith(b'["water",'):continue
                _,_,holes,*_=json.loads(line)
                for pts in holes:
                    if len(pts)<4:continue
                    poly=sp.Polygon(pts)
                    if not poly.is_valid or not 4.5e-6<poly.area<.00057:continue
                    x0,y0,x1,y1=poly.bounds
                    if x0<=WEST or y0<=SOUTH or x1>=EAST or y1>=NORTH:continue
                    signature=sp.normalize(poly).wkb
                    if signature in seen:continue
                    seen.add(signature)
                    xx,yy=np.meshgrid(np.arange(math.floor(900*x0),math.ceil(900*x1)+1),
                                      np.arange(math.floor(900*y0),math.ceil(900*y1)+1))
                    inside=sp.contains_xy(poly,xx/900.,yy/900.)
                    nodes=np.column_stack((xx[inside],yy[inside]))
                    if len(nodes)<4:continue
                    z=samples(nodes)
                    dry=nodes[z>0]
                    missing=nodes[z<0]
                    if len(dry)<2 or len(missing)<2:continue
                    # The global overview samples every twelfth point.
                    # Its vertices must remain identical to the physical
                    # terrain, even when a separate shoreline mesh is used.
                    coarse=(nodes%12==0).all(axis=1)
                    if (z[coarse]<1.25).any():continue
                    yield poly,nodes,missing


def patch(source,public,out):
    result=defaultdict(list)
    with (source/"islets.shore").open("rb") as f:
        tag,count,*rest=HEADER.unpack(f.read(HEADER.size))
        if tag!=b"SI01":raise ValueError("Invalid shoreline archive")
        for _ in range(count):
            x,y,n=struct.unpack("<iiI",f.read(12))
            result[x,y].append(np.fromfile(f,"<f4",n*9).reshape(-1,3,3))
        if f.read(1):raise ValueError("Trailing shoreline data")
    doc=json.loads((source/"islets.json").read_text("utf8"))
    if "recovered_banks" in doc:raise ValueError("Use the original SI01 without bank supplements")
    items=list(candidates(public))
    if not items:raise ValueError("Missing public water rings")
    # Protect both endpoints of every nearby track and bridge. A node
    # shared with a neighbouring island is still marked as unavailable.
    all_points=np.vstack([m for _,_,m in items])
    fixed,_=fixed_cells(CITY,all_points,900)
    fixed|=runways(all_points/900.)
    fixed|=wet(*(all_points.T/900.))
    start=0
    added=0
    for poly,nodes,missing in items:
        excluded=fixed[start:start+len(missing)]
        start+=len(missing)
        if excluded.any():continue
        converted=triangulate(poly,[])
        if not converted:continue
        key,mesh,area=converted
        mesh[:,:,1]=np.minimum(mesh[:,:,1],1.25)
        result[key].append(mesh)
        added+=1
        doc["triangles"]+=len(mesh)
        doc["area_m2"]+=round(area)
        print("Dry bank",tuple(round(x,5)for x in poly.bounds),len(missing),"of",len(nodes),flush=True)
    # Under a few verified public halls the old DEM dips through sea
    # level. A thin solid footing stays inside each actual footprint.
    # Unlike a full 110 m terrain correction this cannot move a nearby
    # track or block the harbour outside the building.
    plan=json.loads((ROOT/"tools/civic_plinths.json").read_text("utf8"))
    count=0
    for support in plan["supports"]:
        pie=sp.Polygon(support["polygon"]).buffer(-.000011)
        if not pie.is_valid or not isinstance(pie,sp.Polygon):raise ValueError(support["key"])
        x0,y0,x1,y1=pie.bounds
        fixed=np.array([[x/75.,y/75.] for x in range(math.ceil(75*x0),math.ceil(75*x1))
                        for y in range(math.ceil(75*y0),math.ceil(75*y1))])
        if len(fixed):
            points=fixed[sp.contains_xy(pie,*fixed.T)]
            if len(points) and (samples(np.rint(points*900.).astype(int))<=0.).any():
                raise ValueError("Civic support would move an overview node")
        key,mesh,area=triangulate(pie,[])
        mesh[:,:,1]=np.minimum(mesh[:,:,1],.35)
        result[key].append(mesh)
        doc["triangles"]+=len(mesh)
        doc["area_m2"]+=round(area)
        count+=1
    doc["civic_supports"]=count
    out.mkdir(parents=True,exist_ok=True)
    archive=out/"islets.shore"
    with archive.open("wb") as target:
        target.write(HEADER.pack(tag,len(result),*rest))
        for (i,j),patches in sorted(result.items()):
            triangles=np.concatenate(patches)
            target.write(struct.pack("<iiI",i,j,len(triangles)))
            target.write(triangles.tobytes())
    doc.update(cells=len(result),bytes=archive.stat().st_size,recovered_banks=added)
    (out/"islets.json").write_text(json.dumps(doc,sort_keys=True,indent=2)+"\n","utf8",newline="\n")
    print(doc,flush=True)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source",type=Path,required=True)
    parser.add_argument("--public",type=Path,default=ROOT/"local/bake")
    parser.add_argument("--out",type=Path,required=True)
    opts=parser.parse_args()
    patch(opts.source,opts.public,opts.out)
