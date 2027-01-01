# SPDX-License-Identifier: GPL-3.0-or-later
"""Civil terminal halls, enclosed concourses and static boarding bridges.

All plan dimensions are in metres from the game's existing runway datum.
OSM terminal outlines are projected into that frame. There are no changes
to operational runway data, guidance, flight slots or approach procedures.
"""
from math import atan2, cos, degrees, hypot, pi, sin
import json

from airfield_clearance import letter
from civic_geometry import (Site, ROOT, PLAIN, ROOF, STONE, SCREEN, CANOPY,
                            GLASS, LOUVRE, PAVING, GRID, MARK, LAMP, COURT)

SKYLIGHT=29
APRON=34


def terminal(s,x,z,w,d,h,modules,title,*,public_side=1,shape="roll"):
    with s.at(x,s.earth(x,z),z):
        s.clearance(0.,0.,w+15.,d+17.)
        s.box(0.,h*.5-4.,0.,w,h+8.,d,"7394a2",GLASS,roof="acb4b0",solid=True)
        for side in (-1.,1.):
            side_x=w*.5*side
            for y in [4.87,h*.56,h-1.49]:
                s.box(side_x,y,0.,1.33,.63,d,"c0c6c0",CANOPY)
            with s.detail():
                for j in range(modules*4):
                    span=(j+.5)/(4.*modules)*d-d*.5
                    s.box(side_x,h*.5,span,1.76,h,1.07,"d4d6d3",PLAIN)
        span=w+16.71
        length=d+11.13
        def top(t,u):
            # t runs across the hall and u along its longitudinal axis.
            # T4 has the rhythmic uplift of a local tiled gable, expressed
            # here as a series of steel vaults. T2 has broad curved spans.
            f=abs(t)
            edge=abs(u)
            rib=u*modules*pi
            if shape=="swallow":
                peak=4.81+3.45*cos(rib)+8.61*f**4
                rise=peak+.872*cos(3.*pi*t)+3.444*edge**5
            elif shape=="wave":
                rise=6.38+3.47*cos(1.13*pi*t)+2.46*cos(rib)+5.964*edge**4+4.68*f**4
            else:
                rise=5.52+4.42*cos(.831*pi*t)+1.42*cos(rib)-3.41*edge**8
            return (t*span*.5,h+rise,u*length*.5)
        # Coarser sectors for the contact envelope. The eave extensions
        # remain free below; only the occupied hall is a continuous solid.
        for k in range(modules*2):
            a,b=k/modules-1.,(k+1)/modules-1.
            for j in range(4):
                left,right=j*.5-1.,j*.5-.5
                quad=[top(left,a),top(right,a),top(right,b),top(left,b)]
                s.solid([(u,h-.6,v) for u,_,v in quad],quad)
        for k in range(modules*6):
            a,b=(k*2.)/(modules*6)-1.,((k+1.)*2.)/(modules*6)-1.
            for j in range(12):
                left,right=j/6.-1.,(j+1.)/6.-1.
                quad=[top(left,a),top(right,a),top(right,b),top(left,b)]
                glass=j in (3,8) and k%6 in (1,2,3,4)
                s.face(quad,"7b9aaa" if glass else "dce1e5",GLASS if glass else SKYLIGHT,up=True)
                if j==0 or j==11:
                    side=(quad[0],quad[3]) if j==0 else (quad[1],quad[2])
                    p,q=side
                    s.face([p,q,(q[0]*.922,h,q[2]*.956),(p[0]*.922,h,p[2]*.956)],
                           "abb7bd",LOUVRE)
                    s.beam(p,q,.327,"c4deed",SCREEN)
                if not k or k==modules*6-1:
                    p,q=(quad[0],quad[1]) if not k else (quad[2],quad[3])
                    s.face([p,q,(q[0]*.942,h,q[2]*.964),(p[0]*.942,h,p[2]*.964)],"91a7af",GLASS)
                with s.detail():
                    if k%6==0:
                        s.beam(quad[0],quad[1],.273,"bccbd0",CANOPY)
                    if j in [3,4,8,9]:s.beam(quad[0],quad[3],.151,"7c9097",CANOPY)
        # Sheltered departure kerb and front name letters.
        front=public_side*w*.5
        s.box(front+public_side*6.9,h*.612,0.,14.11,.93,d*.84,"c5c8c2",CANOPY,
              roof="cecac0",solid=True,floor=True)
        for j in range(modules*2):
            zz=((j+.5)/(modules*2.)-.5)*d*.837
            s.tube(front+public_side*12.2,-4.,zz,.422,h*.612+4.1,"d1d2cd",PLAIN,6,.389)
        s.sign(title,front+public_side*1.16,h*.818,0.,min(4.16,h*.193),-90.*public_side,"f8df98")
        with s.detail():
            for j in range(7):
                zz=(j-3)*d*.11
                s.box(front+public_side*1.09,2.,zz,2.43,6.,12.2,"345b71",GLASS)
                s.box(front+public_side*2.35,4.73,zz,.414,.62,11.92,"e5c27a",LAMP)


