# SPDX-License-Identifier: GPL-3.0-or-later
"""Regional civic forms from public building outlines and running tracks.

OSM points, footprints, orientation and, when present, surveyed heights are
kept in data/city/civic-plans.json. The floor plans, roof construction and
building materials are estimates. A manually modelled compound takes priority.
"""
from math import cos, sin, pi, ceil
from collections import Counter
import json

import numpy as np
import shapely as sp

from civic_geometry import CITY, Site, scales, OFFICE, TILE, ROOF, WINDOW, PLAIN, PAVING, STONE, LOUVRE, LAWN, MARK, FIELD, TRACK


def ellipse(w,d):
    r=d*.5
    line=w*.5-r
    return [(line*side+r*cos(pi*j/18.+angle),r*sin(pi*j/18.+angle))
            for angle,side in [(-pi*.5,1.),(pi*.5,-1.)] for j in range(19)]


def pitch(s,w,d):
    # The outer straight and the bends have the same length on the
    # inner lines. No infield seating is inferred from a running track.
    for step,tone,style in [(0.,"aa583e",TRACK),(2.15,"588243",FIELD)]:
        pad=step*min(w*.051,d*.084)
        s.paint(ellipse(w-pad,d-pad),step,tone,style,13.)
    with s.detail():
        for k in range(5):
            offset=.8+min(w*.051,d*.084)*k*.46
            rim=ellipse(w-offset,d-offset)
            # Keep the lines coplanar with the lane surface. Height codes
            # use the same terrain reprojection as the stadium pavement.
            for i,a in enumerate(rim):
                b=rim[(i+1)%len(rim)]
                ud,vd=b[0]-a[0],b[1]-a[1]
                n=.082/max(1.e-3,(ud*ud+vd*vd)**.5)
                s.face([(x+sign*n*vd,.143,z-sign*n*ud)
                        for (x,z),sign in ((a,-1.),(b,-1.),(b,1.),(a,1.))],"f1d8b5",MARK,up=True)
        fx,fz=min(w*.56,102.),min(d*.53,62.)
        for x in (-fx*.5,0.,fx*.5):s.paving(x,0,.17,fz,4,"eee9d1",MARK)
        for z in (-fz*.5,fz*.5):s.paving(0,z,fx,.18,4,"eee9d1",MARK)
    s.clearance(0.,0.,w*.96,d*.94)


def arch(s,w,d,y,rise,paint):
    # Profile in the short section of the building. Roof panels share
    # vertices along the span and contact envelopes use the same breaks.
    n=8
    for i in range(n):
        z0,z1=d*(i/n-.5),d*((i+1)/n-.5)
        y0,y1=y+rise*(1.-(2.*z0/d)**2),y+rise*(1.-(2.*z1/d)**2)
        x=w*.5
        upper=[(-x,y0,z0),(x,y0,z0),(x,y1,z1),(-x,y1,z1)]
        lower=[(a,y-.34,b)for a,_,b in upper]
        s.loft(lower,upper,"87969b",LOUVRE,roof=paint,roof_style=ROOF,solid=True)
    with s.detail():
        for u in [-.38,-.19,0.,.19,.38]:
            s.box(0.,y+rise*(1.-(2.*u)**2)+.11,u*d,w*.94,.29,.72,"598496",WINDOW)


def public_hall(s,r):
    w,d,h=r["w"],r["d"],r["height"]
    floor=min(-.83,r["low"]-.5)
    hall=r["group"] in ("hall","port","expo","bus")
    roof_rise=min(6.,h*.28,d*.09)
    top=max(4.2,h-roof_rise)
    s.box(0.,(floor+top)*.5,0.,w*.956,top-floor,d*.938,"667c83",OFFICE,roof="9f9d95",solid=True)
    arch(s,w,d,top,roof_rise,"a4b2ba" if hall else "b3b9b9")
    if r["group"] in ("rail","bus","port"):
        # Retain the mapped footprint. A shallow covered walkway spans
        # the central doors. It follows the station facade, not the track.
        s.paving(0.,0.,w*1.026,d*1.045,.1,"aaada7")
        for side in (-1,1):
            s.box(.0,top*.55,d*.472*side,w*.68,.71,min(6.5,.125*d),"a9aaa2",ROOF)
            for i in range(-3,4):
                s.box(w*.105*i,top*.267,d*.486*side,.81,top*.536,1.03,"babbba",PLAIN)
    n=max(4,min(18,round(w/9.)))
    with s.detail():
        for side in [-1,1]:
            for i in range(n+1):
                x=w*.935*(i/n-.5)
                s.box(x,top*.49,side*d*.471,.52,top+.6,.56,"d5d3c8",PLAIN)
            s.box(0.,top*.42,side*d*.479,w*.78,.61,1.62,"999b94",ROOF)
        if len(r["name"])<=14 and w>42.:
            # No invented signs on unsigned or anonymous buildings.
            s.sign(r["name"],0.,top*.73,d*.481,min(2.6,top*.156),0.,"d03c25")
    s.clearance(0,0,w,d)


