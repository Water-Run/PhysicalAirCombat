# SPDX-License-Identifier: GPL-3.0-or-later
"""Fuzhou public architecture with fixed, metrically placed grounds."""
from math import pi, cos, sin, tau, atan2, degrees, ceil, hypot
from random import Random
from civic_geometry import (
    Site, loop, band, PLAIN, PAVING, STONE, GLASS, WINDOW, WALL, BRICK, CANOPY, GRID, LOUVRE,
    SCREEN, ROOF, COURT, LAWN, LANE, WATER,
)
CERAMIC=28
ROOF_PANEL=29


def vault(s,length,width,h,raise_m,base_color,*,joins=5,small=False):
    """A rounded exhibition volume. Each strip of the plated roof is
    shared by the physical shell. The two glazing bands use actual arcs."""
    r=.5*width
    run=.5*(length-width)
    def oval(u):
        a=[(run+r*u*sin(t),-r*u*cos(t)) for t in (pi*j/18. for j in range(19))]
        return a+[(-x,-z) for x,z in a]
    edge=oval(.97)
    points=[(x,h,z) for x,z in edge]
    low=band(edge,-5.)
    s.loft(low,points,base_color,GLASS,solid=True,cap=False)
    # Keep the centre spans rectilinear to match the longitudinal skylight.
    # Subdivide the semicircular ends at the same stations as the walls.
    def section(t):
        return [(x,h+raise_m*cos(t*pi*.5),z) for x,z in oval(t)]
    outer=section(1.)
    s.join(points,outer,"e5e5e0",PLAIN)
    for i in range(6):
        lower=section(1.-i/6.)
        upper=section(1.-(i+1)/6.)
        s.join(lower,upper,"d4d7d9" if i>0 else "aab5ba",ROOF_PANEL,top=True)
    for k in range(len(edge)):
        j=(k+1)%len(edge)
        s.beam(points[k],points[j],.489,"bdc7c9",CANOPY)
        s.beam(outer[k],outer[j],.231,"e5ba77",SCREEN)
    # Rounded-end radial sectors plus six strips on each flank.
    for sign in [-1,1]:
        for i in range(18):
            a,b=pi*i/18,pi*(i+1)/18
            def quadrant(t,d):
                return (sign*(run+d*r*sin(t)),h+raise_m*cos(pi*.5*d),-sign*d*r*cos(t))
            top=[quadrant(a,.002),quadrant(a,1.),quadrant(b,1.),quadrant(b,.002)]
            s.solid([(x,h-.08,z) for x,_,z in top],top)
        for i in range(6):
            lo,hi=i/6.,(i+1)/6.
            top=[(x,h+raise_m*cos(pi*.5*d),sign*r*d) for x,d in
                 [(-run,lo),(run,lo),(run,hi),(-run,hi)]]
            s.solid([(x,h-.06,z) for x,_,z in top],top)
    s.box(0,h+raise_m+.055,0,length*.881,.25,2.77,"758991",GRID)
    with s.detail():
        for k in range(len(outer)):
            j=(k+1)%len(outer)
            a,b=points[k],points[j]
            n=max(1,ceil(s.distance(a,b)/6.74))
            for i in range(n):
                fraction=i/n
                x=a[0]*(1.-fraction)+b[0]*fraction
                z=a[2]*(1.-fraction)+b[2]*fraction
                y=s.earth(x,z)
                s.beam((x,y-.83,z),(x*1.002,h,z*1.02),.23,"d0d0c6",PLAIN)
        for k in range(joins):
            x=(k/(joins-1.)-.5)*run*1.89
            for sign in [-1,1]:
                for j in range(8):
                    az,bz=j/8.,(j+1)/8.
                    s.face([(x+dx,h+raise_m*cos(d*pi*.5)+.23,sign*d*r)
                            for dx,d in [(-.97,az),(.97,az),(.97,bz),(-.97,bz)]],"84959b",GRID,up=True)
        for i in range(1,5):
            poly=section(1.-i/6.)
            for k in range(len(poly)):
                s.beam(poly[k],poly[(k+1)%len(poly)],.13,"b2b6b6",CANOPY)
    if not small:
        for i in range(4):
            x=(i-1.5)*length*.18
            s.box(x,5.31,.49*width,26.7,1.01,11.1,"dfdbd3",CANOPY,solid=True,floor=True)
            for j in [-1,1]:
                s.box(x+j*10.74,2.01,width*.53,.71,6.34,.71,"cfc9b7",STONE,solid=True)


