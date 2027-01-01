# SPDX-License-Identifier: GPL-3.0-or-later
"""Clear trunks from the actual street mesh and the retained walls."""
from io import BytesIO
from math import floor
import json
import struct
import zlib
import numpy as np
import shapely as sp
import street_pages


def rectangles(rows):
    cx,cz,w,d,angle=[rows[:,i].astype('f8') for i in (0,1,3,5,6)]
    dx=(w[:,None]*np.array([-.5,.5,.5,-.5]))
    dz=(d[:,None]*np.array([-.5,-.5,.5,.5]))
    c=np.cos(angle)[:,None]
    s=np.sin(angle)[:,None]
    return sp.polygons(np.stack((cx[:,None]+dx*c+dz*s,cz[:,None]-dx*s+dz*c),axis=-1))


class Municipal:
    def __init__(self,path,replaced):
        self.path=path
        with path.with_suffix(".blocks").open("rb") as file:
            _,n,self.lon,self.lat,self.east,self.north=struct.unpack("<4sI4d",file.read(40))
            self.blocks=np.frombuffer(file.read(),"<f4").reshape(n,10)
        self.omit=set(replaced.get("skip",[]))
        self.pages={}
        self.roads={}
        with self.streets() as file:
            tag,count=struct.unpack("<4sI",file.read(8))
            if tag!=b"WL01":raise ValueError("Street directory missing")
            for _ in range(count):
                x,z,nv,ni,size,packed=struct.unpack("<ii4I",file.read(24))
                self.pages[(x,z)]=(file.tell(),nv,ni,size,packed)
                file.seek(packed,1)

    def streets(self):
        # Both forms of the archive are read as WL01, kept for the many lookups.
        if not hasattr(self,"raw"):self.raw=street_pages.open_pages(self.path.with_suffix(".roads")).getvalue()
        return BytesIO(self.raw)

    def road_edges(self,key):
        if key not in self.pages:return None
        if key in self.roads:return self.roads[key]
        offset,nv,ni,size,packed=self.pages[key]
        with self.streets() as source:
            source.seek(offset)
            raw=zlib.decompress(source.read(packed))
        if len(raw)!=size:raise ValueError("Incomplete street tile")
        points=np.frombuffer(raw,"<f4",count=nv*3).reshape(nv,3)
        indices=np.frombuffer(raw,"<i4",count=ni,offset=nv*40).reshape(-1,3)
        index=sp.STRtree(sp.polygons(points[:,[0,2]][indices]))
        self.roads[key]=index
        return index

    def clear(self,site,x,z,r):
        x=(site.lon-self.lon+x/site.east)*self.east
        z=(self.lat-site.lat+z/site.north)*self.north
        point=sp.Point(x,z)
        for i in range(floor((x-90.)/2000),floor((x+90.)/2000)+1):
            for j in range(floor((z-90.)/2000),floor((z+90.)/2000)+1):
                index=self.road_edges((i,j))
                if index and len(index.query(point,predicate="dwithin",distance=max(.53,.221*r))):
                    return 0.
        if not hasattr(self,"index"):
            ids=np.flatnonzero(self.blocks[:,9]<=1)
            keep=[i for i in ids if int(i) not in self.omit]
            self.index=sp.STRtree(rectangles(self.blocks[keep]))
        j=self.index.nearest(point)
        if j is None:return 1.
        d=point.distance(self.index.geometries[j])
        return min(1.,d/max(.1,r))


def planting(sites,city,replaced,tree):
    districts=json.loads((city/"districts.json").read_text("utf8"))
    regions={}
    groups={}
    for site in sites:
        groups.setdefault((site.lat,site.lon),[]).append(site)
    for (lat,lon),group in groups.items():
        if not any(s.trees for s in group):continue
        # Collision cells of buildings under the same local frame.
        zones=[]
        for s in group:
            for hull in s.blocks:
                if max(p[1] for p in hull)-min(p[1] for p in hull)<1.14:continue
                zones.append(sp.MultiPoint([(p[0],p[2]) for p in hull]).convex_hull)
            for _,poly,_,mode,_,_ in s.pavement:
                if mode in [12,15,16] or (mode==13 and poly.area<5750.):zones.append(poly)
        structural=sp.STRtree(zones)
        candidates=[]
        for row in districts:
            if abs(lon-row["lon"])*100000.>row["width"]*.5+1100.:continue
            if abs(lat-row["lat"])*110800.>row["height"]*.5+1100.:continue
            name=row["key"]
            if name not in regions:regions[name]=Municipal(city/name,replaced.get(name,{}))
            candidates.append(regions[name])
        for site in group:
            for x,z,scale,seed in site.trees:
                signpost=sp.Point(x,z)
                shape=structural.nearest(signpost)
                width=2.974*scale
                ratio=1. if shape is None else min(1.,signpost.distance(zones[shape])/width)
                for zone in candidates:
                    if ratio<.51:break
                    ratio=min(ratio,zone.clear(site,x,z,width))
                if ratio<.51 or scale*ratio<.513:continue
                tree(site,x,z,scale*ratio,seed)
