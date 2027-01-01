# SPDX-License-Identifier: GPL-3.0-or-later
"""Add very large lots without a mapped height to public_complexes.json.

PAC_AREA=west,south,east,north python tools/large_lots.py

The city bake draws one box per footprint and estimates a height where the map
has none. For a footprint over 220 m long or 32,000 m2 that box becomes a wall
across the town. civic_complexes.py builds these lots from their outline, with
courtyards, wings and roofs. This tool lists them for the sectors of PAC_AREA.
Run it after the sectors are installed and before landmarks.py. Lots with a
mapped height or storeys stay as they are. Map data © OpenStreetMap
contributors, ODbL 1.0, from the staged extracts of outer_municipal.py.
"""
import json

import numpy as np
import shapely as sp

from civic_geometry import CITY, ROOT, scales
from map_edges import AREA, PROVINCES, owned

TARGET = ROOT/"tools/public_complexes.json"
HEIGHT, LENGTH, EXTENT = 35., 220., 32_000.


def lots(known):
    """Boxes of mapped footprints over the limits."""
    for record in json.loads((CITY/"districts.json").read_text("utf8")):
        key = record["key"]
        if not owned(record["lon"], record["lat"]):
            continue
        rows = np.fromfile(CITY/(key+".blocks"), "<f4", offset=40).reshape(-1, 10).astype(float)
        large = (rows[:, 9] == 0.) & (rows[:, 4] > HEIGHT)
        large &= (np.maximum(rows[:, 3], rows[:, 5]) > LENGTH) | (rows[:, 3]*rows[:, 5] > EXTENT)
        meta = json.loads((CITY/(key+".json")).read_text("utf8"))
        (lat, lon), (east, north) = meta["origin"], meta["scale"]
        for i in np.flatnonzero(large):
            if (key, int(i)) not in known:
                yield key, int(i), lon+rows[i, 0]/east, lat-rows[i, 1]/north, rows[i]


def outlines(points):
    """The mapped footprint around each lot: extract, tags and rings."""
    tree = sp.STRtree(sp.points(points))
    for name in PROVINCES:
        with (ROOT/"local/bake"/name/"public.jsonl").open("rb") as f:
            for line in f:
                if not line.startswith(b'["buildings",'):
                    continue
                _, shell, holes, kind, height, levels = json.loads(line)[:6]
                x, y = np.array(shell).T
                if max(np.ptp(x), np.ptp(y)) < .0012 or len(shell) < 4:
                    continue
                poly = sp.Polygon(shell, holes)
                for k in tree.query(sp.box(*poly.bounds), predicate="contains"):
                    yield int(k), name, poly, kind, height, levels


def main():
    if not AREA:
        raise SystemExit("Set PAC_AREA to the new sectors")
    text = TARGET.read_text("utf8")
    items = json.loads(text)["items"]
    found = list(lots({(e["zone"], e["index"]) for e in items}))
    best = {}
    for k, name, poly, kind, height, levels in outlines([(v[2], v[3]) for v in found]):
        _, _, lon, lat, row = found[k]
        east, north = scales(lat)
        local = sp.transform(poly, lambda p: (p-[lon, lat])*[east, -north])
        box = local.minimum_rotated_rectangle
        # The box of the lot is the smallest rectangle around its outline.
        gap = abs(box.centroid.x)+abs(box.centroid.y)+abs(box.area-row[3]*row[5])/300.
        if gap < 4. and (k not in best or gap < best[k][0]):
            best[k] = gap, name, local, kind, height, levels
    added, mapped = [], 0
    for k, (key, i, lon, lat, row) in enumerate(found):
        if k not in best:
            print("no outline", key, i, round(lon, 5), round(lat, 5))
            continue
        _, name, local, kind, height, levels = best[k]
        if height or levels:
            mapped += 1
            continue
        plan = local.simplify(.35)
        if not plan.is_valid or plan.geom_type != "Polygon":
            plan = local
        ring = lambda r: [[round(x, 2), round(y, 2)] for x, y in list(r.coords)[:-1]]
        entry = {"zone": key, "index": i, "lat": round(lat, 8), "lon": round(lon, 8), "base": round(row[2], 3),
                 "seed": float(row[8]), "w": round(row[3], 3), "d": round(row[5], 3), "h": round(row[4], 3),
                 "kind": kind, "tag": 0.0, "levels": 0.0, "extract": name, "shell": ring(plan.exterior)}
        if plan.interiors:
            entry["holes"] = [ring(r) for r in plan.interiors]
        added.append("  "+json.dumps(entry, ensure_ascii=False, separators=(",", ":")))
    if added:
        end = text.rindex("}", 0, text.rindex("]"))+1
        text = text[:end]+",\n"+",\n".join(added)+text[end:]
        json.loads(text)
        TARGET.write_text(text, "utf8", newline="\n")
    print(len(found), "large lots,", len(added), "added,", mapped, "with a mapped height or storeys")


if __name__ == "__main__":
    main()
