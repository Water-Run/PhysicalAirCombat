# SPDX-License-Identifier: GPL-3.0-or-later
"""The public buildings around Sanfang Qixiang, Fuzhou.

All sites use the same local tangent frame as the old town, including the
planting and ground overlay pass. Footprints come from civic_gulou_map.
Facade bays, portions without surveyed buildings and storeys are fitted.
"""
from math import cos, sin, pi, radians
from random import Random

import shapely as sp

from civic_geometry import (Site, rect, loop, band, OFFICE, TILE, ROOF,
                            WINDOW, SCREEN, GLASS, BRICK, COURT, LAWN, WATER,
                            PAVING, MARK, FIELD, TRACK, LOUVRE, STONE, RESIDENCE,
                            CANOPY, WALL)
from civic_gulou_map import GULOU
from civic_heritage import hall

SHOP=26
BORDER=27
LOBBY=35
DATUM=(26.08559,119.2916)


def polygon(way):
    return sp.orient_polygons(sp.Polygon(GULOU[way]))


def ground(s,way,color="b8b2a5",style=COURT,rank=.095):
    p=polygon(way)
    s.sources.append(way)
    s.mask.append(p)
    s.paint(GULOU[way],rank,color,style,9.)
    return p


def plant(s,banyan,p,number,seed,scale=1.):
    """Use the actual garden boundary, then apply the global street mask."""
    rng=Random(seed)
    x,z,u,v=p.bounds
    for i in range(number*12):
        a,b=rng.uniform(x,u),rng.uniform(z,v)
        if sp.contains_xy(p,a,b):
            banyan(s,a,b,scale*rng.uniform(.79,1.36),i+seed)
            number-=1
            if number<=0:break


def solid_floor(s,polygon,low,high):
    """Partition a concave hall into convex, non-collapsing contact cells."""
    for tri in sp.get_parts(sp.constrained_delaunay_triangles(polygon)):
        q=list(sp.orient_polygons(tri).exterior.coords)[:-1]
        if tri.area<.01:continue
        center=tri.centroid.coords[0]
        mid=[((a[0]+b[0])*.5,(a[1]+b[1])*.5) for a,b in zip(q,q[1:]+q[:1])]
        for j in range(3):
            sector=(q[j],mid[j],center,mid[j-1])
            s.solid(band(sector,low),band(sector,high))


def mapped(s,way,height,color,style=WINDOW,*,roof="acaca6",cornice=4.,lit=False,shops=False,
           vertices=None):
    """A surveyed irregular plan, retaining real cut-outs on its perimeter."""
    p=polygon(way) if vertices is None else sp.orient_polygons(sp.Polygon(vertices))
    if way not in s.sources:s.sources.append(way)
    s.mask.append(p)
    if (s.lat,s.lon)==DATUM:
        from civic_streets import local_obstacles
        roads,_=local_obstacles(s.lat,s.lon,980)
        if roads.intersects(p):
            pieces=sp.get_parts(p.difference(roads.buffer(.13)))
            p=sp.orient_polygons(max(pieces,key=sp.area))
    points=list(p.exterior.coords)[:-1]
    z0,z1=min(s.earth(x,z) for x,z in points)-1.32,s.earth(*p.centroid.coords[0])
    y=z1+height
    solid_floor(s,p,z0,y)
    s.join(band(points,z0),band(points,y),color,style)
    for tri in sp.get_parts(sp.constrained_delaunay_triangles(p)):
        corners=list(tri.exterior.coords)[:-1]
        s.face(band(corners,y),roof,ROOF,up=True)
        s.face(band(corners,z0),color,STONE)
    with s.detail():
        for v in sp.get_parts(p.buffer(.26,join_style="mitre",mitre_limit=1.5)):
            ext=list(v.exterior.coords)[:-1]
            s.join(band(ext,y-.27),band(ext,y+.31),"b6b5aa",WALL)
            if lit:s.join(band(ext,y-.87),band(ext,y-.34),"f7cb84",SCREEN)
        if shops:
            for v in sp.get_parts(p.buffer(.13,join_style="mitre",mitre_limit=1.5)):
                ext=list(v.exterior.coords)[:-1]
                s.join(band(ext,z0),band(ext,z1+4.47),"9c8a71",SHOP)
        # Outward bands at alternating floor slabs. A footprint notched
        # by an older courtyard may separate as its shape is offset.
        if cornice>0:
            for k in range(1,int(height/cornice)):
                level=z1+cornice*k
                for v in sp.get_parts(p.buffer(.16,join_style="mitre",mitre_limit=1.4)):
                    ext=list(v.exterior.coords)[:-1]
                    s.join(band(ext,level-.236),band(ext,level+.222),"d1cfc6",WALL)
        cx,cz=p.representative_point().coords[0]
        if p.contains(sp.box(cx-4.,cz-3.6,cx+4.,cz+3.6)):
            s.box(cx,y+.86,cz,7.57,1.73,5.69,"999f9e",LOUVRE,roof="c2c1bb",solid=True)
    return y


