# SPDX-License-Identifier: GPL-3.0-or-later
"""Walkways at the existing river crossings in and near Yongtai.

Positions and headings follow the packed road axes. The route data are
derived from OpenStreetMap contributors, ODbL. The architectural details
are local approximations documented in docs/roads-review29.md.
"""
from __future__ import annotations

import numpy as np

from road_levels import Crossing


# Key, name, latitude, longitude, heading, half deck length, total width
# (or zero when the source only supports a kerb), illumination tint.
CROSSINGS=(
    ("yt_nanmen","永泰人民大桥",25.86599,118.92931,40.74,57.5,30.,3),
    ("yt_jiefang","永泰城关大桥",25.864185,118.93684,172.08,112.5,21.5,0),
    ("yt_ruyi","如意大桥",25.868225,118.926712,49.56,67.,0.,2),
    ("yt_liuqi","刘岐大桥",25.861697,118.92655,157.45,102.,0.,0),
    ("yt_songkou","嵩口附近乡道过河桥",25.796957,118.633326,19.3,73.,0.,0),
    ("yt_liujiao","六角坑大桥",25.849276,118.912793,124.34,114.,0.,0),
)


def roof(shape,a,b,width,rise):
    # Traverse the roof along its slope with a short flat ridge. Each
    # end follows its own footway level. The contact polyhedron keeps
    # the same three corner-index bits used for the bridge towers.
    corners=[]
    for i in range(8):
        x,y,z=b if i&1 else a
        top=i&2
        dz=(.11 if top else width*.5)*(1. if i&4 else -1.)
        corners.append(shape.xyz([x,y+(rise if top else 0.),z+dz]))
    shape.result["hulls"].append(corners)
    shape.result["paint"].append(8)


def pavilion(shape,origin):
    # Square, double eaves over a timber frame. Turned-up hips are
    # trim on the same two tapered volumes. The opening remains clear.
    up=np.array([0.,1.,0.])
    for y,wide,h,neck in [(3.84,5.71,1.08,3.4),(5.28,4.68,1.98,.25)]:
        base=origin+up*y
        crown=base+up*h
        shape.strut(base,crown,wide,wide,8,neck/wide)
        for dx in (-1.,1.):
            for dz in (-1.,1.):
                axis=np.array([dx,0.,dz])
                lip=base+axis*wide*.5
                end=lip+axis*.35+up*.36
                shape.line(crown+axis*neck*.5,lip,.17,8)
                shape.line(lip,end,.15,8)
                side=base+np.array([dx*wide*.5,0.,0.])
                shape.line(side,lip,.103,4)
                shape.line(lip,base+np.array([0.,0.,dz*wide*.5]),.103,4)
                shape.light(lip-up*.12,.129,0)
    shape.strut(origin+4.8*up,origin+5.38*up,3.21,3.21,7)
    shape.strut(origin+7.15*up,origin+7.91*up,.32,.32,9,.16)
    for side in (-1.,1.):
        for t in (-1.,1.):
            post=origin+[2.09*side,0.,1.64*t]
            shape.strut(post,post+up*3.94,.266,.266,7)
            shape.strut(post,post+up*.33,.383,.383,9)


def gallery(shape,side,footway):
    up=np.array([0.,1.,0.])
    pavilions={6,18}
    for k,(a,b) in enumerate(zip(footway,footway[1:])):
        mid=(a+b)*.5
        if k in pavilions:
            pavilion(shape,mid)
        else:
            roof(shape,a+3.36*up,b+3.36*up,4.72,1.19)
            shape.line(a+4.58*up,b+4.58*up,.175,8)
        for sign in (-1.,1.):
            out=np.array([0.,0.,side*sign])
            # The post bases and upper beam are solids. The lanterns,
            # balusters and fascia details use the existing wire batch.
            start=a+out*1.54
            if k not in pavilions and k-1 not in pavilions:
                shape.strut(start,start+up*3.48,.231,.231,7)
                shape.strut(start,start+up*.36,.33,.33,9)
            shape.strut(start+up*3.16,b+out*1.54+up*3.16,.278,.45,7)
            shape.line(start+up*2.94,b+out*1.54+up*2.94,.057,4)
            shape.line(a+out*2.32+up*3.34,b+out*2.32+up*3.34,.162,8)
            if sign>0:
                shape.line(a+out*2.2+up*3.32,b+out*2.2+up*3.32,.073,3)
            if k not in pavilions and k-1 not in pavilions:
                for along in (-1.,1.):
                    a1=start+2.47*up
                    a2=start+2.96*up+[along*.56,0.,0.]
                    shape.line(a1,a2,.127,7)
            if (k%2==0 or k in pavilions) and sign>0:
                lantern=mid+out*1.63+up*2.53
                shape.line(lantern+up*.22,lantern+up*.5,.057,7)
                shape.line(lantern-up*.232,lantern+up*.215,.385,9)
                shape.light(lantern+out*.172,.164,3)
            if sign<0 and k%2==1:shape.light(mid+up*2.84,.239,0)
            for fraction in np.linspace(0.,1.,7,endpoint=False):
                stem=a+(b-a)*fraction+out*1.64
                shape.line(stem,stem+.96*up,.066,7)
            for level in (.23,.91):
                shape.line(start+up*level,b+out*1.54+up*level,.118,7)
    for sign in (-1.,1.):
        start=footway[-1]+[0.,0.,sign*1.54]
        shape.strut(start,start+up*3.48,.235,.235,7)
        shape.strut(start,start+up*.36,.33,.33,9)


