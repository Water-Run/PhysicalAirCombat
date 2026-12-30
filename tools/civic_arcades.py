# SPDX-License-Identifier: GPL-3.0-or-later
"""Old streets and public landmarks with sloping roofs and open porches.

The interiors are original, generic visual studies, not surveys of or
instructions to enter any building. Ribs, glass, benches and colonnades
are separate from the outer walls of a nave.
"""
from math import ceil,hypot
import shapely as sp
from civic_geometry import (
    BEACON,BRICK,CANOPY,GLASS,GRID,LAMP,LOUVRE,PAVING,PLAIN,ROOF,SCREEN,STONE,
    TILE,WALL,WINDOW,band,rect,
)
ARCH_GLASS=40
GRANITE=41


def supported(s,w,d,margin=.18):
    # The whole slab is supported down to the lowest corner. Slabs do
    # not warp through slopes. Upper hall dimensions remain site-local.
    values=[s.earth(x,z) for x,z in rect(w,d)]
    low=min(-1.,min(values)-.63)
    top=max(0.,max(values))+margin
    s.box(0.,.5*(low+top),0.,w,top-low,d,"a39c87",GRANITE,roof="9d9a88",roof_style=STONE,solid=True)
    return top


def lancet(s,width,h,*,colour="b19a75",glass=True):
    """A pointed opening in the X/Y plane, viewed from negative Z."""
    radius=width*.5
    spring=h-width*.641
    vertices=[(-radius,.0),(-radius,spring)]
    for sign in (-1.,1.):
        for j in range(1 if sign<0 else 0,6):
            t=j/5. if sign<0 else 1.-j/5.
            vertices.append((sign*radius*(1.-t**1.64),spring+t*(h-spring)))
    vertices.append((radius,0.))
    if glass:
        s.face([(x,y,-.01) for x,y in vertices],"975d35",ARCH_GLASS,
               uv=vertices)
    with s.detail():
        a=(0.,.0,-.054)
        s.beam(a,(0.,h-.12,-.054),.045,colour,PLAIN)
        s.beam((-radius,spring,-.04),(radius,spring,-.04),.041,colour,PLAIN)
        for (x,y),(u,v) in zip(vertices,vertices[1:]):
            s.beam((x,y,-.072),(u,v,-.072),.083,colour,STONE)
        s.box(0.,.0,-.08,width+.23,.13,.246,colour,STONE)


def pitched(s,w,d,h,peak,paint):
    """Gabled roof, including the exposed interior soffit."""
    for sign in (-1.,1.):
        outer=sign*d*.54
        pts=[(-w*.518,h,outer),(w*.518,h,outer),(w*.518,peak,0.),(-w*.518,peak,0.)]
        low=[(x,y-.219,z)for x,y,z in pts]
        s.loft(low,pts,"76543f",BRICK,roof=paint,roof_style=TILE,solid=True)
        s.face(low,"714936",PLAIN)
        s.beam(pts[0],pts[1],.118,"a57654",PLAIN)
    s.beam((-w*.521,peak,0.),(w*.521,peak,0.),.158,"83583e",TILE)


def spire(s,w,d,height,at_y,base_x,base_z,finish):
    """Masonry belfry and a polygonal cap, clear of the central doorway."""
    size=min(w*.126,d*.286,5.98)
    wall=height*.728
    with s.at(base_x,at_y,base_z):
        s.box(0.,wall*.5,0.,size,wall,size,"96897a",GRANITE,solid=True)
        s.box(0.,wall*.737,0.,size+.42,.36,size+.42,"ded7c7",STONE)
        s.box(0.,wall-.28,0.,size+.621,.56,size+.621,"baa98f",STONE,solid=True)
        for turn in range(0,360,90):
            with s.at(angle=turn):
                s.box(0.,wall*.847,-size*.51,size*.472,wall*.148,.137,"343b39",LOUVRE)
                with s.at(0.,wall*.765,-size*.513):
                    lancet(s,size*.476,wall*.166,colour="dbd8c4",glass=False)
        s.tube(0.,wall,0.,size*.652,height*.216,finish,TILE,8,.11,solid=True)
        s.box(0.,height*.97,0.,.122,height*.065,.122,"ae9467",PLAIN,solid=True)
        s.box(0.,height*.978,0.,.146,.11,min(1.07,size*.36),"ae9467",PLAIN)


