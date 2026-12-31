# SPDX-License-Identifier: GPL-3.0-or-later
"""Lift river decks out of the estimated riverbed without moving their ends.

Work on the network before splitting districts. Rigid road profiles and the
physical wet mask supply both the test and fitting data. Geometry is derived
from OpenStreetMap contributors (ODbL), not a survey of structural heights.
"""
from __future__ import annotations

import hashlib
import json
import struct

import numpy as np
import shards
from scipy.sparse.csgraph import connected_components, dijkstra
from scipy.spatial import cKDTree

from road_corridors import GRID, offsets


def wet_centres(city,xz):
    # In WT02 each row has an even number of wet-run boundaries. Adding
    # an extra slot for the right edge lets the whole strip be searched at
    # once without wrapping a wet run from one scan line onto the next.
    with (city/"metro.water").open("rb") as stream:
        mark,w,h,west,north,step=struct.unpack("<4sII3d",stream.read(36))
        if mark not in (b"WT02",b"WT03"):raise ValueError("Water contacts require WT02 or WT03")
        rows=np.fromfile(stream,"<u4",h+1)
        edge=np.fromfile(stream,"<u4" if mark==b"WT03" else "<u2")
    if rows[-1]!=len(edge) or (rows%2).any():raise ValueError("Partial water runs")
    ids=np.repeat(np.arange(h),np.diff(rows).astype(int))
    index=ids*(w+1)+edge
    x,z=np.floor((xz/GRID+[119.-west,north-26.])*step).astype(int).T
    valid=(x>=0)&(z>=0)&(x<w)&(z<h)
    return valid&(np.searchsorted(index,z*(w+1)+x,side="right")%2==1)


def network(city,registry,prior,spans):
    cells,skip,keys=[],[],[]
    for zone in registry:
        key=zone["key"]
        points=spans(city/(key+".spans"))[:,:24].reshape(-1,2,4,3)
        if not len(points):continue
        meta=json.loads((city/(key+".json")).read_text("utf8"))
        lat,lon=meta["origin"]
        shift,scale=offsets(lon,lat,*meta["scale"])
        p=points[:,:,:2].astype(float)
        p[:,:,:,::2]=p[:,:,:,::2]*scale+shift
        cells.append(p)
        keys.append((key,len(p)))
        fitted=np.zeros(len(p),bool)
        for record in prior.get(key,[]):fitted[record[0]]=True
        skip.append(fitted)
    return np.vstack(cells),np.concatenate(skip),keys



def terrain(xz):
    from civic_geometry import tile
    from strait_pages import WEST,EAST,SOUTH,NORTH
    points=xz.reshape(-1,2)
    lon,lat=119.+points[:,0]/GRID[0],26.-points[:,1]/GRID[1]
    address=lon.astype(int)*100+lat.astype(int)
    # A centreline reaching the map perimeter can put one shoulder
    # outside the elevation atlas. Match Terrain::surface there.
    result=np.zeros(len(points))
    for where in np.unique(address):
        col,row=divmod(where,100)
        if not (WEST<=col<EAST and SOUTH<=row<NORTH):continue
        f=tile(row,col)
        ids=address==where
        x=(lon[ids]-col)*(len(f)-1)
        y=(lat[ids]-row)*(len(f)-1)
        i,j=x.astype(int),y.astype(int)
        x-=i
        y-=j
        bottom=f[j,i]*(1.-x)+f[j,i+1]*x
        top=f[j+1,i]*(1.-x)+f[j+1,i+1]*x
        result[ids]=np.maximum(0.,bottom*(1.-y)+top*y)
    return result.reshape(xz.shape[:-1])


def check_banks(live,p,group,lift):
    # Test the same centre and shoulder stations as strait_contacts.
    # If the original abutment is already underground, preserving it
    # requires a local road cut, not a different bridge grade.
    use=np.flatnonzero(live[group]&(lift.max(axis=1)>.0001))
    t=np.linspace(0.,1.,5)[None,:,None,None]
    out=p[use,0,None]*(1.-t)+p[use,1,None]*t
    dy=lift[use,0,None]*(1.-t[:, :, 0,0])+lift[use,1,None]*t[:, :, 0,0]
    p0=out.mean(axis=2)
    lateral=(out[:,:,1]-out[:,:,0])*.45
    stations=np.stack((p0,p0-lateral,p0+lateral),axis=2)
    delta=stations[:,:,:,1]+dy[:,:,None]-terrain(stations[:,:,:,::2])
    centre=delta[:,:,0]
    shoulder=np.minimum(delta[:,:,1],delta[:,:,2])
    bad=(centre<-.0014)|((shoulder<-.0014)&(centre>.937))
    live[group[use[np.any(bad,axis=1)]]]=False


