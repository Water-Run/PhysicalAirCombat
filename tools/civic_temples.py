# SPDX-License-Identifier: GPL-3.0-or-later
"""Pavilions, hexagonal pagoda and tiled halls for the strait landscape."""
from civic_geometry import (
    BRICK,CANOPY,GLASS,LAMP,LOUVRE,PAVING,
    PLAIN,ROOF,SCREEN,STONE,TILE,WINDOW,rect,
)


def tiled(s,w,d,y,rise,finish="476356",fascia="a84f34",n=6):
    """A hip roof with a raised eave, curved profile and supported ridge.

    Each facet has a corresponding thickness and a physical envelope.
    The ridge caps and tiles themselves are decorative.
    """
    # Match the same roof vertices at all four corners. Avoid collapsing
    # a contact quad into the upper ridge.
    def point(x,z,t):
        edge=abs(x*z)
        lift=rise*.24*edge**4
        h=y+rise*t*(.48+.52*t)+lift*(1.-t)**2
        return x*.5*w*(1.-.59*t),h,z*.5*d*(1.-.944*t)
    def roof_panel(a,b,c,d_):
        top=[a,b,c,d_]
        base=[(x,u-.27,z)for x,u,z in top]
        s.solid(base,top)
        s.face(top,finish,TILE,up=True)
    for side in (-1.,1.):
        for kind in range(2):
            def at(f,t):
                return point(f,side,t) if kind==0 else point(side,f,t)
            for i in range(n):
                a,b=2.*i/n-1.,2.*(i+1)/n-1.
                for t,u in ((0.,.51),(.51,1.)):
                    roof_panel(at(a,t),at(b,t),at(b,u),at(a,u))
                p,q=at(a,0.),at(b,0.)
                low=[(x,h-.42,z)for x,h,z in [p,q]]
                s.face([p,q,low[1],low[0]],fascia,BRICK)
                s.beam(p,q,.16,"c19a58",SCREEN)
                with s.detail():
                    s.beam(low[0],low[1],.119,"805132",PLAIN)
                    s.beam(at(a,.51),at(a,1.),.059,"8ea18a",TILE)
                if i in (0,n-1) and kind==0:
                    u=a if i==0 else b
                    s.beam(at(u,0.),at(u,.51),.208,"a87a4c",SCREEN)
                    s.beam(at(u,.51),at(u,1.),.22,"a87a4c",SCREEN)
                    corner=at(u,0.)
                    s.beam(corner,(corner[0]*1.03,corner[1]+.66,corner[2]*1.02),.136,"bc8d49",PLAIN)
    s.box(0.,y+rise-.13,0.,w*.432,.45,d*.065,"a98958",TILE,solid=True,floor=True)


def deck(s,w,d,y,height,wood="953e2d",stone="bba890",*,columns=5,canopy=None):
    """Meet the rising soffit without protruding from the roof tiles."""
    def reach_roof(x,z):
        if not canopy:return height
        wide,deep,eave,rise=canopy
        u=min(1.,abs(2.*x/wide))
        v=min(1.,abs(2.*z/deep))
        t=min(1.,(1.-u)/.59,(1.-v)/.944)
        edge=u*v/((1.-.59*t)*(1.-.944*t))
        tile=eave+rise*t*(.48+.52*t)+rise*.24*edge**4*(1.-t)**2
        return tile-y-.134
    if canopy:height=canopy[2]-y
    s.box(0.,y+height*.5,0.,w*.728,height,d*.626,"7e5239",
          WINDOW,roof="444640",roof_style=ROOF,solid=True)
    for face in range(4):
        with s.at(angle=face*90.):
            reach,depth=(w,d) if face%2==0 else (d,w)
            z=-depth*.43
            bays=columns if face%2==0 else max(2,round(columns*d/w))
            for j in range(bays+1):
                x=reach*.842*(j/bays-.5)
                support=reach_roof(x,z) if face%2==0 else reach_roof(z,x)
                s.box(x,y+support*.5,z,.495,support,.498,wood,PLAIN,solid=True)
                s.box(x,y+height*.884,z,1.09,height*.094,.894,"baa05f",SCREEN)
                if j<bays:
                    a=x+reach*.842/bays*.5
                    s.box(a,y+height*.849,z,reach*.843/bays,.39,.41,"315c55",SCREEN)
                    with s.detail():
                        s.box(a,y+height*.153,z-.153,reach*.841/bays,.13,.146,stone,PLAIN)
                        for k in (-1.,0.,1.):
                            s.box(a+k*reach*.25/bays,y+.42,z-.14,.117,.81,.127,stone,PLAIN)
            with s.detail():
                for i in (-1.,1.):
                    x=i*reach*.305
                    s.tube(x,y+height*.606,z-.452,.229,.664,"dd7044",LAMP,8)


