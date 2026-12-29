# SPDX-License-Identifier: GPL-3.0-or-later
"""Gulangyu's seafront residence and Bagua Mansion.

The measured coastal footprint runs onto a low rocky promontory. Use a
real masonry footing below its damp-proof basement. The prior generic
extrusion would otherwise present an office block balanced on the beach.
"""
from math import cos, sin, pi
from pathlib import Path
import json
from random import Random

import shapely as sp

from civic_geometry import (Site, band, rect, loop, WALL, PLAIN, TILE, STONE, BRICK,
                            GLASS, WINDOW)
from civic_gulou import solid_floor, mapped
from civic_streets import clip_streets, clear_water


def octagonal_dome(s,start,rise,radius):
    """Eight shallow barrel facets over a raised octagonal clerestory."""
    base=loop(radius,radius,8,pi/8)
    s.loft(band(base,start),band(base,start+rise*.29),"ad633e",BRICK,solid=True)
    for k in range(8):
        with s.at(angle=k*45.):
            s.box(radius*.927,start+rise*.146,0.,.36,rise*.23,radius*.45,"436173",GLASS)
            s.box(radius*.947,start+rise*.28,0.,.51,.41,radius*.61,"dec497",WALL)
            for sign in (-1.,1.):
                s.box(radius*.934,start+rise*.151,radius*.267*sign,.53,rise*.26,.59,"e6d0ad",STONE)
    lower=band(loop(radius*1.06,radius*1.06,8,pi/8),start+rise*.293)
    for j in range(8):
        p=(j+1)*pi/17.36
        width=radius*1.055*cos(p)
        top=band(loop(width,width,8,pi/8),start+rise*(.294+.71*sin(p)))
        s.loft(lower,top,"a04530",TILE,cap=j==7,solid=True)
        with s.detail():
            for i in range(8):
                s.beam(lower[i],top[i],.133,"d18258",PLAIN)
        lower=top
    s.tube(0.,start+rise-.21,0.,1.14,.84,"935134",WALL,8,.42,True)
    s.tube(0.,start+rise+.6,0.,.13,1.43,"845a43",PLAIN,6,.054)


def mansion(banyan):
    s=Site("bagua","鼓浪屿八卦楼与管风琴艺术中心",24.4501268,118.0632434,
           source=[164652578,642501167],near=1510.,far=13900.)
    # Main building. Set the terrace above the crest, taking the uphill
    # and downhill corners into account at both sides of the footprint.
    with s.at(angle=45.05):
        width,depth=43.16,32.71
        s.clearance(0.,0.,51.2,42.5)
        high=max(s.earth(a,b) for a,b in rect(width,depth))+.37
        base=min(s.earth(a,b) for a,b in rect(48.1,39.3))-1.21
        s.box(0.,(high+base)*.5,0.,47.2,high-base,36.4,"9e927f",STONE,
              roof="bea585",solid=True,floor=True)
        with s.at(y=high):
            s.box(0.,6.44,0.,width,12.94,depth,"d7ab78",WINDOW,roof="a86741",solid=True)
            for j in range(4):
                s.box(0.,.12+j*4.29,0.,width+.74,.39,depth+.74,"efe0be",WALL)
            for side in range(4):
                with s.at(angle=side*90.):
                    face=(depth if side%2==0 else width)*.5
                    span=(width if side%2==0 else depth)
                    # Deep Tuscan colonnade, projecting from the central bay.
                    s.box(0.,.26,face+1.3,span*.676,.74,4.88,"cfb893",STONE,solid=True)
                    s.box(0.,11.73,face+1.33,span*.693,1.52,4.78,"eed7ad",STONE,solid=True,floor=True)
                    for k in range(6):
                        u=(k-2.5)*span*.122
                        s.tube(u,.21,face+3.16,.522,11.2,"e1d1b0",STONE,8,.413)
                        s.volume(u,5.72,face+3.16,.84,11.47,.84)
                        s.box(u,.61,face+3.16,1.35,.79,1.35,"d7be94",STONE)
                        s.box(u,10.86,face+3.16,1.36,.53,1.36,"e6d4ad",STONE)
                    for k in (-1.,1.):
                        s.box(k*span*.43,6.51,face+.2,span*.123,13.01,2.14,
                              "dfc29a",WINDOW,roof="9f5236",solid=True)
            s.loft(band(rect(width+.81,depth+.69),13.1),band(rect(29.7,23.1),15.22),
                   "a35636",TILE,roof="b16b46",solid=True)
            s.loft(band(loop(14.2,12.65,8,pi/8),15.17),
                   band(loop(11.81,10.66,8,pi/8),16.82),"d7ae7e",WALL,solid=True)
            octagonal_dome(s,16.78,12.35,9.07)
        for side in (-1.,1.):
            for j in range(7):
                x=j-3
                banyan(s,x*8.26,side*25.9,1.61,j+114)
    # The pipe-organ centre is below the hill, not part of the dome.
    x,z=s.local(24.4510653,118.0638624)
    with s.at(x,s.earth(x,z),z,-23.4):
        s.clearance(0.,0.,42.9,21.4)
        s.box(0.,2.72,0.,39.72,14.05,18.62,"bc8464",WINDOW,roof="a95338",solid=True)
        s.loft(band(rect(40.61,19.57),9.75),band(rect(36.45,.59),13.5),"9b5238",TILE,solid=True)
        for k in (-1.,1.):
            s.box(k*16.2,3.71,4.71,5.61,12.06,10.55,"e4ceb0",WINDOW,solid=True)
    s.path([(7.,-25.),(23.,-38.),(39.,-47.),(61.,-58.),(62.,-80.),(52.,-90.)],2.06,.1,"a69783")
    for i in range(11):banyan(s,23.+i*3.82,-44.-i*5.38,1.32,i)
    # Nearby measured plans in the heritage district used generic high-rise
    # priors in the base survey. Keep each plan and any explicit storey count.
    data=json.loads(Path(__file__).with_name("gulangyu.json").read_text("utf8"))
    for record in data["lots"]:
        poly=sp.Polygon(record["geom"])
        if not poly.is_valid or poly.distance(sp.Point(0.,0.))<21.:continue
        if poly.distance(sp.Point(x,z))<13.:continue
        number=record["way"]
        levels=record["levels"]
        floors=int(levels) if levels.isdecimal() and int(levels)>0 else (2+number%2)
        height=min(68.,3.53*floors)
        roof=("a85e44","965336","b35d42","a2563c","776d61")[number%5]
        wall=("e0ccad","d6b38a","d7c8ad","b97860")[number%4]
        mapped(s,number,height,wall,WINDOW,roof=roof,cornice=3.53,vertices=record["geom"])
    clear_water(s)
    clip_streets(s,289)
    return s


