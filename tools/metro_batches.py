# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate common obstacle and draw indices; remote bridge decks remain continuous."""
from pathlib import Path
import struct,json,math
import numpy as np
import shards
ROOT=Path(__file__).resolve().parents[1]/"data/city"
PITCH=1600
def compile_tile(key):
    source=ROOT/(key+".blocks")
    header=source.read_bytes()[:40]
    _,n,lon,lat,sx,sz=struct.unpack("<4sI4d",header)
    rows=np.fromfile(source,dtype="<f4",offset=40).reshape(-1,10)
    assert len(rows)==n
    tier=np.where(rows[:,9]==3,3,np.where(rows[:,9]!=1,4,
                    np.where((rows[:,4]>28.)|(rows[:,8]<.093),2,
                    np.where((rows[:,4]>14.)|(rows[:,8]<.231),1,0))))
    key_grid=np.column_stack((np.floor(rows[:,0]/PITCH),np.floor(rows[:,1]/PITCH),tier)).astype(np.int32)
    order=np.lexsort((key_grid[:,2],key_grid[:,1],key_grid[:,0]))
    blocks=rows[order];kind=key_grid[order]
    if len(blocks):
        starts=np.r_[0,np.nonzero((kind[1:]!=kind[:-1]).any(axis=1))[0]+1]
    else:starts=np.empty(0,int)
    # Sorting does not change geometry, only locality. The .cells offsets
    # now address contiguous pieces of the same .blocks data used in flight.
    with source.open("wb") as file:
        file.write(header);file.write(blocks.tobytes())
    with (ROOT/(key+".cells")).open("wb") as file:
        file.write(struct.pack("<4sII",b"CX01",PITCH,len(starts)))
        for a,b in zip(starts,[*starts[1:],n]):
            tile=blocks[a:b]
            file.write(struct.pack("<iiiIIff",*kind[a],a,b-a,
                                   np.max(tile[:,2]+tile[:,4])+2.45,
                                   np.max(np.hypot(tile[:,3],tile[:,5]))*.5))
    return decks(key,lon,lat,sx,sz)

def decks(key,lon,lat,sx,sz):
    """Read only. Rebuilding the far view must not invalidate rail clearances."""
    span_file=ROOT/(key+".spans")
    if not span_file.exists():return np.empty((0,4,3),np.float32)
    spans=np.fromfile(span_file,dtype="<f4",offset=8).reshape(-1,25)
    corners=spans[:,:24].reshape(-1,8,3)[:,[0,1,4,5],:].astype(np.float64)
    # Store coordinates relative to a common origin for long-range batches.
    corners[:,:,0]=((lon-119.31)+corners[:,:,0]/sx)*100069.349705
    corners[:,:,2]=((26.057-lat)+corners[:,:,2]/sz)*110788.866478
    return corners.astype("<f4")

def far(spans):
    with (ROOT/"bridges.batches").open("wb") as file:
        xyz=spans.mean(axis=1)
        keys=np.floor(xyz[:,[0,2]]/12000.).astype(int)
        tiles,ids,counts=np.unique(keys,axis=0,return_inverse=True,return_counts=True)
        order=np.argsort(ids.ravel(),kind="stable")
        file.write(struct.pack("<4sI",b"BR01",len(tiles)))
        start=0
        for (x,z),count in zip(tiles,counts):
            batch=spans[order[start:start+count]]
            start+=count
            file.write(struct.pack("<iiI",x,z,len(batch)))
            file.write(np.ascontiguousarray(batch).tobytes())
    shards.settle(ROOT)
    print("Distant decks",len(spans),"groups",len(tiles),flush=True)

def rebuild_far():
    spans=[]
    for record in json.loads((ROOT/"districts.json").read_text("utf8")):
        key=record["key"]
        with (ROOT/(key+".blocks")).open("rb") as source:
            magic,n,*origin=struct.unpack("<4sI4d",source.read(40))
        if magic!=b"BL01" or n!=record["boxes"]:
            raise ValueError(f"Unexpected block count for {key}")
        batch=decks(key,*origin)
        if len(batch)!=record["spans"]:
            raise ValueError(f"Unexpected span count for {key}")
        spans.append(batch)
    far(np.concatenate(spans))

def bake():
    if (ROOT/"districts.json").exists():
        names=[s["key"] for s in json.loads((ROOT/"districts.json").read_text("utf8"))]
    else:names=["fuzhou"]+[s["key"] for s in json.loads((ROOT/"regions.json").read_text("utf8"))]
    spans=[]
    for name in names:
        spans.append(compile_tile(name))
    far(np.concatenate(spans))
if __name__=="__main__":bake()
