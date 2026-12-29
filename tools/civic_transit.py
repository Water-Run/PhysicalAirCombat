# SPDX-License-Identifier: GPL-3.0-or-later
"""Public rail and terminal buildings in a runway or station-local frame."""

from civic_geometry import (
    Site, PLAIN, OFFICE, ROOF, WINDOW, SCREEN, GLASS, STONE, PAVING, CANOPY, LOUVRE, MARK, LANE,
    COURT, LAWN, GRID,
)


def platform_roof(s,x,z,w,d,level,rise,span):
    """Broad shallow vaults supported along the covered platform centre."""
    with s.at(x,0.,z):
        def elevation(q):
            return level+rise*(1.-q*q)
        for i in range(4):
            a,b=i*.5-1.,i*.5-.5
            top=[(-w*.5,elevation(a),a*d*.5),(w*.5,elevation(a),a*d*.5),
                 (w*.5,elevation(b),b*d*.5),(-w*.5,elevation(b),b*d*.5)]
            base=[(x1,y1-.84,z1) for x1,y1,z1 in top]
            s.loft(base,top,"a6b0ba",PLAIN,roof="d9e1e0",roof_style=ROOF,solid=True)
            s.face(base,"8c9092")
        for direction in (-1.,1.):
            s.box(0,level-.24,d*.5*direction,w,.85,.43,"c3d0d1",CANOPY)
            s.box(0,level-.75,d*.5*direction,w,.146,.146,"ffe6b4",SCREEN)
        pairs=max(1,round(w/span))
        for i in range(pairs):
            x1=-w*.5+(i+.5)*w/pairs
            bed=s.earth(x1,0.)
            top=level+rise-1.25
            if top>bed:
                s.box(x1,(bed+top)*.5-1.1,0.,.75,top-bed+2.14,1.21,"aeb3b5",CANOPY,solid=True)
            with s.detail():
                for side in (-1.,1.):
                    s.beam((x1,top*.67,.0),(x1,level-.61,d*side*.408),.47,"cdd2cc",CANOPY)
                    s.beam((x1,top,.0),(x1,level-.36,d*side*.53),.21,"b6b9b6",CANOPY)
                s.box(x1,level+rise+.12,.0,1.64,.32,d*.241,"8ca8be",GRID)


def station_sign(s,title,x,y,z,h,angle):
    with s.at(x,y,z,angle):
        w=h*len(title)*1.8
        s.sign("　".join(title),0.,0.,.0,h)
        with s.detail():
            s.beam((-w*.5,-.46*h,-.29),(w*.5,-.46*h,-.29),.132,"6f7377")
            for k in range(len(title)):
                u=(k-.5*(len(title)-1))*h*1.84
                s.beam((u,.36*h,-.42),(u,-.64*h,-.35),.145,"635a50")
                s.beam((u,.21*h,-.42),(u,-.68*h,-h*.612),.109,"777469")


def station_bridge(s,centre,extent,depth,y,h,roof="c7ced8"):
    """Passenger concourse. Leave the undercroft open over live tracks."""
    x,z=centre
    s.box(x,y+h*.5,z,extent,h,depth,"809cad",GLASS,roof=roof,roof_style=ROOF,solid=True,floor=True)
    for side in (-1.,1.):
        s.box(x+side*extent*.5,y+.27,z,.43,.65,depth,"a6aaa5")
        s.box(x+side*extent*.5,y+h-.41,z,.42,.59,depth,"bfd5e1",SCREEN)
        with s.detail():
            for j in range(8):
                zz=z+depth*((j+.5)/8.-.5)
                s.box(x+side*extent*.5,y+h*.5,zz,.68,h,1.02,"d5dbd7",CANOPY)
    for j in range(5):
        s.box(x+(j-2)*extent*.172,y+h+.17,z,3.23,.37,depth*.912,"8ea8b3",GRID)


