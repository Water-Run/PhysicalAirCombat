# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake the remaining Fujian and offshore scenery from local public extracts.

Keep the original district order and block indices. Existing Fuzhou outer
sectors were clipped to the city boundary, not to their bounding boxes.
All generated files belong to the separate ODbL database in data/city.
"""
import argparse
from collections import OrderedDict
import hashlib
import json
import math
from pathlib import Path
import shutil

import numpy as np
import shapely
from shapely.geometry import box

import city
import coast_municipal
import metro_batches
import metro_source
import municipal
from strait_pages import verify_source

HOME = city.OUTPUT
STAGE = city.ROOT / "local/bake/strait"
OUTPUT = city.ROOT / "local/bake/strait-ready"
INPUTS = {
    "province": (city.SOURCE, (115.01, 22.9, 121.1, 28.99)),
    "islands": (city.SOURCE.with_name("taiwan-261225.osm.pbf"), (117.95, 21.01, 124.98, 27.)),
}
SUFFIXES = ("blocks", "cells", "json", "roads", "sfc", "spans", "walls")
# A single integer lattice avoids drift at boundaries shared by both sources.
WEST, SOUTH, DX, DY = 115.8, 21.1, .20, .16
NX, NY = 46, 46
MIN_X = -4


def write_json(path, items):
    path.write_text(json.dumps(items, ensure_ascii=False, indent=1)+"\n",
                    encoding="utf8", newline="\n")


def district(i, j):
    lon = round(WEST+(i+.5)*DX, 6)
    lat = round(SOUTH+(j+.5)*DY, 6)
    q = 1.-.00669437999014*math.sin(math.radians(lat))**2
    w = city.A*math.cos(math.radians(lat))/math.sqrt(q)*DX
    h = city.A*(1.-.00669437999014)/q**1.5*DY
    # Keep the original regional addresses. Geofabrik includes complete
    # ways crossing the western margin, so allocate four extra columns.
    column = i if i >= 0 else NX-i-1
    return dict(key=f"st{column:02}{j:02}", lon=lon, lat=lat,
                width=math.ceil(w/8)*8, height=math.ceil(h/8)*8)


def nominal(record):
    x, y = record["lon"], record["lat"]
    return box(x-DX/2, y-DY/2, x+DX/2, y+DY/2)


def coverage():
    boundary = metro_source.STAGE/"boundary.geojson"
    if not boundary.is_file():
        raise FileNotFoundError("The original Fuzhou bake boundary is required for exact ownership")
    zone = shapely.from_geojson(boundary.read_text("utf8"))
    if not zone.contains(shapely.Point(119.31, 26.04)):
        raise ValueError("Incomplete Fuzhou boundary")
    footprints = []
    registered = json.loads((HOME/"districts.json").read_text("utf8"))
    for record in registered:
        if record["key"].startswith("st"):
            continue
        area = municipal.extent(record)
        if record["key"].startswith("fz"):
            area = area.intersection(zone)
        footprints.append(area)
    return shapely.union_all(footprints)


def sources():
    for name, (pbf, _) in INPUTS.items():
        yield pbf.name, STAGE.parent/name/"public.jsonl"


def partition(covered):
    """Stream both extracts, opening a bounded number of spool files on Windows."""
    STAGE.mkdir(parents=True, exist_ok=True)
    files = OrderedDict()
    targets = {}
    owners = {}
    available = {}
    keys = set()
    for i in range(MIN_X, NX):
        for j in range(NY):
            item = district(i, j)
            area = nominal(item)
            if covered.covers(area):
                continue
            targets[i, j] = item
            owners[i, j] = set()
    # Include crossing ways, not only roads starting inside the tile. A
    # small pad also keeps footprint centroids and road edge masks complete.
    for source, path in sources():
        with path.open("rb") as stream:
            for raw in stream:
                kind, points, *_ = json.loads(raw)
                if not points:
                    continue
                x, y = zip(*points)
                a = math.floor((min(x)-WEST-.0004)/DX)
                b = math.floor((max(x)-WEST+.0004)/DX)
                c = math.floor((min(y)-SOUTH-.0004)/DY)
                d = math.floor((max(y)-SOUTH+.0004)/DY)
                if a == b and c == d and (a, c) not in targets:
                    continue
                for i in range(max(MIN_X, a), min(NX, b+1)):
                    for j in range(max(0, c), min(NY, d+1)):
                        item = targets.get((i, j))
                        if item is None:
                            continue
                        key = item["key"]
                        if key not in files:
                            if len(files) >= 48:
                                files.popitem(last=False)[1].close()
                            files[key] = (STAGE/(key+".data")).open("ab" if key in keys else "wb")
                            keys.add(key)
                        files.move_to_end(key)
                        files[key].write(raw)
                        owners[i, j].add(source)
                        if kind in ("roads", "buildings", "urban"):
                            available[i, j] = item
        print(source, len(available), "district candidates", flush=True)
    for handle in files.values():
        handle.close()
    rows = []
    for pos, record in sorted(available.items()):
        rows.append(dict(record, sources=sorted(owners[pos])))
    write_json(STAGE/"targets.json", rows)


def priority(record):
    # The southwestern coast and Sanming precede the rest of the map.
    # These envelopes schedule work only. They never clip a feature.
    x, y = record["lon"], record["lat"]
    first = (116.25 <= x <= 118.8 and 25.38 <= y <= 27.24)
    first |= (116.7 <= x <= 119.25 and 23.38 <= y <= 25.86)
    return (not first, y, x)


def bake(covered):
    OUTPUT.mkdir(exist_ok=True, parents=True)
    municipal.STAGE = STAGE
    city.OUTPUT = coast_municipal.OUTPUT = metro_batches.ROOT = OUTPUT
    items = json.loads((STAGE/"targets.json").read_text("utf8"))
    complete = []
    for index, item in enumerate(sorted(items, key=priority)):
        names = item.pop("sources")
        key = item["key"]
        raw = STAGE/(key+".data")
        marker = OUTPUT/(key+".done")
        area = municipal.extent(item)
        blocked = area.intersection(covered).union(area.difference(nominal(item)))
        payload = raw.read_bytes()
        if len(names) > 1:
            # Coast and offshore extracts can contain the same feature.
            # Derive both the cache key and the geometry from one copy.
            unique = b"".join(dict.fromkeys(payload.splitlines(keepends=True)))
            if unique != payload:
                raw.write_bytes(unique)
                payload = unique
        identity = hashlib.sha256(payload+blocked.wkb).hexdigest()
        cached = json.loads(marker.read_text("utf8")) if marker.is_file() else {}
        if cached.get("digest") == identity:
            record = cached["region"]
        else:
            city.set_region(item)
            xx, yy = np.meshgrid(np.arange(0, city.W, 36), np.arange(0, city.H, 36))
            core = float(np.mean((municipal.cover(xx, yy) & 31) >= 10)) > .085
            print(f"{index+1}/{len(items)} {key}", flush=True)
            # The extension west of the source area contains only the
            # remaining geometry of cross-border ways. Do not extrapolate
            # a neighbouring city's housing from one through road.
            record = coast_municipal.build_district(
                item, core, [], exclude_poly=blocked if blocked.area else None,
                infill=item["lon"] >= WEST)
            if record:
                if record["spans"] != len(metro_batches.compile_tile(key)):
                    raise ValueError(f"Missing bridge records in {key}")
                path = OUTPUT/(key+".json")
                desc = json.loads(path.read_text("utf8"))
                desc["extract"] = names[0] if len(names)==1 else names
                path.write_text(json.dumps(desc, indent=2)+"\n", encoding="utf8", newline="\n")
            write_json(marker, {"digest": identity, "region": record})
        if record and (record["boxes"] or record["spans"] or
                       (OUTPUT/(key+".roads")).stat().st_size > 8):
            complete.append(record)
    write_json(OUTPUT/"strait.json", complete)
    print("Finished", len(complete), "districts", flush=True)


def install(index):
    """Only copy reviewed district data, never staging files or personal logs."""
    records = json.loads(index.read_text("utf8"))
    prefix = {"island.json": "tw", "strait.json": "st"}[index.name]
    registry = HOME/"districts.json"
    kept = [r for r in json.loads(registry.read_text("utf8"))
            if not r["key"].startswith(prefix)]
    keys = set()
    for record in records:
        key = record["key"]
        if key in keys or not key.startswith(prefix) or not key[2:].isascii() or not key[2:].isdigit():
            raise ValueError(f"Invalid or duplicate district name {key}")
        keys.add(key)
        for suffix in SUFFIXES:
            source = index.parent/f"{key}.{suffix}"
            if not 0 < source.stat().st_size < 100_000_000:
                raise ValueError(f"Empty or oversized district file {source.name}")
    for key in sorted(keys):
        for suffix in SUFFIXES:
            source = index.parent/f"{key}.{suffix}"
            target = HOME/source.name
            if suffix == "json":
                target.write_text(source.read_text("utf8"), encoding="utf8", newline="\n")
            elif not target.is_file() or target.read_bytes() != source.read_bytes():
                shutil.copyfile(source, target)
    write_json(registry, kept+records)
    metro_batches.ROOT = HOME
    metro_batches.rebuild_far()
    print("Installed", len(records), "new districts,", len(kept)+len(records), "total")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--extract", action="store_true")
    cli.add_argument("--partition", action="store_true")
    cli.add_argument("--bake", action="store_true")
    cli.add_argument("--install", type=Path, help="reviewed island.json or strait.json")
    opts = cli.parse_args()
    if opts.extract:
        for name, (pbf, bounds) in INPUTS.items():
            verify_source(pbf)
            metro_source.extract(pbf, folder=STAGE.parent/name, bounds=bounds, fuzhou=False)
    if opts.partition or opts.bake:
        covered = coverage()
        shapely.prepare(covered)
        if opts.partition:
            partition(covered)
        if opts.bake:
            bake(covered)
    if opts.install:
        install(opts.install)


if __name__ == "__main__":
    main()
