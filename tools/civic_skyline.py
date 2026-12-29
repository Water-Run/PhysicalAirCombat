# SPDX-License-Identifier: GPL-3.0-or-later
"""Tapered curtain walls, mechanical floors and roof screens."""

from math import cos, sin, pi, tau, radians
from civic_geometry import (Site, band, loop, rect, OFFICE, STONE, WINDOW, PLAIN,
                            GLASS, LAMP, ROOF, CANOPY, LOUVRE, SCREEN, BEACON, PAVING)


def box_plinth(s,x,z,width,depth,h,finish="889bad",bands=3):
    y=s.earth(x,z)
    s.box(x,y+(h-6.)*.5,z,width,h+6.,depth,finish,GLASS,roof="9c9b95",roof_style=ROOF,solid=True)
    with s.detail():
        for k in range(1,bands+1):
            s.box(x,y+h*k/bands,z,width+.352,.38,depth+.352,"bfb9a4",CANOPY)
        for sign in [-1.,1.]:
            s.box(x,y+h-.68,z+sign*(depth*.5+.23),width,.203,.203,"f6b974",SCREEN)
        for i in range(-1,2):
            s.box(x+i*.246*width,y+h+.894,z-.174*depth,width*.103,1.73,depth*.193,"7e817b",LOUVRE)