def wing(s,x,z,width,depth,height,angle=0.,*,scheme="school",sign=None):
    """A fitted annex inside a campus, clinic, residential or retail plot."""
    paint,style,trim,top={
        "school":("dcc9ae",WINDOW,"9f5940","b96a47"),
        "clinic":("dbdbcf",WINDOW,"6994a0","b3b4b3"),
        "home":("e6d6c1",RESIDENCE,"9a8269","969b9f"),
        "store":("b9ad94",LOBBY,"776358","a3a7a4"),
        "office":("6890a7",OFFICE,"e0ded5","9fa6a9"),
        "stadium":("8cabb1",GLASS,"adaeab","b7c4c6"),
    }[scheme]
    with s.at(x,s.earth(x,z),z,angle):
        lo=min(-1.66,min(s.earth(a,b) for a,b in rect(width,depth))-.71)
        s.box(0,(height+lo)*.5,0,width,height-lo,depth,paint,style,roof=top,
              roof_style=ROOF,solid=True,floor=True)
        s.clearance(0,0,width+.15,depth+.15)
        if scheme=="school":
            # A narrow tiled crown and pronounced south-facing access gallery.
            s.loft(band(rect(width+.3,depth+.3),height),
                   band(rect(width-depth*.39,.51),height+min(2.4,depth*.145)),
                   top,TILE,solid=True)
        else:
            s.box(0,height+.19,0,width+.36,.39,depth+.48,trim,
                  roof=top,roof_style=ROOF)
        if sign:
            s.sign(sign,0,height-1.61,depth*.5+1.24,min(1.85,width/len(sign)*.65),0.,"de4a32")
        with s.detail():
            levels=max(1,round(height/3.57))
            for side in (-1,1):
                if scheme=="school" and side<0:continue
                s.box(side*(width*.5-1.17),height*.5,0,1.51,height+.12,depth+.35,trim,WALL)
            for k in range(1,levels):
                y=height*k/levels
                if scheme=="school":
                    s.box(0,y,depth*.5+.49,width,.29,1.44,"dfc7a6",STONE)
                    s.box(0,y+.512,depth*.5+1.04,width,.77,.16,trim,BRICK)
                elif scheme=="office":
                    s.box(0,y,0,width+.31,.46,depth+.42,trim)
                elif k%2==1:
                    s.box(0,y,0,width+.27,.55,depth+.31,trim)
            if scheme!="school":
                s.box(width*.19,height+1.23,-depth*.09,width*.21,2.27,depth*.37,
                      "999e9a",LOUVRE,roof="b9bab9",solid=True)
            if scheme=="clinic":
                s.box(0,3.81,depth*.5+1.57,min(16.,width*.6),.683,3.53,"80afba",CANOPY)
                s.box(-width*.32,height-1.45,depth*.5+.24,2.21,.553,.35,"d44632",SCREEN)
                s.box(-width*.32,height-1.45,depth*.5+.25,.553,2.21,.358,"d44632",SCREEN)
            if scheme=="store":
                s.box(0,1.37,0,width+.28,6.63,depth+.31,"848780",SHOP)
                s.box(0,height-.37,0,width+.46,.268,depth+.61,"efd5a7",SCREEN)