def gallery(s,r):
    h,w,d=r["height"],r["w"],r["d"]
    temple=r["form"]=="temple"
    lower=min(s.earth(x,z)for x,z in rect(w,d))-1.
    s.clearance(0.,0.,w+.7,d+.7)
    # Two volumes with a public terrace between them for Red Cliff.
    floor=max(.42,max(s.earth(x,z)for x,z in rect(w*.77,d*.82))+.14)
    if h-floor<4.:floor=h*.21
    s.box(0.,(floor+lower)*.5,0.,w*.951,floor-lower,d*.94,"8d6958",BRICK,solid=True)
    stage=2 if h>15. else 1
    useful=h-floor
    span=useful/stage
    for k in range(stage):
        width=w*(1.-.143*k)
        depth=d*(1.-.185*k)
        start=floor+span*k
        deck(s,width*.958,depth*.94,start,span*.657,
             "ac4a34" if temple else "843b36",columns=4 if width>16. else 3,
             canopy=(width,depth,start+span*.657,span*.335))
        tiled(s,width,depth,start+span*.657,span*.335,
              "ad5634" if temple else "667771","b56d44",5)
        if k+1<stage:
            s.box(0.,start+span*.878,0.,width*.65,span*.28,depth*.575,
                  "78402d",LOUVRE,solid=True)
            s.box(0.,start+span-.24,0.,width*.883,.49,depth*.861,"c2b8a1",STONE,solid=True)
    s.paving(0.,0.,w+1.2,d+1.,.244,"ad9c87",PAVING,6.)


def guifeng(s,r):
    """Seven narrowing hexagonal levels and a short finial."""
    h=r["height"]
    lower=min(-1.4,min(s.earth(x,z)for x,z in rect(17.,17.))-.82)
    s.clearance(0.,0.,18.3,18.3)
    s.paving(0.,0.,19.,19.,.13,"a7957c",PAVING,6.)
    s.tube(0.,lower,0.,8.26,.56-lower,"a88e72",STONE,6,8.,solid=True)
    level=.56
    for i in range(7):
        rise=4.67-.238*i
        r0=6.55-.489*i
        r1=r0-.417
        ledge=level+rise*.803
        s.tube(0.,level,0.,r0,rise*.813,"ad8262",BRICK,6,r1,solid=True)
        s.tube(0.,ledge,0.,r1+.41,.48,"a3896e",STONE,6,r1+1.31,solid=True)
        s.tube(0.,ledge+.46,0.,r1+1.342,rise*.20,"795b46",TILE,6,r1-.12,solid=True)
        for face in range(6):
            with s.at(angle=30.+face*60.):
                z=(r0+r1)*.438
                # Each tier has inset arched openings, offset on the
                # next tier. The timber rail remains visible at distance.
                if (i+face)%2==0:
                    s.box(0.,level+rise*.349,-z,r0*.171,rise*.412,.54,"372e2a",PLAIN)
                    s.tube(0.,level+rise*.529,-z,.341,.202,"634637",BRICK,6)
                s.box(0.,ledge+.13,-z-.596,r1+.971,.164,.13,"543b2d",PLAIN)
                with s.detail():
                    for j in [-2,-1,0,1,2]:
                        x=r1*.212*j
                        s.box(x,ledge-.21,-z-.53,.137,.728,.122,"694d3a",PLAIN)
                        s.box(x,ledge-.37,-z-.41,.198,.183,.884,"805943",STONE)
                # Roof ridge over the corner, independent of the next
                # solid tier, with a small rising tile at its end.
                a=(.5*(r1+1.22),ledge+.5,-.866*(r1+1.22))
                b=(.5*(r1-.08),level+rise+.53,-.866*(r1-.08))
                s.beam(a,b,.119,"9c7151",TILE)
        level+=rise
    s.tube(0.,level,0.,3.89,2.95,"74553b",TILE,6,.79,solid=True)
    s.tube(0.,level+2.61,0.,.65,h-(level+2.61),"886b44",PLAIN,6,.17,solid=True)


