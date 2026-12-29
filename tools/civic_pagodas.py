# SPDX-License-Identifier: GPL-3.0-or-later
"""Public historic silhouettes and hillside landmarks along the strait.

OSM position IDs are stored on each site. Heights which differ between
publications follow the municipal pages listed in docs/landmarks29.md.
"""
from math import cos, sin, pi, tau
from random import Random

import shapely as sp

from civic_geometry import (Site, loop, rect, band, PLAIN, TILE, ROOF, BRICK, STONE,
                            WALL, LAMP, WINDOW, COURT, PAVING, LAWN)
from civic_heritage import hall
from civic_streets import clip_streets, clear_water


def octagon(r,y):
    return band(loop(r,r,8,pi/8.),y)


def stone_tower(s,x,z,height,radius,levels,angle=0.):
    """Relief panels between an octagonal colonnade and pitched balconies."""
    with s.at(x,s.earth(x,z),z,angle):
        large=levels==5
        scale=radius/8.5
        body="89837a" if large else "a0998b"
        trim="a49c8e" if large else "b5ae9d"
        tiles="55504b" if large else "6c685c"
        sill=height*(.053 if large else .049)
        ground=min(s.earth(u,v) for u,v in loop(radius*1.22,radius*1.22,8,pi/8.))-1.08
        s.loft(octagon(radius*1.16,ground),octagon(radius*1.16,.13),body,STONE,solid=True)
        s.loft(octagon(radius*1.1,.11),octagon(radius*1.01,sill),trim,STONE,solid=True)
        s.loft(octagon(radius*1.11,sill*.73),octagon(radius*1.12,sill*.91),trim,STONE)
        peak=height*(.819 if large else .897)
        step=(peak-sill)/levels
        for j in range(levels):
            y=sill+j*step
            factor=1.-j*(.046 if large else .054)
            core=radius*factor*.842
            roof=radius*factor*1.073
            crown=y+step
            s.loft(octagon(core,y),octagon(core,crown-.026),body,STONE,solid=True)
            s.loft(octagon(core*1.072,y+.048*step),octagon(core*1.064,y+.093*step),trim,STONE)
            s.loft(octagon(core*1.017,y+.668*step),octagon(roof*.93,y+.779*step),body,STONE)
            # Eight curved ends retain the tapered octagonal silhouette from
            # afar. The load envelope includes the lower balcony and eave.
            eave_y=y+.807*step
            rise=.142*step
            outer=octagon(roof,eave_y+rise*.64)
            inside=octagon(core*.946,crown+.02)
            for i in range(8):
                with s.at(angle=i*45.):
                    side=roof*cos(pi/8)
                    lip=roof*sin(pi/8)
                    face=core*cos(pi/8)
                    def edge(t):
                        return side,eave_y+rise*t**4,lip*t
                    def deck(t):
                        return face*.92,crown+.029,core*.374*t
                    for k in range(4):
                        a,b=-1.+k*.5,-.5+k*.5
                        p,q=edge(a),edge(b)
                        h1,h2=deck(a),deck(b)
                        s.face([p,q,h2,h1],tiles,TILE,up=True)
                        s.face([p,q,(q[0],q[1]-.247*scale,q[2]),(p[0],p[1]-.247*scale,p[2])],
                               trim,STONE)
                        with s.detail():
                            s.beam(p,q,.082*scale,trim)
                    # Alternating arched doors and narrower stone recesses.
                    open_side=(j+i)%2==0 or not large
                    half=min(core*.162,step*(.152 if open_side else .094))
                    low=y+.096*step
                    lintel=y+step*(.448 if open_side else .401)
                    points=[(face+.061*scale,low,-half),(face+.061*scale,low,half)]
                    for k in range(9):
                        points.append((face+.061*scale,lintel+half*sin(k*pi/8.),half*cos(k*pi/8.)))
                    s.face(points,"352f29" if open_side else "565149",PLAIN)
                    with s.detail():
                        for k in range(10):
                            s.beam(points[k+1],points[(k+2)%len(points)],.118*scale,trim)
                        if i%2==0:
                            s.box(face+.069*scale,low+.37*step,0.,.033*scale,.032*step,
                                  half*.98,"d49258",LAMP)
                        for sign in (-1.,1.):
                            arm=core*.284*sign
                            s.box(face+.071*scale,y+.346*step,arm,.134*scale,.487*step,
                                  core*.135,"767065",STONE)
                            for h in (.17,.399,.619):
                                s.box(face+.101*scale,y+h*step,arm,.162*scale,.126*scale,
                                      core*.139,trim)
                            s.box(face+.141*scale,y+.403*step,arm,.17*scale,.234*step,
                                  core*.073,trim,STONE)
                        # Stone brackets, raised ridge and small finial below
                        # each eave corner, anchored to the same corner line.
                        for k in (-1.,0.,1.):
                            arm=k*core*.263
                            s.beam((face-.14,y+.582*step,arm),
                                   (side-.176,y+.763*step,arm),.21*scale,body)
                            s.box((face+side)*.5,y+.721*step,arm,side-face,
                                  .21*scale,.451*scale,trim)
                        s.beam(edge(1.),deck(1.),.172*scale,trim)
                        p=edge(1.)
                        s.beam(p,(p[0]*1.05,p[1]+.522*scale,p[2]*1.05),.169*scale,tiles)
                        s.tube(p[0]*.981,p[1]-.714*scale,p[2]*.981,
                               .131*scale,.58*scale,"74684b",PLAIN,6,.048*scale)
                with s.at(angle=22.5+i*45.):
                    s.tube(core,y+.027*step,0.,.254*scale,.651*step,trim,STONE,6,.241*scale)
                    if j or large:
                        with s.detail():
                            s.tube(core*1.027,y,0.,.157*scale,.128*step,body,STONE,5)
            # Split this shallow frustum into sectors, with no phantom wall
            # down the full height of the tower.
            s.loft(octagon(roof*.984,eave_y-.285*scale),octagon(roof*.984,eave_y),trim,
                   STONE,cap=False,solid=True)
            for k in range(0,8,2):
                bottom=[(0.,eave_y,0.),outer[k],outer[k+1],outer[(k+2)%8]]
                top=[(0.,crown,0.),inside[k],inside[k+1],inside[(k+2)%8]]
                s.solid(bottom,top)
        cap=height-peak
        s.loft(octagon(radius*.674,peak-.05),octagon(radius*.234,peak+.276*cap),tiles,TILE,solid=True)
        s.tube(0.,peak+.26*cap,0.,radius*.163,.724*cap,"625944",STONE,8,.052*scale,True)
        with s.detail():
            for k in range(8 if large else 5):
                s.tube(0.,peak+cap*(.29+k*(.078 if large else .112)),0.,
                       radius*(.174-.013*k),.177*scale,"796b50",STONE,8)
            if large:
                for k in range(8):
                    with s.at(angle=k*45.+22.5):
                        s.beam((0.,height-.91,.0),(radius*.871,peak-.327,0.),.046,"5c5340")