def convention(banyan,post):
    # The road and centreline axis in the local street extract is rotated
    # relative to the geographic north. Both wings share its centre.
    s=Site("strait_exhibition","福州海峡国际会展中心",26.030635,119.36080,
           base=3.41,source=[273202667,273202828,273202829,792195965,792195966],
           near=3290.,far=21300.)
    with s.at(-21.,0.,-21.,45.75):
        s.clearance(0,72.,786.,278.)
        s.clearance(0,265.,798.,204.)
        s.clearance(0,-74.,576.,112.)
        s.clearance(0,351.,557.,64.)
        s.paint([(-430.,62.),(-319.,-93.),(-87.,-130.),(86.,-130.),
                 (308.,-94.),(440.,52.),(413.,269.),(326.,339.),(-320.,339.),(-427.,270.)],
                .041,"5a733f",LAWN,13.)
        s.paving(0,116.,256.,133.,.067,"c2bbaf",COURT,9.)
        # Access lanes on the south apron and a pedestrian route to
        # the riverside concourse. The public roads on the rim remain.
        for side in (-1.,1.):
            s.path([(side*101.,156.),(side*144.,199.),(side*174.,246.),
                    (side*242.,287.),(side*281.,301.),(side*342.,279.),
                    (side*369.,230.)],9.,.072,"8e9389")
            s.path([(side*13.,159.),(side*21.,188.),(side*32.,318.),
                    (side*39.,351.)],3.,.081,"c0b5a2")
            for j in range(12):
                x=side*(72.+j*21.)
                for z in [-117.+j*.92,332.+2.8*cos(.86*j)]:
                    banyan(s,x,z,1.18+.43*sin(j*1.75),j*13)
            for j in range(9):
                z=16.8*j+188.
                banyan(s,side*29.,z,.737+.16*sin(z),j*3)
            for j in range(4):
                s.paving(side*(51.+18.*j),302.,8.6,56.,.106,"678344",LAWN,5.)
        s.paving(0.,49.,241.,11.,.109,"8e9392",PAVING,7.)
        s.paving(0.,273.,31.,176.,.087,"878580",PAVING,10.)
        s.paving(0.,77.,78.,136.,.101,"a4a8a6",PAVING,10.)
        for side in (-1,1):
            theta=51.7 if side>0 else 128.3
            with s.at(229.*side,0.,119.,theta):
                s.clearance(0,0,479.,147.)
                pad=[]
                for direction in [0.,pi]:
                    for i in range(23):
                        t=pi*(i/22.-.5)+direction
                        pad.append((151.*cos(direction)+93.*cos(t),87.*sin(t)))
                s.paint(pad,.084,"939997",PAVING,8.)
                s.path([(-177.,side*69.),(0.,side*68.),(174.,side*70.)],5.7,.095,"868f91")
                for j in range(7):
                    u=-168.+j*53.2
                    banyan(s,u,-side*89.,.789+.271*cos(j*.43),int(j*side))
                vault(s,453.,127.,17.9,11.1,"74909e",joins=5)
                # Two covered connectors link the satellite hall to the
                # main building on the side away from the central square.
                for x in (-67.,67.):
                    s.box(x,9.,-side*75.,13.,5.6,52.5,"8aa4b7",GLASS,roof="d1d5d4",solid=True,floor=True)
                with s.at(9.,-2.,-121.*side):
                    s.clearance(0,0,275.,83.)
                    vault(s,263.,72.,14.21,5.32,"6a8289",joins=3,small=True)
                for x in range(-192,196,24):
                    post(s,x,side*72.,7.66,-90.*side)
            s.paving(92.*side,224.,111.,81.,.091,"495452",LANE)
            s.paving(157.*side,311.,179.,51.,.095,"525653",LANE)
            for j in range(6):
                column=side*(46.+j*18.)
                s.paving(column,224.,3.7,76.,.126,"65774b",LAWN)
                for k in range(4):
                    banyan(s,column,201.+k*13.,.953+.236*cos(j*k),j*20+k)
            for i in range(20):
                x=side*(49.+11.*i)
                banyan(s,x,279.+.59*i,1.31+.43*sin(i*1.42),i*41)
                banyan(s,x,340.-i*.45,1.16+.24*cos(i*1.73),i*22)
        # Central meeting hall and roof terrace. Its two nested curves
        # differ from the rounded rectilinear exhibition roofs.
        with s.at(0.,0.,4.):
            s.clearance(0,0,212.,116.)
            outer=loop(102.,54.,60)
            crest=loop(97.,51.,60)
            s.loft(band(outer,-4.),band(outer,25.),"768d95",GLASS,cap=False,solid=True)
            s.loft(band(outer,25.),band(crest,31.),"557487",LOUVRE,cap=True,roof="858a91",solid=True)
            for i in range(60):
                j=(i+1)%60
                a,b=outer[i],outer[j]
                s.beam((a[0],24.81,a[1]),(b[0],24.81,b[1]),.25,"acceeb",SCREEN)
            s.sign("福 州 海 峡 国 际 会 展 中 心",0.,17.,54.89,3.45,0.,"f1ddaf")
            for j in range(9):
                r=.885-j*.087
                step=1.01-j*.053
                low=31.+j*step
                outer=[(x-10.,low,z+4.) for x,z in loop(94.*r,48.*r,36)]
                inner=[(x-10.,31.+(j+1)*(step-.053),z+4.)for x,z in loop(94.*(r-.087),48.*(r-.087),36)]
                s.join(outer,inner,"e0e4e6",CANOPY,top=True)
            s.face(inner,"b9c8ce",ROOF_PANEL,up=True)
        for x in range(-74,79,15):
            s.paving(x,106.,1.24,97.,.149,"9d9690",PAVING,6.)
    return s


