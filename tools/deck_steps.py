# SPDX-License-Identifier: GPL-3.0-or-later
"""Find roads and tracks that broke when the ground under them was raised.

python tools/deck_steps.py --before CITY --atlas OLD.acd [--leave FILE]

A road on the ground moves with it, a bridge span keeps its level, see
city_regrade.py. Where the new ground is much higher, the first span behind an
abutment ends below it, or the deck climbs to it like a wall. The same happens
beside a cell that a fill has closed, where a road takes the new ground itself
and the next piece only its rise.

Every road top is compared with the same one in the city from before: roads,
road bridges, footbridges and the approaches of tunnels. So is every piece of
track. Three things count as a fault:

- under: an end lies below the ground recorded under it, and did not before.
- kink: the piece is steeper than the limit and by three points steeper than
  before, and not because the ground itself is.
- parted: two ends that met are more than 5 cm apart in height.

Districts whose pieces differ in number were baked anew. Nothing can be
compared there, so they only add to the totals.

Apart from that the tool lists sunken ground: roads that were laid on it when
it was more than a metre higher. road.gdshader still draws them on the ground
of today, so it is the shore that is too low there, not the road too high.

--leave writes the nodes around the faults that were raised. reclaimed.py
--leave then leaves them in the sea, and the steps after it run again.
"""
import argparse
from collections import Counter
import json
from multiprocessing import Pool
from pathlib import Path
import struct

import numpy as np
from scipy.spatial import cKDTree

import bake_terrain as dem
import civic_geometry
import roads_at_sea
import shards
import street_pages
from city_regrade import APART, RAILS, ROAD, STEEPER, SX, SZ, Banks, Change, road_pages

CITY = civic_geometry.CITY
TRACK = .04               # steepest grade of a track that is not looked at, ROAD for a road
JOINT = .05
KINDS = "under", "kink", "parted"
CLEAR = 1.                # a span, by its height above the ground
COLUMNS = (dem.EAST-dem.WEST)*dem.R+1


def roads(city, key):
    """Both ends of every road top: latitude, longitude, height and recorded ground, and the length."""
    path = city/(key+".roads")
    with (city/(key+".blocks")).open("rb") as f:
        lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))[2:]
    out = [np.zeros((0, 2, 4))]
    for head, body, _ in road_pages(street_pages.classic(path.read_bytes()) if path.exists() else bytes(8)):
        n = head[2]
        q = np.frombuffer(body, "<f4").astype(float)
        v, u = q[:3*n].reshape(-1, 4, 3), q[8*n:10*n].reshape(-1, 4, 2)
        top = u[:, 0, 0] > 0.
        ends = []
        for a, b in ((0, 1), (3, 2)):
            x, y, z = (v[top][:, a]+v[top][:, b]).T*.5
            ends.append(np.column_stack((lat-z/north, lon+x/east, y, (u[top][:, a, 1]+u[top][:, b, 1])*.5)))
        out.append(np.stack(ends, axis=1))
    return np.concatenate(out)


def tracks(city):
    """The same for the railways. Their record is the height above the ground."""
    raw, at, out = shards.read(city, "railways.rls"), 8, [np.zeros((0, 2, 4))]
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        x, z, code, n = struct.unpack_from("<iiII", raw, at)
        if code & 7 in (0, 1, 4):
            r = np.frombuffer(raw, "<f4", n*16, at+16).reshape(n, 16).astype(float)
            ends = []
            for k in (0, 1):
                y = r[:, 7]+k*r[:, 6]
                ends.append(np.column_stack((26.-((z+.5)*RAILS+r[:, 11]+k*r[:, 10])/SZ, 119.+((x+.5)*RAILS+r[:, 3]+k*r[:, 2])/SX, y, y-np.abs(r[:, 12+k]))))
            out.append(np.stack(ends, axis=1))
        at += 16+64*n
    return np.concatenate(out)


def grade(p):
    """Length and grade of each piece. Half a metre at least, so that a sliver is not a wall."""
    length = np.hypot((p[:, 1, 0]-p[:, 0, 0])*SZ, (p[:, 1, 1]-p[:, 0, 1])*SX*np.cos(np.radians(p[:, 0, 0]))/np.cos(np.radians(26.)))
    return length, np.abs(p[:, 1, 2]-p[:, 0, 2])/np.maximum(length, .5)


