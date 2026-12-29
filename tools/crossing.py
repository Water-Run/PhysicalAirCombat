# SPDX-License-Identifier: GPL-3.0-or-later
"""Bidirectional mesh-crossing check for moving parts.

Reads local/bake/<KEY>.json/.bin through tools/skin.py and the posed samples in
build/pictures/motion/<KEY>-<SUFFIX>.jsonl. Writes
build/pictures/motion/<KEY>-<SUFFIX>-crossings2.json with one record per
(kind, mover, other node): forward (mover edges through static triangles),
reverse (static edges through the posed mover triangles) and mutual (mover
edges through another mover's triangles, in both directions). Every crossing
point is exposed when one of RAYS directions leaves the airframe posed at that
sample. Posing is rigid, so each mover keeps one scene in its own rest frame
and the rays are moved into that frame instead. The first occurrence of each
distinct pose (pose pair for mutual contacts) is tested. This is a discrete
first-hit survey. It does not cover enclosure, shader deformation or motion
between samples. Contacts at a joint still require an assembly review.
"""
from functools import cached_property
from itertools import combinations
from pathlib import Path
from time import perf_counter
import argparse
import collections
import hashlib
import json
import math
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from skin import BAKE, ROOT, gather

MOTION = ROOT / "build/pictures/motion"
EDGE, NEAR, MARGIN, OFFSET, MISS = .005, .0015, .05, .002, 1.e30
RAYS, CHUNK, LIMIT = 96, 8, 190


def spans(values, step):
    values = sorted(values); out = []; start = prev = values[0]
    for v in values[1:]:
        if v - prev <= step * 1.5:
            prev = v; continue
        out.append((start, prev)); start = prev = v
    out.append((start, prev))
    return ",".join("%.3f" % a if a == b else "%.3f-%.3f" % (a, b) for a, b in out)


def directions(count):
    """Fibonacci lattice: unit vectors spread over the sphere."""
    i = np.arange(count) + .5
    polar = np.arccos(1. - 2. * i / count)
    azimuth = np.pi * (1. + 5. ** .5) * i
    return np.stack([np.cos(azimuth) * np.sin(polar), np.sin(azimuth) * np.sin(polar), np.cos(polar)], axis=1)


DIRECTIONS = directions(RAYS)


def overlaps(low, high, lo, hi):
    """Conservative broad phase. Embree does the exact segment/face test."""
    return ((low <= hi) & (high >= lo)).all(axis=1)


def make_scene(vertices, triangles):
    scene = EmbreeScene()
    mesh = TriangleMesh(scene, np.ascontiguousarray(vertices, np.float32), np.ascontiguousarray(triangles, np.int32))
    assert mesh is not None
    return scene


def pierce(scene, origins, rays):
    """Rays that cross a triangle of scene: (ray indices, points, primitive ids)."""
    rays = np.ascontiguousarray(rays, np.float32)
    if not len(rays):
        return np.empty(0, int), rays, np.empty(0, np.int32)
    lengths = np.linalg.norm(rays, axis=1)
    # Start beyond the endpoint tolerance. Discarding an initial near hit
    # after casting would hide a second wall further along the same edge.
    rays = rays / lengths[:, None]
    origins = np.ascontiguousarray(origins, np.float32) + NEAR * rays
    dist = scene.run(origins, rays, query="DISTANCE")
    index = np.flatnonzero((dist > 0.) & (dist < lengths - 2*NEAR))
    if not len(index):
        return index, origins[index], np.empty(0, np.int32)
    ids = scene.run(origins[index], rays[index], query="INTERSECT")
    index, ids = index[ids >= 0], ids[ids >= 0]
    return index, origins[index] + rays[index] * dist[index, None], ids


def probe(scene, mat, p, ray):
    """World rays p + t*ray against a mesh posed by mat, tested in its rest frame."""
    inverse = np.linalg.inv(mat[:3])
    index, points, ids = pierce(scene, (p - mat[3]) @ inverse, ray @ inverse)
    return index, points @ mat[:3] + mat[3], ids


def related(nodes, a, b):
    """True when one node is the other or one of its ancestors."""
    for start, goal in ((a, b), (b, a)):
        which = start
        while which >= 0:
            if which == goal:
                return True
            which = nodes[which]["parent"]
    return False


