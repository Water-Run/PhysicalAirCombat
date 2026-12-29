# SPDX-License-Identifier: GPL-3.0-or-later
"""Surveyed station envelopes around Fuzhou South, Xiamen and Xiamen North.

The X axis in each plan lies along the mapped tracks. Station halls are
carried *over* these tracks. Each outdoor canopy has an open bottom and
independent supports; the full station perimeter is only a clearance mask.
"""
from math import cos, sin, pi
from civic_geometry import (Site, PLAIN, ROOF, SCREEN, LAMP, GLASS,
                            STONE, COURT, LAWN, PAVING, MARK, CANOPY)
from civic_transit import platform_roof, station_sign

CLADDING=29


def canopies(s,range_x,rows,limit=9.2):
    """Use the local terrain along each platform. Several sites have a
    pronounced slope and must not use the origin's grade for the far end.
    """
    for x0,x1 in range_x:
        for z,d in rows:
            level=max(s.earth(x0+(x1-x0)*i/6,z) for i in range(7))+limit
            platform_roof(s,(x0+x1)*.5,z,x1-x0,d,level,1.46,27.)
            # Narrow directional fascia and the overhead contact reinforcement.
            with s.detail():
                for x in range(round(x0+9.),round(x1-2.),23):
                    s.box(x,level+1.52,z,.369,.35,d*.62,"89969c",PLAIN)


def forecourt(s,x,z,w,d,angle,banyan,post):
    with s.at(x,0.,z,angle):
        s.clearance(0.,0.,w-.44,d-.44)
        s.paving(0.,0.,w,d,.094,"9da198",COURT,12.)
        s.paving(0.,d*.177,w*.549,d*.455,.119,"b3b3aa",PAVING,9.)
        for i in range(-4,5):
            s.paving(i*w*.057,d*.17,w*.031,d*.386,.129,"969b98",COURT,7.)
        s.paving(0.,-d*.32,w,12.,.139,"737475",PAVING,7.)
        s.paving(0.,-d*.32,w-.12,.27,.182,"d8c78c",MARK,9.)
        with s.detail():
            for i in range(-4,5):
                s.paving(w*i*.089,1.,.46,d*.529,.131,"c6c4b7",MARK,9.)
        for k in (-1.,1.):
            s.paving(k*w*.389,d*.096,w*.102,d*.43,.157,"6d8746",LAWN,8.)
            for j in range(4):
                banyan(s,k*w*.387,d*(j*.113-.071),1.14,j+(7 if k>0 else 0))
            for j in range(4):
                post(s,k*w*(.211+j*.086),-d*.204,6.56,90.)
            post(s,k*w*.23,d*.362,7.34,270.)


def station_hall(s,x,z,w,d,crown,profile,*,steps=12,ribs=12,floor_level=8.3):
    """Ruled roof patches, glazed facade and a raised passenger concourse.

    profile() returns the roof height above crown and whether a patch is a
    skylight. The lower slab is continuous, even below the translucent roof.
    """
    with s.at(x,0,z):
        s.clearance(0.,0.,w-2.,d-2.)
        # Retain the overhang between the bearing surface and the facade.
        s.box(0.,(floor_level+crown)*.5,0.,w-8.,crown-floor_level,d-8.,
              "658293",GLASS,roof="afbdc1",roof_style=ROOF,solid=True,floor=True)
        def roof(u,v):
            return (u*w*.5,crown+profile(u,v)[0],v*d*.5)
        def panel(j,k,n,m):
            a,b,c,f=2.*j/n-1.,2.*(j+1)/n-1.,2.*k/m-1.,2.*(k+1)/m-1.
            return [roof(a,c),roof(b,c),roof(b,f),roof(a,f)]
        for j in range(steps):
            for k in range(ribs):
                q=panel(j,k,steps,ribs)
                # Keep the static upper volume inside the concourse cross
                # section, without imposing a solid under its cantilevers.
                s.solid([(u,crown-.64,v) for u,_,v in q],q)
        for detailed in [False,True]:
            n=steps*(2 if detailed else 1)
            m=ribs*(2 if detailed else 1)
            with s.detail(detailed):
                for j in range(n):
                    for k in range(m):
                        q=panel(j,k,n,m)
                        glass=profile((2.*j+1.)/n-1.,(2.*k+1.)/m-1.)[1]
                        pigment,material=("718d9d",GLASS) if glass else ("b3bdc3",CLADDING)
                        s.face(q,pigment,material,up=True)
                        if detailed and (j%4==0 or glass):s.beam(q[0],q[3],.109,"98a5ac",CANOPY)
                        for ia,ib,edge in [(0,1,k==0),(2,3,k==m-1),(0,3,j==0),(1,2,j==n-1)]:
                            if not edge:continue
                            a,b=q[ia],q[ib]
                            p=[(r*(1.-8./w),crown-.04,t*(1.-8./d)) for r,_,t in (b,a)]
                            s.face([a,b,*p],"839aa5",GLASS)
                            s.beam(a,b,.547,"d4dbe0",CANOPY)
                            if detailed:
                                s.beam((a[0],a[1]-.47,a[2]),(b[0],b[1]-.47,b[2]),
                                       .182,"e4c782",SCREEN)
                                s.beam(a,p[1],.26,"adbfc8",PLAIN)
        for side in (-1.,1.):
            s.box(side*(w*.5-4.),floor_level+.73,0,1.15,1.64,d-7.8,"b6b5b0",STONE)
            with s.detail():
                for j in range(ribs*2):
                    t=(j+.5)/(2.*ribs)-.5
                    s.box(side*(w*.5-4.),(crown+floor_level)*.5,t*(d-8.),
                          1.19,crown-floor_level,.86,"c6cccb",STONE)


