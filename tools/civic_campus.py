# SPDX-License-Identifier: GPL-3.0-or-later
"""Xiamen University, Siming campus: courtyards, Jiageng and Jiannan groups."""
from math import cos, sin, pi
from random import Random

from civic_geometry import (
    Site, band, rect, loop, WINDOW, BRICK, STONE, CANOPY, TILE, LAWN, WATER, MARK, PAVING, COURT,
    FIELD, TRACK, GLASS, GRID,
)
from civic_stadium import track_ring

TERRACOTTA="bf4f32"
RED_BRICK="914437"
FACADE="e8e3d4"
IVORY="f2ebd9"


def hip(s,w,d,y,rise,color=TERRACOTTA,*,point=False,flare=True):
    """Four pitched planes, knee in the slope, rolled ridge and raised finials."""
    rx,rz=w*.5+.887,d*.5+.87
    peak_x=.29*w if not point and w>d else .92
    peak_z=.28*d if not point and d>w else .92
    lower=band(rect(rx*2,rz*2),y)
    waist=band(rect(rx*1.627,rz*1.627),y+rise*.114)
    ridge=band(rect(peak_x*2,peak_z*2),y+rise)
    s.join(lower,waist,color,TILE,top=True)
    s.join(waist,ridge,color,TILE,top=True)
    s.face(ridge,color,TILE,up=True)
    s.solid(lower,ridge)
    for k in range(4):
        a=lower[k]
        b=waist[k]
        c=ridge[k]
        s.beam(a,b,.183,color,TILE)
        s.beam(b,c,.173,color,TILE)
        if flare:
            e=(a[0]*1.083,a[1]+rise*.19,a[2]*1.076)
            s.beam(b,e,.221,color)
            s.beam(e,(e[0]*1.018,e[1]+.393,e[2]*1.016),.16,IVORY)
        with s.detail():
            s.beam(a,lower[(k+1)%4],.196,"f7efce")
    s.beam((-peak_x,y+rise,.0),(peak_x,y+rise,0.),.251,color,TILE)
    s.beam((.0,y+rise,-peak_z),(.0,y+rise,peak_z),.251,color,TILE)


def arch(s,x,y,z,width,height,color="3e6c69"):
    # Glazed semicircular fanlight set in a limestone reveal.
    h=height-width*.5
    s.box(x,y+h*.5,z,width,h,.27,color,GLASS)
    p=[(x+width*.5*cos(k*pi/16),y+h+width*.5*sin(k*pi/16),z+.147) for k in range(17)]
    s.face(p,color)
    for i in range(16):s.beam(p[i],p[i+1],.212,IVORY)
    for j in [-1.,1.]:
        s.box(x+j*(width+.38)*.5,y+h*.5,z+.19,.417,h,.41,IVORY)
    for j in (-.5,0.,.5):
        s.box(x+width*.5*j,y+height*.49,z+.231,.162,height-.35,.197,"b8bcab")


def academic_block(s,w,d,floors,*,roof_color=TERRACOTTA,raised=True,arcaded=True):
    height=3.63*floors+1.27
    s.clearance(0.,0.,w+.82,d+.82)
    s.box(0.,1.27,0.,w+.39,6.47,d+.39,"aaa08f",STONE,solid=True)
    s.box(0.,(height+.82)*.5,0.,w,height-.82,d,FACADE,WINDOW,solid=True)
    s.box(0.,height+.08,0.,w+.39,.41,d+.39,IVORY,STONE)
    hip(s,w,d,height+.26,min(4.43,d*.261),roof_color,flare=raised)
    for side in (-1.,1.):
        z=side*d*.5
        with s.at(0.,0.,z,0. if side>0 else 180.):
            s.box(0.,height*.5,.24,w*.35,height,.47,RED_BRICK,BRICK)
            for j in (-1.,1.):
                s.box(w*.34*j,height*.5,.3,.86,height,.72,IVORY,STONE)
                s.box(w*.22*j,height*.5,.16,.64,height,.487,RED_BRICK,BRICK)
            arch(s,0.,4.21,.616,min(4.62,w*.251),height-5.12)
            for k in range(1,floors):
                y=1.1+k*3.62
                s.box(0.,y,.84,w*.286,.42,.83,FACADE)
            if arcaded:
                s.box(0.,2.24,.65,3.57,4.47,.34,"455f60",GLASS)
                s.box(0.,4.306,1.14,w*.37,.26,2.46,"bfbbac",CANOPY)
            s.box(0.,height+1.28,0.,w*.222,2.65,1.47,RED_BRICK,BRICK)
    with s.detail():
        for j in range(1,floors+1):
            for side in (-1.,1.):
                s.box(side*(w+.04)*.5,3.64*j,0.,.196,.311,d+.32,IVORY)
        for u in [-1.,1.]:
            for v in [-1.,1.]:
                s.box(u*w*.499,height*.5,v*d*.5,.716,height,.73,IVORY)


