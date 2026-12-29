# SPDX-License-Identifier: GPL-3.0-or-later
"""Regional community layouts, fitted within mapped residential parcels."""
from math import cos, sin, radians, hypot
from pathlib import Path
from random import Random
import json
import shapely as sp

from civic_geometry import (
    Site, band, rect, SCREEN, RESIDENCE, CANOPY, ROOF, LOUVRE, TILE, LAWN, PAVING, COURT, ROOT,
)

# Finish pairs are shared by a development. Wall details and occupancy
# remain independent across units through the per-building random seed.
FINISH=[
    ("d5b389","785543"),("e6cead","967653"),("ded8c3","725449"),
    ("c7c5b2","754e38"),("e3e5df","596a70"),("cdcdc2","887267"),
    ("d2d4c8","64706b"),("d7dccb","7a6a5e"),("d1c1ab","926451"),
]
STONE_DECK=31
PANEL=32
PROJECT=Path(__file__).with_name("estates.json")


def slab(s,key,levels,w,d,style,palette):
    old=style=="walkup"
    high=style=="tower"
    height=1.16+levels*(2.956 if old else 3.065)
    shell,side=palette
    s.seed=((key*32479)%14413)/14413.
    # Dimensions describe one continuous block. Projecting balcony edges
    # and shading fins remain inside its surveyed setback envelope.
    s.volume(0,height*.5-2.,0,w,height+4.,d)
    s.box(0,height*.5-2.,0,w-.55,height+4.,d-.61,shell,RESIDENCE,roof="908a80",roof_style=ROOF)
    if old:
        # Six-floor residential bars have a tile ridge and ventilated
        # stair cores. Roofs slope along both long sides.
        rise=min(2.57,d*.18)
        foot=band(rect(w+.356,d+.38),height)
        ridge=band(rect(w-1.6,.349),height+rise)
        s.loft(foot,ridge,"93553c" if key%4 else "686d69",TILE,solid=True)
    else:
        lift_w=3.11+w*.083
        s.box(0,height+1.73,-d*.09,lift_w,3.61,.453*d,side,LOUVRE,
              roof="bdb9a9",roof_style=ROOF,solid=True)
    with s.detail():
        s.box(0.,1.33,0.,w,4.03,d,side,STONE_DECK)
        if not old:
            # The stairwell returns and side bays give a real stepped
            # footprint. Mechanical screens rise above the parapet.
            for end in (-1.,1.):
                s.box(end*w*.481,height*.51,0.,w*.061,height*.97,d*.38,side,PANEL)
                s.box(end*w*.291,height+.83,-d*.31,2.67,1.81,2.02,"8e9393",LOUVRE)
            if levels>13:
                for m in (1,2):
                    s.box(0.,height*m*.327,0.,w+.28,.421,d+.49,side,STONE_DECK)
                s.box(0.,height-.92,d*.51,w*.776,.207,.132,"e3b77e",SCREEN)
        if not old:
            s.box(0.,height-.73,0.,w,1.78,d,side,STONE_DECK,
                  roof="b5b0a3",roof_style=ROOF)
            if high or levels>18:
                # Setback corners and a raised two-storey ventilated crown.
                for sign in (-1.,1.):
                    s.box(sign*w*.328,height+.96,-.131*d,w*.163,2.03,d*.52,shell,STONE_DECK)
                s.box(0.,height+3.94,-d*.071,w*.32,.76,.53*d,shell,STONE_DECK,solid=True)
        for sign in (-1.,1.):
            zz=sign*d*.46
            s.box(0.,height*.541,zz,w*.17,height*.907,1.15,side,PANEL)
            if old:
                for j in (-1.,1.):
                    s.box(j*w*.297,height*.47,zz,w*.067,height*.916,1.24,side,PANEL)
            else:
                for j in (-1.,1.):
                    s.box(j*w*.382,height*.541,zz,w*.169,height*.898,1.32,shell,PANEL)
                    s.box(j*w*.49,height*.548,zz,w*.037,height*.903,1.49,side,STONE_DECK)
                if levels>17 and sign<0.:
                    s.box(0.,height*.77,zz,w*.956,.88,1.34,side,STONE_DECK)
            s.box(0.,3.71,sign*d*.514,4.61,.547,2.7,"b4a490",CANOPY)
        if not old:
            for sign in (-1.,1.):
                s.box(sign*w*.337,height+.68,d*.211,3.17,1.413,1.47,"a4a195",LOUVRE)


def clear_approach(site,entries,fields):
    # Match the existing city bake's approach corridor. Preserve
    # dimensional clearance for rooftop plant and a pitched ridge.
    allowed=[]
    for x,z,w,d,angle,n in entries:
        occupied=hypot(w,d)*.5+1.
        highest=site.base+site.earth(x,z)+n*3.065+6.72
        valid=True
        for f in fields:
            xx,zz=site.local(f["lat"],f["lon"])
            heading=radians(f["heading"])
            along=(x-xx)*sin(heading)-(z-zz)*cos(heading)
            cross=abs((x-xx)*cos(heading)+(z-zz)*sin(heading))-occupied
            beyond=max(0.,-along,along-f["length"])
            if cross>175.+.13*beyond:continue
            ceiling=f["alt"]+max(0.,beyond-occupied)*.035+max(0.,cross-110.-.09*beyond)*.19
            if highest+3.>ceiling:
                valid=False
                break
        if valid:allowed.append((x,z,w,d,angle,n))
    return allowed


