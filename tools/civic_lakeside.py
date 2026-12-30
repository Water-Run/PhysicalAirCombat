# SPDX-License-Identifier: GPL-3.0-or-later
"""Museum courtyards, pedestrian arches and gardens of West Lake.

Coordinates in the plan are east/south metres from 26.0972 N, 119.28165 E.
Simplified way vertices © OpenStreetMap contributors, ODbL 1.0.
"""
from math import atan2, cos, degrees, hypot, pi, sin, sqrt
from random import Random

import shapely as sp

from civic_geometry import (Site, band, rect, loop, WALL, PLAIN, GLASS, STONE,
                            WINDOW, SCREEN, TREE, ROOF, COURT, PAVING, TILE)
from civic_gulou import mapped
from civic_heritage import hall
from civic_streets import clip_streets, clear_water, wet, local_obstacles

MUSEUM=[(-29,4),(32,-18),(33,-12),(77,-29),(79,-22),(87,-24),(90,-10),
        (80,-5),(84,8),(98,3),(105,28),(71,38),(64,51),(46,51),(18,64),
        (16,56),(25,52),(13,15),(-23,28)]
GALLERY=[(98,-69),(128,-81),(131,-75),(139,-78),(145,-56),(153,-59),
         (166,-22),(173,-10),(155,-3),(158,12),(119,25),(110,-7),
         (123,-9),(127,-6),(156,-16),(149,-35),(108,-18),(92,-60),(99,-63)]


def swept_crown(s,x,y,z,side,yaw):
    """A light, swept roof above each of the deep blue corner windows."""
    with s.at(x,y,z,yaw):
        w=side*.74
        s.box(0.,.5,0.,w,4.54,w,"e8e2d5",WALL,solid=True)
        for j in range(4):
            with s.at(angle=90.*j):
                s.box(0.,.93,w*.501,w*.648,3.73,.169,"7194ab",GLASS)
                s.box(0.,2.69,w*.501,w*.731,.162,.217,"d1e6ee",SCREEN)
        for a in (-1.,1.):
            for b in (-1.,1.):
                s.box(a*w*.391,4.3,b*w*.391,.79,3.48,.79,"dfd7ca",STONE)
        def level(a,b):
            lift=2.16*abs(a*b)**2.37+1.06*(1.-a*a)*(1.-b*b)
            return a*side*.5,5.87+lift,b*side*.5
        for i in range(6):
            for j in range(6):
                a,b,u,v=i/3.-1.,(i+1)/3.-1.,j/3.-1.,(j+1)/3.-1.
                roof=[level(a,u),level(b,u),level(b,v),level(a,v)]
                s.face(roof,"d5d6ce",ROOF,up=True)
                for p,q,exposed in [(0,1,j==0),(1,2,i==5),(2,3,j==5),(3,0,i==0)]:
                    if exposed:
                        x1,y1,z1=roof[p]
                        x2,y2,z2=roof[q]
                        s.face([roof[p],roof[q],(x2,y2-.73,z2),(x1,y1-.73,z1)],
                               "dedace",STONE)
                        with s.detail():s.beam(roof[p],roof[q],.091,"ece5d5",SCREEN)
        s.box(0.,5.51,0.,side-.5,.88,side-.5,"c9c9bd",solid=True,floor=True)


def atrium(s,x,z,base,rx,rz,rise):
    with s.at(x,base,z,-17.):
        previous=None
        for j in range(6):
            q=j*pi/10.8
            rim=band(loop(rx*cos(q),rz*cos(q),24),rise*sin(q))
            if previous:
                s.loft(previous,rim,"779cb3",GLASS,solid=False,cap=j==5)
                with s.detail():
                    for k in range(len(rim)):
                        s.beam(rim[k-1],rim[k],.139,"cfd8d4",PLAIN)
                        s.beam(previous[k],rim[k],.117,"cfd8d4",PLAIN)
            previous=rim
        for k in range(4):
            a,b=k*pi/9.1,(k+1)*pi/9.1
            s.loft(band(loop(rx*cos(a),rz*cos(a),8),rise*sin(a)-.23),
                   band(loop(rx*cos(b),rz*cos(b),8),rise*sin(b)-.23),
                   "708391",GLASS,solid=True,cap=False)