def overhead(city,mid,p,keys):
    # Return centres and conservative envelopes for adjacent decks, the
    # railway bed and platforms. Never move a landing out from under a
    # shade canopy or through a crossing at another elevation.
    coordinates=[mid]
    widths=[np.max(np.linalg.norm(p[:,:,0,::2]-p[:,:,1,::2],axis=2),axis=1)]
    with shards.stream(city,"railways.rls") as f:
        mark,n=struct.unpack("<4sI",f.read(8))
        if mark!=b"RR02":raise ValueError("Missing tracks")
        for _ in range(n):
            x,z,code,count=struct.unpack("<iiII",f.read(16))
            if (code&7) not in (0,1):
                f.seek(count*64,1)
                continue
            r=np.fromfile(f,"<f4",count*16).reshape(count,16)
            a=r[:,[3,7,11]]+np.array([(x+.5)*4000.,0.,(z+.5)*4000.])
            b=a+r[:,[2,6,10]]
            coordinates.append(np.stack((a,b),axis=1))
            widths.append(np.full(count,((code>>8)&4095)*.001+2.35))
    boxes=[]
    for key,_ in keys:
        with (city/(key+".blocks")).open("rb") as f:
            tag,count,lon,lat,east,north=struct.unpack("<4sI4d",f.read(40))
            rows=np.fromfile(f,"<f4",count*10).reshape(count,10)
        stop=rows[(rows[:,9]==3.)&(rows[:,7]==7.)]
        if not len(stop):continue
        shift,scale=offsets(lon,lat,east,north)
        boxes.append(stop[:,:2]*scale+shift)
    return (np.concatenate(coordinates), np.concatenate(widths),
            np.vstack(boxes) if boxes else np.empty((0,2)))



