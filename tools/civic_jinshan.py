# SPDX-License-Identifier: GPL-3.0-or-later
"""Fuzhou Jinshan temple. OSM way 637730477 fixes the bounds and yaw.
The terrace, stone storeys and swept clay-tile eaves are photographic fits.
See docs/strait-bridge-survey.md for public references and uncertainties.
"""
from math import atan2, cos, degrees, floor, pi, sin
from random import Random

from civic_geometry import Site, PLAIN, STONE, TILE, TREE, band, loop, rect

OUTLINE=((119.2260039,26.0758520),(119.2261688,26.0758785),
         (119.2262118,26.0756268),(119.2260428,26.0756039))
PALE="c8b99d"
RED="95392c"
TILE_GREY="494746"


def roof(s,w,d,h,rise):
    """Three curved roof bands and rising corners, with a solid inner roof."""
    width=.5*w+.78
    depth=.5*d+.72
    def point(t,u,sign):
        # t covers the full length of the ridge and u runs from eave to ridge.
        corner=abs(t)**5
        height=h+.16+rise*(.49*u+.51*u*u)+corner*(.52-.24*u)
        return (t*(width-u*.54),height,sign*depth*(1.-u))
    s.solid(band(rect(w,d),h),band(rect(w-1.16,.46),h+rise+.19))
    for sign in [-1,1]:
        for k in range(10):
            t0=-1.+k*.2
            t1=t0+.2
            for a,b in ((0.,.25),(.25,.63),(.63,1.)):
                s.face([point(t0,a,sign),point(t1,a,sign),point(t1,b,sign),point(t0,b,sign)],TILE_GREY,TILE,up=True)
            a,b=point(t0,0.,sign),point(t1,0.,sign)
            s.face([a,b,(b[0],b[1]-.24,b[2]),(a[0],a[1]-.24,a[2])],RED)
            with s.detail():
                s.beam(a,b,.067,PALE,5)
        for u in [-1.,1.]:
            s.face([point(u,0.,sign),point(u,1.,sign),(u*(w*.5-.54),h,0.),(u*w*.5,h,sign*d*.5)],"803227")
            s.beam(point(u,0.,sign),point(u,1.,sign),.092,PALE,5)
    for k in range(10):
        a=point(-1.+k*.2,1.,1.)
        b=point(-.8+k*.2,1.,1.)
        s.beam(a,b,.117,"c3aa82",5)
    for side in [-1.,1.]:
        a=point(side,1.,1.)
        b=(a[0]+side*.47,a[1]+.49,0.)
        s.beam(a,b,.092,"d1be9a",5)


def hall(s,x,z,w,d,h,turn=0.):
    with s.at(x,0.,z,turn):
        s.box(0.,2.48+h*.5,0.,w,h,d,RED,PLAIN,solid=True)
        s.box(0.,2.64,0.,w+.18,.37,d+.18,"86796e",STONE)
        roof(s,w,d,2.48+h,1.13+.062*w)
        with s.detail():
            for a in [-1.,1.]:
                s.box(0.,2.48+h-.22,a*d*.5,w+.32,.37,.34,"522e23")
                for i in range(-3,4):
                    cx=i*w*.138
                    s.box(cx,2.54+h*.58,a*(d*.5+.026),w*.116,.945,.068,"462e24")
                    for j in [-1,0,1]:
                        s.box(cx+w*j*.032,2.54+h*.58,a*(d*.5+.079),.041,.89,.034,"ac8057")
                for j in range(-2,3):
                    s.tube(w*.224*j,2.47,a*(d*.5+.285),.106,h,"a33927",7)
                for j in [-1.,1.]:
                    s.tube(a*(w*.5+.231),2.47,j*.397*d,.104,h,"89362e",7)


def pagoda(s):
    # Seven separate diminishing octagonal stone stages. Collision is
    # formed from the same load-bearing rings in both viewing modes.
    s.tube(0,2.48,0,1.43,.54,"b29873",STONE,8,1.24,solid=True)
    y=3.02
    for k in range(7):
        h=1.22-k*.064
        r=1.09-.087*k
        s.tube(0,y,0,r,h*.78,"c9b080",STONE,8,r*.9,solid=True)
        s.tube(0,y+h*.78,0,r+.31,h*.22,"74624e",STONE,8,r-.02)
        with s.detail():
            for j in range(8):
                with s.at(angle=22.5+45*j):
                    s.box(.0,y+.43*h,r*.9,.23,.37*h,.04,"392d21")
        y+=h
    s.tube(0,y,0,.44,.683,"8f7350",STONE,8,.13)
    s.tube(0,y+.683,0,.092,.59,"b29865",STONE,8,.036)


