# SPDX-License-Identifier: GPL-3.0-or-later
"""Where an installed case stands in a drawn frame, rib, lining or skin.

    python tools/unit_cuts.py KEY...            list every cut with its place
    python tools/unit_cuts.py --check KEY...    compare with data/validation/unit-cuts.json

unit_bays.py asks whether the room around a case is free of wells, cabins,
ducts, fuel and rotors. It does not know the frames the model draws. This one
takes the baked triangles: the edges of a case through any other part, and the
edges of any other part through the case. Rails and feet are meant to touch
the structure and are left out.

A registered cut names the case, the part it meets and the largest number of
crossings, with the reason it stays. The number may only go down.
"""
import argparse
import json
import sys

import numpy as np

from check_external_stores import BAKE, Surface, combine, meshes
from crew_guard import piercings
from skin import ROOT

LIMITS = ROOT/"data/validation/unit-cuts.json"


def cuts(key):
    """Crossings of every case, {(case, part): points}."""
    fitted = json.loads((ROOT/"data/installations.json").read_text("utf8"))[key]
    units = {r[0] for r in fitted if not r[0].startswith(("tank", "transfer"))}
    nodes = json.loads((BAKE/(key+".json")).read_text("utf8"))["nodes"]
    cases, rest, out = {}, [], {}
    for i, _, *shape in meshes(key):
        chain = []
        while i >= 0:
            chain.append(nodes[i]["name"])
            i = nodes[i]["parent"]
        own = [n for n in chain if n in units]
        if not own:
            rest.append((" < ".join(n for n in chain if n and n != key) or "unnamed", combine([shape])))
        elif "installation rails" not in chain:
            cases.setdefault(own[-1], []).append(shape)
    for unit, parts in sorted(cases.items()):
        body = Surface(combine(parts))
        for part, shape in rest:
            if np.any(shape[0].min(0) > body.high) or np.any(shape[0].max(0) < body.low):
                continue
            other = Surface(shape)
            at = np.concatenate([piercings(other, body.lines), piercings(body, other.lines)])
            if len(at):
                out.setdefault((unit, part), []).append(at)
    return {k: np.concatenate(v) for k, v in out.items()}


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("keys", nargs="+")
    p.add_argument("--check", action="store_true")
    args = p.parse_args()
    limits, bad = json.loads(LIMITS.read_text("utf8")) if LIMITS.exists() else {}, 0
    for key in args.keys:
        found = cuts(key)
        known = {(r["case"], r["part"]): r["most"] for r in limits.get(key, [])}
        for (unit, part), at in found.items():
            most = known.pop((unit, part), 0)
            if args.check and len(at) <= most:
                continue
            bad += 1
            print(f"{key} {unit} in {part}: {len(at)} crossings, {most} registered, "
                  f"{at.min(0).round(3).tolist()} to {at.max(0).round(3).tolist()}", flush=True)
        for unit, part in known:
            print(f"{key} {unit} in {part}: clear now, drop it from {LIMITS.name}")
            bad += 1
        if args.check and not bad:
            print(f"{key}: {len(found)} registered")
    sys.exit(int(args.check and bad > 0))


if __name__ == "__main__":
    main()
