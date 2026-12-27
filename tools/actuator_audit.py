# SPDX-License-Identifier: GPL-3.0-or-later
"""Identify every sampled joint and distinguish local motion from parent travel.

Use movement.gd output from the same bake. The result is a local inspection
worksheet, not evidence that a part matches a photograph.
"""
from pathlib import Path
import argparse
import csv
import json
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
MECHANICAL = {"hinged door", "gear swing", "inner leaf", "forward leaf",
              "rudder", "brake piston", "brake cylinder", "dorsal brake", "airbrake"}


def matrix(data):
    rows = np.asarray(data, dtype=float).reshape(4, 3)
    if not np.isfinite(rows).all():
        raise ValueError("non-finite transform")
    return np.vstack((rows.T, [0., 0., 0., 1.]))


def inspect(root, model):
    source = root / "local/bake" / (model+".json")
    log = root / "build/pictures/motion" / (model+".jsonl")
    scene = root / "native/generated" / (model+".scn")
    if log.stat().st_mtime_ns < max(p.stat().st_mtime_ns for p in (source, scene, source.with_suffix(".bin"))):
        raise ValueError(f"{model} stale motion scan")
    nodes = json.loads(source.read_text("utf8"))["nodes"]
    series = [json.loads(x) for x in log.read_text("utf8").splitlines()]
    if len(series) < 3 or not {"travel", "clean"}.issubset({s["phase"] for s in series}):
        raise ValueError(f"{model} needs both gear travel and clean poses")
    ids = set(series[0]["matrices"])
    if any(set(s["matrices"]) != ids for s in series):
        raise ValueError(f"{model} actuator set changed between samples")
    rest = [matrix(n["absolute"]) for n in nodes]
    keys = sorted(map(int, ids))
    # Resolve the closest sampled ancestor. A wheel on a turning fork may
    # travel metres without spinning, so world displacement is insufficient.
    world = {i: np.stack([matrix(s["matrices"][str(i)]) for s in series]) for i in keys}
    for i, node in enumerate(nodes):
        label = node["name"]
        if i not in world:
            if label in MECHANICAL:
                raise ValueError(f"{model} missing native joint {label} #{i}")
            continue
        parent = node["parent"]
        while parent >= 0 and parent not in world:
            parent = nodes[parent]["parent"]
        local = world[i]
        if parent >= 0:
            local = rest[parent] @ np.linalg.inv(world[parent]) @ local
        offset = np.linalg.norm(local[:, :3, 3]-local[0, :3, 3], axis=1)
        turns = local[:, :3, :3] @ np.linalg.inv(local[0, :3, :3])
        angle = np.degrees(np.arccos(np.clip((np.trace(turns, axis1=1, axis2=2)-1.)*.5, -1., 1.)))
        moving = offset.max() > .00005 or angle.max() > .02
        if label in MECHANICAL and not moving:
            raise ValueError(f"{model} no relative travel on {label} #{i}")
        peak = angle.argmax() if angle.max() > .02 else offset.argmax()
        yield [model, i, node["part"], label, parent, len(series),
               round(float(angle.max()), 3), round(float(offset.max())*1000, 3),
               series[peak]["frame"], series[peak]["phase"],
               "measured" if moving else "check control or shader", "unverified"]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--root", type=Path, default=ROOT)
    cli.add_argument("models", nargs="+")
    args = cli.parse_args()
    column = ["model", "node", "part", "joint", "moving_parent", "samples", "max_angle_deg",
              "max_translation_mm", "inspect_frame", "phase", "motion", "photo_check"]
    rows = []
    for model in args.models:
        parts = list(inspect(args.root, model))
        print(model, len(parts), "nodes,", sum(row[-2] == "measured" for row in parts), "with relative travel")
        rows.extend(parts)
    path = args.root / "build/pictures/motion/joints.csv"
    with path.open("w", newline="", encoding="utf-8-sig") as stream:
        table = csv.writer(stream)
        table.writerow(column)
        table.writerows(rows)


if __name__ == "__main__":
    main()