def church(s,r):
    q=r["key"]
    stone=q=="stone_church"
    basilica=q=="fanpu_church"
    w=r["w"]*.958
    d=r["d"]*(.86 if basilica else .93 if stone else .727)
    s.clearance(0.,0.,w+.48,d+.96)
    floor=supported(s,w+.61,d+.94)
    h=r["height"]
    wall=min(.538*h,d*.681)
    peak=min(.782*h,wall+d*.309)
    colour="989789" if stone else "cfbdab" if basilica else "b07a61"
    finish="5b6263" if stone else "805441" if basilica else "9b6049"
    face=GRANITE if stone else STONE if basilica else BRICK
    with s.at(y=floor):
        # Two long walls and a divided front leave a real opening.
        bays=max(5,round(w/4.94))
        for sign in (-1.,1.):
            z=sign*(d*.5-.249)
            s.box(0.,wall*.5,z,w,wall,.522,colour,face,solid=True)
            s.box(0.,wall-.29,sign*d*.5,w+.58,.492,.766,"c8b496",STONE,solid=True)
            for j in range(bays+1):
                x=w*(j/bays-.5)
                s.box(x,wall*.43,z+sign*.43,.574,wall*.874,.771,colour,face,solid=True)
                s.box(x,wall*.866,z+sign*.42,.67,.24,.89,"c7b699",STONE)
                if j==bays:continue
                centre=x+w*.5/bays
                with s.at(centre,wall*.223,sign*(d*.5+.036),180. if sign>0 else 0.):
                    lancet(s,min(1.71,w*.39/bays),wall*.593)
                if j%2==0:
                    with s.at(centre,wall*.296,sign*(d*.5-.559),0. if sign>0 else 180.):
                        lancet(s,min(1.46,w*.345/bays),wall*.51)
            x=sign*(w*.5-.27)
            if sign>0.:
                s.box(x,wall*.5,0.,.56,wall,d,"b7a78b",face,solid=True)
            else:
                entry=min(2.76,d*.2)
                for side in (-1.,1.):
                    s.box(x,wall*.5,side*(d+entry)*.25,.56,wall,(d-entry)*.5,colour,face,solid=True)
                s.box(x,(wall+3.15)*.5,0.,.56,wall-3.15,entry,colour,face,solid=True)
                for side in (-1.,1.):
                    with s.at(x-.006,1.52,side*entry*.501,side*71.):
                        s.box(.0,.0,side*entry*.25,.137,3.04,entry*.488,"6c4532",PLAIN,solid=True)
            # Closed triangular masonry at either gable.
            f=sign*w*.5
            s.face([(f,wall-.01,-d*.5),(f,wall-.01,d*.5),(f,peak-.17,0.)],colour,face)
            for side in (-1.,1.):
                s.beam((f,wall,side*d*.542),(f,peak,0.),.228,"c6b49b",STONE)
            with s.at(f+sign*.061,wall*.502,0.,-90.*sign):
                lancet(s,min(2.7,d*.23),wall*.496)
        pitched(s,w,d,wall,peak,finish)
        # Vault ties and a central passage. The aisle, altar and benches
        # remain in place while the fine frame members fade with distance.
        s.box(0.,.039,0.,w-1.,.083,min(2.13,d*.25),"854739",PLAIN)
        s.box(w*.393,.52,0.,1.49,1.04,d*.275,"916548",PLAIN,solid=True)
        s.box(w*.408,1.13,0.,1.76,.15,d*.307,"d8bb91",PLAIN)
        # A carved chancel and two inset stained-glass panels. Only
        # the side walls, benches and the actual furniture carry mass.
        far=w*.5-.68
        s.box(far,wall*.505,0.,.21,wall*.448,.19,"ab7746",PLAIN)
        s.box(far-.07,wall*.567,0.,.156,.162,min(1.77,d*.147),"b5874b",PLAIN)
        for side in (-1.,1.):
            with s.at(far-.031,wall*.244,side*d*.233,90.):
                lancet(s,min(1.48,d*.121),wall*.472,colour="a67847")
            z=side*d*.28
            s.box(far-1.08,.482,z,.74,.97,.612,"7a4e31",PLAIN,solid=True)
            s.box(far-1.08,1.02,z,.89,.157,.711,"bd9357",PLAIN)
            s.tube(far-1.08,1.1,z,.141,.286,"cdc7ac",STONE,6)
            s.box(far-1.08,1.51,z,.151,.21,.151,"ffb856",LAMP)
            with s.detail():
                s.box(w*.396,1.48,side*d*.126,.12,.597,.117,"d8c99d",PLAIN)
                s.box(w*.396,1.83,side*d*.126,.092,.169,.087,"ffbf7b",LAMP)
        for j in range(bays):
            x=w*((j+.5)/bays-.5)
            s.beam((x,wall-.67,-d*.46),(x,wall-.67,d*.46),.126,"694d38",PLAIN)
            if j%2==0:
                s.box(x,wall-1.11,0.,.061,.771,.061,"735538",PLAIN)
                s.tube(x,wall-1.68,0.,.256,.33,"f1d599",LAMP,8,.166)
                s.tube(x,wall-1.43,0.,.284,.15,"725437",PLAIN,8,.176)
            with s.detail():
                for k in (-1.,1.):
                    s.beam((x,wall-.67,k*d*.46),(x,peak-.44,0.),.134,"654833",PLAIN)
        count=max(4,int((w-8.)/1.57))
        for j in range(count):
            x=(j+.5-count*.5)*1.56
            for side in (-1.,1.):
                z=side*d*.251
                s.volume(x,.468,z,.512,.938,d*.267)
                s.box(x,.444,z,.489,.109,d*.268,"855535",PLAIN)
                s.box(x-.209,.701,z,.082,.54,d*.266,"926745",PLAIN)
                s.box(x-.19,.963,z,.11,.058,d*.268,"b58856",PLAIN)
                for end in (-1.,1.):
                    s.box(x,.232,z+end*d*.118,.339,.46,.114,"6e4832",PLAIN)
                    s.box(x-.044,.605,z+end*d*.131,.444,.337,.101,"714629",PLAIN)
    spire(s,w,d,h,floor,-w*.406,d*.321,finish)
    if basilica:spire(s,w,d,h*.875,floor,-w*.406,-d*.321,finish)
    # Descending flagstones, rather than a single detached stair prism.
    depth=-w*.5
    gap=floor-s.earth(depth-3.,0.)
    steps=max(2,min(7,ceil(gap/.212)))
    for j in range(steps):
        x=depth-(j+.5)*.39
        top=floor-.03-max(.04,gap-.04)*(j+1)/steps
        y=s.earth(x,0.)-.16
        if top-y>.05:s.box(x,(top+y)*.5,0.,.423,top-y,d*.43,"b5a896",GRANITE,solid=True)
    s.paving(0.,0.,w+.78,d+1.4,.11,"adac98",PAVING,5.)
    # The narrow path runs from the front steps to the side street.
    # Short stretches of masonry sit on the local slope, not at one
    # elevation across the whole lot.
    front=-w*.5
    s.paving(front-3.42,0.,5.93,d+.74,.16,"b9af9c",PAVING,5.)
    s.paving(front-6.59,0.,5.8,2.04,.17,"a19d93",PAVING,4.)
    s.paving(0.,d*.5+.91,w+6.42,1.73,.18,"b3ab96",PAVING,4.)
    if stone:
        from civic_sites import banyan
        for i,(x,z,scale) in enumerate(((front-4.21,-d*.44,1.54),(3.,-d*.94,1.67),
                                        (10.3,d*.93,1.26),(front-6.41,d*.43,1.29),
                                        (front-6.38,-d*1.131,1.76),(front-2.81,d*1.269,1.56))):
            banyan(s,x,z,scale,119+i*7)
        for sign in (-1.,1.):
            for j in range(7):
                x=front-6.21+3.11*j
                z=sign*(d*.5+3.53)
                y=s.earth(x,z)
                s.box(x,y+.239,z,3.13,.935,.381,"938979",GRANITE,solid=True)
                s.box(x,y+.743,z,3.13,.122,.443,"8b6e55",BRICK)
                s.box(x-1.42,y+.53,z,.49,1.59,.53,"928d82",GRANITE,solid=True)
        for k in (-1.,1.):
            x,z=front-6.6,k*1.66
            s.box(x,s.earth(x,z)+.989,z,.555,2.41,.64,"9c8e76",GRANITE,solid=True)
            s.box(x,s.earth(x,z)+2.25,z,.7,.21,.764,"695846",STONE)


