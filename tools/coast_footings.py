# SPDX-License-Identifier: GPL-3.0-or-later
"""Protect existing coastal building plinths when applying the sea survey.

Reads the public city BL01 blocks, not personal scenery. A cell is retained
only if lowering it would remove the existing contact with the terrain or
worsen a pre-existing gap. No new positive ground heights are invented.
"""
from collections import defaultdict
from hashlib import sha256
import argparse
import json
import struct

import numpy as np
from scipy.ndimage import maximum_filter

from bake_terrain import CACHE, DATA, DEST, EAST, NORTH, R, SOUTH, WEST, foundation_grid, grid, strait_sea

CITY = DATA/"city"
WIDTH = (EAST-WEST)*R+1
HEIGHT = (NORTH-SOUTH)*R+1
OFFSETS = np.array([[0,0],[0,1],[1,0],[1,1]])


def weights(u, v):
    return np.column_stack(((1-u)*(1-v), (1-u)*v, u*(1-v), u*v))


def retain(before, after, influence, plinth):
    """Minimal number of restoring nodes per bilinear footprint sample."""
    old = (before*influence).sum(axis=1)
    new = (after*influence).sum(axis=1)
    # Limit the target to the prior support. If the original centre was
    # already wet its physical floor was at zero and need not be raised.
    target = np.minimum(old, np.maximum(plinth, .01))
    missing = np.where(old>0, target-new, 0.)
    gain = (before-after)*influence
    order = np.argsort(-gain, axis=1, kind="stable")
    ranked = np.take_along_axis(gain, order, axis=1)
    preceding = np.cumsum(ranked, axis=1)-ranked
    use = (preceding < missing[:,None]-1.e-7) & (ranked>0)
    result = np.zeros_like(gain, dtype=bool)
    np.put_along_axis(result, order, use, axis=1)
    return result


def footprints():
    # The collision solver extends measured and inferred walls 3.7 and
    # 3.2 metres down from the base. Exclude trees and bridge supports.
    for district in json.loads((CITY/"districts.json").read_text("utf8")):
        path = CITY/(district["key"]+".blocks")
        with path.open("rb") as source:
            magic,count,lon,lat,east,north = struct.unpack("<4sI4d",source.read(40))
        if magic != b"BL01" or count != district["boxes"] or path.stat().st_size != 40+count*40:
            raise ValueError("Invalid block directory " + path.name)
        if not count:
            continue
        v = np.memmap(path, mode="r", dtype="<f4", offset=40, shape=(count,10))
        x = (lon-WEST+v[:,0].astype(float)/east)*R
        y = (lat-SOUTH-v[:,1].astype(float)/north)*R
        active = (v[:,9] <= 1) & (x>=0) & (x<WIDTH-1) & (y>=0) & (y<HEIGHT-1)
        yield y[active],x[active],v[active,2]-np.where(v[active,9]==0,3.7,3.2)


def near_water():
    candidates = defaultdict(list)
    for y,x,base in footprints():
        for ty in np.unique(y.astype(int)//R):
            for tx in np.unique(x.astype(int)//R):
                on_page = (y>=ty*R)&(y<(ty+1)*R)&(x>=tx*R)&(x<(tx+1)*R)
                if not np.any(on_page):
                    continue
                rows,cols = y[on_page]-ty*R,x[on_page]-tx*R
                wet = strait_sea(WEST+tx, SOUTH+ty, supports=False)
                i,j = rows.astype(int),cols.astype(int)
                edge = wet[i,j] | wet[i+1,j] | wet[i,j+1] | wet[i+1,j+1]
                if edge.any():
                    candidates[int(tx),int(ty)].append(np.column_stack((rows[edge],cols[edge],base[on_page][edge])))
    return candidates


def risen(source, lon, lat):
    """How far the ground near each node stands above the source, with its 300 m round.

    Houses moved up with the fill. Their walls ask for no more than they did."""
    now, before = (np.maximum(h, 0).astype(float) for h in (grid(source, lon, lat), grid(source, lon, lat, low=False, reclaimed=False)))
    return maximum_filter(np.maximum(now-before, 0.), size=7)


def generate(prior=()):
    retained, near_fill = set(), set()
    prior = np.asarray(prior, dtype=np.int64)
    inspected = affected = 0
    for (tx,ty),blocks in sorted(near_water().items()):
        lon,lat = WEST+tx,SOUTH+ty
        source = CACHE/f"N{lat:02d}E{lon:03d}.hgt.gz"
        old = foundation_grid(source, lon, lat)
        wet = grid(source, lon, lat, ocean=strait_sea(lon,lat,supports=False))
        y,x,base = np.vstack(blocks).T
        rise = risen(source, lon, lat)
        base = base-rise[np.rint(y).astype(int),np.rint(x).astype(int)]
        v,u = prior//WIDTH-ty*R,prior%WIDTH-tx*R
        here = (v>=0)&(v<=R)&(u>=0)&(u<=R)
        near_fill.update(prior[here][maximum_filter(rise, size=3)[v[here],u[here]]>0].tolist())
        i,j = y.astype(int),x.astype(int)
        yy,xx = i[:,None]+OFFSETS[:,0],j[:,None]+OFFSETS[:,1]
        keep = retain(old[yy,xx].astype(float), wet[yy,xx].astype(float), weights(y-i,x-j), base)
        ids = (yy[keep]+ty*R)*WIDTH+(xx[keep]+tx*R)
        retained.update(ids.tolist())
        inspected += len(base)
        affected += int(keep.any(axis=1).sum())
    # The test above cannot tell how much a support beside the fill still carries. Keep those.
    print("Shoreline candidates", inspected, "footings", affected, "retained nodes", len(retained), "kept beside the fill", len(near_fill-retained))
    retained |= near_fill
    digest = sha256((DEST/"strait.sea").read_bytes()).hexdigest()
    return dict(survey_sha256=digest, cells=sorted(retained))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check", action="store_true")
    args = cli.parse_args()
    target = CITY/"shore-foundations.json"
    prior = json.loads(target.read_text("utf8"))["cells"] if target.is_file() else ()
    text = json.dumps(generate(prior), separators=(",",":"))+"\n"
    if args.check:
        if target.read_text("utf8") != text:
            raise SystemExit("Shore supports diverged")
    else:
        target.write_text(text, encoding="utf8", newline="\n")
