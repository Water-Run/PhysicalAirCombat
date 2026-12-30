# SPDX-License-Identifier: GPL-3.0-or-later
"""Resolve beaches, tidal soils, exposed rock and sea defences on the street grid.

The optional source PBFs are never part of the distribution. Output pages
remain in the separate municipal ODbL database, © OpenStreetMap contributors.
A material label changes neither the water contact mask nor the elevation.
"""
from collections import Counter, defaultdict
from pathlib import Path
from math import floor
import argparse
import json
import numpy as np
import osmium
from rasterio.features import rasterize
from rasterio.transform import from_bounds
import shapely as sp
from shapely.geometry import shape

from strait_pages import WEST, SOUTH, WIDTH, HEIGHT, CITY, ROOT, Pages, verify_source

DIV = 8
EDGE = 768
SOURCE = ROOT/"local/cache"
SAND,STONE,SILT = 1,2,3
FOOTPRINT = {SAND:"strand",STONE:"rock",SILT:"flat"}


def material(tags):
    if tags.get("wetland") in ("tidalflat","saltmarsh","mangrove","tidal_flat"):return SILT
    if tags.get("man_made") in ("breakwater","groyne","seawall","quay"):return STONE
    kind = tags.get("natural")
    if kind in ("beach","sand","shingle"):
        return STONE if kind=="shingle" or tags.get("surface") in ("rock","pebblestone","stone") else SAND
    if kind in ("bare_rock","rock","scree","reef","cliff"):return STONE
    if kind=="mud" and tags.get("tidal")=="yes":return SILT
    return None


def outlines(path):
    verify_source(path)
    reader = osmium.FileProcessor(str(path)).with_locations().with_areas()
    factory = osmium.geom.GeoJSONFactory()
    # A closed way also produces an area. Only retain open defences
    # and shore edges in the linear pass. Points do not imply an area.
    for obj in reader.with_filter(osmium.filter.EntityFilter(osmium.osm.WAY|osmium.osm.AREA)):
        code = material(obj.tags)
        if code is None:continue
        if obj.is_area():
            try:
                geom = shape(json.loads(factory.create_multipolygon(obj)))
            except (RuntimeError,ValueError):
                continue
            if not sp.is_valid(geom):geom = sp.make_valid(geom)
        elif not obj.is_closed():
            xy = [(n.lon,n.lat) for n in obj.nodes if n.location.valid()]
            if len(xy)<2:continue
            geom = sp.LineString(xy).buffer(.000095 if code==SAND else .000068,quad_segs=2)
        else:continue
        if geom.is_empty:continue
        yield code,geom


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--output",type=Path,default=CITY/"littoral.grid")
    p.add_argument("--source",type=Path,default=SOURCE)
    p.add_argument("--check",action="store_true")
    args = p.parse_args()
    buckets = defaultdict(list)
    summary = Counter()
    seen = set()
    from map_edges import SOURCES
    for pbf in SOURCES:
        filename=pbf.name
        for code,geom in outlines(args.source/filename):
            if geom in seen:continue
            seen.add(geom)
            west,south,east,north = geom.bounds
            for y in range(max(0,floor((south-SOUTH)*DIV)),min(HEIGHT*DIV,1+floor((north-SOUTH)*DIV))):
                for x in range(max(0,floor((west-WEST)*DIV)),min(WIDTH*DIV,1+floor((east-WEST)*DIV))):
                    buckets[x,y].append((geom,code))
            summary[FOOTPRINT[code]] += 1
        print(filename,summary,flush=True)
    pages = Pages(b"SH01",EDGE,2,DIV)
    for (x,y),regions in buckets.items():
        left,bottom = WEST+x/DIV,SOUTH+y/DIV
        transform = from_bounds(left,bottom,left+1/DIV,bottom+1/DIV,EDGE,EDGE)
        raster = rasterize(sorted(regions,key=lambda r:r[1]),out_shape=(EDGE,EDGE),
                           dtype=np.uint8,transform=transform,all_touched=True)
        # Two-bit palette after bilinear filtering. Unmapped pixels
        # inherit local cover and elevation, never a synthetic beach.
        pages.add(x,y,np.stack(((raster&1)*255,(raster>>1)*255),axis=-1))
    if not all(summary[k] for k in FOOTPRINT.values()):raise ValueError("Missing material class")
    if args.check:
        import tempfile
        with tempfile.TemporaryDirectory() as folder:
            temp = Path(folder)/"littoral.grid"
            pages.save(temp)
            if args.output.read_bytes()!=temp.read_bytes():raise ValueError("Changed shore archive")
    else:pages.save(args.output)


if __name__=="__main__":
    main()
