# SPDX-License-Identifier: GPL-3.0-or-later
"""Reconstruct the road/rail bank samples from the native contact audit."""
from pathlib import Path
import sys
import struct
import numpy as np
from scipy.spatial import cKDTree
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
import shards
from road_levels import spans,json_at
from road_corridors import GRID,offsets
from road_rivers import terrain

CITY=ROOT/'data/city'


def plate(segments):
    # Matrix order matches the four SP01 corners sampled by bridge_ground.
    t=np.linspace(0.,1.,5)[None,:,None,None]
    cross=segments[:,0,None]*(1.-t)+segments[:,1,None]*t
    c=cross.mean(axis=2)
    side=(cross[:,:,1]-cross[:,:,0])*.45
    return np.stack((c,c-side,c+side),axis=2)


def roads(windows):
    blocks=[]
    keys=[]
    ids=[]
    for key,intervals in windows["roads"].items():
        meta=json_at(CITY/(key+".json"))
        lat,lon=meta["origin"]
        centre,scale=offsets(lon,lat,*meta["scale"])
        take=np.concatenate([np.arange(start,start+n) for start,n in intervals])
        rows=spans(CITY/(key+".spans"))[take,:24].reshape(-1,2,4,3)[:,:,:2].astype(float)
        rows[:,:,:,::2]=rows[:,:,:,::2]*scale+centre
        blocks.append(rows)
        ids.extend(take)
        keys.extend([key]*len(take))
    return np.array(keys),np.array(ids),plate(np.vstack(blocks))


def rail(windows):
    groups=[]
    with shards.stream(CITY,"railways.rls") as file:
        _,n=struct.unpack("<4sI",file.read(8))
        for k in range(n):
            x,z,flags,num=struct.unpack("<iiII",file.read(16))
            terms=windows["rails"].get(str(k))
            if not terms:
                file.seek(num*64,1)
                continue
            take=np.concatenate([np.arange(a,a+b) for a,b in terms])
            rows=np.fromfile(file,"<f4",num*16).reshape(-1,16)[take]
            a=rows[:,[3,7,11]]+np.array([(x+.5)*4000.,0.,(z+.5)*4000.])
            t=np.linspace(0.,1.,9)[None,:,None]
            c=a[:,None,:]+rows[:,None,[2,6,10]]*t
            edge=np.zeros_like(c)
            edge[:,:,::2]=2.*(rows[:,None,[0,8]]+t*rows[:,None,[14,15]])
            groups.append(np.stack((c,c-edge,c+edge),axis=2))
    return np.concatenate(groups)


def analyse(keys,ids,points,kind):
    dif=points[:,:,:,1]-terrain(points[:,:,:,::2])
    centre=dif[:,:,0]
    sides=dif[:,:,1:]
    edge=np.min(sides,axis=2)
    bad=edge<-.002
    print(kind,centre.size,"low side samples",int(np.sum(sides<-.002)),"one or more low shoulders",int(bad.sum()),"spans",int(np.any(bad,axis=1).sum()),
          "centres below",int(np.sum(centre<-.002)))
    if not bad.any():return
    print("burial 0/50/95/99/100",np.round(np.quantile(-edge[bad],[0,.5,.95,.99,1]),5))
    print("max centre clearance for bank",centre[bad].max(),"double sides",int(np.sum(sides.max(axis=2)<-.002)))
    print("excess over .066 / .15 / .5 / 1 / 2 m",[int(np.sum(edge<-g)) for g in [.066,.15,.5,1.,2.]])
    # The current shader samples each landing corner in the clipmap.
    # Classify affected points by actual station slope and taper position.
    if kind=="road":
        active=np.flatnonzero(np.any(bad,axis=1))
        compact=points[active,:,0]
        ends=compact[:,[0,-1]].reshape(-1,3)
        pairs=cKDTree(ends).query_pairs(.025,output_type="ndarray")//2
        graph=coo_matrix((np.ones(len(pairs)),pairs.T),shape=(len(active),len(active)))
        n,labels=connected_components(graph,directed=False)
        length=np.linalg.norm(compact[:,0,::2]-compact[:,-1,::2],axis=1)
        print("affected districts",len(set(keys[active])),"fully one-edge affected",
              int(bad.all(axis=1).sum()),"largest chain of at-risk chords (upper bound m)",
              np.bincount(labels,weights=length).max())
        print("both ends within 0.94 m",
              int(np.sum(centre[active][:,[0,-1]].max(axis=1)<=.94)),
              "part transfer",int(np.sum(centre[active][:,[0,-1]].max(axis=1)>.94)))
        record=np.argsort(edge.min(axis=1))[:10]
        for j in record:
            pos=int(np.argmin(edge[j]))
            x,y,z=points[j,pos,0]
            print(str(keys[j]),int(ids[j]),round(26.-z/GRID[1],7),round(119.+x/GRID[0],7),
                  "edge",round(float(edge[j,pos]),3),"base",round(float(y),2),
                  "centre",round(float(centre[j,pos]),3))
    if centre.min()<-.002:raise AssertionError("Underground centre")


if __name__=="__main__":
    windows=json_at(CITY/"bridge-profiles.json")["contact_checks"]
    analyse(*roads(windows),"road")
    analyse(None,None,rail(windows),"rail")
