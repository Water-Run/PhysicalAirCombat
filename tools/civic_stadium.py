# SPDX-License-Identifier: GPL-3.0-or-later
"""Open-bowl public venues. Structural sectors leave the pitch unobstructed."""
from math import cos, sin, pi, tau
from civic_arcade import arcade, centre
from civic_geometry import (
    Site, band, loop, rect, STONE, WALL, LAMP, SCREEN, LAWN, COURT, PAVING, FIELD, TRACK, MARK,
    LANE, PLAIN, CANOPY, GLASS, GRID,
)


def track_ring(radius, height, n=30):
    # Two straights and two semicircles rather than an elliptic running lane.
    v=[]
    for direction in [1,-1]:
        for i in range(n+1):
            t=pi*i/n
            v.append((direction*radius*cos(t),height,direction*(42.195+radius*sin(t))))
    return v


def arena_field(s,athletics):
    # Flat, raised field matching the physical pitch. Surrounding concrete
    # lies below the playing surface. All white lines are paint.
    s.face(band(loop(56.5,97.,64),.201),"557b41",PLAIN,up=True)
    if athletics:
        t=track_ring(46.6,.24)
        s.join(track_ring(36.5,.24),t,"a95339",PLAIN,top=True)
        with s.detail():
            for k in range(9):
                r=36.56+1.22*k
                s.join(track_ring(r,.268),track_ring(r+.1,.268),"f2e5da",PLAIN,top=True)
    for k in range(12):
        z=-52.5+(k+.5)*8.75
        s.face([(x,.295,v+z) for x,v in rect(68.,8.75)],"608b45" if k%2 else "719c4b",PLAIN,up=True)
    def stripe(x,z,w,d):
        s.face([(x+a,.336,z+b) for a,b in rect(w,d)],"e1edd0",PLAIN,up=True)
    stripe(0.,0.,68.,.24)
    for side in (-1,1):
        stripe(side*34.,0.,.24,105.)
        stripe(0.,side*52.5,68.,.24)
        for width,depth in [(40.32,16.5),(18.32,5.5)]:
            stripe(0.,side*(52.5-depth),width,.24)
            for sign in (-1,1):
                stripe(sign*width*.5,side*(52.5-depth*.5),.24,depth)
        with s.detail():
            for x in (-3.66,3.66):
                s.beam((x,.29,side*52.5),(x,2.73,side*52.5),.084,"e9ebde")
            s.beam((-3.66,2.73,side*52.5),(3.66,2.73,side*52.5),.079,"eeefd6")
    s.join(band(loop(9.,9.,32),.334),band(loop(9.21,9.21,32),.334),"e1edd0",PLAIN,top=True)