def fuzhou_station(banyan,post):
    s=Site("fuzhou_station","福州火车站",26.1168654,119.3156242,
           source=[181661331,181661330,1040495274],near=2970.,far=22500.)
    with s.at(angle=24.22):
        # Covered tracks run across the X axis. Centre lines are taken
        # from RR02 platform rows projected into this station's frame.
        s.clearance(0,0,500.,160.)
        s.clearance(-42.,-128.,216.,97.)
        s.clearance(-42.,152.,272.,126.)
        s.clearance(-147.,191.,45.,101.)
        for i,zc in enumerate([-63.2,-40.2,-13.5,7.4,29.4,50.9,75.4]):
            level=10.45+.0247*zc
            for left,right in [(-248.,-109.),(35.,248.)]:
                platform_roof(s,(left+right)*.5,zc,right-left,21.85,level,2.35,29.)
        station_bridge(s,(-37.,0.),145.,183.,11.65,14.63)
        # The iron-coloured south station has ten folded canopy panels
        # in two rows. The north facade has a taller, triple entrance.
        s.box(-32.,8.87,117.,145.8,27.5,53.2,"aca99d",GLASS,roof="b7c2c7",solid=True)
        for i in range(5):
            for j in range(2):
                x,z=-32.+(i-2)*29.61,102.4+j*27.7
                rim=[(x-14.8,22.83,z-13.81),(x+14.8,22.83,z-13.81),
                     (x+14.8,22.83,z+13.81),(x-14.8,22.83,z+13.81)]
                point=(x,26.8,z)
                for k in range(4):
                    s.face([rim[k],point,rim[(k+1)%4]],"a4bed2" if k%2 else "d1dbdb",CANOPY,up=True)
                    with s.detail():s.beam(rim[k],point,.252,"e4ece7")
                s.solid([(a,22.35,b) for a,_,b in rim],
                        [(x+(a-x)*.011,26.8,z+(b-z)*.011) for a,_,b in rim])
        s.box(-32.,14.1,146.,149.,1.56,7.6,"dadacf",CANOPY,solid=True,floor=True)
        s.box(-32.,13.3,149.85,146.,.33,.19,"f7cc83",SCREEN)
        for i in range(9):
            s.box(-102.+17.52*i,11.34,144.46,1.31,22.59,1.71,"d7d8cf",PLAIN)
        station_sign(s,"福州站",-32.,26.36,144.82,5.68,0.)
        with s.at(-41.,0.,-108.5,180.):
            # North station. Elevation of the apron differs by about
            # six metres from the front of the older southern entrance.
            y=s.earth(0.,28.)
            s.box(0.,y+10.6,0.,193.9,28.,49.,"b3b1ab",WINDOW,roof="8a9398",solid=True)
            s.box(0.,y+11.8,24.72,104.,26.,4.72,"617783",GLASS,solid=True)
            for j in range(4):
                x=(j-1.5)*33.
                s.box(x,y+11.3,27.57,3.2,27.,3.57,"cecfc5",STONE,solid=True)
                with s.detail():
                    for sign in (-1.,1.):
                        s.beam((x,y+18.6,28.45),(x+7.6*sign,y+24.98,28.45),1.34,"d3d6cf",STONE)
            s.box(0.,y+25.3,0.,197.2,1.5,62.6,"c6d2d4",ROOF,solid=True,floor=True)
            s.box(0.,y+22.9,28.,117.,.49,.68,"f3deac",SCREEN)
            for j in range(12):
                x=(j-5.5)*14.85
                s.beam((x,y+27.23,-21.),(x,y+27.23,24.),1.021,"97aaad",CANOPY)
            s.box(0.,y+27.7,0.,107.,3.1,44.,"c7d4d9",ROOF,solid=True)
            station_sign(s,"福州站",0.,y+32.24,23.,6.81,0.)
        # Station forecourts use service surfaces. Keep the underground
        # parking aisles below grade; only their surface access is shown.
        s.sources.extend([606325072,1040511197,1040511200,1040511217,
                          1304311198,1304323601,1304323610,1305837217,
                          1530482477,1530482478])
        s.paving(-43.,189.,246.,84.,.027,"a5a796",PAVING,12.)
        s.paving(-165.,158.,62.,46.,.072,"626b6b",LANE,7.)
        s.paving(74.,101.,56.,23.,.079,"626b65",PAVING,7.)
        s.paving(-148.,-178.,58.,42.,.153,"4a4e50",PAVING,6.)
        s.paving(189.,-117.,148.,37.,.115,"555d61",LANE,8.)
        s.clearance(-150.,-181.,73.,51.)
        s.clearance(191.,-118.,154.,37.)
        s.clearance(-171.,163.,52.,47.)
        s.clearance(78.,98.,53.,24.)
        for k in range(10):
            zz=-196.2+k*3.46
            s.paving(-149.,zz,51.4,.176,.207,"efe7ce",MARK,6.)
            if k%2:continue
            with s.detail():
                for j in (0,1):
                    x=-163.+19.6*j
                    y=s.earth(x,zz+1.5)
                    col="799994" if k%4 else "b8c4ca"
                    s.box(x,y+1.64,zz+1.5,10.34,2.59,2.485,col,GLASS)
                    s.box(x,y+3.02,zz+1.5,10.37,.23,2.49,"ced0c8",ROOF)
        s.path([(-346.,-327.),(-240.,-283.),(-221.,-272.),(-208.,-251.),
                (-203.,-232.),(-203.,-160.),(-176.,-161.)],5.83,.129,"60625f")
        s.path([(-187.,-141.),(24.,-137.),(37.,-139.),(42.,-148.),(41.,-166.),
                (36.,-175.),(26.,-180.),(15.,-182.),(9.,-187.),(8.,-193.),
                (13.,-202.),(26.,-204.),(37.,-213.)],6.76,.182,"686b6e")
        s.path([(109.,-191.),(138.,-179.),(175.,-158.),(207.,-148.),
                (271.,-134.),(287.,-127.),(308.,-76.),(317.,-64.),(335.,-57.)],
               6.23,.097,"646967")
        s.path([(120.,-124.),(254.,-122.),(260.,-114.),(260.,-102.),
                (255.,-99.),(213.,-100.),(210.,-122.)],5.38,.117,"484d4d")
        s.path([(-438.,-116.),(-350.,-125.),(-317.,-127.),(-252.,-127.),
                (-242.,-130.),(-181.,-158.),(-173.,-161.)],5.9,.153,"676864")
        s.path([(-230.5,156.5),(-328.8,221.7)],5.2,.105,"596060")
        s.path([(-174.45,142.87),(-151.,164.),(-136.,176.),(-112.,188.)],6.79,.123,"646b67")
        s.path([(68.05,89.59),(50.,97.),(49.,125.),(48.,153.),
                (51.,171.),(72.,192.),(85.,211.)],6.34,.123,"686b65")
        for u in range(8):
            s.paving(-32.,155.+u*8.,125.,7.76,.11,"c4b6a3" if u%2 else "bac0bb",COURT)
        s.paving(-40.,-184.,202.,73.,.103,"adae9a",PAVING)
        s.paving(-42.,194.,224.,33.,.08,"535a5e",LANE)
        # Retain the mapped road, including its grade and contact surface.
        # The station is open underneath the covered loading edge.
        s.clearance(-38.,-191.,204.,116.)
        s.clearance(11.,-242.,126.,47.)
        s.clearance(18.,188.,179.,67.)
        for side in [-1,1]:
            s.paving(-39.+side*60.,-201.,47.,23.,.175,"6a834a",LAWN,7.)
            s.paving(-32.+side*74.,176.,34.,19.,.174,"64803e",LAWN,8.)
        for i in range(5):
            x=-32.+(i-2)*29.62
            for a in [-1.,1.]:
                s.beam((x,26.8,130.1),(x+14.74*a,22.82,143.74),.384,"8596a3",CANOPY)
        for i in range(7):
            x=-33.+(i-3)*23.87
            s.box(x,7.3,144.61,9.8,5.52,.7,"334953",GLASS)
            s.box(x,10.28,145.,10.91,.729,.849,"a5cdd3",SCREEN)
        for i in range(5):
            z=-129.-i*1.35
            s.box(-41.,s.earth(-41.,z)+.37,z,116.,.66,1.49,"c2bcb1",STONE)
        # The existing metro is below street level. Forecourt buildings,
        # podium and trees are distinct from the through-track canopy.
        s.clearance(-158.,120.,118.,78.)
        for i,(x,z,h,w,d) in enumerate([(-143.,113.,67.,27.,19.1),
                (-177.,113.,36.,20.,20.),(67.4,138.,69.,28.7,26.3)]):
            bed=s.earth(x,z)
            s.box(x,bed+h*.5-1.,z,w,h+2.,d,"aca692" if i==0 else "85a6b3",WINDOW if i==0 else OFFICE,
                  roof="9da4a3",roof_style=ROOF,solid=True)
            s.box(x,bed+h+.91,z,w*.55,1.77,d*.6,"a4acac",LOUVRE)
            s.box(x,bed+5.,z,w+8.2,11.,d+12.5,"637d8a",GLASS,solid=True)
        s.paving(69.,160.,47.,48.,.117,"b5b4a3",PAVING)
        for j in range(11):
            x=-108.+14.*j
            for z in (-193.,-206.,176.,208.):
                if -49.<x<-21.:continue
                banyan(s,x,z,.72+.143*(j%3),j*11+int(z))
                if j%2==0:post(s,x+5.,z+4.1,6.13)
        return s