def temple(s,x,z,width,depth,height,angle=0.,*,fort=False,small=False):
    """A columned hall with two rising tiled roofs and rectangular podium."""
    base_y=s.earth(x,z)
    podium=9.76 if fort else 1.33
    levels=1 if small else 2
    with s.at(x,base_y,z,angle):
        base_w=width*(1.46 if fort else 1.017)
        base_d=depth*(1.54 if fort else 1.017)
        foot=min(s.earth(u,v) for u,v in rect(base_w,base_d))-1.32
        wall="988f7b" if fort else "b7a793"
        roof="595452" if fort else "a85836"
        trim="beb292" if fort else "d59052"
        s.loft(band(rect(base_w,base_d),foot),
               band(rect(base_w*.982,base_d*.982),podium),wall,STONE,solid=True)
        if fort:
            for side in (-1,1):
                s.box(0,podium+.47,side*base_d*.486,base_w*.986,1.01,.58,"bcb6a3",STONE)
                s.box(side*base_w*.486,podium+.47,0,.58,1.01,base_d*.984,"bcb6a3",STONE)
                for k in range(21):
                    s.box((k-10)*base_w*.0484,podium+1.11,side*base_d*.486,1.21,.61,.71,"bcb6a3",STONE)
            s.box(0.,podium*.393,base_d*.5,6.36,podium*.73,.48,"3d3930",PLAIN)
            s.sign("镇海楼",0.,podium*.876,base_d*.499+.34,1.05,0.,"f0c866")
        top=podium
        for level in range(levels):
            scale=.79 if level else 1.
            w=width*scale
            d=depth*scale
            rise=height*(1. if small else (.53 if level else .57))
            if level:top-=height*.1
            ridge=top+rise
            h=top+rise*(.59 if level else .667)
            s.box(0.,(top+h)*.5,0.,w*.821,h-top,d*.804,"844126",BRICK,solid=True)
            for side in (-1.,1.):
                bays=5 if small else (7 if level else 9)
                for n in range(bays):
                    u=w*.876*((n+.5)/bays-.5)
                    s.box(u,(h+top)*.5,side*d*.405,w*.074,(h-top)*.713,.27,
                          "50382d" if fort else "563d2e",WALL)
                for n in range(bays+1):
                    u=w*.876*(n/bays-.5)
                    s.tube(u,top,side*d*.447,.23,h-top,"934124",PLAIN,6)
                    with s.detail():
                        s.box(u,h-.369,side*d*.447,.78,.72,.84,"73806b",WALL)
                s.box(0.,h-.24,side*d*.448,w*.92,.36,.45,trim,WALL)
                if fort and level:
                    s.box(0.,top+.49,side*d*.478,w*.955,.876,.28,"a34b2c",BRICK)
            # Eaves taper in plan toward the centre ridge of the upper hall.
            def point(t,r,sign):
                x1=t*w*(.526-r*.151)
                z1=sign*d*.526*(1.-r)
                y=h+(ridge-h)*r**1.38+(abs(t)**4)*(1.19-.313*r)
                return x1,y,z1
            for side in (-1.,1.):
                for k in range(10):
                    a,b=k/5.-1.,(k+1)/5.-1.
                    for m in range(3):
                        lower,upper=m/3.,(m+1)/3.
                        p,q=point(a,lower,side),point(b,lower,side)
                        r,t=point(a,upper,side),point(b,upper,side)
                        s.face([p,q,t,r],roof,TILE,up=True)
                        if m==0:
                            s.beam(p,q,.147,trim,STONE)
                            s.face([p,q,(q[0],q[1]-.286,q[2]),(p[0],p[1]-.286,p[2])],roof,TILE)
                        if k==0 or k==9:s.beam(p if k==0 else q,r if k==0 else t,.206,trim)
                crest=point(1.,1.,side)
                s.face([point(side,0.,-1.),point(side,0.,1.),point(side,1.,1.)],roof,TILE)
                s.beam(point(side,1.,1.),(side*(crest[0]+1.83),crest[1]+.92,.0),.213,trim)
            s.beam(point(-1.,1.,1.),point(1.,1.,1.),.301,trim)
            s.solid(band(rect(w*1.026,d*1.027),h-.32),band(rect(w*.757,.42),ridge))
            top=ridge
        if not fort:
            for k in range(6):
                s.box(0.,podium-.295-k*.203,depth*.5+k*.49,width*.36,.52,.53,"beb7a5",STONE)
        if not small and not fort:
            s.box(0.,4.71,depth*.466,5.8,1.83,.167,"362d23")
            s.sign("大雄宝殿",0.,4.71,depth*.466+.15,1.27,0.,"e7bf6a")