def stadium(key,title,lat,lon,source,*,egret=False,angle=0.):
    s=Site(key,title,lat,lon,source=source,near=3470.,far=22900.)
    rx,rz=((163.,175.) if egret else (139.,153.))
    lip=33.7 if egret else 30.78
    s.base+=max(s.earth(x,z) for x,z in loop(rx*.717,rz*.781,20))+.392
    with s.at(angle=angle):
        s.clearance(0,0,rx*2.16,rz*2.14)
        if egret:s.paint(loop(rx*1.12,rz*1.108,60),.085,"666b68",COURT,10.)
        support=loop(rx*1.069,rz*1.073,32)
        if egret:
            support=[(x*(1.-.121*sin(tau*j/16.)**2),z*(1.-.121*sin(tau*j/16.)**2))
                     for j,(x,z) in enumerate(support)]
        footing=min(-9.8,min(s.earth(x,z) for x,z in support)-.71) if egret else -9.8
        s.loft(band(support,footing),band(support,.12),
               "a19d89",STONE,roof="586060",solid=True)
        arena_field(s,True)
        def point(theta,radial,altitude):
            contour=1.-.155*sin(theta*2.)**2*radial if egret else 1.
            return ((56.3+(rx-56.3)*radial)*cos(theta)*contour,altitude,
                    (96.9+(rz-96.9)*radial)*sin(theta)*contour)
        for i in range(64):
            a,b=tau*i/64,tau*(i+1)/64
            sector_angle=(a+b)/2.
            def height(t):
                rise=lip*(.8+.20*cos(t)**2)
                # Keep the low south viewing gap toward the inlet.
                if egret and sin(t)>0.:rise*=.24+.76*min(1.,abs(cos(t))/.42)
                return rise
            def seat(t,v):
                return point(t,v*.865,1.64+(height(t)-1.64)*v)
            color=("387ab0" if egret else "508bb6") if (i%4)<2 else ("2b6089" if egret else "3677a9")
            for v0,v1,c in [(0,.34,color),(.34,.405,"cbc6af"),(.405,.715,color),
                            (.715,.763,"bdb9a7"),(.763,.99,color)]:
                s.face([seat(a,v0),seat(a,v1),seat(b,v1),seat(b,v0)],c,GRID,up=True)
            s.face([point(a,.86,0.),point(a,.86,height(a)),point(b,.86,height(b)),point(b,.86,0.)],
                   "869baa",GLASS)
            s.face([point(a,0,.1),point(b,0,.1),seat(b,0.),seat(a,0.)],"bbb9af")
            hull=[seat(a,0.),seat(a,1.),seat(b,1.),seat(b,0.)]
            s.solid([(x,.11,z) for x,_,z in hull],hull)
            with s.detail():
                for j in range(3):
                    t=a+tau/64*j/3.
                    s.beam(point(t,.888,.3),point(t,.893,min(20.,height(t))),.333,"dadbd4",CANOPY)
                for v in [.346,.713,.998]:
                    p,q=seat(a,v),seat(b,v)
                    s.beam(p,q,.327,"d7d4cb" if v<.99 else "bfced1",PLAIN if v<.99 else SCREEN)
                s.beam(seat(a,0.),seat(a,1.),.45,"a6b2bf",WALL)
                s.beam(point(a,.826,.36),point(b,.894,min(18.,height(b))),.33,"d4d6d4",CANOPY)
            # The split shell at Fuzhou reaches up over the two grandstands.
            # Xiamen has an enclosed, asymmetric roof and external twin arches.
            if not egret and abs(cos(sector_angle))<.346:continue
            def roof(t,v,tooth=0.):
                f=abs(cos(t))
                if egret:
                    height=28.+26.*f+11.*max(0.,-sin(t))-7.74*(v-.35)**2+1.38*sin(pi*v)
                    return point(t,.033+v*.982,height)
                # Folded-shell roof. The rib crest rises slightly between
                # two adjacent seams and curves down around the support ring.
                radial=.021+.971*sin(v*pi*.5)
                radial+=.222*(1.-f)*(1.-v)
                peak=36.6+15.73*f**1.72
                y=(peak-10.1)*cos(v*1.481)+10.1+tooth*.496
                x,_,z=point(t+.048*sin(2.*t)*v,radial,y)
                return (x*(1.+.0036*tooth),y,z*(1.+.0048*tooth))
            outside=roof(a,1.)
            r0,r1=roof(a,.0),roof(b,.0)
            s.beam(r0,r1,.501,"99d5e1" if egret else "accafa",SCREEN)
            s.beam(point(a,.864,.15),outside,.701,"b3c3c7",CANOPY,6)
            s.beam(outside,roof(b,1.),.66,"e8e5dd",CANOPY)
            with s.detail():
                for j in range(10):
                    u=j/10.
                    v=(j+1)/10.
                    mid=(a+b)*.5
                    for t,r,w0,w1 in [(a,mid,0.,1.),(mid,b,1.,0.)]:
                        quad=[roof(t,u,w0),roof(t,v,w0),roof(r,v,w1),roof(r,u,w1)]
                        s.face(quad,"eaeeef" if w0==0. else "dce4e7",CANOPY,up=True)
                    s.beam(roof(a,u),roof(a,v),.138,"848e98",PLAIN)
                    if i%2==0:s.beam(roof(mid,u,1.),roof(mid,v,1.),.213,"89b3ed",SCREEN)
                if i%3==0:
                    x,y,z=roof(a,.08)
                    s.box(x,y-1.1,z,2.6,.81,1.44,"b0dbf4",LAMP)
            with s.detail(False):
                for j in range(5):
                    quad=[roof(a,j/5),roof(a,(j+1)/5),roof(b,(j+1)/5),roof(b,j/5)]
                    s.face(quad,"eaedee" if i%2==0 else "d9e0e4",CANOPY,up=True)
            for j in range(5):
                env=[roof(a,j/5),roof(a,(j+1)/5),roof(b,(j+1)/5),roof(b,j/5)]
                s.solid([(x,y-1.73,z) for x,y,z in env],env)
            if i%3==1:
                s.volume(outside[0],outside[1]*.5,outside[2],1.26,outside[1],1.26)
        if egret:
            for direction in (-1.,1.):
                def anchor(t):
                    lift=83.7*max(0.,sin(t))**.88
                    return (direction*(rx*.511+.404*lift),1.3+lift,.811*rz*cos(t))
                for j in range(32):
                    t=j*pi/32
                    p,q=anchor(t),anchor(t+pi/32)
                    s.beam(p,q,2.53,"e2e8e6",CANOPY,6)
                    # The arch inclines outward by 22 degrees in elevation.
                    # Use the same segmented centreline for swept contact.
                    dy,dz=q[1]-p[1],q[2]-p[2]
                    scale=2.25/(dy*dy+dz*dz)**.5
                    def section(r):
                        return [(r[0]+u*2.25,r[1]+v*dz*scale,r[2]-v*dy*scale)
                                for u,v in [(-1,-1),(1,-1),(1,1),(-1,1)]]
                    s.solid(section(p),section(q))
                    if j not in (0,31):
                        s.beam(p,(direction*rx*.84,27.,.711*rz*cos(t)),.183,"acb8bf")
                for end in (-1,1):
                    x,z=direction*rx*.511,end*.811*rz
                    y0=min(s.earth(x,z)-1.2,-.66)
                    s.box(x,(y0+2.8)*.5,z,7.82,2.8-y0,8.91,"c4c6c2",STONE,solid=True)
        return s

