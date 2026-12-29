# SPDX-License-Identifier: GPL-3.0-or-later
"""Zhongzhou Island, after the western forecourt reopened in 2025.

Metres in a rotated local plan tied to the crossing (X east along the
island, Z towards Cangshan). OSM ways and photographic fittings are
documented in docs/strait-bridge-survey.md. Full-size collision volumes
follow the stepped wings and leave a free roadway below both terraces.
"""
from math import cos, sin, pi
from civic_geometry import Site, PLAIN, WINDOW, ROOF, STONE, LAMP, TREE, TILE, band, rect, loop

CREAM="dbc59a"
EDGE="f0e1bd"
BASE="a08a6b"
GOLD="ad8c4e"
LIGHT="ffc14d"
SLATE="796653"


def turret(s,x,z,w,top,spire=False):
    with s.at(x,0.,z):
        s.box(0.,(top+4.)*.5,0.,w,top-4.,w,CREAM,WINDOW,solid=True)
        for side in [-1.,1.]:
            for end in [-1.,1.]:
                s.box(side*w*.47,(top+5.)*.5,end*w*.47,.85,top-5.,.85,EDGE)
        for height,extra,depth in [(top-4.,.49,.72),(top-.44,1.53,.75)]:
            s.box(0.,height,0.,w+extra,depth,w+extra,EDGE)
        r=w*.475
        s.tube(0.,top,0.,r,1.49,CREAM,STONE,12,solid=True)
        ring=(1.,.24,.058) if spire else (1.,.94,.76,.49,.13)
        rise=w*(1.27 if spire else .59)
        for j in range(len(ring)-1):
            h=rise/(len(ring)-1)
            s.tube(0.,top+1.49+h*j,0.,r*ring[j],h,GOLD if spire else "a48656",TILE,12,r*ring[j+1],solid=True)
        s.tube(0.,top+rise+1.47,0.,.29,1.94,GOLD,PLAIN,7,.061)
        with s.detail():
            for side in [-1.,1.]:
                for j in [-1.,1.]:
                    s.box(side*w*.445,(top+6.)*.5,j*w*.512,.146,top-6.,.104,LIGHT,LAMP)
                s.box(0.,top-.973,side*w*.513,w,.13,.111,LIGHT,LAMP)
            for j in range(12):
                a=pi*j/6.
                b=(r*cos(a),top+1.49,r*sin(a))
                for k in range(1,len(ring)):
                    c=(r*ring[k]*cos(a),top+1.49+rise*k/(len(ring)-1),r*ring[k]*sin(a))
                    s.beam(b,c,.087,EDGE,PLAIN,5)
                    b=c


def wing(s,x,z,w,d,h,angle=0.):
    with s.at(x,0.,z,angle):
        s.box(0.,2.85,0.,w+.69,6.9,d+.6,BASE,STONE,solid=True)
        s.box(0.,(h+5.95)*.5,0.,w,h-5.95,d,CREAM,WINDOW,roof=SLATE,roof_style=ROOF,solid=True)
        for y in [8.93,h-4.6,h]:
            s.box(0.,y,0.,w+.96,.523,d+.88,EDGE)
        for sign in [-1.,1.]:
            s.box(0.,h+.24,sign*(d*.5+.23),w+.82,.202,.24,LIGHT,LAMP)
            s.box(sign*(w*.5+.31),h+.24,0.,.301,.202,d+.8,LIGHT,LAMP)
            with s.detail():
                n=max(1,round(w/8.78))
                for k in range(n+1):
                    u=(k/n-.5)*(w-.726)
                    s.box(u,(h+5.8)*.5,sign*d*.5,.73,h-5.8,.71,EDGE)
                    s.box(u,h-.18,sign*(d*.5+.151),1.1,1.18,.86,CREAM)
                    if k%2==0:
                        s.box(u,(h+6.3)*.5,sign*(d*.5+.361),.139,h-6.3,.108,LIGHT,LAMP)
                for y in [6.45,h-4.91]:
                    s.box(0.,y,sign*(d*.5+.423),w+.26,.156,.143,LIGHT,LAMP)