def front(s,title,x,z,w,d,h,angle,*,pillars=10,sign_h=4.8):
    """Glazed entrance block at grade. Local +Z points away from the tracks."""
    with s.at(x,0,z,angle):
        s.clearance(0.,0.,w,d)
        floor=min(s.earth(w*.5*i,d*.5*j) for i in (-1.,0.,1.) for j in (-1.,0.,1.))-1.4
        s.box(0.,(h+floor)*.5,0.,w,h-floor,d,"7293a6",GLASS,roof="b7c4c8",roof_style=ROOF,solid=True)
        s.box(0.,h-.62,d*.5+3.01,w+3.86,1.61,9.4,"d4d4d0",CANOPY,solid=True,floor=True)
        for j in range(pillars):
            u=w*((j+.54)/pillars-.5)
            y=s.earth(u,d*.5+4.)-.71
            s.tube(u,y,d*.5+4.61,.743,h-y, "d9d9ce",PLAIN,8,1.03)
            s.volume(u,(h+y)*.5,d*.5+4.61,1.51,h-y,1.51)
            with s.detail():
                for k in (-1.,1.):
                    s.beam((u,(h+y)*.5,d*.5+4.61),(u+k*4.47,h-.73,d*.5+4.61),.49,"d4d7d2")
                s.box(u,y+2.76,d*.5+.47,min(8.,w/pillars-.8),5.5,1.32,
                      "507280",GLASS,roof="b1bcba")
                s.box(u,y+5.71,d*.5+1.,min(8.42,w/pillars-.62),.36,2.21,"e9d09b",LAMP)
        s.box(0.,h-1.27,d*.5+7.8,w+2.6,.28,.41,"dfc797",SCREEN)
        station_sign(s,title,0.,h+sign_h*.62+.23,d*.5+6.12,sign_h,0.)


