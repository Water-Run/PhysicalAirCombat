# SPDX-License-Identifier: GPL-3.0-or-later
"""Original, noninteractive forecourts, boarding bridges and service vehicles.

All axes are relative to the public hall outline passed in by civic_terminals.
The gate count, parking lines and roof engineering are fitted illustrations.
"""
from math import atan2, ceil, cos, degrees, hypot, sin, pi
import numpy as np
import shapely as sp

from civic_geometry import PLAIN, STONE, SCREEN, CANOPY, GLASS, LOUVRE, PAVING, GRID, \
                           MARK, LAMP, ROOF, WALL, BRICK, LANE, LAWN, BEACON, rect
from civic_airports import APRON, SKYLIGHT

# Surface 37 carries signed normal UVs over a worn border. The old map
# reader retains surface 36 for earlier plain rectangular stripes.
PAINT = 37


def line(site,x,z,w,d,colour="eeb655"):
    """Keep the painted width metric and carry a narrow wear strip.

    Signed cross-line UVs let the shader integrate the coverage of a
    sub-pixel line without relying on high sample counts on small screens.
    """
    width=min(w,d)
    long=max(w,d)
    if width<=.001:return
    nx=max(1,ceil(long/17.))
    half=max(.48,width*1.57)
    y=.162 if colour.startswith("c9") else (.176 if colour.startswith("e") else .19)
    for i in range(nx):
        left=long*(i/nx-.5)
        end=long*((i+1)/nx-.5)
        turns=[(left,-half),(end,-half),(end,half),(left,half)]
        pts=[(x+a,y,z+b) for a,b in turns] if w>d else [(x+b,y,z+a) for a,b in turns]
        site.face(pts,colour,PAINT,up=True,uv=[(b/half,a*.31) for a,b in turns],
                  seed=width/(2.*half))


def curve(site,x,z,radius,start,end,width=.74,colour="f6be49"):
    """Tangent turn with continuous joints in local apron metres."""
    n=max(5,ceil(abs(end-start)*radius/4.))
    half=max(.48,width*1.57)
    def point(t,h):
        return (x+(radius+h)*cos(t),.177,z+(radius+h)*sin(t))
    for i in range(n):
        a=start+(end-start)*i/n
        b=start+(end-start)*(i+1)/n
        q=[(a,-half),(b,-half),(b,half),(a,half)]
        site.face([point(t,h) for t,h in q],colour,PAINT,up=True,
                  uv=[(h/half,radius*t*.31) for t,h in q],seed=width/(2.*half))


def hold(site,x,z,span,side):
    """Two stop bars and two broken yellow lines on a taxi link.

    The aeroplane waits behind the two solid bars, and the broken ones are on
    the side of the runway. side is 1 where x grows away from the runway."""
    for k in (0.,.85):
        line(site,x-side*k,z,.36,span,"f8c34b")
    for k in (1.7,2.55):
        for j in range(max(1,int(span/2.))):
            line(site,x-side*k,z-span*.5+1.+2.*j,.36,1.23,"efbd4f")


def hatched(site,x,z,width,depth,angle=0.):
    """Paint a service-equipment refuge outside the jetway."""
    with site.at(x,0.,z,angle):
        for k in (-1.,1.):
            line(site,0.,k*depth*.5,width,.4,"dedcca")
            line(site,k*width*.5,0.,.4,depth,"dedcca")
        with site.detail():
            for j in range(max(1,int((width-3.)/2.6))):
                with site.at(1.8-width*.5+2.6*j,0.,0.,-48.):
                    line(site,0.,0.,min(depth*1.26,5.4),.28,"e8e3d6")


