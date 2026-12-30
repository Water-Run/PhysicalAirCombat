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
    w,d=r["w"],r["d"]
    s.clearance(0.,0.,w,d)
    s.paving(0.,0.,w+3.,d+3.,.111,"adb2ad",PAVING,17.)
    for q in (-1.,1.):
        with s.at(q*146.,0.,4.):
            s.box(0.,11.3,0.,158.,31.2,106.,"7699a5",GLASS,roof="7b8c90",roof_style=ROOF,solid=True)
            for j in range(8):
                x=(j-3.5)*20.2
                s.box(x,14.6,-54.7,1.61,30.1,4.4,"c7cbbe",STONE,solid=True)
                s.box(x,22.,-56.2,4.,1.,3.1,"d5e9df",SCREEN)
            for y in (8.,15.,22.,27.):
                s.box(0.,y,-53.3,158.,.64,2.93,"b2cac7",FRAME)
            s.box(0.,7.,-58.6,132.,1.21,14.1,"91a4aa",CANOPY,solid=True,floor=True)
        for z in (-57.,57.):
            for j in range(7):
                x=q*(70.+j*27.4)
                s.box(x,13.,z,1.77,33.1,2.1,"dedecf",STONE,solid=True)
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
    s.tube(-37.,-4.,8.,21.2,73.8,"e09637",PLAIN,20,21.,solid=True)
    for y in (14.,29.,48.,65.):
        s.tube(-37.,y,8.,21.36,1.5,"ab722f",LOUVRE,20)
    s.box(38.,32.1,8.,39.5,75.,41.4,"bb4a39",BRICK,roof="c0694f",roof_style=ROOF,solid=True)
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
          "centre":centre,"museum":museum,"library":museum,"theatre":theatre}
