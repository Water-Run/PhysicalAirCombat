# SPDX-License-Identifier: GPL-3.0-or-later
"""Estimate road-light positions from the uninterrupted pavement arclength.

The result is a visual detail layer. Data © OpenStreetMap contributors
(ODbL 1.0). The luminous power, fixture spacing and height are approximations.
No station is placed along an excluded or underground centre line.
"""
from __future__ import annotations
import argparse
from collections import Counter
import json
from pathlib import Path
import struct
import zlib

import numpy as np
import shards
from scipy.spatial import cKDTree
import street_pages

from road_corridors import CITY, GRID, SX, SZ, offsets


TILE=2400.


def road_pages(city, key):
    meta=json.loads((city/(key+".json")).read_text("utf8"))
    lat,lon=meta["origin"]
    delta,scale=offsets(lon,lat,*meta["scale"])
    with street_pages.open_pages(city/(key+".roads")) as f:
        mark,n=struct.unpack("<4sI",f.read(8))
        if mark!=b"WL01":raise ValueError(key)
        for _ in range(n):
            x,z,nv,ni,size,compressed=struct.unpack("<iiIIII",f.read(24))
            raw=zlib.decompress(f.read(compressed))
            if nv%4 or len(raw)!=size or nv*40+ni*4!=size:raise ValueError(key)
            uv2=np.frombuffer(raw,"<f4",2*nv,32*nv).reshape(-1,4,2)
            limit=int(np.count_nonzero(uv2[:,0,0]>0.))
            if not limit:continue
            points=np.frombuffer(raw,"<f4",12*limit).reshape(-1,4,3)
            coords=points[:,:,::2]*scale+delta
            arc=np.frombuffer(raw,"<f4",8*limit,24*nv).reshape(-1,4,2)[:,::2,1]
            flags=uv2[:limit,0,0]
            if np.any(flags<=0.):raise ValueError("Top surfaces are not contiguous")
            yield coords,points[:,::2,1],uv2[:limit,::2,1],arc,flags


