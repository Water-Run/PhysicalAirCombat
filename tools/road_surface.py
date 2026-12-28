# SPDX-License-Identifier: GPL-3.0-or-later
"""Turn shared road stations into matching visible surfaces and bridge volumes."""
import struct
import zlib

import numpy as np

from road_network import ELEVATED, GUARD, SUPPORT, dem
from transport_source import SX, SZ


def heights(xy):
    """Interpolate all requested points using the original flight atlas."""
    points=xy.reshape(-1,2)
    lon,lat=119.+points[:,0]/SX,26.-points[:,1]/SZ
    codes=np.floor(lon).astype(int)*100+np.floor(lat).astype(int)
    result=np.empty(len(points))
    for code in np.unique(codes):
        use=codes==code
        x,y=divmod(int(code),100)
        page=dem(x,y)
        u,v=(lon[use]-x)*900.,(lat[use]-y)*900.
        i,j=u.astype(int),v.astype(int)
        u-=i
        v-=j
        a=page[j,i]*(1.-u)+page[j,i+1]*u
        b=page[j+1,i]*(1.-u)+page[j+1,i+1]*u
        result[use]=np.maximum(0.,a*(1.-v)+b*v)
    return result.reshape(xy.shape[:-1])


def convert(rows, origin):
    lon,lat,east,north=origin
    offset=np.array([(lon-119.)*SX,(26.-lat)*SZ])
    ratio=np.array([east/SX,north/SZ])
    xy=rows["xy"].reshape(-1,2,2)
    xy[:]=(xy-offset)*ratio
    rows["normal"].reshape(-1,2,2)[:]*=ratio


def corners(rows):
    normal=rows["normal"].reshape(-1,2,2)
    xy=rows["xy"].reshape(-1,2,2)
    half=rows["width"][:,None]*.5
    edge=half-np.minimum(.29,half*.084)
    rail=np.clip(half*.096,.25,.87)
    level=rows["height"]
    thickness=np.clip((level-rows["ground"])*.774,.084,.937)
    def vertex(delta, rise):
        p=xy+normal*delta[:,:,None]
        return np.stack((p[:,:,0],level+rise,p[:,:,1]),axis=2).astype("<f4")
    # Same order as the SP01 contact record.
    return np.stack((vertex(-half,0.),vertex(half,0.),vertex(-half,-thickness),
                     vertex(half,-thickness),vertex(-half,rail),vertex(-edge,rail),
                     vertex(edge,rail),vertex(half,rail)),axis=2)


def road_batch(rows, points):
    n=len(rows)
    code=rows["code"]
    bridge=(code&ELEVATED)!=0
    bridge&=np.mean(rows["height"]-rows["ground"],axis=1)>=.058
    rail=bridge & ((code&GUARD)!=0)
    normal=rows["normal"]
    width=rows["width"]
    sets=[]
    def add(use, a, b, nrm, left, right, style):
        q=np.empty((len(use),4,10),dtype="<f4")
        q[:,0,:3]=points[use,0,a]
        q[:,1,:3]=points[use,0,b]
        q[:,2,:3]=points[use,1,b]
        q[:,3,:3]=points[use,1,a]
        if isinstance(nrm,int):
            q[:,:,3]=normal[use,0,None]*nrm
            q[:,:,4]=0.
            q[:,:,5]=normal[use,1,None]*nrm
        else:
            q[:,:,3:6]=nrm
        q[:,0,6]=q[:,3,6]=left
        q[:,1,6]=q[:,2,6]=right
        q[:,:2,7]=rows["arc"][use,0,None]
        q[:,2:,7]=rows["arc"][use,1,None]
        q[:,:,8]=style
        q[:,:2,9]=rows["ground"][use,0,None]
        q[:,2:,9]=rows["ground"][use,1,None]
        sets.append(q)
    # Values in [0,32] remain the original surface width. The high bits
    # distinguish transit lanes and one-way roads from opposing traffic.
    packed=width+(code&127)*64
    add(np.arange(n),0,1,(0.,1.,0.),-width*.5,width*.5,packed[:,None])
    if np.any(bridge):
        ids=np.flatnonzero(bridge)
        add(ids,2,3,(0.,-1.,0.),0.,width[ids],-1.)
        open_ids=np.flatnonzero(bridge&~rail)
        closed_ids=np.flatnonzero(rail)
        for side in (0,1):
            edge=4 if side==0 else 7
            inside=5 if side==0 else 6
            sign=1 if side else -1
            if len(open_ids):
                add(open_ids,side+2,side,sign,0.,1.,-2.)
            if len(closed_ids):
                add(closed_ids,side+2,edge,sign,0.,1.,-2.)
                add(closed_ids,edge,inside,(0.,1.,0.),0.,1.,-3.)
                add(closed_ids,side,inside,-sign,0.,1.,-4.)
    quads=np.concatenate(sets)
    vertices=quads.reshape(-1,10)
    indices=4*np.arange(len(quads),dtype="<u4")[:,None]+np.array([0,1,2,0,2,3],dtype="<u4")
    if not np.isfinite(vertices).all():
        raise ValueError("Invalid road geometry")
    body=b"".join(vertices[:,a:b].tobytes() for a,b in ((0,3),(3,6),(6,8),(8,10)))+indices.tobytes()
    if len(body)>64*1024**2:raise ValueError("Road page exceeds the runtime surface budget")
    payload=zlib.compress(body,5)
    return struct.pack("<IIII",len(vertices),indices.size,len(body),len(payload))+payload


