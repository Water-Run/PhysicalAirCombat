# SPDX-License-Identifier: GPL-3.0-or-later
"""Fit the east underpass and west at-grade connection at Nanmen.

OSM ways 242473865 / 1473291328 form a divided layer-1 bridge over
1077015130. There is no shared road node at that crossing. To the west,
242473883 and 1473291331 meet at node 9739705112 at ground level.
Source © OpenStreetMap contributors, ODbL. Local clearances are estimates.
"""
import struct
import zlib

import numpy as np
import street_pages

from road_corridors import GRID
from road_rivers import terrain


def geographic(site,xz):
    p=np.column_stack((xz[:,0],np.zeros(len(xz)),xz[:,1]))@site.frame
    return p[:,::2]*GRID/site.metric+[(site.lon-119.)*GRID[0],(26.-site.lat)*GRID[1]]


def anchors(site):
    # The public source contains an uninterrupted local road, not a
    # surveyed vertical profile. Sample its width and both entrances.
    x,z=np.meshgrid(np.linspace(55.4,62.8,19),np.linspace(-16.,16.,49))
    highest=float(terrain(geographic(site,np.stack((x.ravel(),z.ravel()),axis=1))).max())
    return np.ceil((highest+.937+4.35)*20.)/20.,highest


def fit(city,definition,nearby):
    from road_county import CROSSINGS
    key,name,lat,lon,bearing,extent,_,_=CROSSINGS[0]
    if key!="yt_nanmen":raise ValueError("Missing Nanmen control point")
    site=definition(key,name,lat,lon,bearing,(-extent,extent),(-1.,1.),0.,.937,12.,165.)
    result={}
    peak,ground=anchors(site)
    for zone,indices,sections in nearby(city,site):
        centres=sections[:,:,:2].mean(axis=2)
        axis=centres[:,1]-centres[:,0]
        mid=centres.mean(axis=1)
        use=(np.abs(mid[:,0])<77.)&(np.abs(mid[:,2])<8.)&(np.abs(axis[:,0])>8.)
        if not use.any():continue
        if zone!="yongtai" or int(use.sum())!=22:
            raise ValueError("Review Nanmen bridge stations")
        row=centres[use]
        desired=row[:,:,1].copy()
        # The west end retains its grade and the intersection elevation.
        # East of the crossing the original road reaches the higher bank.
        for side in [-1.,1.]:
            ids=np.flatnonzero(row[:,0,2]*side>0.)
            start=row[ids].reshape(-1,3)
            x,y,_=start[np.argmin(start[:,0])]
            t=np.clip((row[ids,:,0]-x)/(54.-x),0.,1.)
            desired[ids]=y+(peak-y)*t*t*(3.-2.*t)
        rise=desired-row[:,:,1]
        if rise.min()<-.01:raise ValueError("Unexpected bank reversal")
        bottom=sections[use,:,2:,1].mean(axis=2)
        more=np.maximum(0.,site.depth-(row[:,:,1]-bottom))*np.clip(rise/1.2,0.,1.)
        result[zone]=(indices[use],rise,more,np.zeros(use.sum(),bool))
    if not result:raise ValueError("Missing road to Nanmen")
    return site,result,{"key":key,"peak_m":peak,"lower_ground_m":round(ground,4),
                       "clearance_m":round(peak-.937-ground,4)}


def _line_mask(vertices,normals,mask,origin,axis,width):
    # Positive WL01 pavement faces always shade against the surface
    # normal computed in the shader. Carry a signed, normalized transverse
    # coordinate in the existing vertex normal for a painted junction cut.
    pts=vertices[mask][:,:,::2]
    d=np.sum((pts-np.asarray(origin))*np.asarray(axis),axis=2)/width
    encoded=np.stack((d*.25,np.ones_like(d),np.ones_like(d)),axis=2)
    normals[mask]=encoded/np.linalg.norm(encoded,axis=2)[:,:,None]


def tie_in(path,meta,site,peak):
    """Retain the two exact road ribbons and join them to the raised span."""
    out=bytearray()
    segments=0
    with street_pages.open_pages(path) as f:
        header=f.read(8)
        label,n=struct.unpack("<4sI",header)
        if label!=b"WL01":raise ValueError("Road archive missing")
        out+=header
        for _ in range(n):
            packet=f.read(24)
            x,z,nv,ni,raw,stored=struct.unpack("<iiIIII",packet)
            compressed=f.read(stored)
            buf=bytearray(zlib.decompress(compressed))
            vertices=np.frombuffer(buf,"<f4",3*nv).reshape(-1,4,3)
            normals=np.frombuffer(buf,"<f4",3*nv,12*nv).reshape(-1,4,3)
            uv=np.frombuffer(buf,"<f4",2*nv,32*nv).reshape(-1,4,2)
            pos=site.local(meta,vertices.astype(float))
            stations=pos.reshape(-1,2,2,3).mean(axis=2)
            centre=stations.mean(axis=1)
            x0,z0=centre[:,0],centre[:,2]
            tags=uv[:,0,0]
            width=tags%64.
            axis=stations[:,1]-stations[:,0]
            through=(tags>0.)&(np.abs(width-10.1)<.16)&(np.abs(axis[:,0])>7.)&(np.abs(z0)<11.)
            ramp=through&(x0>72.)&(x0<117.)
            main=through&(x0> -108.)&(x0< -71.)&(z0<0.)
            side=(tags>0.)&(np.abs(width-8.8)<.16)&(np.abs(x0+81.)<5.)&(z0< -8.)&(z0> -30.)
            if np.any(ramp|main|side):
                for k in np.flatnonzero(ramp):
                    for i in range(2):
                        x_at,y,_=stations[k,i]
                        if x_at<77.:new=peak
                        elif x_at<102.:new=peak-.32
                        else:new=y
                        vertices[k,2*i:2*i+2,1]=new
                    segments+=1
                _line_mask(pos,normals,main,[-81.35,-6.02],[.998,.064],4.52)
                _line_mask(pos,normals,side,[-81.35,-6.02],[-.112,.994],5.32)
                compressed=zlib.compress(buf,5)
                packet=struct.pack("<iiIIII",x,z,nv,ni,raw,len(compressed))
            out+=packet
            out+=compressed
    if segments!=4:raise ValueError(("Unexpected east approach",segments))
    street_pages.save(path,bytes(out))


