# SPDX-License-Identifier: GPL-3.0-or-later
"""Build SG01, conservative low-lying road foundations for the strait.

The original ACD1 lattice and WT02 hydrology stay immutable. Only genuine
ground-level road segments on the surveyed land side contribute. The run
must reproduce the same mesh and coordinate scales as road_corridors.py.
Map data © OpenStreetMap contributors, ODbL 1.0, from the two Geofabrik
extracts in data/city/source.sha256. See docs/landmarks29.md.
"""
import argparse
from collections import Counter
from functools import lru_cache
import json
import math
from pathlib import Path
import struct
import zlib

import numpy as np
import osmium
import shapely as sp
from scipy.spatial import cKDTree

from bake_terrain import R, WEST, SOUTH, EAST, NORTH, AIRFIELDS, CACHE
from civic_geometry import tile, CITY
from civic_streets import shore_intervals
from road_corridors import offsets, GRID
from strait_pages import verify_source

HEADER=struct.Struct("<4s5HI")
ENTRY=struct.Struct("<Ibb")
DEFAULT=CITY/"shore-grades.bin"


def roads(city,key):
    meta=json.loads((city/(key+".json")).read_text("utf8"))
    lat,lon=meta["origin"]
    shift,scale=offsets(lon,lat,*meta["scale"])
    with (city/(key+".roads")).open('rb') as stream:
        tag,count=struct.unpack("<4sI",stream.read(8))
        if tag!=b"WL01":raise ValueError(key)
        for _ in range(count):
            _,_,nv,ni,size,packed=struct.unpack("<iiIIII",stream.read(24))
            block=zlib.decompress(stream.read(packed))
            if nv%4 or size!=len(block) or nv*40+ni*4!=size:
                raise ValueError("Invalid road tile "+key)
            xyz=np.frombuffer(block,"<f4",nv*3).reshape(-1,4,3)
            uv=np.frombuffer(block,"<f4",nv*2,nv*32).reshape(-1,4,2)
            tag=uv[:,0,0]
            width=tag%64
            keep=(tag>0)&(width>3.7)
            if not np.any(keep):continue
            p=xyz[keep].reshape(-1,2,2,3).mean(axis=2,dtype=np.float64)
            raised=(p[:,:,1]-uv[keep,::2,1]).max(axis=1)>.05
            yield p[:,:,::2]*scale+shift,width[keep],tag[keep],raised

def land(source):
    """Rejoin directed coastline ways using only matched endpoints.

    In lon/lat the left hand side is land. The mainland chain is cut at
    the extract boundaries. Continue its two ends outward, well outside
    the candidate coast, to enclose the inland side. Islands require full
    closed rings. Truncated island fragments never produce a land mask.
    """
    shapes=[]
    seen=set()
    from map_edges import PROVINCES
    for key in PROVINCES:
        path=source/(key+"-261225.osm.pbf")
        verify_source(path)
        reader=osmium.FileProcessor(str(path)).with_locations()
        ways=[]
        for way in reader.with_filter(osmium.filter.TagFilter(("natural","coastline"))):
            if not way.is_way() or way.id in seen or way.tags.get("military"):continue
            if len(way.nodes)<2 or not all(n.location.valid() for n in way.nodes):continue
            seen.add(way.id)
            ways.append([(n.lon,n.lat) for n in way.nodes])
        lines=sp.get_parts(sp.line_merge(sp.MultiLineString(ways),directed=True))
        for l in lines:
            if not l.is_ring:
                if key!="fujian" or not l.is_simple:continue
                if l.coords[-1][1]-l.coords[0][1]<3.:continue
                x,z=l.coords[-1];a,b=l.coords[0]
                # For the survey only. Sweep to an outer window off both
                # source ends, avoiding fictitious inland closing segments.
                pts=[*l.coords,(x+2.,z+2.),(a-4,z+2.),(a-4,b-1.),(a,b-1.)]
            else:pts=list(l.coords)
            g=sp.Polygon(pts)
            if g.is_valid and g.area>=.0000002:shapes.append(g)
    return sp.STRtree(shapes)

