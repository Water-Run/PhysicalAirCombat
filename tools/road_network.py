# SPDX-License-Identifier: GPL-3.0-or-later
"""Build continuous road cross-sections before assigning district ownership.

WGS84 way endpoints are welded before projection into 2 km draw cells. Each
segment has one owner even where old municipal and county rectangles overlap.
"""
from collections import Counter, defaultdict, OrderedDict
from functools import lru_cache
from math import cos, floor, hypot, pi, sin, sqrt
import json
import struct

import numpy as np
from shapely import LineString

from bake_terrain import CACHE, grid
import roadways
from strait_pages import CITY
from transport_source import STAGE, SX, SZ, BUS, LOCAL

SPOOLS = STAGE/"sections"
RECORD = struct.Struct("<4d11fI")
FORMAT = np.dtype([("xy","<f8",4),("normal","<f4",4),("width","<f4"),
                   ("arc","<f4",2),("ground","<f4",2),("height","<f4",2),("code","<u4")])
ELEVATED, GUARD, SUPPORT, START = 256, 512, 1024, 2048
assert FORMAT.itemsize==RECORD.size


def entries(path):
    with path.open("rb") as file:
        for raw in file:
            family,level,width,lanes,one,coords=json.loads(raw)
            points=list(map(tuple,coords))
            yield points,width,(family|(lanes<<2)|(one<<6),level)


def metric(south):
    lat=(26.-south/SZ)*pi/180.
    q=1.-.00669437999014*sin(lat)**2
    meridian=6378137.*pi/180./sqrt(q)
    return meridian*cos(lat)/SX,meridian*(1.-.00669437999014)/q/SZ


@lru_cache(maxsize=44)
def dem(x,y):
    return grid(CACHE/f"N{y:02}E{x:03}.hgt.gz",x,y)


def elevation(x,z):
    lon,lat=119.+x/SX,26.-z/SZ
    left,bottom=floor(lon),floor(lat)
    raster=dem(left,bottom)
    u,v=(lon-left)*900.,(lat-bottom)*900.
    i,j=int(u),int(v)
    u-=i
    v-=j
    a=float(raster[j,i])*(1.-u)+float(raster[j,i+1])*u
    b=float(raster[j+1,i])*(1.-u)+float(raster[j+1,i+1])*u
    return max(0.,a*(1.-v)+b*v)


class Owners:
    step=3000.
    def __init__(self,records=None):
        self.bins=defaultdict(list)
        self.records=records if records is not None else json.loads((CITY/"districts.json").read_text("utf8"))
        for i,r in enumerate(self.records):
            x,z=(r["lon"]-119.)*SX,(26.-r["lat"])*SZ
            u,v=metric(z)
            a,b=r["width"]*.5/u,r["height"]*.5/v
            for dx in range(floor((x-a)/self.step),floor((x+a)/self.step)+1):
                for dz in range(floor((z-b)/self.step),floor((z+b)/self.step)+1):
                    self.bins[dx,dz].append((x-a,z-b,x+a,z+b,i))

    def find(self,x,z):
        for a,b,c,d,i in self.bins.get((floor(x/self.step),floor(z/self.step)),()):
            if a<=x<=c and b<=z<=d:return i
        return None


class Distribution:
    def __init__(self,records=None):
        SPOOLS.mkdir(parents=True,exist_ok=True)
        self.owners=Owners(records)
        self.streams=OrderedDict()
        self.fresh=set()
        self.stats=Counter()
        self.bus=[]
        self.missing=[]

    def emit(self,index,record):
        if index not in self.streams:
            if len(self.streams)>=60:self.streams.popitem(last=False)[1].close()
            key=self.owners.records[index]["key"]
            self.streams[index]=(SPOOLS/(key+".bin")).open("ab" if index in self.fresh else "wb",buffering=65536)
            self.fresh.add(index)
        self.streams.move_to_end(index)
        self.streams[index].write(record)

    def finish(self):
        for f in self.streams.values():f.close()
        for index,r in enumerate(self.owners.records):
            if index not in self.fresh:
                (SPOOLS/(r["key"]+".bin")).write_bytes(b"")
        np.asarray(self.bus,"<f8").reshape(-1,10).tofile(STAGE/"bus.bin")
        (STAGE/"missing.json").write_text(json.dumps(self.missing),encoding="utf8")
        (STAGE/"seams.json").write_text(json.dumps(dict(self.stats),sort_keys=True,indent=2)+"\n",
                                        encoding="utf8",newline="\n")
        print(dict(self.stats),flush=True)

    def distribute(self,points,width,profile,joins,*,arc=None,grade=None,levels=None,degree=None):
        flags,layer=profile
        family=flags&3
        east,north=metric(.5*(points[0][1]+points[-1][1]))
        if arc is None:
            arc=[0.]
            for a,b in zip(points,points[1:]):
                arc.append(arc[-1]+hypot((b[0]-a[0])*east,(b[1]-a[1])*north))
        def normal(i):
            a=points[max(i-1,0)]
            b=points[min(i+1,len(points)-1)]
            dx,dz=(b[0]-a[0])*east,(b[1]-a[1])*north
            pad=1.
            # A through joint with different road widths uses a common
            # heading and half-width at its shared station. At a junction
            # keep independent incoming branches.
            if i==0 or i==len(points)-1:
                join=joins.get(points[i])
                if join is not None:
                    vx,vz,w=join
                    if dx*vx+dz*vz<0.:vx,vz=-vx,-vz
                    dx,dz=vx,vz
                    pad=w/width
                    u,v=metric(points[i][1])
                else:u,v=east,north
            else:u,v=east,north
            length=hypot(dx,dz)
            if length<.0001:return 0.,1./v
            return -dz/length*pad/u,dx/length*pad/v
        last=-100.
        prev=None
        nx,nz=normal(0)
        for i,(a,b) in enumerate(zip(points,points[1:])):
            mx,mz=normal(i+1)
            s,t=arc[i:i+2]
            cx,cz=(a[0]+b[0])*.5,(a[1]+b[1])*.5
            index=self.owners.find(cx,cz)
            if index is None:
                self.stats["outside_segments"]+=1
                self.missing.append((cx,cz,flags,layer))
                nx,nz=mx,mz
                continue
            code=flags|(START if i==0 else 0)
            if layer:
                code|=ELEVATED
                g0,g1=grade[i],grade[i+1]
                y0,y1=levels[i],levels[i+1]
                if (degree[points[0]]<=2 or s>width*.62) and (degree[points[-1]]<=2 or arc[-1]-t>width*.62):
                    code|=GUARD
                if (y0+y1-g0-g1)>2.84 and (s-last>=36. or (last<0. and t>15.)):
                    last=s
                    code|=SUPPORT
            else:
                g0=g1=y0=y1=0.
            if family==BUS:
                self.bus.append((*a,*b,width,y0,y1,int(layer>0),flags,index))
            if prev is not None and prev!=index:
                self.stats["bridge_seams" if layer else "flat_seams"]+=1
                if family==BUS:self.stats["bus_seams"]+=1
            self.emit(index,RECORD.pack(*a,*b,nx,nz,mx,mz,width,s,t,g0,g1,y0,y1,code))
            self.stats["bridge_segments" if layer else "flat_segments"]+=1
            prev=index
            nx,nz=mx,mz