def museum(s):
    top=mapped(s,311521711,14.66,"deded4",WALL,roof="aaa9a0",cornice=4.76,vertices=MUSEUM)
    art=mapped(s,311521712,13.92,"d9d9d4",WALL,roof="b5b2a8",cornice=4.63,vertices=GALLERY)
    # A cluster of individually articulated corner roofs is visible above
    # the tree canopy from the arched pedestrian bridge.
    for x,z,y in [(25.,49.,top),(86.,22.,top),(13.,9.,top),(71.,-12.,top),
                  (124.,10.,art),(147.,2.,art),(111.,-58.,art)]:
        swept_crown(s,x,y,z,14.1,-19.)
    atrium(s,48.,9.,top-.12,18.44,13.38,4.8)
    with s.at(54.,top,40.,-19.):
        s.box(0.,-7.52,.0,26.66,17.69,13.7,"d5d7d3",STONE,solid=True)
        s.box(0.,-8.55,7.9,22.42,12.53,2.5,"7196a9",GLASS)
        for k in (-1.,1.):
            s.box(k*11.5,-7.44,9.73,2.81,15.44,8.28,"e7e2d9",STONE,solid=True)
        s.box(0.,-.55,10.,26.85,3.87,9.15,"dcd6cb",STONE,solid=True)
        s.sign("福建博物院",0.,-.63,14.73,2.17,0.,"976b34")
        bed=s.earth(0.,21.)
        for i in range(10):
            h=bed+1.89-i*.165
            s.box(.0,h-.7,12.42+i*.77,28.61,1.43,.82,"b7af9d",STONE,solid=True)
        for k in range(-5,6):
            x=k*4.67
            if abs(k)>2:
                s.box(x,-8.,4.11,2.64,11.34,.51,"6f94a6",GLASS)
    with s.at(139.,art,12.,-18.):
        s.box(0.,-6.78,.18,18.7,11.24,6.83,"809faf",GLASS)
        s.box(0.,.23,1.43,23.66,3.24,7.22,"eee9df",STONE,solid=True)
        s.sign("福建省美术馆",0.,.22,5.14,1.74,0.,"866a45")
    # Nature gallery at the mapped point of interest east of the main hall.
    with s.at(231.,s.earth(231.,-52.),-52.,-20.5):
        s.clearance(.0,.0,42.,31.)
        s.box(.0,3.84,.0,39.7,12.,27.77,"ead9bc",WINDOW,roof="958166",solid=True)
        s.loft(band(rect(42.3,30.4),9.84),band(rect(31.4,.45),15.3),"a76648",TILE,solid=True)
        for sign in (-1,1):
            s.box(sign*16.1,4.54,8.16,7.11,11.6,17.2,"ead8bb",WINDOW,solid=True)
            s.loft([(sign*16.1+x,10.3,8.1+z) for x,z in rect(7.94,18.8)],
                   [(sign*16.1+x,13.,8.1+z) for x,z in rect(.24,15.)],
                   "8a5038",TILE,solid=True)
        s.sign("自然馆",0.,7.98,14.31,1.24,0.,"937238")


def arch(s,start,end,width,scale):
    """Stone stair bridge. Expose the intrados and keep water visible
    underneath. A low centreline elevation in the coarse DEM must not
    create a full-height rectangular collision wall across the channel.
    """
    x,z=start
    u,v=end
    length=hypot(u-x,v-z)
    with s.at((x+u)*.5,0.,(z+v)*.5,degrees(atan2(v-z,u-x))):
        lo,hi=s.earth(-length*.5,0.),s.earth(length*.5,0.)
        mid=max(s.earth((k*.1-.5)*length,0.) for k in range(11))+.42
        q=length*.5
        def grade(a):
            t=a/q
            toe=lo if a<0 else hi
            base=toe+(mid-toe)*(1.-abs(t)**2)
            top=base+.16+scale*8.2*(1.-t*t)**6
            radius=min(10.6*scale,q*.41)
            if abs(a)<=radius:
                soffit=mid-.81+scale*7.49*sqrt(max(0.,1.-(a/radius)**2))
            elif abs(abs(a)-radius*1.53)<radius*.3:
                soffit=mid-1.01+scale*2.72*sqrt(max(0.,1.-((abs(a)-radius*1.53)/(radius*.3))**2))
            else:
                soffit=base-1.24
            return top,min(soffit,top-1.04)
        n=60
        for j in range(n):
            a,b=j*length/n-q,(j+1)*length/n-q
            ya,za=grade(a)
            yb,zb=grade(b)
            lower=[(a,za,-width*.5),(b,zb,-width*.5),(b,zb,width*.5),(a,za,width*.5)]
            upper=[(a,ya,-width*.5),(b,yb,-width*.5),(b,yb,width*.5),(a,ya,width*.5)]
            s.loft(lower,upper,"b5ad9d",STONE,roof="cabea9",roof_style=STONE,solid=True)
            s.face(lower,"958d7c",STONE)
            for sign in (-1.,1.):
                y=sign*(width*.5-.28)
                s.beam((a,ya+1.03,y),(b,yb+1.03,y),.138,"dbcdb6",STONE)
                with s.detail():
                    if j%2==0:s.box(a,ya+.61,y,.34,1.38,.34,"c2b8a7",STONE)
                    s.beam((a,ya+.35,y),(b,yb+.35,y),.128,"d6c8b0",STONE)
            if 10<j<50:
                with s.detail():
                    s.beam((a,ya+.03,-width*.469),(a,ya+.03,width*.469),.064,"847d6e",STONE)
        s.clearance(0.,0.,length,width+1.)