def fuzhou_south(banyan,post):
    s=Site("fuzhou_south","福州南站新旧站房及东西广场",25.98896,119.38682,
           source=[916922045,1024255161,835455349,835455350,835455351,835455352,
                   835455353,835455354,835455355,1212403068],near=2570.,far=16900.)
    with s.at(angle=71.3):
        # Original station on the west side, with the transverse hall
        # and two unequal banks of platform awnings.
        s.clearance(-19.,116.,454.,169.)
        s.clearance(-18.,-135.,456.,193.)
        s.paving(-21.,-19.,456.,470.,.055,"92928d",PAVING,11.)
        w_platforms=[(49.,16.2),(67.,17.1),(88.,18.75),(108.,18.8),
                     (141.,18.8),(162.,19.47),(188.,20.84)]
        canopies(s,[(-260.,-138.),(86.,215.)],w_platforms)
        def old(u,v):
            return 2.1+5.94*(1.-u*u)+1.17*cos(v*pi*2.),.22<abs(u)<.35 and abs(v)<.66
        station_hall(s,-26.,112.,226.,185.,34.9,old,floor_level=24.6)
        front(s,"福州南站",-21.,228.,244.,61.,29.7,0.,pillars=13,sign_h=6.2)
        forecourt(s,-23.,307.,249.,77.,0.,banyan,post)
        # Shared concourse joining the two platform banks.
        station_hall(s,-25.,-8.,220.,75.,32.7,
                     lambda u,v:(1.9+2.*(1.-u*u),abs(v)<.29),steps=10,ribs=6,floor_level=24.3)
        def ark(u,v):
            # Bowed front edge and the longitudinal glazed strip above the hall.
            level=5.3+4.12*cos(u*pi*.88)+2.21*(1.-v*v)+1.9*(abs(v)**6)
            return level,((.29<abs(u)<.47 and abs(v)<.68) or
                          (abs(u)<.091 and abs(v)<.61))
        station_hall(s,-16.,-138.,168.,206.,38.9,ark,steps=16,ribs=15,floor_level=25.5)
        front(s,"福州南站",-11.,-249.,128.,57.,33.96,180.,pillars=8,sign_h=6.12)
        # Four branched columns evoke the banyan framing the eastern entrance.
        for j in [-1.5,-.5,.5,1.5]:
            u=-11.+j*30.6
            z=-274.17
            y=s.earth(u,z)-1.5
            s.tube(u,y,z,1.45,21.-y,"d7d8ce",PLAIN,8,1.22)
            s.volume(u,(21.+y)*.5,z,2.53,21.-y,2.53)
            for sign in (-1.,1.):
                s.beam((u,19.,z),(u+sign*8.5,33.7,z-4.25),1.08,"d7d8ce",CANOPY)
        # The measured new bank has a continuous canopy extending over all
        # tracks. Split it into longitudinal shallow vaults for contact.
        canopies(s,[(-247.,-99.),(67.,210.)],[(-51.-21.4*k,21.19) for k in range(9)],9.6)
        forecourt(s,-8.,-350.,231.,126.,180.,banyan,post)
        precinct(s,(-19.,-8.),(509.,545.),banyan,post,
                 links=[[(-204.,-454.),(-201.,-365.),(-148.,-338.),(-123.,-310.),(102.,-310.),
                         (129.,-337.),(182.,-366.),(180.,-431.)],
                        [(180.,-431.),(162.,-448.),(-186.,-462.),(-204.,-454.)],
                        [(-152.,300.),(-144.,278.),(-97.,273.),(107.,273.),(133.,300.)],
                        [(-202.,345.),(-181.,320.),(-160.,315.)]],
                 parking=[(-184.,-295.,107.,64.),(166.,-295.,107.,64.),(-207.,309.,68.,64.)],
                 forests=[(-8.,-284.,205.,11.),(-8.,-419.,226.,11.),
                          (8.,358.,241.,19.),(-213.,240.,61.,12.),(164.,233.,65.,12.)])
    return s


