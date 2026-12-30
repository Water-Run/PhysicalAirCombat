# SPDX-License-Identifier: GPL-3.0-or-later
"""Skyline silhouettes from public site footprints and published overall heights.

The local sections are original artistic estimates. Distinct vertical
profiles feed both the surface mesh and the eight-corner contact groups.
"""
from math import pi,sin,cos
from civic_geometry import (
    PLAIN,STONE,BEACON,CANOPY,LAMP,SCREEN,GLASS,LOUVRE,GRID,ROOF,OFFICE,
    PAVING,loop,rect,band,
)

CURTAIN=38
FRAME=39


def corners(w,d,cut=.15):
    """Chamfered floorplate, clockwise in screen-space X/Z."""
    b,z=w*.5,d*.5
    t=cut*min(w,d)
    return [(-b+t,-z),(b-t,-z),(b,-z+t),(b,z-t),
            (b-t,z),(-b+t,z),(-b,z-t),(-b,-z+t)]


def pier(s,w,d,bottom,top,colour="518394",*,shrink=1.,bevel=.15,skin=CURTAIN):
    a=band(corners(w,d,bevel),bottom)
    b=band(corners(shrink*w,shrink*d,bevel),top)
    s.loft(a,b,colour,skin,solid=True,roof="697a7f",roof_style=ROOF)
    if bottom>1.:s.face(a,"76878c",CANOPY)


def trim(s,w,d,y,tone="acbdbe",height=.64,bevel=.15,style=FRAME):
    ps=corners(w,d,bevel)
    s.join(band(ps,y),band(ps,y+height),tone,style)


def beacon(s,x,y,z,r=.37):
    s.box(x,y,z,r*1.7,r*1.36,r*1.7,"ed5740",BEACON)


def fins(s,w,d,y0,y1,factor,bevel,colour,diameter):
    for x,z in corners(w,d,bevel):
        s.beam((x,y0,z),(x*factor,y1,z*factor),diameter,colour,FRAME)


def roof_pole(s,y,top,*,x=0.,z=0.,radius=.45):
    h=top-y
    s.tube(x,y,z,radius,h,"b3bfbc",PLAIN,6,radius*.36,solid=True)
    beacon(s,x,top,z)


def taipei(s,r):
    """Podium, a tapered base and eight stacked flared groups."""
    x,z=s.local(25.0339726,121.5644968)
    x,z=x*s.cs+z*s.sn,z*s.cs-x*s.sn
    s.sources.append("w1159328965")
    with s.at(x,0.,z,91.2-r["yaw"]):
        s.clearance(0.,0.,143.,134.)
        pier(s,142.,134.,-5.,26.,"9baaa6",skin=STONE,bevel=.06)
        pier(s,136.,126.,25.7,33.9,"5e8b89",bevel=.08)
        for sign in (-1.,1.):
            s.box(0.,15.,sign*67.1,112.,15.4,1.1,"78a4a3",GLASS)
            s.box(sign*71.,14.,0.,1.13,18.8,105.,"93b0b0",GLASS)
            s.box(0.,6.4,sign*68.,94.,.89,8.7,"cedbd7",CANOPY,solid=True,floor=True)
            for j in (-2,-1,0,1,2):
                s.box(j*19.,27.,sign*61.,.91,6.4,7.1,"b0bcb6",STONE)
    # The smaller upper observation-deck outline locates the shaft,
    # not the centroid of the attached shopping block.
    s.clearance(0.,0.,72.,72.)
    pier(s,72.,72.,-6.,118.,"347970",shrink=.668,bevel=.09)
    fins(s,72.7,72.7,0.,118.,.668,.09,"84a7a1",.89)
    for j in range(8):
        y=118.+j*34.5
        pier(s,45.5,45.5,y-.18,y+2.14,"264c51",skin=LOUVRE,bevel=.075)
        pier(s,45.6,45.6,y+2.,y+34.5,"2e7a74",shrink=1.19,bevel=.075)
        trim(s,54.47,54.47,y+33.24,"92aca5",1.04,.075)
        fins(s,45.94,45.94,y+2.28,y+34.,1.193,.075,"8ac0b1",.67)
        for angle in range(0,360,90):
            with s.at(angle=angle):
                # A recessed spandrel and a pair of layered ornament
                # motifs break up the eight identical window grids.
                s.box(0.,y+2.36,-23.13,19.6,1.52,1.21,"1a4f4a",SCREEN)
                for sign in (-1.,1.):
                    s.beam((sign*5.,y+32.8,-27.3),(sign*3.,y+29.1,-26.7),.61,"496c65",FRAME)
                    with s.detail():
                        s.beam((sign*3.,y+29.1,-26.7),(0.,y+30.1,-26.9),.59,"7c998e",FRAME)
                        for k in (5.,10.,15.):
                            s.beam((k*sign,y+2.,-22.96),
                                   (k*1.19*sign,y+33.,-27.25),.243,"718f82",FRAME)
    pier(s,47.,47.,394.,402.,"48857f",bevel=.09)
    pier(s,34.,34.,402.,422.,"397973",shrink=1.118,bevel=.08)
    pier(s,29.,29.,422.,436.,"608e85",shrink=.913,bevel=.075)
    pier(s,20.,20.,436.,447.7,"417d78",bevel=.139)
    for level in [400.,419.5,434.,445.]:
        width=48. if level<405. else 38.2 if level<423. else 28. if level<440. else 20.3
        trim(s,width,width,level,"b8bb9b",.89,.08)
    s.tube(0.,447.7,0.,5.8,10.3,"77999a",LOUVRE,8,4.2,solid=True)
    s.tube(0.,458.,0.,3.9,32.,"799f94",FRAME,8,1.84,solid=True)
    for y in [462.,467.,472.,477.,482.]:
        s.tube(0.,y,0.,4.1-(y-462.)*.069,.47,"c0bfa0",CANOPY,8)
    roof_pole(s,489.5,508.,radius=1.46)