def vehicle(site,x,z,turn=0.,*,coach=False,paint="edf0e8",deck=None):
    """A vehicle waits beside the stands it serves, never beside a taxiway."""
    if deck is None and site.crowded(x,z,5.6 if coach else 2.3,stands=False):return
    with site.at(x,site.earth(x,z) if deck is None else deck,z,turn):
        size=10.8 if coach else 4.2
        width=2.53 if coach else 1.87
        cap=3.2 if coach else 1.57
        detailed=site.key in ("terminal_vhhh","terminal_zgsz")
        if deck is None:site.clearance(0.,0.,size,width)
        with site.rolling():
            site.box(0.,cap*.35,0.,size,cap*.47,width,paint,PLAIN,solid=True)
            site.box(-size*.035,cap*.748,0.,size*(.94 if coach else .65),cap*.361,
                     width*.96,"304857",GLASS,solid=True)
        site.box(-size*.035,cap*.96,0.,size*(.961 if coach else .64),cap*.087,
                 width*.99,paint,CANOPY)
        with site.detail():
            for side in (-1.,1.):
                for axle in (-1.,1.):
                    if detailed:
                        radius=.431 if coach else .317
                        x=axle*size*.315
                        y=radius*cos(pi/10.)+.082
                        def wheel(lip):
                            return [(x+radius*cos(j*pi/5.),y+radius*sin(j*pi/5.),lip*width*side)
                                    for j in range(10)]
                        site.loft(wheel(.418),wheel(.511),"24282a",PLAIN)
                        site.face(wheel(.418),"272928")
                        site.face([(x+radius*.53*cos(j*pi/4.),y+radius*.53*sin(j*pi/4.),
                                   width*.516*side)for j in range(8)],"a5aaa7")
                    else:
                        site.box(axle*size*.315,.32,side*width*.452,.671,.68,.248,"24282a",PLAIN)
                site.box(size*.496,.62,side*width*.332,.082,.17,.284,"fff0bc",LAMP)
                if detailed:
                    site.box(-size*.501,.747,side*width*.395,.06,.151,.241,"c54237",PLAIN)
                    if coach:
                        for q in (.16,.345):
                            site.box(q*size,1.497,side*width*.511,.158,2.16,.078,"bebfb8",PLAIN)
                        if side>0.:site.box(-.06*size,3.282,0.,3.163,.222,1.747,"b8c5c6",LOUVRE)
                        site.box(size*.439,2.063,side*width*.552,.181,.375,.274,"343f48",PLAIN)
                        site.beam((size*.436,2.53,side*width*.472),
                                  (size*.439,2.123,side*width*.55),.051,"58616a")
                    else:
                        site.box(-.22*size,1.159,side*width*.481,.11,.579,.036,"b6bbba",PLAIN)
                        site.box(.09*size,1.159,side*width*.481,.11,.579,.036,"b6bbba",PLAIN)
                if coach:
                    site.box(0.,1.14,side*width*.5,size*.98,.437,.063,"397393",PLAIN)
                    for j in range(6):
                        site.box((j-2.5)*size*.144,2.41,side*width*.481,.092,1.27,.082,"d0d9d7",PLAIN)


def light_mast(site,x,z,h):
    """A floodlight mast, left out where it would stand beside a taxi lane."""
    if site.crowded(x,z,1.):return
    y=site.earth(x,z)
    site.box(x,y+h*.5,z,.374,h+.4,.374,"868c85",PLAIN,solid=True)
    site.box(x,y+h,z,1.82,.53,3.1,"536066",PLAIN)
    for side in (-1.,1.):
        site.box(x+side*.813,y+h-.166,z,.52,.34,2.86,"ffdfa2",LAMP)