def tree(s,x,z,seed):
    random=Random(seed)
    s.beam((x,1.6,z),(x+.53,7.48,z-.24),.37,"6d5040",6)
    for j in range(6):
        a=2.*pi*j/5.
        r=2.06 if not j else 1.68
        xx=x+(.22 if not j else 1.76*cos(a))
        zz=z+(.14 if not j else 1.82*sin(a))
        yy=9.48 if not j else 7.71+random.random()*1.15
        s.beam((x+.22,5.53,z),(xx,yy-.57,zz),.142,"674e41",5)
        c=random.choice(("384d29","526535","536a33","375933","43682b"))
        with s.at(xx,yy,zz,a*31.):
            outline=loop(r,r*1.08,7)
            belt=[(u,random.uniform(-.39,.38),v) for u,v in outline]
            apex=[(.52*u,1.13+random.random()*.68,.52*v) for u,v in outline]
            for k in range(7):
                n=(k+1)%7
                s.face([belt[k],belt[n],(0.,-1.52,0.)],"32492b",TREE,smooth=(0.,0.,0.))
                s.face([belt[k],apex[k],apex[n],belt[n]],c,TREE,smooth=(0.,0.,0.))
                s.face([apex[k],(0.,1.94,0.),apex[n]],c,TREE,smooth=(0.,0.,0.))


def jinshan():
    lon=sum(q[0] for q in OUTLINE)*.25
    lat=sum(q[1] for q in OUTLINE)*.25
    s=Site("fuzhou_jinshan_temple","金山寺",lat,lon,source=[637730477],near=1750.,far=11600.)
    corners=[s.local(y,x) for x,y in OUTLINE]
    dx=.5*(corners[1][0]+corners[2][0]-corners[0][0]-corners[3][0])
    dz=.5*(corners[1][1]+corners[2][1]-corners[0][1]-corners[3][1])
    with s.at(angle=degrees(atan2(dz,dx))):
        s.clearance(0.,0.,18.,29.)
        s.loft(band(rect(17.83,29.57),-5.),band(rect(16.62,28.09),2.47),
               "887764",STONE,roof="b9a486",solid=True)
        # East-facing stone landing, a flight of steps and the lower jetty.
        s.box(9.95,-.592,0.,4.76,3.02,27.07,"ac9c84",STONE,solid=True)
        s.box(9.41,-.582,14.18,6.23,3.02,2.34,"887866",STONE,solid=True)
        for k in range(12):
            s.box(8.33+.27*k,1.03-k*.069,10.95,.285,2.88-.139*k,2.51,"c6ae8c",STONE)
        s.volume(9.61,1.23,10.95,3.34,2.41,2.51)
        hall(s,-.47,-8.74,11.08,6.67,4.88)
        hall(s,-.47,8.88,10.74,6.59,3.91)
        for side in [-1.,1.]:hall(s,-.47+side*4.96,0.,9.32,3.18,3.26,90.)
        with s.at(-.47,0.,0.):pagoda(s)
        tree(s,-6.98,-9.64,6377)
        tree(s,-7.32,7.78,3047)
        tree(s,-5.22,-12.62,477)
        for side in [-1.,1.]:
            for height in [2.91,3.25]:
                s.box(0.,height,side*13.72,16.26,.073,.085,"dbd0b3")
                s.box(side*8.1,height,0.,.085,.073,27.42,"dbd0b3")
            with s.detail():
                for k in range(21):
                    s.box(side*8.1,2.96,-13.75+k*1.375,.168,1.04,.169,PALE,STONE)
                for k in range(11):
                    s.box(-7.46+k*1.492,2.96,side*13.72,.164,1.04,.168,PALE,STONE)
                for k in range(8):
                    s.box(side*8.74,.016,-12.+k*3.326,.21,4.87,.247,"75655a",STONE)
    return s
