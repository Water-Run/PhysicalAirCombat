# SPDX-License-Identifier: GPL-3.0-or-later
"""Passenger-apron markings and original unbranded parked aircraft.

These are static parts of the scene. The number and position of aircraft
are illustrations. The simulator never uses them as controllable aircraft,
operating procedures, scheduled flights, or a record of real occupants.
"""
from math import cos, degrees, hypot, pi, sin
import numpy as np
import shapely as sp

from civic_geometry import BEACON, CANOPY, GLASS, GRID, LOUVRE, PLAIN, ROOF, SCREEN, rect

# Leave preview and uncertain sites empty. The count is a rendering budget,
# not an estimate of traffic. Only completely supported clear bays qualify.
BUDGET = {
    "changle_terminals":2,"gaoqi_terminals":2,"terminal_zssm":1,
    "terminal_zsqz":2,"terminal_zgsz":22,"terminal_vhhh":22,"terminal_rctp":3,
    "terminal_zsgz":1,"terminal_zscn":2,"terminal_zswz":2,"terminal_rcss":1,
    "terminal_rckh":1,"terminal_roig":1,"terminal_zgmx":1,
}
PAINTS=("26798b","bd693f","5571a5","377060","b1742d","494979","2d7596","ad3d43")


def reserve(s,x,z,turn=0.):
    """Defer selection until neighboring halls and boarding bridges exist."""
    if s.key not in BUDGET:return
    if not hasattr(s,"bays"):s.bays=[]
    a,_,b=s.point((x,0.,z))
    group=getattr(s,"stand_group",None)
    s.bays.append((a,b,degrees(s.angle)+turn,group))


def section(x,y,z,ry,rz,steps=10):
    return [(x,y+ry*cos(2.*pi*j/steps),z+rz*sin(2.*pi*j/steps)) for j in range(steps)]


def fuselage(s,rings,paint):
    """Continuous vertex normals along consecutive transverse sections.

    The upright normal follows the true slope of each section. Both
    meshes and the collision hull use identical points on those sections.
    """
    points=np.array(rings)
    n=points.shape[1]
    along=np.gradient(points,axis=0)
    around=np.roll(points,-1,axis=1)-np.roll(points,1,axis=1)
    direction=np.cross(around,along)
    direction/=np.linalg.norm(direction,axis=2)[:,:,None]
    direction[:,:,[0,2]]=direction[:,:,[0,2]] @ np.array([[s.cs,s.sn],[-s.sn,s.cs]])
    for i,(a,b) in enumerate(zip(rings,rings[1:])):
        ink=paint if i<len(rings)-2 else "d9e0dd"
        with s.detail(False):
            s.loft(a,b,ink,PLAIN,solid=True,cap=False)
        for j in range(n):
            k=(j+1)%n
            keys=((i,j),(i,k),(i+1,k),(i+1,j))
            p=[s.point(points[t])for t in keys]
            normals=[tuple(direction[t])for t in keys]
            uv=[(points[t][0],t[1]*.75)for t in keys]
            s.high.patch(p,normals,uv,PLAIN,ink,s.seed)


def windshield(s,sections,side):
    """Set each glazing panel into the swept nose at its own section."""
    x,y,ry,rz=np.asarray(sections).T
    def point(u,angle):
        v=angle*pi/180.
        return (u,np.interp(u,x,y)+(np.interp(u,x,ry)+.027)*cos(v),
                side*(np.interp(u,x,rz)+.034)*sin(v))
    for low,high in ((2.,27.),(28.5,48.),(49.7,67.5)):
        def bottom(t):return point(1.715+.000366*t*t,t)
        def top(t):return point(2.647+.000363*t*t,t*.923)
        mid=(low+high)*.5
        for a,b in ((low,mid),(mid,high)):
            s.face([bottom(a),top(a),top(b),bottom(b)],"213a4a")
            s.beam(top(a),top(b),.028,"8295a2")
            s.beam(bottom(a),bottom(b),.022,"697880")
        s.beam(bottom(low),top(low),.038,"aab4ba")
        s.beam(bottom(high),top(high),.038,"aab4ba")


