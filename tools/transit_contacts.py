# SPDX-License-Identifier: GPL-3.0-or-later
"""List contacts that appear only while the gear moves in flight.

tools/crossing.py writes one result for the stand (sweep), one for the flight
(transit) and one for the same flight with the wing held straight (straight).
The flight brings speed, attitude, intake position, control movement and wing
bending that the stand does not have. A pair absent on the stand is

  solid     when it also touches with a straight wing: the parts do meet,
  bending   when it needs the bent wing,
  seat      when nothing moves: with a straight wing the part keeps one pose
            and the touch is its mounting,
  skin      when it needs the bent wing and the other side is fixed wing skin.
            The skin bends in the shader and crossing.py keeps it straight, so
            the pair shows two reference states and no contact,
  surface   when a control surface touches its own wing, tail or actuator. The
            stand holds the controls still. tools/clearance.py covers these.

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
CONTROLS = {"aileron", "flap", "flap actuator", "leading edge", "stabilator", "tail carrier", "rudder", "airbrake",
            "dorsal brake", "roll spoiler", "brake cylinder", "brake piston", "tip"}
# Neither kind is a contact between parts that move against each other.
QUIET = {"seat", "skin"}
STATES = ("sweep", "transit", "straight")


def pairs(rows):
    """(moving part, its part number, node, other node) to points, exposed points, bounds,
    whether both move, and the number of poses of the moving part."""
    out = {}
    for r in rows:
        key = r["joint"], r["part"], r["node"], r["other"]
        total, exposed, box, mutual, poses = out.get(key, (0, 0, None, False, 0))
        points = next(iter(r["points"].values()))
        out[key] = (total+r["total"], exposed+r["exposed"], box or points,
                    mutual or r["kind"] == "mutual", max(poses, r["poses"]))
    return out


def cause(key, mutual, straight):
    joint, part, _, other = key
    other = int(other.split()[0].split("/")[1])
    if part in WING and other in WING or joint in CONTROLS and not mutual:
        return "surface"
    if not mutual and key in straight and straight[key][4] == 1:
        return "seat"
    if not mutual and key not in straight and other in WING:
        return "skin"
    return "solid" if key in straight else "bending"


def classify(stand, flight, straight):
    found = []
    for key in flight.keys() | straight.keys():
        if key in stand:
            continue
        total, exposed, box, mutual, _ = flight.get(key) or straight[key]
        found.append((cause(key, mutual, straight), key, total, exposed, box))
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
            if kind == "surface":
                continue
            if args.action == "report" or kind not in QUIET:
                print(f"{model:14} {kind:8} {joint} p{part} n{node} / {other}  points {total} exposed {exposed}  "
                      + " ".join(f"{a:.2f}..{b:.2f}" for a, b in zip(lo, hi)))
            if kind in QUIET:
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