def faults(old, new, limit, lift, level):
    """Masks of the pieces that went under the ground and of those that broke.

    lift gives the rise of the ground at points and level its height now, in metres."""
    under = ((new[:, :, 2]-new[:, :, 3] < -.05) & (old[:, :, 2]-old[:, :, 3] >= -.05)).any(axis=1)
    steep = (grade(new)[1] > limit) & (grade(new)[1] > grade(old)[1]+STEEPER)
    kink = np.zeros(len(new), bool)
    s = np.flatnonzero(steep)
    if len(s):
        at = old[s, :, 0].ravel(), old[s, :, 1].ravel()
        moved, rise, ground = new[s, :, 2]-old[s, :, 2], lift(*at).reshape(-1, 2), level(*at).reshape(-1, 2)
        apart = lambda a, b: np.abs((a[:, 1]-a[:, 0])-(b[:, 1]-b[:, 0])) > APART
        kink[s] = apart(moved, rise) & apart(new[s, :, 2], ground)
    return under, kink


def parted(old, new):
    """Largest height between each piece and the pieces whose ends it used to meet."""
    a, b = old.reshape(-1, 4), new.reshape(-1, 4)
    out = np.zeros(len(a))
    s = np.flatnonzero(np.abs(a[:, 2]-b[:, 2]) > .01)
    if len(s):
        at = a[:, :2]*[SZ, SX]
        gap, i = cKDTree(at).query(at[s], k=min(8, len(at)), distance_upper_bound=.05)
        found = np.isfinite(gap)
        i = np.where(found, i, 0)
        met = found & (np.abs(a[i, 2]-a[s, None, 2]) < JOINT)
        out[s] = np.where(met, np.abs(b[i, 2]-b[s, None, 2]), 0.).max(axis=1)
    return out.reshape(-1, 2).max(axis=1)


def corners(points):
    """Lattice nodes around points of latitude and longitude, by number."""
    cell = np.floor((points-[dem.SOUTH, dem.WEST])*dem.R+1e-9).astype(np.int64)
    return np.unique((cell[:, None, 0]+[0, 0, 1, 1])*COLUMNS+cell[:, None, 1]+[0, 1, 0, 1])


def compare(name, old, new, limit, lift, level):
    """Counts of one layer, and its faults as rows: layer, kind, place, before and after."""
    total = Counter({"pieces": len(new)})
    span = (new[:, :, 2]-new[:, :, 3] > CLEAR).any(axis=1)
    total["spans"], total["steep spans"] = int(span.sum()), int((span & (grade(new)[1] > limit) & (grade(new)[0] > 2.)).sum())
    if len(old) != len(new) or not np.allclose(old[:, :, :2], new[:, :, :2], atol=1e-6):
        total["not comparable"] = len(new)
        return total, []
    total["steep spans before"] = int(((old[:, :, 2]-old[:, :, 3] > CLEAR).any(axis=1) & (grade(old)[1] > limit) & (grade(old)[0] > 2.)).sum())
    total["moved"] = int((np.abs(new[:, :, 2]-old[:, :, 2]) > .01).any(axis=1).sum())
    rows = []
    gap = parted(old, new)
    for kind, mask in zip(KINDS, (*faults(old, new, limit, lift, level), gap > JOINT)):
        total[kind] = int(mask.sum())
        for a, b, g in zip(old[mask], new[mask], gap[mask]):
            size = {"under": ((a[:, 2]-a[:, 3]).min(), (b[:, 2]-b[:, 3]).min()), "kink": (grade(a[None])[1][0], grade(b[None])[1][0]), "parted": (0., g)}
            rows.append((name, kind, b[:, :2].tolist(), *size[kind]))
    return total, rows


def sunken(p, level):
    """How far the ground of today is below the one that each road was laid on."""
    at = level(p[:, :, 0].ravel(), p[:, :, 1].ravel()).reshape(-1, 2)
    return np.where((p[:, :, 2]-p[:, :, 3] < CLEAR).all(axis=1), (p[:, :, 3]-at).max(axis=1), 0.)


def begin(before, city, change):
    global WORK
    roads_at_sea.start(city)
    WORK = before, city, change


