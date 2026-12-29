# SPDX-License-Identifier: GPL-3.0-or-later
"""Two Fujian historic districts. Block outlines and lanes © OSM contributors.

Sanfang uses the shipped Fuzhou footprint table. Songkou has mapped halls
and lanes but far fewer roof outlines. Its intermediate rows are inferred.
All local coordinates are metres east and south of the respective datum.
"""
from math import cos, sin, radians, degrees, floor, ceil
from random import Random
import struct

import numpy as np
import shapely as sp

from civic_geometry import (CITY, Site, rect, band, TILE, WALL, STONE, WINDOW, LAMP, PAVING,
                            WATER, LAWN)
from civic_gulou_map import GULOU
from civic_heritage import hall

# Surveyed pedestrian alleys, decimated to navigation-scale centre lines.
FANG = {
    277984477: [(-14,-345),(-6,-250),(98,269)],   # 南后街
    301910528: [(8,-183),(243,-235),(316,-243)],
    301910532: [(-8,-269),(97,-289),(183,-312)],
    303188570: [(-335,-91),(-328,-85),(-302,-84),(-227,-98),(-222,-67),(24,-106)],
    303189123: [(24,-106),(96,-110),(235,-109),(340,-129)],
    303274240: [(55,45),(173,1),(342,-51),(357,-52)],
    303274241: [(-275,149),(-89,105),(-35,79),(55,48)],
    303633291: [(72,139),(388,66)],
    304170559: [(98,269),(416,161)],
    502984361: [(98,269),(-189,356)],
}
SONG = {
    660406908: [(-62,-206),(-73,-152),(-76,-124),(-76,-91),(-61,-31),(-53,-6),
                (-14,79),(3,109),(27,142),(52,171),(72,189),(107,216),(136,235),(166,249),(190,258)],
    660406876: [(-155,146),(-190,159),(-239,169)],
    660406884: [(-176,45),(-224,63)],
    660406889: [(-94,13),(-97,9),(-102,9),(-104,19),(-114,24),(-110,14),(-123,3),(-122,-26),
                (-128,-40),(-132,-45),(-152,-53),(-165,-49)],   # 鹤形路
    660406893: [(-7,-44),(0,-36)],
    660406899: [(75,-2),(14,-64)],
    660406900: [(67,-118),(42,-90),(-20,-32),(-57,-17)],
    660406901: [(75,-2),(85,-31),(109,-72)],
    660406902: [(-162,74),(-152,133),(-155,146),(-137,142),(-130,131),(-37,91),(71,27),(77,18),(75,-2)],
    660406903: [(-57,-17),(-74,-5),(-81,5),(-94,13),(-110,31),(-119,33),(-124,42),
                (-122,51),(-133,62),(-152,71),(-162,74),(-182,30)],
}


def pitched(s,w,d,h,rng,principal,west):
    """Dark pan tiles, overhanging eaves, pale end walls and a timber front."""
    slate=rng.choice(("55514b","625f5c","454448","504f4f","60615e","444448"))
    plaster=rng.choice(("cbc3ae","b69d78","9f8157","e1d5bd") if west else
                       ("d5cfc1","ddd8cb","ece7da","ccc5b6","d1cbbb"))
    foot=min(-1.25,min(s.earth(x,z) for x,z in rect(w,d))-.38)
    rise=min(3.21,d*(.214 if principal else .171))
    eaves=band(rect(w,d),h)
    ridge=band(rect(max(.33,w-.243),.23),h+rise)
    # The four wall faces share their top with the complete pitched hull.
    s.join(band(rect(w-.38,d-.54),foot),band(rect(w-.38,d-.54),h),plaster,WALL)
    s.volume(0,(foot+h)*.5,0,w-.38,h-foot,d-.54)
    s.loft(eaves,ridge,slate,TILE,solid=True)
    with s.detail():
        s.box(0,h+rise+.046,0,w+.057,.174,.269,"77726a",TILE)
        s.box(0,h*.51,d*.5-.238,w-.99,h*.77,.094,"654a39" if west else "594036",WINDOW)
        if principal or w>10.3:
            # Raised saddle gables, stepping above both eaves.
            for sign in (-1,1):
                with s.at(sign*(w*.5-.14),0,0):
                    crest=[(-d*.505,h+.725),(-d*.37,h+rise*.37+.25),
                           (-d*.177,h+rise*.81+.223),(-d*.108,h+rise+.70),
                           (d*.108,h+rise+.70),(d*.177,h+rise*.81+.223),
                           (d*.37,h+rise*.37+.25),(d*.505,h+.725)]
                    for (za,ya),(zb,yb) in zip(crest,crest[1:]):
                        x=sign*.155
                        s.face([(x,h-.248,za),(x,ya,za),(x,yb,zb),(x,h-.248,zb)],plaster,WALL)
                        s.face([(-.17,ya,za),(.17,ya,za),(.17,yb,zb),(-.17,yb,zb)],"615c56",TILE,up=True)
        if principal:
            s.box(0,1.43,d*.5-.15,min(w*.45,3.74),2.97,.20,"643129")
            s.box(0,3.41,d*.5-.02,2.63,.61,.14,"343130")
            for sign in (-1,1):
                s.tube(sign*w*.31,2.48,d*.5,.221,.528,"dd5037",LAMP,7)
                s.box(sign*(w*.5-.52),h*.5,d*.5-.18,.29,h,.31,"8b3730")


