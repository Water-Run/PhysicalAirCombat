# SPDX-License-Identifier: GPL-3.0-or-later
"""Clip routes against the outer flight-map rectangle, not provincial borders.

PAC_AREA="west,south,east,north" limits a bake to new sectors. Routes are then
followed PAD degrees past its edges, so that they meet the sectors around it.
"""
from collections import namedtuple

import json
import os
import strait_pages
from strait_pages import ROOT
MAP=json.loads((ROOT/"data/strait.json").read_text("utf8"))
CHART=tuple(MAP.get("chart_bounds_deg",MAP["bounds_deg"])[side] for side in ("west","south","east","north"))
WEST,SOUTH,EAST,NORTH=CHART
PAD=.25
AREA=tuple(map(float,os.environ["PAC_AREA"].split(","))) if os.environ.get("PAC_AREA") else None
if AREA:
    WEST,SOUTH=max(WEST,AREA[0]-PAD),max(SOUTH,AREA[1]-PAD)
    EAST,NORTH=min(EAST,AREA[2]+PAD),min(NORTH,AREA[3]+PAD)

# Extents of the public extracts, rounded outward. The order is that of the
# first bakes. New ones follow at the end.
EXTRACTS = {"fujian":(115.,22.9,121.2,29.),"taiwan":(117.9,21.,125.,27.),"guangdong":(109.3,20.,118.8,25.6),
            "jiangxi":(113.5,24.4,118.5,30.1),"zhejiang":(118.,27.,123.3,31.2),"kyushu":(122.,23.9,132.,34.9),
            "hunan":(108.7,24.6,114.27,30.2),"guangxi":(104.4,20.6,112.07,26.4),"hainan":(108.,17.9,111.5,20.5),
            "hubei":(108.3,29.,116.2,33.3),"anhui":(114.8,29.3,119.7,34.7)}
PROVINCES = tuple(k for k,(w,s,e,n) in EXTRACTS.items() if w<EAST and e>WEST and s<NORTH and n>SOUTH)
SOURCES = tuple(ROOT/"local/cache"/(name+"-261225.osm.pbf") for name in PROVINCES)
# A one-metre inset leaves roundoff room at the exclusive north and east
# limits, even after conversion to the road chart's single precision.
XMAX, YMAX = EAST-1.e-5, NORTH-1.e-5
BoundaryPoint = namedtuple("BoundaryPoint","lon lat ref")


def owned(x,y):
    """Inside the sectors that this bake makes, on any scalar or array."""
    if not AREA:return (x==x)&(y==y)
    return (x>=AREA[0])&(x<AREA[2])&(y>=AREA[1])&(y<AREA[3])


def contains(x,y):
    return WEST<=x<=XMAX and SOUTH<=y<=YMAX


def chord(a,b):
    """Liang-Barsky clipping. Return endpoints in travel order."""
    x,y=a
    dx,dy=b[0]-x,b[1]-y
    start,end=0.,1.
    for slope,room in ((-dx,x-WEST),(dx,XMAX-x),(-dy,y-SOUTH),(dy,YMAX-y)):
        if slope==0:
            if room<0:return None
        elif slope<0:
            start=max(start,room/slope)
        else:
            end=min(end,room/slope)
        if start>=end:return None
    return (a if start==0. else (x+start*dx,y+start*dy),
            b if end==1. else (x+end*dx,y+end*dy))


def parts(points):
    """A way can leave and re-enter. Never join the two cut ends."""
    if all(contains(*p) for p in points):
        yield points
        return
    if (max(x for x,y in points)<WEST or min(x for x,y in points)>XMAX or
            max(y for x,y in points)<SOUTH or min(y for x,y in points)>YMAX):
        return
    active=[]
    for a,b in zip(points,points[1:]):
        clipped=chord(a,b)
        if not clipped:continue
        x,y=clipped
        if not active or x!=active[-1]:
            if len(active)>1:yield active
            active=[x]
        active.append(y)
    if len(active)>1:yield active


def railway(a,b):
    p,q=(a.lon,a.lat),(b.lon,b.lat)
    if contains(*p) and contains(*q):return a,b
    pair=chord(p,q)
    if not pair:return None
    lo,hi=pair
    # Stable negative IDs are disjoint from OSM's node numbers. A node
    # beyond the map can have several edges entering at different points.
    def boundary(pt):
        return BoundaryPoint(*pt,-1-round(pt[0]*1e7)*1_000_000_000-round(pt[1]*1e7))
    return (a if p==lo else boundary(lo),b if q==hi else boundary(hi))
