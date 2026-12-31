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
from skin import BAKE, accessibility, gather, uncover

REACH, SPACING, FLAT, STEP, DIM = .003, .006, 4., 7., .10


def angle(a, b):
    return np.degrees(np.arccos(np.clip((a*b).sum(1), -1., 1.)))


def survey(key):
    doc = json.loads((BAKE/f"{key}.json").read_text("utf8"))
    nodes = doc["nodes"]
    frames, xyz, normals, solid = gather(doc, (BAKE/f"{key}.bin").read_bytes())
    ids = {id(node): i for i, node in enumerate(nodes)}
    points, shade, flat, owner, weight, ends, along = [], [], [], [], [], [], []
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
        _, group, count = np.unique(np.sort(edges, axis=1), axis=0, return_inverse=True, return_counts=True)
        # A panel also ends where its own cap or web turns away.
        order = np.argsort(group.ravel(), kind="stable")
        start = np.concatenate(([0], np.cumsum(count)[:-1]))
        twin = np.flatnonzero(count == 2)
        first, second = order[start[twin]], order[start[twin]+1]
        fold = np.abs((plane[side[first]]*plane[side[second]]).sum(1)) < .75
        rim = np.concatenate((order[start[count == 1]], first[fold], second[fold]))
        p, q = (xyz[corner[rim, k]].astype(float) for k in (0, 1))
        length = np.linalg.norm(q-p, axis=1)
        steps = np.maximum(1, np.ceil(length/SPACING).astype(int))
        row = np.repeat(np.arange(len(rim)), steps)
        t = ((np.arange(len(row))-np.repeat(np.cumsum(steps)-steps, steps)+.5)/steps[row])[:, None]
        points.append(p[row]+(q-p)[row]*t)
        m, n = (normals[corner[rim, k]].astype(float) for k in (0, 1))
        v = m[row]+(n-m)[row]*t
        shade.append(v/np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1.e-9))
        flat.append(plane[side[rim]][row])
        owner.append(np.full(len(row), i))
        weight.append((length/steps)[row])
        ends.append(corner[rim][row])
        along.append(t[:, 0])
    if not points:
        return 0., []
    points, shade, flat = map(np.concatenate, (points, shade, flat))
    owner, weight, ends, along = map(np.concatenate, (owner, weight, ends, along))
    # A panel may be wound either way. Its shading normal says which way is out.
    flat *= np.where((flat*shade).sum(1) < 0., -1., 1.)[:, None]
    scene = make_scene(xyz, solid)
    seen = scene.run((points+flat*.004).astype(np.float32), flat.astype(np.float32), query="OCCLUDED") == 0
    points, shade, flat, owner, weight, ends, along = (
        a[seen] for a in (points, shade, flat, owner, weight, ends, along))
    # Both sides of a joint repeat the same points, which a balanced tree
    # sorts very slowly.
    tree = cKDTree(points, balanced_tree=False, compact_nodes=False)
    near, other = tree.query(points, k=12, distance_upper_bound=REACH+SPACING*.5)
    rows = np.repeat(np.arange(len(points)), 12)
    near, other = near.ravel(), other.ravel()
    keep = np.isfinite(near)
    rows, other, near = rows[keep], other[keep], near[keep]
    keep = owner[rows] != owner[other]
    rows, other, near = rows[keep], other[keep], near[keep]
    order = np.lexsort((near, rows))
    rows, other = rows[order], other[order]
    rows, first = np.unique(rows, return_index=True)
    other = other[first]
    level = angle(flat[rows], flat[other]) < FLAT
    rows, other = rows[level], other[level]
    if not len(rows):
        return 0., []
    used, slot = np.unique(ends[np.concatenate((rows, other))], return_inverse=True)
    sky = accessibility(nodes, frames, xyz, normals, solid, 96, False)
    open_sky = uncover(sky, frames, xyz, normals, solid)[0][used][slot.reshape(-1, 2)]
    part = along[np.concatenate((rows, other))]
    value = open_sky[:, 0]+(open_sky[:, 1]-open_sky[:, 0])*part
    lit = np.zeros(len(points))
    lit[np.concatenate((rows, other))] = value
    bad = (angle(shade[rows], shade[other]) > STEP) | (np.abs(lit[rows]-lit[other]) > DIM)
    rows, other = rows[bad], other[bad]
    if not len(rows):
        return 0., []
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