def wings(s,r):
    w,d,h=r["w"],r["d"],r["height"]
    group=r["group"]
    floor=min(-1.36,r["low"]-.82)
    vertical=group in ("medical","tower")
    east=group=="library" or "圖書" in r["name"]
    podium=min(8.,h*.336)
    core= .78 if vertical and h>23. else .91
    wall="c1c9c3" if group=="medical" else "5b7e8f" if group=="tower" else "d7d1bd" if east else "c4b89f"
    detail="7398a0" if group=="medical" else "d6d4c8" if group=="tower" else "934b35" if r["lat"]<25.8 else "796859"
    s.box(0.,(floor+podium)*.5,0.,w,podium-floor,d,detail,OFFICE if vertical else WINDOW,
          roof="a29f94",roof_style=ROOF,solid=True)
    cw,cd=w*core,d*(.84 if vertical else .94)
    s.box(0.,(podium+h)*.5-.35,0.,cw,h-podium-.7,cd,wall,OFFICE if vertical else WINDOW,
          roof="a3a199",solid=True)
    s.box(0.,h-.35,0.,cw+.38,.7,cd+.37,wall,PLAIN,roof="a5a096",roof_style=ROOF,solid=True)
    s.box(-cw*.279,h+.83,0.,min(11.,cw*.21),1.66,min(8.,cd*.34),detail,LOUVRE,solid=True)
    with s.detail():
        for sign in [-1,1]:
            s.box(cw*.326,h+.6,sign*cd*.213,min(5.,w*.137),1.16,min(d*.16,3.4),"707a75",LOUVRE)
            if group=="education":
                for i in range(1,max(1,round(h/3.64))):
                    s.box(0.,min(h-.3,i*3.64),sign*cd*.5,cw*.98,.27,1.13,"e5dfcf",PLAIN)
            if vertical:
                for x in (-.435,-.22,.22,.435):
                    s.box(x*cw,(podium+h)*.5,sign*cd*.492,min(2.71,w*.057),h-podium,1.62,detail,PLAIN)
        s.box(.0,podium*.86,d*.493,w*.34,.437,2.19,"596962",LOUVRE)
        if group=="medical" and w>33.:
            s.box(0.,podium*.72,d*.514,w*.31,.232,.39,"4e9ba9",PLAIN)
        if group=="education" and d<34. and r["lat"]<25.8 and r["lon"]<120.1:
            x=cw*.5
            for sign in [-1,1]:
                s.face([(-x,h+.11,sign*cd*.47),(x,h+.11,sign*cd*.47),
                        (x,h+1.42,0.),(-x,h+1.42,0.)],"984331",TILE,up=True)
    s.clearance(0.,0.,w,d)


def civic(s,r):
    w,d,h=r["w"],r["d"],r["height"]
    floor=min(-1.31,r["low"]-.55)
    podium=max(h*.51,h-6.1)
    s.box(0.,(podium+floor)*.5,0.,w*.952,podium-floor,d*.929,"637578",WINDOW,solid=True)
    s.box(0.,(h+podium)*.5,0.,w,h-podium,d,"bebcb4",STONE,roof="aaa7a1",roof_style=ROOF,solid=True)
    with s.detail():
        n=min(25,max(8,ceil(w/5.1)))
        for i in range(n):
            x=w*.935*((i+.5)/n-.5)
            s.box(x,(h+podium)*.5,d*.502,.38,h-podium,.39,"9d9385",LOUVRE)
        for side in [-1,1]:
            s.box(0.,h+.28,d*.157*side,w*.584,.47,min(3.,d*.138),"7c9198",WINDOW)
        s.box(0.,h*.48,d*.481,w*.49,.45,1.79,"dedbcd",PLAIN)
    s.clearance(0.,0.,w,d)