def house(s,x,z,w,d,yaw,rng,principal=False):
    west=s.key=="songkou"
    if w<2.15 or d<2.07:return
    if d>13.5 and w<d and not principal:
        w,d=d,w
        yaw+=90.
    def part(dx,dz,width,depth,h,primary=False,angle=0.):
        with s.at(dx,s.earth(dx,dz)+.15,dz,angle):
            pitched(s,width,depth,h,rng,primary,west)
    with s.at(x,0,z,yaw):
        tall=principal or rng.random() < (.61 if west else .32)
        level=rng.uniform(5.54,6.99) if tall else rng.uniform(3.32,4.25)
        if d>17.3 and w>14.7:
            # Deep plots split about open courts, not one huge ridgeline.
            count=max(1,int(w/22.5))
            rows=max(2,round(d/15.5))
            unit=w/count
            step=d/rows
            depth=min(10.6,step*.71)
            for k in range(count):
                u=unit*(k-(count-1)*.5)
                for j in range(rows):
                    v=step*(j-(rows-1)*.5)
                    part(u,v,unit-.36,depth,level-rng.random()*.66,principal and j==rows-1)
                    gap=step-depth
                    if j==rows-1 or gap<3.05:continue
                    for side in (-1,1):
                        wing=min(4.7,unit*.22)
                        part(u+side*(unit*.5-wing*.5-.22),v+step*.5,
                             gap-.14,wing,3.21,False,90.)
        else:
            count=max(1,ceil(w/27.))
            for k in range(count):
                part(w*((k+.5)/count-.5),0,w/count-.07,d,level,principal)


def outline(x,z,yaw,w,d):
    a=radians(yaw)
    c,b=cos(a),sin(a)
    return sp.Polygon([(x+u*c-v*b,z+v*c+u*b) for u,v in rect(w,d)])


class Quarter:
    """Keep streets open and avoid roofs cutting through one another."""
    def __init__(self,site,hull,streets,seed):
        self.s=site
        self.rng=Random(seed)
        self.area=sp.Polygon(hull)
        self.grid={}
        site.mask.append(self.area)
        site.paint(hull,.031,"a69984" if site.key=="songkou" else "968f7f",PAVING,15.)
        keep=[]
        for k,points in streets.items():
            width={277984477:10.5,660406908:9.,660406889:1.53}.get(k,3.27)
            site.path(points,width,.158,"877f71" if k==660406908 else "c3baab")
            keep.append(sp.LineString(points).buffer(width*.5+.39))
        self.streets=sp.union_all(keep)
        sp.prepare(self.streets)
        sp.prepare(self.area)

    @staticmethod
    def cells(p):
        x0,z0,x1,z1=p.bounds
        return [(i,j) for i in range(floor(x0/14),floor(x1/14)+1)
                for j in range(floor(z0/14),floor(z1/14)+1)]

    def fit(self,x,z,w,d,yaw,principal=False,measured=False):
        if not principal and not sp.contains_xy(self.area,x,z):return
        for scale in ((1.,.89,.744,.571) if measured else (1.,.782)):
            poly=outline(x,z,yaw,w*scale,d*scale)
            if self.streets.intersects(poly) and not principal:continue
            if not measured and not self.area.covers(poly):continue
            cells=self.cells(poly)
            if any(q.intersects(poly) for key in cells for q in self.grid.get(key,[])):continue
            house(self.s,x,z,w*scale,d*scale,yaw,self.rng,principal)
            for key in cells:self.grid.setdefault(key,[]).append(poly)
            return

    def fill(self,x,z,yaw,w,d,spacing=1.):
        a=radians(yaw)
        c,b=cos(a),sin(a)
        v=-d*.5
        while v<d*.5:
            depth=self.rng.uniform(7.34,13.05)
            u=-w*.5
            while u<w*.5:
                width=self.rng.uniform(8.43,17.4)
                self.fit(x+u*c-v*b,z+v*c+u*b,width,depth,yaw)
                u+=width+self.rng.uniform(.47,2.21)*spacing
            v+=depth+self.rng.uniform(1.49,4.23)*spacing

    def garden(self,banyan,count):
        x,z,a,b=self.area.bounds
        for i in range(count):
            u,v=self.rng.uniform(x,a),self.rng.uniform(z,b)
            if sp.contains_xy(self.area,u,v) and not sp.contains_xy(self.streets,u,v):
                banyan(self.s,u,v,self.rng.uniform(.61,1.73),i)


