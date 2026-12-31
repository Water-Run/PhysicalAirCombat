# SPDX-License-Identifier: GPL-3.0-or-later
"""List contacts that appear only while the gear moves in flight.

tools/crossing.py writes one result for the stand (sweep), one for the
flight (transit) and one for the same flight with the wing held straight
(straight). The flight brings speed, attitude, intake position and wing bending
that the stand does not have. A pair absent on the stand is

  solid     when it also touches with a straight wing: the parts do meet,
  skin      when it needs the bent wing and the other side is wing skin. The skin
            bends in the shader and crossing.py keeps it straight, so the pair
            shows two reference states and no contact,
  bending   when it needs the bent wing and the other side is not wing skin.

`solid` and `bending` pairs need a picture and a repair. Known ones are listed
in data/traits/transit_contacts.json with their number of crossing points. The
list may only shrink.
"""
import argparse
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
MOTION = ROOT/"build/pictures/motion"
WING = {3, 4, 5, 6}
STATES = ("sweep", "transit", "straight")


def pairs(rows):
    """(moving part, its node, other node) to points and exposed points, all directions together."""
    out = {}
    for r in rows:
        key = r["joint"], r["part"], r["node"], r["other"]
        total, exposed, box = out.get(key, (0, 0, None))
        points = next(iter(r["points"].values()))
        out[key] = total+r["total"], exposed+r["exposed"], box or points
    return out


def classify(stand, flight, straight):
    found = []
    for key, (total, exposed, box) in flight.items():
        if key in stand:
            continue
        other = int(key[3].split()[0].split("/")[1])
        kind = "solid" if key in straight else "skin" if other in WING else "bending"
        found.append((kind, key, total, exposed, box))
    for key, (total, exposed, box) in straight.items():
        if key not in stand and key not in flight:
            found.append(("solid", key, total, exposed, box))
    return sorted(found, key=lambda f: (f[0] != "solid", f[0], f[1]))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("action", choices=("report", "check", "tighten"))
    parser.add_argument("models", nargs="+")
    parser.add_argument("--motion", type=Path, default=MOTION)
    parser.add_argument("--known", type=Path, default=ROOT/"data/traits/transit_contacts.json")
    args = parser.parse_args(argv)
    known = json.loads(args.known.read_text("utf8")) if args.known.exists() else {}
    first, faults = not args.known.exists(), []
    for model in args.models:
        files = [args.motion/f"{model}-{state}-crossings2.json" for state in STATES]
        absent = [f.name for f in files if not f.exists()]
        if absent:
            faults.append(f"{model}: missing {', '.join(absent)}")
            continue
        found = classify(*(pairs(json.loads(f.read_text("utf8"))) for f in files))
        old, new = known.get(model, {}), {}
        for kind, (joint, part, node, other), total, exposed, (lo, hi) in found:
            if args.action == "report" or kind != "skin":
                print(f"{model:14} {kind:8} {joint} p{part} n{node} / {other}  points {total} exposed {exposed}  "
                      + " ".join(f"{a:.2f}..{b:.2f}" for a, b in zip(lo, hi)))
            if kind == "skin":
                continue
            # Node numbers change with every export, names and parts do not.
            label = f"{joint} p{part} / {' '.join([other.split()[0].split('/')[1], *other.split()[1:]])}"
            new[label] = new.get(label, 0)+total
        for label, total in new.items():
            if total > old.get(label, 0) and not (first and args.action == "tighten"):
                faults.append(f"{model}: {label} touches at {total} points in flight, limit {old.get(label, 0)}")
        if args.action == "tighten":
            kept = {k: v if first else min(v, old[k]) for k, v in sorted(new.items()) if first or k in old}
            known.pop(model, None)
            if kept:
                known[model] = kept
    if args.action == "tighten":
        args.known.write_text(json.dumps(known, indent=2, sort_keys=True, ensure_ascii=False)+"\n", "utf8")
    if args.action != "report":
        for fault in faults:
            print(fault, file=sys.stderr)
        return bool(faults)
    return 0


if __name__ == "__main__":
    sys.exit(main())