def bezier(a,b,c,d,t):
    u=1.-t
    return tuple(u**3*x+3.*u*u*t*y+3.*u*t*t*z+t**3*w for x,y,z,w in zip(a,b,c,d))


# Cubic fits to the two boundaries of each mapped petal. The last
# three form the river terrace and are lower than the principal halls.
PETALS=[
    ((-9,-89),(-75,-172),(10,-130),(-28,-199),(-45,-100),(-75,-133),23.6),
    ((-12,-28),(-171,-75),(-62,20),(-149,-15),(-23,-97),(-132,-147),40.3),
    ((7,13),(-82,61),(-28,-22),(-99,10),(-5,49),(-44,77),28.2),
    ((79,79),(16,188),(23,68),(-32,146),(88,124),(63,177),23.3),
    ((118,74),(132,200),(75,100),(74,193),(148,108),(162,161),22.3),
    ((97,-57),(97,-105),(87,-71),(85,-91),(115,-66),(118,-97),7.8),
    ((121,-34),(157,-69),(116,-54),(138,-74),(141,-27),(161,-49),7.1),
    ((132,27),(205,34),(152,42),(183,48),(138,-15),(205,-6),8.7)]


def petal(s,definition,small):
    a,b,c,d,e,f,h=definition
    length=hypot(a[0]-b[0],a[1]-b[1])
    soffit=.214*h if not small else h*.39
    steps=24 if not small else 14
    def station(t,u):
        left=bezier(a,c,d,b,t)
        right=bezier(a,e,f,b,t)
        return left[0]+(right[0]-left[0])*u,left[1]+(right[1]-left[1])*u
    def roof(t,u):
        x,z=station(t,u)
        rise=sin(pi*t)*(.18+.08*sin(pi*u)-.113*u)
        return x,h*(.784+rise+.09*(t-.5)),z
    def end(t,side,y):
        x,z=station(t,side)
        u,v=station(t,.5)
        f=1.-.124*(1.-y/h)
        return x*f+u*(1.-f),y,z*f+v*(1.-f)
    for i in range(steps):
        p=.001+.998*i/steps
        q=.001+.998*(i+1)/steps
        for side in (0.,1.):
            a0,a1=roof(p,side),roof(q,side)
            b0,b1=end(p,side,soffit),end(q,side,soffit)
            c0,c1=end(p,side,-4.),end(q,side,-4.)
            v=[b0,a0,a1,b1]
            if side:v.reverse()
            uv=[(p*length,0.),(p*length,a0[1]-soffit),(q*length,a1[1]-soffit),(q*length,0.)]
            if side:uv.reverse()
            s.face(v,"d6a373" if small else "eeeae0",CERAMIC,uv=uv)
            s.face([c0,b0,b1,c1],"7696aa",GLASS)
            s.beam(a0,a1,.31,"e0e6da",CANOPY)
            s.beam(b0,b1,.197,"f8c07f",SCREEN)
            with s.detail():
                if i%2==0:s.beam(b0,a0,.117,"efe8da",PLAIN)
                for k in range(1,4):
                    r=p+(q-p)*k/4.
                    s.beam(end(r,side,soffit),roof(r,side),.085,"f1ede3",PLAIN)
        for j in range(5):
            u,v=j*.2,(j+1)*.2
            quad=[roof(p,u),roof(q,u),roof(q,v),roof(p,v)]
            s.face(quad,"c08868" if small else "dce1e0",ROOF_PANEL,up=True)
            if j in [1,4]:
                s.beam(quad[0],quad[1],.17,"8fa4b5" if not small else "966344",CANOPY)
        top=[roof(p,0.),roof(q,0.),roof(q,1.),roof(p,1.)]
        base=[end(p,0.,-4.),end(q,0.,-4.),end(q,1.,-4.),end(p,1.,-4.)]
        s.solid(base,top)