def finger(s,start,end,width,count,side,*,height=11.77,occupied=False):
    x,z=start
    dx,dz=end[0]-x,end[1]-z
    length=hypot(dx,dz)
    angle=degrees(atan2(dz,dx))
    with s.at(x+dx*.5,0.,z+dz*.5,angle):
        floors=max(s.earth(0.,0.),s.earth(-length*.5,0),s.earth(length*.5,0))
        # Stand elevations follow the local apron, leaving the bridge curb
        # on wheels. The continuous passenger gallery is level.
        s.clearance(.0,.0,length+2.,width+4.)
        if not occupied:
            s.box(0.,floors+height*.5-4.,0.,length,height+8.,width,
                  "80a5b6",GLASS,roof="b3c0c5",roof_style=ROOF,solid=True)
            s.box(0.,floors+height+.27,0.,length+.62,.714,width+2.7,
                  "b7bdc2",CANOPY,roof="c2cbce",roof_style=SKYLIGHT)
            for j in [-1.,1.]:
                s.box(0,floors+height-.784,j*(width*.5+.28),length,.319,.63,"aed2e6",SCREEN)
        for i in range(count):
            u=((i+.5)/count-.5)*length
            gate=width*.5*side
            contact=s.earth(u,gate+21.*side)
            deck=max(contact+4.1,floors+5.43)
            s.box(u,floors+7.37,gate,7.71,4.6,6.8,"b6bdbe",LOUVRE,solid=True)
            # Short static jetway. Rotation and docking are not modelled.
            s.box(u,deck+1.37,gate+side*11.1,3.84,3.29,17.86,
                  "798d96",GLASS,roof="ccced1",roof_style=CANOPY,solid=True,floor=True)
            s.box(u,deck+1.36,gate+side*20.1,5.26,3.64,4.09,"889293",LOUVRE,solid=True)
            s.volume(u,.5*(deck+contact),gate+side*19.4,1.17,deck-contact,1.48)
            s.tube(u,contact-.41,gate+side*19.4,.742,deck-contact+.82,"77766c",n=6)
            with s.detail():
                s.box(u,floors+height+1.07,0.,5.18,.84,width*.39,"8e9898",GRID)
                for sign in [-1.,1.]:
                    s.box(u+sign*1.46,contact+.56,gate+side*19.4,.774,1.14,1.33,"353737")
                s.box(u+3.,deck+3.4,gate+side*3.54,1.41,.623,.3,"ffc156",LAMP)
            # Keep the parking line in both LODs. The bridge nose is
            # offset from the centreline at the forward passenger door.
            from airport_furniture import line,hatched,vehicle
            from airport_ramp import reserve
            lead=u+6.4*side
            line(s,lead,gate+side*55.,.81,61.)
            for v in [26.,31.,37.]:line(s,lead,gate+side*v,5.6,.54)
            clear=min(17.2,length/count*.425)
            for v in [-clear,clear]:
                line(s,lead+v,gate+side*47.,.472,49.,"c94e42")
            if clear>=16.6:
                reserve(s,lead,gate+side*26.6,90.*side)
            if i%3==1 and length/count>42.:
                hatched(s,u+14.2,gate+side*12.,12.1,4.)
                vehicle(s,u+14.,gate+side*17.,paint="d29c49" if i%2==0 else "4781a0")


