# SPDX-License-Identifier: GPL-3.0-or-later
"""Collect multilingual names in the existing atlas. © OpenStreetMap contributors.
Coordinates identify homonyms. OSM tags are retained as data, not translated on the fly.
"""
import argparse
from collections import Counter
import json
from pathlib import Path

import osmium
from transport_chart import chart_sources
from strait_pages import CITY, EAST, SOUTH, NORTH, verify_source
from map_edges import WEST

LANGS = ["en", "fr", "de", "es", "ru", "ja", "ko", "zh-Hans", "zh-Hant"]


def extract(cache, out):
    results = {}
    counts = Counter()
    for source in chart_sources(cache):
        verify_source(source)
        stream = osmium.FileProcessor(str(source), osmium.osm.NODE)
        for o in stream.with_filter(osmium.filter.KeyFilter("place","railway","highway","amenity","public_transport")):
            t=o.tags
            if not (t.get("place") or t.get("railway") in ("station","halt","tram_stop") or
                    t.get("highway") in ("motorway_junction","bus_stop") or
                    t.get("amenity") in ("ferry_terminal","bus_station") or t.get("public_transport")):
                continue
            if t.get("access")=="private" or t.get("military"):continue
            lat,lon=o.location.lat,o.location.lon
            if not WEST<=lon<=EAST or not SOUTH<=lat<=NORTH:continue
            label=t.get("name:zh") or t.get("name") or t.get("name:en")
            if not label or len(label)>56:continue
            choices={}
            for lang in LANGS:
                opt=t.get("name:"+lang)
                if lang=="en" and not opt:opt=t.get("int_name") or t.get("name:zh-Latn-pinyin")
                if opt and opt!=label and 0<len(opt)<=70:choices[lang]=opt
            if t.get("name") and label!=t["name"]:choices["local"]=t["name"]
            if not choices:continue
            key=f"{lat:.6f},{lon:.6f}"
            results[key]=(label,choices)
        print(source.name,len(results),flush=True)
    # Avoid assigning another town's translation to a namesake.
    groups={}
    for loc,(label,options) in sorted(results.items()):
        groups.setdefault(label,[]).append([*[float(v) for v in loc.split(",")],options])
        counts.update(options.keys())
    out.write_text(json.dumps(groups,ensure_ascii=False,sort_keys=True,separators=(',',':'))+'\n',encoding='utf8',newline='\n')
    print(len(groups),counts)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache',required=True,type=Path)
    parser.add_argument('--output',type=Path,default=CITY/'chart-names.json')
    args=parser.parse_args()
    extract(args.cache,args.output)