def blocks(rows,active):
    xy=rows["xy"].reshape(-1,2,2)
    direction=xy[:,1]-xy[:,0]
    yaw=-np.arctan2(direction[:,1],direction[:,0])
    x,z=xy.mean(axis=1).T
    y=rows["height"].mean(axis=1)
    length=np.linalg.norm(direction,axis=1)
    width=rows["width"]
    def boxes(mask,base,w,h,d,seed,mode):
        result=np.empty((int(mask.sum()),10),dtype="<f4")
        result[:,0]=x[mask]
        result[:,1]=z[mask]
        result[:,2]=base[mask]
        result[:,3]=w if np.isscalar(w) else w[mask]
        result[:,4]=h if np.isscalar(h) else h[mask]
        result[:,5]=d[mask]
        result[:,6]=yaw[mask]
        result[:,7:]=[5.,seed,mode]
        return result
    support=active & ((rows["code"]&SUPPORT)!=0)
    bottom=np.minimum(rows["ground"].mean(axis=1)-1.,y-1.46)
    return np.concatenate([
        boxes(active,y-.84,length+.14,.84,width,.29,2),
        boxes(support,bottom,1.77,y-.94-bottom,np.clip(width*.46,1.8,4.5),.57,3),
        boxes(support,y-1.47,2.35,.55,width*.9,.63,3),
    ])


def write(rows, base):
    geometry=corners(rows)
    code=rows["code"]
    bridge=(code&ELEVATED)!=0
    active=bridge & (np.mean(rows["height"]-rows["ground"],axis=1)>=.058)
    spans=np.empty((int(active.sum()),25),dtype="<f4")
    spans[:,:24]=geometry[active,:,:4].reshape(-1,24)
    spans[:,24]=np.where((code[active]&GUARD)!=0,
                         geometry[active,0,4,1]-geometry[active,0,0,1],0.)
    base.with_suffix(".spans").write_bytes(struct.pack("<4sI",b"SP01",len(spans))+spans.tobytes())
    mid=rows["xy"].reshape(-1,2,2).mean(axis=1)
    cells=np.floor(mid/2000.).astype(np.int32)
    addresses,ids,counts=np.unique(cells,axis=0,return_inverse=True,return_counts=True)
    order=np.argsort(ids.ravel(),kind="stable")
    first=0
    with base.with_suffix(".roads").open("wb") as file:
        file.write(struct.pack("<4sI",b"WL01",len(addresses)))
        for key,count in zip(addresses,counts):
            use=order[first:first+count]
            file.write(struct.pack("<ii",*key))
            file.write(road_batch(rows[use],geometry[use]))
            first+=count
    return blocks(rows,active)