def lake(banyan,post):
    s=Site("west_lake","福州西湖、福建博物院、美术馆与自然馆",26.0972,119.28165,
           source=[267914263,13253369878,12094468113,311521705,311521706,311521707,
                   311521708,311521709,311521700,608362234,608362237,614064470,837774754],
           near=1810.,far=11880.)
    museum(s)
    shore_office(s,banyan)
    # Paths follow the island outlines. Restrict lawns and trees to dry
    # sample cells of the shipped WT02 field. Keep the water material.
    rng=Random(121623)
    islands=[
        [(-82,70),(-69,-3),(-26,-31),(64,-68),(92,-105),(298,-143),(335,-48),
         (289,3),(182,42),(0,107),(-46,130)],
        [(29,307),(76,209),(129,190),(199,228),(205,282),(150,370),(94,391)],
        [(203,162),(243,97),(327,63),(398,46),(476,95),(402,227),(306,251)],
        [(-73,-91),(-86,-219),(25,-300),(80,-392),(166,-388),(274,-154),(156,-79)],
    ]
    for n,coords in enumerate(islands):
        area=sp.Polygon(coords)
        if n!=3:s.mask.append(area)
        x,z,u,v=area.bounds
        sp.prepare(area)
        for i in range(round((u-x)*(v-z)/(157. if n==0 else 134.))):
            a,b=rng.uniform(x,u),rng.uniform(z,v)
            if not sp.contains_xy(area,a,b) or wet(s,a,b):continue
            banyan(s,a,b,rng.uniform(1.15,2.34),n*4000+i)
    for path in [
            [(-62,65),(-27,102),(-11,108),(280,-6),(311,-22),(272,-116),(248,-150),(71,-81)],
            [(210,26),(30,76),(-39,59)],[(209,21),(177,-14),(186,-50),(229,-89)],
            [(123,317),(103,397)],[(137,272),(197,229)],
            [(141,206),(120,194),(89,200),(32,293),(31,313),(83,379),(124,389),(186,314),(206,261),(197,229)],
            [(272,160),(250,125),(308,83),(378,45),(406,44),(459,74),(469,103),(441,183),(382,236),(346,251)],
            [(247,120),(213,153),(220,178),(233,192),(264,163),(317,164),(346,251)]]:
        lakeside_walk(s,path,3.04)
    s.paint([(-23.,32.),(10.,21.),(24.,51.),(88.,31.),(107.,44.),(1.,92.)],.095,"b4ad9d",COURT,6.)
    s.path([(113.,46.),(181.,21.),(207.,23.),(213.,41.)],5.,.159,"ada793",PAVING)
    for x,z in ((59.,71.),(86.,60.),(143.,39.),(182.,18.),(214.,19.),(250.,122.),(343.,239.)):
        post(s,x,z,4.12)
    arch(s,(213.,41.),(247.,120.),7.65,1.)
    arch(s,(141.,206.),(195.,228.),3.74,.42)
    arch(s,(197.,229.),(233.,192.),3.83,.45)
    arch(s,(346.,251.),(388.,407.),5.23,.49)
    # Pavilions mark bends in the leisure paths, not additional civic towers.
    for x,z,yaw in [(71.,269.,-22.),(145.,302.,22.),(331.,135.,-29.),(368.,186.,-31.)]:
        if wet(s,x,z):continue
        hall(s,x,z,14.,10.,8.14,yaw,low=True)
    clear_water(s,margin=12.)
    clip_streets(s,650)
    return s