def fill_body(shape,a,b,width,finish=9):
    # Tapered approach embankment. The upper face is aligned to the road
    # and the lower face sits entirely below the local terrain.
    corners=[]
    for i in range(8):
        p=(b if i&1 else a).copy()
        p[2]+=(.5 if i&4 else -.5)*width
        if not i&2:p[1]=36.
        corners.append(shape.xyz(p))
    shape.result["hulls"].append(corners)
    shape.result["paint"].append(finish)


def approach(shape,city):
    from road_lamps import road_pages
    site=shape.site
    items=[]
    up=np.asarray([0.,1.,0.])
    for xy,deck,ground,arc,tags in road_pages(city,"yongtai"):
        c=np.array([(site.lon-119.)*GRID[0],(26.-site.lat)*GRID[1]])
        local=(xy-c)*site.metric/GRID
        # Use the original edges, not an axis-aligned block across the
        # local road. Four convex bodies carry the arriving carriageways.
        p=np.empty((len(xy),4,3))
        p[:,:,::2]=local
        p[:,:,1]=np.repeat(deck,2,axis=1)
        p=p@site.frame.T
        mid=p.mean(axis=1)
        live=(mid[:,0]>72.)&(mid[:,0]<117.)&(np.abs(tags%64.-10.1)<.16)&(np.abs(mid[:,2])<11.)
        for q in p[live]:
            if q[0,0]>q[3,0]:q=q[[2,3,0,1]]
            if q[0,2]>q[1,2]:q=q[[1,0,3,2]]
            a=(q[0]+q[1])*.5
            b=(q[2]+q[3])*.5
            if b[0]-a[0]<16.:continue
            side=np.sign(a[2])
            items.append((side,a,b))
    if len(items)!=4:raise ValueError("Mismatched Nanmen ramp contacts")
    for sign in (-1.,1.):
        ordered=sorted([(a,b) for d,a,b in items if d==sign],key=lambda pair:pair[0][0])
        a,b=ordered[0]
        c=ordered[-1][1]
        for p,q in ordered:
            fill_body(shape,p-.13*up,q-.13*up,10.08,11)
            outer=np.array([0.,0.,sign*5.2])
            shape.strut(p+outer+.28*up,q+outer+.28*up,.268,.763,9)
        mouth=shape.cut(57.5)
        outer=mouth[0]+sign*(.5*mouth[2]+7.5-.045)
        first=np.array([57.5,mouth[1]+.19,outer])
        path=[first,a+[0.,.19,sign*7.],b+[0.,.19,sign*6.7],c+[0.,.12,sign*5.94]]
        for i,(left,right) in enumerate(zip(path,path[1:])):
            start=4.22-i*.81
            width=max(1.95,start-.77)
            if not i:
                shape.strut(left-up*.30,right-up*.30,start,.606,9,width/start)
            else:
                fill_body(shape,left,right,width+.34)
            edge=left+[0.,.29,sign*start*.45]
            stop=right+[0.,.29,sign*width*.45]
            shape.strut(edge,stop,.213,.649,9)
            shape.line(edge+up*.35,stop+up*.35,.157,0)
        # Flank walls instead of a downward-sloping solid across the
        # underpass. The open strip is bounded by x=53 and x=65 m.
        for x in (52.8,65.4):
            y=shape.cut(x)[1]
            z=sign*9.
            shape.strut([x,36.9,z],[x,y-.69,z],11.86,.86,9)

    # The west side tapers toward the divided road. Preserve a narrow
    # planted island bounded by the observed shoulder edges. Its width
    # and height vary at every station, including the nose at the fork.
    centres=[]
    for x in np.linspace(-133.,-80.,21):
        lo=-4.82+.1134*(x+70.52)+5.03+.09
        hi=4.89+.0257*(x+68.86)-5.03-.09
        if hi-lo<.13:continue
        centre=(lo+hi)*.5
        h=terrain(geographic(site,np.array([[x,centre]])))[0]
        centres.append((x,h+.163,lo,hi))
    for a,b in zip(centres,centres[1:]):
        body=[]
        for corner in range(8):
            x,h,lo,hi=b if corner&1 else a
            height=h if corner&2 else h-.35
            body.append(shape.xyz([x,height,hi if corner&4 else lo]))
        shape.result["hulls"].append(body)
        shape.result["paint"].append(12)
        for i in [2,3]:
            shape.line([a[0],a[1],a[i]],[b[0],b[1],b[i]],.138,0)
    for a,b in zip(centres[::2],centres[1::2]):
        if a[3]-a[2]>.9:
            edge=.5*(a[2]+a[3])
            shape.line([a[0],a[1]+.09,edge],[b[0],b[1]+.09,.5*(b[2]+b[3])],.35,10)