def kaiyuan(banyan):
    s=Site("kaiyuan","泉州开元寺、镇国塔与仁寿塔",24.91543,118.579639,
           source=[229531797,329620573,329620575,496703730,496703731,904695151,
                   904695152,1510172050,1510172055],near=1720.,far=12700.)
    boundary=[(53,-368),(20,-237),(24,-225),(-6,-127),(-3,-117),(4,-110),(54,-94),
              (110,-83),(125,-88),(153,-88),(163,-82),(164,-77),(252,-64),(267,-120),
              (286,-117),(293,-190),(268,-196),(280,-266),(175,-287),(174,-329)]
    area=sp.Polygon(boundary)
    s.mask.append(area)
    s.paint(boundary,.044,"73884e",LAWN,13.)
    s.paving(137.,-157.,42.,116.,.112,"b4aa98",COURT,6.)
    s.paving(136.,-217.,69.,138.,.107,"aaa393",COURT,7.)
    for x,z,h in [(230.,-113.,48.27),(21.6,-145.4,45.06)]:
        s.paint([(x+a,z+b) for a,b in loop(18.6,18.6,8)],.149,"adab9d",COURT,4.91)
        stone_tower(s,x,z,h,8.58,5,10.)
    temple(s,137.,-195.,43.,34.,16.13,-1.1)
    temple(s,138.5,-97.,26.9,15.9,8.1,0.,small=True)
    temple(s,137.,-245.,31.8,25.1,11.24,0.,small=True)
    temple(s,137.,-276.,27.4,17.6,8.91,0.,small=True)
    for x,z in [(112.,-151.),(164.,-151.)]:
        temple(s,x,z,78.,5.52,5.74,89.4,small=True)
    for x,z,w,d,a in [(220.,-247.,27.,17.,10.),(215.,-219.,25.,15.,10.),
                       (254.,-236.,24.,26.,9.),(74.,-224.,38.,13.,13.),
                       (73.,-251.,34.,13.,12.),(63.,-180.,23.,13.,13.)]:
        temple(s,x,z,w,d,8.27,a,small=True)
    s.path([(18.,-143.),(81.,-133.),(136.,-133.),(188.,-128.),(232.,-116.)],3.15,.151,"bdb2a4")
    s.path([(212.,-252.),(195.,-215.),(188.,-127.)],3.02,.15,"b5aca1")
    rng=Random(229531797)
    for i in range(723):
        x,z=rng.uniform(1.,285.),rng.uniform(-349.,-81.)
        if sp.contains_xy(area,x,z) and not (112.<x<165. and -266.<z<-96.):
            banyan(s,x,z,rng.uniform(1.08,2.38),i+423)
    clip_streets(s,438)
    return s