def north_venues():
    # All three venues share the surveyed north-south plaza axis.
    s=Site("olympic_halls","福州海峡奥体中心三馆",26.020281,119.279692,
           source=[338329420,338329424,338466128,338466132],near=3010.,far=21400.)
    s.clearance(-1,-483,546.,321.)
    for x,z,angle,rx,rz,h,mode in [
            (-152.,-430.,-40.,45.,116.,22.6,"pool"),
            (150.,-430.,40.,45.,116.,24.6,"tennis"),
            (-2.,-525.,0.,84.,95.,35.9,"arena")]:
        y=s.earth(x,z)
        with s.at(x,y,z,angle):
            nx=48
            arena=mode=="arena"
            tennis=mode=="tennis"
            color="9cb8bd" if not arena else "b0bbc0"
            def side(t,f,m=1.):
                taper=.274 if arena else .507
                k=1.-taper*sin(t)
                return (cos(t)*rx*k*f*m,sin(t)*rz*f*m)
            def at(i,u,f=1.):
                a,b=side(tau*i/nx,f)
                return (a,u,b)
            def roof(i,f):
                a,b=side(tau*i/nx,f)
                if tennis:
                    # The aperture is eccentric toward the wider north end.
                    a+=cos(tau*i/nx)*22.*(1.-f)
                    b+=(-48.+sin(tau*i/nx)*22.)*(1.-f)
                return (a,h*(1.-.122*f*f)-.037*b,b)
            low=[at(i,-5.,.745) for i in range(nx)]
            shoulder=[at(i,h*.319,.797) for i in range(nx)]
            top=[at(i,roof(i,1.)[1]-2.47,.907) for i in range(nx)]
            rim=[roof(i,1.) for i in range(nx)]
            s.join(low,shoulder,"677984" if arena else "637f89",GLASS)
            s.join(shoulder,top,"897f75" if arena else "e5e5df",STONE if arena else 33)
            s.join(top,rim,"ecedec",CANOPY)
            for j in range(nx):
                k=(j+1)%nx
                s.beam(top[j],top[k],.319,"91b6e5",SCREEN)
                with s.detail():
                    # The central bowl has a diagonal lattice. The side
                    # halls have horizontal louvres and a clear entrance.
                    if arena:
                        # Outside the glass, not straight through its chord.
                        # Sample the tapered surface along each diagonal.
                        for direction in (-1.,1.):
                            def tie(f):
                                u=j+direction*2.46*f
                                height=2.+(roof(u,1.)[1]-4.36)*f
                                return at(u,height,.783+.155*f)
                            for m in range(3):
                                s.beam(tie(m/3.),tie((m+1)/3.),.362,"f2efde",CANOPY,5)
                    else:
                        s.beam(low[j],shoulder[j],.373,"cfe2e2",CANOPY)
                        s.beam(shoulder[j],shoulder[k],.317,"ebecec",CANOPY)
                        for row in range(2):
                            q=.147+.112*row
                            a=at(j,h*q,.764+q*.181)
                            b=at(k,h*q,.764+q*.181)
                            s.beam(a,b,.142,"bfc9ce",CANOPY)
            if tennis:
                inner=[roof(i,0.) for i in range(nx)]
                s.join([(a,.48,b) for a,_,b in inner],inner,"7196b7",GLASS,flip=True)
                for j in range(0,nx,2):
                    k=(j+2)%nx
                    s.solid([(inner[j][0],-4.,inner[j][2]),low[j],low[k],(inner[k][0],-4.,inner[k][2])],
                            [inner[j],rim[j],rim[k],inner[k]])
                s.disk(0,1.,-48.,22.2,22.2,"3174a2",PLAIN,32)
                s.face([(a,1.1,b-48.) for a,b in rect(11.,24.)],"325b8c",PLAIN,up=True)
                s.beam((-6.,1.66,-48.),(6.,1.66,-48.),.113,"dfeaf5")
            else:
                for i in range(0,nx,2):
                    third=(i+2)%nx
                    s.solid([(0.,-6.,0.),low[i],low[i+1],low[third]],
                            [roof(i,0.),rim[i],rim[i+1],rim[third]])
            for j in range(nx):
                for v in range(5):
                    q=[roof(j,v*.2),roof(j,(v+1)*.2),roof(j+1,(v+1)*.2),roof(j+1,v*.2)]
                    if v==0 and not tennis:q=q[:3]
                    s.face(q,"e8ecea",CANOPY,up=True)
            with s.detail():
                if arena:
                    for px,pz,w,d in ((0.,-34.,11.,5.),(0.,4.,24.,11.),(-24.,-17.,16.,8.),(24.,-17.,16.,8.)):
                        h1=h-.032*pz-.122*h*((px/rx)**2+(pz/rz)**2)
                        s.box(px,h1+.33,pz,w,.54,d,"88a6b5",GRID)
                else:
                    for v in range(3):
                        off=20.+v*21.
                        for j in range(-2,3):
                            u=j*8.
                            h1=h-.037*off-.122*h*((u/(rx*.75))**2+(off/rz)**2)
                            s.box(u,h1+.277,off,2.27,.49,14.6,"819faf",GRID)
                    if not tennis:
                        for j in range(-3,4):
                            for i in range(5):
                                u=j*8.6
                                off=-13.-i*16.
                                h1=h-.037*off-.122*h*((u/(rx*1.14))**2+(off/rz)**2)
                                s.box(u,h1+.233,off,3.19,.45,12.26,"819faf",GRID)
    return s


