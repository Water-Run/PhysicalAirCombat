# SPDX-License-Identifier: GPL-3.0-or-later
"""Union public neighbouring rivers with the reviewed contact grid.

WT02 row intervals remain half-open. A duplicate hydrographic feature
from a cross-border extract cannot cancel a previously covered cell.
The rendered WG02 is rebuilt directly from the resulting contact cells.
"""
import argparse
import struct
from pathlib import Path

import numpy as np

from strait_pages import CITY, ROOT, WIDTH, HEIGHT, STEP, Pages, WATER_TAG, WATER_COLUMN, WEST, NORTH
from outer_municipal import NEIGHBOURS, public
from river_coverage import W,H, intervals, dry_strips
from strait_water import build


def merge(a,b):
    source=np.concatenate([a,b])
    order=source.argsort(kind="stable")
    sorted_edges=source[order]
    increments=np.where(order%2==0,1,-1).astype(np.int8)
    sums=np.cumsum(increments,dtype=np.int32)
    ends=np.flatnonzero(np.diff(sorted_edges,append=-1))
    levels=sums[ends]
    if len(levels) and (levels[-1]) or np.any(levels<0) or np.any(levels>2):
        raise ValueError("Corrupt wet intervals")
    endpoints=sorted_edges[ends[np.diff(levels>0,prepend=False)]]
    if len(endpoints)%2 or np.any(endpoints[::2]//(W+1)!=endpoints[1::2]//(W+1)):
        raise ValueError("Open water row")
    return endpoints


def shifted(path):
    """Translate an earlier WT02 or WT03 west edge by whole columns."""
    with path.open("rb") as f:
        mark,w,h,west,north,step=struct.unpack("<4sII3d",f.read(36))
        if mark not in (b"WT02",b"WT03") or h!=H or step!=STEP or north!=NORTH:
            raise ValueError("Unexpected hydrology")
        shift=int(round((west-WEST)*step))
        if shift<0 or shift+w!=W:raise ValueError("Mismatched eastern boundary")
        rows=np.fromfile(f,"<u4",h+1)
        cols=np.fromfile(f,"<u4" if mark==b"WT03" else "<u2")
        if rows[-1]!=len(cols) or np.any(rows%2) or np.any(cols>w):
            raise ValueError("Corrupt input water interval")
        y=np.repeat(np.arange(H,dtype=np.int64),np.diff(rows).astype(int))
        return y*(W+1)+cols+shift


def install(base,extra,output):
    a=shifted(base/"metro.water")
    header,b=intervals(extra/"metro.water")
    edges=merge(a,b)
    counts=np.bincount(edges//(W+1),minlength=H)
    offsets=np.r_[0,counts.cumsum()].astype("<u4")
    columns=(edges%(W+1)).astype(WATER_COLUMN)
    output.mkdir(exist_ok=True,parents=True)
    (output/"metro.water").write_bytes(header+offsets.tobytes()+columns.tobytes())
    pages=Pages(b"WG02",STEP//2,1)
    for j in range(HEIGHT):
        # A 128-row unpack window bounds temporary memory even when all
        # cities and islands of a latitude band contain inland water.
        tiles=np.zeros((WIDTH,STEP//2,STEP//2,1),dtype=np.uint8)
        for y in range(0,STEP,128):
            row=j*STEP+y
            chunk=np.zeros((128,W+1),dtype=np.uint8)
            cursors=offsets[row:row+129]
            x=columns[cursors[0]:cursors[-1]]
            k=np.repeat(np.arange(128),np.diff(cursors).astype(np.int64))
            chunk[k,x]=1
            np.bitwise_xor.accumulate(chunk,axis=1,out=chunk)
            if chunk[:,-1].any():raise ValueError("Open contact span")
            wet=chunk[:,:-1]
            visual=(wet[0::2,0::2]+wet[0::2,1::2]+wet[1::2,0::2]+wet[1::2,1::2])*63
            tiles[:,y//2:y//2+64,:,0]=visual.reshape(64,WIDTH,STEP//2).transpose(1,0,2)
        for i,tile in enumerate(tiles):pages.add(i,HEIGHT-1-j,tile)
    pages.save(output/"metro.grid")
    total=lambda x:int((x[1::2]-x[::2]).sum())
    print("Base",total(a),"overlay",total(b),"union",total(edges),"wet cells")
    dry_strips(output,output)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base",type=Path,default=CITY)
    parser.add_argument("--output",type=Path,default=ROOT/"local/bake/outer-water")
    parser.add_argument("--sources",nargs="+",default=NEIGHBOURS)
    args=parser.parse_args()
    temporary=ROOT/"local/bake/added-water"
    build([public(k) for k in args.sources],temporary)
    install(args.base,temporary,args.output)