def forecourt(s):
    # The former commercial polygon wraps the crossing in an open C.
    # Keep the through road clear at grade. The two spans are supported
    # on either side of the carriageway, with an open sculpture court.
    cx,cz=-11.01,-10.
    hi=14.25
    for z in [-42.,22.]:
        s.box(11.,hi-.53,z,45.,1.06,15.78,"c78568",PLAIN,roof="cc8668",solid=True,floor=True)
        for x in [-13.55,16.43,30.76]:
            for sign in [-1.,1.]:
                s.box(x,5.64,z+sign*6.53,1.17,16.32,1.42,EDGE,STONE,solid=True)
        for sign in [-1.,1.]:
            s.box(11.,hi+.64,z+sign*7.67,45.,1.14,.335,EDGE)
            s.box(11.,hi-.75,z+sign*7.93,45.,.225,.188,LIGHT,LAMP)
        # A light canopy between the stair pavilions, above bus height.
        for x in [-9.47,14.97]:
            s.box(x,hi+2.98,z,6.34,.42,15.36,"ede1c1",floor=True)
            for j in (-1.,1.):s.box(x,hi+1.36,z+j*6.8,.26,2.76,.26,EDGE)
    def point(t,r,h):return (cx-r*cos(t),h,cz+r*sin(t))
    for j in range(30):
        a,b=(j/30.-.5)*pi,((j+1)/30.-.5)*pi
        def base(y):
            def edge(t,k):return (cx-56.*k*cos(t)-.5,y,cz+47.*k*sin(t))
            return [edge(a,.012),edge(a,1.),edge(b,1.),edge(b,.012)]
        s.loft(base(-1.88),base(7.14),"998477",STONE,roof="d5c7a3",solid=True)
        def section(y):
            return [point(a,24.15,y),point(a,40.91,y),point(b,40.91,y),point(b,24.15,y)]
        s.loft(section(hi-.96),section(hi),"bd705b",roof="ce8464",solid=True)
        s.face(section(hi-.96),"8a5644")
        for r in [24.17,40.91]:
            s.join([point(a,r,hi),point(b,r,hi)],[point(a,r,hi+1.08),point(b,r,hi+1.08)],"c3b9a5",closed=False)
            s.beam(point(a,r,hi+1.08),point(b,r,hi+1.08),.102,EDGE)
            s.beam(point(a,r,hi-.82),point(b,r,hi-.82),.113,LIGHT,LAMP)
        if j%2==0:
            for r in [25.94,39.21]:
                x,_,z=point(a,r,0.)
                s.tube(x,7.,z,.514,6.68,EDGE,STONE,8,solid=True)
        with s.detail():
            if j%3==0:
                for r in (27.4,37.88):
                    x,_,z=point(a,r,0.)
                    s.tube(x,hi,z,.43,.74,"7a5140",STONE,8)
                    s.tube(x,hi+.74,z,.716,1.28,"ad3225",PLAIN,8,.523)
    # A western public staircase faces the little waterfront plaza.
    for k in range(19):
        s.box(-51.5-k*.78,9.65-.172*k,-10.,.812,9.-.344*k,10.52,"d2b696",STONE)
    s.volume(-58.5,9.0,-10.,13.,3.7,10.52)


def zhongzhou():
    s=Site("fuzhou_zhongzhou","中洲岛",26.05070,119.30825,base=0.,
           near=2540.,far=17200.,source=[9211606,1539635751,1394128590,1394128591,1394128592])
    with s.at(angle=-28.666):
        s.clearance(101.,-9.,343.,112.)
        forecourt(s)
        # Measured east building outlines resolve into two long wings
        # and a lower central gallery around a recessed pair of roofs.
        wing(s,104.,-10.,112.,41.,18.21)
        wing(s,97.48,-47.81,126.91,19.84,25.52)
        wing(s,99.41,28.36,125.02,17.35,25.52)
        wing(s,44.,-10.,19.52,62.57,25.18)
        wing(s,166.,-10.,17.15,59.72,23.76)
        wing(s,210.19,-34.91,80.84,15.63,21.86,6.41)
        wing(s,209.81,14.65,79.69,16.32,21.86,-6.51)
        wing(s,247.22,-10.91,15.86,46.64,22.75)
        for side in (-1.,1.):
            for x,top in ((42.,30.9),(103.47,29.25),(157.1,30.34)):
                turret(s,x,-10.+side*39.,11.05,top)
            turret(s,179.8,-10.+side*29.3,13.91,27.44)
            turret(s,239.17,-10.+side*21.53,9.31,34.16,True)
            s.box(107.,17.83,-10.+side*25.8,90.41,4.32,15.93,"a1aa96",ROOF,roof="578e87",solid=True)
        turret(s,44.,-10.,15.33,31.23)
        # Keep the walkways and walls outside the road's swept corridor.
        for side in [-1.,1.]:
            with s.at(97.,0.,-10.+side*52.4):
                s.box(0.,2.,0.,133.9,8.71,7.57,"928470",STONE,roof="bcad92",solid=True)
                s.box(0.,6.73,side*3.48,134.,.82,.55,"d2c4ac",STONE)
                for k in range(13):
                    x=k*9.77-57.
                    s.tube(x,5.82,side*1.38,.31,4.79,"735336",PLAIN,6)
                    s.loft(band([(x+a,b+side*1.38) for a,b in loop(2.81,2.68,7)],9.33),
                           band([(x+a,b+side*1.38) for a,b in loop(3.62,3.38,7)],11.4),"334c2c",TREE,cap=False)
                    s.loft(band([(x+a,b+side*1.38) for a,b in loop(3.62,3.38,7)],11.4),
                           band([(x+a,b+side*1.38) for a,b in loop(1.81,1.78,7)],14.23),"4f6c36",TREE)
    return s
