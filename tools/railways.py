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
import shards
import shapely
from shapely import Polygon
from bake_terrain import CACHE, DATA, R, foundation_grid, grid
from strait_pages import verify_source
from map_edges import SOURCES, contains, railway

SOURCE = CACHE/"fujian-261225.osm.pbf"
ISLAND = CACHE/"taiwan-261225.osm.pbf"
OUT = DATA/"city"/"railways.rls"
EAST,NORTH = 100120.,110790.
PITCH = 4000.
LIMIT = 38.
TYPES = ("rail","light_rail","narrow_gauge","tram","subway")
GROUND,BRIDGE,PIER,POLE,PLATFORM = range(5)
TRAIN,URBAN,FAST = range(3)


def features(source):
    """Neighbouring extracts share complete ways. OSM object IDs are global."""
    sources = [source] if isinstance(source, (str,Path)) else source
    seen=set()
    for path in sources:
        how=osmium.filter.TagFilter(*[("railway",k) for k in (*TYPES,"platform","station","halt")],
                                    ("building","train_station"),("building","transportation"),("building","roof"))
        for entity in osmium.FileProcessor(str(path)).with_locations().with_filter(how):
            if not (entity.is_node() or entity.is_way()):continue
            if entity.is_node() and (not entity.location.valid() or not contains(entity.lon,entity.lat)):continue
            key=(entity.is_node(),entity.id)
            if key in seen:continue
            seen.add(key)
            tags=entity.tags
            if tags.get("access")=="private" or tags.get("military") or tags.get("construction"):continue
            if any(tags.get(k)=="yes" for k in ("abandoned","disused","proposed")):continue
            yield entity


def family(tags):
    if tags.get("railway") in ("subway","light_rail","tram") or tags.get("station") in ("subway","light_rail"):
        return URBAN
    if any(tags.get(k)=="yes" for k in ("subway","light_rail","tram")):return URBAN
    return FAST if tags.get("highspeed")=="yes" else TRAIN


def rail_gauge(tags):
    values=sorted({int(v.strip()) for v in tags.get("gauge","").split(";")
                   if v.strip().isascii() and v.strip().isdigit() and 450<=int(v.strip())<=2000})
    return tuple(values[:2])


def gauges(edges,adjacent,info):
    """Propagate reported gauges along connected tracks of the same type.

    Do not let a different line at the same station set a missing width.
    For a two-gauge tag the larger pair straddles the measured centreline.
    """
    best={}
    heap=[]
    for (a,b),(_,_,_,gauge,_,kind,_) in edges.items():
        if not gauge:continue
        for point in (a,b):
            key=(point,kind)
            if key not in best or gauge<best[key][1]:
                best[key]=(0.,gauge)
                heappush(heap,(0.,point,kind,gauge))
    while heap:
        distance,p,kind,gauge=heappop(heap)
        if best[p,kind]!=(distance,gauge):continue
        for q in adjacent[p]:
            _,_,length,known,_,other,_=edges[tuple(sorted((p,q)))]
            if other!=kind or known:continue
            if (distance+length,gauge)<best.get((q,kind),(float("inf"),())):
                best[q,kind]=(distance+length,gauge)
                heappush(heap,(distance+length,q,kind,gauge))
    out={}
    for pair,(_,_,length,gauge,service,kind,_) in edges.items():
        if not gauge:
            near=min((best[p,kind] for p in pair if (p,kind) in best),default=None)
            gauge=near[1] if near else ((762,) if kind=="narrow_gauge" else (1435,))
            info["inferred_gauge_m" if near else "default_gauge_m"]+=length
        info["gauge_"+"_".join(map(str,gauge))+"_m"]+=length
        out[pair]=(service<<3)|(gauge[-1]<<8)|((gauge[0]<<20) if len(gauge)>1 else 0)
    return out


