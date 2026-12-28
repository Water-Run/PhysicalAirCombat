# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the F-20 cheek/wing join after the headless gear_sweep --articulation run.

Use the actual painted lofts and the native matrices. A closed door should
hide its wheel, but the same geometry must expose it when lowered.
"""
from pathlib import Path
import json
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh

from crossing import sample_rows
from shell_audit import ancestor_names, build_posed_scene
from skin import gather, ROOT


def scene(vertices, faces):
    result = EmbreeScene()
    TriangleMesh(result, vertices, np.ascontiguousarray(faces, np.int32))
    return result


def rays(model, origin, direction, query="INTERSECT"):
    return model.run(np.ascontiguousarray(origin, np.float32),
                     np.ascontiguousarray(np.broadcast_to(direction, origin.shape), np.float32),
                     query=query)


def view(model, point, direction):
    """4 mm orthographic samples around one wheel, looking in from its own side."""
    look = np.asarray(direction) / np.linalg.norm(direction)
    horizontal = np.cross(look, [0., 0., 1.])
    horizontal /= np.linalg.norm(horizontal)
    vertical = np.cross(look, horizontal)
    x, y = np.meshgrid(np.arange(-.46, .46, .004), np.arange(-.72, .72, .004))
    start = point - 6.*look + np.outer(x, horizontal) + np.outer(y, vertical)
    return rays(model, start, look)


def check(root=ROOT):
    raw = Path(root) / "local/bake/F-20"
    poses = Path(root) / "build/pictures/motion/F-20-articulation.jsonl"
    scene_file = Path(root) / "native/generated/F-20.scn"
    if not poses.stat().st_mtime_ns >= scene_file.stat().st_mtime_ns >= max(
            raw.with_suffix(ext).stat().st_mtime_ns for ext in (".json", ".bin")):
        raise ValueError("Rebuild F-20 and rerun the headless articulation sweep")
    doc = json.loads(raw.with_suffix(".json").read_text("utf8"))
    frames, *_ = gather(doc, raw.with_suffix(".bin").read_bytes())
    with poses.open(encoding="utf8") as stream:
        samples = sample_rows(stream)
    closed = next(s for s in samples if s["phase"] == "clean" and max(s["legs"]) < .001)
    opened = next(s for s in samples if s["phase"] == "extend" and min(s["legs"]) > .999)
    nodes = doc["nodes"]
    wheels = {j for j, n in enumerate(nodes) if "mesh" in n and "wheel" in ancestor_names(nodes, j)}
    errors = []
    for lowered, sample in ((False, closed), (True, opened)):
        xyz, tri, metadata = build_posed_scene(doc, frames, sample["matrices"])
        model = scene(xyz, tri)
        mesh = np.array([m[0] for m in metadata])
        part = np.array([n["part"] for n in nodes])[mesh]
        moving = np.array([m[2] == "gear_moving" for m in metadata])
        for side, wing, leg in ((-1, 3, 14), (1, 4, 15)):
            if lowered:
                hits = view(model, [side*1.855, -1.31, .628], [-side, 0., 0.])
                exposed = np.count_nonzero((hits >= 0) & (part[hits] == leg) & np.isin(mesh[hits], list(wheels)))
                print(f"Leg {leg}, down: {exposed} tyre/hub samples")
                if not exposed:
                    errors.append(f"leg {leg}: wheel absent when deployed")
                continue
            # A plate behind a hole could hide the wheel from outside.
            # Require the intake cheek itself to meet the upper root skin.
            painted = np.array(["mesh" in n and doc["materials"][n["mat"]]["label"] == "airframe finish"
                                for n in nodes])
            outer = painted[mesh]
            deck = scene(xyz, tri[(part == wing) & outer])
            cheek = scene(xyz, tri[(part == 0) & outer])
            z = np.linspace(.095, 1.158, 256)
            base = np.column_stack((np.full_like(z, side*.870), np.ones_like(z), z))
            y = 1. - rays(deck, base, [0., -1., 0.], "DISTANCE")
            if not np.all(np.abs(y) < .45):
                raise ValueError(f"missing wing roof at leg {leg}")
            base[:, 0], base[:, 1] = side*1.2, y - .002
            travel = rays(cheek, base, [-side, 0., 0.], "DISTANCE")
            gap = np.count_nonzero(travel > 1.2 - .870)
            if gap:
                errors.append(f"leg {leg}: {gap} incomplete duct/wing stations")
            leaks = 0
            directions = [[-side, slope, yaw] for slope in (-.45, -.27, -.12, 0., .22, .4, .7)
                          for yaw in (-.6, -.3, 0., .3, .6)]
            directions.append([0., 1., 0.])
            for direction in directions:
                hits = view(model, [side*.95, -.31, .63], direction)
                leaks += np.count_nonzero((hits >= 0) & moving[hits])
            print(f"Leg {leg}, up: {gap}/{len(z)} open stations, {leaks} exposed samples in {len(directions)} views")
            if leaks:
                errors.append(f"leg {leg}: visible retracted gear")
    if errors:
        raise AssertionError(", ".join(errors))


if __name__ == "__main__":
    check()