def apron_stand(site,x,z,side,reach,*,jetway=False,slot=0):
    """One marked stand with clearance lines and an optional static bridge.

    The axis points from the aircraft parking area to the terminal entrance.
    Positive local X is always from the window wall towards the apron.
    """
    turn=180. if side>0. else 0.
    with site.at(x,0.,z,turn):
        width=17.4 if jetway else min(11.6,reach*.29)
        start=21. if jetway else min(11.,reach*.24)
        finish=min(reach,83. if jetway else 42.)
        if finish<=start+1.:return
        d=finish-start
        line(site,start+d*.5,0.,d,.77)
        line(site,start,0.,.79,7.42)
        if reach>=67.:
            from airport_ramp import reserve
            reserve(site,start+3.2,0.)
        if jetway:
            # In the apron frame +X runs aft, so +Z is the left door side.
            access=1. if site.key in ("terminal_vhhh","terminal_zgsz") else -1.
            hatched(site,11.6,-12.*access,14.8,5.2)
            for sign in (-1.,1.):
                # Keep the shoulder clear around wing tips and equipment.
                with site.at(start+2.4,0.,sign*(width-2.81),sign*43.):
                    line(site,0.,0.,7.24,.44,"c94438")
            with site.detail():
                for ax in (3.43,4.84):
                    z=-4.2*access
                    site.box(ax,site.earth(ax,z)+.296,z,.47,.52,.536,"db6133",PLAIN)
                    site.box(ax,site.earth(ax,z)+.403,z,.481,.102,.55,"efe8c6",PLAIN)
        for offset in (3.5,6.1):
            line(site,start+offset,1.,.44,3.38,"e6e7db")
        line(site,start+2.25,width*(access if jetway else -1.),9.5,.45,"d84d39")
        for sign in (-1.,1.):
            offset=width*sign
            line(site,start+d*.53,offset,d*.78,.45,"c94e42")
            line(site,start+d*.134,offset-sign*.99,.44,2.21,"c94e42")
        if jetway:
            # Landside joint and the enclosed rotating gallery are static.
            level0=site.earth(1.,9.1*access)
            level1=site.earth(16.,8.3*access)
            bridge=max(level0,level1)+4.14
            site.box(1.51,bridge+1.6,9.1*access,6.1,4.43,5.32,"b7c1bc",LOUVRE,solid=True)
            site.box(9.,bridge+1.61,9.1*access,13.7,3.29,4.2,"809fa9",GLASS,roof="d4d9d2",
                     roof_style=CANOPY,solid=True,floor=True)
            site.box(16.16,bridge+1.51,9.1*access,4.15,3.91,5.11,"909991",LOUVRE,solid=True,floor=True)
            site.tube(15.7,level1-.46,9.1*access,.559,bridge-level1+.83,"5b6062",PLAIN,6,solid=True)
            site.box(13.8,bridge+3.54,9.1*access,1.19,.74,2.76,"f2bf56",SCREEN)
            if slot%3==0:vehicle(site,9.,-8.3*access,90.,coach=True)
            elif slot%3==1:
                vehicle(site,12.2,-7.2*access,0.,paint="eac25d")
                with site.detail(),site.rolling():
                    for j in range(2):
                        xx=8.3-3.36*j
                        y=site.earth(xx,-7.2*access)
                        site.box(xx,y+.44,-7.2*access,2.98,.47,1.49,"506370",PLAIN,solid=True)
                        site.box(xx,y+1.21,-7.2*access,2.63,1.2,1.43,"9eaab0",LOUVRE,solid=True)
                        site.box(xx,y+1.81,-7.2*access,2.71,.141,1.53,"cecbc1",PLAIN)
            with site.detail():
                for sign in (-1,1):
                    site.box(15.7,level1+.41,9.1*access+1.2*sign,1.11,.89,.616,"292e35",PLAIN)
                site.box(17.4,bridge+1.56,7.*access,2.55,3.3,1.64,"42565f",PLAIN)
        elif reach>28.:
            vehicle(site,6.2,-6.1,90.,paint="e5b14d")


