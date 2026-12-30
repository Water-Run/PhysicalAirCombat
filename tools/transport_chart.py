# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline map supplement for the Transport view. © OSM contributors, ODbL 1.0.

Collect route members separately from the road surface baker. A public bus may
use a normal street. Ferry crossings have map geometry and never add pavement.
"""
from collections import Counter, defaultdict
import argparse
import json
from pathlib import Path
import struct

import osmium
import shapely as sp
from transport_source import project, chart_line, write_chart
from strait_pages import CITY, ROOT, EAST, SOUTH, NORTH, verify_source
from map_edges import WEST

RANK = {"city":0,"town":1,"island":1,"district":2,"suburb":2,
        "quarter":3,"village":3,"hamlet":4,"neighbourhood":4,"locality":4,"islet":4}
ROUTES = {"bus":1,"trolleybus":1,"ferry":2}


def chart_sources(cache):
    # Read the verified regional extracts once. A route crossing a provincial
    # boundary retains its original way ID in both extracts.
    for line in (CITY/"source.sha256").read_text("ascii").splitlines():
        if line.strip() and line.endswith(".osm.pbf"):
            yield cache/line.split()[1]


def extract(files,directory):
    clip=sp.box(*project(WEST,NORTH),*project(EAST,SOUTH))
    directory.mkdir(parents=True,exist_ok=True)
    index = defaultdict(list)
    seen=set()
    labels=set()
    points=set()
    stats=Counter()
    for path in files:
        verify_source(path)
        members={}
        for r in osmium.FileProcessor(str(path),osmium.osm.RELATION):
            kind=ROUTES.get(r.tags.get("route"))
            if not kind or r.tags.get("access")=="private":continue
            stats["relations"]+=1
            for m in r.members:
                if m.type=="w" and m.role not in ("platform","stop","platform_entry_only","platform_exit_only"):
                    members[m.ref]=max(kind,members.get(m.ref,0))
        node_stream=osmium.FileProcessor(str(path),osmium.osm.NODE)
        for o in node_stream.with_filter(osmium.filter.KeyFilter("place","amenity","highway","public_transport")):
            t=o.tags
            if t.get("military") or t.get("access")=="private":continue
            name=t.get("name:zh") or t.get("name") or t.get("name:en")
            if not name or len(name)>56:continue
            place=t.get("place")
            category=t.get("amenity")
            if place in RANK:k=RANK[place]
            elif category in ("bus_station","ferry_terminal"):k=5 if category=="bus_station" else 6
            elif t.get("highway")=="bus_stop" or (t.get("public_transport")=="platform" and t.get("bus")=="yes"):k=7
            else:continue
            lon,lat=o.location.lon,o.location.lat
            if WEST<=lon<=EAST and SOUTH<=lat<=NORTH:
                points.add((k,round(lat,6),round(lon,6),name))
        reader=osmium.FileProcessor(str(path)).with_locations().with_filter(osmium.filter.EntityFilter(osmium.osm.WAY))
        for w in reader.with_filter(osmium.filter.KeyFilter("highway","route","aerialway","ferry")):
            if w.id in seen:continue
            t=w.tags
            way=t.get("highway")
            if t.get("military") or t.get("access")=="private" or way in ("construction","proposed"):continue
            kind=members.get(w.id)
            if t.get("route")=="ferry" or t.get("ferry"):kind=2
            if t.get("aerialway") in ("cable_car","gondola","chair_lift"):kind=2
            if not kind and way in ("primary","primary_link","secondary","secondary_link"):kind=3
            if not kind:continue
            try:coords=[project(p.lon,p.lat) for p in w.nodes]
            except osmium.InvalidLocationError:continue
            if len(coords)<2:continue
            line=sp.LineString(coords)
            if not clip.intersects(line):continue
            seen.add(w.id)
            line=line.simplify(6.,preserve_topology=False)
            if not clip.contains(line):line=clip.intersection(line)
            bridge=t.get("bridge","no")!="no"
            below=t.get("tunnel","no")!="no"
            for part in sp.get_parts(line):
                if part.geom_type=="LineString" and part.length>=.5:
                    chart_line(index,kind,-1 if below else int(bridge),list(part.coords))
            stats[("","bus","ferry_or_cable","arterial")[kind]]+=1
        print(path.name,dict(stats),len(points),"points",flush=True)
    write_chart(directory/"public-map.rlm",index,labels)
    (directory/"place-names.json").write_text(json.dumps(sorted(points),ensure_ascii=False,
            separators=(",",":"))+"\n","utf8")
    print("pages",len(index),"names",Counter(p[0] for p in points),flush=True)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--cache",type=Path,default=ROOT/"local/cache")
    cli.add_argument("--output",type=Path,default=CITY)
    opts=cli.parse_args()
    extract(chart_sources(opts.cache),opts.output)