def luminous_density(city):
    with (city/"night.atlas").open("rb") as f:
        mark,west,south,w,h,div,n,bands=struct.unpack("<4sHHHHHHI",f.read(20))
        if (mark,div,bands)!=(b"NL02",1,2):raise ValueError("Missing light map")
        addresses=np.fromfile(f,"<u4",w*h+1)
        # Keep a conservative envelope of the occupied blocks. One bright
        # house does not light an entire mountain road.
        coarse=n//2
        density=np.zeros((h*coarse,w*coarse),np.uint8)
        for i,start in enumerate(addresses[:-1]):
            length=int(addresses[i+1])-int(start)
            if not length:continue
            f.seek(start)
            raw=np.frombuffer(zlib.decompress(f.read(length)),np.uint8).reshape(n,n,2)
            x,y=(i%w)*coarse,(h-1-i//w)*coarse
            density[y:y+coarse,x:x+coarse]=raw[:,:,0].reshape(coarse,2,coarse,2).mean(axis=(1,3))
    def sample(p):
        u=(p[:,0]/SX+119.-west)*coarse
        v=(p[:,1]/SZ+south+h-26.)*coarse
        return density[v.astype(int).clip(0,len(density)-1),u.astype(int).clip(0,density.shape[1]-1)]
    return sample


def portals(city):
    from road_portal_nodes import daylight,read_pages
    masks=read_pages(city)
    centres=[]
    with (city/"portals.batches").open("rb") as f:
        mark,n=struct.unpack("<4sI",f.read(8))
        if mark!=b"TP01":raise ValueError("Missing tunnel entrances")
        for _ in range(n):
            x,z,count=struct.unpack("<iiI",f.read(12))
            rows=np.fromfile(f,"<f4",count*16).reshape(-1,16)
            surface=daylight(masks,(x,z),count)&(rows[:,14]==0.)
            centres.append(rows[surface][:,[3,11]]+(np.array([x,z])+.5)*12000.)
    return cKDTree(np.vstack(centres))


def propose(city, keys):
    occupied=luminous_density(city)
    entrances=portals(city)
    result=[]
    for i,key in enumerate(keys):
        for p,deck,grade,arc,tags in road_pages(city,key):
            width=tags%64
            route=(tags//64).astype(np.int32)&3
            arterial=(route==1)|(route==2)
            pitch=np.where(arterial,38.,31.)
            # Exclude a short area at a run's start to avoid coincident
            # posts in the centre of junctions.
            first=np.maximum(1.,np.ceil(arc[:,0]/pitch))
            count=np.maximum(0.,np.ceil(arc[:,1]/pitch)-first).astype(np.int32)
            count[(width<8.2)&(route==0)]=0
            if not count.any():continue
            idx=np.repeat(np.arange(len(p)),count)
            k=np.arange(len(idx))-(np.cumsum(count)-count)[idx]
            along=(first[idx]+k)*pitch[idx]
            t=((along-arc[idx,0])/(arc[idx,1]-arc[idx,0]))[:,None]
            corner_a=p[idx,0]*(1.-t)+p[idx,3]*t
            corner_b=p[idx,1]*(1.-t)+p[idx,2]*t
            axis=corner_b-corner_a
            axis/=np.maximum(.01,np.linalg.norm(axis,axis=1))[:,None]
            h=deck[idx,0]*(1.-t[:,0])+deck[idx,1]*t[:,0]
            floor=grade[idx,0]*(1.-t[:,0])+grade[idx,1]*t[:,0]
            centre=(corner_a+corner_b)*.5
            urban=occupied(centre)
            over=h-floor>.55
            motor=arterial[idx]
            distance,_=entrances.query(centre,distance_upper_bound=190.)
            near=np.isfinite(distance)
            select=((motor&((urban>=3)|over|near))|((urban>=31)&(width[idx]>=8.2))|(route[idx]==3)) & (distance>6.)
            if not select.any():continue
            station=corner_b+axis*np.where(over,-.163,.783)[:,None]
            flare=np.where(motor,.98,.77)
            height=np.where(motor,10.24,8.35)
            result.append(np.column_stack((station,h,floor,axis,height,flare,over,motor))[select])
        if i%128==0:print("Light candidates",i,flush=True)
    return np.vstack(result)


def pairs(points, tree, length):
    items=cKDTree(points).sparse_distance_matrix(tree,length,output_type='coo_matrix')
    return items.row,items.col



def bridge_clearance(city,lights,tree):
    """Test both mast and overhanging fixture against the actual bridge hulls."""
    from civic_geometry import scales
    path=city/"bridge-markers.json"
    if not path.exists():
        raise ValueError("Cook bridge-markers.json before fitting road lights")
    keep=np.ones(len(lights),bool)
    for site in json.loads(path.read_text("utf8"))["sites"]:
        delta,ratio=offsets(site["lon"],site["lat"],*scales(site["lat"]))
        body=np.asarray(site["hulls"],dtype=float)
        body[:,:,1]+=float(site["base"])
        centre=body.mean(axis=1)
        extent=np.max(np.linalg.norm((body[:,:,::2]-centre[:,None,::2])*ratio,axis=2),axis=1)
        candidates=tree.query_ball_point(centre[:,::2]*ratio+delta,extent+2.79)
        sizes=np.asarray([len(q) for q in candidates])
        if not sizes.sum():continue
        ids=np.repeat(np.arange(len(body)),sizes)
        lamp=np.concatenate(candidates).astype(int)
        # Six half-spaces, with an outward normal independent of winding.
        planes=[]
        for axis in range(3):
            a,b,c=(1<<((axis+j)%3) for j in (0,1,2))
            for side in (0,a):
                p=body[:,side]
                u,v=body[:,side|b]-p,body[:,side|c]-p
                n=np.cross(u,v)
                n/=np.maximum(1.e-6,np.linalg.norm(n,axis=1)[:,None])
                n*=np.sign(np.sum(n*(p-centre),axis=1))[:,None]
                planes.append((p[ids],n[ids]))
        origin=lights[lamp][:,[0,2,1]].copy()
        origin[:,::2]=(origin[:,::2]-delta)/ratio
        origin[:,1]+=.48
        top=origin.copy()
        top[:,1]+=lights[lamp,6]-.48
        tip=top.copy()
        tip[:,::2]-=2.03*lights[lamp,4:6]/ratio
        tip[:,1]+=.43
        for a,b in ((origin,top),(top,tip)):
            low=np.zeros(len(ids))
            high=np.ones(len(ids))
            for p,n in planes:
                offset=np.sum(n*(a-p),axis=1)-.24
                rate=np.sum(n*(b-a),axis=1)
                crossing=-offset/np.where(np.abs(rate)>.00001,rate,1.)
                low=np.where(rate<-.00001,np.maximum(low,crossing),low)
                high=np.where(rate>.00001,np.minimum(high,crossing),high)
                high[(np.abs(rate)<=.00001)&(offset>0.)]=-1.
            keep[lamp[low<=high]]=False
    return keep


def prune(city,keys,lights):
    # Use the post, rather than the original lane centre, as the test
    # point. This removes masts through overpasses, duplicate carriageways
    # or buildings. Connected highway joints are checked across districts.
    tree=cKDTree(lights[:,:2])
    keep=bridge_clearance(city,lights,tree)
    n0=len(lights)
    print(n0-int(keep.sum()),"fittings intercepted a civic structure",flush=True)
    for i,key in enumerate(keys):
        raw=np.fromfile(city/(key+".blocks"),dtype="<f4",offset=40).reshape(-1,10)
        raw=raw[raw[:,9]!=2.]
        if len(raw):
            meta=json.loads((city/(key+".json")).read_text("utf8"))
            lat,lon=meta["origin"]
            delta,scale=offsets(lon,lat,*meta["scale"])
            centre=raw[:,:2]*scale+delta
            radii=np.hypot(raw[:,3],raw[:,5])*.5+.71
            for floor,cap in [(0.,12.),(12.,42.),(42.,142.),(142.,np.inf)]:
                ids=np.flatnonzero((radii>floor)&(radii<=cap))
                if not len(ids):continue
                a,b=pairs(centre[ids],tree,float(np.max(radii[ids]))*1.08)
                ids=ids[a]
                dx,dz=((lights[b,:2]-centre[ids])/scale).T
                c,s=np.cos(raw[ids,6]),np.sin(raw[ids,6])
                cross=(np.abs(c*dx-s*dz)<raw[ids,3]*.5+.41)&(np.abs(s*dx+c*dz)<raw[ids,5]*.5+.41)
                cross&=(raw[ids,2]+raw[ids,4]>lights[b,2]+.1)&(raw[ids,2]<lights[b,2]+lights[b,6]+.34)
                keep[b[cross]]=False
        for p,deck,grade,arc,tags in road_pages(city,key):
            centre=p.mean(axis=1)
            width=tags%64
            length=np.maximum(.005,arc[:,1]-arc[:,0])
            d=(p[:,3]+p[:,2]-p[:,1]-p[:,0])*.5
            for lo,hi in [(0.,15.),(15.,43.),(43.,140.),(140.,np.inf)]:
                candidates=np.flatnonzero((length>lo)&(length<=hi))
                if not len(candidates):continue
                radius=.53*np.hypot(length[candidates],width[candidates])+.54
                a,b=pairs(centre[candidates],tree,float(radius.max()))
                ids=candidates[a]
                q=lights[b,:2]-centre[ids]
                u=(q*d[ids]).sum(axis=1)/np.maximum(1.e-4,(d[ids]**2).sum(axis=1))
                lateral=np.linalg.norm(q-d[ids]*u[:,None],axis=1)
                within=np.abs(u)<.5
                height=deck[ids,0]*(.5-u)+deck[ids,1]*(.5+u)
                overhead=(height>lights[b,2]+.65)&(height<lights[b,2]+lights[b,6]+1.5)
                other=np.abs(height-lights[b,2])<.65
                conflict=overhead&(lateral<width[ids]*.5+1.68)
                conflict|=other&(lateral<width[ids]*.5-.7)
                keep[b[within&conflict]]=False
        if i%100==0:print("Cleared",i,"of",len(keys),n0-int(keep.sum()),flush=True)
    active=np.flatnonzero(keep)
    # Resolve duplicates deterministically, retaining the first road in
    # the installed directory, including inputs on either side of a seam.
    apart=cKDTree(lights[active,:3]).query_pairs(8.,output_type="ndarray")
    keep[active[apart[:,1]]]=False
    return lights[keep]


def write(lights,output):
    keys,index,counts=np.unique(np.floor(lights[:,:2]/TILE).astype(np.int32),
                                axis=0,return_inverse=True,return_counts=True)
    order=np.argsort(index.ravel(),kind="stable")
    with (output/"roadlights.batches").open("wb") as f:
        f.write(struct.pack("<4sI",b"RL01",len(keys)))
        start=0
        for cell,n in zip(keys,counts):
            rows=lights[order[start:start+n]]
            body=np.zeros((n,16),dtype="<f4")
            # Local +X points from the kerb into the carriageway.
            body[:,0]=-rows[:,4]
            body[:,2]=rows[:,5]
            body[:,5]=1.
            body[:,8]=-rows[:,5]
            body[:,10]=-rows[:,4]
            body[:,[3,11]]=rows[:,:2]-(cell+.5)*TILE
            body[:,7]=rows[:,2]
            body[:,12:16]=rows[:,[3,6,7,9]]
            packed=zlib.compress(body.tobytes(),6)
            f.write(struct.pack("<iiII",*cell,n,len(packed)))
            f.write(packed)
            start+=n
    shards.settle(output)
    print(len(lights),"lamps in",len(keys),"pages")


def main(city,output):
    keys=[row["key"] for row in json.loads((city/"districts.json").read_text("utf8"))]
    nodes=propose(city,keys)
    print(len(nodes),"candidates",flush=True)
    write(prune(city,keys,nodes),output)


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--city",type=Path,default=CITY)
    p.add_argument("--output",type=Path,default=CITY)
    args=p.parse_args()
    main(args.city,args.output)