def songen(s):
    # Central 21-storey administrative tower. The green-glazed middle
    # is flanked by light masonry cores, setback terraces and paired turrets.
    s.clearance(.0,.0,48.,52.)
    s.box(0.,31.,0.,28.4,70.,29.6,"d6d6c7",WINDOW,solid=True)
    s.box(0.,73.,0.,22.45,15.62,22.4,IVORY,WINDOW,solid=True)
    s.box(0.,61.4,0.,30.4,1.29,31.7,IVORY,STONE)
    for side in (-1.,1.):
        with s.at(0.,0.,side*14.8,0. if side>0. else 180.):
            s.box(0.,33.5,.45,16.92,55.87,.695,"468484",GLASS)
            for j in range(14):
                s.box(0.,7.84+3.773*j,.884,17.76,.426,.471,IVORY)
            for col in range(-3,4):
                s.box(col*2.306,32.,.891,.206,52.,.61,FACADE)
            for k in (-1.,1.):
                s.box(10.48*k,33.,.516,3.93,64.32,1.36,FACADE)
                s.box(12.87*k,32.,.55,.69,60.92,1.61,RED_BRICK)
                with s.at(10.4*k,61.,-.446):
                    s.box(0.,4.,0.,5.94,9.,5.44,IVORY,WINDOW,solid=True)
                    hip(s,6.2,5.7,8.4,2.28,point=True)
            s.box(0.,3.279,3.69,27.9,10.1,7.31,RED_BRICK,BRICK,solid=True)
            s.box(0.,7.26,4.79,24.,1.15,8.73,"458483",GRID)
            arch(s,0.,.127,7.5,9.44,7.97)
            arch(s,0.,64.1,-2.986,10.7,12.74)
            s.box(0.,68.1,-2.79,12.,.57,1.27,IVORY,STONE)
    s.box(0.,78.34,0.,25.,.81,25.,IVORY,STONE)
    hip(s,24.2,24.2,78.74,10.47,point=True)
    s.box(0.,90.16,0.,9.51,2.43,9.53,"b6beb1",WINDOW,solid=True)
    hip(s,10.76,10.76,91.51,1.83,IVORY,point=True)
    s.tube(0.,93.42,0.,.133,3.181,"9d9991",n=6)