def luoxing(banyan):
    s=Site("luoxing","马尾罗星塔公园",25.9832905,119.4524701,
           source=[3512322824,435074409],near=1630.,far=12800.)
    bank=[(-6.,-227.),(15.,-212.),(-5.,-105.),(25.,-68.),(65.,-45.),
          (77.,-13.),(29.,47.),(-56.,60.),(-74.,49.),(-73.,39.),
          (-93.,30.),(-114.,3.),(-76.,-39.),(-31.,-112.)]
    s.mask.append(sp.Polygon(bank))
    stone_tower(s,0.,0.,31.5,4.3,7)
    s.paint(loop(11.,11.,8),.16,"bfb5a3",COURT,4.)
    s.path([(0,0),(-23,-6),(-39,-31),(-17,-47),(-13,-66),(1,-115)],2.47,.147,"b9aa98")
    s.path([(-23,-6),(-26,17),(-43,21),(-71,9)],2.13,.145,"bbac99")
    hall(s,-26.,-17.,12.3,8.61,6.3,14.,low=True)
    hall(s,-48.,17.,8.51,6.34,5.31,10.,low=True)
    rng=Random(435074409)
    for i in range(461):
        x,z=rng.uniform(-99.,73.),rng.uniform(-143.,47.)
        if sp.contains_xy(s.mask[0],x,z) and x*x+z*z>140.:
            banyan(s,x,z,rng.uniform(.98,2.09),179+i)
    clear_water(s)
    clip_streets(s,355)
    return s