def swept_wing(s,side):
    """Lens-shaped leading edge and thin trailing edge over a rising span."""
    # Span, leading/trailing X, centre height and thickness
    sections=((1.21,10.71,18.39,3.014,.842),(5.62,13.09,19.31,3.26,.671),
              (11.97,16.82,20.21,3.71,.321),(16.37,19.29,20.68,4.012,.144))
    chords=((0.,-.072,.066),(.036,-.313,.307),(.162,-.452,.462),
            (.393,-.457,.547),(.804,-.11,.196),(1.,-.053,.042))
    def sample(section,point):
        z,x,y,h,depth=section
        t,lo,hi=point
        return [(x+(y-x)*t,h+depth*k,z*side) for k in (lo,hi)]
    for inner,outer in zip(sections,sections[1:]):
        for k,(a,b) in enumerate(zip(chords,chords[1:])):
            lower,upper=zip(sample(inner,a),sample(inner,b),sample(outer,b),sample(outer,a))
            s.solid(lower,upper)
            s.face(upper,("86949d","a2b0b5","c9cecd","c3c8c8","a9b6bc")[k],PLAIN,up=True)
            s.face(lower,"88979f")
            if k in (0,4):
                i,j=(0,3)if not k else (1,2)
                s.face([lower[i],lower[j],upper[j],upper[i]],"879098")
            if outer is sections[-1]:
                s.face([lower[2],lower[3],upper[3],upper[2]],"71858e")
            if k==4:
                with s.detail():s.beam(upper[0],upper[3],.026,"7d8e95")