def jiageng(banyan):
    s=Site("xmu_jiageng","厦门大学思明校区·嘉庚楼群",24.4362,118.0962,
           source=[154986493,156122776,156122773,156122775,156122783,
                   151338234,409154036,156122784],near=2650.,far=22300.)
    s.clearance(-407.,-391.,131.,242.)
    s.clearance(-499.,-360.,76.,93.)
    s.paving(-450.,-472.,138.,115.,.067,"5c7442",LAWN)
    s.path([(-448.,-317.),(-389.,-451.),(-343.,-498.)],4.8,.108,"89867d")
    s.path([(-462.,-402.),(-409.,-382.),(-365.,-363.),(-314.,-329.)],4.3,.109,"b3afa7")
    for i in range(45):
        x=-465.+15.9*(i%5)
        z=-410.-11.75*(i//5)
        if x>-430. and z>-441.:continue
        banyan(s,x,z,1.51+.69*sin(i*3.75),i*21)
    with s.at(-391.,0.,-393.,-66.):
        s.clearance(0.,20.,286.,111.)
        s.paving(0.,.0,277.,107.,.082,"697a46",LAWN)
        s.paving(0.,48.,89.,53.77,.288,"c6bdb0",COURT,5.)
        s.paving(0.,48.,15.7,52.,.312,"b9a78e",PAVING,6.)
        for i in range(7):
            depth=23.4+i*1.016
            s.box(0.,s.earth(0,depth)+(7-i)*.119,depth,45.33,.771,1.257,"c6c1b4",STONE)
        for j in (-1.,1.):
            for k in range(5):
                x=j*(17.+k*6.71)
                banyan(s,x,38.,.784+(k%2)*.218,k*37)
                banyan(s,x,61.,.754+(k%3)*.137,k*29)
        with s.at(0.,s.earth(0.,0.),0.):
            songen(s)
        for direction in (-1.,1.):
            for k in range(2):
                x=direction*(68.+52.*k)
                z=-14.+4.*k
                with s.at(x,s.earth(x,z),z,-direction*(1.8+2.*k)):
                    academic_block(s,17.7,49.7,6)
            for a,b in [(14.,59.15),(76.85,111.15)]:
                length=b-a
                x=(a+b)*.5*direction
                y=s.earth(x,1.)
                s.box(x,y+7.35,1.,length,4.68,5.52,FACADE,WINDOW,solid=True,floor=True)
                with s.at(x,y,1.):hip(s,length,5.71,9.72,1.53,flare=False)
                for j in range(5):
                    u=x+(j-2)*length/5.3
                    s.box(u,y+1.78,2.87,.718,6.46,.626,"e0decd",STONE,solid=True)
                with s.detail():
                    for j in range(9):
                        u=x+(j-4)*length/9.3
                        arch(s,u,y+5.72,3.91,2.1,2.98)
    # Main library at the northwest edge of the group.
    with s.at(-457.,0.,-567.,1.):
        s.clearance(0.,0.,130.,86.)
        s.paving(0.,0.,127.,86.,.071,"849264",LAWN,10.)
        with s.at(0.,s.earth(0.,0.),0.):
            academic_block(s,101.,51.,5,raised=False)
            s.box(0.,9.3,24.,37.,20.,9.3,"758f88",GLASS,solid=True)
            hip(s,38.,54.,20.47,6.21)
    # Colonnaded Qunxian buildings stand on the other side of the
    # campus street, with the same radial axis as the main group.
    with s.at(-587.,0.,-345.,25.14):
        s.clearance(0.,0.,206.,51.)
        for j in [-2,-1,0,1,2]:
            x=j*42.5
            z=0. if j else -4.97
            with s.at(x,s.earth(x,z),z):
                academic_block(s,31.8,13.97 if j else 24.2,4 if not j else 3,raised=not j)
            if j<2:
                u=x+21.23
                s.box(u,s.earth(u,0.)+5.28,0.,10.7,3.35,4.14,FACADE,WINDOW,solid=True,floor=True)
    return s


def jiannan(banyan):
    s=Site("xmu_jiannan","厦门大学·建南大会堂与上弦场",24.4362,118.0962,
           source=[560033570,560033572,560033573,560033574,152570691,1485932619],near=2350.,far=17800.)
    s.clearance(-343.,-74.,438.,128.)
    s.clearance(-525.,-39.,112.,94.)
    s.clearance(-170.,-42.,87.,118.)
    s.clearance(-325.,20.,223.,82.)
    s.paint([(-553.,-41.),(-516.,-112.),(-384.,-122.),(-279.,-85.),(-163.,-71.),
             (-131.,27.),(-224.,14.),(-261.,59.),(-493.,35.)],.06,"658044",LAWN,8.)
    for x,z,angle in [(-521.,-42.,-32.),(-432.,-81.,-12.3),(-247.,-60.,16.5),(-171.,-23.,32.)]:
        with s.at(x,s.earth(x,z),z,angle):
            academic_block(s,64.,20.,3)
            for side in (-1.,1.):
                with s.at(side*30.3,0.,0.):
                    s.box(0.,4.47,0.,9.45,14.4,26.52,"d1b698",WINDOW,solid=True)
                    hip(s,9.6,26.66,11.82,3.7)
    with s.at(-337.,s.earth(-337.,-94.),-94.,10.65):
        s.box(0.,6.32,-7.,42.84,18.14,48.1,"c3986b",BRICK,solid=True)
        with s.at(0.,0.,-7.):hip(s,43.,48.,15.51,8.63)
        s.box(0.,6.35,22.,46.,19.,16.8,"d7c3a3",WINDOW,solid=True)
        with s.at(0.,0.,21.):hip(s,47.,18.,15.87,5.27)
        s.box(0.,10.45,30.,21.,24.1,9.69,"dfd8c1",STONE,solid=True)
        with s.at(0.,0.,30.):hip(s,21.7,11.1,22.63,5.77,IVORY)
        for j in range(-3,4):
            s.box(j*2.81,9.17,34.95,2.23,14.82,.55,"435966",GLASS)
            s.box(j*2.81+1.32,9.26,35.15,.434,15.71,.644,"eee9d6",STONE)
        for level,width in [(17.55,24.12),(19.3,22.48),(21.13,20.18)]:
            s.box(0.,level,35.19,width,.531,.906,"af9b81")
        s.sign("建南大会堂",0.,18.49,35.72,1.27,0.,"732418")
    with s.at(-349.,0.,8.,-79.6):
        def border(r):
            return [(x*.948,z*1.1) for x,y,z in track_ring(r,0.,16)]
        s.paint(border(52.9),.121,"c8ba9e",MARK,8.)
        s.paint(border(46.9),.133,"aa563f",TRACK,8.)
        s.paint(border(36.3),.146,"607e3a",LAWN,8.)
        s.paving(0.,0.,65.8,108.,.161,"5c843c",FIELD,6.)
        for sign in [-1.,1.]:
            s.paving(sign*32.7,0.,.267,107.71,.224,"e1dac1",MARK,4.)
            s.paving(.0,sign*53.7,65.71,.279,.224,"e1dac1",MARK,4.)
        s.paving(0.,0.,65.7,.21,.215,"e1dac1",MARK,5.)
        # Stone seating follows the upper crescent and leaves the seaward
        # side open, as on the real Shangxian playing field.
        for j in range(9):
            x=47.4+1.31*j
            h=.654+j*.48
            for k in range(8):
                z=(k-3.5)*15.62
                y=s.earth(x,z)
                s.box(x,y+h*.5-.48,z,1.31,h+1.21,15.64,"cdc1a4",STONE,
                      solid=j in (0,4,8))
        for side in (-1,1):
            for k in range(18):
                def arc(q,r,y):
                    a=q*1.82
                    x=r*cos(a)
                    z=side*(46.4+r*sin(a))
                    return x,s.earth(x,z)+y,z
                for j in range(8):
                    r=47.4+1.31*j
                    a,b=k/18.,(k+1)/18.
                    y=.89+j*.49
                    quad=[arc(a,r,y),arc(a,r+1.344,y),arc(b,r+1.344,y),arc(b,r,y)]
                    s.face(quad,"cbbfaa",STONE,up=True)
                    s.face([quad[0],quad[-1],arc(b,r,y-.511),arc(a,r,y-.511)],"ae976f",STONE)
                high=[arc(a,47.4,.74),arc(a,57.87,4.3),arc(b,57.87,4.3),arc(b,47.4,.74)]
                s.solid([(x,t-4.56,z) for x,t,z in high],high)
        for j in range(20):
            z=-153.+j*15.97
            for x in [-46.,76.]:
                if abs(z)<97. or (x>0. and abs(z)<143.):continue
                banyan(s,x,z,1.71+.2*sin(j),j*13)
    return s

def furong(banyan):
    s=Site("xmu_furong","厦门大学·芙蓉湖与芙蓉楼群",24.4362,118.0962,
           source=[154987217,154987221,154987227,156166982,154987231,
                   300460808,300460812],near=1870.,far=14200.)
    # The lake edge is fitted to the public paths. Its drawing follows
    # the terrain. It is not a bathymetric or hydrodynamic survey.
    lake=[(-349.,-334.),(-340.,-372.),(-319.,-396.),(-296.,-423.),
          (-267.,-408.),(-242.,-403.),(-251.,-379.),(-261.,-376.),
          (-249.,-355.),(-222.,-350.),(-210.,-364.),(-192.,-376.),
          (-167.,-355.),(-153.,-333.),(-158.,-316.),(-181.,-288.),
          (-203.,-267.),(-229.,-263.),(-262.,-271.),(-296.,-281.),
          (-303.,-296.),(-330.,-315.)]
    # Chaikin corner cutting keeps the lake boundary inside the green belt.
    for _ in range(2):
        lake=[(x*(1.-u)+xx*u,z*(1.-u)+zz*u)
              for (x,z),(xx,zz) in zip(lake,lake[1:]+lake[:1]) for u in (.25,.75)]
    s.clearance(-243.,-329.,234.,216.)
    s.clearance(-250.,-431.,112.,93.)
    s.clearance(-306.,-232.,139.,77.)
    s.clearance(-155.,-439.,81.,93.)
    s.paint([(-348.,-446.),(-213.,-504.),(-85.,-482.),
             (-44.,-294.),(-81.,-198.),(-279.,-191.),(-401.,-310.)],.038,"4c6e3f",LAWN,13.)
    s.path(lake+[lake[0]],8.71,.098,"b9a890")
    s.paint(lake,.137,"37684e",WATER,9.)
    s.paint([(x-160.,z-323.) for x,z in loop(16.,13.,26)],.168,"bbab96",PAVING,5.)
    s.paint([(x-335.,z-365.) for x,z in loop(12.,14.,26)],.195,"cbbca7",PAVING,4.)
    for x,z,w,d,a in [(-185.,-179.,114.,12.3,-10.7),(-82.,-340.,123.,13.5,79.8),
                      (-144.,-477.,97.,13.6,21.2),(-27.,-225.,96.,15.,70.3)]:
        with s.at(x,s.earth(x,z),z,a):
            academic_block(s,w,d,3,roof_color="8c543d",raised=False)
            with s.detail():
                for v in [-.344,-.178,0.,.178,.344]:
                    s.box(w*v,5.1,-d*.5-.24,3.31,11.42,1.81,"b89072",WINDOW)
    # Green upswept canopy of the science and arts centre on the south bank.
    with s.at(-316.,s.earth(-316.,-239.),-239.,21.7):
        s.box(0.,6.31,0.,98.9,15.,40.1,"dddcd0",GLASS,solid=True)
        s.box(0.,14.37,0.,101.,17.6,40.9,"e7e3d1",WINDOW,solid=True)
        s.box(0.,22.71,0.,107.,1.11,45.7,"d8efde",CANOPY)
        for j in range(12):
            for k in range(6):
                def roof(t,u):
                    x=t*2.-1.
                    z=u*2.-1.
                    return (x*54.7,22.91+6.*x**4+12.37*(1.-abs(z))**2,z*25.4)
                x,y=j/12.,(j+1)/12.
                a,b=k/6.,(k+1)/6.
                quad=[roof(x,a),roof(y,a),roof(y,b),roof(x,b)]
                s.face(quad,"357466",TILE,up=True)
                if k==3 or k==0:s.beam(quad[0],quad[1],.438,IVORY,STONE)
                if j==0:s.beam(quad[0],quad[3],.447,IVORY)
                if j==11:s.beam(quad[1],quad[2],.447,IVORY)
                s.solid([(u1,22.58,v1) for u1,_,v1 in quad],quad)
        for j in range(13):
            s.box((j-6)*7.84,12.34,20.97,1.13,20.5,1.46,IVORY)
            s.box((j-6)*7.84,12.34,-20.97,1.13,20.5,1.46,IVORY)
    rng=Random(12147)
    for i,(a,b) in enumerate(zip(lake,lake[1:]+lake[:1])):
        if i%2 or (-315.<a[0]<-276. and a[1]<-393.):continue
        dx,dz=b[0]-a[0],b[1]-a[1]
        length=max(.01,(dx*dx+dz*dz)**.5)
        for m in (4.,11.):
            x=a[0]+m*dz/length
            z=a[1]-m*dx/length
            if abs(x+328)<38. and abs(z+380.)<31.:continue
            if abs(x+160)<17. and abs(z+323)<16.:continue
            banyan(s,x,z,rng.uniform(1.53,2.5),i+int(m))
    # Trees alongside the dormitory walks. Their interior coordinates
    # follow the lake's offsets, not a latitude-and-longitude lattice.
    for k in range(21):
        for j in (-1,1):
            a=-125.+4.132*k+3.3*j
            z=-390.+9.83*k
            banyan(s,a,z,rng.uniform(1.31,2.12),k*27+j)
    for j in range(76):
        x=rng.uniform(-275.,-109.)
        z=rng.uniform(-445.,-381.)
        if (z<-432. and x>-185.) or (x<-210. and z>-401.):continue
        banyan(s,x,z,rng.uniform(1.42,2.74),j+81)
    return s


def campus(banyan):
    return [jiageng(banyan),jiannan(banyan),furong(banyan)]