def hip(s,x,y,z,w,d,rise,tone):
    # Hip and gable roof, fascia and raised clay ridge.
    with s.at(x,y,z):
        crest=max(w*.41,w-1.48*d)*.5
        for sign in [-1,1]:
            s.face([(-w*.5,0.,sign*d*.5),(w*.5,0.,sign*d*.5),
                    (crest,rise*.74,sign*d*.12),(-crest,rise*.74,sign*d*.12)],tone,TILE,up=True)
            s.face([(-crest,rise*.74,sign*d*.12),(crest,rise*.74,sign*d*.12),
                    (crest,rise,0.),(-crest,rise,0.)],tone,TILE,up=True)
            s.face([(w*.5*sign,0.,-d*.5),(w*.5*sign,0.,d*.5),
                    (crest*sign,rise*.74,d*.12),(crest*sign,rise*.74,-d*.12)],tone,TILE,up=True)
            s.face([(crest*sign,rise*.74,-d*.12),(crest*sign,rise,0.),
                    (crest*sign,rise*.74,d*.12)],"e6d3ab")
        s.box(0.,rise,0.,crest*2.+.91,.31,.31,"a9432c",TILE)
        s.volume(0.,.32*rise,0.,w*.87,rise*.64,d*.81)
        with s.detail():
            for side in [-1,1]:
                s.beam((side*crest,rise,0.),(side*(crest+1.3),rise+1.1,0.),.19,"9d4227",TILE)
                for b in [-1,1]:
                    s.beam((side*crest,rise*.74,b*d*.12),(side*w*.5,0.,b*d*.5),.132,"ad472b",TILE)


def jimei(s,r):
    # TJAD: red brick wings around the glazed 37 m circular atrium.
    # Roof division, ridge heights and the outer arcade are visual fits.
    w,d=r["w"],r["d"]
    s.clearance(0.,0.,w,d)
    s.paving(0.,0.,w,d,.18,"b9aea1")
    s.box(0.,.0,0.,w*.962,6.5,d*.961,"ac7859",WINDOW,roof="c1afa0",solid=True)
    s.box(0.,9.,0.,w*.664,13.1,d*.67,"953c2d",WINDOW,roof="b7a894",solid=True)
    for sign in [-1,1]:
        for side in [-1,1]:
            x,z=w*.389*sign,d*.377*side
            s.box(x,9.15,z,w*.177,16.3,d*.208,"a64c37",WINDOW,
                  roof="d8c2a8",solid=True)
            hip(s,x,17.33,z,w*.19,d*.216,5.94,"a74837")
        for turn in (0.,90.):
            with s.at(angle=turn):
                z=sign*d*.371
                s.box(0.,8.81,z,w*.601,13.4,d*.19,"9b422f",WINDOW,solid=True)
                hip(s,0.,15.61,z,w*.628,d*.212,5.43,"a1432a")
                s.box(0.,9.71,z,w*.24,16.5,d*.228,"b45838",WINDOW,solid=True)
                hip(s,0.,18.06,z,w*.27,d*.229,6.49,"a24128")
                with s.detail():
                    for k in range(-8,9):
                        s.box(k*w*.034,8.55,sign*d*.46,1.26,14.,1.35,"e6d6ba",PLAIN)
                    for level in range(4):
                        s.box(0.,4.+level*3.72,z,w*.623,.36,d*.202,"dac69e",PLAIN)
    s.tube(0.,15.62,0.,19.22,.79,"d4cab6",PLAIN,40,solid=True)
    # Low crown with a separately visible oculus. The facets share
    # ring vertices, avoiding the central pinhole of overlapping boxes.
    def at(a,q):
        return (18.5*cos(a)*q,16.02+4.12*(1.-q*q),18.5*sin(a)*q)
    for k in range(40):
        a,b=2*pi*k/40,2*pi*(k+1)/40
        for u,v in [(.02,.32),(.32,.67),(.67,1.)]:
            s.face([at(a,u),at(b,u),at(b,v),at(a,v)],"649197",ROOF,up=True)
            with s.detail():s.beam(at(a,u),at(a,v),.111,"d2d2c6",PLAIN)
    s.disk(0.,20.144,0.,.58,.58,"d5e1e1",ROOF,20)
    s.volume(0.,17.74,0.,19.6,3.72,19.6)


