# SPDX-License-Identifier: GPL-3.0-or-later
"""Collect public road geometry and transport annotations in one reference frame.

Inputs are the same OSM extracts as the municipality and railway bakers.
A route relation can use ordinary streets. Only explicitly designated
busways receive a dedicated surface. Never turn a ferry into a road.
"""
from collections import Counter, defaultdict
import json
from math import ceil, floor, hypot
import struct

import numpy as np
import osmium

import city
from strait_pages import ROOT, verify_source
from map_edges import SOURCES, contains, parts

STAGE = ROOT/"local/bake/transport"
SX, SZ = 100120., 110790.
LOCAL, MOTOR, TRUNK, BUS = range(4)
UNDERGROUND = {"yes", "tunnel"}


def project(lon, lat):
    return round((lon-119.)*SX, 3), round((26.-lat)*SZ, 3)


def route_members(paths):
    routes, stops, platforms = set(), set(), set()
    for path in paths:
        for rel in osmium.FileProcessor(str(path),osmium.osm.RELATION):
            if rel.tags.get("route")!="bus":
                continue
            text=" ".join(rel.tags.get(key,"") for key in ("name","network","operator","ref"))
            if "BRT" not in text.upper() and "快速公交" not in text:
                continue
            for member in rel.members:
                if member.type=="n" and member.role.startswith(("stop","platform")):
                    stops.add(member.ref)
                if member.type=="w":
                    if member.role in ("","forward","backward"):
                        routes.add(member.ref)
                    elif member.role.startswith("platform"):
                        platforms.add(member.ref)
    return routes,stops,platforms


def mode(tags, transit):
    kind=tags.get("highway")
    if tags.get("route")=="ferry" or tags.get("ferry") or tags.get("access")=="private" or tags.get("military"):
        return None
    if kind not in city.ROAD and kind!="bus_guideway":
        return None
    dedicated=kind in ("busway","bus_guideway") or (transit and
              (tags.get("bus")=="designated" or (tags.get("bus")=="yes" and tags.get("access")=="no")))
    family=BUS if dedicated else MOTOR if kind in ("motorway","motorway_link") else TRUNK if (
        kind in ("trunk","trunk_link") or tags.get("motorroad")=="yes" or tags.get("expressway")=="yes") else LOCAL
    try:level=int(tags.get("layer","0"))
    except ValueError:level=0
    tunnel=tags.get("tunnel","no")!="no" or tags.get("location")=="underground"
    if tags.get("tunnel")=="building_passage" and level>0:
        tunnel=False
    bridge=tags.get("bridge","no")!="no" or tags.get("location")=="elevated" or level>0
    layer=-1 if tunnel else max(1,min(level,5)) if bridge else 0
    lanes=min(9,int(city.number(tags.get("lanes"))))
    one=tags.get("oneway") in ("yes","1","-1") or (
        tags.get("oneway")!="no" and (kind=="motorway" or kind.endswith("_link")))
    default=3.65 if dedicated and one else 7.3 if dedicated else city.ROAD.get(kind,7.)
    if one and kind in ("motorway","trunk"):
        default*=.5
    width=city.number(tags.get("width")) or lanes*3.4 or default
    width=round(min(32.,max(2.8,width)),1)
    if family==LOCAL and not bridge and not transit and (width<4.8 or kind in ("service","living_street","pedestrian")):
        return None
    return family,layer,width,lanes,one


def chart_line(cells, family, level, points):
    kind=(family-1)*4+(2 if level<0 else int(level>0))
    for (x,z),(u,v) in zip(points,points[1:]):
        length=hypot(x-u,z-v)
        if length<.11:continue
        count=ceil(length/8000.)
        for k in range(count):
            a,b=k/count,(k+1)/count
            x0,z0=x+(u-x)*a,z+(v-z)*a
            x1,z1=x+(u-x)*b,z+(v-z)*b
            cells[floor((x0+x1)/40000.),floor((z0+z1)/40000.),kind].append((x0,z0,x1,z1))


def endpoint(table, points, width, rail):
    for a,others in ((points[0],points[1:]), (points[-1],reversed(points[:-1]))):
        if a in table:
            table[a]=None
            continue
        b=next((p for p in others if hypot(p[0]-a[0],p[1]-a[1])>1.),None)
        if b is not None:table[a]=(a,b,width,rail)