def sports_ground(banyan,post):
    s=Site("olympic_park","海峡奥体综合广场与训练场",26.020281,119.279692,
           source=[338466133,338466134,338466136,338466137,338466138,
                   1013691382,1013691396,1013691400,1153245751,1153245741,775660273],
           near=2420.,far=18500.)
    s.clearance(-60,-194,622.,888.)
    s.clearance(282,-113,117.,321.)
    s.clearance(294.,-473.,158.,256.)
    s.clearance(-9.,-649.,287.,72.)
    s.clearance(405.,-349.,171.,86.)
    s.clearance(319,-297,228.,247.)
    s.clearance(53,-401,68.,198.)
    s.clearance(287,-579,267.,159.)
    # Paving and paths have terrain-conforming vertices. Their edge
    # coordinates are separate from the nearby motor road carriageway.
    # Follow the actual road edges. The north forecourt has three
    # curved lobes, the east side follows the diagonal arterial, and
    # the training plots stop before the west drainage canal.
    s.paint([(-340,-490),(-310,-571),(-144,-618),(-66,-646),
             (189,-653),(332,-628),(340,-533),(406,-441),(405,-316),
             (357,-164),(312,-30),(239,196),(165,238),(61,241),(-58,255),
             (-134,233),(-178,190),(-200,206),(-315,207),(-335,127),
             (-331,12),(-356,-145),(-373,-267),(-361,-359)],.02,"627751",LAWN,14.)
    s.paint(loop(177.,195.,68),.08,"6d7478",COURT,10.)
    s.paint(loop(168.,187.,68),.09,"969c9d",COURT,10.)
    s.paint(loop(157.,178.,68),.103,"5c6167",COURT,10.)
    # Training-field access, pedestrian paths and the entrances from
    # the east car park. Lanes follow existing ground relief.
    s.path([(-166.,157.),(-118.,187.),(-64.,199.),(0.,204.),(91.,201.),(144.,187.),(183.,165.)],
           6.8,.12,"9b968b")
    s.path([(-247.,-216.),(-244.,-165.),(-244.,-103.),(-192.,-81.),(-165.,-51.)],
           7.4,.086,"999992")
    s.path([(-328.,76.),(-197.,67.),(-161.,108.)],5.6,.088,"ada593")
    s.path([(-329.,-188.),(-364.,-234.),(-338.,-298.),(-272.,-355.),(-225.,-378.)],
           6.3,.064,"c2b9a2")
    for side in (-1.,1.):
        s.path([(17.*side,-348.),(69.*side,-431.),(145.*side,-484.),(213.*side,-529.),(280.*side,-528.)],
               18.,.117,"989b96")
        s.path([(17.*side,-331.),(49.*side,-383.),(102.*side,-364.),(198.*side,-342.),(229.*side,-318.)],
               9.2,.096,"b6b3a8")
        s.path([(182.*side,-521.),(139.*side,-556.),(83.*side,-593.),(16.*side,-609.)],
               8.1,.111,"baafa4")
        for z in (-94.,-37.,23.,69.,132.):
            s.path([(137.*side,z),(212.*side,z*1.11)],5.1,.085,"a8a69f")
    for k in range(5):
        s.path([(-358.+k*38.,-199.),(-353.+k*38.,-242.),(-354.+k*38.,-288.)],
               3.9,.086,"9b9a94")
    s.paving(-2.,-332.,112.,245.,.118,"8f938f",PAVING,7.)
    s.paving(-2.,-281.,49.,239.,.165,"565b62",PAVING,7.)
    for z in [-252.,-304.,-362.]:
        s.paving(-3.,z,42.,22.,.202,"868c88",COURT,6.)
        for side in [-1.,1.]:
            s.paving(-3.,z+side*11.,42.,1.06,.243,"d1ccbb",PAVING,5.)
            s.paving(-3.+side*21.,z,1.25,22.,.243,"d1ccbb",PAVING,5.)
    centre(s)
    # Side entrances, commercial courtyard and observation steps.
    for x in [-40.,34.]:
        s.box(x,4.75,-253.,28.5,12.44,23.4,"728996",GLASS,roof="708068",solid=True)
        s.box(x,3.94,-359.,28.,10.86,69.55,"839da6",GLASS,roof="728265",solid=True)
    for k in range(6):
        for sign in (-1.,1.):
            z=-391.+k*1.72
            s.box(sign*52.,4.63+k*.283,z,21.8,.483,1.73,"b0b1ad",STONE)
    s.paving(-309.,-238.,96.,87.,.094,"b3ada1",COURT,7.2)
    for j in range(5):
        s.paving(-347.+16.*j,-242.,6.9,61.,.157,"495c44",LAWN,5.)
        for k in range(4):
            banyan(s,-347.+16.*j,-269.+15.*k,.648+.25*(k%2),j+2*k)
    arcade(s,[(-257.,-302.),(-156.,-286.),(-69.,-279.),(-28.,-278.),
              (21.,-278.),(100.,-282.),(219.,-291.),(331.,-312.),(476.,-356.)],28.)
    arcade(s,[(-269.,-189.),(-131.,-218.),(-53.,-227.),(-28.,-227.),
              (21.,-227.),(99.,-223.),(151.,-216.),(259.,-177.),(367.,-141.)],26.)
    for side in [-1.,1.]:
        with s.at(149.*side,0.,-431.,side*40.):
            s.paint(loop(75.,137.,42),.064,"a2a398",PAVING,9.)
        for j in range(12):banyan(s,side*(79.+j*13.),-317.+6.*cos(.33*j),.65+(j%4)*.11,j*13)
    s.paint([(x-2.,z-524.) for x,z in loop(153.,143.,58)],.075,"bcb9b3",PAVING,10.)
    s.paint([(x-2.,z-524.) for x,z in loop(133.,128.,58)],.079,"929a9a",PAVING,10.)
    s.paint([(x-2.,z-524.) for x,z in loop(107.,116.,58)],.08,"636b6d",PAVING,10.)
    for k in range(16):
        a=(k+.5)*tau/16.
        b=(k+1.41)*tau/16.
        colour="4a6745" if k%3!=0 else "a2b6b7"
        s.paint([(-2.+rx*cos(angle),-524.+rz*sin(angle))
                for angle,rx,rz in [(a,94.,101.),(a,129.,123.),(b,129.,123.),(b,94.,101.)]],.095,colour,LAWN,9.)
        s.path([(-2.+89.*cos(a),-524.+94.*sin(a)),(-2.+133.*cos(a),-524.+130.*sin(a))],
               2.75,.106,"c4c1bc")
    for i in range(2):
        s.paint([(x-2.,z-513.) for x,z in loop(98.-6.*i,105.-6.*i,42)],.084+i*.003,
                "b7b8b5" if not i else "757d76",PAVING,11.)
    s.path([(-43.,-595.),(-9.,-613.),(48.,-611.),(107.,-571.)],4.46,.095,"b3a390")
    for j in range(23):
        x=-315.+j*28.14
        z=-676.+.00114*x*x
        for dz in (0.,-12.51):
            banyan(s,x,z+dz,1.174+.339*sin(j+dz),j*9+int(dz))
    for direction in (-1.,1.):
        for j in range(12):
            x=direction*(151.+j*8.37)
            z=-633.+8.42*j
            banyan(s,x,z,1.09+.3*cos(j*.773),int(direction)*j+111)
    s.path([(-239.,-556.),(-118.,-634.),(-37.,-667.),(77.,-649.),(159.,-605.),(233.,-571.)],
           5.86,.088,"a7aba1")
    s.path([(131.,-632.),(144.,-597.),(178.,-568.),(215.,-530.)],4.16,.092,"abab9e")
    def pitch(x,z,w,d,tennis):
        s.paving(x,z,w+4.,d+5.,.119,"38846a" if tennis else "637a43",LAWN,5.)
        s.paving(x,z,w,d,.156,"297caa" if tennis else "50823d",FIELD,5.)
        with s.detail():
            for xx in [-w*.5,w*.5]:s.paving(x+xx,z,.177,d,.278,"e7e6df",MARK,4.)
            for zz in [-d*.5,0.,d*.5]:s.paving(x,z+zz,w,.182,.268,"f0ede9",MARK,4.)
            if tennis:
                s.beam((x-w*.5,s.earth(x-w*.5,z)+1.04,z),(x+w*.5,s.earth(x+w*.5,z)+1.04,z),.158,"e4edef")
            else:
                for k in [-1.,1.]:
                    s.paving(x,z+k*(d*.5-15.),w*.57,.178,.282,"e2ede0",MARK)
                    for i in [-1.,1.]:s.paving(x+i*w*.285,z+k*(d*.5-7.5),.184,15.,.282,"e2ede0",MARK)
    pitch(-246.,-23.,68.,105.,False)
    # The western auxiliary field is shorter than the competition
    # oval. Stop before the surveyed service road at its north end.
    with s.at(-274.,0.,152.):
        for k in range(18):
            radius=47.2-k*.61
            s.paint([(x*.96,z*.753) for x,y,z in track_ring(radius,0.,12)],.081+k*.001,
                    "c0bbb0" if k%2==0 and k<16 else "a65842",TRACK,8.)
        s.paint([(x*.96,z*.753) for x,y,z in track_ring(36.46,0.,12)],.107,"54824c",LAWN,8.)
    pitch(-274.,152.,65.,88.,False)
    for j in range(4):
        pitch(-219.+22.4*j,-131.,15.2,30.4,True)
        pitch(198.+29.*j,-571.,15.2,30.4,True)
        pitch(212.+29.*j,-616.,15.,31.,True)
        pitch(205.+26.4*j,54.,18.,16.5,True)
        pitch(205.+26.4*j,77.,18.,16.5,True)
    for idx,(x,z,w,d) in enumerate([(228.,-73.,143.,128.),(209.,148.,91.,105.),(-301.,-426.,85.,189.)]):
        s.paving(x,z,w,d,.072,"555c5e",LANE,8.)
        for k in range(int(w/22.)):
            a=x-w*.5+k*22.+7.7
            s.paving(a,z,3.58,d,.159,"5f7140",LAWN,8.)
            for j in range(int(d/17.)):
                b=z-d*.5+j*17.+9.8
                banyan(s,a,b,.55+.1*((k+j)%3),37*k+j)
                if j%3==1:post(s,a+1.84,b,5.8,0)
            with s.detail():
                for j in range(int(d/7.)):
                    if (j+3*k)%5 in (0,3):continue
                    zz=z-d*.5+7.*j+4.
                    y=s.earth(a+4.,zz)
                    col=["dededb","9da4ae","696965","384046","c8c9c9"][(j*k+idx*2)%5]
                    s.box(a+4.,y+.74,zz,4.19,1.03,1.74,col,PLAIN)
                    s.box(a+3.66,y+1.43,zz,2.12,.53,1.48,"6a777e",PLAIN,roof=col)
    for j in range(23):
        a=-341.+27.2*j
        for k in range(2):
            if abs(a)<49.:continue
            banyan(s,a,209.+k*12.5,.77+.14*(j%3),j*7+k)
    # Broadleaf belts separate the service courts from the highway
    # and the northern concourse. Leave the centre clear for the plaza.
    for j in range(28):
        for x in (-365.,-349.,335.,317.):
            z=-628.+j*25.9
            if x>0. and -405.<z and z<-115.:continue
            if x<0. and -310.<z and z<-170.:continue
            banyan(s,x+sin(z)*4.,z,1.22+.46*sin(x+.3*j),3*j)
    for j in range(41):
        x=-365.+14.35*j
        if abs(x)<80.:continue
        z=-289.-.0005*x*x
        banyan(s,x,z+36.,.77+.08*(j%3),j)
    for side in [-1.,1.]:
        for j in range(16):
            angle=tau*j/32-pi*.5
            x,z=side*cos(angle)*166.,sin(angle)*178.
            if abs(x)>24.:
                post(s,x,z,6.3,90.)
                banyan(s,x+side*6.,z,.874+abs(.386*sin(j*3.)),j*13)
        for j in range(8):
            post(s,side*25.,-191.-23.*j,7.2)
    return s