class Mover:
    """Mesh nodes rigid with one actuator node, kept in that node's rest frame."""

    def __init__(self, which, nodes, xyz, crossing, shade):
        self.id, self.node = which, nodes[which]
        self.base = np.asarray(self.node["absolute"], np.float64).reshape(4, 3)
        self.owners = np.concatenate([np.full(len(t), owner) for owner, t in crossing])
        self.vertices, self.triangles = self.local(xyz, np.concatenate([t for _, t in crossing]))
        self.shade = None if sum(map(len, shade)) == len(self.triangles) else self.local(xyz, np.concatenate(shade))
        edges = np.concatenate([self.triangles[:, [0, 1]], self.triangles[:, [1, 2]], self.triangles[:, [2, 0]]])
        edges, first = np.unique(np.sort(edges, axis=1), axis=0, return_index=True)
        lines = self.vertices[edges]
        keep = np.linalg.norm(lines[:, 0] - lines[:, 1], axis=1) > EDGE
        self.lines = lines[keep]
        self.line_owners = self.owners[first[keep] % len(self.triangles)]
        lo, hi = self.vertices.min(0), self.vertices.max(0)
        self.corners = np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])])
        self.poses, self.unique, self.bounds = [], {}, {}
        self.lo, self.hi = np.full(3, np.inf), np.full(3, -np.inf)

    def local(self, xyz, triangles):
        used, inverse = np.unique(triangles, return_inverse=True)
        return (xyz[used] - self.base[3]) @ np.linalg.inv(self.base[:3]), inverse.reshape(-1, 3)

    def box(self, mat):
        """World box of the posed mesh, grown by MARGIN."""
        pts = self.corners @ mat[:3] + mat[3]
        return pts.min(0) - MARGIN, pts.max(0) + MARGIN

    def track(self, samples):
        """Keep the time series for pairing even when an actuator pauses."""
        known = {}
        for index, sample in enumerate(samples):
            matrix = tuple(sample["matrices"][str(self.id)])
            if matrix not in known:
                mat = np.asarray(matrix, np.float64).reshape(4, 3)
                if abs(np.linalg.det(mat[:3])) < 1.e-10:
                    raise ValueError(f"singular transform for {self.id} at sample {index}")
                known[matrix] = (index, mat)
                self.unique[index] = mat
                lo, hi = self.bounds[index] = self.box(mat)
                self.lo, self.hi = np.minimum(self.lo, lo), np.maximum(self.hi, hi)
            self.poses.append(known[matrix])

    @cached_property
    def solid(self):
        return make_scene(self.vertices, self.triangles)


class MovingCover:
    """One posed scene per frame for all shadow rays, including distant doors.
    Reuse the topology across frames. No ray count or visibility culling
    depends on the number of actuators."""

    def __init__(self, parts):
        self.shapes, faces = [], []
        start = 0
        for part in parts:
            vertices, triangles = part.shade or (part.vertices, part.triangles)
            self.shapes.append((part, vertices, slice(start, start+len(vertices))))
            faces.append(triangles+start)
            start += len(vertices)
        self.vertices = np.empty((start, 3), np.float32)
        self.triangles = np.concatenate(faces).astype(np.int32) if faces else None

    def pose(self, index):
        for part, vertices, span in self.shapes:
            mat = part.poses[index][1]
            self.vertices[span] = vertices @ mat[:3] + mat[3]
        return make_scene(self.vertices, self.triangles)


class Group:
    """Crossings between one mover and one other node, batched per sample."""

    def __init__(self, poses):
        self.poses, self.points, self.samples, self.gear, self.open = poses, [], [], [], []
        self.sources = []


