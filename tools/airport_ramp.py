# SPDX-License-Identifier: GPL-3.0-or-later
"""Passenger-apron markings and original unbranded parked aircraft.

These are static parts of the scene. The number and position of aircraft
are illustrations. The simulator never uses them as controllable aircraft,
operating procedures, scheduled flights, or a record of real occupants.
"""
from math import cos, degrees, pi, sin
import numpy as np
import shapely as sp

from civic_geometry import PLAIN, ROOF, rect

# Leave preview and uncertain sites empty. The count is a rendering budget,
# not an estimate of traffic. Only completely supported clear bays qualify.
BUDGET = {
    "changle_terminals":2,"gaoqi_terminals":2,"terminal_zssm":1,
    "terminal_zsqz":2,"terminal_zgsz":3,"terminal_vhhh":3,"terminal_rctp":3,
    "terminal_zsgz":1,"terminal_zscn":2,"terminal_zswz":2,"terminal_rcss":1,
    "terminal_rckh":1,"terminal_roig":1,"terminal_zgmx":1,
}
PAINTS=("26798b","bd693f","5571a5","346159")


def reserve(s,x,z,turn=0.):
    """Defer selection until neighboring halls and boarding bridges exist."""
    if s.key not in BUDGET:return
    if not hasattr(s,"bays"):s.bays=[]
    a,_,b=s.point((x,0.,z))
    s.bays.append((a,b,degrees(s.angle)+turn))


def section(x,y,z,ry,rz,steps=10):
    return [(x,y+ry*cos(2.*pi*j/steps),z+rz*sin(2.*pi*j/steps)) for j in range(steps)]


def airliner(s,paint):
    """Local nose at zero, tail along +X. Wheels bear on sampled pavement."""
    shell="e4e6df"
    shadow="4d5861"
    # In the fuselage and nacelles the longitudinal contact sections
    # coincide with those of the drawn shell. Internal cap faces are omitted.
    slices=[(0.,3.02,.29,.23),(1.46,3.13,1.09,1.18),(3.9,3.41,1.72,1.65),
            (6.,3.46,1.88,1.78),(25.9,3.46,1.88,1.78),
            (29.8,3.66,1.52,1.5),(32.,3.91,1.13,1.08),(35.7,4.57,.34,.31)]
    rings=[section(x,y,0.,a,b,12) for x,y,a,b in slices]
    for i,(a,b) in enumerate(zip(rings,rings[1:])):
        s.loft(a,b,shell if i<6 else "d9e0dd",PLAIN,solid=True,cap=False)
    for end in [rings[0][::-1],rings[-1]]:s.face(end,shadow)
    # The fin and root fairing are swept and have full thickness.
    lower=[(26.1,4.48,-.49),(33.88,4.44,-.49),(33.88,4.44,.49),(26.1,4.48,.49)]
    tip=[(31.87,11.73,-.14),(34.76,11.73,-.14),(34.76,11.73,.14),(31.87,11.73,.14)]
    s.loft(lower,tip,paint,PLAIN,solid=True)
    for side in (-1.,1.):
        line_z=1.784*side
        # Wrap-around cockpit glazing rests on the nose shell.
        s.face([(1.35,3.45,1.11*side),(2.32,4.18,1.043*side),
                (3.83,4.22,1.49*side),(3.55,3.68,1.65*side)],"243e52")
        s.face([(1.37,3.49,0.),(2.11,4.46,0.),(2.33,4.2,1.047*side),
                (1.35,3.46,1.12*side)],"284054")
        s.face([(6.,3.48,line_z),(26.,3.48,line_z),(26.,3.06,line_z),
                (6.,3.06,line_z)],paint)
        # The wings rise with span and taper through the trailing edge.
        wing=[(10.71,2.61,1.22*side),(18.39,2.58,1.21*side),
              (20.68,3.91,16.37*side),(19.29,3.95,16.37*side)]
        roof=[(x,y+(.83 if i<2 else .152),z) for i,(x,y,z) in enumerate(wing)]
        s.loft(wing,roof,"939fa5",ROOF,roof="c0c7c7",solid=True)
        s.face(wing,"86969e")
        base=[(19.28,3.91,16.32*side),(20.69,3.91,16.32*side),
              (20.69,3.91,16.42*side),(19.28,3.91,16.42*side)]
        high=[(20.25,5.43,16.91*side),(20.91,5.43,16.91*side),
              (20.91,5.43,16.99*side),(20.25,5.43,16.99*side)]
        s.loft(base,high,paint,PLAIN,solid=True)
        tail=[(28.54,4.7,.61*side),(33.47,4.8,.61*side),
              (35.27,5.31,6.24*side),(33.84,5.31,6.24*side)]
        s.loft(tail,[(x,y+.253,z)for x,y,z in tail],shell,PLAIN,solid=True)
        s.face(tail,"a9b3b0")
        # Engine nacelles, intake lips and exhaust plugs.
        z=side*5.36
        s.box(14.36,2.77,z,3.16,1.28,.61,shadow,solid=True)
        rows=[section(x,y,z,r,r,8) for x,y,r in
              ((11.07,1.82,.905),(11.39,1.82,1.03),(13.85,1.88,.961),(15.31,1.93,.578))]
        for j,(a,b) in enumerate(zip(rows,rows[1:])):
            s.loft(a,b,["cdd6dc",paint,"8b9597"][j],PLAIN,solid=True,cap=False)
        s.face(rows[0][::-1],"242b2e")
        s.face(rows[-1],"343a3d")
        # A planted pair of main bogies and the rear door row.
        with s.detail():
            for j in range(28):
                x=6.19+j*.71
                if j in (10,11):continue
                s.face([(x,3.71,line_z),(x+.323,3.71,line_z),
                        (x+.323,4.097,line_z*.956),(x,4.097,line_z*.956)],"365568")
            for x in (6.2,25.5):
                s.box(x,3.29,side*1.77,.037,1.44,.063,shadow)
            for j in range(12):
                a=j*pi/6.
                s.beam((11.03,1.82,z),(11.,1.82+.742*cos(a),z+.742*sin(a)),.032,"778186")
            s.face(section(10.96,1.82,z,.21,.21,8),"919a99")
            s.beam((12.21,3.48,1.67*side),(19.61,4.16,16.*side),.082,"cfd6db")
            s.beam((32.4,10.46,.261*side),(34.22,9.76,.238*side),.17,"e6d591")
    for x,z in ((3.94,0.),(16.1,-3.61),(16.1,3.61)):
        floor=s.earth(x,z)+.111
        height=(1.94 if x<5. else 3.04)-floor
        s.tube(x,floor+.21,z,.169,height,"777d7f",PLAIN,6,solid=True)
        for side in (-1.,1.):
            a=z+.147*side
            b=z+.411*side
            radius=.343 if x<5. else .465
            def tread(offset):
                return [(x+radius*cos(j*pi/4.),floor+radius*(1.+sin(j*pi/4.)),offset) for j in range(8)]
            s.loft(tread(a),tread(b),"272a2a",PLAIN,solid=True)
            s.face(tread(a),"303332")
            with s.detail():
                s.box(x,floor+radius,b,.254,.262,.09,"a0aca7")