def court(s,x,z,yaw,width=27.6,d=15.,paint="477e87"):
    with s.at(x,0,z,yaw):
        s.paving(0,0,width+.8,d+.8,.18,"a45240",TRACK,8.)
        s.paving(0,0,width,d,.19,paint,FIELD,8.)
        with s.detail():
            for e in [-1,1]:
                s.paving(0,e*(d*.5-.45),width-.78,.127,.22,"e6dcc7",MARK,6.)
                s.paving(e*(width*.5-.46),0,.138,d-.81,.22,"e6dcc7",MARK,6.)
                s.paving(e*(width*.5-2.9),0,4.75,d*.31,.206,"ac7052",MARK,6.)
                u=e*(width*.5-.33)
                h=s.earth(u,0.)
                s.box(u,h+1.43,0,.17,3.84,.17,"f1f0ea")
                s.box(u-e*.53,h+3.38,0,.16,1.13,1.89,"ede5d2")
            s.paving(0,0,.151,d-.81,.22,"ece5d8",MARK,6.)
            s.paint(loop(1.88,1.88,12),.20,"a2b9ac",MARK)
            s.paint(loop(1.68,1.68,12),.21,paint,MARK)


def track(s,x,z,yaw,length,radius,lanes):
    """Match the stated inner lane perimeter, leaving room on the outside."""
    straight=(length-2.*pi*radius)*.5
    with s.at(x,0,z,yaw):
        def rim(r):
            return [(u*straight*.5+u*r*cos(pi*i/16),u*r*sin(pi*i/16))
                    for u in (1,-1) for i in range(-8,9)]
        outside=radius+lanes*1.13
        s.paint(rim(outside+.22),.171,"a44b3a",TRACK,8.)
        s.paint(rim(radius-.1),.186,"618247",FIELD,8.)
        size=(straight+radius*.85,radius*1.35)
        s.paving(0,0,*size,.194,"4a8448",FIELD,8.)
        with s.detail():
            for k in range(lanes+1):
                r=outside-1.13*k
                rank=.172+k*.0019
                s.paint(rim(r+.055),rank,"ddd5c3",MARK,8.)
                s.paint(rim(r-.055),rank+.0008,"a44b3a",TRACK,8.)
            for side in (-1,1):
                s.paving(side*size[0]*.5,0,.14,size[1],.239,"ede6d4",MARK)
                s.paving(0,side*size[1]*.5,size[0],.14,.239,"ede6d4",MARK)
                p=side*(size[0]*.5-.88)
                with s.at(p,s.earth(p,0.),0):
                    s.box(.0,2.05,0,.177,.133,5.5,"ece8d5")
                    for d in (-1,1):s.box(0,.94,d*2.65,.16,2.29,.15,"ece8d5")
            s.paving(0,0,.18,size[1],.23,"e5ddca",MARK)
            s.paint(loop(4.,4.,18),.205,"e8dec7",MARK)
            s.paint(loop(3.81,3.81,18),.211,"54854b",MARK)


def schools(banyan):
    s=Site("gulou_schools","鼓楼区旧城六校与正谊书院",*DATUM,near=1780.,far=9600.)
    parks=[]
    for k in [304538211,377236870,1346519450,1361425422,1361607475,1491323040]:
        parks.append(ground(s,k,"aaae91"))
    # 达明小学. The court sits in the open side of the measured C-shaped wing.
    mapped(s,1017347440,17.9,"dec9ab",WINDOW,roof="b07352",cornice=3.58)
    court(s,-182,-557,-12.,24.,12.4)
    # 福州二中. The school's own information identifies a 300 m track.
    track(s,-457,387,-5.2,300.,23.,6)
    wing(s,-364,286,55,18,21,-9.,sign="福州第二中学")
    wing(s,-343,337,73,18,20.,81.)
    wing(s,-375,324,44,13,17.,-9.)
    wing(s,-359,395,45,26,11.,-12.,scheme="stadium")
    court(s,-434,343,-9.)
    court(s,-406,336,81.)
    # 福州十八中. A compact urban campus inside Baima North Road.
    track(s,-611,-453,64.,200.,15.,5)
    wing(s,-573,-541,59,16,20.,-31.,sign="福州第十八中学")
    wing(s,-546,-510,39,14,20.,59.)
    wing(s,-570,-477,48,14,18.,-22.)
    wing(s,-634,-394,35,17,18.,-14.)
    court(s,-647,-459,65.)
    # 福州一中 old-school district, paired with the primary school next door.
    track(s,647,-592,79.,200.,15.,5)
    wing(s,679,-605,57,14,18.,80.)
    wing(s,615,-594,61,12,16.,78.)
    wing(s,647,-519,48,16,19.,-10.,sign="福州第一中学")
    wing(s,653,-489,39,16,17.,-10.)
    court(s,695,-543,-9.,24.2,13.8)
    wing(s,778,-553,89,13,19.,-8.,sign="福建省福州实验小学")
    wing(s,743,-503,66,14,18.,82.)
    wing(s,826,-533,24,10,16.,-15.)
    court(s,770,-520,-8.)
    court(s,799,-520,-8.)
    # 延安中学, two mapped courts and a measured south teaching wing.
    s.sources.extend([1491323042,1491323043])
    court(s,520,307,-12.,25.2,13.9)
    court(s,524,325,-12.,25.2,13.9)
    mapped(s,1491323041,19.8,"d9c4a6",WINDOW,roof="a87455",cornice=3.96)
    wing(s,527,279,60,15,18.,-12.,sign="福州延安中学")
    wing(s,579,293,51,16,19.,-11.)
    wing(s,542,354,41,17,16.,-11.)
    s.sources.append(1362762522)
    s.clearance(550.,-452.,15.,23.)
    hall(s,550,-452,13.9,21.,9.37,-4.)
    mapped(s,348693554,23.5,"cbc4b1",WINDOW,roof="9c958b",lit=True)
    for i,p in enumerate(parks):
        plant(s,banyan,p,round(p.area/244.),983+i)
    return s


