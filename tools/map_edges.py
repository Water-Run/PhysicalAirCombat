# SPDX-License-Identifier: GPL-3.0-or-later
"""Clip routes against the outer flight-map rectangle, not provincial borders."""
from collections import namedtuple

import json
from strait_pages import ROOT, EAST, NORTH, WEST as TILE_WEST, SOUTH
WEST=json.loads((ROOT/"data/strait.json").read_text("utf8")).get("chart_bounds_deg",{}).get("west",TILE_WEST)

PROVINCES = ("fujian","taiwan","guangdong","jiangxi","zhejiang","kyushu")
if WEST<114.26:PROVINCES+=("hunan",)
SOURCES = tuple(ROOT/"local/cache"/(name+"-261225.osm.pbf") for name in PROVINCES)
# A one-metre inset leaves roundoff room at the exclusive north and east
# limits, even after conversion to the road chart's single precision.
XMAX, YMAX = EAST-1.e-5, NORTH-1.e-5
BoundaryPoint = namedtuple("BoundaryPoint","lon lat ref")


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
