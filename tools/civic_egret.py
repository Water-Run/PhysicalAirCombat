# SPDX-License-Identifier: GPL-3.0-or-later
"""Xiamen Olympic Sports Centre. Metres east/south about the stadium bowl."""
from math import tau, cos, sin
from random import Random

import shapely as sp

from civic_geometry import (Site, loop, ROOF, GLASS, SCREEN,
                            STONE, PAVING, CANOPY, LAWN, LAMP)
from civic_stadium import stadium
from civic_gulou import track
from civic_streets import clip_streets, clear_water, wet

ORIGIN=(24.56683,118.19512)
# The common podium's OSM way 1351147861 contains all three roof masses.
# Its taper follows the retained bay. The south end stands partly over
# the old shoreline reflected in the coarse terrain survey.
PROMENADE=[
    (337.,385.,-171.,17.9),(312.,427.,-142.,17.8),(296.,458.,-104.,17.7),
    (293.,459.,-58.,17.3),(317.,450.,-18.,16.7),(362.,431.,21.,16.3),
    (383.,449.,53.,15.7),(387.,477.,89.,15.1),(378.,488.,122.,14.4),
    (349.,473.,161.,13.6),(320.,369.,196.,12.8),(266.,330.,239.,11.9),
    (215.,323.,274.,11.4),(181.,321.,326.,10.4),(184.,311.,389.,9.9),
    (207.,295.,432.,9.7),(235.,272.,461.,9.6),
]


def podium(s):
    edge=[(a,z) for a,b,z,y in PROMENADE]+[(b,z) for a,b,z,y in reversed(PROMENADE)]
    s.mask.append(sp.Polygon(edge))
    previous=None
    for low,high,z,asl in PROMENADE:
        y=asl-s.base
        if previous:
            a,b,h,v=previous
            roof=[(a,h,v),(b,h,v),(high,y,z),(low,y,z)]
            base=[(u,min(t-1.24,s.earth(u,k)-1.81,-s.base-1.75),k) for u,t,k in roof]
            s.loft(base,roof,"948c7b",STONE,roof="c2c1b8",roof_style=STONE,solid=True)
            for left,right in [(roof[0],roof[3]),(roof[1],roof[2])]:
                s.beam(left,right,.62,"dce0d8",CANOPY)
                with s.detail():
                    x,h1,v1=left
                    u,h2,v2=right
                    s.beam((x,h1-.53,v1),(u,h2-.53,v2),.185,"c5e5ed",SCREEN)
        previous=(low,high,y,z)


def arena(s,x,z,bottom,rx,rz,height,yaw,style):
    """Opaque folded skin, glazed ground lobby, split skylights and support."""
    with s.at(x,bottom-s.base,z,yaw):
        n=48 if style!="training" else 36
        def curve(t,r):
            a,b=cos(t),sin(t)
            chin=.74+.26*abs(b) if style=="pool" else 1.
            flare=1.+.117*sin(t*3.+.627) if style=="phoenix" else 1.
            stretch=.97+.058*a if style=="pool" else .986
            y=height*(1.-.173*r*r)
            if style=="phoenix":y+=r**2*(5.32*cos(2.*t+.22)-6.19*b)
            if style=="pool":y+=r**2*(8.46*b+1.54*cos(t*2.))
            return (r*rx*a*chin*flare,y,r*rz*b*stretch)
        def foot(t,r,dy):
            u,_,v=curve(t,r)
            return u,dy,v
        for j in range(n):
            a,b=tau*j/n,tau*(j+1)/n
            lip_a,lip_b=curve(a,1.),curve(b,1.)
            # The facade draws in at the ground, then projects in two
            # tones toward the lip. The swimming hall points to the sea.
            lower,upper=foot(a,.745,-2.31),foot(b,.745,-2.31)
            pa,pb=foot(a,.782,6.42),foot(b,.782,6.42)
            s.face([lower,pa,pb,upper],"678b9b",GLASS)
            middle=foot(a,.918,lip_a[1]*.64)
            other=foot(b,.918,lip_b[1]*.64)
            s.face([pa,middle,other,pb],"9cbac5",GLASS)
            s.face([middle,lip_a,lip_b,other],"d5dbd9",CANOPY)
            s.beam(pa,pb,.45,"e1e5e6",CANOPY)
            s.beam(lip_a,lip_b,.49,"d8dcdf",ROOF)
            # Avoid using one large box across the empty corners of a
            # venue. A sector of the enclosed hall follows each roof span.
            if j%2==0:
                c=tau*(j+2)/n
                s.solid([(0.,-1.85,0.),lower,upper,foot(c,.745,-2.31)],
                        [(0.,height,0.),lip_a,lip_b,curve(c,1.)])
            for k in range(5):
                r1=(k+.025)/5.025
                r2=(k+1.025)/5.025
                poly=[curve(a,r1),curve(b,r1),curve(b,r2),curve(a,r2)]
                glazing=(k==1 and j%12 in range(1,10)) or (k==0 and style=="phoenix")
                s.face(poly,"8ca4b4" if glazing else "d4d8d7",GLASS if glazing else CANOPY,up=True)
                with s.detail():
                    s.beam(poly[0],poly[3],.163,"a7b7bc")
                    if k in (1,4):s.beam(poly[3],poly[2],.116,"8daad0")
            with s.detail():
                s.beam(middle,other,.247,"d1eff8",SCREEN)
                s.beam(lower,pa,.512,"bfcad2",STONE)
                s.beam(pa,middle,.359,"cad4d8",STONE)
                s.beam(middle,lip_a,.765,"e4e7e4",CANOPY)
                if j%3==1:s.beam(pa,other,.271,"ccd9e2",CANOPY)
                if j%4==1:
                    s.box(pa[0],pa[1]-.61,pa[2],1.26,.82,1.87,"f8d29b",LAMP)
        s.disk(.0,height+.04,.0,rx*.008,rz*.008,"bdcccc",GLASS)
        # Landing in the old sea cell? Extend the buried retaining plinth
        # all the way to the lowest point, without flattening the coast.
        points=[foot(tau*i/28.,.768,0) for i in range(28)]
        toe=min(min(s.earth(a,b) for a,_,b in points)-1.41,-2.76)
        s.loft([(a,toe,b) for a,y,b in points],points,"8b8981",STONE,solid=True)


