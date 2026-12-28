# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline scenery tiles for Taiwan. No game or private files required."""
import argparse
import json
import math
import numpy as np
from shapely.geometry import box
import city
import coast_municipal
import metro_batches
import metro_source
import municipal
from strait_pages import verify_source

ROOT=city.ROOT
PBF=ROOT/"local/cache/taiwan-261225.osm.pbf"
STAGE=ROOT/"local/bake/taiwan"
OUTPUT=ROOT/"local/bake/tw-ready"
BOUNDS=(119.75,21.80,122.10,25.41)


def tiles():
    # The nominal grid is also used for ownership when streaming adjacent
    # districts. Index rows south to north. Fit a tighter cell around the
    # densest urban conurbations to bound peak build and decode memory.
    cities=[box(121.20,24.85,121.81,25.23),box(120.1,22.49,120.51,22.89),
            box(120.50,24.05,120.81,24.29)]
    for j in range(23):
        for i in range(15):
            x0=119.76+.16*i
            y0=21.8+.16*j
            zone=box(x0,y0,x0+.16,y0+.16)
            split=2 if any(zone.intersects(c) for c in cities) else 1
            d=.16/split
            for a in range(split):
                for b in range(split):
                    lon=x0+(a+.5)*d
                    lat=y0+(b+.5)*d
                    q=1.-.00669437999014*math.sin(math.radians(lat))**2
                    w=city.A*math.cos(math.radians(lat))/math.sqrt(q)*d
                    h=city.A*(1.-.00669437999014)/q**1.5*d
                    yield dict(key=f"tw{i:02}{j:02}{a}{b}",lon=round(lon,6),lat=round(lat,6),
                               width=math.ceil(w/8.)*8,height=math.ceil(h/8.)*8)


def build(section,previous):
    key=section["key"]
    marker=OUTPUT/(key+".done")
    if marker.is_file():return json.loads(marker.read_text("utf8"))
    city.set_region(section)
    raw=STAGE/(key+".data")
    area=municipal.extent(section)
    # Only a shared geographical edge can intersect previous owners.
    override=[item for item in previous if abs(item["lat"]-section["lat"])<.33
              and abs(item["lon"]-section["lon"])<.37 and municipal.extent(item).intersects(area)]
    indices=np.meshgrid(np.arange(0,city.W,36),np.arange(0,city.H,36))
    coverage=municipal.cover(*indices)&31
    if not raw.stat().st_size and coverage.max()<4:return None
    core=float(np.mean(coverage>=10))>.085
    report=coast_municipal.build_district(section,core,override)
    if not report:return None
    signs=metro_batches.compile_tile(key)
    assert len(signs)==report["spans"]
    for suffix in ("blocks","spans","cells","roads","walls","sfc"):
        if (OUTPUT/f"{key}.{suffix}").stat().st_size>=100_000_000:
            raise ValueError(f"split dense tile {key}.{suffix}")
    marker.write_text(json.dumps(report),encoding="utf8")
    return report


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--extract",action="store_true")
    cli.add_argument("--partition",action="store_true")
    cli.add_argument("--bake",action="store_true")
    args=cli.parse_args()
    if args.extract:
        verify_source(PBF)
        metro_source.extract(PBF,folder=STAGE,bounds=BOUNDS,fuzhou=False)
    municipal.STAGE=STAGE
    items=list(tiles())
    if args.partition:
        print("Partitioning",len(items),"sectors",flush=True)
        municipal.partition(items)
    if not args.bake:return
    OUTPUT.mkdir(parents=True,exist_ok=True)
    previous=[r for r in json.loads((city.OUTPUT/"districts.json").read_text("utf8"))
              if not r["key"].startswith(("tw","st"))]
    city.SOURCE=PBF
    city.OUTPUT=coast_municipal.OUTPUT=metro_batches.ROOT=OUTPUT
    built=[]
    for j,section in enumerate(items):
        r=build(section,previous+built)
        if r is not None:built.append(r)
        if j%16==0:print("Scanned",j+1,"of",len(items),"built",len(built),flush=True)
    (OUTPUT/"island.json").write_text(json.dumps(built,indent=1)+"\n",encoding="utf8",newline="\n")
    print("Finished",len(built),"districts",sum(r["buildings"] for r in built),"mapped footprints")


if __name__=="__main__":main()
