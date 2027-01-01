# SPDX-License-Identifier: GPL-3.0-or-later
"""Closed-skin faults that neither crossing.py nor shell_audit.py can see.

crossing.py compares parts that move against each other, so two parts of one
rigid body are never paired. shell_audit.py looks along ten directions, so a
slot that opens only to an oblique view goes unseen. With the gear up and
every cover closed this measures, for each type:

  fitting  points where a fitting on a cover comes out through the same
           cover, counted as occupied cells of CELL;
  overlap  length in metres over which one painted skin surfaces through
           another at less than SHALLOW degrees, where a viewer sees a
           wedge with a ragged edge instead of a joint;
  bulge    length in metres over which an engine, a duct or the structure
           comes out through the painted skin;
  leak     largest area in square centimetres, over VIEWS directions, through
           which the wheels, the legs or the bay lining can be seen.

    python tools/skin_audit.py [TYPE ...] [--check | --record] [--list N]

Poses come from build/pictures/motion/<TYPE>-articulation.jsonl. The accepted
figures are in data/skin-limits.json. --check fails when a type exceeds its
own figure, --record only ever lowers one. A figure above zero is a known
fault or an opening of the real aircraft, not an approval.
"""
import argparse
import collections
import json
import math
from pathlib import Path
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from crossing import directions, make_scene, pierce
from shell_audit import DOOR_LABELS, ancestor_names, classify_node
from skin import BAKE, ROOT, gather

MOTION = ROOT / "build/pictures/motion"
LIMITS = ROOT / "data/skin-limits.json"
CELL, SHALLOW, VIEWS, STEP = .02, 20., 96, .01
SEAM = 2e-5  # m, corners closer than this are one corner
SLACK = {"fitting": 0, "overlap": .06, "bulge": .06, "leak": 4.}


def closed_pose(key):
    path = MOTION / f"{key}-articulation.jsonl"
    with path.open(encoding="utf8") as lines:
        for line in lines:
            row = json.loads(line)
            if row.get("phase") == "clean" and max(row.get("legs", [1.])) < .01:
                return row["matrices"]
    raise SystemExit(f"{key}: no clean, gear-up pose in {path.name}")