def culture(banyan,post):
    s=Site("strait_culture","福州海峡文化艺术中心",25.999265,119.4133476,
           source=[1547649656,1547649659,1547649660,1547649661,1547649662,
                   1547649663,1547649666,1547649667,1547649668],near=2850.,far=18700.)
    s.clearance(-25,0,345.,421.)
    s.clearance(155,-23,115.,192.)
    s.paint([(-189,-85),(-109,-158),(-47,-216),(102,-134),(227,25),
             (211,161),(133,225),(-24,205),(-147,92)],.06,"597043",LAWN)
    s.paint([(-63,-181),(29,-137),(77,-94),(100,-123),(135,-85),
             (165,-70),(221,33),(168,55),(138,89),(180,149),(174,205),
             (74,159),(35,75),(-56,84),(-41,-16),(-115,-65)],.104,"c6c5b8",COURT,6.3)
    banks=[
        ((-47.,166.),(-81.,155.),(-76.,121.),(-51.,91.)),
        ((-51.,91.),(-42.,72.),(-10.,51.),(-7.,44.)),
        ((-7.,44.),(-1.,30.),(26.,41.),(30.,56.)),
        ((30.,56.),(27.,86.),(-9.,97.),(-12.,125.)),
        ((-12.,125.),(-23.,148.),(-2.,193.),(-47.,166.))]
    water=[bezier(a,b,c,d,k/14.) for a,b,c,d in banks for k in range(14)]
    s.path(water+[water[0]],7.36,.117,"acb4af")
    s.paint(water,.126,"365f67",WATER,6.)
    s.path([(-48.,-189.),(-80.,-181.),(-119.,-124.),(-182.,-88.),(-149.,-20.),
            (-96.,-8.),(-81.,29.),(-92.,77.),(-102.,117.),(-56.,173.),
            (-29.,204.),(22.,205.),(72.,160.),(128.,217.),(175.,132.)],
           4.94,.112,"a4a59c")
    s.path([(-129.,17.),(-119.,53.),(-112.,82.),(-78.,99.),(-47.,89.),
            (-37.,77.),(-9.,58.),(26.,44.),(74.,83.)],5.21,.113,"bfb9a9")
    s.path([(97.,7.),(193.,44.),(187.,78.),(191.,120.),
            (177.,171.),(147.,201.)],5.8,.114,"bdbeb4")
    # Radiating planting beds around the five main petals.
    rng=Random(9217)
    for cx,cz,r1,r2 in [(-93.,30.,9.,30.),(-117.,45.,12.,37.),(-27.,-145.,9.,28.),
            (-130.,-115.,11.,23.),(85.,163.,9.,26.),(164.,130.,7.,39.),
            (75.,49.,12.,10.),(-44.,184.,18.,8.),(54.,-99.,17.,10.)]:
        for k in range(9):
            a=tau*k/9.
            banyan(s,cx+r1*cos(a),cz+r2*sin(a),rng.uniform(.62,1.18),k+109)
    for j,row in enumerate(PETALS):petal(s,row,j>=5)
    spine=[(-50.,-188.),(1.,-151.),(16.,-125.),(14.,-64.),(22.,-12.),
           (37.,22.),(63.,48.),(106.,63.),(145.,93.),(162.,136.),(158.,186.)]
    for a,b in zip(spine,spine[1:]):
        x,z=a
        xx,zz=b
        l=hypot(x-xx,z-zz)
        with s.at((x+xx)*.5,0.,(z+zz)*.5,degrees(atan2(zz-z,xx-x))):
            s.box(0.,2.8,0.,l+3.,11.2,16.7,"a4b2ad",GLASS,roof="d1c5a2",solid=True)
            for side in (-1.,1.):
                s.box(0.,8.98,side*8.,l+1.,1.23,.21,"ccd4d3",GLASS)
                s.box(0.,9.56,side*8.,l+1.,.13,.18,"e2be79",SCREEN)
    # Step down toward the river, with the amber public terrace between
    # the high white halls and the smaller, oxidised-copper pavilions.
    for j in range(9):
        with s.at(57.+j*2.52,0.,-34.+j*.44,21.):
            s.box(0.,5.8-j*.593,-.0,2.81,.81,37.51,"acb2ad",STONE)
    for j in range(16):
        t=tau*j/16.
        x=85.+cos(t)*26.
        z=-27.+sin(t)*26.
        s.tube(x,.12,z,1.58,.39,"a2867d",n=12)
        if j%2==0:post(s,x,z,4.7)
    s.disk(85.,2.659,-27.,11.3,11.3,"8faaa6",CANOPY)
    s.tube(85.,-.9,-27.,8.98,3.74,"a99376",STONE,24,6.57,True)
    for j in range(41):
        a=2.01+j*.054
        x=177.*cos(a)
        z=185.*sin(a)
        if -124.<z<-25. or abs(x)<52.:continue
        banyan(s,x,z,.733+.19*cos(j*.7),j)
        if j%5==0:post(s,x+3.2,z)
    return s

