# SPDX-License-Identifier: GPL-3.0-or-later
"""Traditional masonry and tiled structures in the Fuzhou region."""

from math import cos, sin, pi, tau, radians
from random import Random
from civic_geometry import Site, ring, band, loop, rect, STONE, TILE, WALL, LAMP, SCREEN, LAWN, COURT, PAVING, WATER, MARK, PLAIN, CANOPY


def hall(s,x,z,width,depth,height,angle=0.,*,low=False,porch=True):
    """A fitted, pitched roof with swept ends above a recessed timber arcade."""
    with s.at(x,s.earth(x,z),z,angle):
        paint="e4d5ba" if low else "d6c29e"
        timber="693a29" if low else "953b26"
        slate="444949" if low else "535250"
        h=height*.68
        s.box(0,-1.85,0,width+.2,4.28,depth+.2,"9b988d",STONE,solid=True)
        s.box(0,.5*(h+.23),-.46 if porch else 0.,width-.93,h-.23,
              depth-1.48 if porch else depth-.86,paint,WALL,solid=True)
        height_scale=height*(.05 if low else .098)
        length=width*.5+(.39 if low else .92)
        width_z=depth*.5+(.42 if low else .95)
        crest=height-.17
        for direction in [-1,1]:
            def edge(t):
                return (length*t,h+height_scale*t**4,direction*width_z)
            def crown(t):
                return ((length-.926)*t,crest+height_scale*.63*t**4,0.)
            steps=6 if not low else 2
            for j in range(steps):
                a=j*2./steps-1.
                b=(j+1)*2./steps-1.
                s.face([edge(a),edge(b),crown(b),crown(a)],slate,TILE,up=True)
                with s.detail():
                    s.beam(edge(a),edge(b),.141,slate)
                    if direction==1:s.beam(crown(a),crown(b),.169,"56534b")
            p=crown(direction)
            a=(direction*length,h+height_scale,-width_z)
            b=(direction*length,h+height_scale,width_z)
            s.face([a,p,b],paint,WALL)
            with s.detail():
                for end in [a,b]:
                    s.beam(end,p,.162,slate)
                    s.beam(end,(end[0]*1.036,end[1]+.435,end[2]*1.027),.127,slate)
                s.beam(p,(p[0]*1.059,p[1]+.498,0),.141,slate)
        # The roof rafters span the steep pitch. Fit two convex pieces
        # against the same centre line as the roof tiles.
        for side in [-1,1]:
            if side>0:
                zs=[0,width_z]
                highs=[crest,h+.19]
            else:
                zs=[-width_z,0]
                highs=[h+.19,crest]
            x=length-.42
            a=[(-x,h-.05,zs[0]),(x,h-.05,zs[0]),(x,h-.05,zs[1]),(-x,h-.05,zs[1])]
            b=[(u,highs[j//2],v) for j,(u,_,v) in enumerate(a)]
            s.solid(a,b)
        with s.detail():
            bays=max(3,2*int(width//6.)+1)
            w=(width-1.21)/bays
            for j in range(bays+1):
                u=(j-bays*.5)*w
                s.tube(u,.24,depth*.5-.27,.15,h-.12,timber,n=6)
                if j<bays:
                    s.box(u+.5*w,h*.469,depth*.5-(1.18 if porch else .39),
                          w*.759,h*.716,.087,"50392b",WALL)
                    s.box(u+.5*w,h*.671,depth*.5-(1.13 if porch else .34),
                          w*.661,h*.223,.036,"a05a31",SCREEN)
            s.box(0,h-.31,depth*.5-.096,width,.42,.346,timber)
            s.box(0,h-.728,depth*.5+.111,width*.214,.71,.109,"342b20",WALL)
            for direction in [-1.,1.]:
                s.tube(direction*width*.334,h-.896,depth*.5+.198,.212,.497,"d24028",LAMP,8)


def park(s,banyan):
    if s.key=="wuta":
        # Shita Temple and guildhall occupy these footprints. Suppress
        # their former full-height apartment proxies together with the tower.
        s.sources.extend([705408948,705408949,705649918])
        s.clearance(-5,7,93.,72.)
        s.paving(-6,10,77.,61.,.081,"adb4a2",COURT,5.)
        with s.at(-17,0,13.8,-16.1):
            hall(s,0,-18,13.4,12.8,8.7)
            hall(s,0,0,12.7,9.9,7.5)
            hall(s,0,18.6,13.1,7.6,6.7)
            for k in [-1.,1.]:
                hall(s,k*5.63,-7.6,2.75,6.3,3.75,0.,low=True,porch=False)
                hall(s,k*5.63,10.4,2.75,8.65,3.75,0.,low=True,porch=False)
        with s.at(21.2,0,23.5,-19.1):
            hall(s,0,-11.2,22.7,10.27,9.17)
            hall(s,0,12.5,23.,8.3,7.14)
            for k in [-1.,1.]:hall(s,k*9.85,.3,4.34,13.,5.29,0.,low=True)
        for i,(x,z) in enumerate([(-39,-6),(-35,0),(-35,11),(-41,33),(-15,36),(-42,22),
                                  (1,-12),(8,-12),(14,-9),(17,1),(22,-1),(37,26),
                                  (-7,19),(1,35),(-3,8),(3,12),(-6,-18),(-21,-18)]):
            banyan(s,x,z,.79+.49*(i%3),i)
    elif s.key=="baita":
        s.sources.extend([1430217698,1430217697,1314675459,1314675460])
        s.clearance(11.,-18.,115.,117.)
        s.clearance(72.,-8.,61.,49.)
        s.clearance(31.,-80.,33.,27.)
        s.paving(0,1,42.,37.,.085,"ac9e88",PAVING,4.6)
        hall(s,2,-48,30.1,12.9,10.1,-11.9)
        hall(s,57,-57,24.6,12.1,9.7,-13.7)
        hall(s,32,-81,28.65,11.2,8.8,-13.7)
        hall(s,67,1,12.3,9.9,7.7,-12.)
        hall(s,87,-12,12.5,9.9,8.5,-10.)
        for i,(x,z) in enumerate([(-21,-3),(-27,-18),(-14,-21),(-19,9),(9,21),(18,13),
                                  (15,-7),(9,-21),(-9,-31),(34,-36),(28,-19),(44,-11),
                                  (31,7),(45,-34),(56,4),(22,-57),(51,-26),(18,29),
                                  (41,-7),(12,-34),(61,-24),(-33,22),(51,9),(-10,16)]):
            banyan(s,x,z,.99+.49*(i%3),i+2)
    elif s.key=="liankui":
        s.clearance(0,0,51,47.)
        with s.at(angle=-11.):
            s.box(0,-2.51,0,16.42,5.29,15.27,"a49b87",STONE,solid=True)
            s.box(0,-3.35,-6.7,21.41,5.77,6.1,"978974",STONE,solid=True)
            for j in range(12):
                z=-10.-j*1.91
                y=s.earth(0,z)
                s.paving(0,z,3.78,1.93,.205,"aba99f",PAVING,1.21)
                if j%4==0:
                    for k in [-1.,1.]:
                        s.tube(k*1.64,y-.19,z,.129,1.17,"8f8270",n=6)
                        s.tube(k*1.64,y+.88,z,.18,.24,"fbc88c",n=6)
        for i in range(29):
            a=tau*i/29.
            r=13.+i%5*3.
            if sin(a)<-.77 and abs(cos(a))<.41:continue
            banyan(s,cos(a)*r,sin(a)*r,.84+.24*(i%4),i+7)

def square(banyan,path_lamp):
    s=Site("wuyi","福州五一广场",26.0783154,119.3034378,
           source=[305828281,7236456860,435749599,12758148036,1345403959,1345403960])
    s.clearance(0,0,248.,185.)
    s.paving(0,0,246.,183.,.089,"c8b798",COURT,6.6)
    for j in range(-3,4):
        s.paving(13.*j-3.,-25.,.62,128.,.13,"8d8e83",PAVING,5.)
    for j in range(-4,4):
        s.paving(-3.,j*15.,122.,.83,.144,"8e8e7d",PAVING,5.)
    for side in [-1.,1.]:
        for j in range(8):
            x=side*(89.+j*4.3)
            s.paving(x,0,3.85,146.,.165,"6f8b41" if j%2 else "4f7b3e",LAWN,6.)
            if j%3==0:
                for k in range(-5,6):banyan(s,x,k*13.82,.78+.14*((k+j)%3),20*j+k)
        for j in [-1.,0.,1.]:
            s.paving(side*48.-3.,j*43.,45.5,25.82,.167,"678440",LAWN,5.)
            s.paving(side*48.-3.,j*43.,31.6,19.4,.202,"7f9848",LAWN,4.2)
            if j>=0:
                s.paving(side*48.-3.,j*43.,22.,7.9,.233,"b05441",LAWN,4.2)
        s.paving(side*62.-3.,71.,71.7,14.41,.174,"799348",LAWN,5.)
        for j in range(6):
            path_lamp(s,side*78.-3.,j*31.-76.,7.1,180. if side==1 else 0.)
        for j in range(5):
            path_lamp(s,side*22.-3.,j*31.-72.,6.4,180. if side==1 else 0.)
        hall(s,side*113.7,84.9,14.,8.5,5.3,0.,low=True,porch=False)
    for i in [-1.,1.]:
        for j in [-1.,1.]:
            s.paving(i*6.-3.,j*6.-57.,5.72,5.75,.216,"6a9138",LAWN,2.8)
    # The flagpole, fountain and southern sculpture are separately mapped.
    with s.at(-3,s.earth(-3,-57),-57):
        for j in range(3):
            s.box(0,j*.262,0,10.-j*1.52,.42,9.-j*1.52,"e6e3d5",STONE,solid=True)
        s.tube(0,.53,0,.282,29.47,"a8adb0",n=8,r2=.155,solid=True)
        s.face([(0,29.7,0),(0,27.8,0),(1.42,27.47,.19),(1.42,29.42,.19)],"c3221c")
        s.face([(1.42,29.42,.19),(1.42,27.47,.19),(2.98,27.19,-.31),(2.98,29.16,-.31)],"c3221c")
    with s.at(-3,s.earth(-3,22),22):
        for j in range(3):
            r=20.-j*.38
            s.tube(0,-1.4+j*.23,0,r,1.78,"b0aa95",STONE,40)
        s.volume(0,-.33,0,32.94,2.29,32.94)
        s.disk(0,.883,0,18.62,18.62,"3e9da1",PLAIN,60)
        ring(s,.854,19.15,.432,.24,"ecdbbf",STONE,48,0.)
        ring(s,.903,16.55,.14,.18,"f3dec9",SCREEN,48,0.)
        s.tube(0,.84,0,4.9,1.2,"c9d0c5",STONE,16,3.88,True)
        for j in range(8):
            # Stylised white stone silhouettes on a raised central pedestal.
            with s.at(angle=45*j):
                s.tube(2.7,2.,0.,.64,2.36,"efebdd",n=8,r2=.256)
                s.beam((2.7,4.26,0.),(2.93,5.17,-.18),.37,"f9f6e4",n=6)
                s.tube(2.93,5.24,-.18,.242,.39,"f3ecd9",n=8,r2=.202)
                s.beam((2.84,4.98,-.18),(3.4,5.69,.84),.117,"f6efdd")
                s.beam((2.84,4.98,-.18),(3.61,4.78,-.73),.117,"f6efdd")
        with s.detail():
            for i in range(40):
                a=tau*i/40.
                s.tube(12.*cos(a),.91,12.*sin(a),.077,.43,"d1e9d7",SCREEN,5)
    with s.at(-3,s.earth(-3,72),72):
        s.box(0,.38,0,8.71,1.67,13.45,"9c998e",STONE,solid=True)
        for i in range(3):
            with s.at(angle=i*120.):
                h=[23.8,21.33,19.77][i]
                s.beam((.4,.52,-3.),(1.84,h-4.,.86),.743,"c3ccce",CANOPY,6)
                s.beam((1.84,h-4.,.86),(3.42,h,1.93),.703,"d7dcdb",CANOPY,6)
                s.beam((1.31,3.3,-2.),(2.64,8.7,2.19),.611,"c9cfca",CANOPY,6)
                s.beam((2.64,8.7,2.19),(5.4,7.6,3.44),.455,"d2d6d6",CANOPY,6)
        s.volume(0,11.4,0,4.43,22.5,4.43)
    return s