def xiamen_north(banyan,post):
    s=Site("xiamen_north","厦门北站南北两座站房",24.639316,118.067697,
           source=[243013878,1220158925,365438649,365438650,365438652,
                   365438654,365438656,365438658],near=2850.,far=17200.)
    with s.at(angle=-26.45):
        s.clearance(98.,106.,465.,177.)
        s.clearance(110.,-148.,423.,174.)
        s.paving(99.,-2.,459.,428.,.057,"878984",PAVING,13.)
        canopies(s,[(-130.,-38.),(239.,326.)],
                 [(48.,22.),(74.,21.7),(99.,22.),(131.,21.),(153.,21.6),(179.,22.6)])
        # Minnan-inspired old south hall, with a raised, forked ridge.
        def swallow(u,v):
            h=3.77+6.85*(1.-abs(u)**1.17)+6.69*abs(u)**5+3.4*abs(v)**6
            return h,abs(v)<.54 and (.21<abs(u)<.29 or .65<abs(u)<.73)
        station_hall(s,100.,110.,274.,194.,30.4,swallow,steps=16,ribs=12,floor_level=19.91)
        front(s,"厦门北站",99.,208.,279.,27.,29.1,0.,pillars=14,sign_h=6.51)
        with s.at(99.,0.,210.):
            for j in range(24):
                u,v=-1.+j/12.,-1.+(j+1)/12.
                def crest(c):
                    return 30.6+swallow(c,1.)[0]+4.8*abs(c)**6
                s.beam((136.*u,crest(u),0.),(136.*v,crest(v),0.),1.33,"b7b7aa",CANOPY)
            for sign in (-1.,1.):
                for k in range(2):
                    s.beam((sign*134.,crest(1.),0.),
                           (sign*(144.+k*4.),crest(1.)+8.-k*3.,1.4*k),1.41,"a2a79f",CANOPY)
        forecourt(s,100.,296.,289.,128.,0.,banyan,post)
        station_hall(s,101.,-17.,157.,71.,29.97,
                     lambda u,v:(2.6+2.*(1.-u*u),abs(v)<.21),steps=10,ribs=5,floor_level=19.45)
        # North hall. Reported main roof dimensions are 267 by 143 metres.
        # Four bright oculi are set inside a sequence of four long swells.
        def wave(u,v):
            phase=4.*pi*(v+.086*u*u)+.34*sin(pi*u)
            h=11.85-10.14*cos(phase)+2.25*u*u+2.3*abs(v)**6
            skylight=any((u/.41)**2+((v-peak)/.118)**2<1.
                         for peak in (-.75,-.25,.25,.75))
            return h,skylight
        station_hall(s,110.,-180.,143.,267.,29.96,wave,steps=14,ribs=32,floor_level=18.65)
        canopies(s,[(-95.,38.5),(181.5,314.)],[(-76.-21.*k,20.86) for k in range(8)])
        for sign in (-1.,1.):
            u=110.+sign*104.
            s.box(u,9.07,-268.,67.,32.5,70.,"809aa2",GLASS,roof="c4d0cf",roof_style=ROOF,solid=True,floor=True)
            s.clearance(u,-268.,67.,70.)
            for j in range(6):
                s.box(u,5.34+j*3.55,-268.,67.44,.529,70.4,"ced6d6")
        front(s,"厦门北站",110.,-297.,124.,18.,29.09,180.,pillars=8,sign_h=5.95)
        forecourt(s,110.,-376.,248.,78.,180.,banyan,post)
        precinct(s,(97.,-28.),(477.,562.),banyan,post,
                 links=[[(-104.,280.),(-76.,280.),(-44.,259.),(240.,259.),(269.,280.),(311.,280.)],
                        [(-108.,-319.),(-74.,-347.),(28.,-347.),(55.,-357.)],
                        [(185.,-346.),(271.,-347.),(299.,-328.)]],
                 parking=[(-70.,-370.,64.,64.),(234.,-370.,62.,64.),
                          (-75.,318.,51.,60.),(272.,318.,52.,60.)],
                 forests=[(101.,368.,289.,19.),(-74.,245.,47.,12.),
                          (275.,245.,48.,12.),(103.,-421.,242.,15.)])
    return s


def xiamen_station(banyan,post):
    s=Site("xiamen_station","厦门站与南北站前广场",24.470364,118.111116,
           source=[164551392,365436752,365436753,365436754,365436755,365436756],
           near=2180.,far=15100.)
    with s.at(angle=-40.):
        s.clearance(-6.,5.,506.,110.)
        s.paving(-6.,5.,504.,111.,.047,"918e87",PAVING,11.)
        canopies(s,[(-255.,-58.),(57.,244.)],
                 [(-41.,17.42),(-20.,18.65),(2.,17.91),(31.,17.4),(50.,16.1)],7.92)
        def shed(u,v):
            return 1.82+5.11*(1.-u*u)+1.74*cos(2.*pi*v),.23<abs(u)<.42 and abs(v)<.76
        station_hall(s,-1.,1.,117.,133.,20.2,shed,steps=10,ribs=12,floor_level=10.23)
        front(s,"厦门站",-.5,-77.,119.,35.,19.32,180.,pillars=9,sign_h=4.69)
        front(s,"厦门站",-1.,74.,119.,30.7,19.2,0.,pillars=9,sign_h=4.63)
        forecourt(s,13.,-135.,165.,59.,180.,banyan,post)
        forecourt(s,-8.,133.,172.,68.,0.,banyan,post)
        precinct(s,(-6.,3.),(515.,145.),banyan,post,
                 links=[[(-83.,-118.),(-61.,-115.),(53.,-115.),(74.,-123.)],
                        [(-126.,154.),(-98.,127.),(-66.,110.),(63.,110.),(94.,131.),(111.,155.)]],
                 parking=[(-157.,-102.,98.,44.),(154.,-102.,102.,44.)],
                 forests=[(-22.,-156.,108.,12.),(-14.,143.,112.,9.)])
    return s