def join_points(vectors):
    out={}
    for node,neighbors in vectors.items():
        if len(neighbors)!=2:continue
        a,b=neighbors
        east,north=metric(node[1])
        dx,dz=(a[0]-node[0])*east,(a[1]-node[1])*north
        ex,ez=(b[0]-node[0])*east,(b[1]-node[1])*north
        p,q=hypot(dx,dz),hypot(ex,ez)
        if p<.2 or q<.2 or (dx*ex+dz*ez)/(p*q)>-.50:continue
        out[node]=(dx/p-ex/q,dz/p-ez/q,.5*(a[2]+b[2]))
    return out


def prepare(records=None):
    elevated=list(entries(STAGE/"decks.jsonl"))
    degree=defaultdict(list)
    anchors=set()
    ends=set()
    def record(points,width):
        degree[points[0]].append((*points[1],width))
        degree[points[-1]].append((*points[-2],width))
    for path,w,_ in elevated:
        ends.update((path[0],path[-1]))
        record(path,w)
    for line,w,(flags,_) in entries(STAGE/"surface.jsonl"):
        anchors.update(p for p in line if p in ends)
        if (flags&3)!=LOCAL or line[0] in ends or line[-1] in ends:
            record(line,w)
    joins=join_points(degree)
    del degree
    print("Through joints",len(joins),"landings",len(anchors),flush=True)
    # Real junctions, not the arbitrary edge of a draw page, determine
    # when a deck can descend to grade. Build the entire elevated graph.
    connected,_,_=roadways.chains(((p,w,True,k) for p,w,k in elevated),anchors)
    del elevated
    bridges,degree,distance=roadways.landings(connected,anchors)
    del connected
    result=Distribution(records)
    tier={}
    for points,_,_,(_,level) in bridges:
        for p in (points[0],points[-1]):
            tier[p]=min(tier.get(p,level),level)
    heights={}
    for j,(points,width,arc,profile) in enumerate(bridges):
        layer=profile[1]
        a,b=points[0],points[-1]
        grade=[elevation(*q) for q in points]
        levels=[]
        rise=[]
        join_length=min(180.,arc[-1]*.5)
        for y,s in zip(grade,arc):
            travel=min(distance[a]+s,distance[b]+arc[-1]-s)
            u=max(0.,min(1.,travel/155.))
            # Blend onto the shared layer at a merge. Relative OSM layers
            # distinguish crossing decks; their vertical spacing is fitted.
            v=layer-(layer-tier[a])*max(0.,1.-s/join_length)-(layer-tier[b])*max(0.,1.-(arc[-1]-s)/join_length)
            lift=(7.6+max(0.,v-1.)*5.6)*u*u*(3.-2.*u)
            rise.append(lift)
            levels.append(y+lift)
        for k in (0,-1):
            node=points[k]
            if abs(heights.setdefault(node,levels[k])-levels[k])>.001:
                raise ValueError("Bridge junction elevation differs between connected ways")
        if len(points)>3:
            for _ in range(6):
                old=levels[:]
                for i in range(1,len(points)-1):
                    f=(arc[i]-arc[i-1])/(arc[i+1]-arc[i-1])
                    target=old[i-1]+f*(old[i+1]-old[i-1])
                    levels[i]=max(grade[i]+rise[i]*.5,old[i]+(target-old[i])*min(.732,rise[i]*.19))
        result.distribute(points,width,profile,joins,arc=arc,grade=grade,levels=levels,degree=degree)
        if j%10000==0:print("Bridges",j+1,"of",len(bridges),flush=True)
    del bridges,degree,distance,heights
    for j,(points,width,profile) in enumerate(entries(STAGE/"surface.jsonl")):
        if len(points)>2:
            points=list(LineString(points).simplify(.63).coords)
        path=roadways.ribbon(points,width,27.)
        if len(path)<2:continue
        result.distribute(path,width,profile,joins)
        if j%50000==0:print("Roads",j+1,flush=True)
    result.finish()


if __name__=="__main__":
    import argparse
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--staged",action="store_true",help="Use outer_municipal's proposed ownership registry")
    if parser.parse_args().staged:
        from outer_municipal import registry
        prepare(registry())
    else:
        prepare()