def garage(s,x,z,w,d,h):
    with s.at(x,s.earth(x,z),z):
        s.clearance(0.,0.,w+1.,d+1.)
        s.box(0.,h*.5-4.,0.,w,h+8.,d,"8b8c80",LOUVRE,roof="8e9191",roof_style=ROOF,solid=True)
        for j in range(1,round(h/3.4)+1):
            s.box(0.,j*h/round(h/3.4),0.,w+.6,.39,d+.69,"b0b8b6",STONE)
        # A parapet and two stair towers remain at distance. The old
        # low LOD omitted every rooftop feature, leaving a white block.
        for i in [-1.,1.]:
            s.box(i*(w*.5-7.95),h+1.41,d*.381,11.33,2.86,13.54,"85887d",LOUVRE,solid=True)
            s.box(i*(w*.5-.64),h+.77,0.,.87,1.29,d,"a6afb1",STONE,solid=True)
            s.box(0.,h+.77,i*(d*.5-.64),w-1.9,1.29,.87,"a6afb1",STONE,solid=True)
        from airport_furniture import vehicle
        # Covered photovoltaic parking rows have open ends and a break
        # every fourth bay, with poles reaching the upper car deck.
        rows=max(1,int((w-18.)/25.))
        for i in range(rows):
            x=(i-(rows-1)*.5)*(w-15.)/rows
            for j in (-1.,1.):
                z=j*d*.21
                bay=d*.324
                s.box(x,h+3.29,z,10.38,.378,bay,"3c5872",GRID,roof="526c82",
                      roof_style=GRID,solid=True,floor=True)
                for k in (-1,1):
                    s.box(x,h+1.62,z+k*bay*.395,.46,3.27,.38,"79847e",PLAIN,solid=True)
                    with s.detail():
                        s.box(x+k*5.08,h+3.54,z,.19,.16,bay,"b4b7b2",PLAIN)
            if w>120.:
                vehicle(s,x+4.,0.,90.,paint=["c8bc9b","40708b","bf604a"][i%3],deck=h+.22)


def fuzhou_airport(airport,banyan,post):
    s=Site("changle_terminals","福州长乐国际机场航站区",airport["lat"],airport["lon"],
           source=[208568024,1422594275],base=airport["alt"],near=2510.,far=19900.)
    s.letter=letter(airport)
    with s.at(angle=airport["heading"]):
        from terminal_hubs import taxiway
        from airport_furniture import line
        taxiway(s,airport,1.)
        other=next(r for r in json.loads((ROOT/"data/airfields.json").read_text("utf8"))
                   if r["id"]=="ZSFZ" and r["end"]=="04")
        dx,dz=s.local(other["lat"],other["lon"])
        transverse=dx*s.cs+dz*s.sn
        with s.at(transverse,0.,dz*s.cs-dx*s.sn,other["heading"]-airport["heading"]):
            taxiway(s,other,-1.)
        for x,q,positions in [(131.,327.,(1374.,1827.,2267.)),
                              (1499.,transverse-131.,(1531.,1867.,2104.))]:
            for a in positions:
                s.paving((x+q)*.5,-a,q-x+2.,23.,.081,"767d7f",APRON,19.)
                s.clearance((x+q)*.5,-a,q-x+3.,25.)
                line(s,(x+q)*.5,-a,q-x+.34,.84)
                s.lane([(x,-a),(q,-a)])
            edge=q if x<200. else x
            line(s,edge,-(positions[-1]+positions[0])*.5,.82,positions[-1]-positions[0]+.61)
            s.lane([(edge,-positions[0]),(edge,-positions[-1])],stand=True)
        # T1's hall is behind its long coast-side pier. The terminal is
        # on the positive local X side of the original runway.
        s.clearance(472.,-1800.,374.,1482.)
        s.clearance(662.,-1770.,255.,661.)
        s.clearance(1101.,-1819.,263.,728.)
        s.clearance(1380.,-1803.,428.,821.)
        s.paving(424.,-1800.,310.,1140.,.059,"868883",APRON,18.)
        s.paving(831.,-1788.,543.,484.,.081,"898e85",PAVING,15.)
        for direction in [-1.,1.]:
            with s.at(439.,0.,-1802.+direction*577.,direction*25.73):
                s.paving(0.,0.,164.,335.,.071,"8c8b81",APRON,13.)
        terminal(s,623.,-1768.,105.,311.,24.13,6,"福州长乐国际机场  T1")
        finger(s,(555.,-2326.),(555.,-1284.),39.78,21,1.)
        finger(s,(456.,-2521.),(555.,-2326.),37.,4,1.)
        finger(s,(555.,-1284.),(456.,-1081.),37.,4,1.)
        # T2 faces T1 across the ground transportation concourse.
        s.paving(1372.,-1817.,381.,741.,.072,"848783",APRON,17.)
        s.paving(1156.,-1815.,252.,666.,.077,"90908a",PAVING,13.)
        terminal(s,1123.,-1823.,149.9,402.,26.7,5,"福州长乐国际机场  T2",public_side=-1.,shape="wave")
        finger(s,(1174.,-1624.),(1174.,-2016.),48.2,7,1.,height=15.6,occupied=True)
        finger(s,(1155.,-2011.),(1261.,-2081.),51.4,2,1.,height=16.)
        finger(s,(1261.,-2081.),(1438.,-2173.),53.,4,1.,height=16.)
        finger(s,(1160.,-1641.),(1279.,-1551.),50.,2,-1.,height=16.)
        finger(s,(1279.,-1551.),(1438.,-1477.),53.,4,-1.,height=16.)
        for x,z in [(1420.,-2163.),(1421.,-1496.)]:
            with s.at(x,0.,z,36. if z>-1700. else -36.):
                s.box(0.,6.,0.,57.,19.8,67.,"9aa6a8",GLASS,roof="c7c9c1",roof_style=CANOPY,solid=True)
        # The land-side gallery and two parking structures leave a gap
        # at the front road, instead of a solid block between terminals.
        garage(s,737.,-1781.,78.,154.,11.6)
        garage(s,976.,-1917.,94.,123.,13.6)
        garage(s,974.,-1705.,94.,126.,13.6)
        with s.at(865.,0.,-1814.):
            s.clearance(.0,.0,127.,169.)
            s.box(0.,3.52,0.,122.,15.,153.,"89a9b3",GLASS,roof="cbd0cb",roof_style=ROOF,solid=True)
        for i in range(23):
            for x in (368.,1358.):
                z=-2218.+i*39.
                if x>1000 and (z<-1970. or z>-1630.):continue
                post(s,x,z,10.9,180. if x>900 else 0.)
    return s


