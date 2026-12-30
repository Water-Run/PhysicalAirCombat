# SPDX-License-Identifier: GPL-3.0-or-later
"""Clip civic courtyards against already triangulated road and ramp surfaces."""
from functools import lru_cache
import json
from math import floor

import numpy as np
import shapely as sp

from civic_clearance import Municipal, rectangles
from civic_geometry import CITY, scales


@lru_cache(maxsize=8)
def local_obstacles(lat,lon,span):
    """Collect only the pages inside a walkable site's bounding square."""
    east,north=scales(lat)
    roads=[]
    plots=[]
    for desc in json.loads((CITY/"districts.json").read_text("utf8")):
        if (abs(lon-desc["lon"])*east>desc["width"]*.5+span+128. or
                abs(lat-desc["lat"])*north>desc["height"]*.5+span+128.):continue
        zone=Municipal(CITY/desc["key"],{})
        x=(lon-zone.lon)*zone.east
        z=(zone.lat-lat)*zone.north
        scale=(east/zone.east,north/zone.north)
        def frame(coords):
            return (coords-(x,z))*scale
        rows=zone.blocks
        raw=(rows[:,9]==0)&(abs(rows[:,0]-x)<span+93.)&(abs(rows[:,1]-z)<span+93.)
        plots.extend(sp.transform(rectangles(rows[raw]),frame))
        bounds=sp.box(x-span,z-span,x+span,z+span)
        for i in range(floor((x-span-128.)/2000),floor((x+span+128.)/2000)+1):
            for j in range(floor((z-span-128.)/2000),floor((z+span+128.)/2000)+1):
                page=zone.road_edges((i,j))
                if page is None:continue
                ids=np.sort(page.query(bounds))
                if not len(ids):continue
                shapes=sp.transform(page.geometries[ids],frame)
                roads.extend(shapes[sp.area(shapes)>.001])
    paved=sp.union_all(roads,grid_size=.015).buffer(.46,quad_segs=2).simplify(.18)
    sp.prepare(paved)
    return paved,sp.STRtree(plots)


def clip_streets(site,extent):
    corridor,_=local_obstacles(site.lat,site.lon,extent)
    clipped=[]
    for rank,p,paint,style,step,layers in site.pavement:
        if corridor.intersects(p):
            p=sp.difference(p,corridor,grid_size=.01)
        if p.area>.001:clipped.append((rank,p,paint,style,step,layers))
    site.pavement=clipped


@lru_cache(maxsize=1)
def shore_intervals():
    """Read the identical wet-cell intervals used by scenery contact."""
    import struct
    with (CITY/"metro.water").open("rb") as stream:
        tag,w,h,west,north,step=struct.unpack("<4sII3d",stream.read(36))
        if tag not in (b"WT02",b"WT03"):raise ValueError("Unexpected water contact format")
        row=np.fromfile(stream,"<u4",h+1)
        edge=np.fromfile(stream,"<u4" if tag==b"WT03" else "<u2")
    if row[-1]!=len(edge) or (row%2).any():raise ValueError("Incomplete water contact cells")
    index=np.repeat(np.arange(h),np.diff(row).astype(int))*(w+1)+edge
    return index,w,h,west,north,step


def wet(site,x,z):
    index,w,h,west,north,step=shore_intervals()
    col=np.floor((site.lon-west+np.asarray(x)/site.east)*step).astype(int)
    row=np.floor((north-site.lat+np.asarray(z)/site.north)*step).astype(int)
    valid=(col>=0)&(col<w)&(row>=0)&(row<h)
    return valid&(np.searchsorted(index,row*(w+1)+col,side="right")%2==1)


def clear_water(site,margin=0.):
    if not site.trees:return
    points=np.asarray(site.trees)[:,:2]
    water=wet(site,points[:,0],points[:,1])
    if margin>0.:
        for theta in np.arange(8)*np.pi*.25:
            water|=wet(site,points[:,0]+margin*np.cos(theta),points[:,1]+margin*np.sin(theta))
    site.trees=[tree for tree,blocked in zip(site.trees,water) if not blocked]
