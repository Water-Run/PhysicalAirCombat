# SPDX-License-Identifier: GPL-3.0-or-later
"""Check district coverage against the input civil features, not a city list.

Run after the full local extracts and district generation. This checks
geographical ownership. A separate geometry and in-game test checks what
each of those districts actually contains.
"""
from collections import Counter
import json

import numpy as np
import osmium
import shapely

import city
from strait_municipal import HOME, INPUTS, coverage, nominal, sources
from strait_pages import verify_source


def bounds():
    registry = json.loads((HOME/"districts.json").read_text("utf8"))
    extra = [nominal(r) for r in registry if r["key"].startswith("st")]
    region = shapely.union_all([coverage(), *extra])
    shapely.prepare(region)
    return region


def centres(path, region):
    count = Counter()
    places = osmium.filter.TagFilter(*[("place",item) for item in ("city","town","village","hamlet")])
    for point in osmium.FileProcessor(str(path),osmium.osm.NODE).with_filter(places):
        if not point.location.valid() or not point.tags.get("name:zh",point.tags.get("name")):
            continue
        kind = point.tags["place"]
        count[kind] += 1
        if not shapely.intersects_xy(region, point.lon, point.lat):
            count["outside_"+kind] += 1
    return count


def features(source, region):
    totals = Counter()
    excluded = []
    samples = []
    gaps = []

    def flush():
        if not samples:
            return
        xy = np.asarray(samples, np.float64)
        inside = shapely.intersects_xy(region, xy[:,0], xy[:,1])
        gaps.extend(xy[~inside].tolist())
        totals["samples"] += len(xy)
        samples.clear()

    with source.open("rb") as stream:
        for raw in stream:
            if not raw.startswith((b'["buildings"', b'["roads"', b'["restricted"')):
                continue
            kind, pts, *extra = json.loads(raw)
            if kind == "restricted":
                excluded.append(city.polygon(pts, extra[0]))
            elif kind == "roads":
                width, bridge, category = extra
                if not bridge and (width < 4.8 or category in ("service","living_street","pedestrian")):
                    continue
                samples.extend(pts)
            else:
                x, y = zip(*pts)
                samples.append(((min(x)+max(x))*.5, (min(y)+max(y))*.5))
            if len(samples) >= 10000:
                flush()
    flush()
    if gaps:
        tree = shapely.STRtree(excluded)
        for x, y in gaps:
            if len(tree.query(shapely.Point(x,y), predicate="intersects")):
                totals["excluded"] += 1
            else:
                totals["missing"] += 1
    return totals


def main():
    region = bounds()
    totals = Counter()
    for (file,_), (name, source) in zip(INPUTS.values(), sources()):
        verify_source(file)
        sample = centres(file, region)+features(source, region)
        print(name, dict(sample), flush=True)
        totals.update(sample)
    print("Combined", dict(totals), flush=True)
    if (not totals["samples"] or not totals["city"] or not totals["town"] or
            totals["missing"] or any(k.startswith("outside_") and v for k,v in totals.items())):
        raise ValueError("Districts do not cover the civil extracts")


if __name__ == "__main__":
    main()