def clinics(banyan):
    s=Site("gulou_hospitals","协和医院、省妇幼、市七院和府文庙",*DATUM,near=1920.,far=11300.)
    # Xiehe's measured wards wrap around the southern edge of Yushan.
    p=ground(s,355057073,"b2b3ad")
    for k,h in [(666312701,31.),(666312703,21.),(666312704,17.5),
                (666312709,14.),(666312710,35.),(666312714,27.)]:
        mapped(s,k,h,"cecfc9",WINDOW,roof="a6afb2",cornice=7.)
    wing(s,734,405,37.,21.,57.3,-12.,scheme="clinic")
    wing(s,679,620,56.,22.,46.,-15.,scheme="clinic",sign="福建医科大学附属协和医院")
    wing(s,742,620,45.,22.,43.,15.,scheme="clinic")
    wing(s,740,467,29.,17.,18.,-10.,scheme="clinic")
    s.path([(612.,550.),(661.,537.),(693.,520.),(701.,484.),(725.,472.)],4.51,.116,"9c9b92")
    plant(s,banyan,p,86,178)
    # The Fujian maternal and child health complex has low tiled buildings
    # facing the historic district with taller clinical blocks set back.
    p=ground(s,1346126832,"bbbaaf")
    for x,z,w,d,h,yaw,label in [
            (324,289,87.,23.,23.8,-17.8,None),(330,327,71.,23.,27.4,-14.,None),
            (270,361,84.,25.,32.,-13.,None),(346,378,27.,61.,39.,-13.,None),
            (222,399,42.,26.,18.,-12.,None),(296,419,105.,27.,30.8,-12.,"福建省妇幼保健院"),
            (379,402,29.,26.,25.,-12.,None)]:
        wing(s,x,z,w,d,h,yaw,scheme="clinic",sign=label)
    with s.at(324,s.earth(324,289)+24.16,289,-17.8):
        s.loft(band(rect(87.,23.),0),band(rect(75.,.318),3.74),"545758",TILE,solid=True)
    s.path([(204.,432.),(242.,420.),(260.,395.),(346.,383.),(390.,382.)],5.1,.128,"8d9088")
    plant(s,banyan,p,127,922)
    p=ground(s,1346126834,"a7a89e")
    wing(s,427,376,52.,18.,22.,-11.,scheme="clinic")
    wing(s,439,399,46.,16.,18.,-11.,scheme="clinic",sign="福州市第七医院")
    plant(s,banyan,p,12,445)
    # The Confucian temple is oriented to the original courtyard axis.
    p=ground(s,585149803,"abaca0",COURT)
    with s.at(561,0,451,-11.65):
        hall(s,0.,-39.,40.,22.,17.)
        hall(s,0.,-6.,29.,14.,10.)
        hall(s,0.,37.,20.,9.,8.)
        s.paving(0.,12.,34.,27.,.132,"b3ada1",COURT,6.)
        for side in (-1.,1.):
            hall(s,side*22.,5.,62.,8.,7.,90.,low=True)
            hall(s,side*17.,37.,9.,8.,6.,low=True)
            for j in range(6):banyan(s,side*14.,j*9.1-16.,1.34,21+j)
        s.paint([(x,z+22.) for x,z in loop(10.4,4.9,18)],.167,"447472",WATER,3.)
        s.paving(0.,22.,2.9,11.,.173,"d4c8ac",PAVING,4.)
    # Huixiang lane and the small mosque between two hospital boundaries.
    p=ground(s,1343714123,"c4bba1")
    with s.at(417,0,335,-13.):
        hall(s,-18.,-1.,36.,17.,10.1,90.)
        hall(s,17.,.5,22.,10.,8.4,90.,low=True)
        for sign in (-1,1):
            hall(s,4.,sign*20.,34.,7.4,6.7,low=True)
        for i in range(5):banyan(s,10.,-11.+i*6.,1.22,142+i)
    return s


