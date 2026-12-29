# SPDX-License-Identifier: GPL-3.0-or-later
"""The planted deck and two curved shopping wings of the Haixia campus."""

from math import atan2, ceil, degrees, hypot
from civic_geometry import SCREEN, STONE, PLAIN, ROOF, GLASS, CANOPY, MARK

RETAIL=26
GREENROOF=27


def arcade(s,route,width):
    # Plan stations come from the two OSM retail outlines. A single
    # longitudinal section gives both sides the same rising planted roof.
    def point(i,side):
        x,z=route[i]
        if i==0 or (x>0 and route[i-1][0]<0):
            px,pz=x,z
        else:px,pz=route[i-1]
        if i==len(route)-1 or (x<0 and route[i+1][0]>0):
            qx,qz=x,z
        else:qx,qz=route[i+1]
        a,b=qx-px,qz-pz
        r=hypot(a,b)
        xx=x-side*width*.5*b/r
        zz=z+side*width*.5*a/r
        # East rises toward Fuwan Road. West meets the lower entrance
        # plazas. Floor bands are approximate, not individual tenancies.
        height=5.36+5.63*min(1.,(x+270.)/260.)+max(0.,x-.5)*.039
        return xx,s.earth(x,z)+height,zz
    def lower(p,d):
        x,y,z=p
        return x,y-d,z
    def lerp(p,q,f):
        return tuple(a+f*(b-a) for a,b in zip(p,q))
    for j,(p,q) in enumerate(zip(route,route[1:])):
        if p[0]<0. and q[0]>0.:continue
        length=hypot(p[0]-q[0],p[1]-q[1])
        top=[point(j,-1.),point(j+1,-1.),point(j+1,1.),point(j,1.)]
        base=[(x,s.earth(x,z)-5.,z) for x,y,z in top]
        s.loft(base,top,"878e93",RETAIL,roof="b3b1a7",roof_style=STONE,solid=True)
        # A garden strip flanked by a low parapet and a viewing path.
        turf=[point(j,-.637),point(j+1,-.637),point(j+1,.573),point(j,.573)]
        s.face([lower(v,-.244) for v in turf],"647d43",GREENROOF,up=True)
        for side in [-1.,1.]:
            a,b=point(j,side),point(j+1,side)
            s.beam(a,b,.423,"b9b9ac",CANOPY)
            s.beam(lower(a,.53),lower(b,.53),.176,"ffca87",SCREEN)
            with s.detail():
                s.beam(lower(a,-.83),lower(b,-.83),.102,"a8b3b9",CANOPY)
                count=max(2,ceil(length/6.5))
                for k in range(count):
                    loc=lerp(a,b,k/count)
                    x,y,z=loc
                    bed=s.earth(x,z)
                    s.beam((x,bed-.22,z),lower(loc,-.926),.256,"c7ccc4",CANOPY)
                    end=lerp(a,b,(k+1)/count)
                    z2=s.earth(end[0],end[2])
                    for h in (4.63,9.21,13.81,18.37):
                        if min(y-bed,end[1]-z2)<h+1.34:break
                        s.beam((x,bed+h,z),(end[0],z2+h,end[2]),.281,"bdbbb0",CANOPY)
                # Stagger skylights and planter kerbs along the roof.
                for k in range(ceil(length/22.)):
                    u=(k+.38)/ceil(length/22.)
                    v=lerp(point(j,side*.62),point(j+1,side*.62),u)
                    dx=degrees(atan2(q[1]-p[1],q[0]-p[0]))
                    with s.at(v[0],v[1],v[2],dx):
                        s.box(0,.65,0,5.65,.795,2.54,"657e89",GLASS,roof="6b8291",roof_style=ROOF)
        with s.detail():
            s.beam(lower(turf[0],-.23),lower(turf[1],-.23),.188,"a2ab8a",PLAIN)
            s.beam(lower(turf[2],-.23),lower(turf[3],-.23),.188,"a2ab8a",PLAIN)


def overpass(s,p,q,width,*,roof=False):
    x,z=p
    tx,tz=q
    length=hypot(tx-x,tz-z)
    angle=degrees(atan2(tz-z,tx-x))
    # Walkways span between occupied structures. Only bearings and the
    # overhead deck form obstacles; open bays are not filled-in boxes.
    y=max(s.earth(x,z),s.earth(tx,tz))+6.27
    with s.at((x+tx)*.5,0.,(z+tz)*.5,angle):
        s.box(0.,y,0.,length,1.07,width,"999991",STONE,solid=True,floor=True)
        for sign in (-1.,1.):
            s.box(.0,y+.981,sign*(width*.5-.15),length,1.17,.258,"9cabae",GLASS)
            s.box(.0,y+1.58,sign*(width*.5-.15),length,.18,.29,"fff4cc",SCREEN)
        if roof:
            s.box(.0,y+4.18,0.,length,.31,width+.41,"8896a1",ROOF,solid=True,floor=True)
        n=max(1,round(length/21.))
        for j in range(1,n):
            u=-length*.5+length*j/n
            for side in (-1.,1.):
                z1=side*width*.303
                bed=s.earth(u,z1)
                s.box(u,(y+bed-2.)*.5,z1,1.27,y-bed+1.5,1.21,"9a9793",STONE,solid=True)
        if roof:
            for j in range(1,max(2,round(length/6.2))):
                u=-length*.5+length*j/max(2,round(length/6.2))
                for side in (-1.,1.):
                    s.box(u,y+2.32,side*width*.47,.25,3.44,.25,"b2b9be",PLAIN)


def centre(s):
    for side in (-1.,1.):
        x=side*36.-2.5
        overpass(s,(x,-402.),(x,-126.),14.8)
        overpass(s,(side*43.,-369.),(side*116.,-421.),12.61,roof=True)
        overpass(s,(side*50.,-290.),(side*122.,-346.),8.4)
    for z in (-278.,-227.):
        overpass(s,(-29.,z),(22.,z),21.5)
    # The square contains five planted inset islands between the elevated
    # walkways, preserving the passage under the central links.
    for z in (-361.,-321.,-253.,-192.,-160.):
        s.paving(-2.8,z,31.,13.,.269,"6e8063",MARK,6.)
        s.paving(-2.8,z,25.,8.7,.282,"879073",MARK,6.)