def provincial_library(banyan,post):
    # Main front on Hudong Road. Three curved gables above the recessed
    # reading-room bands, projecting rounded entrance and rear annex.
    s=Site("fj_library","福建省图书馆",26.096638,119.308016,source=[1588226915],
           near=1860.,far=13800.)
    s.clearance(0,0,128.,128.)
    s.paving(-3.,-10.,119.,118.,.048,"608150",LAWN,6.2)
    with s.at(-1.,0.,-1.,-3.):
        s.paving(-15.,-51.,78.,43.,.138,"ae9a82",COURT,5.3)
        for x,z,w,d,h in [(-22.,3.,74.,70.,21.4),(39.,-12.,34.,29.,21.4),
                          (45.,-41.,31.,34.,21.4),(14.,46.,61.,26.,16.8)]:
            s.box(x,(h-6.)*.5,z,w,h+6.,d,"d7c9b4",WINDOW,roof="8d8a7f",roof_style=ROOF,solid=True)
            for y in [4.1,8.7,13.2,17.7,21.3]:
                if y>h:break
                s.box(x,y,z,w+.45,.449,d+.41,"e2d2b8",STONE)
            with s.detail():
                for k in range(2):
                    s.box(x+(k-.5)*.41*w,h+.68,z,w*.183,1.36,d*.21,"999990",LOUVRE)
        with s.at(-12.,0.,-31.7,180.):
            for x,w,h in [(-31.9,22.3,21.6),(0.,41.4,24.1),(32.,22.5,21.6)]:
                s.box(x,10.,.1,w-1.,22.,2.29,"c2b3a1",WINDOW)
                for j in range(12):
                    a,b=2.*j/12.-1.,2.*(j+1)/12.-1.
                    u,v=x+a*w*.5,x+b*w*.5
                    t1,t2=h+2.9*a*a,h+2.9*b*b
                    s.face([(u,h-3.36,2.25),(v,h-3.36,2.25),(v,t2,2.25),(u,t1,2.25)],"eee4d0",WALL)
                    s.face([(u,t1,2.25),(v,t2,2.25),(v,h-.45,-2.49),(u,h-.45,-2.49)],
                           "cec8bc",WALL,up=True)
                    s.beam((u,t1,2.42),(v,t2,2.42),.183,"f9c582",SCREEN)
                for j in range(4):
                    s.box(x,4.52*j+3.65,1.56,w,.67,.71,"d8c6ad",STONE)
                for side in [-1.,1.]:
                    s.box(x+side*(w*.5-.49),10.42,1.811,.94,20.93,1.37,"9e6949",BRICK)
                    s.box(x+side*(w*.5-.49),10.42,2.52,.165,19.85,.115,"efc67c",SCREEN)
            arc=[(19.1*sin(t),9.4*cos(t)) for t in [-pi*.5+j*pi/20. for j in range(21)]]
            s.loft(band(arc,-3.),band(arc,14.64),"d7c6ac",STONE,roof="a99d8e")
            s.volume(0,6.7,3.94,32.8,16.04,7.85)
            for k in range(20):
                a,b=arc[k],arc[k+1]
                for y in [3.96,6.2,8.46,10.62,12.9,14.81]:
                    s.beam((a[0],y,a[1]),(b[0],y,b[1]),.128,"e3b177" if y==14.81 else "a5987d",
                           SCREEN if y==14.81 else STONE)
                if k%2 and 2<k<18:
                    s.box(a[0],13.77,a[1],.752,1.,.347,"413d34")
            for x in [-13.7,-9.3,9.3,13.7]:
                depth=9.4*max(.01,1.-(x/19.1)**2)**.5
                s.box(x,1.63,depth,3.37,4.65,.514,"596b70",GLASS)
                s.box(x,5.04,depth,3.37,1.64,.514,"ac6544",GRID)
            s.box(0.,2.56,9.486,8.46,6.43,.49,"453b35",GLASS)
            for k in [-3.,-1.,1.,3.]:
                s.box(k,1.87,9.838,1.93,3.74,.235,"94a491",GLASS)
            for j in range(16):
                a,b=pi*j/16,pi*(j+1)/16
                s.beam((3.46*cos(a),3.4+2.6*sin(a),10.),
                       (3.46*cos(b),3.4+2.6*sin(b),10.),.327,"9f251a")
            s.box(0.,7.83,9.57,12.3,2.03,.31,"27343a")
            s.sign("福建省图书馆",0.,7.81,9.78,1.54,0.,"f5d389")
        for i in range(9):
            x=-53.+i*11.6
            if -22.<x<-3.:continue
            banyan(s,x,-56.,1.26+.18*(i%4),i*7)
            post(s,x+2.67,-62.,4.67)
        for j in range(8):banyan(s,-58.,-39.+12.2*j,1.12+.13*(j%4),j)
        s.path([(-16.,-64.),(7.,-57.),(22.,-45.),(21.,-38.)],4.26,.143,"d0cab8")
    return s