def ground_layer(s,shape,priority,tone,material,step=11.):
    for poly in sp.get_parts(sp.set_precision(shape,.02)):
        if isinstance(poly,sp.Polygon) and poly.area>.2:
            s.pavement.append((priority,poly,tone,material,step,s.layers))


def gardens(s,entries,lot,style,random,banyan,post):
    # Use one circulation path per frontage and loop around the parcel;
    # clip paving against the buildings before the shared terrain cook.
    lanes=[]
    occupied=[]
    for x,z,w,d,yaw,n in entries:
        t=radians(yaw)
        a,b=cos(t),sin(t)
        def rotate(u,v):return (x+u*a-v*b,z+u*b+v*a)
        occupied.append(sp.Polygon([rotate(u,v) for u,v in rect(w+1.2,d+1.34)]))
        pick=d*.5+4.2
        u=w*.5+7.3
        lanes.append(sp.LineString([rotate(-u,pick),rotate(u,pick)]).buffer(1.67,quad_segs=2))
        if n%3!=1:
            lanes.append(sp.LineString([rotate(-u,pick),rotate(-u,-pick-9.)]).buffer(1.55,quad_segs=2))
    homes=sp.union_all(occupied,grid_size=.01)
    setback=lot.buffer(-1.17,join_style="mitre")
    perimeter=setback.difference(lot.buffer(-5.12,join_style="mitre"))
    roads=sp.union_all([perimeter,*lanes],grid_size=.02).intersection(setback).difference(homes)
    with s.detail():
        ground_layer(s,roads,.072,"7a7b71" if style=="walkup" else "9a978a",PAVING,16.)
        ground_layer(s,homes.intersection(lot),.052,"bab7a9",COURT,16.)
    available=setback.difference(homes.buffer(1.13,quad_segs=2)).difference(roads.buffer(.86,quad_segs=2))
    # A planted court is intentionally not inserted between every two
    # blocks; place it only where a large enough interior gap exists.
    centre=None
    if len(entries)>=5:
        options=[q for q in sp.get_parts(available.buffer(-5.6,quad_segs=3)) if q.area>48.]
        if options:
            centre=min(options,key=lambda p:p.centroid.distance(lot.centroid)).representative_point()
            x,z=centre.x,centre.y
            s.paving(x,z,8.47,8.36,.136,"b19177",COURT,7.)
            for sign in [-1.,1.]:
                banyan(s,x+sign*5.65,z+4.86,1.12+random.random()*.47,int(s.seed*15892)+int(sign))
                post(s,x+sign*4.76,z-4.2,4.3)
    # The planted islands are regions of available ground, not a regular
    # per-building decoration. Discard trees that would straddle an edge.
    available=available.buffer(-1.18,quad_segs=2)
    if available.is_empty:return
    sp.prepare(available)
    low,top,right,bottom=available.bounds
    count=min(25,max(8,round(len(entries)*1.4)))
    placed=[]
    for j in range(count*15):
        a,b=random.uniform(low,right),random.uniform(top,bottom)
        if not sp.contains_xy(available,a,b):continue
        if centre is not None and hypot(a-centre.x,b-centre.y)<6.1:continue
        if any(hypot(a-u,b-v)<5.71 for u,v in placed):continue
        banyan(s,a,b,random.uniform(.84,1.52),j+214)
        placed.append((a,b))
        if len(placed)>=count:break


def compound(row,banyan,post,fields):
    key=row["key"]
    style=row["profile"]
    s=Site("community_"+str(key),row["name"],row["lat"],row["lon"],source=[key],
           near=1370. if style!="walkup" else 940.,far=15700. if style=="tower" else 10700.)
    entries=clear_approach(s,row["rows"],fields)
    if len(entries)<3:return None
    lot=sp.Polygon(row["outline"])
    s.mask.append(lot)
    s.only_infill=True
    # Preserve measured geometry and all non-residential collision parts.
    # Regeneration does not infer a particular family's dwelling or tenant.
    random=Random(key)
    palette=FINISH[key%len(FINISH)]
    s.paint(row["outline"],.019,"647651" if style!="walkup" else "7f8166",LAWN,20.)
    for j,(x,z,w,d,angle,n) in enumerate(entries):
        with s.at(x,s.earth(x,z),z,angle):
            slab(s,key+1+j,n,w,d,style,palette)
    gardens(s,entries,lot,style,random,banyan,post)
    return s


def communities(banyan,post):
    if not PROJECT.is_file():raise FileNotFoundError(PROJECT)
    doc=json.loads(PROJECT.read_text("utf8"))
    fields=json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    groups=[]
    for row in doc["features"]:
        site=compound(row,banyan,post,fields)
        if site is not None:groups.append(site)
    return groups
