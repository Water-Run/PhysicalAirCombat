# SPDX-License-Identifier: GPL-3.0-or-later
"""Administrative priority not retained in the compact place grid."""
import argparse
from pathlib import Path
import json
import osmium
from strait_pages import ROOT,CITY,verify_source
from map_edges import WEST,SOUTH,EAST,NORTH


def extract(cache):
    out={"source":"© OpenStreetMap contributors · ODbL 1.0","cities":{},"regions":[]}
    known=set()
    for entry in (CITY/"source.sha256").read_text("ascii").splitlines():
        if not entry.endswith(".osm.pbf"):continue
        source=cache/entry.split()[1]
        verify_source(source)
        for row in osmium.FileProcessor(str(source),osmium.osm.NODE).with_filter(osmium.filter.KeyFilter("place")):
            t=row.tags
            place=t.get("place")
            name=t.get("name:zh",t.get("name",""))
            if not name or row.id in known:continue
            if not (WEST<=row.location.lon<=EAST and SOUTH<=row.location.lat<=NORTH):continue
            known.add(row.id)
            if place in ("state","region","country") and not name.endswith("市"):
                out["regions"].append([row.location.lat,row.location.lon,name,row.id])
            if place=="city" and name.endswith("市"):
                capital=t.get("capital")
                level=1 if capital in ("4","yes") else 3 if capital=="6" else 2
                pop=t.get("population","0")
                out["cities"][name]=[level,int(pop) if pop.isdigit() else 0,row.id]
    return json.dumps(out,ensure_ascii=False,sort_keys=True,indent=2)+"\n"


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check",action="store_true")
    cli.add_argument("--cache",type=Path,default=ROOT/"local/cache")
    cli.add_argument("--output",type=Path,default=CITY)
    opts=cli.parse_args()
    doc=extract(opts.cache)
    opts.output.mkdir(parents=True,exist_ok=True)
    target=opts.output/"chart-hierarchy.json"
    if opts.check:
        if target.read_text("utf8")!=doc:raise SystemExit("Stale chart hierarchy")
    else:target.write_text(doc,encoding="utf8",newline="\n")