class Closed:
    """Every triangle of one type with the covers shut."""

    def __init__(self, key):
        doc = json.loads((BAKE / f"{key}.json").read_text("utf8"))
        self.nodes = nodes = doc["nodes"]
        self.materials = doc["materials"]
        frames, xyz, _, _ = gather(doc, (BAKE / f"{key}.bin").read_bytes())
        self.xyz = xyz = np.asarray(xyz, np.float64).copy()
        pose = closed_pose(key)
        ids = {id(node): i for i, node in enumerate(nodes)}
        faces, owner = [], []
        self.kind, self.cover = {}, {}
        for node, _, index, offset in frames:
            i = ids[id(node)]
            face = np.asarray(index, np.int64).reshape(-1, 3) + offset
            up = i
            while up >= 0 and str(up) not in pose:
                up = nodes[up]["parent"]
            if up >= 0:
                rest = np.asarray(nodes[up]["absolute"], np.float64).reshape(4, 3)
                now = np.asarray(pose[str(up)], np.float64).reshape(4, 3)
                used = np.unique(face)
                xyz[used] = (xyz[used] - rest[3]) @ np.linalg.inv(rest[:3]) @ now[:3] + now[3]
            self.kind[i] = classify_node(nodes, doc["materials"], i)
            while up >= 0 and nodes[up]["name"].lower() not in DOOR_LABELS:
                up = nodes[up]["parent"]
            self.cover[i] = up if self.kind[i] == "door" else -1
            faces.append(face)
            owner.append(np.full(len(face), i))
        self.faces, self.owner = np.concatenate(faces), np.concatenate(owner)
        a, b, c = (xyz[self.faces[:, k]] for k in range(3))
        n = np.cross(b - a, c - a)
        size = np.linalg.norm(n, axis=1)
        keep = size > 1.e-12
        self.faces, self.owner = self.faces[keep], self.owner[keep]
        self.normal = n[keep] / size[keep, None]
        self.scene = make_scene(xyz, self.faces)
        self.sphere = directions(VIEWS)

    def pick(self, nodes):
        return np.flatnonzero(np.isin(self.owner, list(nodes)))

    def crossings(self, faces):
        """Points where an edge of one mesh passes through another mesh among faces."""
        tri, own = self.faces[faces], self.owner[faces]
        scene = make_scene(self.xyz, tri)
        edges = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]])
        source = np.tile(np.arange(len(tri)), 3)
        # Every triangle walks its own edges. A shared edge would otherwise take
        # the angle of just one of its faces, and hide a shallow crossing.
        start, stop = self.xyz[edges[:, 0]], self.xyz[edges[:, 1]]
        points, left, right = [], [], []
        # An edge can meet its own mesh first, so walk on through each wall.
        for _ in range(8):
            index, at, hit = pierce(scene, start, stop - start)
            if not len(index):
                break
            other = own[hit] != own[source[index]]
            points.append(at[other]); left.append(faces[source[index]][other]); right.append(faces[hit][other])
            start, stop, source = at.astype(np.float64), stop[index], source[index]
            far = np.linalg.norm(stop - start, axis=1) > .004
            start, stop, source = start[far], stop[far], source[far]
            if not len(start):
                break
        if not points:
            return np.empty((0, 3)), np.empty(0, int), np.empty(0, int)
        return np.concatenate(points), np.concatenate(left), np.concatenate(right)

    def sewn(self, points, left, right):
        """Contacts where two meshes only meet along a seam they share.

        Two sheets sewn vertex to vertex touch at every seam edge, and rounding
        decides which of those touches a ray finds. They count as sewn when the
        point lies on a shared corner, or on a shared edge with the two faces
        on either side of it. A face folded back over the other still counts."""
        out = np.zeros(len(points), bool)
        if not len(points):
            return out
        a, b = self.xyz[self.faces[left]], self.xyz[self.faces[right]]
        same = np.linalg.norm(a[:, :, None] - b[:, None], axis=3) < SEAM
        near = np.linalg.norm(a - points[:, None], axis=2) < 10. * SEAM
        out |= (same.any(2) & near).any(1)
        # A ray that grazes a face can also report it from a millimetre beside it.
        beside = np.zeros(len(points))
        for k in range(3):
            side = np.cross(b[:, (k + 1) % 3] - b[:, k], self.normal[right])
            side /= np.maximum(1e-12, np.linalg.norm(side, axis=1))[:, None]
            turn = np.sign(((b[:, (k + 2) % 3] - b[:, k]) * side).sum(1))
            beside = np.maximum(beside, -turn * ((points - b[:, k]) * side).sum(1))
        out |= same.any((1, 2)) & (beside > 10. * SEAM)
        for i in np.flatnonzero((same.sum((1, 2)) == 2) & ~out):
            m, n = np.nonzero(same[i])
            p, along = a[i][m[0]], a[i][m[1]] - a[i][m[0]]
            along /= max(1e-12, np.linalg.norm(along))
            def off(v):
                return (v - p) - ((v - p) @ along) * along
            if np.linalg.norm(off(points[i])) < 10. * SEAM:
                out[i] = off(a[i][3 - m.sum()]) @ off(b[i][3 - n.sum()]) < 0.
        return out

    def exposed(self, points):
        """Whether at least three directions of the sphere leave the airframe."""
        count = np.zeros(len(points), int)
        for ray in self.sphere:
            rays = np.tile(ray, (len(points), 1))
            far = self.scene.run(np.ascontiguousarray(points + rays * .003, np.float32),
                                 np.ascontiguousarray(rays, np.float32), query="INTERSECT")
            count += far < 0
        return count >= 3

    def tally(self, points, left, right):
        """Occupied cells of each pair of meshes, largest first."""
        cells = collections.defaultdict(set)
        for p, a, b in zip(np.floor(points / CELL).astype(int), self.owner[left], self.owner[right]):
            cells[min(a, b), max(a, b)].add(tuple(p))
        return sorted(((len(c), pair, np.mean(list(c), axis=0) * CELL + CELL / 2, np.ptp(list(c), axis=0) * CELL + CELL)
                       for pair, c in cells.items()), key=lambda row: -row[0])

    def fittings(self):
        groups = collections.defaultdict(list)
        for node, cover in self.cover.items():
            if cover >= 0:
                groups[cover].append(node)
        out = []
        for members in groups.values():
            faces = self.pick(members)
            if len(set(self.owner[faces])) < 2:
                continue
            p, a, b = self.crossings(faces)
            # A cover and its own rim are two meshes of one group and share an edge.
            parent = np.array([node["parent"] for node in self.nodes])
            apart = parent[self.owner[a]] != parent[self.owner[b]] if len(p) else []
            p, a, b = p[apart], a[apart], b[apart]
            if len(p):
                seen = self.exposed(p)
                out += self.tally(p[seen], a[seen], b[seen])
        return sorted(out, key=lambda row: -row[0])

    def overlaps(self):
        faces = self.pick([i for i, kind in self.kind.items() if kind == "skin"])
        p, a, b = self.crossings(faces)
        apart = ~self.sewn(p, a, b)
        p, a, b = p[apart], a[apart], b[apart]
        if not len(p):
            return []
        flat = np.abs((self.normal[a] * self.normal[b]).sum(1)) > math.cos(math.radians(SHALLOW))
        p, a, b = p[flat], a[flat], b[flat]
        seen = self.exposed(p)
        return self.tally(p[seen], a[seen], b[seen])

    def bulges(self):
        """Engine, duct and structure parts that come out through the skin."""
        def inner(i, kind):
            if kind == "propulsion":
                return True
            return kind == "interior" and not any(
                word in name.lower() for name in ancestor_names(self.nodes, i) for word in ("gear bay", "wheel well"))
        inside = {i for i, kind in self.kind.items() if inner(i, kind)}
        skin = {i for i, kind in self.kind.items() if kind == "skin"}
        p, a, b = self.crossings(self.pick(inside | skin))
        apart = ~self.sewn(p, a, b)
        p, a, b = p[apart], a[apart], b[apart]
        if not len(p):
            return []
        mixed = np.isin(self.owner[a], list(inside)) != np.isin(self.owner[b], list(inside))
        p, a, b = p[mixed], a[mixed], b[mixed]
        seen = self.exposed(p)
        return self.tally(p[seen], a[seen], b[seen])

    def leaks(self):
        """Per leg: the worst view through a gap onto running gear or bay lining."""
        bay = {i for i, kind in self.kind.items() if kind == "gear_moving" or kind == "interior" and any(
            "gear bay" in name.lower() or "wheel well" in name.lower() for name in ancestor_names(self.nodes, i))}
        inside = np.isin(self.owner, list(bay))
        legs = collections.defaultdict(list)
        for i in bay:
            legs[self.nodes[i]["part"]].append(i)
        reach = np.linalg.norm(np.ptp(self.xyz, axis=0)) + 1.
        out = []
        for part, members in legs.items():
            used = self.xyz[np.unique(self.faces[self.pick(members)])]
            if not len(used):
                continue
            worst = (0., None, None, None)
            for ray in self.sphere:
                side = np.cross(ray, [0., 1., 0.] if abs(ray[1]) < .9 else [0., 0., 1.])
                side /= np.linalg.norm(side)
                top = np.cross(side, ray)
                u, v = used @ side, used @ top
                U, V = np.meshgrid(np.arange(u.min(), u.max(), STEP), np.arange(v.min(), v.max(), STEP))
                eye = U.reshape(-1, 1) * side + V.reshape(-1, 1) * top
                eye += (used @ ray).min() * ray - reach * ray
                hit = self.scene.run(np.ascontiguousarray(eye, np.float32),
                                     np.ascontiguousarray(np.tile(ray, (len(eye), 1)), np.float32), query="INTERSECT")
                hit = hit[hit >= 0]
                hit = hit[inside[hit]]
                area = len(hit) * STEP * STEP * 1.e4
                if area > worst[0]:
                    node = collections.Counter(self.owner[hit]).most_common(1)[0][0]
                    worst = (area, node, ray, self.xyz[self.faces[hit]].mean((0, 1)))
            if worst[0] > 0:
                out.append(worst)
        return sorted(out, key=lambda row: -row[0])

    def name(self, node):
        names = [n for n in ancestor_names(self.nodes, node) if n]
        paint = self.materials[self.nodes[node]["mat"]].get("label") if "mat" in self.nodes[node] else ""
        return " < ".join(names[:3]) + f" #{node}" + (f" ({paint})" if paint else "")


