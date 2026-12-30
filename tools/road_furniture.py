# SPDX-License-Identifier: GPL-3.0-or-later
"""Clearance and physical fittings for the public road and rail network."""
from collections import Counter, defaultdict
import json
from math import atan2, cos, hypot, radians, sin
import struct

import numpy as np
import shapely

import city
from road_network import elevation, metric, Owners
from strait_municipal import sources
from strait_pages import CITY, ROOT
from transport_source import STAGE, SX, SZ, project


class Reservations:
    def __init__(self,geography=None):
        regions=[]
        for source in geography if geography is not None else (f for _,f in sources()):
            with source.open("rb") as stream:
                for raw in stream:
                    if not raw.startswith(b'["restricted"'):continue
                    _,pts,holes=json.loads(raw)
                    polygon=city.polygon(pts,holes)
                    regions.append(shapely.transform(polygon,lambda xy:(xy-[119.,26.])*[SX,-SZ]))
        for site in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
            x,z=project(site["lon"],site["lat"])
            ex,ez=metric(z)
            heading=radians(site["heading"])
            s,c=sin(heading),cos(heading)
            def point(a,b):
                return x+(a*s+b*c)/ex,z+(-a*c+b*s)/ez
            start,end,side=-155.,site["length"]+175.,312.
            if site["id"]=="YIXU":start,end,side=-451.,2901.,372.
            regions.append(shapely.Polygon([point(start,-side),point(start,side),point(end,side),point(end,-side)]))
        self.bounds=shapely.STRtree(regions)
        self.regions=regions

    def available(self,xy):
        """Test both ends and the segment centre, independent of which tile owns it."""
        if not len(xy):return np.zeros(0,bool)
        points=xy.reshape(-1,2,2)
        low=points.min(axis=(0,1))
        high=points.max(axis=(0,1))
        mask=np.ones(len(points),bool)
        for index in self.bounds.query(shapely.box(*low,*high)):
            geom=self.regions[index]
            a,b,c,d=geom.bounds
            use=np.flatnonzero(mask & (xy[:,0]>=a-38.) & (xy[:,0]<=c+38.) &
                               (xy[:,1]>=b-38.) & (xy[:,1]<=d+38.))
            if not len(use):continue
            block=points[use]
            inside=shapely.intersects_xy(geom,block[:,:,0],block[:,:,1]).any(axis=1)
            mid=block.mean(axis=1)
            inside|=shapely.intersects_xy(geom,mid[:,0],mid[:,1])
            mask[use[inside]]=False
        return mask

    def blocked(self,x,z):
        return len(self.bounds.query(shapely.Point(x,z),predicate="intersects"))>0


def rail_index():
    lines=[]
    with (CITY/"railway-map.rlm").open("rb") as file:
        tag,count=struct.unpack("<4sI",file.read(8))
        if tag!=b"RM02":raise ValueError("Bake the current rail network first")
        for _ in range(count):
            _,_,code,n=struct.unpack("<iiII",file.read(16))
            chords=np.fromfile(file,"<f4",4*n).reshape(n,2,2)
            if code%4<2:lines.append(chords)
    return shapely.STRtree(shapely.linestrings(np.concatenate(lines)))


def support_clearance(rows,active,rails):
    """A candidate pier cannot stand across a lower road or a rail corridor."""
    ids=np.flatnonzero(active)
    if not len(ids):return active
    xy=rows["xy"].reshape(-1,2,2)
    centres=xy[ids].mean(axis=1)
    points=shapely.points(centres)
    lines=shapely.linestrings(xy)
    hits=shapely.STRtree(lines)
    width=rows["width"]
    radius=np.clip(width[ids]*.46,1.8,4.5)*.5
    clear=np.ones(len(ids),bool)
    a,b=hits.query(points,predicate="dwithin",distance=20.)
    if len(a):
        # Keep the supporting deck itself and its contiguous neighbours.
        height=rows["height"].mean(axis=1)
        projected=shapely.distance(points[a],lines[b])
        lower=(height[ids[a]]-height[b])>1.30
        clear[a[lower & (projected<radius[a]+.5*width[b]+.55)]]=False
    a,b=rails.query(points,predicate="dwithin",distance=5.65)
    if len(a):
        clearance=shapely.distance(points[a],rails.geometries[b])
        clear[a[clearance<radius[a]+2.65]]=False
    result=active.copy()
    result[ids]=clear
    return result


