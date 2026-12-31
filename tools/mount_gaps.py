# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that every store mount of a baked aircraft is really held by it.

Each mesh of a mount is sampled at a fixed spacing. Pieces that touch form one
body. Reported in millimetres:
  hull    distance from the body that carries the rail to the airframe
  loose   the farthest piece of the mount that touches nothing
  slit    the narrow gap between two mounts that should be one pylon
  apart   length of bare daylight between the round's axis and its mount

usage: mount_gaps.py [--bake DIR] [--limits FILE [--write]] [TYPE ...]
"""
import argparse
import json
from pathlib import Path
import sys
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree

ROOT = Path(__file__).resolve().parents[1]
STEP = .008        # sample spacing in metres
TOUCH = .010
SLIT = (.002, .045)
VERBOSE = False
SKIP = ("store", "tank adapter", "tank latch")


def sample(points, faces):
    """Points on every triangle no farther apart than STEP."""
    a, b, c = (points[faces[:, k]] for k in range(3))
    side = np.maximum.reduce([np.linalg.norm(b - a, axis=1), np.linalg.norm(c - b, axis=1), np.linalg.norm(a - c, axis=1)])
    cells = np.clip(np.ceil(side / STEP), 1, 480).astype(int)
    out = [points[np.unique(faces)]]
    for n in np.unique(cells):
        if n < 2:
            continue
        pick = cells == n
        i, j = np.meshgrid(np.arange(n + 1), np.arange(n + 1), indexing="ij")
        keep = i + j <= n
        u, v = (i[keep] / n)[None, :, None], (j[keep] / n)[None, :, None]
        out.append((a[pick][:, None] * (1 - u - v) + b[pick][:, None] * u + c[pick][:, None] * v).reshape(-1, 3))
    out = np.concatenate(out)
    return out[np.unique(np.floor(out / (STEP * .5)).astype(int), axis=0, return_index=True)[1]]


def load(folder, name):
    nodes = json.loads((folder / (name + ".json")).read_text("utf8"))["nodes"]
    buf = (folder / (name + ".bin")).read_bytes()
    racks, hull = {}, []
    for node in nodes:
        chain, at, rack, skip = [], node, None, False
        while True:
            chain.append(at)
            skip |= at["name"] in SKIP or bool(at.get("props", {}).get("internals"))
            if "pylon" in at.get("props", {}):
                rack = at["props"]["pylon"]
                racks.setdefault(rack, dict(node=at, pieces=[]))
            if at["parent"] < 0:
                break
            at = nodes[at["parent"]]
        if "mesh" not in node or skip:
            continue
        vo, nv, io, ni = node["mesh"]
        m = np.asarray(node["absolute"], float).reshape(4, 3)
        pts = np.frombuffer(buf, "<f4", nv * 11, vo).reshape(nv, 11)[:, :3] @ m[:3] + m[3]
        faces = np.frombuffer(buf, "<u4", ni, io).reshape(-1, 3)
        if rack is not None:
            racks[rack]["pieces"].append((node["name"], sample(pts, faces)))
        elif node["part"] < 13:
            hull.append((pts, faces))
    return racks, hull


def near(hull, low, high):
    """Airframe samples inside a box, so that only the local skin is refined."""
    out = []
    for pts, faces in hull:
        tri = pts[faces]
        hit = ((tri.min(1) < high) & (tri.max(1) > low)).all(1)
        if hit.any():
            out.append(sample(pts, faces[hit]))
    return np.concatenate(out) if out else np.empty((0, 3))


def split(points):
    """Separate a batched mesh into touching bodies, coarse voxels suffice."""
    cell = np.floor(points / TOUCH).astype(int)
    keys, inverse = np.unique(cell, axis=0, return_inverse=True)
    pairs = cKDTree(keys).query_pairs(1.8, output_type="ndarray")
    graph = coo_matrix((np.ones(len(pairs)), pairs.T), shape=(len(keys),) * 2)
    label = connected_components(graph, directed=False)[1][inverse.reshape(-1)]
    return [points[label == k] for k in np.unique(label)]


def measure(folder, name):
    racks, hull = load(folder, name)
    rows, cloud = {}, {}
    for index, rack in sorted(racks.items()):
        if not rack["pieces"]:
            continue
        pts = np.concatenate([p for _, p in rack["pieces"]])
        cloud[index] = pts
        skin = near(hull, pts.min(0) - .5, pts.max(0) + .5)
        tree = cKDTree(skin) if len(skin) else None
        bodies = split(pts)
        gap = [min(9., float(tree.query(b, distance_upper_bound=.5, workers=8)[0].min())) if tree is not None else 9. for b in bodies]
        axis = np.asarray(rack["node"]["absolute"], float).reshape(4, 3)[3]
        reach = [float(np.hypot(*(b - axis)[:, :2].T)[np.abs(b[:, 2] - axis[2]) < 1.].min(initial=9.)) for b in bodies]
        rail = int(np.argmin(reach))
        loose = [g for k, g in enumerate(gap) if g > TOUCH and k != rail]
        if VERBOSE:
            for k, g in enumerate(gap):
                if g > TOUCH and k != rail:
                    d = [(float(cKDTree(q).query(bodies[k][:1])[0][0]), n) for n, q in rack["pieces"]]
                    print("   ", index, min(d)[1] or "?", "gap", round(g * 1000), "at", (bodies[k].min(0) - axis).round(3), (bodies[k].max(0) - axis).round(3))
        rows[index] = dict(hull=max(0., gap[rail] - STEP) * 1000, loose=max(loose, default=0.) * 1000, apart=reach[rail] * 1000, slit=0.)
    keys = list(cloud)
    for i, a in enumerate(keys):
        tree = cKDTree(cloud[a])
        for b in keys[i + 1:]:
            d = float(tree.query(cloud[b], distance_upper_bound=.1, workers=8)[0].min())
            if SLIT[0] < d - STEP * .5 < SLIT[1]:
                rows[a]["slit"] = rows[b]["slit"] = d * 1000
    return {str(k): {q: round(v, 1) for q, v in r.items()} for k, r in rows.items()}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("types", nargs="*")
    p.add_argument("--bake", type=Path, default=ROOT / "local/bake")
    p.add_argument("--limits", type=Path)
    p.add_argument("--write", action="store_true")
    p.add_argument("--verbose", action="store_true", help="name every loose piece")
    a = p.parse_args()
    global VERBOSE
    VERBOSE = a.verbose
    names = a.types or sorted(f.stem for f in a.bake.glob("*.bin") if not f.stem.startswith("store"))
    result = {}
    for name in names:
        result[name] = measure(a.bake, name)
        for k, r in result[name].items():
            flag = " <--" if r["hull"] > 0 or r["loose"] > 0 or r["slit"] > 0 else ""
            print(f"{name:14s} mount {k:>2s}  hull {r['hull']:6.1f}  loose {r['loose']:6.1f}  slit {r['slit']:5.1f}  apart {r['apart']:6.1f}{flag}", flush=True)
    if not a.limits:
        return 0
    if a.write:
        a.limits.write_text(json.dumps(result, indent=1) + "\n")
        return 0
    limits, bad = json.loads(a.limits.read_text()), 0
    for name, racks in result.items():
        for k, r in racks.items():
            old = limits.get(name, {}).get(k, {})
            for q in ("hull", "loose", "slit"):
                if r[q] > old.get(q, 0.) + 1.:
                    print(f"{name} mount {k}: {q} {r[q]} mm, was {old.get(q, 0.)}", file=sys.stderr)
                    bad += 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
