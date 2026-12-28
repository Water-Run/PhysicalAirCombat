# SPDX-License-Identifier: GPL-3.0-or-later
"""Build road and bridge ribbons from a connected OpenStreetMap network.

A bridge is one swept cross-section with shared stations, including corner
fillets, parapets and the soffit. OSM way boundaries are not height breaks.
A multi-source shortest path gives distance to the nearest landing.
"""
from array import array
from collections import Counter,defaultdict
from heapq import heappush,heappop
from math import ceil,cos,floor,hypot,sin,atan2
from pathlib import Path
import struct
import zlib

import numpy as np
from shapely import LineString,box,get_parts


class Mesh:
    """Same packed numeric surface format as the district footprints."""
    def __init__(self):
        self.vertices=array('f')
        self.indices=array('I')
    def quad(self,a,b,c,d,normal,ua,ub,va,vb,style,s0,s1):
        start=len(self.vertices)//10
        nx,ny,nz=normal
        for p,u,v,s in ((a,ua,va,s0),(b,ub,va,s0),(c,ub,vb,s1),(d,ua,vb,s1)):
            self.vertices.extend((p[0],p[1],p[2],nx,ny,nz,u,v,style,s))
        self.indices.extend((start,start+1,start+2,start,start+2,start+3))
    def packed(self):
        a=np.frombuffer(self.vertices,dtype=np.float32).reshape(-1,10)
        assert np.isfinite(a).all()
        return b''.join(a[:,i:j].tobytes() for i,j in ((0,3),(3,6),(6,8),(8,10)))+self.indices.tobytes()