def kaohsiung(s,r):
    """A paired base leaves a deep open notch below the centre tower."""
    s.clearance(0.,0.,140.,64.)
    pier(s,140.,65.,-5.,21.,"a0b1ad",bevel=.11)
    for side in (-1.,1.):
        with s.at(45.1*side,0.,0.):
            pier(s,47.7,56.,21.,168.,"387b7b",bevel=.156)
            pier(s,43.3,50.5,168.,183.,"4a8680",bevel=.155)
            fins(s,48.,56.4,21.,168.,1.,.156,"acc8bc",.83)
            for y in (55.,91.,128.,164.):
                trim(s,48.1,56.45,y,"466961",1.55,.156,LOUVRE)
            pier(s,34.,43.,183.,191.,"8aada4",bevel=.153,skin=LOUVRE)
            for sign in (-1.,1.):
                s.box(0.,91.,28.02*sign,7.8,137.,1.41,"57817d",FRAME)
    # Shoulders bridge the two outer blocks. Do not fill the open
    # volume below the bridge with a single rectangular collision solid.
    pier(s,101.,44.,145.,174.,"38776f",bevel=.15)
    for side in (-1.,1.):
        s.beam((side*17.2,145.5,-20.),(side*28.8,114.,-20.),2.1,"82a79e",FRAME)
    pier(s,55.,54.,171.,313.,"357a75",bevel=.17)
    fins(s,55.4,54.4,171.,313.,1.,.17,"92bcb2",.89)
    for y in (189.,225.,262.,298.,311.):trim(s,55.7,54.7,y,"5b9387",1.31,.17)
    pier(s,48.,45.,313.,330.,"4c857e",bevel=.15)
    pier(s,34.,30.,330.,341.,"789e93",bevel=.16)
    pier(s,20.,19.,341.,347.5,"9ea89b",bevel=.13,skin=LOUVRE)
    roof_pole(s,347.5,378.,radius=1.6)


def bank(s,r):
    """Four triangular prisms meet along a common central axis."""
    w,d=r["w"]*.5,r["d"]*.5
    s.clearance(0.,0.,w*2.+2.,d*2.+2.)
    pier(s,w*2.04,d*2.04,-7.,10.,"afafb0",skin=STONE,bevel=.06)
    points=[(-w,-d),(w,-d),(w,d),(-w,d)]
    heights=[315.,235.,158.,81.]
    edges=[280.,199.,122.,49.]
    for i,(x,z) in enumerate(points):
        u,v=points[(i+1)%4]
        lo,hi=edges[i],heights[i]
        low=[(0.,10.,0.),(x,10.,z),(u,10.,v)]
        high=[(0.,hi,0.),(x,hi,z),(u,lo,v)]
        s.join(low,high,"436881",CURTAIN)
        s.face(high,"6b8b9c",CURTAIN,up=True)
        # Partition a triangular floor into quadrilateral solids sharing
        # edges, avoiding a collapsed fourth vertex in the solver.
        def quad(q,k):
            def mid(a,b):return tuple((u+v)*.5 for u,v in zip(a,b))
            c=tuple(sum(t[j] for t in q)/3. for j in range(3))
            return [q[k],mid(q[k],q[(k+1)%3]),c,mid(q[k],q[k-1])]
        for k in range(3):s.solid(quad(low,k),quad(high,k))
        for j in range(3):
            s.beam(high[j],high[(j+1)%3],.878,"c7d6dc",FRAME)
        # Visible X-braces on each exterior face, clipped at the taper.
        s.beam((x,8.,z),(x,hi,z),1.14,"c7d6dc",FRAME)
        s.beam((u,8.,v),(u,lo,v),1.14,"c7d6dc",FRAME)
        y=10.
        while y+6.<lo:
            end=min(y+38.,lo)
            s.beam((x,y,z),(u,end,v),.84,"dfebea",FRAME)
            s.beam((x,end,z),(u,y,v),.84,"dfebea",FRAME)
            y=end
        s.beam((x,lo,z),(u,lo,v),.72,"ccdbdf",FRAME)
    roof_pole(s,306.,367.4,x=-5.2,z=-6.9,radius=.72)
    roof_pole(s,305.,359.7,x=-16.8,z=-17.8,radius=.61)