def canopy(site,shape,h,code,side):
    """Visible regional roof treatments over the shared closed envelope."""
    x0,z0,x1,z1=shape.bounds
    x,z=(x0+x1)*.5,(z0+z1)*.5
    depth,span=x1-x0,z1-z0
    if min(span,depth)<8.:return
    with site.at(x,h,z):
        if code=="ZSSM":
            # Stepped end turrets and warm stone screens evoke the Hakka
            # vernacular. Their bounds stay on the two ends of the hall.
            for end in (-1,1):
                with site.at(-depth*.33,0.,end*(span*.5-12.8)):
                    site.box(0.,-9.9,0.,21.5,25.1,23.75,"b59d7c",STONE,solid=True)
                    site.box(0.,-5.7,0.,21.64,3.5,23.98,"608295",GLASS)
                    site.box(0.,2.42,0.,23.4,1.57,25.1,"8d5341",BRICK,solid=True)
                    site.box(0.,4.04,0.,18.2,2.31,18.6,"74665a",ROOF,solid=True)
                    for k in (-1,0,1):
                        site.box(-10.81,-12.6,k*6.29,.62,9.64,1.58,"6e5d4f",LOUVRE)
            for j in (-1,1):
                site.box(-depth*.51,-7.6,j*45.,2.1,2.,59.,"c3ae8c",STONE)
                site.box(-depth*.51,-1.64,j*45.,3.74,.77,59.7,"b27b5e",CANOPY)
            site.box(-depth*.51,-1.37,0.,9.97,.83,38.9,"b67a51",CANOPY)
            site.sign("三明沙县", -depth*.51-2.2, .29,0.,2.8,90.,"b83626")
        elif code=="ZSQZ":
            # A row of shallow undulating, cantilevered eaves follows the
            # long apron facade, with high end bays and red brick pylons.
            front=-side*(depth*.5-1.3)
            for i in range(44):
                t0,t1=i/22.-1.,(i+1)/22.-1.
                def pt(t,reach):
                    return (front-side*reach,1.9+4.07*abs(t)**5+1.98*cos(t*pi*5.5)-.12*reach,t*span*.508)
                a,b,c,d=pt(t0,-33.),pt(t1,-33.),pt(t1,11.),pt(t0,11.)
                site.loft([(u,v-.82,w) for u,v,w in (a,b,c,d)],[a,b,c,d],
                          "99aab1",CANOPY,roof="dfded7",roof_style=SKYLIGHT,solid=True)
                if i%4==0:
                    site.box(front,-10.2,t0*span*.497,4.88,23.8,5.66,"ba7255",BRICK,solid=True)
                    site.box(front-side*2.71,-3.2,t0*span*.497,.81,.67,6.6,"ffcf73",SCREEN)
            site.sign("泉州晋江国际机场",front-side*2.8,-1.,0.,3.64,90.*side,"bc3528")
        elif code=="RCTP" and span>450.:
            # A covered finger can be very long. Break the top into
            # distinct skylight bays visible from an oblique approach.
            for j in range(max(1,int(span//44.))):
                zz=-span*.5+22.+j*44.
                site.box(0.,.08,zz,depth*.6,1.69,24.8,"789bab",GLASS,solid=True)
                site.box(0.,1.,zz,depth*.49,.32,20.7,"d4dbd4",SKYLIGHT)
        elif span>112. and depth>34.:
            # A smaller screened plant room, set back from the glazed edge.
            width=min(depth*.364,23.)
            n=max(1,int(span//89.))
            for i in range(n):
                v=span*((i+.5)/n-.5)
                if not shape.contains(sp.Point(x,z+v)):continue
                site.box(0.,-.22,v,width,2.72,14.8,"909c99",LOUVRE,solid=True)
                with site.detail():
                    for j in (-1,1):
                        site.tube(width*.23*j,1.11,v,2.03,.51,"637475",GRID,8)


def link_access(site,x,z,search=370.):
    """Route an entrance to the nearest public street in front of it.

    Use the road mesh, building footprints, terrain and water mask. Reject
    a connection across a building, open water or an abrupt change of grade.
    """
    from civic_streets import local_obstacles, wet
    X,_,Z=site.point((x,0.,z))
    lat=site.lat-Z/site.north
    lon=site.lon+X/site.east
    roads,lots=local_obstacles(lat,lon,search)
    if roads.is_empty:return False
    def delta(xx,zz):
        return (site.cs*xx-site.sn*zz,site.sn*xx+site.cs*zz)
    window=sp.Polygon([delta(u,v) for u,v in [
        (1.,-search),(search,-search),(search,search),(1.,search)]])
    road=sp.intersection(roads,window)
    if road.is_empty:return False
    x1,z1=sp.shortest_line(sp.Point(0.,0.),road).coords[-1]
    length=hypot(x1,z1)
    if length>search or length<1.:return False
    count=max(6,ceil(length/8.))
    xx=x1*site.cs+z1*site.sn
    zz=-x1*site.sn+z1*site.cs
    route=[(x+xx*f,z+zz*f*f*(3.-2.*f)) for f in np.linspace(0.,1.,count+1)]
    ray=sp.LineString([delta(u-x,v-z) for u,v in route])
    if len(lots.query(ray,predicate="dwithin",distance=2.6)):return False
    pts=np.asarray([site.point((u,0.,v)) for u,v in route])[:,[0,2]]
    if wet(site,*pts.T).any():return False
    heights=np.array([site.earth(u,v) for u,v in route])
    if np.min(heights)+site.base<.25 or (np.abs(np.diff(heights))>length/count*.17).any():
        return False
    site.path(route,8.4,.539,"616765",PAVING)
    site.mask.append(sp.LineString(pts).buffer(5.8,quad_segs=2))
    with site.detail():
        for (a,b),(u,v) in zip(route,route[1:]):
            distance=hypot(u-a,v-b)
            with site.at((a+u)*.5,0.,(b+v)*.5,degrees(atan2(v-b,u-a))):
                line(site,0.,0.,distance*.65,.26,"f0dd94")
    return True


def forecourt_access(site,shape,side,small):
    """Lay a short passenger loop, curb and parking row against the hall."""
    x0,z0,x1,z1=shape.bounds
    front=x1 if side>0 else x0
    span=min(z1-z0,260.)
    z=(z0+z1)*.5
    length=max(16.,span*.76)
    turn=180. if side<0 else 0.
    # L-shaped halls can otherwise leave a turf gap to the curb.
    frontage=shape.intersection(sp.LineString([(0.,z),(side*3200.,z)]))
    if frontage.is_empty:return
    wall=frontage.bounds[2 if side>0 else 0]
    with site.at(front,0.,z,turn):
        setback=(front-wall)*side
        # Grade can diverge sharply at a small island's edge. Do not
        # extend an access road onto an old shoreline or a hillside.
        depth=26. if small else 73.
        heights=[site.earth(x,v) for x in (0.,depth) for v in (-length*.5,0.,length*.5)]
        if min(heights)+site.base<.5 or max(heights)-min(heights)>11.:
            return
        site.clearance(depth*.5,0.,depth+3.,length+12.)
        site.paving(depth*.5,0.,depth,length+7.,.2,"a3a398",PAVING,16.)
        if setback>.1:
            site.paving(-setback*.5,0.,setback+.4,length*.89,.211,"9a9b93",PAVING,16.)
            site.clearance(-setback*.5,0.,setback+.4,length*.9)
            for sign in (-1,1):
                site.paving(-setback*.5,sign*length*.284,setback+.3,7.4,.248,"78945b",LAWN,11.)
        first=8.6 if small else 14.
        last=depth-5.8
        site.paving(first,0.,7.9,length,.46,"616966",LANE,13.)
        if not small:
            site.paving(last,0.,8.62,length,.46,"626a68",LANE,13.)
            for end in (-1,1):
                site.paving((first+last)*.5,end*(length*.5-4.),last-first,8.,.47,"616966",LANE,11.)
            site.paving((first+last)*.5,0.,5.4,length-16.,.29,"748548",LAWN,10.)
            for k in range(max(1,int(length//6.)-4)):
                zz=(k+.5)*6.-length*.5+12.
                for n in (-1,1):
                    px=(first+last)*.5+n*8.5
                    line(site,px,zz,6.,.25,"efebd1")
                    if k%4!=1:
                        vehicle(site,px,zz+1.63,paint=["e6dfd4","4d5b5e","a8bbb4","9c4332"][k%4])
                if k%4==0:light_mast(site,(first+last)*.5,zz,8.4)
        linked=link_access(site,last if not small else first,0.)
        if not linked and not small:
            link_access(site,last,length*.37)
        if length>35.:
            vehicle(site,first,length*.15,90.,coach=not small)
            vehicle(site,first,-length*.27,90.,paint="627574")
        for v in (-.19,.22):
            for j in range(6):
                line(site,first,length*v+(j-2.5)*.91,7.,.48,"ece4cb")