def ready(s):
    """Select collision-free bays on hardscape and apply both LODs."""
    from civic_airports import APRON
    if not getattr(s,"bays",None):return
    hard=sp.union_all([p for _,p,_,style,_,_ in s.pavement if style==APRON])
    if hard.is_empty:return
    obstacles=np.asarray(s.blocks,dtype=float)[:,:,[0,2]]
    occupied=sp.STRtree(sp.convex_hull(sp.multipoints(obstacles)))
    count=0
    zones=[]
    # Prefer a middle bay to keep end service roads usable and distribute
    # the few parked silhouettes between distant concourses where possible.
    bays=sorted(enumerate(s.bays),key=lambda row:((row[0]*7+3)%len(s.bays),row[0]))
    for _,(x,z,turn) in bays:
        if count>=BUDGET[s.key]:break
        with s.at(x,0.,z,turn):
            corners=[s.point((17.88+a,0.,b)) for a,b in rect(38.6,35.6)]
            area=sp.Polygon([(u,v) for u,_,v in corners])
            if not hard.covers(area) or len(occupied.query(area,predicate="intersects")):continue
            if any(area.distance(item)<46. for item in zones):continue
            ground=[s.earth(u,v) for u in (0.,4.,16.,36.) for v in (-17.,0.,17.)]
            if max(ground)-min(ground)>.38 or min(ground)+s.base<1.:continue
            begin=len(s.blocks)
            with s.at(y=s.earth(16.1,0.)):
                airliner(s,PAINTS[(count+sum(map(ord,s.key)))%len(PAINTS)])
            if not hasattr(s,"parked"):s.parked=[]
            s.parked.append((begin,len(s.blocks)-begin))
            count+=1
            zones.append(area)
            s.mask.append(area)
    print(s.key,"parked civil silhouettes",count,"of",len(s.bays),"tested bays",flush=True)
