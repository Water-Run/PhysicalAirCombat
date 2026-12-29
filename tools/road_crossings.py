# SPDX-License-Identifier: GPL-3.0-or-later
"""Additional river and estuary superstructures in the strait region.

The bridge profiles define the surface and the clear opening. All structures
are built in their measured road frame, not in a camera-dependent frame.
Engineering references, geometry sources and estimates: docs/roads-review29.md.
"""
from __future__ import annotations

import numpy as np

from road_corridors import GRID
from road_rivers import terrain


UP=np.array([0.,1.,0.])


def bed(site,x,z):
    # The bottom of the foundation can extend below the sampled shore.
    # The terrain is an elevation field, not a survey of the riverbed.
    local=np.array([x,0.,z])@site.frame
    origin=[(site.lon-119.)*GRID[0],(26.-site.lat)*GRID[1]]
    return float(terrain((local[None,::2]*GRID/site.metric)+origin)[0])


def edges(shape,length,extension,section=11.,accent=0):
    # Shoulders follow the actual curved chord, including the offset
    # between digitized directions on the approaches.
    samples=np.linspace(-length,length,int(np.ceil(2.*length/section))+1)
    stations=[]
    for x in samples:
        mid,top,w=shape.cut(x)
        stations.append((x,mid,top,w))
    for s in (-1.,1.):
        prev=None
        for k,(x,mid,y,w) in enumerate(stations):
            pt=np.array([x,y-.29,mid+s*(w+.5*extension-.104)])
            if prev is not None:
                shape.strut(prev,pt,extension+.31,.715,9)
                lip=np.array([0.,.45,s*(extension*.5-.024)])
                shape.strut(prev+lip,pt+lip,.285,.783,9)
                rim=np.array([0.,.92,s*(extension*.5-.08)])
                shape.line(prev+rim,pt+rim,.125,0)
                shape.line(prev+lip-.69*UP,pt+lip-.69*UP,.213,accent)
                if k%2:
                    shape.light(pt+rim,.221,0)
            prev=pt


def hammerhead(shape,x,arm=1.,width=3.31,shield=False):
    centre,y,w=shape.cut(x)
    z0=centre-w-arm
    z1=centre+w+arm
    contact=y-shape.site.depth+.04
    # A full-width crosshead bears on a pair of tapered shafts. Couple
    # the collar to the footing, never to a fixed distance below the deck.
    cap=min(2.18,width*.55)
    shape.strut([x,contact-.5*cap,z0],[x,contact-.5*cap,z1],width*1.31,cap,0)
    for side in (-1.,1.):
        z=centre+side*w*.58
        base=bed(shape.site,x,z)
        a=np.array([x,base-.83,z])
        b=np.array([x,contact-.88*cap,z])
        if b[1]<=a[1]:raise ValueError((shape.key,x,"Buried beam"))
        shape.reserve(x,z,width*1.72,width*1.82)
        shape.strut(a,b,width*1.38,width,0,.88)
        shape.strut(a-.69*UP,a+1.9*UP,width*1.83,width*1.71,0)
        if shield:
            shape.strut(a+1.12*UP,a+2.45*UP,width*1.98,width*1.85,10)
        for sign in (-1.,1.):
            q=np.array([x+width*.504*sign,contact-.7*cap,z])
            shape.line(q,q-UP*min(5.3,(b[1]-a[1])*.76),.286,4)


def h_frame(shape,span,back,top,outer,pagoda=False):
    # The bottom transverse beam is below the road. The two upper beams
    # sit above the through lanes, retaining the open middle of the gate.
    for sign in (-1.,1.):
        x=sign*span*.5
        c,y,w=shape.cut(x)
        side_width=max(outer,w+3.34)
        sill=y-shape.site.depth-1.43
        for offset in (-1.,1.):
            z=c+offset*side_width
            foot=bed(shape.site,x,z)
            shape.reserve(x,z,10.3,8.14)
            shape.strut([x,foot-1.3,z],[x,foot+1.62,z],8.,10.,0)
            shape.strut([x,foot+.22,z],[x,y,z],4.62,6.78,0,.957)
            shape.strut([x,y,z],[x,top,z],4.32,6.43,0,.83)
            shape.beacon([x,top+.79,z])
            for face in (-1.,1.):
                contour=z+offset*1.81
                shape.line([x+face*2.99,y+.19,contour],[x+face*2.52,top-.82,contour],.311,4)
            for direction,extent in [(-sign,span*.5-5.),(sign,back)]:
                count=14 if pagoda else 15
                for k in range(count):
                    u=(k+.5)/count
                    at=x+extent*direction*(.126+.874*u)
                    a=[x+2.74*direction,y+18.+u*(top-y-25.),z]
                    anchor=shape.attach(at,offset,.75)
                    anchor[2]+=offset*1.19
                    shape.line(a,anchor,.184,1)
        for y0,depth,thickness in ((sill,5.88,3.12),(y+.42*(top-y),4.18,3.54),(top-4.33,5.8,3.39)):
            shape.strut([x,y0,c-side_width],[x,y0,c+side_width],depth,thickness,0)
        if pagoda:
            # Local memorial-arch styling above the rectangular H frame.
            upper=top-2.34
            shape.strut([x,upper,c-side_width-3.8],[x,upper,c+side_width+3.8],6.7,1.49,0)
            for face in (-1.,1.):
                for side in (-1.,1.):
                    v=np.array([x+face*3.37,upper+.84,c])
                    cap=v+[0.,.24,side*(side_width+1.55)]
                    shape.line(v,cap,.347,3)
                    shape.line(cap,cap+[0.,1.08,side*2.61],.379,3)
                    shape.line(v-3.75*UP,cap-3.75*UP,.225,3)
        else:
            for face in (-1.,1.):
                shape.line([x+face*2.93,top-3.91,c-side_width],[x+face*2.93,top-3.91,c+side_width],.35,4)