def villa(s,r):
    """Masonry rows with an occupied centre and separate covered gallery."""
    w,d,h=r["w"]*.96,r["d"]*.97,r["height"]
    arcade=r["form"]=="arcade"
    levels=r.get("levels",2 if h<12.9 else 3)
    ground=supported(s,w+.07,d+.21)
    s.clearance(0.,0.,w+.374,d+.362)
    trim="d2c6ae"
    paint=("ad735b","a4583a","c79973","aaa18b")[int(4*s.seed)%4]
    red="98553c" if s.seed>.369 else "795345"
    # On a steep plot, consume the grade at the base rather than adding
    # an extra storey on the uphill side.
    wall=max(levels*2.86,h-ground-min(3.04,d*.19))
    with s.at(y=ground):
        height=wall/levels
        s.box(0.,wall*.5,d*.058,w*.934,wall,d*.808,paint,WINDOW,
              roof=red,roof_style=ROOF,solid=True)
        n=max(3,min(10,round(w/3.76)))
        for j in range(levels):
            y=j*height
            z=-d*.448
            s.box(0.,y+height-.18,z,w,.36,d*.175,trim,STONE,solid=True,floor=True)
            if j or arcade:
                s.box(0.,y+.843,-d*.506,w,.117,.184,trim,STONE)
            for k in range(n+1):
                x=(k/n-.5)*w*.956
                s.box(x,y+height*.486,z,.352,height*.975,.363,trim,STONE,solid=True)
                if k==n:continue
                mx=x+w*.478/n
                if arcade:
                    with s.at(mx,y+height*.078,z-.133):
                        lancet(s,w*.72/n,height*.85,colour="d6c5a5",glass=False)
                with s.detail():
                    for a in (-1.,1.):
                        s.box(mx+a*w*.229/n,y+.422,-d*.506,.092,.853,.109,trim,PLAIN)
                    s.box(mx,y+height*.83,-d*.349,.219,.145,.155,"edca83",LAMP)
        if arcade:
            s.box(0.,wall+.46,-d*.448,w,.92,.39,"b18e71",STONE,solid=True)
            s.box(0.,wall+1.,-d*.478,w*.56,1.21,.42,trim,STONE,solid=True)
            s.box(0.,wall+.9,0.,w*.529,1.81,d*.47,"c7b69f",LOUVRE,solid=True)
        else:
            roof_h=max(1.,min(3.1,h-ground-wall))
            upper=band(rect(w*.572,d*.085),wall+roof_h)
            eaves=band(rect(w+.87,d+1.),wall+.09)
            s.loft(eaves,upper,red,TILE,roof=red,roof_style=TILE,solid=True)
            s.beam(upper[0],upper[1],.179,"804530",TILE)
            for a,b in zip(eaves,upper):s.beam(a,b,.121,"773f2c",TILE)
        # A painted double door, side shutters and exposed brass fanlight.
        s.box(0.,1.231,-d*.352,1.85,2.44,.26,"52685f",PLAIN)
        for i in (-1.,1.):
            s.box(.641*i,1.358,-d*.365,.667,1.683,.226,"4b6264",GLASS)
        s.box(0.,2.72,-d*.352,1.79,.46,.22,"cfb881",SCREEN)


