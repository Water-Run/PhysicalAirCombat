# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure how far each oleo piston sits inside its cylinder, fully extended.

The rest pose of a baked aircraft hangs its legs with no load on them, which is
where a piston is furthest out. A leg fails when the top of the parts that
slide is below the lower lip of the cylinder: there is then an air gap in the
strut. Depth is measured along the strut, near its axis.

    python tools/strut_fit.py [AIRCRAFT ...]
"""
import json, sys
import numpy as np
import check_external_stores as stores

REACH = .16     # distance from the piston axis that still belongs to the strut
LEAST = .03     # smallest bearing overlap accepted, metres


def legs(model):
    nodes = json.loads((stores.BAKE / f"{model}.json").read_text())["nodes"]
    def owner(i, names):
        while i is not None and i >= 0:
            if nodes[i].get("name") in names: return i
            i = nodes[i].get("parent")
        return None
    slides, sleeves, origin = {}, {}, {}
    for i, node, points, _, matrix in stores.meshes(model):
        world = points @ matrix[:3] + matrix[3]
        held = owner(i, ("oleo", "gear swing", "wheel", "hinged door"))
        if held is None: continue
        name = nodes[held]["name"]
        if name == "oleo":
            slides.setdefault(held, []).append(world)
        elif name == "gear swing":
            sleeves.setdefault(held, []).append(world)
    for k, parts in slides.items():
        swing = owner(nodes[k].get("parent"), ("gear swing",))
        if swing is None or swing not in sleeves: yield k, None, None; continue
        yield k, np.concatenate(parts), np.concatenate(sleeves[swing])


def fit(slide, sleeve):
    """Overlap along the vertical strut near the piston top."""
    tip = slide[slide[:, 1].argmax()]
    near = sleeve[np.linalg.norm(sleeve[:, [0, 2]] - tip[[0, 2]], axis=1) < REACH]
    if not len(near): return None, tip
    return tip[1] - near[:, 1].min(), tip


def main():
    names = sys.argv[1:] or sorted(p.stem for p in stores.BAKE.glob("*.json")
                                   if (stores.BAKE / f"{p.stem}.carriers.jsonl").exists())
    bad = 0
    for model in names:
        for k, slide, sleeve in legs(model):
            depth, tip = (None, None) if slide is None else fit(slide, sleeve)
            ok = depth is not None and depth >= LEAST
            bad += not ok
            where = "" if tip is None else " at %.2f %.2f %.2f" % tuple(tip)
            text = "no cylinder found" if depth is None else f"{depth * 1000:7.0f} mm"
            print(f"{'ok  ' if ok else 'FAIL'} {model:14s} oleo {k:4d} {text}{where}")
    return bool(bad)


if __name__ == "__main__": sys.exit(main())