def collect(source):
    nodes={}
    adjacent=defaultdict(set)
    edges={}
    info=Counter()
    platforms=[]
    routes=defaultdict(list)
    stations=[]
    sheds=[]
    for way in features(source):
        t=way.tags
        service=family(t)
        if way.is_node() and t.get("railway") in ("station","halt") and t.get("name"):
            name=t.get("name:zh",t.get("name"))
            stations.append([round(way.lat,6),round(way.lon,6),name[:48],service])
            continue
        if not way.is_way():continue
        if t.get("building") in ("train_station","transportation","roof") and way.is_closed():
            vertices=[((p.lon-119.)*EAST,(26.-p.lat)*NORTH) for p in way.nodes if p.location.valid() and contains(p.lon,p.lat)]
            if len(vertices)>3:
                poly=Polygon(vertices)
                if poly.is_valid and poly.area>250.:sheds.append(poly)
        if t.get("railway") not in (*TYPES,"platform"):continue
        kind=t["railway"]
        try:layer=int(t.get("layer","0"))
        except ValueError:layer=0
        elevated=t.get("bridge","no")!="no" or t.get("location")=="elevated" or layer>0
        tunnel=t.get("location")=="underground" or (layer<0 and not elevated)
        if t.get("tunnel","no")!="no" and not (elevated and t.get("tunnel")=="building_passage"):
            tunnel=True
        unknown=False
        if kind=="subway" and not elevated and t.get("location") not in ("surface","overground") and t.get("layer")!="0":
            # No height evidence. Preserve only the route on the chart.
            unknown=not tunnel
            if unknown:info["unknown_subway_ways"]+=1
        platform=kind=="platform"
        points=list(way.nodes)
        if len(points)<2 or not all(n.location.valid() for n in points):continue
        if platform:
            if not way.is_closed() or tunnel or any(not contains(p.lon,p.lat) for p in points):continue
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
                platforms.append((np.array(fit.centroid.coords[0]),direction,width,elevated,service))
            continue
        gauge=rail_gauge(t)
        electric=not platform and t.get("electrified","no") in ("yes","contact_line")
        for a,b in zip(points,points[1:]):
            clipped=railway(a,b)
            if not clipped:continue
            a,b=clipped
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
                mode=(3 if unknown else 2 if tunnel else int(elevated))+4*service
                routes[(floor((ax+bx)/40000.),floor((az+bz)/40000.),mode)].append((ax,az,bx,bz))
            if tunnel or unknown:
                info["unknown_subway_m" if unknown else "omitted_tunnel_m"]+=length
                continue
            key=tuple(sorted((a.ref,b.ref)))
            if key in edges:continue
            typ=BRIDGE if elevated else GROUND
            for p in [a,b]:
                nodes[p.ref]=((p.lon-119.)*EAST,(26.-p.lat)*NORTH)
            edges[key]=(typ,electric,length,gauge,service,kind,layer)
            adjacent[a.ref].add(b.ref)
            adjacent[b.ref].add(a.ref)
            info[("land_m","bridge_m","","","platform_m")[typ]]+=length
            if service==URBAN:info["urban_bridge_m" if elevated else "urban_land_m"]+=length
            if service==FAST:info["high_speed_m"]+=length
            if electric:info["catenary_m"]+=length
    return nodes,edges,adjacent,info,platforms,routes,stations,sheds


def distance_to_land(edges,adjacent):
    """A way boundary is not a ramp. Propagate from actual bridge ends."""
    graph=defaultdict(dict)
    for (a,b),(kind,_,length,*_) in edges.items():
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


def ground(points, *, sample=grid):
    """Bilinear interpolation in grid coordinates, clamped to sea level."""
    longitude=points[:,0]/EAST+119.
    latitude=26.-points[:,1]/NORTH
    code=np.floor(longitude).astype(int)*100+np.floor(latitude).astype(int)
    answer=np.empty(len(points))
    for key in np.unique(code):
        use=(code==key)
        lon,lat=divmod(int(key),100)
        page=sample(CACHE/f"N{lat:02}E{lon:03}.hgt.gz",lon,lat)
        x=(longitude[use]-lon)*R
        y=(latitude[use]-lat)*R
        i,j=np.minimum(R-1,x.astype(int)),np.minimum(R-1,y.astype(int))
        u,v=x-i,y-j
        answer[use]=(1.-v)*((1.-u)*page[j,i]+u*page[j,i+1])+v*((1.-u)*page[j+1,i]+u*page[j+1,i+1])
    return np.maximum(0.,answer)