def tengwang(s,r):
    s.sources.append("w529592322")
    s.clearance(0.,0.,55.9,53.8)
    s.paving(0.,0.,60.,58.,.193,"a39a8d",PAVING,11.)
    for width,bottom,top in [(52.6,-4.3,6.9),(46.1,6.9,11.9)]:
        s.box(0.,(bottom+top)*.5,0.,width,top-bottom,width*.954,"b79f8b",
              STONE,roof="bab7ac",roof_style=STONE,solid=True)
        for k in range(4):
            with s.at(angle=k*90.):
                reach=width*(.483 if k%2==0 else .506)
                for x in (-14.,-7.,0.,7.,14.):
                    s.box(x,top-2.7,-reach,2.4,4.14,.91,"784339",BRICK)
                s.box(0.,top+.38,-reach,width,.84,.48,"d6c5a9",STONE)
    for side in (-1.,1.):
        for k in range(12):
            x=side*(25.4-k*.624)
            s.box(x,5.8+k*.491,0.,1.28,1.04,9.2,"d2bba1",STONE,solid=True)
    for k in range(3):
        level=12.+k*13.1
        w=43.9-4.73*k
        d=w*.841
        s.box(0.,level-.38,0.,w,.76,d,"d4bc97",STONE,solid=True,floor=True)
        deck(s,w,d,level,7.88,columns=7,canopy=(w*1.071,d*1.091,level+7.88,3.73))
        tiled(s,w*1.071,d*1.091,level+7.88,3.73,"3a776f",n=7)
        s.box(0.,level+10.75,0.,w*.68,4.79,d*.658,"754535",WINDOW,solid=True)
        for side in (-1.,1.):
            s.box(0.,level+7.45,side*d*.439,5.14,1.61,.32,"33473c",LOUVRE)
            s.box(0.,level+7.46,side*d*.452,3.87,.655,.23,"e4be74",SCREEN)
    deck(s,26.,22.,48.7,3.4,columns=5,canopy=(29.5,26.2,52.1,5.28))
    tiled(s,29.5,26.2,52.1,5.28,"46827c",n=7)


def palace(s,r):
    s.clearance(0.,0.,134.,88.)
    s.paving(0.,0.,133.,87.,.21,"a2a295",PAVING,11.)
    s.box(0.,4.,0.,131.,17.,79.4,"d0c7b3",STONE,roof="b6ada4",roof_style=STONE,solid=True)
    s.box(0.,14.,0.,121.,6.8,55.2,"c8bea8",WINDOW,solid=True)
    for x in (-46.,46.):
        with s.at(x,0.,0.):
            tiled(s,36.,50.,16.8,5.5,"367977",n=5)
    s.box(0.,20.,0.,37.,10.1,34.5,"e3d8bf",STONE,solid=True)
    tiled(s,51.1,43.7,22.4,4.3,"488980",n=7)
    tiled(s,37.,31.,26.7,4.1,"32776e",n=6)
    for i in range(13):
        s.box((i-6)*9.7,9.,-38.8,2.4,13.,2.8,"d4cdb6",STONE)
    for sign in (-1.,1.):
        s.box(0.,9.,sign*40.,42.,8.,1.81,"71988a",GLASS)
    s.box(0.,13.4,-39.6,72.,1.3,7.1,"d5caae",CANOPY,solid=True,floor=True)


BUILDERS={"temple":gallery,"pagoda":guifeng,"tengwang":tengwang,"palace":palace}