def survey(key, listing):
    shut = Closed(key)
    fitting, overlap, bulge, leak = shut.fittings(), shut.overlaps(), shut.bulges(), shut.leaks()
    result = {"fitting": sum(n for n, *_ in fitting),
              "overlap": round(sum(n for n, *_ in overlap) * CELL, 2),
              "bulge": round(sum(n for n, *_ in bulge) * CELL, 2),
              "leak": round(max((row[0] for row in leak), default=0.), 1)}
    print(key, *(f"{name} {value}" for name, value in result.items()), flush=True)
    for title, rows in (("fitting", fitting), ("overlap", overlap), ("bulge", bulge)):
        for n, (a, b), at, size in rows[:listing]:
            print(f"  {title} {n:4d} {np.round(at, 2).tolist()} over {np.round(size, 2).tolist()}  {shut.name(a)}  |  {shut.name(b)}")
    for area, node, ray, at in leak[:listing]:
        print(f"  leak {area:7.1f} {np.round(at, 2).tolist()} looking {np.round(ray, 2).tolist()}  {shut.name(node)}")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("types", nargs="*")
    parser.add_argument("--list", type=int, default=0, help="largest entries to print for each figure")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--record", action="store_true")
    args = parser.parse_args()
    keys = args.types or sorted(p.name[:-len("-articulation.jsonl")] for p in MOTION.glob("*-articulation.jsonl"))
    if not keys:
        raise SystemExit("no articulation poses, run native/tests/gear_sweep.gd first")
    limits = json.loads(LIMITS.read_text("utf8")) if LIMITS.exists() else {}
    faults = 0
    for key in keys:
        found = survey(key, args.list)
        known = limits.get(key)
        if args.record:
            limits[key] = {k: min(v, known.get(k, v)) if known else v for k, v in found.items()}
        elif args.check:
            for k, v in found.items():
                if known is None or k not in known or v > known[k] + SLACK[k]:
                    faults += 1
                    print(f"  FAULT {key} {k} {v}, limit {known.get(k, 'missing') if known else 'missing'}")
    if args.record:
        LIMITS.write_text(json.dumps(dict(sorted(limits.items())), indent=1) + "\n", encoding="utf8")
    if args.check:
        print(f"{faults} faults")
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main())