def grove_tree(s,x,z,scale,seed):
    """Three overlapping crown masses on one trunk. Share the same leaf
    material as solitary park trees, at substantially lower vertex cost."""
    rng=Random(seed*13+491)
    palette=("416438","305a31","667e45","53743d","456434","728244")
    if s.key=="shenzhen_lianhua":
        palette=("294c3b","355636","335737","486749","335738","50653d")
    h=4.63*scale
    r=3.37*scale
    with s.at(x,s.earth(x,z),z,(seed*137.5)%360.):
        ink=palette[seed%len(palette)]
        with s.detail(False):
            rim=[(u,h*(.873+.277*rng.random()),v) for u,v in loop(r,r*.89,6)]
            for k in range(6):
                s.face([rim[k-1],rim[k],(0.,h*1.52,.0)],ink,TREE,smooth=(0.,h,0.))
                s.face([rim[k-1],(.1,h*.51,.0),rim[k]],"38543a",TREE,smooth=(0.,h,0.))
        with s.detail():
            s.beam((.0,-1.36,.0),(.17*scale,h*.973,.11),.211*scale,"564a38",PLAIN,4)
            for j,(a,b,y,u) in enumerate([(0.,0.,1.19,.82),(-.46,-.28,.93,.61),(.43,.36,.90,.62)]):
                cx,cy,cz=a*r,y*h,b*r
                shadow=(cx,cy-.19*h,cz)
                top=(cx+.047*r,cy+u*h*.49,cz+.054*r)
                lower=(cx-.096*r,cy-u*h*.509,cz-.097*r)
                if j:
                    s.beam((.12,h*.51,.08),(cx,cy,cz),.114*scale,"5c5040",PLAIN,3)
                contour=[(cx+v*(.92+.21*rng.random()),cy-.11*h*rng.random(),cz+w)
                         for v,w in loop(u*r,u*r*.87,6)]
                shoulder=[(cx+v,cy+u*h*(.31+.073*rng.random()),cz+w)
                          for v,w in loop(u*r*.712,u*r*.653,6)]
                color=palette[(seed+j)%len(palette)]
                for k in range(6):
                    s.face([shoulder[k-1],top,shoulder[k]],color,TREE,smooth=shadow)
                    s.face([contour[k-1],shoulder[k-1],shoulder[k],contour[k]],color,TREE,smooth=shadow)
                    s.face([contour[k-1],contour[k],lower],ink,TREE,smooth=shadow)


def lakeside_walk(s,points,width):
    """Drape dry paths and set short waterside segments on a narrow stone
    seawall. Keep turns continuous by sharing the mitred end sections.
    """
    from math import ceil
    roads,_=local_obstacles(s.lat,s.lon,650)
    expanded=[points[0]]
    for a,b in zip(points,points[1:]):
        n=max(1,ceil(hypot(b[0]-a[0],b[1]-a[1])/6.8))
        for j in range(n):
            t=(j+1)/n
            expanded.append((a[0]*(1.-t)+b[0]*t,a[1]*(1.-t)+b[1]*t))
    sections=[]
    for i,(x,z) in enumerate(expanded):
        a,b=expanded[max(i-1,0)],expanded[min(i+1,len(expanded)-1)]
        d=max(.01,hypot(b[0]-a[0],b[1]-a[1]))
        nx,nz=(a[1]-b[1])/d,(b[0]-a[0])/d
        margin=any(wet(s,x+nx*offset,z+nz*offset) for offset in (-4.,0.,4.))
        y=max(s.earth(x+nx*offset,z+nz*offset) for offset in (-1.3,0.,1.3))
        sections.append(([(x+q*nx*width*.5,y+(.65 if margin else .12),z+q*nz*width*.5)
                          for q in (-1.,1.)],margin))
    drape=[]
    for i,((a,wet_a),(b,wet_b)) in enumerate(zip(sections,sections[1:])):
        road=sp.LineString((expanded[i],expanded[i+1])).buffer(width*.51,cap_style="flat")
        if (not wet_a and not wet_b) or roads.intersects(road):
            if not drape:drape.append(expanded[i])
            drape.append(expanded[i+1])
            continue
        if drape:
            s.path(drape,width,.124,"b6b098",PAVING)
            drape=[]
        q=[a[0],b[0],b[1],a[1]]
        s.loft([(x,y-1.44,z) for x,y,z in q],q,"8e8a79",STONE,
               roof="b8a88d",roof_style=STONE,solid=True)
        for side in (-1,0):
            u,v=a[side],b[side]
            s.beam((u[0],u[1]+.89,u[2]),(v[0],v[1]+.89,v[2]),.116,"6a4d36",PLAIN)
            s.box(u[0],u[1]+.46,u[2],.21,.98,.21,"867255",STONE)
    if drape:s.path(drape,width,.124,"b6b098",PAVING)


def shore_office(s,banyan):
    # The building on the west inlet is on the mapped dry bank. Its long,
    # narrow survey box had a default height of 39.1 m in the general city.
    from civic_gulou import wing
    s.sources.append(1566458417)
    with s.at(-265.,0.,-114.,34.):
        s.clearance(0.,0.,53.,19.)
        s.paving(0.,0.,49.,19.6,.092,"a59d8a",COURT,5.)
        wing(s,0.,0.,48.4,11.9,11.2,scheme="office")
    rng=Random(57286)
    for j in range(408):
        x,z=rng.uniform(-344.,-92.),rng.uniform(-164.,75.)
        if not wet(s,x,z):banyan(s,x,z,rng.uniform(1.31,2.37),j+501)
