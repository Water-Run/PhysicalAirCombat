# SPDX-License-Identifier: GPL-3.0-or-later
"""Public gardens, education, medical and athletic grounds, © OSM contributors.

For use with tools/public_catalog.py. Keep measured and estimated buildings
distinct. Athletic grounds and mapped green spaces exclude infill, while
schools and hospitals retain a built campus. Never repurpose traffic planes.
"""
from collections import defaultdict,Counter
from pathlib import Path
from math import floor
import argparse,json,tempfile
import numpy as np
from rasterio.features import rasterize
from rasterio.transform import from_bounds
import shapely as sp

from strait_pages import WEST,SOUTH,WIDTH,HEIGHT,Pages,CITY,ROOT

CACHE=ROOT/"local/bake/facilities"
EDGE,DIV=768,8
GROUPS=(("park","garden"),("university","school","college"),("hospital",),
        ("track","pitch"))
TYPE={kind:i for i,group in enumerate(GROUPS) for kind in group}


def catalogue(regions=None):
    from map_edges import PROVINCES
    for region in PROVINCES if regions is None else regions:
        with (CACHE/f"campuses-{region}.jsonl").open(encoding="utf8") as f:
            for line in f:yield json.loads(line)


def bake(path):
    mapped=defaultdict(lambda:[[] for _ in GROUPS])
    counts=Counter()
    seen=set()
    for kind,ident,name,lon,lat,area,tags,geo in catalogue():
        if kind not in TYPE or area<245. or ident in seen:continue
        # Athletic halls are not open-air tracks. A named building on
        # a campus still influences its immediate surroundings.
        if kind in ("track","pitch","park","garden") and tags.get("building"):continue
        if area>3.e7:continue
        geom=sp.from_geojson(geo)
        if geom.is_empty:continue
        i=TYPE[kind]
        if tags.get("building"):
            geom=geom.buffer(.000068,quad_segs=2)
        if kind=="track":
            # Inner rings of mapped tracks are usually the playing field.
            pieces=[sp.Polygon(p.exterior) for p in sp.get_parts(geom) if p.geom_type=="Polygon"]
            if pieces:geom=sp.union_all(pieces)
        west,south,east,north=geom.bounds
        value=255 if kind not in ("garden","pitch") else 189
        for y in range(max(0,floor((south-SOUTH)*DIV)),min(HEIGHT*DIV,1+floor((north-SOUTH)*DIV))):
            for x in range(max(0,floor((west-WEST)*DIV)),min(WIDTH*DIV,1+floor((east-WEST)*DIV))):
                mapped[x,y][i].append((geom,value))
        seen.add(ident)
        counts[kind]+=1
    pages=Pages(b"FG01",EDGE,4,DIV)
    for (i,j),layers in mapped.items():
        frame=from_bounds(WEST+i/DIV,SOUTH+j/DIV,WEST+(i+1)/DIV,SOUTH+(j+1)/DIV,EDGE,EDGE)
        raster=np.zeros((EDGE,EDGE,4),np.uint8)
        for k,features in enumerate(layers):
            if features:
                raster[:,:,k]=rasterize(sorted(features,key=lambda v:v[1]),transform=frame,
                    out_shape=(EDGE,EDGE),all_touched=False,dtype=np.uint8)
        pages.add(i,j,raster)
    print(dict(counts))
    pages.save(path)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--output",type=Path,default=CITY/"grounds.grid")
    cli.add_argument("--check",action="store_true")
    args=cli.parse_args()
    if args.check:
        with tempfile.TemporaryDirectory() as tmp:
            q=Path(tmp)/"grounds.grid"
            bake(q)
            if q.read_bytes()!=args.output.read_bytes():raise ValueError("Stale public grounds")
    else:bake(args.output)