def huaxiang(s):
    # Pink stone, triangular pleats and a small older red chapel. Only the
    # main mass is solid. Crosses, parapets and thin frames are cosmetic.
    ground(s,1150191503)
    with s.at(392,s.earth(392,-277),-277,-8.):
        s.box(0.,4.65,0.,37.,18.,49.,"cf917d",WINDOW,solid=True)
        for i in range(5):
            x=(i-2)*7.47
            height=21.5+abs(i-2)*2.77
            s.loft(band([(x-3.72,-24.4),(x+3.72,-24.4),(x+3.72,24.4),(x-3.72,24.4)],13.65),
                   [(x-3.72,height-3.3,-22.),(x+3.72,height,-21.),
                    (x+3.72,height,21.),(x-3.72,height-3.3,23.)],
                   "bc7866",BRICK,roof="c98c71",roof_style=STONE,solid=True)
            with s.detail():
                s.box(x-2.2,9.51,24.73,1.76,16.,.579,"947068",LOUVRE)
                s.beam((x-3.3,height-3.18,-21.),(x+3.6,height+.06,-21.),.17,"d49c79",SCREEN)
        for side in [-1.,1.]:
            s.box(side*18.,7.,2.,.92,2.1,44.,"d39577",BRICK)
    with s.at(393,s.earth(393,-317),-317,-7.):
        s.box(0,3.15,0,22.,13.,25.5,"a35040",BRICK,solid=True)
        s.loft(band(rect(22.6,26.4),9.65),band(rect(.28,26.4),16.),"776b61",TILE,solid=True)
        s.box(0.,9.75,-12.,5.3,21.1,5.3,"b97554",BRICK,solid=True)
        s.tube(0,20.3,-12.,4.17,6.7,"63564c",TILE,4,.22,True)
        s.box(0.,28.,-12.,.31,3.11,.31,"ead9bb",SCREEN)
        s.box(0.,28.52,-12.,1.79,.299,.31,"ead9bb",SCREEN)


