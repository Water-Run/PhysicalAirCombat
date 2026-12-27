# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake civil rail centrelines into the same transforms used by drawing and contacts.

Geometry in data/city is a separate ODbL database, © OpenStreetMap contributors.
The optional PBF is read only. Closed, planned and subsurface track is excluded.
No network connection is used during generation or flight.
"""
import argparse
from collections import Counter,defaultdict
from heapq import heappop, heappush
from math import ceil, cos, floor, hypot, radians
from pathlib import Path
import json
import struct
import numpy as np
import osmium
import shapely
from shapely import Polygon
from bake_terrain import CACHE, DATA, grid

SOURCE = CACHE/"fujian-261225.osm.pbf"
OUT = DATA/"city"/"railways.rls"
EAST,NORTH = 100120.,110790.
PITCH = 4000.
LIMIT = 38.
TYPES = ("rail","light_rail","narrow_gauge","tram","subway")
GROUND,BRIDGE,PIER,POLE,PLATFORM = range(5)


def collect(source):
    nodes={}
    adjacent=defaultdict(set)
    edges={}
    info=Counter()
    platforms=[]
    routes=defaultdict(list)
    stations=[]
    sheds=[]
    how=osmium.filter.TagFilter(*[("railway",k) for k in (*TYPES,"platform","station","halt")],
                                 ("building","train_station"),("building","transportation"),("building","roof"))
    for way in osmium.FileProcessor(str(source)).with_locations().with_filter(how):
        t=way.tags
        if way.is_node() and t.get("railway") in ("station","halt") and t.get("name"):
            if t.get("station") not in ("subway","light_rail") and t.get("subway")!="yes":
                name=t.get("name:zh",t.get("name"))
                stations.append([round(way.lat,6),round(way.lon,6),name[:48]])
            continue
        if not way.is_way():continue
        if t.get("building") in ("train_station","transportation","roof") and way.is_closed():
            vertices=[((p.lon-119.)*EAST,(26.-p.lat)*NORTH) for p in way.nodes if p.location.valid()]
            if len(vertices)>3:
                poly=Polygon(vertices)
                if poly.is_valid and poly.area>250.:sheds.append(poly)
        if t.get("railway") not in (*TYPES,"platform"):continue
        kind=t["railway"]
        if t.get("access")=="private" or t.get("construction") or t.get("abandoned")=="yes":
            continue
        tunnel=t.get("tunnel","no")!="no" or t.get("location")=="underground"
        elevated=t.get("bridge","no")!="no" or t.get("location")=="elevated"
        if kind=="subway" and not elevated and t.get("location")!="surface":
            tunnel=True
        platform=kind=="platform"
        points=list(way.nodes)
        if len(points)<2 or not all(n.location.valid() for n in points):continue
        if platform:
            if not way.is_closed() or tunnel or elevated:continue
            shape=Polygon([((p.lon-119.)*EAST,(26.-p.lat)*NORTH) for p in points])
            if not shape.is_valid or shape.area<4.:continue
            fit=shape.minimum_rotated_rectangle
            if shape.area<.62*fit.area:continue
            q=np.asarray(fit.exterior.coords)
            edges_xy=q[1:3]-q[:2]
            direction=edges_xy[np.argmax(np.linalg.norm(edges_xy,axis=1))]
            length=float(np.linalg.norm(direction))
            width=fit.area/length
            if 1.1<width<24. and 9.<length<800.:
                platforms.append((np.array(fit.centroid.coords[0]),direction,width))
            continue
        electric=not platform and t.get("electrified","no") in ("yes","contact_line")
        for a,b in zip(points,points[1:]):
            length=hypot((a.lon-b.lon)*111320.*cos(radians((a.lat+b.lat)*.5)),(a.lat-b.lat)*NORTH)
            if length<.15:continue
            x,z=(a.lon-119.)*EAST,(26.-a.lat)*NORTH
            ex,ez=(b.lon-119.)*EAST,(26.-b.lat)*NORTH
            subdivisions=max(1,ceil(length/8000.))
            for j in range(subdivisions):
                u=j/subdivisions
                v=(j+1)/subdivisions
                ax,az=x+u*(ex-x),z+u*(ez-z)
                bx,bz=x+v*(ex-x),z+v*(ez-z)
                routes[(floor((ax+bx)/40000.),floor((az+bz)/40000.),2 if tunnel else int(elevated))].append((ax,az,bx,bz))
            if tunnel:
                info["omitted_tunnel_m"]+=length
                continue
            key=tuple(sorted((a.ref,b.ref)))
            if key in edges:continue
            typ=BRIDGE if elevated else GROUND
            for p in [a,b]:
                nodes[p.ref]=((p.lon-119.)*EAST,(26.-p.lat)*NORTH)
            edges[key]=(typ,electric,length)
            adjacent[a.ref].add(b.ref)
            adjacent[b.ref].add(a.ref)
            info[("land_m","bridge_m","","","platform_m")[typ]]+=length
            if electric:info["catenary_m"]+=length
    return nodes,edges,adjacent,info,platforms,routes,stations,sheds


def distance_to_land(edges,adjacent):
    """A way boundary is not a ramp. Propagate from actual bridge ends."""
    graph=defaultdict(dict)
    for (a,b),(kind,_,length) in edges.items():
        if kind!=BRIDGE:continue
        graph[a][b]=graph[b][a]=length
    d={p:(0. if len(links)==1 or len(links)<len(adjacent[p]) else 1.e9) for p,links in graph.items()}
    heap=[(0.,p) for p in sorted(d) if d[p]==0.]
    while heap:
        length,p=heappop(heap)
        if length>d[p]:continue
        for q,cost in graph[p].items():
            if length+cost<d[q]:
                d[q]=length+cost
                heappush(heap,(d[q],q))
    return d


def ground(points):
    """Bilinear interpolation on the same 900 samples/degree relief."""
    longitude=points[:,0]/EAST+119.
    latitude=26.-points[:,1]/NORTH
    code=np.floor(longitude).astype(int)*100+np.floor(latitude).astype(int)
    answer=np.empty(len(points))
    for key in np.unique(code):
        use=(code==key)
        lon,lat=divmod(int(key),100)
        page=grid(CACHE/f"N{lat:02}E{lon:03}.hgt.gz",lon,lat)
        x=(longitude[use]-lon)*900.
        y=(latitude[use]-lat)*900.
        i,j=np.minimum(899,x.astype(int)),np.minimum(899,y.astype(int))
        u,v=x-i,y-j
        answer[use]=(1.-v)*((1.-u)*page[j,i]+u*page[j,i+1])+v*((1.-u)*page[j+1,i]+u*page[j+1,i+1])
    return np.maximum(0.,answer)


def runs(nodes,edges,adjacent):
    """Traverse uninterrupted stretches once. Preserve split and closed ways."""
    used=set()
    for start in sorted(adjacent,key=lambda a:(len(adjacent[a])==2,a)):
        for first in sorted(adjacent[start]):
            pair=tuple(sorted((start,first)))
            if pair in used:continue
            path=[start]
            a,b=start,first
            while True:
                key=tuple(sorted((a,b)))
                if key in used:break
                path.append(b)
                used.add(key)
                if len(adjacent[b])!=2:break
                a,b=b,next(p for p in adjacent[b] if p!=a)
            yield path
    assert len(used)==len(edges)


def clear_infill(buckets,out,sheds,column,city):
    """Exclude only generated infill overlapping a visible right of way.

    Keep original district records intact. Both runtime readers consume
    these sorted record numbers. Real footprint polygons stay untouched.
    """
    blocks=[]
    docks=[]
    for (i,j,kind),records in sorted(buckets.items()):
        if kind not in (GROUND,BRIDGE,PLATFORM):continue
        rows=np.asarray(records)
        a=rows[:,[3,11]]+np.array([(i+.5)*PITCH,(j+.5)*PITCH])
        b=a+rows[:,[2,10]]
        if kind==PLATFORM:
            docks.extend(zip((a+b)*.5,rows))
        w=np.full(len(records),3.15) if kind!=PLATFORM else np.hypot(rows[:,0],rows[:,8])+.23
        blocks.append(np.column_stack([a,b,w,rows[:,7]-1.09,rows[:,6]]))
    routes=np.concatenate(blocks)
    lines=shapely.linestrings(routes[:,:4].reshape(-1,2,2))
    index=shapely.STRtree(lines)
    points=shapely.points([xy for xy,r in docks])
    dock_index=shapely.STRtree(points)
    shelters=[]
    for poly in sheds:
        covered=dock_index.query(poly,predicate="contains")
        if len(covered)<2:continue
        roof=poly.minimum_rotated_rectangle
        shelters.append((roof.centroid.x,roof.centroid.y,roof.area,
                         max(docks[i][1][7] for i in covered)+9.0,covered))
    ignore={}
    for district in json.loads((city/"districts.json").read_text("utf8")):
        key=district["key"]
        with (city/(key+".blocks")).open("rb") as f:
            tag,count,lon,lat,e,n=struct.unpack("<4sIdddd",f.read(40))
            assert tag==b"BL01"
            bld=np.fromfile(f,dtype="<f4",count=10*count).reshape(-1,10)
        # A measured transport building above a mapped platform is a
        # canopy at track level. Preserve its actual outline and roof.
        covers=[]
        if len(bld):
            for ex,sz,area,minimum,covered in shelters:
                bx=(ex/EAST+119.-lon)*e
                bz=(sz/NORTH+lat-26.)*n
                if abs(bx)>district["width"]*.5+30. or abs(bz)>district["height"]*.5+30.:continue
                candidates=np.flatnonzero((abs(bld[:,0]-bx)<3.) & (abs(bld[:,1]-bz)<3.) &
                    (bld[:,9]==0) & (abs(bld[:,3]*bld[:,5]/area-1.)<.13))
                if len(candidates)!=1:continue
                idx=int(candidates[0])
                block=bld[idx]
                top=max(float(block[2]+block[4]),float(minimum))
                covers.append([idx,float(block[8]),round(top,3),floor(block[0]/2000.),floor(block[1]/2000.)])
                for j in covered:
                    (x0,z0),r=docks[j]
                    base_y=r[7]+r[6]*.5
                    column(PIER,x0,z0,base_y-.08,1.,0.,.58,.58,top-1.24-base_y)
        if covers:ignore[key]={"count":count,"skip":[],"covers":covers}
        ids=np.flatnonzero(bld[:,9]==1)
        if not len(ids):continue
        x,z,h,w,rise,depth,yaw=bld[ids,:7].T
        # Convert the posed local corners into the rail atlas projection.
        dx=.5*w[:,None]*np.array([-1,1,1,-1])
        dz=.5*depth[:,None]*np.array([-1,-1,1,1])
        c=np.cos(yaw[:,None]);s=np.sin(yaw[:,None])
        xx=(lon-119.)*EAST+(x[:,None]+dx*c+dz*s)*EAST/e
        zz=(26.-lat)*NORTH+(z[:,None]-dx*s+dz*c)*NORTH/n
        boxes=shapely.polygons(np.stack([xx,zz],axis=2))
        left,right=index.query(boxes,predicate="dwithin",distance=13.)
        if not len(left):continue
        near=shapely.distance(boxes[left],lines[right])<routes[right,4]
        near&=h[left]+rise[left]+2.5>routes[right,5]+np.minimum(0.,routes[right,6])
        selected=sorted(set(ids[left[near]].tolist()))
        if selected:ignore.setdefault(key,{"count":count})["skip"]=selected
    out.write_text(json.dumps(ignore,sort_keys=True,separators=(",",":"))+"\n",encoding="utf8",newline="\n")
    return sum(len(v["skip"]) for v in ignore.values())


def generate(source,out,city=DATA/"city"):
    nodes,edges,adjacent,info,platforms,routes,stations,sheds=collect(source)
    distance=distance_to_land(edges,adjacent)
    points=[]
    paths=[]
    for chain in runs(nodes,edges,adjacent):
        first=len(points)
        for a,b in zip(chain,chain[1:]):
            kind,electric,length=edges[tuple(sorted((a,b)))]
            x,z=nodes[a];u,v=nodes[b]
            count=max(1,ceil(length/LIMIT))
            if kind==BRIDGE and distance[a]==distance[b]==0.:count=max(2,count)
            for i in range(count):
                t=i/count
                lift=0.
                if kind==BRIDGE:
                    rem=min(distance[a]+length*t,distance[b]+length*(1.-t))
                    ramp=min(1.,rem/153.)
                    lift=9.4*ramp*ramp*(3.-2.*ramp)
                points.append((x+(u-x)*t,z+(v-z)*t,lift,kind,electric))
        ramp=min(1.,distance.get(chain[-1],0.)/153.) if kind==BRIDGE else 0.
        points.append((*nodes[chain[-1]],9.4*ramp*ramp*(3.-2.*ramp),kind,electric))
        paths.append((first,len(points),chain[0]==chain[-1]))
    info["platforms"]=len(platforms)
    for center,axis,width in platforms:
        count=ceil(hypot(*axis)/LIMIT)
        for k in range(count+1):
            points.append((*(center+axis*(k/count-.5)),0.,PLATFORM,width))
        paths.append((len(points)-count-1,len(points),False))
    xyz=np.asarray(points)
    height=ground(xyz)
    buckets=defaultdict(list)
    fixtures=set()
    proposed_masts=[]

    def write(kind,x,z,row):
        i,j=floor(x/PITCH),floor(z/PITCH)
        row[3]-=(i+.5)*PITCH
        row[11]-=(j+.5)*PITCH
        buckets[(i,j,kind)].append(row)

    def column(kind,x,z,y,nx,nz,radius,depth,h):
        index=(kind,round(x*1.4),round(z*1.4))
        if index in fixtures or h<.35:return
        fixtures.add(index)
        write(kind,x,z,[nx*radius,0,-nz*depth,x, 0,h,0,y, nz*radius,0,nx*depth,z, 0,0,0,0])

    for start,end,closed in paths:
        rows=xyz[start:end]
        path=rows[:,:2]
        diff=path[1:]-path[:-1]
        lengths=np.linalg.norm(diff,axis=1)
        sides=diff[:,[1,0]]*np.array([1.,-1.])/lengths[:,None]
        normal=np.vstack([sides[0],sides])
        if len(sides)>1:
            normal[1:-1]=sides[:-1]+sides[1:]
            normal[1:-1]/=np.maximum(.66,np.sum(normal[1:-1]*sides[1:],axis=1))[:,None]
        if closed:
            n=sides[0]+sides[-1]
            normal[0]=normal[-1]=n/max(.66,float(n@sides[0]))
        pier_gap=35.
        pole_gap=61.
        for k in range(len(rows)-1):
            a,b=rows[k:k+2]
            dx,dz=diff[k]
            typ=int(a[3])
            nx,nz=normal[k]
            tx,tz=normal[k+1]-normal[k]
            x,z=a[:2]
            if typ==PLATFORM:
                nx*=a[4]*.5
                nz*=a[4]*.5
                tx=tz=0.
            extra=.87 if typ==PLATFORM else .22
            rise_a=extra+a[2];rise_b=extra+b[2]
            y=height[start+k]+rise_a;dy=height[start+k+1]+rise_b-y
            # The four CustomData values are endpoint offsets from grade
            # and the miter correction. Negative far-end rise marks an
            # electrified chord. The magnitude remains height above grade.
            write(typ,x+dx*.5,z+dz*.5,[nx,0,dx,x, 0,1,dy,y, nz,0,dz,z, rise_a,(-rise_b if typ!=PLATFORM and a[4] else rise_b),tx,tz])
            if typ==BRIDGE and pier_gap>=27. and rise_a>2.7:
                rx,rz=sides[k]
                column(PIER,x,z,height[start+k]-.48,rx,rz,1.87,1.59,rise_a-.61)
                pier_gap=0.
            if typ!=PLATFORM and a[4] and pole_gap>=53.:
                rx,rz=sides[k]
                proposed_masts.append([x,z,y,rx,rz])
                pole_gap=0.
            pier_gap+=lengths[k]
            pole_gap+=lengths[k]
    # At double tracks and in yards, never put a mast in the other
    # track. Choose the free side and leave the span clear when neither
    # side has clearance. The arm faces back towards its own track.
    if proposed_masts:
        lines=shapely.linestrings([ [nodes[a],nodes[b]] for a,b in edges ])
        rail_index=shapely.STRtree(lines)
        posts=np.asarray(proposed_masts)
        for sign in (1.,-1.):
            loc=posts[:,:2]+sign*posts[:,3:]*2.36
            hits=rail_index.query(shapely.points(loc),predicate="dwithin",distance=2.11)
            free=np.ones(len(posts),bool)
            free[hits[0]]=False
            for pos,(_,_,height_,rx,rz) in zip(loc[free],posts[free]):
                column(POLE,*pos,height_-.65,sign*rx,sign*rz,.18,.22,6.85)
            posts=posts[~free]
        info["omitted_conflicting_masts"]=len(posts)
    out.parent.mkdir(parents=True,exist_ok=True)
    info["excluded_infill"]=clear_infill(buckets,out.with_name("rail-clearance.json"),sheds,column,city)
    with out.open("wb") as dst:
        dst.write(struct.pack("<4sI",b"RR01",len(buckets)))
        for key,rows in sorted(buckets.items()):
            data=np.asarray(rows,"<f4")
            assert data.shape==(len(rows),16) and np.isfinite(data).all()
            dst.write(struct.pack("<iiII",*key,len(rows)))
            dst.write(data.tobytes())
    # Small scale map. Preserve subsurface connectivity here without
    # placing a second set of surface solids over the mountain.
    with out.with_name("railway-map.rlm").open("wb") as dst:
        dst.write(struct.pack("<4sI",b"RM01",len(routes)))
        for key,lines in sorted(routes.items()):
            dst.write(struct.pack("<iiII",*key,len(lines)))
            dst.write(np.asarray(lines,"<f4").tobytes())
        encoded=json.dumps(sorted(stations),ensure_ascii=False,separators=(",",":")).encode("utf8")
        dst.write(struct.pack("<I",len(encoded)))
        dst.write(encoded)
    info["station_labels"]=len(stations)
    counts=Counter()
    for (_,_,kind),records in buckets.items():counts[kind]+=len(records)
    print(json.dumps({**{key:round(v) for key,v in sorted(info.items())},
                "batch_count":len(buckets),"instances":dict(counts),"size":out.stat().st_size}))


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--source",type=Path,default=SOURCE)
    cli.add_argument("--out",type=Path,default=OUT)
    args=cli.parse_args()
    generate(args.source,args.out)