def airliner(s,paint):
    """Local nose at zero, tail along +X. Wheels bear on sampled pavement."""
    shell="e4e6df"
    shadow="4d5861"
    detailed=s.key in ("terminal_zgsz","terminal_vhhh")
    # In the fuselage and nacelles the longitudinal contact sections
    # coincide with those of the drawn shell. Internal cap faces are omitted.
    slices=[(0.,3.02,.29,.23),(1.46,3.13,1.09,1.18),(3.9,3.41,1.72,1.65),
            (6.,3.46,1.88,1.78),(25.9,3.46,1.88,1.78),
            (29.8,3.66,1.52,1.5),(32.,3.91,1.13,1.08),(35.7,4.57,.34,.31)]
    if detailed:
        slices[1:1]=[(.34,3.015,.631,.642),(.81,3.069,.826,.901)]
        slices.insert(4,(2.78,3.324,1.547,1.486))
    rings=[section(x,y,0.,a,b,16 if detailed else 12) for x,y,a,b in slices]
    if detailed:
        fuselage(s,rings,shell)
    else:
        for i,(a,b) in enumerate(zip(rings,rings[1:])):
            s.loft(a,b,shell if i<len(slices)-2 else "d9e0dd",PLAIN,solid=True,cap=False)
    for end in [rings[0][::-1],rings[-1]]:s.face(end,shadow)
    # The fin and root fairing are swept and have full thickness.
    lower=[(26.1,4.48,-.49),(33.88,4.44,-.49),(33.88,4.44,.49),(26.1,4.48,.49)]
    tip=[(31.87,11.73,-.14),(34.76,11.73,-.14),(34.76,11.73,.14),(31.87,11.73,.14)]
    s.loft(lower,tip,paint,PLAIN,solid=True)
    for side in (-1.,1.):
        line_z=1.784*side
        # Wrap-around cockpit glazing rests on the nose shell.
        if detailed:
            windshield(s,slices,side)
        else:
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
        if detailed:
            swept_wing(s,side)
        else:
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
        rows=[section(x,y,z,r,r,14 if detailed else 8) for x,y,r in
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
            if detailed:
                # Door seams follow the side of the shell. Fin paint,
                # flap seams and fairings remain inside the contact span.
                for x in (5.45,26.49):
                    for sign in (-1.,1.):
                        u=x+sign*.454
                        for y0,y1,z0,z1 in ((2.824,3.468,1.694,1.797),
                                             (3.468,4.372,1.797,1.562)):
                            s.beam((u,y0,z0*side),(u,y1,z1*side),.031,"7a8180")
                    for y,z_ in ((2.824,1.694),(4.372,1.562)):
                        s.beam((x-.454,y,z_*side),(x+.454,y,z_*side),.031,"7a8180")
                    s.box(x,3.832,side*1.712,.271,.285,.116,"547180")
                for j in range(3):
                    t=.338+j*.189
                    z_=side*(1.21+15.16*t)
                    end=18.39+2.29*t
                    h=2.58+1.33*t
                    s.beam((end-2.76,h+.048,z_),(end+.706,h-.227,z_),.216,"a8b0b1",PLAIN,6)
                s.beam((17.139,3.455,1.63*side),(20.29,4.097,16.1*side),.035,"7a8387")
                def mark(t,p):
                    rear=33.88+.88*t
                    nose=26.1+5.77*t
                    return (nose+(rear-nose)*p,4.46+7.27*t,(.516-.35*t)*side)
                for t,h,ink in ((.292,.124,"f4c579"),(.462,.219,"ebe7da")):
                    s.face([mark(t,.07),mark(t+.237,.939),mark(t+.237+h,.939),
                            mark(t+h,.07)],ink,PLAIN)
            else:
                for x in (6.2,25.5):
                    s.box(x,3.29,side*1.77,.037,1.44,.063,shadow)
            for j in range(12):
                a=j*pi/6.
                s.beam((11.03,1.82,z),(11.,1.82+.742*cos(a),z+.742*sin(a)),.032,"778186")
            s.face(section(10.96,1.82,z,.21,.21,8),"919a99")
            s.beam((12.21,3.48,1.67*side),(19.61,4.16,16.*side),.082,"cfd6db")
            if not detailed:s.beam((32.4,10.46,.261*side),(34.22,9.76,.238*side),.17,"e6d591")
    for x,z in ((3.94,0.),(16.1,-3.61),(16.1,3.61)):
        floor=s.earth(x,z)+(.082 if detailed else .111)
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


def crew(s,x,z,angle,colour):
    """A static ramp worker stands on the same concrete as the carts."""
    with s.at(x,s.earth(x,z)+.069,z,angle):
        for side in (-1.,1.):
            s.box(.084*side,.092,side*.133,.239,.156,.114,"2f3635",PLAIN)
            s.beam((0.,.978,side*.082),(.074*side,.13,side*.123),.112,"394958",PLAIN,5)
            s.beam((0.,1.38,side*.178),(.055,.953,side*.297),.076,"425460",PLAIN,5)
        s.box(0.,1.165,0.,.273,.512,.422,colour,PLAIN)
        for y in (1.06,1.29):s.box(0.,y,0.,.291,.061,.441,"ecebd9",SCREEN)
        s.tube(0.,1.42,0.,.137,.249,"b98e6d",PLAIN,6)
        s.tube(0.,1.61,0.,.179,.142,"f0e4b8",PLAIN,8,.111)


def apron_service(s,index):
    """A supported, descending bridge and service bay alongside the nose.

    This local frame starts at the nose. The static bridge stops short of
    the fuselage. Its retractable seal is represented in the surface mesh.
    """
    from airport_furniture import vehicle
    # Nose points along -X, so the front left door is at +Z.
    x0,z0=-7.9,9.1
    x1,z1=5.45,5.37
    a,b=x1-x0,z1-z0
    length=hypot(a,b)
    nx,nz=-b/length,a/length
    y0=s.earth(x0,z0)+4.14
    y1=s.earth(x1,z1)+2.48
    lower=[]
    for x,y,z,sign in ((x0,y0,z0,-1.),(x1,y1,z1,-1.),(x1,y1,z1,1.),(x0,y0,z0,1.)):
        lower.append((x+1.41*nx*sign,y,z+1.41*nz*sign))
    top=[(x,y+2.87,z)for x,y,z in lower]
    ramp=len(s.blocks)
    s.loft(lower,top,"84a0aa",GLASS,roof="e0e4df",roof_style=CANOPY,solid=True)
    s.face(lower,"566972",PLAIN)
    x,z=x0+.565*a,z0+.565*b
    floor=s.earth(x,z)
    bearing=y0+(y1-y0)*.565
    support=len(s.blocks)
    s.tube(x,floor-.246,z,.325,bearing-floor+.5,"535e5d",PLAIN,6,solid=True)
    for side in (-1.,1.):
        s.box(x,floor+.424,z+side*.742,.964,.702,.459,"252930",PLAIN)
    head=len(s.blocks)
    s.box(x1,y1+1.37,z1,2.46,3.07,1.91,"919293",LOUVRE,solid=True,floor=True)
    if not hasattr(s,"boarding"):s.boarding=[]
    s.boarding.append([s.parked[-1][0],ramp,support,head])
    # The seal can retract freely without pushing the nose hull.
    with s.detail():
        s.box(x1,y1+1.27,3.043,1.68,2.43,2.806,"4b5051",PLAIN)
        s.box(x1,y1+1.41,4.06,1.94,2.81,.427,"beb89e",LOUVRE)
        for j in range(6):
            s.box(x1,y1+1.27,1.937+j*.358,1.77,2.53,.134,"727978",PLAIN)
        for offset in (.19,.47,.78):
            u,v=x0+a*offset,z0+b*offset
            level=y0+(y1-y0)*offset
            s.beam((u-nx*1.493,level+2.947,v-nz*1.493),
                   (u+nx*1.493,level+2.947,v+nz*1.493),.121,"b7c3c2",PLAIN)
    vehicle(s,4.81,-13.7,180.,coach=index%3==1,
            paint=("d88d33","d4dee2","5c889e")[index%3])
    # Baggage tractor, paired carts, attendants and cones have
    # independent wheel heights so that they do not hover on a slope.
    if index%3!=1:
        for j in range(2):
            x,z=1.28+3.61*j,-9.35
            h=s.earth(x,z)
            with s.rolling():
                s.box(x,h+.585,z,3.12,.483,1.69,"486574",PLAIN,solid=True)
                s.box(x,h+1.292,z,2.78,.98,1.61,"aab4b8",LOUVRE,solid=True)
            with s.detail():
                for sign in (-1.,1.):
                    for axle in (-1.,1.):
                        s.box(x+.978*axle,h+.31,z+.69*sign,.391,.444,.224,"303234",PLAIN)
    with s.detail():
        crew(s,-.51,-6.42,-54.,"e5b238")
        crew(s,3.24,-7.24,-151.,"dac548")
        for j in range(4):
            x,z=1.3*float(j),13.14
            s.tube(x,s.earth(x,z)+.098,z,.208,.569,"ec7334",PLAIN,6,.041)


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
    hub=s.key in ("terminal_vhhh","terminal_zgsz")
    # Prefer occupied passenger fingers over remote parking. Alternate
    # both faces of the primary concourse, then populate the satellite.
    def priority(row):
        k,(_,_,_,group)=row
        return (group if hub and group is not None else 4,(k*(37 if hub else 7)+3)%len(s.bays),k)
    bays=sorted(enumerate(s.bays),key=priority)
    boarded=0
    for _,(x,z,turn,group) in bays:
        if count>=BUDGET[s.key]:break
        with s.at(x,0.,z,turn):
            corners=[s.point((17.88+a,0.,b)) for a,b in rect(38.6,35.6)]
            area=sp.Polygon([(u,v) for u,_,v in corners])
            if not hard.covers(area) or len(occupied.query(area,predicate="intersects")):continue
            if any(area.distance(item)<(18.4 if hub else 46.) for item in zones):continue
            if hub and group in (0,1) and boarded>=18:continue
            ground=[s.earth(u,v) for u in (0.,4.,16.,36.) for v in (-17.,0.,17.)]
            if max(ground)-min(ground)>.38 or min(ground)+s.base<1.:continue
            begin=len(s.blocks)
            with s.at(y=s.earth(16.1,0.)):
                airliner(s,PAINTS[(count+sum(map(ord,s.key)))%(len(PAINTS) if hub else 4)])
            if not hasattr(s,"parked"):s.parked=[]
            s.parked.append((begin,len(s.blocks)-begin))
            if hub and group is not None:
                apron_service(s,count)
                if group in (0,1):boarded+=1
            count+=1
            zones.append(area)
            s.mask.append(area)
    print(s.key,"parked civil silhouettes",count,"of",len(s.bays),"tested bays",flush=True)