def crown(s,ring,paint):
    for k,v in enumerate(ring):
        t=ring[(k+1)%len(ring)]
        s.beam(v,t,.459,paint,SCREEN)
        if k%(len(ring)//4)==0:
            x,y,z=v
            s.tube(x,y,z,.343,.53,"e32819",BEACON,6)


def icc_tower():
    # The quoted height is the curtain wall tip, above a lower occupied roof.
    s=Site("shenglong","福州升龙环球中心",26.061676,119.280775,
           source=[1417142918],near=3590.,far=28800.)
    s.clearance(0,0,122.,130.)
    s.paving(0,0,116.,119.,.089,"999895",PAVING,8.)
    with s.at(angle=-9.):
        box_plinth(s,7.,-36.,87.,18.,18.)
        box_plinth(s,41.,9.,19.,68.,18.)
        box_plinth(s,20.,14.,18.,7.,14.,bands=2)
        with s.at(-17.,0.,17.):
            def level(y):
                # Alternating lengths of the four corner facets.
                r=25.6-.008*y
                d=3.92+1.66*sin(y*.036)+1.3*y/280.
                p=[(-r+d,-r),(r-d,-r),(r-d*.27,-r+d*.27),
                   (r,-r+d),(r,r-d),(r-d*.27,r-d*.27),
                   (r-d,r),(-r+d,r),(-r+d*.27,r-d*.27),
                   (-r,r-d),(-r,-r+d),(-r+d*.27,-r+d*.27)]
                return band(p,y)
            levels=[-6.,16.5,57.,100.,105.5,149.,154.5,202.,207.5,249.,267.,280.]
            for i,y in enumerate(levels[:-1]):
                top=levels[i+1]
                banded=top-y<7.
                color="8eacb9" if y<245 else "9aabb6"
                style=GLASS if i==0 else OFFICE
                if banded or y>=249:style=LOUVRE
                a,b=level(y),level(top)
                s.loft(a,b,color,style,cap=top==280.,roof="797e81",roof_style=ROOF,solid=True)
                for j in [2,5,8,11]:
                    s.beam(a[j],b[j],.45,"8bbad0",SCREEN)
                if banded or y>=249.:
                    for j in range(0,12,3):s.beam(b[j],b[j+1],.206,"c9ddff",SCREEN)
            crown(s,level(280.),"9ec5f9")
            with s.detail():
                for i in range(4):
                    with s.at(angle=90*i):
                        for j in range(-7,8):
                            s.beam((j*2.37,249.,-23.867),(j*2.37,279.93,-23.475),
                                   .221,"d7e1ed",CANOPY)
                s.box(0,281.,0,19.,2.09,15.7,"8e9193",LOUVRE)
    return s


def twin_towers():
    s=Site("shimao","厦门世茂海峡大厦",24.438342,118.08370,
           source=[465113960,564921671,564921672],near=4400.,far=29900.)
    with s.at(angle=46.):
        s.clearance(0,0,235.,115.)
        s.paving(0,0,236.,104.,.107,"b0a899",PAVING,9.)
        box_plinth(s,0.,1.,196.,71.5,28.7,bands=7)
        box_plinth(s,12.,40.,104.,14.,19.,bands=4)
        for end in [-1.,1.]:
            box_plinth(s,end*97.,-4.,21.,59.,18.)
    for i,(lat,lon) in enumerate([(24.438847,118.083267),(24.437786,118.084341)]):
        x,z=s.local(lat,lon)
        s.clearance(x,z,62.,65.)
        with s.at(x,0.,z,-43.+180.*i):
            # The glazed sail has a fuller leading edge. A curved top
            # screen extends above the main 249-m roof to the 300-m crest.
            def contour(height):
                t=max(0.,height/249.)
                arc=loop(27.4-1.5*t,28.9-3.9*t,24,0.,.72)
                return [(a+1.5*t,height,b*(1.-a*.011)) for a,b in arc]
            def line(a,b,r,mode=SCREEN,color="abd7e8"):
                s.beam(a,b,r,color,mode)
            for y,top in zip([24.,63.,107.,111.,156.,197.,202.,228.],[63.,107.,111.,156.,197.,202.,228.,249.]):
                a,b=contour(y),contour(top)
                mode=OFFICE if top-y>6. else LOUVRE
                s.loft(a,b,"72a3b7",mode,cap=top==249.,solid=True)
                for j in (0,6,12,18):line(a[j],b[j],.513,SCREEN,"87cfef")
                if top in (111.,202.):
                    for j in range(24):line(b[j],b[(j+1)%24],.27)
                with s.detail():
                    for j in range(1,24,2):line(a[j],b[j],.157,CANOPY,"cfdadd")
            lower=contour(249.)
            rim=[]
            for k,(xx,_,zz) in enumerate(lower):
                rise=(.5+.5*cos(k*tau/24))**1.31
                rim.append((xx*.77+5.3,254.5+45.5*rise,zz*.76))
            s.join(lower,rim,"9bbbd3",LOUVRE)
            s.face(rim,"778591",ROOF,up=True)
            for k in range(0,24,2):
                s.beam(lower[k],rim[k],.37,"b7d5de",CANOPY)
            crown(s,rim,"bbe6f6")
            for k in range(0,24,2):
                j=(k+1)%24
                m=(k+2)%24
                s.solid([(0.,249.,0.),lower[k],lower[j],lower[m]],
                        [(5.3,277.,0.),rim[k],rim[j],rim[m]])
    return s

def highrise(key,title,lat,lon,width,depth,h,source,*,rotation=0.,slant=0.,cool=True):
    s=Site(key,title,lat,lon,source=source,near=3700.,far=28400.)
    with s.at(angle=rotation):
        s.clearance(0.,0.,width+12.,depth+11.)
        box_plinth(s,0.,0.,width+9.,depth+10.,17.,bands=4)
        edge="9ad8fc" if cool else "ffdb9b"
        def outline(y):
            p=loop((width*.5)*(1.-.027*y/h),(depth*.5)*(1.-.027*y/h),24,0.,.326)
            return [(x,y,z) for x,z in p]
        levels=[15.,h*.343,h*.369,h*.625,h*.652,h*.892]
        for i,(lo,hi) in enumerate(zip(levels,levels[1:])):
            a,b=outline(lo),outline(hi)
            mode=OFFICE if i%2==0 else LOUVRE
            s.loft(a,b,"698799" if cool else "8496a2",mode,cap=False,solid=True)
            for j in [3,9,15,21]:
                s.beam(a[j],b[j],.391,edge,SCREEN)
            if mode==LOUVRE:
                for j in range(len(b)):s.beam(b[j],b[(j+1)%len(b)],.297,edge,SCREEN)
            with s.detail():
                for j in range(0,24,2):
                    s.beam(a[j],b[j],.298,"b2beba",CANOPY)
        start=outline(levels[-1])
        roof=[(x,h-slant*(x/width+.5),z) for x,y,z in outline(h)]
        s.loft(start,roof,"a2b8bf",LOUVRE,solid=True,roof="969d98",roof_style=ROOF)
        crown(s,roof,edge)
        with s.detail():
            for i in range(0,len(start),2):
                s.beam(start[i],roof[i],.265,edge,SCREEN)
    return s


def skyline():
    return [
        icc_tower(),
        highrise("sandi","福州三迪联邦中心",26.059368,119.281003,47.7,51.2,240.8,
                 [1417142920],rotation=-8.,slant=16.,cool=False),
        twin_towers(),
        highrise("lufa","厦门绿发新时代广场",24.467548,118.070532,53.,54.,339.88,
                 [1387656050],rotation=12.,slant=3.4,cool=True)
    ]