def xiamen_airport(airport,banyan,post):
    s=Site("gaoqi_terminals","厦门高崎国际机场航站区",airport["lat"],airport["lon"],
           source=[164670546,326732171],base=airport["alt"],near=1800.,far=16200.)
    s.letter=letter(airport)
    from terminal_hubs import taxiway
    from airport_furniture import line
    with s.at(angle=airport["heading"]):
        taxiway(s,airport,1.)
    # The halls were set out in an earlier runway frame, 48 m to the right at
    # the 05 end. They match the mapped outlines there and keep that place.
    dx,dz=s.local(24.534599,118.114998)
    with s.at(dx,0.,dz,51.65):
        turn=(airport["heading"]-51.65)*pi/180.
        shift=dx*cos(51.65*pi/180.)+dz*sin(51.65*pi/180.)
        def taxi(a):
            """The parallel lane of the measured runway, a metres along."""
            return 131.-shift+a*turn
        for x,first,last in ((291.,773.,1406.),(338.,3026.,3220.)):
            for a in (first,last):
                b=taxi(a)
                s.paving((b+x)*.5,-a,x-b+2.,23.,.074,"777c79",APRON,19.)
                s.clearance((b+x)*.5,-a,x-b+3.,24.)
                line(s,(b+x)*.5,-a,x-b+.2,.84)
                s.lane([(b,-a),(x,-a)])
            line(s,x,-(first+last)*.5,.88,last-first+.36)
            s.lane([(x,-first),(x,-last)],stand=True)
        s.clearance(426.,-1097.,288.,855.)
        s.clearance(558.,-1108.,141.,428.)
        s.clearance(489.,-3047.,423.,480.)
        s.clearance(690.,-3077.,157.,459.)
        s.paving(351.,-1096.,207.,823.,.059,"8a8b82",APRON,17.)
        s.paving(584.,-1118.,181.,339.,.097,"979786",COURT,14.)
        terminal(s,516.,-1119.,86.,247.,20.8,4,"厦门高崎国际机场  T3",shape="roll")
        finger(s,(459.,-1478.),(459.,-712.),27.,16,1.)
        s.paving(453.,-3062.,324.,454.,.059,"8e918b",APRON,17.)
        s.paving(729.,-3087.,235.,441.,.08,"908d81",PAVING,14.)
        terminal(s,672.,-3082.,116.,392.,21.2,8,"厦门高崎国际机场  T4",shape="swallow")
        finger(s,(297.,-2926.),(616.,-2926.),56.7,7,-1.,height=13.34)
        finger(s,(298.,-2926.),(551.,-2926.),54.7,5,1.,height=12.86,occupied=True)
        garage(s,626.,-1050.,67.,122.,11.46)
        garage(s,810.,-3047.,86.,129.,12.5)
        for k in range(20):
            z=-1438.+k*36.
            post(s,332.,z,8.3)
    return s


def airports(banyan,post):
    fields=json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    ports=[]
    for code,end,build in [("ZSFZ","03",fuzhou_airport),("ZSAM","05",xiamen_airport)]:
        airport=next(f for f in fields if f["id"]==code and f["end"]==end)
        ports.append(build(airport,banyan,post))
    return ports