def open_spandrel(shape,half,span,width,lamp):
    # A hollow, bifurcated pier at each side of the main opening.
    for bank in (-1.,1.):
        x=half*bank
        mid,y,w=shape.cut(x)
        for side in (-1.,1.):
            z=mid+side*w*.672
            base=bed(shape.site,x,z)
            toe=np.array([x,base-1.63,z])
            neck=np.array([x,base+(y-base)*.47,z])
            shape.strut(toe,toe+UP*3.56,width*2.24,width*2.03,0)
            shape.strut(toe+UP,neck,width*1.27,width,0,.93)
            shape.reserve(x,z,width*2.03,width*2.25)
            for direction in (-1.,1.):
                # Curved shoulder under the deck. Interpolate to the
                # underside from the actual traffic elevations.
                end=x+direction*span
                centre,level,outer=shape.cut(end)
                target=np.array([end,level-shape.site.depth-.1,centre+side*outer*.672])
                start=neck
                for t in np.linspace(.2,1.,5):
                    at=neck+(target-neck)*t
                    at[1]=neck[1]+(target[1]-neck[1])*(1.-(1.-t)**2)
                    depth=width*(.68-.35*t)
                    shape.strut(start,at,width*.84,depth,0,.96)
                    lip=np.array([0.,0.,side*width*.44])
                    shape.line(start+lip,at+lip,.315,lamp)
                    start=at
        shape.strut([x,y-shape.site.depth-1.06,mid-w],[x,y-shape.site.depth-1.06,mid+w],width*1.07,2.13,0)


def build(shape):
    key=shape.key
    if key=="kuipu":
        h_frame(shape,270.,114.,113.,18.54,True)
        edges(shape,254.,3.85,13.,3)
    elif key=="sanjiang":
        open_spandrel(shape,121.,50.,7.12,2)
        edges(shape,242.,4.42,15.,2)
    elif key=="youxizhou":
        open_spandrel(shape,76.,28.,4.42,3)
        edges(shape,164.,2.78,13.,3)
    elif key=="fuzhou_jiefang":
        for x in (-104.,-42.5,42.5,104.):hammerhead(shape,x,1.6,3.04)
        edges(shape,151.,1.96,9.,4)
        # Five paired ribs follow the measured roadway on both banks.
        # Rise and spacing of the hangers are fitted to the river views.
        for start,end,rise in [(-151.,-104.,5.4),(-104.,-42.5,7.6),
                               (-42.5,42.5,11.8),(42.5,104.,7.6),(104.,151.,5.4)]:
            for side in (-1.,1.):
                old=None
                for j,t in enumerate(np.linspace(0.,1.,17)):
                    x=start+t*(end-start)
                    mid,y,width=shape.cut(float(x))
                    z=mid+side*(width+.41)
                    foot=np.array([x,y+.24,z])
                    top=foot+UP*(4.*rise*t*(1.-t))
                    if old is not None:
                        shape.strut(old,top,.426,.597,0)
                        shape.line(old+UP*.34,top+UP*.34,.113,3)
                    if j%2==0 and j not in (0,16):
                        shape.line(foot,top,.143,0)
                    old=top
    elif key=="minjiang":
        for x in (-125.,-75.,-25.,25.,75.,125.):hammerhead(shape,x,1.1,3.)
        edges(shape,131.,1.47,13.)
    elif key=="jinshan":
        for x in (-55.,55.):hammerhead(shape,x,1.9,4.34)
        edges(shape,162.,1.72,12.,3)
    elif key=="xiazhang_north":
        shape.twin_stays(780.,(317.,317.),(227.,227.),23,False)
        for x in [-620.,620.]:hammerhead(shape,x,1.3,5.21,True)
        edges(shape,705.,1.78,24.,0)
    elif key=="xiazhang_south":
        h_frame(shape,300.,130.,137.,18.86)
        edges(shape,282.,1.55,14.)
    elif key in ("xiamen","xinglin","jimei"):
        gap={"xinglin":55.,"xiamen":52.,"jimei":105.}[key]
        for x in [-gap,0.,gap]:hammerhead(shape,x,1.4,3.44,True)
        edges(shape,shape.site.opening[1]+1.,1.1,10.,0)
    elif key in ("xiangan","xiangan_west","xiangan_east"):
        from road_channels import channel
        channel(shape)
    else:
        raise ValueError("No physical bridge configuration "+key)