def civic_centre(banyan):
    s=Site("gulou_dongjiekou","东街口、东百中心和八一七北路",*DATUM,near=2120.,far=14200.)
    # Dongbai stands on both sides of Yangqiao Road. Preserve that gap
    # as well as the low, continuous commercial frontage down to Jibi Lane.
    ground(s,1422992128,"b0afa6")
    ground(s,1422992127,"adaba2")
    mapped(s,666197627,28.54,"c7bfaa",LOBBY,shops=True,cornice=4.69,lit=True)
    mapped(s,793713185,37.3,"d2c7bc",LOBBY,shops=True,cornice=4.65,lit=True)
    mapped(s,793713200,31.1,"aea395",LOBBY,shops=True,cornice=4.38,lit=True)
    mapped(s,793713194,27.4,"b8b7a8",WINDOW)
    mapped(s,793713198,33.76,"bfbdba",WINDOW)
    mapped(s,985172228,17.93,"b9b19f",LOBBY,lit=True,shops=True)
    mapped(s,985172227,13.95,"c4b8a9",LOBBY,lit=True,shops=True)
    mapped(s,985181953,13.6,"c0b4a1",LOBBY,lit=True,shops=True)
    mapped(s,985181951,14.3,"c0b4a1",LOBBY,lit=True,shops=True)
    wing(s,332.,13.,15.,108.,14.,-12.,scheme="store")
    # Glazed crown and concave viewing platform of the main tower.
    with s.at(241.,s.earth(241.,-311.),-311.,-9.7):
        s.box(-1.,57.6,0.,34.,42.,37.7,"bac2c2",WINDOW,solid=True)
        s.box(0.,79.21,0.,38.,2.35,40.2,"d1cfca",CANOPY,roof="9fa5a5",solid=True)
        s.box(-3.9,81.82,3.56,19.,3.03,17.77,"a7a69d",LOUVRE,solid=True)
        s.box(11.,57.9,-1.,10.3,42.4,38.55,"688392",OFFICE)
        s.box(17.71,57.67,.21,.86,38.83,33.52,"76889b",OFFICE)
        for j in range(8):
            s.box(18.19,57.53,(j-3.5)*4.1,.51,39.,.37,"d4d2c8",STONE)
        s.box(18.5,74.63,.0,.28,5.03,32.6,"677886",LOUVRE)
        for j in range(9):
            s.box(-1.,40.35+4.24*j,0.,34.69,.39,38.14,"d3d0bf",WALL)
        for side in (-1.,1.):
            s.box(side*16.6,58.,0.,1.42,41.,37.98,"d4d7cf",WALL)
            s.box(side*16.92,58.,19.1,.39,41.,.41,"f1d690",SCREEN)
        s.sign("东百中心",0.,75.6,19.35,3.17,0.,"f9e3c1")
        s.sign("东百中心",18.93,74.7,-.46,3.08,-90.,"f9e3c1")
    # More modest buildings along the historic street.
    mapped(s,303186368,28.86,"d2d0c7",WINDOW)
    mapped(s,1012363094,29.1,"aec1c7",GLASS,shops=True,lit=True,cornice=5.)
    mapped(s,1012363105,20.9,"c2b49f",WINDOW)
    mapped(s,1012363111,16.7,"cab8a2",WINDOW,shops=True)
    ground(s,1422992131,"adac9e")
    mapped(s,1012448872,21.7,"d1c4b6",RESIDENCE,shops=True,cornice=6.9)
    wing(s,491.,35.,37.,48.,23.,-14.,scheme="store")
    wing(s,513.,95.,37.,42.,25.,-14.,scheme="store")
    s.sign("安泰中心",445.,s.earth(445.,115.)+17.,136.7,2.98,-15.,"bf502f")
    ground(s,1423026046)
    mapped(s,904679706,15.72,"d6c5aa",LOBBY,shops=True,lit=True)
    wing(s,482.,579.,78.,43.,22.1,-17.,scheme="store")
    wing(s,484.,635.,94.,51.,19.26,-17.,scheme="store")
    mapped(s,705649921,7.7,"b8aa91",WINDOW,roof="76716b")
    huaxiang(s)
    for i in range(22):
        z=-222.+i*18.1
        banyan(s,341.8+z*.234,z,1.24,i)
    return s


def riverside(banyan,post):
    s=Site("gulou_riverside","白马河公园、安泰河和乌山北麓",*DATUM,near=1710.,far=9900.)
    for k in (601484957,605318800,608362210,608362212,610124867,610124868,610124869,
              610124879,610124880,705649919):
        p=ground(s,k,"6e914d",LAWN,.168)
        plant(s,banyan,p,max(7,round(p.area/54.)),k,1.63)
    # Shita Park is modelled in the adjacent pagoda group. The narrow
    # canal here is a visual surface following the terrain, not bathymetry.
    p=ground(s,779458257,"4c7064",WATER,.086)
    plant(s,banyan,p.buffer(6.3).difference(p.buffer(.77)),112,779,1.54)
    for k in [904679716,904679717,904679729]:
        ground(s,k,"4b7a70",WATER,.203)
    # The open strip south of Guanglu Lane, fountains and visitor court.
    plaza=[(-160.,373.),(112.,283.),(139.,453.),(-117.,490.)]
    s.paint(plaza,.071,"8a9864",LAWN,7.)
    s.mask.append(sp.Polygon(plaza))
    s.path([(-116.,394.),(35.,377.),(115.,334.)],4.,.157,"c4bba3")
    s.path([(9.,331.),(22.,392.),(115.,442.)],4.,.167,"b7b5a9")
    for k in range(8):
        x=-92.+k*22.
        post(s,x,394.-(x+116.)*.13,4.3)
    for i in range(7):
        x=-117.+i*18.
        with s.at(x,0.,402.-.29*x,-15.):
            hall(s,0.,0.,14.3,11.8,7.3,low=True)
    plant(s,banyan,sp.Polygon(plaza),175,314,1.51)
    # Small public court on the outside of the western lane.
    s.sources.append(1376934674)
    court(s,-351.,-43.,73.)
    s.clearance(-351.,-43.,23.,35.)
    return s


