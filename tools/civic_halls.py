# SPDX-License-Identifier: GPL-3.0-or-later
"""Domes, reading rooms, exhibition halls and public arcades.

Exterior articulation and structural sections are illustrative. Open
colonnades, projecting roofs and occupied wings remain separate solids.
"""
from math import ceil,cos,pi,sin,sqrt
from civic_geometry import (
    BEACON,BRICK,CANOPY,GLASS,GRID,LAMP,LAWN,LOUVRE,OFFICE,PAVING,
    PLAIN,ROOF,SCREEN,STONE,TILE,WALL,WINDOW,band,loop,rect,
)
from civic_towers import CURTAIN,FRAME,pier,trim


def base(s,w,d):
    return min(-2.,min(s.earth(x,z) for x,z in rect(w,d))-.59)


def oval(s,r):
    w,d,h=r["w"],r["d"],r["height"]
    dome=r["form"]=="dome"
    s.clearance(0.,0.,w+.35,d+.35)
    bottom=base(s,w*.8,d*.8)
    low=23.1 if dome else h*.45
    shell="c9cdcb" if dome else "91a2ac"
    n=44 if dome else 28
    def contour(y,q,lift=0.):
        return [(x,y+lift*(x/w+.16),z)for x,z in loop(w*q*.5,d*q*.5,n)]
    # Vertical perimeter glazing is recessed below a flared entrance lip.
    s.loft(contour(bottom,.83),contour(low*.91,.91),"6891a0",GLASS,solid=True)
    s.loft(contour(low*.818,.905),contour(low*.94,1.),"848c92",LOUVRE,solid=True)
    s.loft(contour(low*.93,1.),contour(low,1.),"aeb7b8",CANOPY,solid=True)
    a=contour(low,1.)
    for k in range(7):
        t=(k+1)*pi/14.7
        b=contour(low+(h-low)*sin(t),cos(t),.75*cos(t))
        # Draw the same ruled roof panels as used to evaluate contacts.
        s.loft(a,b,shell,ROOF,solid=True,cap=k==6)
        for j in range(0,n,2):
            s.beam(a[j],b[j],.245,"a9b4b8",FRAME)
        if k in (0,2,5):
            s.join(b,[(x,y+.31,z)for x,y,z in b],"85a0a4",FRAME)
        a=b
    # Ground bays and the shaded underside of the continuous public rim.
    for j in range(n):
        t=2.*pi*j/n
        x=cos(t)*w*.472
        z=sin(t)*d*.472
        y=s.earth(x,z)
        if y>low-1.8:continue
        s.box(x,(y+low-.72)*.5,z,.87,low-y-.11,.87,"a1acad",STONE,solid=True)
        with s.detail():
            p=(x,low*.37,z)
            s.beam(p,(x*.971,low*.827,z*.971),.28,"93a2a7",FRAME)
            s.box(x,low*.766,z,1.13,.481,1.17,"efddab",LAMP)
    s.paving(0.,0.,w+1.2,d+1.2,.154,"939b99",PAVING,14.)


def vault(s,r):
    w,d,h=r["w"],r["d"],r["height"]
    hall=r["form"]=="wave"
    s.clearance(0.,0.,w,d)
    bottom=base(s,w*.89,d*.89)
    s.box(0.,(h*.69+bottom)*.5,0.,w*.934,h*.69-bottom,d*.89,
          "86a4ad",GLASS,roof="a0a7a4",roof_style=ROOF,solid=True)
    steps=32 if hall else 18
    def curve(x,z):
        lift=(1.-z*z)*(.128+.047*cos(x*4.*pi))
        return (x*w*.5,h*(.802+lift+.071*cos(pi*x*3.)),z*d*.5)
    for i in range(steps):
        a,b=2.*i/steps-1.,2.*(i+1)/steps-1.
        for j in range(7):
            q,k=j/3.5-1.,(j+1)/3.5-1.
            roof=[curve(a,q),curve(a,k),curve(b,k),curve(b,q)]
            s.loft([(x,y-.916,z)for x,y,z in roof],roof,"7b929b",CANOPY,
                   roof="c0cbd3" if i%5 else "93b2bf",roof_style=ROOF,solid=True)
            if i%2==0:
                with s.detail():
                    s.beam(roof[0],roof[1],.133,"cdf0f0",FRAME)
        for side in (-1.,1.):
            x=.5*(a+b)
            s.box(x*w*.47,h*.67,side*d*.447,w*.951/steps,h*.20,.516,
                  "72959c",LOUVRE,solid=True)
            s.box(x*w*.465,h*.342,side*d*.457,.563,h*.698,.543,"ced8d9",FRAME,solid=True)
    for side in (-1.,1.):
        s.box(0.,h*.312,side*d*.466,w*.814,.78,d*.084,"bbc4c6",CANOPY,solid=True,floor=True)
    s.paving(0.,0.,w,d,.175,"9b9e98",PAVING,18.)