def fittings(owners,reservations):
    """Generate bearing boxes once for both the renderer and collision broad phase."""
    source=json.loads((STAGE/"controls.json").read_text("utf8"))
    report=Counter(source["stats"])
    pieces=defaultdict(list)
    for a,b,width,rail in source["portals"]:
        x,z=a
        tile=owners.find(x,z)
        if tile is None or reservations.blocked(x,z):continue
        ground=elevation(x,z)
        if ground<.25:continue
        ex,ez=metric(z)
        vx,vz=(b[0]-x)*ex,(b[1]-z)*ez
        distance=hypot(vx,vz)
        vx,vz=vx/distance,vz/distance
        yaw=-atan2(vz,vx)
        opening=6.7 if rail else 5.35
        shoulder=width*.5+.37
        # The crossbeam and abutments leave the bore open. No collision
        # slab is placed through the entry or over the underground route.
        def item(along,cross,base,w,h,d):
            px,pz=x+(vx*along-vz*cross)/ex,z+(vz*along+vx*cross)/ez
            pieces[tile].append((px,pz,ground+base,w,h,d,yaw,6,.47,3))
        for side in (-1.,1.):
            item(1.,side*(shoulder+.36),-1.5,4.2,opening+1.5,.72)
            item(-2.5,side*(shoulder+.6),-1.15,3.1,2.9,1.13)
            item(1.,side*(shoulder-.17),opening-.57,4.22,.57,.34)
        item(1.,0.,opening,4.32,.72,2.*shoulder+1.48)
        report["rail_portals" if rail else "road_portals"]+=1

    bus=np.fromfile(STAGE/"bus.bin",dtype="<f8").reshape(-1,10)
    paths=bus[:,:4].reshape(-1,2,2)
    lines=shapely.linestrings(paths)
    tree=shapely.STRtree(lines)
    stations=[]
    for sx,sz,name in source["stops"]:
        point=shapely.Point(sx,sz)
        i=int(tree.nearest(point))
        dist=point.distance(lines[i])
        # Stops served in mixed traffic stay on the chart. Only fit a
        # raised platform when there is a mapped, dedicated carriageway.
        if dist>24.:continue
        width,h0,h1,raised,flags,owner=bus[i,4:]
        a,b=paths[i]
        t=float(shapely.line_locate_point(lines[i],point,normalized=True))
        x,z=(1.-t)*a+t*b
        ex,ez=metric(z)
        vx,vz=(b-a)*[ex,ez]
        length=hypot(vx,vz)
        if length<.01:continue
        vx,vz=vx/length,vz/length
        side=1. if (sz-z)*ez*vx-(sx-x)*ex*vz>=0. else -1.
        if int(flags)&64:side=1.
        px=x-vz*side*(width*.5+1.37)/ex
        pz=z+vx*side*(width*.5+1.37)/ez
        if reservations.blocked(px,pz):continue
        if any(hypot(px-u,pz-v)<22. and (not label or not name or label==name)
               for u,v,label in stations):continue
        stations.append((px,pz,name))
        floor=(h0*(1.-t)+h1*t if raised else elevation(px,pz))+.32
        yaw=-atan2(vz,vx)
        def platform(along,cross,base,w,h,d,style):
            qx=px+(vx*along-vz*cross)/ex
            qz=pz+(vz*along+vx*cross)/ez
            pieces[int(owner)].append((qx,qz,floor+base,w,h,d,yaw,style,.34,3))
        platform(0.,0.,-.67,31.4,.67,2.68,7)
        platform(0.,0.,3.32,28.6,.24,2.93,8)
        for along in (-12.,-4.,4.,12.):
            platform(along,.88*side,0.,.23,3.32,.23,8)
        if raised:
            for along in (-10.,10.):
                bed=elevation(px+along*vx/ex,pz+along*vz/ez)-.7
                if floor-bed>1.:
                    platform(along,0.,bed-floor,1.25,floor-bed-.67,1.46,5)
            report["raised_bus_platforms"]+=1
        report["bus_platforms"]+=1
    return pieces,report