def write_chart(path, cells, labels):
    with path.open("wb") as out:
        out.write(struct.pack("<4sI",b"RM02",len(cells)))
        for addr,segments in sorted(cells.items()):
            if not 0<len(segments)<=250000:raise ValueError("Invalid road chart batch")
            out.write(struct.pack("<iiII",*addr,len(segments)))
            out.write(np.asarray(segments,dtype="<f4").tobytes())
        encoded=json.dumps(sorted(labels),ensure_ascii=False,separators=(",",":")).encode("utf8")
        if len(encoded)>1_000_000:raise ValueError("Too many route labels")
        out.write(struct.pack("<I",len(encoded)))
        out.write(encoded)


def extract():
    for file in SOURCES:verify_source(file)
    STAGE.mkdir(parents=True,exist_ok=True)
    transit,stops,platforms=route_members(SOURCES)
    seen=set()
    labels=set()
    halt=[]
    ramps={}
    rail_ramps={}
    stats=Counter()
    chart=defaultdict(list)
    with (STAGE/"surface.jsonl").open("w",encoding="ascii",newline="\n") as flat, \
            (STAGE/"decks.jsonl").open("w",encoding="ascii",newline="\n") as decks:
        for file in SOURCES:
            which=osmium.filter.TagFilter(*[("highway",k) for k in (*city.ROAD,"bus_guideway","motorway_junction","bus_stop")],
                *[("railway",k) for k in ("rail","subway","light_rail","tram","narrow_gauge")],
                ("public_transport","stop_position"),("public_transport","platform"))
            for obj in osmium.FileProcessor(str(file)).with_locations().with_filter(which):
                t=obj.tags
                if t.get("access")=="private" or t.get("military"):continue
                if obj.is_node():
                    if not obj.location.valid() or not contains(obj.lon,obj.lat):continue
                    name=t.get("name:zh",t.get("name",t.get("ref","")))[:48]
                    if obj.id in stops:
                        halt.append([*project(obj.lon,obj.lat),name])
                        if name:labels.add((round(obj.lat,6),round(obj.lon,6),name,4))
                    if t.get("highway")=="motorway_junction" and name:
                        labels.add((round(obj.lat,6),round(obj.lon,6),name,3))
                    continue
                if not obj.is_way() or obj.id in seen:continue
                rail=t.get("railway") in ("rail","subway","light_rail","tram","narrow_gauge")
                member=obj.id in transit
                attributes=mode(t,member)
                station=obj.id in platforms
                if not (attributes or rail or station):continue
                raw=[(n.lon,n.lat) for n in obj.nodes if n.location.valid()]
                if len(raw)<2 or len(raw)!=len(obj.nodes):continue
                for raw in parts(raw):
                    seen.add(obj.id)
                    if station:
                        name=t.get("name:zh",t.get("name",""))[:48]
                        x,y=np.mean(raw,axis=0)
                        halt.append([*project(x,y),name])
                        if name:labels.add((round(y,6),round(x,6),name,4))
                    points=[project(x,y) for x,y in raw]
                    if rail:
                        if t.get("railway")!="subway" and t.get("tunnel")=="yes" and not t.get("service"):
                            endpoint(rail_ramps,points,5.4,True)
                        continue
                    if not attributes:continue
                    family,level,width,lanes,one=attributes
                    if family!=LOCAL:chart_line(chart,family,level,points)
                    if member and family!=BUS:chart_line(chart,BUS,level,points)
                    if member:stats["brt_ways"]+=1
                    length=sum(hypot(x-u,z-v) for (x,z),(u,v) in zip(points,points[1:]))
                    if length<.5:continue
                    tag=("local","motorway","trunk","busway")[family]
                    height="tunnel" if level<0 else "bridge" if level>0 else "surface"
                    stats[f"{tag}_{height}_m"]+=length
                    if level<0:
                        if t.get("tunnel") in UNDERGROUND:endpoint(ramps,points,width,False)
                        continue
                    row=[family,level,width,lanes,int(one),points]
                    (decks if level else flat).write(json.dumps(row,separators=(",",":"))+"\n")
            print(file.name,len(seen),"ways",flush=True)
    portals=[r for group in (ramps,rail_ramps) for r in group.values() if r]
    stats["road_openings"]=sum(not r[-1] for r in portals)
    stats["rail_openings"]=sum(r[-1] for r in portals)
    stats["bus_stops"]=len(halt)
    stats["labels"]=len(labels)
    write_chart(STAGE/"roads-map.rlm",chart,labels)
    data={"stops":halt,"portals":portals,"stats":{k:round(v) for k,v in sorted(stats.items())}}
    (STAGE/"controls.json").write_text(json.dumps(data,ensure_ascii=False),encoding="utf8",newline="\n")
    print(data["stats"],flush=True)


if __name__=="__main__":
    extract()