def halls(banyan,post):
    s=Site("egret_halls","厦门凤凰体育馆、综合训练馆与白海豚游泳馆",*ORIGIN,
           source=[1351147861],near=2630.,far=17300.)
    podium(s)
    # Keep synthetic village infill outside the entire Olympic campus,
    # not merely below its three enclosed roofs.
    s.mask.append(sp.Polygon([(-320.,-12.),(-235.,-292.),(-35.,-411.),(252.,-376.),
                             (556.,-266.),(598.,152.),(353.,467.),(220.,522.),
                             (-132.,249.)]))
    arena(s,374.,-81.,17.59,87.,99.,34.7,-12.8,"phoenix")
    arena(s,432.,119.,14.4,49.,58.,19.91,-18.,"training")
    arena(s,256.,347.,10.29,79.,112.,27.3,9.3,"pool")
    # Retain circulation space between the bay, venues and original streets.
    s.mask.append(sp.Polygon([(-174,-221),(109,-193),(233,-132),(245,38),(248,164),
                              (140,229),(-118,211),(-204,133),(-215,-114)]))
    for points in [[(-188.,-87.),(-107.,-203.),(56.,-211.),(191.,-117.),(239.,-.5),
                    (213.,91.),(107.,188.),(8.,212.),(-133.,183.),(-211.,64.),(-223.,8.)],
                   [(217.,91.),(285.,132.),(339.,151.),(377.,154.)],
                   [(223.,42.),(319.,-33.),(381.,-33.)],
                   [(227.,105.),(300.,151.),(288.,239.)],
                   [(221.,-118.),(300.,-141.),(356.,-144.)]]:
        s.path(points,16.5,.114,"b8b3a7",PAVING)
    for x,z,r in [(208,63,39.),(247,-52,41.),(304,111,23.)]:
        s.paint([(x+a,z+b) for a,b in loop(r,r,18)],.167,"6f8e4b",LAWN,9.)
    for i in range(17):
        t=i*tau/17.
        x,z=207.*cos(t),204.*sin(t)
        if not wet(s,x,z):post(s,x,z,8.97)
    # The training pitch is a fit inside the available northern block.
    s.clearance(37.,-287.,230.,126.)
    s.paving(37.,-287.,227.,123.,.093,"829864",LAWN,12.)
    track(s,37.,-287.,0.,400.,36.5,8)
    rng=Random(1233039694)
    for j in range(75):
        theta=j*tau/75.
        x,z=212.*cos(theta),217.*sin(theta)
        if z<180.:banyan(s,x,z,rng.uniform(.85,1.36),137+j)
    for j in range(211):
        x,z=rng.uniform(173.,335.),rng.uniform(-194.,209.)
        if not wet(s,x,z):banyan(s,x,z,rng.uniform(.93,1.48),113+j)
    clear_water(s,margin=8.)
    clip_streets(s,715)
    return s


def egret(banyan,post):
    seats=stadium("egret","厦门白鹭体育场",*ORIGIN,[1233039694,1394914280],egret=True)
    clip_streets(seats,715)
    return [seats,halls(banyan,post)]