def parallel_orders(live,group,p,mid,rise,arc,lengths,edges):
    """Snap the grades of parallel carriageways together in the middle.

    Match a sample to the opposite road chord by perpendicular projection.
    Shared station coordinates may be different on the two digitized lanes.
    Fade the correction near the abutments to preserve both approaches.
    """
    use=np.flatnonzero(live[group])
    centres=mid[use].mean(axis=1)[:,::2]
    axis=mid[use,1,::2]-mid[use,0,::2]
    length=np.linalg.norm(axis,axis=1)
    width=np.linalg.norm(p[use,0,0,::2]-p[use,0,1,::2],axis=1)
    q=mid[use].reshape(-1,3)
    near=cKDTree(q[:,::2]).sparse_distance_matrix(cKDTree(centres),27.,output_type="coo_matrix")
    a,b=near.row,near.col
    same=group[use[a//2]]==group[use[b]]
    a,b=a[~same],b[~same]
    if not len(a):return 0
    unit=axis/np.maximum(.001,length[:,None])
    aligned=np.abs(np.sum(unit[a//2]*unit[b],axis=1))>.978
    delta=q[a,::2]-centres[b]
    u=np.sum(delta*unit[b],axis=1)/np.maximum(.001,length[b])
    offset=np.linalg.norm(delta-u[:,None]*axis[b],axis=1)
    edge=offset-.5*(width[a//2]+width[b])
    keep=aligned&(np.abs(u)<.514)&(offset>2.)&(edge<4.8)&(edge>-4.)
    a,b,u,offset=a[keep],b[keep],u[keep],offset[keep]
    if not len(a):return 0
    first,second=edges[use[b]].T
    ids=edges[use].reshape(-1)[a]
    key=np.lexsort((offset,ids))
    k=key[np.r_[True,np.diff(ids[key])>0]]
    own=ids[k]
    source=use[a[k]//2]
    other=use[b[k]]
    s=.5-np.clip(u[k],-.5,.5)
    def interp(data):
        return s*data[first[k]]+(1.-s)*data[second[k]]
    old=mid[other,0,1]*s+mid[other,1,1]*(1.-s)
    other_height=old+interp(rise)
    height=q[a[k],1]+rise[own]
    dx=lengths[group[source]]
    gate=np.minimum(arc[own],dx-arc[own])
    gate=np.minimum(gate,np.minimum(interp(arc),lengths[group[other]]-interp(arc)))
    r=np.clip(gate/np.clip(dx*.25,18.,90.),0.,1.)
    valid=(np.abs(q[a[k],1]-old)<3.5)&(np.abs(other_height-height)<2.75)
    amount=.5*r*r*(3.-2.*r)*valid
    rise[own]=np.maximum(0.,rise[own]+amount*(other_height-height))
    return int(np.sum(amount>0.))


def check_crossings(city,live,p,mid,group,proposal,keys):
    line,width,stops=overhead(city,mid,p,keys)
    centre=line.mean(axis=1)[:,::2]
    normal=line[:,1,::2]-line[:,0,::2]
    segment=np.linalg.norm(normal,axis=1)
    radius=.5*np.hypot(segment,width)
    ids=np.flatnonzero(live[group])
    near=cKDTree(stops).query(centre[ids],distance_upper_bound=43.)[0]
    live[group[ids[np.isfinite(near)]]]=False
    # Query centre lines in a padded radius, then project onto the same
    # plane as the traffic deck. Adjacent lanes at the same level are
    # not grade separations. Avoid altering only one lane of a pair.
    road_count=len(mid)
    owner=np.full(len(line),-1)
    owner[:road_count]=group
    top=np.maximum(mid[:,:,1],proposal)
    after=line[:,:,1].copy()
    after[ids]=top[ids]
    contacts=cKDTree(centre[ids]).sparse_distance_matrix(
        cKDTree(centre),float(radius.max()+radius[ids].max()+1.),output_type="coo_matrix")
    a,b=ids[contacts.row],contacts.col
    nearby=(contacts.data<radius[a]+radius[b]+1.)&(owner[a]!=owner[b])
    a,b=a[nearby],b[nearby]
    heading=normal/np.maximum(.001,segment[:,None])
    parallel=(owner[b]>=0)&(np.abs(np.sum(heading[a]*heading[b],axis=1))>.966)
    # Endpoint and midpoint sampling, with an extra allowance for skew.
    for t in (0.,.5,1.):
        ray=line[a,0,::2]+t*normal[a]-centre[b]
        u=np.clip(np.sum(ray*normal[b],axis=1)/np.maximum(.001,segment[b]**2),-.5,.5)
        distance=np.linalg.norm(ray-u[:,None]*normal[b],axis=1)
        contact=distance<.5*(width[a]+width[b])-.24
        y=line[b,0,1]*(.5-u)+line[b,1,1]*(.5+u)
        base=line[a,0,1]*(1.-t)+line[a,1,1]*t
        raised=after[a,0]*(1.-t)+after[a,1]*t
        lateral=np.abs(ray[:,0]*heading[b,1]-ray[:,1]*heading[b,0])
        lane=parallel&(lateral>1.95)&(np.abs(base-y)<3.5)
        conflict=contact&~lane&(y>base+.92)&(y<raised+6.1)&(raised>base+.08)
        live[group[a[conflict]]]=False
    # When only one half passes terrain/clearance checks, a changed
    # profile must not diverge from an adjacent deck it almost touched.
    use=parallel&(np.abs(line[a,:,1].mean(axis=1)-line[b,:,1].mean(axis=1))<3.5)
    a,b=a[use],b[use]
    ray=centre[a]-centre[b]
    u=np.sum(ray*normal[b],axis=1)/np.maximum(.001,segment[b]**2)
    gap=np.linalg.norm(ray-u[:,None]*normal[b],axis=1)-.5*(width[a]+width[b])
    overlap=(np.abs(u)<=.53)&(gap<1.1)
    a,b=a[overlap],b[overlap]
    u=u[overlap]
    base=mid[a,:,1].mean(axis=1)
    y=mid[b,0,1]*(.5-u)+mid[b,1,1]*(.5+u)
    alt_b=after[b,0]*(.5-u)+after[b,1]*(.5+u)
    raised=after[a].mean(axis=1)
    while True:
        mismatch=np.abs(raised-np.where(live[owner[b]],alt_b,y))
        split=live[group[a]]&(mismatch>np.maximum(2.1,np.abs(base-y)+.55))
        if not split.any():break
        live[group[a[split]]]=False


def fit_rivers(city,registry,prior,spans,weld,intervals,ends_override):
    p,skip,keys=network(city,registry,prior,spans)
    mid=p.mean(axis=2)
    centres=mid.mean(axis=1)
    wt=wet_centres(city,centres[:,::2])
    vertices,edges,degree,graph=weld(mid)
    n,root=connected_components(graph,directed=False)
    group=root[edges[:,0]]
    tips=np.flatnonzero(degree==1)
    active=(np.bincount(root[tips],minlength=n)==2)
    active[root[degree>2]]=False
    active[group[skip]]=False
    # A single wet pixel may be a ditch or pond rather than a river.
    water=np.bincount(group[wt],minlength=n)>=2
    active&=np.bincount(group,minlength=n)>=4
    ends=tips[active[root[tips]]]
    ends=ends[np.argsort(root[ends],kind="stable")].reshape(-1,2)
    # Station each detached span from one of its own abutments.
    arc=dijkstra(graph,directed=False,indices=ends[:,0],min_only=True)
    dist=arc[ends[:,1]]
    a,b=vertices[ends,1].T
    dx=np.linalg.norm((vertices[ends[:,0]]-vertices[ends[:,1]])[:,::2],axis=1)
    choose=(dx>=46.)&(dist<910.)&(dx>.9*dist)&(np.abs(a-b)<dist*.055)
    pair=ends[choose]
    live=np.zeros(n,bool)
    live[root[pair[:,0]]]=True
    # Interpolate the existing end levels first. Add a shallow, smooth
    # camber, reducing it on asymmetrical banks so grades stay gentle.
    u=np.flatnonzero(live[root])
    lengths=np.ones(n)
    lengths[root[pair[:,0]]]=arc[pair[:,1]]
    sizes=lengths[root[u]]
    anchor=np.zeros((n,2))
    anchor[root[pair[:,0]]]=vertices[pair,1]
    h0,h1=anchor[root[u]].T
    t=arc[u]/sizes
    direct=h0+t*(h1-h0)
    crown=np.clip(.25*(.065*sizes-np.abs(h1-h0)),0.,np.minimum(1.7,sizes*.006))
    old=vertices[:,1]
    rise=np.zeros(len(vertices))
    rise[u]=np.maximum(0.,direct+4.*crown*t*(1.-t)-old[u])
    rise[tips]=0.
    sag=np.zeros(n)
    np.maximum.at(sag,root[u],direct-old[u])
    # An elevated road over a tributary or a steep ravine also needs a
    # continuous grade when a narrow waterway has no raster coverage.
    ravine=(lengths>=165.)&(sag>=np.maximum(4.,lengths*.014))
    live&=(water|ravine)&(sag>.55)&(sag<np.minimum(86.,np.maximum(16.,lengths*.152)))
    aligned=parallel_orders(live,group,p,mid,rise,arc,lengths,edges)
    run=np.linalg.norm(mid[:,1,::2]-mid[:,0,::2],axis=1)
    before=np.abs(mid[:,1,1]-mid[:,0,1])/np.maximum(run,.001)
    proposal=mid[:,:,1]+rise[edges]
    after=np.abs(proposal[:,1]-proposal[:,0])/np.maximum(run,.001)
    # Do not reduce existing headroom on approaches or truncate the ends
    # to meet the slope target. Leave ambiguous profiles for inspection.
    steep=np.zeros(n)
    result=np.zeros(n)
    np.maximum.at(steep,group,before)
    np.maximum.at(result,group,after)
    live&=(result<.082)&(result<steep*.94)
    print("Linear runs",int(active.sum()),"eligible",int(live.sum()),"chords",int(live[group].sum()),flush=True)

    check_banks(live,p,group,rise[edges])
    check_crossings(city,live,p,mid,group,proposal,keys)
    # Locally surveyed ties that continue to an elevated approach are
    # governed by their own landing, not by an abutment at the old seam.
    offset=0
    for name,size in keys:
        if name in ends_override:
            live[group[offset+ends_override[name][0]]]=False
        offset+=size
    stats={"eligible":int(active.sum()),"runs":int(live.sum()),"over_water":int((live&water).sum())}
    chosen=live[group]
    stats["chords"]=int(chosen.sum())
    stats["parallel_samples"]=aligned
    stats["wet_chords"]=int((wt&chosen).sum())
    stats["maximum_raise_m"]=round(float(np.max(rise[live[root]])),3)
    stats["grade_before"]=np.round(np.quantile(before[chosen],[.5,.95,1.]),5).tolist()
    stats["grade_after"]=np.round(np.quantile(after[chosen],[.5,.95,1.]),5).tolist()
    stats["steep_before"]=int(np.sum(live&(steep>.10)))
    stats["districts"]={}
    stats["routes"]={}
    # Store the original terminal positions at millimetre resolution.
    # The packaged data must reconstruct those exact abutments even when
    # an entire reach crosses into another district.
    tips=vertices[(degree==1)&live[root]]
    fixed=np.rint(tips*1000.).astype("<i8")
    fixed=fixed[np.lexsort((fixed[:,1],fixed[:,2],fixed[:,0]))]
    stats["ends_sha256"]=hashlib.sha256(fixed.tobytes()).hexdigest()
    lift=rise[edges]
    changed=chosen&(lift.max(axis=1)>.0001)
    out={}
    start=0
    for key,size in keys:
        take=slice(start,start+size)
        route=np.flatnonzero(chosen[take])
        if len(route):stats["routes"][key]=intervals(route)
        use=np.flatnonzero(changed[take])
        if len(use):
            heights=lift[take][use]
            # Preserve girder depth, pier count and the relative order
            # of all non-transport features and replacement building IDs.
            out[key]=(use,heights,np.zeros_like(heights),np.zeros(len(use),bool))
            stats["districts"][key]=int(len(use))
        start+=size
    return out,stats