def sanfang(banyan,post):
    s=Site("sanfang","三坊七巷与南后街",26.08559,119.2916,source=FANG,near=1360.,far=9800.)
    from civic_streets import local_obstacles
    q=Quarter(s,GULOU[665970875],FANG,29042)
    roads,_=local_obstacles(s.lat,s.lon,980)
    s.sources.extend([665970875,13253369877,12448328562,13514928746,13911598501,13912082403])
    # Keep the Dongbai arcade on the east and the pocket garden by the
    # southern entrance apart from the low tile roofs.
    nofill=[sp.Polygon(GULOU[k]).buffer(.6) for k in (1422992127,904679729,985172227,
             985172228,985181951,985181953,1346126832)]
    nofill.extend([sp.box(-61,-119,-23,-74),sp.box(-20,62,-3,95),
                   sp.box(46,-217,66,-194),sp.box(84,-298,115,-275),sp.box(112,-317,129,-294)])
    s.clearance(111.4,-312.9,36.5,15.12)
    nofill.extend([sp.box(92.,-323.,131.,-303.),sp.Polygon(GULOU[985135099]).minimum_rotated_rectangle.buffer(1.25)])
    q.streets=sp.union_all([q.streets,roads,*nofill])
    sp.prepare(q.streets)
    # Shuixie stage. The measured node stands on a small pool behind the
    # entrance of Yijinfang. Eaves and arcade are a regional interpretation.
    with s.at(-41,0,-97,-9.):
        s.paint([(x,z+5.13) for x,z in rect(22.5,14.3)],.231,"507c71",WATER,3.)
        hall(s,0.,-4.1,15.4,10.6,8.7)
        hall(s,0.,15.3,24.1,8.53,6.9,low=True)
        for sign in (-1,1):
            hall(s,sign*14.,2.8,22.6,4.2,4.3,90.,low=True)
    for x,z,w,d,yaw in [(-13.,77.,12.,16.,-14.),(56.,-207.,14.,16.,-10.),
                         (97.,-285.,19.,13.,-13.),(111.42,-312.91,25.,12.,-5.)]:
        hall(s,x,z,w,d,8.16,yaw,low=True)
    for x,z,span in [(-9.,-289.,10.64),(95.,248.,10.88)]:
        # Timber entry arches leave a free pedestrian passage below.
        with s.at(x,s.earth(x,z),z,-11.):
            for j in [-1,1]:
                s.box(j*span*.412,3.03,0,.59,8.03,.59,"723e30",solid=True)
                s.box(j*span*.412,.55,0,1.1,1.44,1.1,"928b7a",STONE)
            s.box(0,5.29,0,span,.72,.81,"74372b",solid=True)
            s.box(0,5.32,0,4.5,1.53,.9,"4c3c2d")
            s.sign("南后街",0.,5.3,.49,.96,0.,"e6bd66")
            s.loft(band(rect(span+.64,3.22),6.),band(rect(span+.44,.29),7.04),
                   "505253",TILE,solid=True)
    with (CITY/"fuzhou.blocks").open("rb") as file:
        _,n,lon,lat,east,north=struct.unpack("<4sI4d",file.read(40))
        b=np.frombuffer(file.read(),"<f4").reshape(n,10)
    dx=(b[:,0].astype(float)/east+lon-s.lon)*s.east
    dz=(b[:,1].astype(float)/north+s.lat-lat)*s.north
    indexes=np.flatnonzero(sp.contains_xy(q.area,dx,dz)&(b[:,9]==0))
    for i in sorted(indexes,key=lambda j:float(b[j,3]*b[j,5]),reverse=True):
        _,_,_,w,_,d,rot,*_=b[i].tolist()
        x,z=dx[i],dz[i]
        # The OSM proxies are oriented enclosing boxes. Pull walls back
        # to keep eaves clear of their narrower neighbouring courtyards.
        q.fit(x,z,max(w-.55,2.2),max(d-.41,2.2),-degrees(rot),measured=True)
    # Reserve irregular planted courts among the mapped compounds. Filling
    # every parcel with tile roofs would erase the characteristic large trees.
    for i,(x,z,w,d) in enumerate([(-89,-51,28,28),(-201,25,28,26),(-102,64,24,33),
            (216,54,41,19),(96,-141,22,25),(72,173,26,40),(8,87,19,27),
            (-294,-176,24,39),(-55,215,25,22),(220,-151,24,41),(173,100,27,23),
            (-141,-72,28,31),(166,-57,22,18),(-229,135,25,40),(-10,-72,20,24)]):
        garden=outline(x,z,-14.,w,d)
        if not q.area.covers(garden):continue
        q.streets=sp.union(q.streets,garden)
        s.paint(list(garden.exterior.coords)[:-1],.086,"6f864a",LAWN,6.)
        for j in range(8):
            banyan(s,x+q.rng.uniform(-w*.42,w*.42),z+q.rng.uniform(-d*.42,d*.42),
                   q.rng.uniform(1.21,2.25),i*8+j)
    sp.prepare(q.streets)
    for part in [(-142,99,-13.,278,462),(181,-86,-12.,326,626),(-286,-165,-13.,132,286)]:
        q.fill(*part,spacing=1.52)
    q.garden(banyan,1120)
    for k in range(-11,11):
        z=k*26
        post(s,44.+z*.2+(-4.19 if k%2 else 4.19),z,4.2)
    return s