def seaside_villa(banyan):
    s=Site("guanhai","鼓浪屿观海别墅与礁石码头",24.4401562,118.0662202,
           source=[1243692631,11559674569],near=1260.,far=8170.)
    stone=[(-14.8,-26.8),(-20.5,26.8),(-9.4,22.9),(16.1,25.2),(20.5,-12.),(5.5,-24.7)]
    footprint=sp.orient_polygons(sp.Polygon(stone))
    s.mask.append(footprint.buffer(1.4))
    points=list(footprint.exterior.coords)[:-1]
    toe=min(-s.base-3.4,min(s.earth(x,z) for x,z in points)-1.18)
    deck=max(s.earth(x,z) for x,z in points)+.54
    solid_floor(s,footprint,toe,deck)
    s.join(band(points,toe),band(points,deck),"807767",STONE)
    for tri in sp.get_parts(sp.constrained_delaunay_triangles(footprint)):
        q=list(tri.exterior.coords)[:-1]
        s.face(band(q,deck),"b8ac95",STONE,up=True)
        s.face(band(q,toe),"716b5e",STONE)
    # Broken granite shore below the single-storey villa and ventilated base.
    rng=Random(126310)
    for i in range(19):
        u=i/18
        x=-20.23+u*37.21
        z=24.+rng.uniform(-1.8,2.1)
        r=rng.uniform(1.52,3.32)
        with s.at(x,0.,z,179.*u):
            low=band(rect(2.46*r,2.18*r),toe-.12)
            top=band(rect(r,1.11*r),rng.uniform(-.44,1.37)-s.base)
            s.loft(low,top,rng.choice(("746e65","8e8472","847969")),STONE,solid=True)
    with s.at(0.,deck,-3.78,5.3):
        s.box(0.,.74,0.,30.1,1.54,27.72,"a29683",STONE,solid=True)
        s.box(0.,3.96,0.,25.66,5.04,23.41,"e5d5af",WINDOW,solid=True)
        s.box(0.,6.61,0.,30.84,.52,28.35,"eee1c5",WALL,solid=True,floor=True)
        s.loft(band(rect(31.05,28.77),6.81),band(rect(20.5,8.9),10.1),
               "9e5844",TILE,roof="9d5643",roof_style=TILE,solid=True)
        for side in (-1.,1.):
            s.box(side*9.73,3.83,12.13,5.38,5.88,4.73,"ded1b6",WINDOW,solid=True)
            s.loft(band([(side*9.73+a,b+12.5) for a,b in rect(6.77,5.47)],6.75),
                   band([(side*9.73+a,b+12.5) for a,b in rect(.57,5.04)],8.97),
                   "9e5438",TILE,solid=True)
        for side in (-1,1):
            for j in range(-3,4):
                s.tube(j*4.76,1.47,side*13.5,.233,5.0,"f2e1b9",WALL,6)
                s.tube(side*14.6,1.46,j*4.28,.239,5.0,"e9dbc1",WALL,6)
        for j in range(9):s.box(.0,1.32-j*.16,14.15+j*.31,7.35,.34,.39,"bfad91",STONE)
        for j in range(-6,7):
            s.box(j*2.22,.89,13.89,1.33,.43,.069,"5e5142",PLAIN)
        for side in (-1.,1.):
            for j in range(-5,6):s.box(side*15.88,.59,j*3.17,.27,1.39,.31,"ddd0b5",STONE)
            s.box(side*15.88,1.29,0.,.24,.18,32.01,"ded6bf",STONE)
    # Low quay. Plinth, steps and posts descend below the local sea datum.
    x,z=s.local(24.439779,118.06602)
    rise=deck-1.35+s.base
    for j in range(17):
        y=deck-(j+.5)*rise/17.
        s.box(-13.2-.35*j,(toe+y)*.5,24.1+1.06*j,4.86,y-toe,1.12,"9c9582",STONE,solid=True)
    with s.at(x,1.42-s.base,z,-18.):
        s.box(0.,-.24,0.,11.1,.52,4.64,"b7aa94",STONE,solid=True,floor=True)
        for u in (-4.,.0,4.):
            for v in (-1.52,1.52):
                s.box(u,-2.79,v,.68,5.49,.68,"7d776b",STONE,solid=True)
    for i in range(15):
        u=rng.uniform(-17.,18.)
        v=rng.uniform(-39.,-28.)
        if s.earth(u,v)+s.base>.97:banyan(s,u,v,1.34,i)
    clear_water(s)
    return s


def gulangyu(banyan):
    return [mansion(banyan),seaside_villa(banyan)]
