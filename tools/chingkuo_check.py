# SPDX-License-Identifier: GPL-3.0-or-later
"""Check a baked F-CK-1A against native actuator tracks and clean views."""
from __future__ import annotations

import json

import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

from check_external_stores import Surface, combine, meshes, overlaps
from crossing import scan, validate_samples
from model_guard import axle_check, gear_clearance, require
from shell_audit import MOTION, ancestor_names, build_posed_scene
from skin import BAKE, ROOT, gather

ID = "F-CK-1A"


def read_track(suffix, newest):
    path = MOTION / (ID + suffix + ".jsonl")
    require(path.stat().st_mtime_ns >= newest, f"re-record {path.name}")
    with path.open(encoding="utf8") as stream:
        return [json.loads(line) for line in stream]


def wells(nodes, sweep):
    # Do not mask contacts within a component. A lamp travels with its own
    # door, but it must clear the opposing wheel, shock and fixed liner.
    owners = {"gear swing", "wheel", "oleo", "hinged door", "bay lining"}
    groups, poses, surfaces = {}, {}, {}
    for i, node, pts, faces, world in meshes(ID):
        if node["part"] not in (13, 14, 15):
            continue
        while i >= 0 and nodes[i]["name"] not in owners:
            i = nodes[i]["parent"]
        if i < 0:
            continue
        key = (node["part"], nodes[i]["name"])
        groups.setdefault(key, (i, []))[1].append((pts, faces, world))
    for key, (i, rows) in groups.items():
        base = np.asarray(nodes[i]["absolute"], float).reshape(4, 3)
        p, f = combine(rows)
        local = np.ascontiguousarray((p - base[3]) @ np.linalg.inv(base[:3]), np.float32)
        surfaces[key] = Surface((local, f))
        if key[1] == "bay lining":
            poses[key] = np.broadcast_to(base, (len(sweep), 4, 3))
        else:
            poses[key] = np.asarray([row["matrices"][str(i)] for row in sweep], float).reshape(-1, 4, 3)
    for leg in (13, 14, 15):
        for moving in ("gear swing", "wheel", "oleo", "hinged door"):
            for fixed in ("bay lining", "hinged door"):
                if fixed == moving:
                    continue
                a, b = (leg, moving), (leg, fixed)
                for source, target in ((a, b), (b, a)):
                    xform = poses[source].copy()
                    xform[:, 3] -= poses[target][:, 3]
                    xform = xform @ np.linalg.inv(poses[target][:, :3])
                    body = surfaces[source]
                    hits, step = overlaps(body.pts, body.faces, xform, surfaces[target])
                    require(not hits, f"{source} crossed {target} at sample {step}, {hits} edges")
        center = poses[(leg, "wheel")][:, 3]
        extended = center[np.argmax([row["legs"][leg-13] for row in sweep])]
        require(center[0, 2] < extended[2] - .92, "wheel did not swing forward")
        if leg != 13:
            require(abs(center[0, 0]) < abs(extended[0]) - .06, "missing inboard tuck")
        print("Leg", leg-13, "stowed", center[0].round(3), "extended", extended.round(3), flush=True)


def clean_view(doc, frames, regular):
    nodes = doc["nodes"]
    bare = [row for row in regular if row["phase"] == "bare" and max(row["legs"]) < .001][-1]
    v, t, meta = build_posed_scene(doc, frames, bare["matrices"])
    scene = EmbreeScene()
    mesh = TriangleMesh(scene, v, t)
    require(mesh is not None, "empty ray scene")

    def cast(rays, axis):
        rays = np.ascontiguousarray(rays, np.float32)
        directions = np.tile(np.asarray(axis, np.float32), (len(rays), 1))
        ids = scene.run(rays, directions, query="INTERSECT")
        return [ancestor_names(nodes, meta[i][0]) if i >= 0 else [] for i in ids]

    for side in (-1., 1.):
        theta = np.arange(72) * np.pi / 36.
        probes = [[side * (.895 + .33 * r * np.cos(a) * np.cos(.583) - .23 * r * np.sin(a) * np.sin(.583)),
                   -.237 + .33 * r * np.cos(a) * np.sin(.583) + .23 * r * np.sin(a) * np.cos(.583), -2.295]
                  for r in np.linspace(.03, .82, 12) for a in theta]
        arrivals = cast(probes, [0, 0, 1])
        blocked = [path for path in arrivals if "intake duct" not in path]
        require(not blocked, f"obstruction in canted intake {side}: {len(blocked)} {blocked[:2]}")
        probes = [[side*.498 + r*np.cos(a), .065 + r*np.sin(a), 6.1]
                  for r in np.linspace(.013, .284, 12) for a in theta]
        blocked = [path for path in cast(probes, [0, 0, -1]) if "jet pipe" not in path]
        require(not blocked, f"obstruction in nozzle {side}: {len(blocked)} {blocked[:2]}")

    # The dry support ears remain in the scene file even when not installed.
    active = np.array([part < 24 for _, part, _, _ in meta])
    size = np.ptp(v[t[active]].reshape(-1, 3), axis=0)
    print("Bare envelope in metres", size, flush=True)
    require(abs(size[0]-9.46) < .035 and abs(size[2]-14.21) < .035, "bare airframe dimensions")


def check():
    meta = BAKE / (ID + ".json")
    binary = BAKE / (ID + ".bin")
    scene = ROOT / "native/generated" / (ID + ".scn")
    require(scene.stat().st_mtime_ns >= max(meta.stat().st_mtime_ns, binary.stat().st_mtime_ns), "stale scene")
    regular, sweep = [read_track(key, scene.stat().st_mtime_ns) for key in ("", "-sweep")]
    require(len(regular) > 200 and len(sweep) > 1000, "incomplete native motion")
    require(max(row["canopy"] for row in regular) > .95, "missing canopy cycle")
    doc = json.loads(meta.read_text("utf8"))
    nodes = doc["nodes"]
    legs = json.loads((ROOT / "data/gear/F-CK-1A.json").read_text("utf8"))["legs"]
    axle_check(ID, legs, nodes, regular + sweep)
    validate_samples(nodes, sweep, True)
    frames, xyz, _, _ = gather(doc, binary.read_bytes())
    clean_view(doc, frames, regular)
    joints = {"canopy hinge", "flap", "leading edge", "aileron", "front fan", "dorsal brake", "variable nozzle"}
    movers = validate_samples(nodes, regular)
    require({nodes[i]["name"] for i in movers} >= joints, "missing actuator")
    crossings = scan(nodes, frames, xyz, regular, movers, only=joints)
    require(not crossings, f"articulation crossing {crossings[:1]}")
    print("Hood, blades, control surfaces, nozzles and split brake cleared", len(regular), "samples.", flush=True)
    wells(nodes, sweep)
    gear_clearance(doc, frames, sweep)
    print("Wheel and carrier clearances verified over", len(sweep), "native samples.")


if __name__ == "__main__":
    check()