def gulou(banyan,post):
    return [schools(banyan),clinics(banyan),civic_centre(banyan),riverside(banyan,post),old_blocks(banyan)]


def old_blocks(banyan):
    """The two measured housing courts north of Yijinfang replace the
    much too tall default extrusions attached to old footprint records.
    """
    s=Site("gulou_yijin","衣锦华庭与尚林苑",*DATUM,near=1530.,far=9600.)
    for k in (793713173,793713175):
        p=ground(s,k,"a9af8e")
        plant(s,banyan,p,int(p.area/124.),k,1.39)
    for k,h in [(793713180,15.3),(793713181,18.37),(793713182,17.63),(985135103,14.72),
                (303627048,12.61)]:
        mapped(s,k,h,"dfd4bc",RESIDENCE,roof="776c64",cornice=6.14)
    for x,z,w,d,h,angle in [(-273,-278,36,13,18,-9.),(-268,-245,36,13,18,-10.),
                            (-265,-214,36,13,19,-11.),(-221,-288,40,13,17.,-10.),
                            (-219,-221,34,14,18.,-10.),(-114,-236,33,12,15.,-11.)]:
        wing(s,x,z,w,d,h,angle,scheme="home")
    s.path([(-286,-293),(-271,-181),(-246,-186),(-193,-199),(-99,-219)],4.35,.124,"8d877e")
    return s