def songkou(banyan,post):
    s=Site("songkou","永泰嵩口古镇与大樟溪古码头",25.80656,118.58524,
           source=[*SONG,660406881,660406882,660406883,660406885,660406888,
                   660406890,660406896,660406897,660406904],near=1650.,far=8900.)
    hull=[(-229,-46),(-189,-141),(-138,-179),(-50,-185),(23,-171),(93,-92),
          (134,-44),(173,21),(273,79),(322,102),(328,177),(277,217),(188,247),
          (103,231),(-29,217),(-222,153)]
    q=Quarter(s,hull,SONG,10742)
    for row in [(75,34,19,9,-19),(-176,108,21.6,66,-18),(-153,49,25,24,-19),
                (-197,19,38,31,32),(-164,-33,28,14,42),(12,-95,38,18,41),
                (69,-81,21,30,41),(60,-108,13,15,42),(303,140,46,55,-3)]:
        q.fit(*row,principal=True,measured=True)
    for part in [(59,-36,44.,199,144),(-138,82,-20.,188,209),(-97,-94,43.,160,150),
                 (55,99,-30.,264,128),(199,148,-3.,245,193),(-14,13,42.,264,358)]:
        q.fill(*part,spacing=1.62)
    q.garden(banyan,356)
    # River-facing stone quay, curving with the mapped edge at way 660406890.
    bank=[(22,-199),(23,-192),(47,-170),(71,-123),(123,-69),(141,-55),
          (175,-71),(113,-113),(89,-133),(51,-176)]
    s.paint(bank,.168,"a49780",PAVING,4.)
    s.mask.append(sp.Polygon(bank))
    for i,(x,z) in enumerate(bank[1:6]):
        post(s,x,z,4.36)
        banyan(s,x-4,z+6,1.31,57+i)
    with s.at(93,0,-107,43.):
        for i in range(18):
            z=-i*.898
            h=s.earth(0,z)
            s.box(0,h-.947,z,18.,2.38,.904,"bead93",STONE,solid=True)
    return s


def oldtowns(banyan,post):
    return [sanfang(banyan,post),songkou(banyan,post)]