def level(lat, lon):
    """The ground with the small islands, cut at sea level."""
    return np.maximum(0., roads_at_sea.bed(lat, lon))


def district(key):
    before, city, change = WORK
    p = roads(city, key)
    gap = sunken(p, level)
    s = np.flatnonzero(gap > CLEAR)
    return key, np.column_stack((p[s, 0, :2], grade(p[s])[0], gap[s])), *compare(key, roads(before, key) if (before/(key+".blocks")).exists() else np.zeros((0, 2, 4)), p, ROAD, change, level)


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--before", type=Path, required=True, help="data/city from before the change")
    cli.add_argument("--atlas", type=Path, required=True, help="the strait.acd it was fitted to")
    cli.add_argument("--city", type=Path, default=CITY)
    cli.add_argument("--leave", type=Path, help="write the raised nodes around the faults")
    cli.add_argument("--jobs", type=int, default=3)
    args = cli.parse_args()
    atlas = civic_geometry.ATLAS
    change = Change(args.atlas, atlas, [Banks((c/"shore-grades.bin").read_bytes()) for c in (args.before, args.city)])
    keys = [r["key"] for r in json.loads((args.city/"districts.json").read_text("utf8"))]
    totals, rows, sunk = {"roads": Counter(), "tracks": Counter()}, [], []
    with Pool(args.jobs, begin, (args.before, args.city, change)) as pool:
        for key, low, total, found in pool.imap_unordered(district, keys, 8):
            totals["roads"].update(total)
            sunk.append(low)
            rows += found
    roads_at_sea.start(args.city)
    old, new = tracks(args.before), tracks(args.city)
    if len(old) == len(new):
        # The record has no sign, so a buried track looks like a raised one.
        new[:, :, 3] = old[:, :, 3]+change(old[:, :, 0].ravel(), old[:, :, 1].ravel()).reshape(-1, 2)
    total, found = compare("railways", old, new, TRACK, change, level)
    totals["tracks"] = total
    rows += found
    for layer, total in totals.items():
        print(layer, json.dumps(total))
    for name in KINDS:
        here = sorted((r for r in rows if r[1] == name), key=lambda r: r[3]-r[4] if name == "under" else r[4], reverse=True)
        print(name, len(here), "in", len({tuple(np.round(r[2][0], 2)) for r in here}), "places")
        for r in here[:8]:
            print("  ", r[0], *np.round(r[2][0], 5), "before", round(float(r[3]), 2), "now", round(float(r[4]), 2))
    sunk = np.concatenate(sunk)
    print("sunken", len(sunk), "pieces", round(sunk[:, 2].sum()*.001, 1), "km, over 3 m", round(sunk[sunk[:, 3] > 3., 2].sum()*.001, 1), "km, deepest", round(sunk[:, 3].max(initial=0.), 1), "m")
    order, seen = np.argsort(-sunk[:, 3]), set()
    for lat, lon, _, gap in sunk[order]:
        cell = round(lat, 2), round(lon, 2)
        if cell not in seen:
            seen.add(cell)
            near = (np.abs(sunk[:, 0]-lat) < .005) & (np.abs(sunk[:, 1]-lon) < .005)
            print("  ", round(lat, 5), round(lon, 5), round(gap, 1), "m,", round(sunk[near, 2].sum()), "m of road around it")
        if len(seen) == 20:
            break
    if args.leave:
        ids = corners(np.array([p for r in rows for p in r[2]])) if rows else np.zeros(0, np.int64)
        raised = np.zeros(len(ids), bool)
        y, x = np.divmod(ids, COLUMNS)
        for (lat, lon), (old, new) in change.pages.items():
            j, i = y-(lat-dem.SOUTH)*dem.R, x-(lon-dem.WEST)*dem.R
            s = np.flatnonzero((j >= 0) & (j <= dem.R) & (i >= 0) & (i <= dem.R))
            raised[s] |= new[j[s], i[s]] > old[j[s], i[s]]
        args.leave.write_text(json.dumps(ids[raised].tolist())+"\n", "utf8", newline="\n")
        print(int(raised.sum()), "raised nodes around them")
    return int(bool(rows))


if __name__ == "__main__":
    raise SystemExit(main())