def taper(s,r):
    """Upright perimeter fins follow the changing office-floor sections."""
    h,w,d=r["height"],r["w"],r["d"]
    name=r["form"]
    if name=="pingan":
        stops=[(0.,1.),(.081,.996),(.45,.945),(.751,.874),(.864,.841),(.994,.081),(1.,.053)]
        skin,metal,edge="426984","e3e7e6",.128
    elif name=="icc":
        stops=[(0.,1.18),(.07,.975),(.35,.93),(.84,.904),(.962,.94),(1.,.953)]
        skin,metal,edge="51798d","a4b8c2",.092
    elif name=="ifc":
        stops=[(0.,1.),(.74,.993),(.9,.969),(.95,.91),(.976,.859),(1.,.67)]
        skin,metal,edge="7694a4","b4c3c8",.19
    elif name=="trade":
        stops=[(0.,1.),(.36,.97),(.66,.886),(.781,.79),(.866,.651),(.923,.38),(.961,.16)]
        skin,metal,edge="507a8b","b4c7cf",.162
    else:
        stops=[(0.,1.),(.57,.966),(.85,.936),(.964,.816),(1.,.69)]
        skin,metal,edge="758f9b","bdc7c7",.184
    s.clearance(0.,0.,w*1.019,d*1.019)
    pier(s,w*.95,d*.95,-6.,h*.037,"899fa3",skin=GLASS,bevel=edge)
    for j,((a,pa),(b,pb)) in enumerate(zip(stops,stops[1:])):
        start=max(a*h,.036*h)
        end=b*h
        pier(s,w*pa,d*pa,start,end,skin,shrink=pb/pa,bevel=edge)
        trim(s,w*pb+.4,d*pb+.4,end-1.72,metal,1.59,edge)
        fins(s,w*pa+.56,d*pa+.56,start,end,pb/pa,edge,metal,1.31 if name=="pingan" else .62)
        if name=="pingan":
            # Silver, folded corner piers run as uninterrupted straight
            # facets from the shoulder to the cap. Broad front plates
            # retain their shape when individual mullions are sub-pixel.
            for k in range(8):
                x,z=corners(w,d,edge)[k]
                def rib(level,f):
                    reach=max(.3,min(2.53,5.41*f))
                    a=x*f
                    b=z*f
                    if abs(x)>abs(z):
                        a+=.84 if x>0 else -.84
                        return [(a,level,b-reach),(a,level,b+reach)]
                    b+=.84 if z>0 else -.84
                    return [(a-reach,level,b),(a+reach,level,b)]
                s.face(rib(start,pa)+rib(end,pb)[::-1],"f0f1ee",FRAME)
        for k in range(4):
            with s.at(angle=k*90.):
                outer,span=(d,w) if k%2==0 else (w,d)
                if name=="ifc" and a>=.9:
                    for t in (-.33,-.25,0.,.25,.33):
                        u=t*span
                        s.beam((u*pa,start,-pa*outer*.51),(u*pb,end,-pb*outer*.514),.67,metal,FRAME)
                if name=="pingan":
                    s.beam((0.,start,-pa*outer*.514),(0.,end,-pb*outer*.514),.56,metal,FRAME)
                    if j==4:
                        for sign in (-1.,1.):
                            u=span*.367*sign
                            s.face([(0.,start,-pa*outer*.504),(u*pa,start,-pa*outer*.504),
                                    (u*pb,end,-pb*outer*.504)],"b0c2cc" if sign<0 else "7494a2",FRAME)
                if a>.88:continue
                with s.detail():
                    for v in range(-4,5):
                        u=v*span*.063
                        s.beam((u*pa,start,-pa*outer*.501),(u*pb,end,-pb*outer*.501),
                               .158 if name=="icc" else .227,metal,FRAME)
    if name=="trade":
        roof_pole(s,h*.952,h,radius=1.01)
    else:beacon(s,0.,h,0.)
    if name=="ifc":
        for k in range(8):
            t=k*pi/4.+pi/8.
            x=cos(t)*w*.421
            z=sin(t)*d*.421
            s.beam((x,h*.964,z),(x*.86,h,z*.86),1.15,"c6d0d3",FRAME)


def greenland(s,r):
    """Round twin towers in Honggutan with a diagonal second skin."""
    h=r["height"]
    s.clearance(0.,0.,r["w"],r["d"])
    s.tube(0.,-4.,0.,22.,h+4.,"427b90",CURTAIN,20,22.55,solid=True)
    for y in (12.,51.,96.,141.,188.,235.,279.,296.):
        s.tube(0.,y,0.,22.79,1.22,"91aebc",FRAME,20)
    for j in range(16):
        t=j*pi*.125
        for sign in (-1.,1.):
            for k in range(8):
                def exterior(i):
                    u=t+sign*i*pi/8.
                    return (22.79*cos(u),11.+36.*i,22.79*sin(u))
                s.beam(exterior(k),exterior(k+1),.214,"9ab8c4",FRAME)
    beacon(s,0.,h+.1,0.)


BUILDERS={"taipei":taipei,"twin":kaohsiung,"prism":bank,"ifc":taper,
          "pingan":taper,"south":taper,"trade":taper,"icc":taper,"greenland":greenland}