def pingshan(banyan):
    s=Site("zhenhai","屏山镇海楼",26.106996,119.29237,source=[592709812],
           near=1620.,far=14900.)
    with s.at(angle=17.):
        s.clearance(0.,0.,81.,87.)
        s.paving(0.,0.,74.,63.,.112,"a79a87",PAVING,6.)
        temple(s,0.,0.,43.5,23.9,21.25,fort=True)
        s.path([(0.,17.),(0.,36.),(-13.,57.)],5.4,.158,"b0a18e")
        s.path([(-35.,-18.),(-31.,-37.),(28.,-41.),(39.,-22.)],3.6,.143,"ac9b89")
        rng=Random(592709812)
        for i in range(276):
            x,z=rng.uniform(-82.,82.),rng.uniform(-68.,68.)
            if abs(x)>38. or abs(z)>33.:banyan(s,x,z,rng.uniform(1.31,2.1),i+58)
    clip_streets(s,241)
    return s


def drum_hill(banyan):
    # Scenic summit marker, relative to the public peak. This is not
    # a surveyed instrument location or a model of a working sensor.
    s=Site("drum_hill","鼓山山顶白色球罩",26.0651512,119.397184,source=[2668214506],
           near=2360.,far=24300.)
    s.clearance(0.,0.,28.,27.)
    grade=max(s.earth(x,z) for x,z in rect(15.8,13.2))
    bottom=min(s.earth(x,z) for x,z in rect(17.8,13.2))-1.06
    s.box(0.,(bottom+grade)*.5,0.,17.3,grade-bottom+1.2,13.91,"817e77",STONE,
          solid=True,floor=True)
    s.box(0.,grade+3.11,0.,15.4,5.34,12.82,"d3d1c3",WINDOW,roof="bbb6aa",solid=True)
    s.tube(0.,grade+5.65,0.,5.03,3.48,"c1bbaa",STONE,16,4.71,True)
    s.tube(0.,grade+9.,0.,5.28,.641,"8b8c8a",ROOF,16,5.27,True)
    y=grade+15.38
    radius=7.58
    # Surface triangles shade smoothly, with a faint variation at panel
    # seams. The static shell remains independent of view distance.
    for fine in (False,True):
        a,b=(12,32) if fine else (6,16)
        with s.detail(fine):
            for i in range(a):
                lat0=-.911+i*(pi*.498+.911)/a
                lat1=-.911+(i+1)*(pi*.498+.911)/a
                def side(lat,j):
                    angle=tau*j/b
                    return radius*cos(angle)*cos(lat),y+radius*sin(lat),radius*sin(angle)*cos(lat)
                for j in range(b):
                    p,q,r,t=side(lat0,j),side(lat0,j+1),side(lat1,j+1),side(lat1,j)
                    s.face([p,q,r],"f7f6ec",PLAIN,smooth=(0.,y,0.))
                    s.face([p,r,t],"ebeef0" if (i+j)%3 else "f9f8ef",PLAIN,smooth=(0.,y,0.))
    for i in range(6):
        a=-.911+i*(pi*.494+.911)/6.
        b=-.911+(i+1)*(pi*.494+.911)/6.
        lo=octagon(radius*cos(a),y+radius*sin(a))
        hi=octagon(radius*cos(b),y+radius*sin(b))
        for k in range(0,8,2):
            s.solid([(0.,lo[0][1],0.),lo[k],lo[k+1],lo[(k+2)%8]],
                    [(0.,hi[0][1],0.),hi[k],hi[k+1],hi[(k+2)%8]])
    s.path([(-1.,-6.),(-7.,-12.),(-5.,-22.),(-12.,-33.),(-29.,-38.)],2.35,.125,"9a958a")
    for i in range(10):
        angle=i*2.399
        banyan(s,20.*cos(angle),16.*sin(angle),.79,i+10)
    return s


def monuments(banyan):
    return [kaiyuan(banyan),luoxing(banyan),pingshan(banyan),drum_hill(banyan)]
