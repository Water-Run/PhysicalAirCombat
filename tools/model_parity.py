# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare the level of modelling of every type with one reference airframe.

    python tools/model_parity.py [ID...] [--against MiG-29A]

Every figure is counted from local/bake of the same build, by the same rule for
all types. It tells where a type has fewer parts. It does not tell whether a
shape is right: that needs photographs of the exact variant at the same angle.
"""
import argparse
import json
from collections import Counter

from skin import BAKE, gather

FIGURES = ("exterior", "gear", "wells", "internals", "moving", "cockpit", "gauges", "screens", "controls")
TITLES = dict(exterior="外皮三角形", gear="起落架三角形", wells="轮舱三角形", internals="内构三角形", moving="活动件种类",
              cockpit="座舱三角形", gauges="活动指针", screens="显示画面", controls="座舱活动件")
WELL = ("well", "bay", "lining", "liner")
LEG = ("gear swing", "oleo", "upright fork", "wheel", "hub", "bogie hinge", "torque link", "trunnion mount", "brake")
SCREENS = ("primary", "powerplant", "alerts", "alpha_g", "rpm_pair", "tape", "checks", "eagle_repeat", "combiner")
CONTROLS = ("switch ", "throttle lever", "stick pivot", "rudder pedal", "undercarriage lever", "trim hat", "flap selector",
            "pitch trim", "roll trim", "yaw trim")


def lineage(nodes, index):
    names = []
    while index >= 0:
        names.append(nodes[index])
        index = nodes[index]["parent"]
    return names


def load(key):
    path = BAKE/(key+".json")
    if not path.exists():
        return None, []
    meta = json.loads(path.read_text("utf8"))
    return meta, gather(meta, path.with_suffix(".bin").read_bytes())[0]


def count(key):
    out = Counter()
    meta, frames = load(key)
    if meta is None:
        raise SystemExit(f"{key} is not in {BAKE}, run tools/bake.mjs first")
    place = {id(node): i for i, node in enumerate(meta["nodes"])}
    for node, _, faces, _ in frames:
        chain = lineage(meta["nodes"], place[id(node)])
        names = [n["name"] for n in chain]
        if any(n["props"].get("internals") for n in chain):
            kind = "internals"
        elif any(word in name for name in names for word in WELL):
            kind = "wells"
        elif any(name in LEG for name in names):
            kind = "gear"
        elif node["props"].get("inside_part"):
            kind = "internals"
        else:
            kind = "exterior"
        out[kind] += len(faces)
    out["moving"] = len({n["name"] for n in meta["nodes"] if "axis" in n["props"] or "motion" in n["props"]} |
                        {n["name"] for n in meta["nodes"] if n["name"] in LEG})
    meta, frames = load(key+".pit")
    if meta is not None:
        out["cockpit"] = sum(len(faces) for _, _, faces, _ in frames)
        for node in meta["nodes"]:
            out["gauges"] += len(node["props"].get("pointers", ()))
            out["controls"] += node["name"].startswith(CONTROLS)
            if "mesh" in node:
                out["screens"] += meta["materials"][node["mat"]]["label"] in SCREENS
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("types", nargs="*")
    parser.add_argument("--against", default="MiG-29A")
    args = parser.parse_args()
    fleet = json.loads((BAKE.parents[1]/"data/fleet.json").read_text("utf8"))
    keys = args.types or [k for k in fleet if (BAKE/(k+".json")).exists() and k != args.against]
    base = count(args.against)
    print("| 机型 | " + " | ".join(TITLES[f] for f in FIGURES) + " |")
    print("| --- |" + " ---: |"*len(FIGURES))
    print(f"| {args.against} | " + " | ".join(f"{base[f]:,}" for f in FIGURES) + " |")
    for key in keys:
        found = count(key)
        cells = [f"{found[f]:,}（{100*found[f]/base[f]:.0f}%）" if base[f] else f"{found[f]:,}" for f in FIGURES]
        print(f"| {key} | " + " | ".join(cells) + " |", flush=True)


if __name__ == "__main__":
    main()
