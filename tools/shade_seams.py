# SPDX-License-Identifier: GPL-3.0-or-later
"""Light steps along joints where the outer surface itself is smooth.

Two skins that meet at a joint can agree in position and still carry vertex
normals taken from their own section alone. The sun then draws a straight
line across a surface that has no fold there. For every open edge of a panel
this looks for the panel that continues it, within REACH, and compares the
geometric angle with the angle between the shading normals, and the baked
share of open sky on either side.

    python tools/shade_seams.py [TYPE ...] [--list N]

Prints, per type, the length in metres of joints whose faces turn by less
than FLAT degrees while their shading turns by more than STEP or their open
sky differs by more than DIM, counting only edges that can be seen from
outside.
"""
import argparse
import collections
import json
from pathlib import Path
import sys

import numpy as np
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
from crossing import make_scene
from shell_audit import ancestor_names, classify_node
from skin import BAKE, gather, visibility

REACH, SPACING, FLAT, STEP, DIM = .003, .006, 4., 7., .10


def angle(a, b):
    return np.degrees(np.arccos(np.clip((a*b).sum(1), -1., 1.)))


def survey(key):
    doc = json.loads((BAKE/f"{key}.json").read_text("utf8"))
    nodes = doc["nodes"]
    frames, xyz, normals, solid = gather(doc, (BAKE/f"{key}.bin").read_bytes())
    ids = {id(node): i for i, node in enumerate(nodes)}
    points, shade, flat, owner, weight, sky = [], [], [], [], [], []
    rim = []
    for node, _, index, offset in frames:
        i = ids[id(node)]
        # Covers move, and their gaps are real. Only fixed or hinged skins count.
        if classify_node(nodes, doc["materials"], i) != "skin":
            continue
        face = np.asarray(index).reshape(-1, 3)+offset
        _, place = np.unique(np.rint(xyz*2000).astype(np.int64)[face.ravel()], axis=0, return_inverse=True)
        place = place.reshape(-1, 3)
        a, b, c = (xyz[face[:, k]].astype(float) for k in range(3))
        plane = np.cross(b-a, c-a)
        plane /= np.maximum(np.linalg.norm(plane, axis=1, keepdims=True), 1.e-12)
        edges = np.concatenate([place[:, [k, (k+1) % 3]] for k in range(3)])
        corner = np.concatenate([face[:, [k, (k+1) % 3]] for k in range(3)])
        side = np.tile(np.arange(len(face)), 3)
        _, first, count = np.unique(np.sort(edges, axis=1), axis=0, return_index=True, return_counts=True)
        for e in first[count == 1]:
            p, q = xyz[corner[e]].astype(float)
            m, n = normals[corner[e]].astype(float)
            rim.append(corner[e])
            length = np.linalg.norm(q-p)
            steps = max(1, int(np.ceil(length/SPACING)))
            t = ((np.arange(steps)+.5)/steps)[:, None]
            points.append(p+(q-p)*t)
            v = m+(n-m)*t
            sky.append(np.column_stack((np.full(steps, len(rim)-1), t[:, 0])))
            shade.append(v/np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1.e-9))
            flat.append(np.tile(plane[side[e]], (steps, 1)))
            owner.append(np.full(steps, i))
            weight.append(np.full(steps, length/steps))
    if not points:
        return 0., []
    points, shade, flat = map(np.concatenate, (points, shade, flat))
    owner, weight, sky = map(np.concatenate, (owner, weight, sky))
    used, slot = np.unique(np.array(rim), return_inverse=True)
    open_sky = visibility(xyz[used], normals[used], solid, 96, False)[slot.reshape(-1, 2)]
    ends = open_sky[sky[:, 0].astype(int)]
    lit = ends[:, 0]+(ends[:, 1]-ends[:, 0])*sky[:, 1]
    # A panel may be wound either way. Its shading normal says which way is out.
    flat *= np.where((flat*shade).sum(1) < 0., -1., 1.)[:, None]
    near, other = cKDTree(points).query(points, k=8, distance_upper_bound=REACH+SPACING*.5)
    rows = np.repeat(np.arange(len(points)), 8)
    near, other = near.ravel(), other.ravel()
    keep = np.isfinite(near)
    rows, other, near = rows[keep], other[keep], near[keep]
    keep = owner[rows] != owner[other]
    rows, other, near = rows[keep], other[keep], near[keep]
    order = np.lexsort((near, rows))
    rows, other = rows[order], other[order]
    rows, first = np.unique(rows, return_index=True)
    other = other[first]
    bad = (angle(flat[rows], flat[other]) < FLAT) & (
        (angle(shade[rows], shade[other]) > STEP) | (np.abs(lit[rows]-lit[other]) > DIM))
    rows, other = rows[bad], other[bad]
    if not len(rows):
        return 0., []
    scene = make_scene(xyz, solid)
    out = scene.run((points[rows]+flat[rows]*.004).astype(np.float32), flat[rows].astype(np.float32), query="OCCLUDED")
    rows, other = rows[out == 0], other[out == 0]
    found = collections.defaultdict(lambda: [0., 0., np.zeros(3), 0.])
    turn = angle(shade[rows], shade[other])
    for r, o, deg in zip(rows, other, turn):
        pair = tuple(sorted((int(owner[r]), int(owner[o]))))
        row = found[pair]
        row[0] += weight[r]*.5
        row[1] = max(row[1], deg)
        row[2] += points[r]*weight[r]*.5
        row[3] = max(row[3], abs(lit[r]-lit[o]))
    listed = sorted(((length, deg, at/length, pair, dim) for pair, (length, deg, at, dim) in found.items()), key=lambda r: -r[0])

    def name(i):
        return " < ".join([n for n in ancestor_names(nodes, i) if n][:3])+f" #{i}"
    return sum(r[0] for r in listed), [(l, d, dim, at, name(p[0]), name(p[1])) for l, d, at, p, dim in listed]


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("types", nargs="*")
    parser.add_argument("--list", type=int, default=0)
    args = parser.parse_args()
    for key in args.types or sorted(json.loads((BAKE.parent.parent/"data/fleet.json").read_text("utf8"))):
        if not (BAKE/f"{key}.bin").exists():
            continue
        total, rows = survey(key)
        print(f"{key:14s} light steps {total:6.2f} m")
        for length, deg, dim, at, a, b in rows[:args.list]:
            print(f"  {length:5.2f} m {deg:4.0f} deg {dim:4.2f} sky {np.round(at, 2).tolist()}  {a}  |  {b}")


if __name__ == "__main__":
    main()