def neighbours(group,banyan):
    """Local street blocks, confined to the gaps between measured campuses.

    Preserve all surveyed enclosures. A row is admitted only when a full
    oriented plan rectangle and its eaves fit within the lot, clear of
    traffic lanes, parks, earlier buildings and the next lot's setback.
    """
    from civic_streets import local_obstacles, wet
    from civic_oldtown import outline
    s=Site("gulou_housing","通湖路、道山路周边里弄与公寓",*DATUM,near=1530.,far=9700.)
    s.only_infill=True
    roads,original=local_obstacles(*DATUM,980)
    protected=[p for previous in group for p in previous.mask]
    protected.extend([sp.box(324.,520.,453.,611.),sp.box(826.,493.,1050.,681.)])
    obstacle=sp.STRtree(protected)
    # The parcel edges without individual surveys follow the river and
    # street blocks. The layout within those edges is a neighbourhood fit.
    lots=[
        (305672677,-13.,6),(305672679,-13.,6),(1376934655,-14.,6),
        ([(-685,-203),(-457,-249),(-493,-185),(-443,-138),(-652,-90)],-15.,6),
        ([(-708,-237),(-621,-276),(-443,-311),(-456,-236),(-688,-203)],-16.,7),
        ([(-647,-72),(-411,-122),(-366,-44),(-353,89),(-387,165),(-568,183)],-14.,6),
        ([(-555,181),(-390,166),(-303,198),(-254,249),(-218,364),(-443,436),(-551,447)],-16.,6),
        ([(-559,469),(-225,384),(-183,435),(-129,605),(-439,661),(-556,666)],-13.,5),
        ([(-202,367),(-144,374),(-125,496),(49,482),(164,460),(199,568),(-94,614)],-12.,6),
        ([(116,279),(409,187),(421,310),(184,449),(138,399)],-16.,7),
        ([(458,173),(769,112),(815,286),(791,454),(503,530)],-13.,6),
        ([(566,-166),(821,-207),(853,99),(718,133),(604,158)],-10.,6),
        ([(536,524),(721,479),(824,457),(860,684),(591,698)],-15.,7),
        ([(-605,-723),(-383,-727),(-286,-624),(-213,-356),(-557,-301)],-15.,6),
        ([(341,-739),(736,-726),(821,-647),(872,-435),(364,-408)],-11.,6),
        ([(-701,-453),(-540,-609),(-480,-296),(-645,-251)],-14.,6),
    ]
    # Existing station, clinic and school grounds have higher surface priority.
    rng=Random(306787275)
    booked=[]
    blocks={}
    def near_cells(p):
        x0,z0,x1,z1=p.bounds
        return [(i,j) for i in range(int(x0//30.),int(x1//30.)+1)
                for j in range(int(z0//30.),int(z1//30.)+1)]
    for definition,yaw,floors in lots:
        if isinstance(definition,int):
            patch=polygon(definition)
            s.sources.append(definition)
        else:
            patch=sp.Polygon(definition)
        s.mask.append(patch)
        clean=patch.difference(sp.union_all([*booked,*protected],grid_size=.01))
        if clean.is_empty:continue
        for part in sp.get_parts(clean):
            if isinstance(part,sp.Polygon) and part.area>56.:
                s.pavement.append((.017,part,"a4a58a",BORDER,12.,s.layers))
        booked.append(patch)
        ctr=patch.centroid
        x,z=ctr.x,ctr.y
        a=radians(yaw)
        c,b=cos(a),sin(a)
        sp.prepare(clean)
        # Scan rows in the local street azimuth, giving compact urban blocks
        # a shared roof colour and setbacks while keeping separate entrances.
        left,top,right,bottom=patch.bounds
        extent=max(right-left,bottom-top)*.66
        for stride,depth,gap in [(29.,14.2,11.),(22.,10.8,4.1)]:
            v=-extent
            while v<extent:
                u=-extent
                while u<extent:
                    tx=x+u*c-v*b
                    tz=z+u*b+v*c
                    u+=gap
                    if not sp.contains_xy(clean,tx,tz):continue
                    for width in ([43.,33.,25.] if depth>12. else [23.,16.]):
                        shape=outline(tx,tz,yaw,width+3.5,depth+2.6)
                        if not clean.covers(shape):continue
                        if roads.intersects(shape):continue
                        corners=list(shape.exterior.coords)
                        if wet(s,[q[0] for q in corners],[q[1] for q in corners]).any():continue
                        if len(original.query(shape,predicate="intersects")):continue
                        if len(obstacle.query(shape,predicate="intersects")):continue
                        cells=near_cells(shape)
                        if any(p.intersects(shape) for k in cells for p in blocks.get(k,[])):continue
                        for k in cells:blocks.setdefault(k,[]).append(shape)
                        height=(floors+rng.choice([-1,0,0,1,2]))*3.15
                        if depth<12.:height-=3.15
                        with s.at(tx,s.earth(tx,tz),tz,yaw):
                            pts=rect(width,depth)
                            foot=min(-1.4,min(s.earth(i,j) for i,j in pts)-.75)
                            color=rng.choice(["c7bfae","d5c3ac","c7c7be","d7cec0","c2b39f"])
                            s.box(0.,(height+foot)*.5,0.,width,height-foot,depth,color,RESIDENCE,
                                  roof="938f84",roof_style=ROOF,solid=True)
                            if rng.random()<.584:
                                s.loft(band(rect(width+.3,depth+.3),height),
                                       band(rect(width-4.4,.32),height+1.64),
                                       rng.choice(["6e6f6d","987161","8a6c57","847a73"]),
                                       TILE,solid=True)
                            else:
                                with s.detail():
                                    s.box(-width*.221,height+.98,0.,4.22,1.97,4.51,"aaa498",LOUVRE)
                            with s.detail():
                                for side in (-1.,1.):
                                    s.box(side*width*.26,height*.5,depth*.5-.02,width*.24,height,.87,
                                          color,RESIDENCE,roof="aba499")
                                s.box(0.,1.,depth*.5,3.62,3.07,1.76,"545658",WINDOW)
                                if rng.random()<.46:
                                    s.box(0.,1.36,-depth*.5,width,3.38,1.42,"888877",SHOP)
                            banyan(s,width*.337,-depth*.5-4.34,1.43,len(blocks))
                        u+=width*.53
                        break
                v+=stride
        plant(s,banyan,clean,int(clean.area/1340.),round(x+z),1.57)
    return s