def centre(s,r):
    """A broad, shallow wing roof spans separate volumes and an open plaza."""
    from civic_streets import clip_streets
    w,d=r["w"],r["d"]
    # A coarse elevation cell underneath the portico is an isolated
    # low spot. Reference the surveyed apron corners, and run all piers
    # and side walls down to the lowest sample below their own footprint.
    floors=sorted(s.earth(x,z) for x in (-205.,-138.,135.,210.)for z in (-60.,51.))
    s.base=round(s.base+floors[len(floors)//2],3)
    bottom=base(s,w,d)
    bottom=min(bottom,min(s.earth(x,z) for x in (-160.,-63.,-39.,0.,41.,69.,164.)for z in (-57.,0.,57.))-1.1)
    s.clearance(0.,0.,w,d)
    s.paving(0.,0.,w+3.,d+3.,.111,"adb2ad",PAVING,17.)
    for q in (-1.,1.):
        with s.at(q*146.,0.,4.):
            s.box(0.,(bottom+26.9)*.5,0.,158.,26.9-bottom,106.,"7699a5",GLASS,roof="7b8c90",roof_style=ROOF,solid=True)
            for j in range(8):
                x=(j-3.5)*20.2
                s.box(x,(bottom+29.65)*.5,-54.7,1.61,29.65-bottom,4.4,"c7cbbe",STONE,solid=True)
                s.box(x,22.,-56.2,4.,1.,3.1,"d5e9df",SCREEN)
            for y in (8.,15.,22.,27.):
                s.box(0.,y,-53.3,158.,.64,2.93,"b2cac7",FRAME)
            s.box(0.,7.,-58.6,132.,1.21,14.1,"91a4aa",CANOPY,solid=True,floor=True)
        for z in (-57.,57.):
            for j in range(7):
                x=q*(70.+j*27.4)
                s.box(x,(bottom+29.55)*.5,z,1.77,29.55-bottom,2.1,"dedecf",STONE,solid=True)
        s.paving(q*154.,-70.,116.,9.,.231,"7e925d",LAWN,13.)
    # Broad civic walkway and sheltered stairs extend south from the
    # portico. Two rows of lamps and planted strips border the centre.
    for side in (-1.,1.):
        s.paving(side*41.,-99.,59.,101.,.12,"b8b1a1",PAVING,11.)
        s.paving(side*81.,-106.,16.,56.,.13,"62845a",LAWN,12.)
        s.paving(side*103.,-100.,25.,46.,.13,"96a28b",PAVING,13.)
        for k in range(7):
            x,z=side*65.,-78.-k*11.
            ground=s.earth(x,z)
            s.tube(x,ground-.55,z,.134,6.81,"58636b",PLAIN,6)
            s.box(x,ground+6.29,z,.43,.31,.65,"f9df98",LAMP)
    # The coloured volumes are separate from the roof and leave a
    # clear corridor from the entrance to the transverse public axis.
    # The six light towers flank the pedestrian deck. Their own glass
    # pedestals use separately mapped positions and local heights.
    s.paving(0.,-207.,143.,206.,.17,"b8b4a8",PAVING,12.)
    for side in (-1.,1.):
        s.paving(side*92.,-209.,38.,205.,.137,"688851",LAWN,11.)
        s.paving(side*83.,-214.,16.,202.,.188,"9c9b94",PAVING,12.)
        # One outer return connects all cross-aisles to both entrances.
        route=[(side*91.,-112.)]
        for k,span in enumerate((138.,179.,208.,227.,239.)):
            z=-137.-k*42.
            route.append((side*span,z))
            s.paving(side*(span+87.)*.5,z,span-86.,5.19,.196,"aaa493",PAVING,11.)
        route.extend([(side*207.,-325.),(side*131.,-316.),(side*88.,-316.)])
        s.path(route,5.6,.205,"b4aa94")
        for x in (19.,41.,65.):
            s.paving(x*side,-214.,1.14,184.,.218,"8b867e",PAVING,12.)
        for k in range(7):
            z=-153.-k*24.
            x=side*72.
            earth=s.earth(x,z)
            base_y=min(s.earth(x,z+offset) for offset in (-5.13,0.,5.13))-.33
            s.box(x,(base_y+earth+.636)*.5,z,1.31,earth+.636-base_y,10.23,"85887f",STONE,solid=True)
            with s.detail():s.box(x,earth+.677,z,1.39,.142,10.45,"ccbd97",STONE)
    for k in range(9):
        z=-135.-k*20.5
        s.paving(0.,z,140.,.817,.214,"878884",PAVING,12.)
    s.paving(0.,-316.,186.,5.2,.195,"9f9283",PAVING,11.)
    clip_streets(s,397.)
    s.tube(-37.,bottom,8.,21.2,69.8-bottom,"e09637",PLAIN,20,21.,solid=True)
    for y in (14.,29.,48.,65.):
        s.tube(-37.,y,8.,21.36,1.5,"ab722f",LOUVRE,20)
    s.box(38.,(bottom+69.6)*.5,8.,39.5,69.6-bottom,41.4,"bb4a39",BRICK,roof="c0694f",roof_style=ROOF,solid=True)
    for y in (49.,57.,65.):
        s.box(38.,y,-12.83,34.,2.91,.52,"8f7772",LOUVRE)
    def arc(t,v):
        return (w*t*.5,34.+5.1*cos(t*pi*2.2)+6.4*abs(t)**4+2.*v*v,d*.5*v)
    for j in range(32):
        a,b=j/16.-1.,(j+1)/16.-1.
        # Junctions with the two central cores share their roof datum.
        for k in range(8):
            v,u=k*.25-1.,(k+1)*.25-1.
            roof=[arc(a,v),arc(b,v),arc(b,u),arc(a,u)]
            pts=[(x,y-2.4,z)for x,y,z in roof]
            s.loft(pts,roof,"94b9c3",CANOPY,roof="548fa5" if j%3 else "679ead",roof_style=GRID,solid=True)
            s.face(pts,"b1bfbe",CANOPY)
            if k in (0,7):
                edge=roof[:2] if not k else roof[2:]
                s.beam(*edge,.493,"acc8cb",FRAME)
                with s.detail():
                    s.beam(*pts[:2],.16,"bbe7dd",LAMP)


def exhibition(s,r):
    """U-shaped Shenzhen exhibition halls and the east–west gallery.

    The 60 m roof apex is published by the venue. Bay spacing, sections
    and glass framing are fitted to its ground plan. The cut-out in the
    north elevation leaves a public forecourt in front of the atrium.
    """
    from civic_streets import clip_streets
    w,d,h=r["w"],r["d"],r["height"]
    bottom=base(s,w,d)
    # Leave the two mapped water cells on the forecourt unobstructed.
    import shapely as sp
    # Keep estimated residences off the forecourt. Surveyed structures
    # survive outside the nine separately occupied exhibition bays.
    s.sources.append("w780197214")
    s.open_ground=[sp.Polygon([(a,b) for a,_,b in
                    [s.point((x,0.,z+12.)) for x,z in rect(596.,377.)]])]
    s.paving(0.,-39.5,w,199.,.126,"aba79e",PAVING,14.)
    s.paving(-2.,133.,35.,143.,.127,"a09e93",PAVING,12.)
    s.paving(0.,173.,534.,51.,.127,"a09e93",PAVING,13.)
    for side in (-1.,1.):s.paving(side*168.,107.,209.,84.,.126,"aba79e",PAVING,14.)
    def room(x,z,width,depth,y,rise):
        with s.at(x,0.,z):
            s.clearance(0.,0.,width,depth)
            s.box(0.,(y+bottom)*.5,0.,width-.83,y-bottom,depth-.81,
                  "6d96a3",GLASS,roof="97a8ae",roof_style=ROOF,solid=True)
            # Four bowed roof strips per 120 m-wide pavilion with
            # continuous ridge lights. Each ruled span also bears loads.
            strips=max(1,round(width/31.))
            spacing=width/strips
            for i in range(strips):
                for k in range(4):
                    a,b=k*.5-1.,k*.5-.5
                    def point(t,side):
                        return ((i+.5+.5*t)*spacing-width*.5,
                                y+.38+rise*(1.-t*t),depth*.5*side)
                    roof=[point(a,-1.),point(b,-1.),point(b,1.),point(a,1.)]
                    s.loft([(u,y-.36,v)for u,_,v in roof],roof,
                           "87989e",LOUVRE,roof="90b4bc" if k==1 else "ccd2ce",
                           roof_style=ROOF,solid=True)
                with s.detail():
                    for side in (-1.,1.):
                        u=spacing*(i+.5)-width*.5
                        s.box(u,y*.513,side*depth*.498,1.96,y*1.079,1.93,"d2d6d3",STONE)
                        for j in range(1,4):
                            s.box(u,j*6.,side*depth*.499,spacing,.518,1.23,"aac1c4",FRAME)
    # Service gallery 480 m long, with nine adjoining exhibition halls.
    room(0.,-80.1,240.,106.,26.3,5.05)
    for side in (-1.,1.):
        room(side*207.,-80.1,118.,106.,26.3,5.05)
        room(side*207.,83.,118.,117.,26.3,5.05)
        room(93.5 if side>0. else -91.,83.,64.,117.,26.3,5.05)
        # Each access road ends at z=130 m. Stop the return wall
        # behind it and fit a dark recessed loading gate to that opening.
        x=135. if side>0. else -133.
        room(x,77.7,19.,101.4,21.7,2.8)
        s.box(x,5.75,128.45,13.9,12.34,.34,"354349",LOUVRE,solid=True)
        s.box(x,12.05,129.,17.44,.739,4.91,"8d9fa2",CANOPY,solid=True,floor=True)
        for j,centre in enumerate((63.,101.,168.,218.)):
            s.paving(side*centre,169.,29.,12.,.202,"678567",LAWN,7.)
            with s.detail():
                for k in (-1.,1.):
                    u=side*centre+k*7.2
                    floor=s.earth(u,154.)
                    s.tube(u,floor-.42,154.,.172,6.8,"6c757b",PLAIN,6)
                    s.box(u,floor+6.29,154.,.757,.31,.68,"e4d3a2",LAMP)
        room(side*134.,-70.5,28.,87.,22.,2.44)
    s.clearance(0.,0.,528.,54.)
    s.box(0.,(bottom+31.)*.5,0.,528.,31.-bottom,54.3,"849ba8",GLASS,solid=True)
    s.box(0.,16.,0.,529.,3.14,59.,"c6c8c3",CANOPY,solid=True,floor=True)
    # A higher barrel vault marks the north entrance. Its deep end
    # returns follow the same rise as the contact prisms.
    s.clearance(0.,43.,117.,35.)
    s.box(0.,(bottom+31.)*.5,43.,117.,31.-bottom,36.,"6e95a2",GLASS,solid=True)
    for i in range(30):
        x,y=i/15.-1.,(i+1)/15.-1.
        def shell(t,side):
            width=36.+25.*max(0.,1.-abs(t)*3.4)
            return (264.*t,33.+(h-33.)*max(0.,1.-t*t)**2,width*side)
        roof=[shell(x,-1.),shell(y,-1.),shell(y,1.),shell(x,1.)]
        s.loft([(u,30.8,v) for u,_,v in roof],roof,"688f9f",GLASS,
               roof="9cb8c4" if i%3 else "c9d4d5",roof_style=GRID,solid=True)
        s.beam(roof[0],roof[3],.421,"c9cdcd",FRAME)
        for j in (0,2):
            s.beam(roof[j],roof[j+1],.39,"8aa5b1",FRAME)
            with s.detail():s.beam(roof[j],roof[j+1],.136,"daeaff",LAMP)
    # Entrance canopy, separate piers, and a raised deck approached by
    # stairs. The toe of every flight meets a real terrain sample.
    s.box(0.,15.7,70.,98.,1.26,22.,"b1c8ca",CANOPY,solid=True,floor=True)
    for x in (-47.93,-24.,-11.,0.,11.,18.64,46.82):
        s.box(x,(bottom+15.8)*.5,76.,1.47,15.8-bottom,1.61,"b8bfc3",STONE,solid=True)
    s.box(0.,(bottom+7.5)*.5,70.,34.,7.5-bottom,21.,"9a9b97",STONE,solid=True)
    toe=max(s.earth(u,103.)for u in (-8.,0.,8.))+.1
    for j in range(22):
        step=7.5+(toe-7.5)*j/22.
        s.box(0.,(bottom+step)*.5,81.+j,16.,step-bottom,1.02,"adaca6",STONE,solid=True)
    with s.detail():s.sign(r["title"],0.,23.14,61.35,3.61,180.,"e8e6d3")
    clip_streets(s,382.)


def museum(s,r):
    w,d,h=r["w"],r["d"],r["height"]
    s.clearance(0.,0.,w,d)
    q=base(s,w*.87,d*.83)
    low=r["form"]=="library"
    if low:
        # Suspended reading rooms, a perimeter of thin vertical fins and
        # a shaded, recessed entrance beneath the occupied slab.
        pier(s,w*.64,d*.615,q,h*.24,"567988",skin=GLASS,bevel=.04)
        s.box(0.,h*.598,0.,w,h*.806,d,"708e91",CURTAIN,
              roof="749564",roof_style=GRID,solid=True,floor=True)
        for i in range(4):
            with s.at(angle=i*90.):
                reach,deep=(w,d) if i%2==0 else (d,w)
                for k in range(19):
                    x=reach*(k/18.-.5)
                    s.box(x,h*.586,-deep*.504,.243,h*.814,.74,"c0c4b4",FRAME)
                for k in (0.,1.,2.,3.):
                    s.box(reach*(k/3.-.5)*.88,h*.082,-deep*.452,1.,h*.269,1.,"8ea3a4",STONE,solid=True)
        s.box(0.,h+.43,0.,w*.56,.865,d*.564,"7a9470",GRID,solid=True)
        for i in (-1.,1.):
            s.box(i*w*.389,h+.812,0.,w*.074,2.4,d*.724,"bcb7a7",STONE,solid=True)
    else:
        s.box(0.,(h*.55+q)*.5,0.,w*.931,h*.55-q,d*.855,"9fa6a6",GLASS,
              roof="bab6a3",roof_style=ROOF,solid=True)
        for side in (-1.,1.):
            with s.at(side*w*.302,0.,-.7):
                s.box(0.,h*.684,0.,w*.382,h*.56,d*.936,"a69377",STONE,
                      roof="91846e",roof_style=ROOF,solid=True,floor=True)
                s.box(0.,h*.567,-d*.471,w*.318,h*.184,1.14,"647d88",GLASS)
                s.box(0.,h*.942,0.,w*.395,.88,d*.975,"d4c7ae",CANOPY)
                for i in (-2,-1,0,1,2):
                    x=i*w*.071
                    s.box(x,h*.323,-d*.456,.72,h*.664,1.78,"b9ac90",STONE,solid=True)
        s.box(0.,h*.702,0.,w*.257,h*.358,d*.602,"738c95",GLASS,solid=True)
        s.box(0.,h*.383,-d*.439,w*.29,.763,d*.18,"ceb892",CANOPY,solid=True,floor=True)
        for side in (-1.,1.):
            for j in range(5):
                s.box(side*(w*.056+j*2.),h*.225,-d*.492,.447,h*.484,.443,"9d967e",STONE,solid=True)
        with s.detail():
            s.sign(r["title"],0.,h*.518,-d*.454,1.65,0.,"f0c790")
    s.paving(0.,0.,w+1.,d+1.,.113,"aea591",PAVING,11.)


def theatre(s,r):
    """A rounded cream exterior with adjoining hourglass-shaped bays."""
    w,d,h=r["w"],r["d"],r["height"]
    s.clearance(0.,0.,w,d)
    s.paving(0.,0.,w,d,.156,"aea89f",PAVING,18.)
    s.box(0.,h*.42,0.,w*.945,h*1.16,d*.877,"547a82",GLASS,
          roof="839b73",roof_style=ROOF,solid=True)
    for side in (-1.,1.):
        bays=5
        for i in range(bays):
            cx=w*((i+.5)/bays-.5)
            def piece(t,edge):
                return (cx+edge*w/bays*(.184+.305*cos(t*pi)**2),
                        t*h,side*d*(.471+.026*sin(t*pi*2.+i)))
            for j in range(8):
                a,b=j/8.,(j+1)/8.
                shell=[piece(a,-1.),piece(a,1.),piece(b,1.),piece(b,-1.)]
                # Thickness runs from the inner glazing to the outer skin.
                s.face(shell,"c8bb9f",STONE)
                s.solid([(x,y,side*d*.43)for x,y,z in shell],shell)
                for end in (-1.,1.):
                    s.beam(piece(a,end),piece(b,end),.53,"dfd1b6",STONE)
        s.box(0.,h*.22,side*d*.465,w*.52,.92,7.2,"ddc5a4",CANOPY,solid=True,floor=True)
    for j in range(5):
        s.tube(w*(j-2)*.161,h-.55,(-1.)**j*d*.182,4.15,3.8,"63888a",GLASS,12,2.62,solid=True)


BUILDERS={"arena":oval,"dome":oval,"wave":vault,"pool":vault,"port":vault,
          "centre":centre,"museum":museum,"library":museum,"theatre":theatre,
          "exhibition":exhibition}