def align_decks(points):
    """Rebase track and platform clearances onto the corrected shoreline.

    At a low approach the rendered bed follows the terrain. At full bridge
    height preserve the existing deck level, not the old pier footing. The
    transition matches the grade blend in native/shaders/railway.gdshader.
    Both endpoints of a shared chord read the same datum before batching.
    """
    floor_y = ground(points)
    rise = points[:,2] + np.where(points[:,3] == PLATFORM, .87, .22)
    elevated = (points[:,2] > 0.) & (rise > .8)
    if np.any(elevated):
        level = ground(points[elevated], sample=foundation_grid)
        t = np.clip((rise[elevated]-.8) / (3.4-.8), 0., 1.)
        rise[elevated] += (level-floor_y[elevated])*t*t*(3.-2.*t)
    return floor_y, rise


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
    for (i,j,code),records in sorted(buckets.items()):
        kind=code&7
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
    print("Collected",len(edges),"surface links",len(platforms),"platforms",flush=True)
    distance=distance_to_land(edges,adjacent)
    profile=gauges(edges,adjacent,info)
    # Keep a shared level at every junction. A positive layer number is
    # relative, so the increment between stacked lines is a fitted value.
    level={p:min(max(1,min(4,edges[tuple(sorted((p,q)))][6])) for q in adjacent[p]) for p in distance}
    def bridge_rise(a,b,t,length):
        rem=min(distance[a]+length*t,distance[b]+length*(1.-t))
        ramp=min(1.,rem/153.)
        tier=level[a]*(1.-t)+level[b]*t
        return (9.4+(tier-1.)*5.6)*ramp*ramp*(3.-2.*ramp)
    points=[]
    paths=[]
    for chain in runs(nodes,edges,adjacent):
        first=len(points)
        for a,b in zip(chain,chain[1:]):
            pair=tuple(sorted((a,b)))
            kind,electric,length,*_=edges[pair]
            x,z=nodes[a];u,v=nodes[b]
            count=max(1,ceil(length/LIMIT))
            if kind==BRIDGE and distance[a]==distance[b]==0.:count=max(2,count)
            for i in range(count):
                t=i/count
                lift=bridge_rise(a,b,t,length) if kind==BRIDGE else 0.
                points.append((x+(u-x)*t,z+(v-z)*t,lift,kind,electric,profile[pair]))
        end_rise=bridge_rise(a,b,1.,length) if kind==BRIDGE else 0.
        points.append((*nodes[chain[-1]],end_rise,kind,electric,profile[pair]))
        paths.append((first,len(points),chain[0]==chain[-1]))
    pairs=list(edges)
    lines=shapely.linestrings([[nodes[a],nodes[b]] for a,b in pairs])
    rail_index=shapely.STRtree(lines)
    for center,axis,width,elevated,service in platforms:
        # Match each platform to a nearby, approximately parallel track.
        # Never turn a mapped underground platform into a surface obstacle.
        point=shapely.Point(center)
        candidates=[]
        for i in rail_index.query(point,predicate="dwithin",distance=36.):
            pair=pairs[i]
            if elevated and edges[pair][0]!=BRIDGE:continue
            if service==URBAN and edges[pair][4]!=URBAN:continue
            dx=np.subtract(nodes[pair[1]],nodes[pair[0]])
            cosine=abs(axis@dx)/(hypot(*axis)*hypot(*dx))
            if cosine<.70:continue
            candidates.append((lines[i].distance(point)+12.*(1.-cosine),int(i)))
        if not candidates:
            info["unmatched_platforms"]+=1
            continue
        _,index=min(candidates)
        a,b=pairs[index]
        kind,_,length,*_=edges[a,b]
        position=shapely.line_locate_point(lines[index],point,normalized=True)
        rise=bridge_rise(a,b,position,length) if kind==BRIDGE else 0.
        info["platforms"]+=1
        if rise>1.:info["raised_platforms"]+=1
        count=ceil(hypot(*axis)/LIMIT)
        for k in range(count+1):
            points.append((*(center+axis*(k/count-.5)),rise,PLATFORM,width,0))
        paths.append((len(points)-count-1,len(points),False))
    xyz=np.asarray(points)
    height,clearance=align_decks(xyz)
    # Angles and widths are physical metres. The fixed atlas scale is a
    # storage projection and differs by several percent across the strait.
    lat=np.deg2rad(26.-xyz[:,1]/NORTH)
    q=1.-.00669437999014*np.sin(lat)**2
    meridian=6378137.*np.pi/180./np.sqrt(q)
    metric=np.column_stack((meridian*np.cos(lat)/EAST,meridian*(1.-.00669437999014)/q/NORTH))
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
        meters=metric[start:end]
        local=diff*(meters[1:]+meters[:-1])*.5
        lengths=np.linalg.norm(local,axis=1)
        sides=local[:,[1,0]]*np.array([1.,-1.])/lengths[:,None]
        normal=np.vstack([sides[0],sides])
        if len(sides)>1:
            normal[1:-1]=sides[:-1]+sides[1:]
            normal[1:-1]/=np.maximum(.66,np.sum(normal[1:-1]*sides[1:],axis=1))[:,None]
        if closed:
            n=sides[0]+sides[-1]
            normal[0]=normal[-1]=n/max(.66,float(n@sides[0]))
        normal/=meters
        sides/=meters[:-1]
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
            rise_a,rise_b=clearance[start+k:start+k+2]
            y=height[start+k]+rise_a;dy=height[start+k+1]+rise_b-y
            # The four CustomData values are endpoint offsets from grade
            # and the miter correction. Negative far-end rise marks an
            # electrified chord. The magnitude remains height above grade.
            write(typ|int(a[5]),x+dx*.5,z+dz*.5,[nx,0,dx,x, 0,1,dy,y, nz,0,dz,z, rise_a,(-rise_b if typ!=PLATFORM and a[4] else rise_b),tx,tz])
            # The ramp sets pier spacing. Extending a pier down to the
            # waterline must not introduce an extra support on an approach.
            if typ==BRIDGE and pier_gap>=27. and a[2]+.22>2.7:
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
    # One station may interchange between several services. Keep its own
    # tag and mark nearby through tracks and platforms for the map filters.
    for stop in stations:
        y,x,_,kind=stop
        point=shapely.Point((x-119.)*EAST,(26.-y)*NORTH)
        mask=1<<kind
        for index in rail_index.query(point,predicate="dwithin",distance=170.):
            mask|=1<<edges[pairs[index]][4]
        stop[3]=mask
        if mask&2:info["urban_labels"]+=1
        if mask&4:info["highspeed_labels"]+=1
    with out.open("wb") as dst:
        dst.write(struct.pack("<4sI",b"RR02",len(buckets)))
        for key,rows in sorted(buckets.items()):
            data=np.asarray(rows,"<f4")
            assert data.shape==(len(rows),16) and np.isfinite(data).all()
            dst.write(struct.pack("<iiII",*key,len(rows)))
            dst.write(data.tobytes())
    # Small scale map. Preserve subsurface connectivity here without
    # placing a second set of surface solids over the mountain.
    with out.with_name("railway-map.rlm").open("wb") as dst:
        dst.write(struct.pack("<4sI",b"RM02",len(routes)))
        for key,lines in sorted(routes.items()):
            dst.write(struct.pack("<iiII",*key,len(lines)))
            dst.write(np.asarray(lines,"<f4").tobytes())
        encoded=json.dumps(sorted(stations),ensure_ascii=False,separators=(",",":")).encode("utf8")
        dst.write(struct.pack("<I",len(encoded)))
        dst.write(encoded)
    info["station_labels"]=len(stations)
    counts=Counter()
    for (_,_,kind),records in buckets.items():counts[kind&7]+=len(records)
    report={**{key:round(v) for key,v in sorted(info.items())},
            "batch_count":len(buckets),"instances":dict(counts),"size":out.stat().st_size}
    out.with_name("railways.json").write_text(json.dumps(report,sort_keys=True,indent=2)+"\n",
                                              encoding="utf8",newline="\n")
    if out.name in shards.LAYERS:shards.settle(out.parent)
    print(json.dumps(report),flush=True)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--source",type=Path,action="append",help="override extracts, repeat to combine")
    cli.add_argument("--out",type=Path,default=OUT)
    args=cli.parse_args()
    if not args.source:
        for file in SOURCES:verify_source(file)
    generate(args.source or SOURCES,args.out)