def wet(lon,lat):
    index,w,h,west,north,step=shore_intervals()
    col=np.floor((lon-west)*step).astype(int);row=np.floor((north-lat)*step).astype(int)
    valid=(col>=0)&(col<w)&(row>=0)&(row<h)
    return valid&(np.searchsorted(index,row*(w+1)+col,side="right")%2==1)

def inside(shapes,p):
    a=np.zeros(len(p),bool)
    if len(p):a[np.unique(shapes.query(sp.points(p),predicate='within')[0])]=True
    return a

def altitude(xy):
    result=np.zeros(len(xy))
    x,y=np.floor(xy).astype(int).T
    for k in np.unique(x*100+y):
        g=x*100+y==k
        arr=page(k//100,k%100)
        u,v=((xy[g]-np.floor(xy[g]))*R).T
        i,j=np.floor(u).astype(int),np.floor(v).astype(int)
        a,b=u-i,v-j
        result[g]=(1-b)*((1-a)*arr[j,i]+a*arr[j,i+1])+b*((1-a)*arr[j+1,i]+a*arr[j+1,i+1])
    return result

def road_targets(db):
    kept=[]
    for district in json.loads((CITY/"districts.json").read_text("utf8")):
        batch=[]
        for segments,_,_,raised in roads(CITY,district["key"]):
            line=segments[~raised]
            if not len(line):continue
            xy=line.mean(axis=1)/[GRID[0],-GRID[1]]+[119.,26.]
            distances=np.linalg.norm(line[:,1]-line[:,0],axis=1)
            batch.append(np.column_stack((xy,distances)))
        if not batch:continue
        rows=np.concatenate(batch)
        low=rows[altitude(rows[:,:2])<=.05]
        if len(low):
            points=low[:,:2]
            kept.append(low[inside(db,points)&~wet(*points.T)])
    return np.concatenate(kept)


@lru_cache(maxsize=84)
def page(x,y):
    return tile(int(y),int(x))
def samples(xy):
    x,y=np.divmod(xy[:,0],R)
    u,v=np.divmod(xy[:,1],R)
    z=np.zeros(len(x),np.int16)
    for k in np.unique(x*100+u):
        a=x*100+u==k
        z[a]=page(k//100,k%100)[v[a],y[a]]
    return z
def runways(points,buffer=1060.):
    x,y=points.T
    wet=np.zeros(len(x),bool)
    for f in AIRFIELDS:
        e=(x-f["lon"])*111319*math.cos(math.radians(f['lat']))
        n=(y-f["lat"])*110790
        q=math.radians(f['heading'])
        a=e*math.sin(q)+n*math.cos(q);b=e*math.cos(q)-n*math.sin(q)
        wet|=np.hypot(np.maximum(0,np.maximum(-a,a-f["length"])),b)<buffer
    return wet
def build(db,targets):
    # Restrict candidate nodes to within two samples of a verified, ground-level
    # road centre, then test the supports against current coast and water data.
    span=np.arange(-2,3,dtype=np.int32)
    offset=np.stack(np.meshgrid(span,span),axis=-1).reshape(-1,2)
    nodes=np.unique((np.rint(targets[:,:2]*R)[:,None,:]+offset).reshape(-1,2).astype(np.int32),axis=0)
    xy=nodes/R
    base=samples(nodes)
    near=cKDTree(targets[:,:2]*GRID)
    dist,ids=near.query(xy*GRID,k=1)
    valid=(base<=0)&(dist<238.)&~wet(*xy.T)&~runways(xy)
    print('dry tests',len(nodes),valid.sum(),flush=True)
    nodes=nodes[valid]
    xy=xy[valid]
    landmask=inside(db,xy)
    # A centred sample remains physically inland. Keep the projected edge
    # close to the mapped bank; do not move an entire bay into the coast.
    weight=landmask.astype(float)
    for side in [[-.39,-.39],[.39,-.39],[.39,.39],[-.39,.39]]:
        mixed=xy+np.asarray(side)/R
        weight+=inside(db,mixed)&~wet(*mixed.T)
    ok=landmask&(weight>=3.)
    nodes=nodes[ok]
    # Retain only groups with visible negative road runs. An isolated
    # under-water wall vertex must not terraform its surroundings.
    tree=cKDTree(nodes)
    count=tree.query_ball_point(nodes,r=2.55,return_length=True)
    nodes=nodes[count>=2]
    xy=nodes/R
    valid=near.query_ball_point(xy*GRID,r=330.,return_length=True)>=2
    nodes=nodes[valid]
    before=samples(nodes)
    # Recover a conservative fill datum from the first belt of dry
    # samples, bounded so it cannot turn a quay into a hillside.
    around=nodes[:,None,:]+offset
    values=samples(around.reshape(-1,2)).reshape(len(nodes),-1).astype(float)
    values[values<=0]=np.nan
    values[np.isnan(values).all(axis=1),0]=4.
    heights=np.rint(np.clip(np.nanmedian(values,axis=1),3.,5.)).astype(np.int16)
    return nodes,before,heights

def fixed_cells(city,candidates,rate=900):
    w=EAST*rate+1
    chosen=set()
    pairs=np.asarray(candidates,dtype=np.int64)
    keys=set((pairs[:,0]+pairs[:,1]*w).tolist())
    def mark(x,y):
        i=np.floor(x*rate).astype(np.int64)
        j=np.floor(y*rate).astype(np.int64)
        b=np.unique(i+j*w)
        for offset in (0,1,w,w+1):
            chosen.update(keys.intersection((b+offset).tolist()))
    # The RR02 solver stores platform/track endpoint rise, and pier feet,
    # relative to their original terrain. Keep their entire bilinear support.
    with (city/'railways.rls').open('rb') as stream:
        header,n=struct.unpack('<4sI',stream.read(8))
        if header!=b'RR02':raise ValueError(header)
        corners=[]
        for i in range(n):
            x,z,code,count=struct.unpack('<iiII',stream.read(16))
            r=np.fromfile(stream,'<f4',16*count).reshape(-1,16)
            if code&7 not in (0,1,2,4):continue
            q=np.array([(x+.5)*4000.,(z+.5)*4000.])
            a=r[:,[3,11]]+q
            corners.extend((a,a+r[:,[2,10]]))
        t=np.concatenate(corners)
        mark(119.+t[:,0]/100120.,26.-t[:,1]/110790.)
    count_rel=len(chosen)
    # Protect original deck corners and centres, including the underside
    # of graded ramps and the posts under railway and motorway crossings.
    for row in json.loads((city/'districts.json').read_text('utf8')):
        with (city/(row['key']+'.blocks')).open('rb') as source:
            _,count,a,b,e,n=struct.unpack('<4sI4d',source.read(40))
            blocks=np.fromfile(source,'<f4',count*10).reshape(-1,10)
            p=blocks[blocks[:,9]==3,:2].astype('f8')
            if len(p):mark(a+p[:,0]/e,b-p[:,1]/n)
        with (city/(row['key']+'.spans')).open('rb') as source:
            tag,count=struct.unpack('<4sI',source.read(8))
            if tag!=b'SP01':raise ValueError(tag)
            d=np.fromfile(source,'<f4',count*25).reshape(-1,25)[:,:24].reshape(-1,8,3)
            if not len(d):continue
            p=d[:,:,[0,2]].astype('f8')
            q=np.concatenate([p.reshape(-1,2),p.mean(axis=1)])
            mark(a+q[:,0]/e,b-q[:,1]/n)
    return np.isin(pairs[:,0]+pairs[:,1]*w,list(chosen)),count_rel

def coast_supports(nodes):
    # Do not raise a fitted building floor by more than 1.9 m or leave
    # less than 2 m to a low roof. Check all four contributing nodes.
    coords=nodes[:,:2].astype('i8')
    h0=nodes[:,2];h1=nodes[:,3]
    stride=EAST*R+1
    keys=coords[:,1]*stride+coords[:,0]
    order=np.argsort(keys);key=keys[order]
    changes=h1[order]-h0[order]
    stats=Counter()
    flags=np.zeros(len(nodes),np.uint8)
    def project(points):
        p=points*R;k=np.floor(p).astype('i8')
        i=k[:,1]*stride+k[:,0]
        idx=i[:,None]+[0,1,stride,stride+1]
        where=np.minimum(len(nodes)-1,np.searchsorted(key,idx))
        mask=key[where]==idx
        delta=np.where(mask,changes[where],0.)
        u,v=(p-k).T
        influence=np.column_stack(((1-u)*(1-v),u*(1-v),(1-u)*v,u*v))
        return where,mask,(delta*influence).sum(1)
    for reg in json.loads((CITY/'districts.json').read_text('utf8')):
        x=(coords[:,0]/900.-reg["lon"])*100100
        z=(coords[:,1]/900.-reg["lat"])*110780
        if not np.any((abs(x)<reg['width']*.5+827)&(abs(z)<reg['height']*.5+827)):continue
        with (CITY/(reg['key']+'.blocks')).open('rb') as f:
            magic,num,lon,lat,e,n=struct.unpack('<4sI4d',f.read(40))
            b=np.fromfile(f,'<f4',num*10).reshape(-1,10)
        b=b[b[:,9]<=1]
        xy=b[:,:2].astype('f8')/[e,-n]+[lon,lat]
        where,mask,delta=project(xy)
        ids=np.flatnonzero(delta>.1)
        if not len(ids):continue
        old=altitude(xy[ids])
        new=np.maximum(old+delta[ids],0.)
        effective=new-np.maximum(old,0.)
        stats['changed']+=sum(effective>.25)
        stats['up2']+=sum(effective>2.)
        stats['cutroof']+=sum(new>b[ids,2]+b[ids,4]-2.)
        suspect=(new>b[ids,2]+b[ids,4]-2.)|(effective>1.9)
        unsafe=ids[suspect]
        flags[order[where[unsafe][mask[unsafe]]]]|=1
    return flags,stats

def encode_grades(nodes):
    width=(EAST-WEST)*R+1
    linear=(nodes[:,1].astype("i8")-SOUTH*R)*width+nodes[:,0]-WEST*R
    order=np.argsort(linear)
    if len(np.unique(linear))!=len(order):raise ValueError("Duplicate shore support")
    return HEADER.pack(b"SG01",WEST,SOUTH,EAST-WEST,NORTH-SOUTH,R,len(order))+b"".join(
        ENTRY.pack(int(linear[i]),int(nodes[i,2]),int(nodes[i,3])) for i in order)


def generate(source):
    db=land(source)
    segments=road_targets(db)
    points,before,after=build(db,segments)
    infrastructure,rail_count=fixed_cells(CITY,points,R)
    candidates=np.column_stack((points,before,after))[~infrastructure]
    buildings,stats=coast_supports(candidates)
    final=candidates[buildings==0]
    print("grade nodes",len(final),"rail exclusions",rail_count,
          "all infrastructure",int(infrastructure.sum()),"housing exclusions",int(buildings.sum()))
    return encode_grades(final)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source",type=Path,default=CACHE)
    parser.add_argument("--output",type=Path,default=DEFAULT)
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    payload=generate(args.source)
    if args.check:
        if payload!=args.output.read_bytes():raise ValueError("Outdated reclamation data")
    else:
        args.output.write_bytes(payload)


if __name__=="__main__":main()