def cloister(s,r):
    """A low, supported weather canopy follows the mapped bent gallery.
    Do not fill either the aisles or the corners of the old bounding box.
    """
    from civic_complexes import prism
    poly=sp.Polygon(r["outline"])
    s.mask.append(poly)
    height=r["height"]
    low=height-1.04
    prism(s,poly,low,height,"8c4e33",BRICK,"43736a")
    for triangle in sp.get_parts(sp.constrained_delaunay_triangles(poly)):
        points=list(triangle.exterior.coords)[:-1]
        s.face(band(points,low),"8b6346",PLAIN)
    rail=list(poly.exterior.coords)
    for p,q in zip(rail,rail[1:]):
        x,z=p
        u,v=q
        length=hypot(u-x,v-z)
        if length<.15:continue
        s.beam((x,height,z),(u,height,v),.161,"daaf71",SCREEN)
        n=max(1,ceil(length/4.4))
        for i in range(n):
            t=i/n
            a,b=x+t*(u-x),z+t*(v-z)
            floor=max(-1.,s.earth(a,b)-.36)
            if low-floor<.4:continue
            s.tube(a,floor,b,.136,low-floor+.141,"935138",BRICK,6,solid=True)
            s.box(a,low-.361,b,.517,.314,.533,"b49853",STONE)


def pod(s,r):
    """A pair of three glass lanterns brackets the Shenzhen civic axis."""
    w,d,h=r["w"],r["d"],r["height"]
    s.clearance(0.,0.,w,d)
    low=min(-1.61,min(s.earth(x,z) for x,z in rect(w,d))-.36)
    podium=2.47
    s.paving(0.,0.,w+4.6,d+4.4,.314,"a5a29e",PAVING,6.)
    s.box(0.,(low+podium)*.5,0.,w,podium-low,d,"947666",GRANITE,solid=True)
    # Opal glass and steel returns, with a narrow service door in the plinth.
    s.box(0.,(h-.21+podium)*.5,0.,w*.953,h-.21-podium,d*.966,
          "9bc9d2",42,solid=True)
    for side in (-1.,1.):
        s.box(side*w*.482,(h+podium)*.5,0.,.514,h-podium,d,"486a7c",LOUVRE,solid=True)
        s.box(0.,1.26,side*d*.501,1.16,2.23,.139,"51595a",LOUVRE)
        for k in (0,1,2,3):
            s.box(0.,podium+(h-podium)*k*.25,side*d*.486,w*.951,.148,.209,"6a939e",PLAIN)
        with s.detail():
            for k in range(-4,5):
                s.box(k*w*.106,(podium+h)*.5,side*d*.482,.058,h-podium,.146,"89a9ab",PLAIN)
            for k in (-1.,1.):
                s.box(side*w*.481,(podium+h)*.5,k*d*.49,.112,h-podium,.142,"e9daae",LAMP)
    s.box(0.,h-.14,0.,w+.095,.284,d+.121,"879ba2",CANOPY,solid=True,floor=True)



BUILDERS={"church":church,"arcade":villa,"villa":villa,"cloister":cloister,"pod":pod}