def regional_stations(banyan,post):
    return [fuzhou_south(banyan,post),xiamen_station(banyan,post),xiamen_north(banyan,post)]


def precinct(s,centre,span,banyan,post,links,parking,forests):
    """Connect the entrance aprons to the nearest road ends. Fit out only
    the unoccupied margins. Road polygons will be cut from all paving in
    the final overlay, preserving existing elevated and ground-level lanes.
    """
    import shapely as sp
    from civic_streets import local_obstacles
    from civic_geometry import rect
    roads,original=local_obstacles(s.lat,s.lon,715)
    cx,cz=centre
    width,depth=span
    # The rail yard contains roofless tracks and overhead lines. Keep
    # residential infill out of those gaps as well as out of the halls.
    s.clearance(cx,cz,width,depth)
    s.paving(cx,cz,width-.87,depth-.87,.023,"8e918d",PAVING,14.)
    for path in links:
        s.path(path,9.6,.141,"636664",PAVING)
        with s.detail():
            s.path(path,.24,.184,"d3caa7",MARK)

    def clear(x,z,w,d):
        candidate=sp.Polygon([(v[0],v[2]) for v in
                              (s.point((x+u,0.,z+t)) for u,t in rect(w,d))])
        return not roads.intersects(candidate) and not len(original.query(candidate,predicate="intersects"))

    for x,z,w,d in parking:
        s.clearance(x,z,w+2.,d+2.)
        s.paving(x,z,w,d,.091,"7e8585",COURT,9.)
        with s.at(x,0.,z):
            # An open-air short stay area with paired parking rows,
            # a roof over the pedestrian connection and shaded medians.
            rows=max(1,round(d/16.))
            for j in range(rows):
                at=d*((j+.5)/rows-.5)
                s.paving(0.,at,w-.4,5.85,.125,"65686b",PAVING,9.)
                for k in range(round((w-12.)/9.4)):
                    u=-w*.5+7.3+9.4*k
                    with s.detail():
                        for step in [-3.08,0.,3.08]:
                            s.paving(u+step,at+5.6,.122,4.33,.132,"cbc9b6",MARK,5.)
                            s.paving(u+step,at-5.6,.122,4.33,.132,"cbc9b6",MARK,5.)
                    if not (j+k)%3:banyan(s,u,at-5.55,.945,k*13+j)
                    if (j+k)%4==1:continue
                    row=at+(5.5 if (j+k)%2 else -5.5)
                    shade=("6a737c","d6d8d5","4f565c","c3c7be","6d7279","99544b")[(k+3*j)%6]
                    with s.detail():
                        if clear(u+1.54,row,2.6,4.81):
                            h=s.earth(u+1.54,row)
                            s.box(u+1.54,h+.64,row,1.89,.96,4.38,shade)
                            s.box(u+1.54,h+1.22,row-.13,1.72,.71,2.41,"445967",GLASS,roof=shade)
            for k in range(round(w/19.)):
                u=-w*.5+10.+19.*k
                row=d*.5-2.13
                if not clear(u,row,18.9,5.51):continue
                floor=s.earth(u,row)
                s.box(u,floor+3.94,row,18.83,.511,4.47,"92a8ad",CANOPY,
                      roof="a4b3b8",roof_style=ROOF,solid=True,floor=True)
                for sign in (-1.,1.):
                    base=s.earth(u+sign*6.,row)-.78
                    top=floor+3.72
                    if base<top:
                        s.box(u+sign*6.,(base+top)*.5,row,.35,top-base,.35,
                              "b7bbb4",STONE,solid=True)

    for seed,(x,z,w,d) in enumerate(forests):
        s.clearance(x,z,w,d)
        s.paving(x,z,w,d,.067,"6c884b",LAWN,9.)
        n=max(1,round(w/10.4))
        m=max(1,round(d/10.4))
        for i in range(n):
            for j in range(m):
                u=x+w*((i+.46)/n-.5)
                v=z+d*((j+.56)/m-.5)
                size=1.07+.29*cos(1.374*i+3.*j)
                banyan(s,u,v,size,i+11*j+seed*71)
        if w>39.:
            for sign in (-1.,1.):post(s,x+w*.427*sign,z,6.43)