def landing(shape,point,width,direction):
    # Carry a footpath back to the actual bank, without putting an
    # invisible retaining wall across the approach carriageway.
    from road_corridors import GRID
    from road_rivers import terrain
    at=shape.site
    coords=np.array([[0.,0.,.5*sign*width] for sign in (-1.,1.)])+point
    ends=coords+np.array([direction*8.9,0.,0.])
    q=(np.vstack((coords,ends))@at.frame)[:,::2]
    xy=q*GRID/at.metric+[(at.lon-119.)*GRID[0],(26.-at.lat)*GRID[1]]
    h=terrain(xy)
    low=min(h)-.8
    far=max(h[2:])+.118
    z=point[2]
    solid=[]
    for i in range(8):
        corner=bool(i&1)==(direction>0.)
        x=point[0]+(8.9*direction if corner else 0.)
        y=far if corner else point[1]
        solid.append(shape.xyz([x,y if i&2 else low,z+(.5 if i&4 else -.5)*width]))
    shape.result["hulls"].append(solid)
    shape.result["paint"].append(9)
    for side in (-1.,1.):
        q=point+[0.,.081,.469*side*width]
        shape.line(q,[point[0]+direction*8.9,far+.085,q[2]],.154,0)


def walkway(shape,extent,total,tint):
    up=np.array([0.,1.,0.])
    covered=shape.key=="yt_nanmen"
    bays=24 if covered else int(np.ceil(extent/5.))
    sample=np.linspace(-extent,extent,bays+1)
    for side in (-1.,1.):
        centre=[]
        width=[]
        for station in sample:
            offset,y,w=shape.cut(station)
            extra=max(.37,.5*total-w) if total else .385
            width.append(extra)
            centre.append(np.array([station,y+.189,offset+side*(w+extra*.5-.045)]))
        if covered:
            gallery(shape,side,centre)
        if total:
            landing(shape,centre[0],width[0],-1.)
            if not covered:landing(shape,centre[-1],width[-1],1.)
        for k,(a,b) in enumerate(zip(centre,centre[1:])):
            out=np.array([0.,0.,side])
            size=.5*(width[k]+width[k+1])
            # Precast edge of the footpath. Very narrow rural spans get
            # only a coping strip instead of a fictitious extra sidewalk.
            shape.strut(a-up*.31,b-up*.31,size+.081,.61,9)
            if total and k%2==0:
                # A diagonal bracket carries the overhung promenade
                # against the web. The opposite deck stays unobstructed.
                anchor=(a+b)*.5-up*.697
                shape.strut(anchor-out*(.53*size),anchor+out*.43*size,.275,.373,9,.67)
            outside_a=a+out*(.5*width[k]-.093)
            outside_b=b+out*(.5*width[k+1]-.093)
            shape.strut(outside_a+up*.53,outside_b+up*.53,.151,1.06,9)
            shape.line(outside_a+up*1.085,outside_b+up*1.085,.145,0)
            if tint:
                shape.line(outside_a-.31*up+out*.185,outside_b-.31*up+out*.185,.147,tint)
            if not covered:
                for t in np.linspace(0.,1.,5,endpoint=False):
                    p=outside_a*(1.-t)+outside_b*t+out*.08
                    shape.line(p,p+up*1.19,.125,0)
                if tint:
                    shape.light(outside_a+up*1.08,.162,tint)
                elif k%3==0:
                    shape.light(outside_a+up*.96,.116,0)


def districts(city,structure):
    for key,name,lat,lon,bearing,extent,wide,tint in CROSSINGS:
        site=Crossing(key,name,lat,lon,bearing,(-extent,extent),(-1.,1.),0.,1.,11.,extent+68.)
        instance=structure(city,site)
        walkway(instance,extent,wide,tint)
        if key=="yt_nanmen":
            from road_approach import approach
            approach(instance,city)
        instance.result["regional"]=True
        yield instance.result