def expose(points, index, moving, cover):
    """Per point: does one of RAYS directions leave the airframe posed at sample index?"""
    unique, inverse = np.unique(np.round(points, 4), axis=0, return_inverse=True)
    posed = None
    alive, result = np.arange(len(unique)), np.zeros(len(unique), bool)
    for start in range(0, RAYS, CHUNK):
        rays = DIRECTIONS[start:start + CHUNK]
        origin = (unique[alive, None, :] + rays[None, :, :] * OFFSET).reshape(-1, 3)
        direction = np.tile(rays, (len(alive), 1))
        dist = cover.run(np.ascontiguousarray(origin, np.float32),
                         np.ascontiguousarray(direction, np.float32), query="DISTANCE")
        clear = np.flatnonzero(dist >= MISS)
        if len(clear) and moving.shapes:
            if posed is None:
                posed = moving.pose(index)
            hits = posed.run(np.ascontiguousarray(origin[clear], np.float32),
                              np.ascontiguousarray(direction[clear], np.float32), query="DISTANCE")
            clear = clear[hits >= MISS]
        free = np.zeros(len(alive), bool)
        free[clear // len(rays)] = True
        result[alive[free]] = True
        alive = alive[~free]
        if not len(alive):
            break
    return result[inverse.reshape(-1)]


def validate_samples(nodes, samples, sweep=False):
    if not samples or not samples[0].get("matrices"):
        raise ValueError("no sampled actuators")
    expected = set(samples[0]["matrices"])
    leg_count = len(samples[0].get("legs", []))
    if sweep and not 3 <= leg_count <= 7:
        raise ValueError("incomplete gear support channels")
    for name in expected:
        if not name.isdecimal() or str(int(name)) != name or int(name) >= len(nodes):
            raise ValueError(f"unknown actuator {name}")
    gear = {"gear swing", "oleo", "upright fork", "bogie hinge", "torque link", "wheel", "hinged door", "forward leaf", "inner leaf", "sliding door"}
    for i, node in enumerate(nodes):
        if (node["name"] in gear or node["props"].get("followsWing")) and str(i) not in expected:
            raise ValueError(f"missing actuator {i} {node['name']}")
    for i, row in enumerate(samples):
        if set(row["matrices"]) != expected:
            raise ValueError(f"actuator set changed at sample {i}")
        if not 0 <= row["gear"] <= 1:
            raise ValueError(f"bad gear travel at sample {i}")
        for name, matrix in row["matrices"].items():
            if len(matrix) != 12 or not all(map(math.isfinite, matrix)):
                raise ValueError(f"invalid matrix for actuator {name} at sample {i}")
        if sweep and (len(row.get("legs", [])) != leg_count or
                      not all(0 <= v <= 1 for v in row["legs"]) or
                      (i > 0 and row["frame"] != samples[i-1]["frame"] + 1) or
                      (i > 0 and "tick" in samples[0] and row["tick"] != samples[i-1]["tick"] + 1)):
            raise ValueError(f"incomplete gear sweep at sample {i}")
    if sweep:
        travel = np.array([[s["gear"], *s["legs"]] for s in samples])
        if travel[0].max() > .0005 or travel[-1].max() > .0005 or travel.min(1).max() < .9995:
            raise ValueError("incomplete retracted / extended / retracted sweep")
    return set(map(int, expected))


def sample_rows(stream):
    """Each articulation phase restarts with all transforms, then sparse deltas."""
    rows = []
    for line in stream:
        row = json.loads(line)
        if row.get("delta"):
            if not rows or rows[-1]["phase"] != row["phase"]:
                raise ValueError("missing key frame at start of phase")
            row["matrices"] = rows[-1]["matrices"] | row["matrices"]
        rows.append(row)
    return rows


def check(key, suffix, only, mutual, reverse, fail_exposed=False):
    mark = perf_counter()
    last = mark

    def progress(message, force=False):
        nonlocal last
        now = perf_counter()
        if force or now-last >= 10:
            print(f"{key} {suffix} [{now-mark:.1f}s] {message}", flush=True)
            last = now

    source, blob = BAKE / (key + ".json"), BAKE / (key + ".bin")
    path = MOTION / (key + "-" + suffix + ".jsonl")
    latest = max(source.stat().st_mtime_ns, blob.stat().st_mtime_ns)
    scene = ROOT / "native/generated" / (key + ".scn")
    if scene.exists():
        if scene.stat().st_mtime_ns < latest:
            raise ValueError(f"{key} stale native scene")
        latest = scene.stat().st_mtime_ns
    if path.stat().st_mtime_ns < latest:
        raise ValueError(f"{key} stale poses")
    doc = json.loads(source.read_text("utf8"))
    if doc["key"] != key:
        raise ValueError(f"{key} mismatched model")
    with path.open(encoding="utf8") as stream:
        samples = sample_rows(stream)
    nodes = doc["nodes"]
    movers = validate_samples(nodes, samples, suffix == "sweep")
    progress(f"{len(samples)} samples, {len(movers)} actuator tracks", True)
    gear_file = ROOT / "data/gear" / (key + ".json")
    if suffix == "articulation":
        from articulation import MECHANISMS, summarize_pairs
        from model_guard import articulation_check
        if only or fail_exposed or not mutual or not reverse:
            raise ValueError("articulation requires all mechanisms and both directions")
        if not scene.is_file():
            raise ValueError(f"{key}: missing compiled scene")
        legs = json.loads(gear_file.read_text("utf8"))["legs"]
        required = {i for i, n in enumerate(nodes) if n["name"] in MECHANISMS}
        if not required.issubset(movers):
            raise ValueError(f"{key}: missing mechanism tracks {sorted(required-movers)}")
        only = {nodes[i]["name"] for i in required}
        if not {"gear swing", "oleo", "wheel", "hinged door"}.issubset(only):
            raise ValueError(f"{key}: incomplete landing gear assembly")
        coverage = articulation_check(key, legs, nodes, samples)
    if suffix == "sweep" and gear_file.exists():
        from model_guard import axle_check
        if not any(s.get("phase") == "clean" and max(s["legs"]) < .01 for s in samples):
            raise ValueError("missing clean retracted sample")
        axle_check(key, json.loads(gear_file.read_text("utf8"))["legs"], nodes, samples)
    frames, xyz, _, _ = gather(doc, blob.read_bytes())
    progress(f"{len(frames)} meshes, {len(xyz)} vertices, grouping rigid parts", True)
    if suffix == "articulation":
        def collect(tally, parts, actuator):
            if required - parts.keys():
                raise ValueError(f"{key}: mechanisms without geometry {sorted(required-parts.keys())}")
            return summarize_pairs(nodes, samples, legs, tally, parts, actuator)

        report = scan(nodes, frames, xyz, samples, movers, only, mutual, reverse, progress, collect)
        report.update(model=key, frames=len(samples), coverage=coverage, test="discrete mesh edge/triangle",
                      edgeMinM=EDGE, endpointM=NEAR, coordinates="body metres, right/up/aft",
                      sha256={p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                              for p in (source, blob, scene, path, gear_file)})
        dest = MOTION / (key + "-articulation-check.json")
        dest.write_text(json.dumps(report, indent=2), encoding="utf8")
        progress(f"{len(samples)} frames, {report['counts']}, {dest.name}", True)
        for r in report["pairs"]:
            if r["status"] == "joint":
                continue
            a, b, w = r["a"], r["b"], r["witness"]
            print(f"  {r['status']}: {a['name']} #{a['node']} / {b['name']} #{b['node']} "
                  f"{w['phase']} frame {w['frame']} gear={w['gear']:.4f} point={w['pointM']}")
        return int(any(r["status"] != "joint" for r in report["pairs"]))
    out = scan(nodes, frames, xyz, samples, movers, only, mutual, reverse, progress)
    dest = MOTION / (key + "-" + suffix + "-crossings2.json")
    dest.write_text(json.dumps(out, indent=2), encoding="utf8")
    print(key, suffix, len(samples), "samples", len(out), "groups with crossings", "%.1f s" % (perf_counter() - mark))
    summarize(out)
    return int(fail_exposed and any(r["exposed"] for r in out))


def scan(nodes, frames, xyz, samples, movers, only=None, mutual=True, reverse=True,
         progress=lambda message, force=False: None, collect=None):
    """Pairwise contacts are available before visibility sampling. The
    mechanism gate also checks internal collisions in a closed wheel well."""

    index_of = {id(node): i for i, node in enumerate(nodes)}
    crossing, shade = collections.defaultdict(list), collections.defaultdict(list)
    actuator = {}
    still, still_shade = [], []
    for node, _, index, offset in frames:
        which = index_of[id(node)]
        while which >= 0 and which not in movers:
            which = nodes[which]["parent"]
        triangles = index + offset
        hardware = collect and node["part"] in {13, 14, 15, 35, 36, 37, 38}
        if which < 0:
            still_shade.append(triangles)
            if hardware or not node["props"].get("inside_part"):
                still.append((index_of[id(node)], triangles))
        else:
            actuator[index_of[id(node)]] = which
            shade[which].append(triangles)
            if hardware or not node["props"].get("inside_part"):
                crossing[which].append((index_of[id(node)], triangles))
    parts = [Mover(which, nodes, xyz, crossing[which], shade[which]) for which in sorted(movers) if crossing[which]]
    for part in parts:
        part.track(samples)
    chosen = [part for part in parts if not only or part.node["name"] in only]
    if not chosen or not still or (only and only - {p.node["name"] for p in chosen}):
        raise ValueError("missing fixed geometry or requested moving geometry")
    fixed = np.concatenate([t for _, t in still])
    still_ids = np.concatenate([np.full(len(t), owner) for owner, t in still])
    shell = make_scene(xyz, fixed)
    edges = np.concatenate([fixed[:, [0, 1]], fixed[:, [1, 2]], fixed[:, [2, 0]]])
    edges, first = np.unique(np.sort(edges, axis=1), axis=0, return_index=True)
    keep = np.linalg.norm(xyz[edges[:, 0]] - xyz[edges[:, 1]], axis=1) > EDGE
    # A reverse hit returns a primitive of the mover. Preserve the source
    # edge's static owner so the report identifies the actual other panel.
    edge_ids = still_ids[first[keep] % len(fixed)]
    edges = edges[keep]
    a, b = xyz[edges[:, 0]], xyz[edges[:, 1]]
    tally = {}

    def record(kind, part, index, points, owners, poses, sources):
        keys = []
        for owner in np.unique(owners):
            key = (kind, part.id, int(owner))
            group = tally.setdefault(key, Group(poses))
            mask = owners == owner
            group.points.append(points[mask]); group.samples.append(index)
            if collect:
                group.sources.append(sources[mask])
            group.gear.append(float(samples[index]["gear"])); group.open.append(None)
            keys.append(key)
        return keys

    progress(f"forward: {len(chosen)} of {len(parts)} movers, {len(fixed)} fixed faces", True)
    for number, part in enumerate(chosen, 1):
        delta = part.lines[:, 1] - part.lines[:, 0]
        for i, (index, mat) in enumerate(part.unique.items(), 1):
            progress(f"forward {number}/{len(chosen)} {part.node['name']} #{part.id}: pose {i}/{len(part.unique)}")
            p = part.lines[:, 0] @ mat[:3] + mat[3]
            hits, points, ids = pierce(shell, p, delta @ mat[:3])
            if len(points):
                record("forward", part, index, points, still_ids[ids], len(part.unique), part.line_owners[hits])
    if reverse:
        progress(f"reverse: {len(chosen)} movers, {len(edges)} fixed edges", True)
        low, high = np.minimum(a, b), np.maximum(a, b)
        for number, part in enumerate(chosen, 1):
            near = overlaps(low, high, part.lo, part.hi)
            if not near.any():
                continue
            p, q, owners = a[near], b[near], edge_ids[near]
            local_low, local_high = low[near], high[near]
            for i, (index, mat) in enumerate(part.unique.items(), 1):
                progress(f"reverse {number}/{len(chosen)} {part.node['name']} #{part.id}: pose {i}/{len(part.unique)}")
                keep = overlaps(local_low, local_high, *part.bounds[index])
                if not keep.any():
                    continue
                hits, points, ids = probe(part.solid, mat, p[keep], q[keep] - p[keep])
                if len(points):
                    record("reverse", part, index, points, owners[keep][hits], len(part.unique), part.owners[ids])
    if mutual:
        pairs = [(a, b) for a, b in combinations(parts, 2) if (a in chosen or b in chosen)
                 and (a.lo <= b.hi).all() and (b.lo <= a.hi).all()]
        progress(f"mutual: {len(pairs)} pairs with overlapping swept bounds", True)
        for number, (first, second) in enumerate(pairs, 1):
            seen, touched = set(), set()
            for index in range(len(samples)):
                if index % 64 == 0:
                    progress(f"mutual {number}/{len(pairs)} #{first.id} vs #{second.id}: sample {index+1}/{len(samples)}")
                (fa, ma), (fb, mb) = first.poses[index], second.poses[index]
                if (fa, fb) in seen:
                    continue
                seen.add((fa, fb))
                lo, hi = first.bounds[fa]
                lo2, hi2 = second.bounds[fb]
                if (lo > hi2).any() or (lo2 > hi).any():
                    continue
                for edge, emat, target, tmat, box in ((first, ma, second, mb, second.bounds[fb]),
                                                      (second, mb, first, ma, first.bounds[fa])):
                    p = edge.lines[:, 0] @ emat[:3] + emat[3]
                    q = edge.lines[:, 1] @ emat[:3] + emat[3]
                    keep = overlaps(np.minimum(p, q), np.maximum(p, q), *box)
                    if not keep.any():
                        continue
                    hits, points, ids = probe(target.solid, tmat, p[keep], (q - p)[keep])
                    if len(points):
                        touched.update(record("mutual", edge, index, points, target.owners[ids], 0,
                                              edge.line_owners[keep][hits]))
            for entry in touched:
                tally[entry].poses = len(seen)
    if collect:
        return collect(tally, {part.id: part for part in parts}, actuator)
    cover = make_scene(xyz, np.concatenate(still_shade))
    batches = collections.defaultdict(list)
    for group in tally.values():
        for slot, index in enumerate(group.samples):
            batches[index].append((group, slot))
    progress(f"visibility: {len(tally)} groups over {len(batches)} frames, {RAYS} rays per location", True)
    moving = MovingCover(parts)
    for number, (index, batch) in enumerate(batches.items(), 1):
        progress(f"visibility {number}/{len(batches)}: sample {index+1}")
        flags = expose(np.concatenate([g.points[s] for g, s in batch]), index, moving, cover)
        sizes = np.cumsum([len(g.points[s]) for g, s in batch])
        for (group, slot), flag in zip(batch, np.split(flags, sizes[:-1])):
            group.open[slot] = flag
    order = {"forward": 0, "reverse": 1, "mutual": 2}
    out = []
    for (kind, which, other), group in tally.items():
        points, opened = np.concatenate(group.points), np.concatenate(group.open)
        shown = points[opened]
        label = "%d/%d" % (other, nodes[other]["part"])
        worst = max(range(len(group.points)), key=lambda i: len(group.points[i]))
        bounds = lambda pts: [np.round(pts.min(0), 3).tolist(), np.round(pts.max(0), 3).tolist()]
        out.append(dict(kind=kind, joint=nodes[which]["name"], part=nodes[which]["part"], node=which,
                        other=(label + " " + nodes[other]["name"]).strip(), poses=group.poses, total=len(points),
                        linked=kind == "mutual" and related(nodes, which, actuator[other]),
                        first_frame=samples[min(group.samples)]["frame"],
                        worst_frame=samples[group.samples[worst]]["frame"],
                        exposed=int(opened.sum()), contacts={label: len(points)},
                        travel={label: spans(group.gear, .002)}, points={label: bounds(points)},
                        exposed_points={label: bounds(shown) if len(shown) else None}))
    out.sort(key=lambda r: (order[r["kind"]], r["part"], r["node"], r["other"]))
    return out


def summarize(out):
    for kind in ("forward", "reverse", "mutual"):
        rows = [r for r in out if r["kind"] == kind]
        print("  %-7s groups=%-4d total=%-8d exposed=%-8d" % (
            kind, len(rows), sum(r["total"] for r in rows), sum(r["exposed"] for r in rows)))
    ranked = sorted(out, key=lambda r: -r["total"])[:LIMIT]
    for r in ranked:
        label = next(iter(r["contacts"]))
        lo, hi = r["points"][label]
        print("%-7s %-13s p%-2d n%-4d %-24s poses=%-5d total=%-7d exposed=%-7d gear %-26s lo %7.2f %6.2f %6.2f  hi %7.2f %6.2f %6.2f" % (
            r["kind"], r["joint"], r["part"], r["node"], r["other"], r["poses"], r["total"], r["exposed"],
            r["travel"][label], lo[0], lo[1], lo[2], hi[0], hi[1], hi[2]))
    if len(out) > len(ranked):
        print(len(out) - len(ranked), "smaller groups omitted")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    cli.add_argument("key")
    cli.add_argument("suffix", nargs="?", default="sweep",
                     help="sample set; use articulation for the complete headless mechanism gate")
    cli.add_argument("--only", help="comma separated mover names, including contacts against other movers")
    cli.add_argument("--no-mutual", action="store_true")
    cli.add_argument("--no-reverse", action="store_true")
    cli.add_argument("--fail-exposed", action="store_true", help="also fail on any exposed candidate")
    args = cli.parse_args()
    for path in (BAKE / (args.key + ".json"), BAKE / (args.key + ".bin"),
                 MOTION / (args.key + "-" + args.suffix + ".jsonl")):
        if not path.is_file():
            print("missing input", path, file=sys.stderr)
            sys.exit(2)
    try:
        sys.exit(check(args.key, args.suffix, {v.strip() for v in args.only.split(",")} if args.only else None,
                       not args.no_mutual, not args.no_reverse, args.fail_exposed))
    except (KeyError, ValueError, np.linalg.LinAlgError) as error:
        cli.error(str(error))
