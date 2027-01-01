# SPDX-License-Identifier: GPL-3.0-or-later
"""Find roads that lie on open water without a bridge.

python tools/roads_at_sea.py [--write] [--check]

A road counts when the ground below it is drawn as sea, it is no deck, and the
sea is also there in at least seven of eight directions 150 m away. A road
along the shore or across a pond does not count. Islands with their own mesh
are land. Map data (c) OpenStreetMap contributors, ODbL 1.0.
"""
import argparse
from collections import Counter, defaultdict
import csv
import json
import math
from multiprocessing import Pool
from pathlib import Path
import struct

import numpy as np

import city_regrade
import street_pages
from civic_geometry import CITY, ROOT

TABLE = ROOT/"docs/roads-at-sea.csv"
SEA = -.5           # source height in native/shaders/ground.gdshader
REACH, SIDES = 150., 7
CELL = .01
# A road net over water shows at a glance. One causeway does not.
NET_KM, NET_CELLS = 5., 6
PLACES = 20
AREAS = {"112-113.8": (112., 113.8), "113.8-125": (113.8, 125.)}
_ground = _islands = None


def afloat(bed, lat, lon, top, east, north):
    """Which points of a road surface lie on open sea. `bed` gives heights with the sea below zero."""
    out = (bed(lat, lon) < SEA) & (top < 2.5)
    s = np.flatnonzero(out)
    if len(s):
        wet = np.zeros(len(s), int)
        for a in np.arange(8)*math.pi/4:
            wet += bed(lat[s]+REACH*math.sin(a)/north, lon[s]+REACH*math.cos(a)/east) < SEA
        out[s] = wet >= SIDES
    return out


def nets(cells):
    """Groups of touching cells, with their kilometres, longest first."""
    left, groups = dict(cells), []
    while left:
        todo, group = [next(iter(left))], []
        while todo:
            at = todo.pop()
            if at not in left:
                continue
            group.append((at, left.pop(at)))
            todo += [(at[0]+i, at[1]+j) for i in (-1, 0, 1) for j in (-1, 0, 1)]
        km = sum(v for _, v in group)
        groups.append(dict(km=km, cells=len(group),
                           lat=sum((a[0]+.5)*v for a, v in group)/km*CELL, lon=sum((a[1]+.5)*v for a, v in group)/km*CELL))
    return sorted(groups, key=lambda g: -g["km"])


def start(city):
    global _ground, _islands
    from coastal_entries import dry_streams
    _ground, _islands = city_regrade.Ground(city), dry_streams(city/"islets.shore")


def bed(lat, lon):
    from coastal_entries import ORIGIN, METRES, PITCH, islands_at
    h = _ground.bed(lat, lon)[0]
    s = np.flatnonzero(h < SEA)
    if len(s):
        points = np.column_stack((lon[s], lat[s]))
        cells = np.floor((points-ORIGIN)*METRES/PITCH)
        lo, hi = cells.min(axis=0)-1, cells.max(axis=0)+1
        near = {k: v for k, v in _islands.items() if lo[0] <= k[0] <= hi[0] and lo[1] <= k[1] <= hi[1]}
        if near:
            h[s] = np.maximum(h[s], islands_at(points, near))
    return h


def sector(job):
    city, key = job
    with (city/(key+".blocks")).open("rb") as f:
        _, _, lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))
    total, found = 0., Counter()
    path = city/(key+".roads")
    for head, body, _ in city_regrade.road_pages(street_pages.classic(path.read_bytes())) if path.exists() else ():
        n = head[2]
        q = np.frombuffer(body, "<f4", n*10)
        v, t = q[:3*n].reshape(-1, 4, 3).astype(float), q[8*n:].reshape(-1, 4, 2)
        v = v[t[:, 0, 0] > 0]
        if not len(v):
            continue
        along = (v[:, 2, ::2]+v[:, 3, ::2]-v[:, 0, ::2]-v[:, 1, ::2])*.5
        km, mid = np.hypot(*along.T)*.001, v.mean(axis=1)
        y, x = lat-mid[:, 2]/north, lon+mid[:, 0]/east
        total += km.sum()
        for i in np.flatnonzero(afloat(bed, y, x, v[:, :, 1].max(axis=1), east, north)):
            found[math.floor(y[i]/CELL), math.floor(x[i]/CELL)] += km[i]
    return lon, total, found


def survey(city, jobs):
    rows = json.loads((city/"districts.json").read_text("utf8"))
    total, sea, cells = Counter(), Counter(), defaultdict(float)
    with Pool(jobs, start, (city,)) as pool:
        for lon, km, found in pool.imap_unordered(sector, [(city, r["key"]) for r in rows], 4):
            area = next(k for k, (w, e) in AREAS.items() if w <= lon < e)
            total[area] += km
            sea[area] += sum(found.values())
            for at, v in found.items():
                cells[at] += v
    table = [dict(kind="area", name=k, road_km=f"{total[k]:.0f}", sea_km=f"{sea[k]:.1f}", share_pct=f"{100*sea[k]/max(1., total[k]):.3f}", lat="", lon="") for k in AREAS]
    for k, g in enumerate(nets(cells)):
        # The longest of the rest are listed for a look at them, and not checked.
        kind = "net" if g["km"] >= NET_KM and g["cells"] >= NET_CELLS else "place" if k < PLACES else ""
        if kind:
            table.append(dict(kind=kind, name="", road_km="", sea_km=f"{g['km']:.2f}", share_pct="", lat=f"{g['lat']:.3f}", lon=f"{g['lon']:.3f}"))
    return table


def worse(now, before):
    """Areas whose share grew, and road nets over water that the table does not list."""
    was = {r["name"]: float(r["share_pct"]) for r in before if r["kind"] == "area"}
    out = [f"{r['name']} {was[r['name']]} -> {r['share_pct']} %" for r in now if r["kind"] == "area" and float(r["share_pct"]) > was[r["name"]]+.002]
    known = [(float(r["lat"]), float(r["lon"]), float(r["sea_km"])) for r in before if r["kind"] == "net"]
    for r in now:
        if r["kind"] == "net" and not any(abs(float(r["lat"])-a) < .03 and abs(float(r["lon"])-b) < .03 and float(r["sea_km"]) < km+1. for a, b, km in known):
            out.append(f"road net at sea {r['lat']}, {r['lon']}, {r['sea_km']} km")
    return out


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--city", type=Path, default=CITY)
    cli.add_argument("--jobs", type=int, default=4)
    cli.add_argument("--write", action="store_true")
    cli.add_argument("--check", action="store_true")
    args = cli.parse_args()
    table = survey(args.city, args.jobs)
    for r in table:
        print(*r.values(), sep="\t")
    if args.write:
        with TABLE.open("w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, table[0], lineterminator="\n")
            w.writeheader()
            w.writerows(table)
    if args.check:
        bad = worse(table, list(csv.DictReader(TABLE.open(encoding="utf-8"))))
        if bad:
            raise SystemExit("\n".join(bad))


if __name__ == "__main__":
    main()