def write(out,meshes):
    with Path(out).open("wb") as f:
        f.write(struct.pack("<4sI",b'WL01',len(meshes)))
        for key,m in sorted(meshes.items()):
            raw=m.packed()
            payload=zlib.compress(raw,5)
            f.write(struct.pack('<iiIIII',*key,len(m.vertices)//10,len(m.indices),len(raw),len(payload)))
            f.write(payload)


def interpolate(a,b,t):
    return a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t


def length(a,b):
    return hypot(b[0]-a[0],b[1]-a[1])


def ribbon(points,width,spacing):
    # Round short polygon corners without moving either end station.
    way=[points[0]]
    for p in points[1:]:
        if length(way[-1],p)>.11:way.append(p)
    if len(way)<2:return []
    smooth=[way[0]]
    for a,b,c in zip(way,way[1:],way[2:]):
        before=length(a,b)
        after=length(b,c)
        reach=min(before*.373,after*.373,1.24*width,22.)
        if reach<.27:
            smooth.append(b)
            continue
        p,q=interpolate(b,a,reach/before),interpolate(b,c,reach/after)
        angle=((b[0]-a[0])*(c[0]-b[0])+(b[1]-a[1])*(c[1]-b[1]))/(before*after)
        if angle>.994:
            smooth.append(b)
            continue
        pieces=6 if angle<.79 else 3
        for step in range(pieces+1):
            t=step/pieces
            smooth.append(interpolate(interpolate(p,b,t),interpolate(b,q,t),t))
    smooth.append(way[-1])
    sampled=[smooth[0]]
    for a,b in zip(smooth,smooth[1:]):
        n=max(1,ceil(length(a,b)/spacing))
        for k in range(1,n+1):
            p=interpolate(a,b,k/n) if k<n else b
            if length(sampled[-1],p)>.012:sampled.append(p)
    return sampled


def chains(roads, extra_anchors=()):
    # Weld compatible elevated ways at a through joint. At a true branch
    # preserve the common centre and leave room for turning traffic.
    graph=defaultdict(list)
    spans=[]
    flat=[]
    anchors=set(extra_anchors)
    for points,width,elevated,kind in roads:
        if len(points)<2:continue
        if elevated:
            index=len(spans)
            spans.append((points,width,kind))
            graph[points[0]].append(index)
            graph[points[-1]].append(index)
        else:
            anchors.update(points)
            flat.append((points,width,kind))
    used=set()
    runs=[]
    for index,(path,w,kind) in enumerate(spans):
        if index in used:continue
        used.add(index)
        current=list(path)
        for _ in range(2):
            while len(graph[current[-1]])==2 and current[-1] not in anchors:
                candidates=[k for k in graph[current[-1]] if k not in used]
                if len(candidates)!=1:break
                k=candidates[0]
                nxt,thick,other=spans[k]
                # The full-strait input carries lane, service and layer
                # metadata. A change of profile needs a new cross-section.
                if isinstance(kind,tuple) and other!=kind:break
                if abs(thick-w)>max(1.,.22*w):break
                used.add(k)
                seq=nxt if current[-1]==nxt[0] else nxt[::-1]
                current.extend(seq[1:])
            current.reverse()
        runs.append((current,w,kind))
    return runs,flat,anchors


def landings(runs,anchors):
    graph=defaultdict(dict)
    degree=Counter()
    prepared=[]
    for path,w,kind in runs:
        stations=ribbon(path,w,13.)
        if len(stations)<2:continue
        if len(stations)==2 and length(*stations)>5.:
            stations.insert(1,interpolate(stations[0],stations[1],.5))
        lengths=[0.]
        for a,b in zip(stations,stations[1:]):
            lengths.append(lengths[-1]+length(a,b))
        start,end=stations[0],stations[-1]
        graph[start][end]=min(graph[start].get(end,1.e20),lengths[-1])
        graph[end][start]=graph[start][end]
        degree.update((start,end))
        prepared.append((stations,w,lengths,kind))
    distance={node:0. if node in anchors or degree[node]==1 else 1.e18 for node in graph}
    heap=[]
    for node,v in distance.items():
        if v==0.:heappush(heap,(0.,node))
    while heap:
        d,p=heappop(heap)
        if d>distance[p]:continue
        for q,k in graph[p].items():
            if d+k<distance[q]:
                distance[q]=d+k
                heappush(heap,(d+k,q))
    return prepared,degree,distance


def crop(roads,bounds):
    left,top,right,bottom=bounds
    window=box(*bounds)
    for points,width,bridge,kind in roads:
        if not points:continue
        if all(left<=x<=right and top<=z<=bottom for x,z in points):
            yield [tuple(p) for p in points],width,bridge,kind
            continue
        for path in get_parts(LineString(points).intersection(window)):
            if path.geom_type=="LineString" and not path.is_empty:
                yield list(path.coords),width,bridge,kind


def cross_sections(points,width,heights,clearance):
    results=[]
    for index,((x,z),level,d) in enumerate(zip(points,heights,clearance)):
        a=points[max(index-1,0)]
        b=points[min(index+1,len(points)-1)]
        heading=atan2(b[1]-a[1],b[0]-a[0])
        px,pz=-sin(heading),cos(heading)
        def at(offset,dy):
            return (x+px*offset,level+dy,z+pz*offset)
        half=.5*width
        slab=min(.937,max(.084,d*.774))
        inner=half-min(.29,.042*width)
        rail=min(.87,max(.25,width*.048))
        results.append((at(-half,0.),at(half,0.),at(-half,-slab),at(half,-slab),
                        at(-half,rail),at(-inner,rail),at(inner,rail),at(half,rail),px,pz))
    return results


def build(city,catalog,exclude,cell,bounds,output):
    curves=defaultdict(Mesh)
    spans,flat,anchors=chains(crop(catalog["roads"],bounds))
    bridges,degree,distances=landings(spans,anchors)
    terrain=city.ground.height
    stats=Counter()
    common={}
    max_error=0.
    open_error=0.
    for elevated,network in ((True,bridges),(False,flat)):
        for record in network:
            if elevated:
                points,width,arc,kind=record
            else:
                points,width,kind=record
                if width<4.8 or kind in ('service','living_street','pedestrian'):continue
                way=LineString(points).simplify(.63)
                if way.length<4.5:continue
                points=ribbon(list(way.coords),width,27.)
                if len(points)<2:continue
                arc=[0.]
                for a,b in zip(points,points[1:]):arc.append(arc[-1]+length(a,b))
            if arc[-1]<.5:continue
            ground=[terrain(*q) for q in points]
            if elevated:
                d0,d1=distances[points[0]],distances[points[-1]]
                # Zero slope where the transition meets the surface and at
                # full height. All ways sharing an elevated endpoint use
                # exactly the same height there, independent of way length.
                travel=[min(d0+s,d1+arc[-1]-s) for s in arc]
                u=[min(1.,max(0.,d/155.)) for d in travel]
                rise=[7.6*v*v*(3.-2.*v) for v in u]
                for k in [0,-1]:
                    if degree[points[k]]==1 or points[k] in anchors:
                        open_error=max(open_error,abs(rise[k]))
                    pos=points[k]
                    h=ground[k]+rise[k]
                    max_error=max(max_error,abs(common.setdefault(pos,h)-h))
            else:
                rise=[0.]*len(ground)
            levels=[v+q for v,q in zip(ground,rise)]
            if elevated and len(levels)>3:
                # Attenuate DEM ripples over open water. Keep both endpoints
                # exact, including the height of a multi-way interchange.
                for iteration in range(6):
                    orig=levels[:]
                    for k in range(1,len(levels)-1):
                        t=(arc[k]-arc[k-1])/(arc[k+1]-arc[k-1])
                        linear=orig[k-1]+t*(orig[k+1]-orig[k-1])
                        amount=min(.732,rise[k]*.19)
                        levels[k]=max(ground[k]+rise[k]*.5,orig[k]+(linear-orig[k])*amount)
            sections=cross_sections(points,width,levels,rise)
            last_support=-99.
            for k,(a,b) in enumerate(zip(points,points[1:])):
                x,z=interpolate(a,b,.5)
                if exclude[cell(x,z)] or exclude[cell(*a)] or exclude[cell(*b)]:continue
                s,t=arc[k],arc[k+1]
                tile=floor(x/2000.),floor(z/2000.)
                mesh=curves[tile]
                first,second=sections[k:k+2]
                g0,g1=ground[k:k+2]
                h0,h1=levels[k:k+2]
                mesh.quad(first[0],first[1],second[1],second[0],(0,1,0),-width*.5,width*.5,
                          s,t,width,g0,g1)
                if not elevated:
                    stats['road_m']+=t-s
                    continue
                stats['bridge_m']+=t-s
                h=(h0+h1)*.5
                gap=(h0+h1-g0-g1)*.5
                if gap<.058:continue
                mesh.quad(first[2],first[3],second[3],second[2],(0,-1,0),0,width,s,t,-1.,g0,g1)
                nx,nz=first[8:]
                rail=(degree[points[0]]<=2 or s>width*.62) and (degree[points[-1]]<=2 or arc[-1]-t>width*.62)
                for side in (0,1):
                    ix=4 if side==0 else 7
                    ib=5 if side==0 else 6
                    direction=1 if side else -1
                    nn=(nx*direction,0.,nz*direction)
                    edge=ix if rail else side
                    mesh.quad(first[side+2],first[edge],second[edge],second[side+2],nn,0,1,s,t,-2.,g0,g1)
                    if rail:
                        mesh.quad(first[ix],first[ib],second[ib],second[ix],(0,1,0),0,1,s,t,-3.,g0,g1)
                        mesh.quad(first[side],first[ib],second[ib],second[side],
                                  (-nn[0],0.,-nn[2]),0,1,s,t,-4.,g0,g1)
                yaw=-atan2(b[1]-a[1],b[0]-a[0])
                city.block(x,z,h-.84,t-s+.14,.84,width,yaw,5,.29,2)
                # Retain both end cross-sections. One set of vertices drives
                # the distant mesh and swept solid collision including grade.
                if hasattr(city,"spans"):
                    city.spans.append([*first[:4],*second[:4],first[4][1]-first[0][1] if rail else 0.])
                stats['decks']+=1
                if gap>1.42 and (s-last_support>=36. or (last_support<0 and t>15.)):
                    last_support=s
                    height=terrain(x,z)
                    bottom=min(height-1.,h-1.46)
                    # Match the actual curved deck centre. There is no
                    # segment-specific height or detached support cap.
                    pier_width=max(1.8,min(4.5,width*.46))
                    city.block(x,z,bottom,1.77,h-.94-bottom,pier_width,yaw,5,.57,3)
                    city.block(x,z,h-1.47,2.35,.55,width*.9,yaw,5,.63,3)
                    stats["piers"]+=1
    assert max_error<1.e-5 and open_error<1.e-5
    stats["road_m"]=round(stats["road_m"])
    stats["bridge_m"]=round(stats["bridge_m"])
    stats["max_joint_error_mm"]=round(max_error*1000.,3)
    stats["max_open_error_mm"]=round(open_error*1000.,3)
    stats["bridge_runs"]=len(bridges)
    city.stats.update(stats)
    write(output,curves)
    return stats