def quadrangle(s,r):
    # A large outline tagged as a school/hospital can be the whole
    # campus. Keep its yard open. Do not fill it with a single cuboid.
    w,d,h=r["w"],r["d"],r["height"]
    s.clearance(0.,0.,w,d)
    s.paving(0.,0.,w*.995,d*.995,.12,"b4b29c")
    narrow=min(17.4,d*.222)
    colored=r["lat"]<25.8 and r["lon"]<120.21
    for i in [-1,1]:
        x=(w*.053*i)
        height=h if i<0 else max(6.6,h*.788)
        z=i*(d*.469-narrow*.5)
        s.box(x,(height-3.)*.5,z,w*.817,height+3.,narrow,"ded3b1" if colored else "c5cccb",WINDOW,solid=True)
        if colored:hip(s,x,height+.02,z,w*.83,narrow*1.05,2.67,"ad4633")
        else:
            s.box(x,height+.04,z,w*.83,.36,narrow*1.05,"949995",ROOF)
            s.box(x-w*.263,height+1.06,z,6.3,2.11,narrow*.446,"acaeaa",PLAIN,solid=True)
        with s.detail():
            for k in range(1,ceil(height/3.8)):
                s.box(x,k*3.72,z-i*narrow*.484,w*.817,.31,2.41,"ece0c9")
            for k in range(-3,4):
                s.box(x+k*.118*w,height*.5,z-i*narrow*.5,.45,height,1.25,"b6a795")
    s.box(-w*.394,h*.211,.0,w*.071,h*.43,d-1.92*narrow,"b9a586",WINDOW,solid=True)
    s.paving(.052*w,0.,.67*w,d*.398,.2,"649249",LAWN)
    if d>55 and w>44:
        s.paving(.08*w,0.,27.,15.,.3,"448b90",FIELD)
        for length in [-12.,0.,12.]:s.paving(.08*w+length,0.,.21,12.,.4,"ece7cb",MARK)
        for edge in [-6.,6.]:s.paving(.08*w,edge,24.,.21,.4,"ece7cb",MARK)


def region_sites(authored):
    from rail_building_levels import hidden
    underground={oid for region in hidden(CITY).values() for oid in region.values()}
    exclusions=[]
    for g in authored:
        for poly in g.mask:
            exclusions.append(sp.transform(poly,lambda v:v/[g.east,-g.north]+[g.lon,g.lat]))
    tree=sp.STRtree(exclusions)
    counts=Counter()
    result=[]
    for r in json.loads((CITY/"civic-plans.json").read_text("utf8")):
        if r["id"] in underground:continue
        k=r["group"]
        e,n=scales(r["lat"])
        search=sp.Point(r["lon"],r["lat"]).buffer(.56*np.hypot(r["w"],r["d"])/min(e,n))
        if len(tree.query(search,predicate="intersects")):continue
        site=Site("regional_"+r["id"],r["name"] or "运动场",r["lat"],r["lon"],
                  source=[r["id"]],near=1700. if k=="oval" else 2400.,
                  far=7700. if k=="oval" else 13000. if r["height"]<72. else 21900.)
        with site.at(angle=r["angle"]):
            if r["id"]=="w1035578483":jimei(site,r)
            elif k=="education" and r["d"]>37. and r["evidence"]=="estimate":quadrangle(site,r)
            elif k=="oval":pitch(site,r["w"],r["d"])
            elif k in ("rail","port","bus","hall","expo"):public_hall(site,r)
            elif k in ("education","medical","tower","library"):wings(site,r)
            else:civic(site,r)
        counts[k]+=1
        result.append(site)
    print("Public facility cells",dict(counts),flush=True)
    return result
