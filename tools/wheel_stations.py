# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare the wheel and wing stations the program uses with the published ones.

data/traits/gear.csv records the published wheelbase, wheel track and distance
from the nose to the main wheels of every type, data/traits/surfaces.csv the
distance from the nose to the leading edge at the wing tip, or they say that
none was found.
data/fleet.json holds what the simulation uses. Known differences are listed in
data/traits/wheel_stations.json. They may only shrink: `tighten` lowers a limit
or drops it, and never raises one. `report` prints every type.
"""
import argparse
import csv
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
# The published tables are rounded to a tenth of a foot or of a metre.
TOLERANCE = .06
ITEMS = ("wheelbase", "wheel_track", "nose_to_main", "nose_to_tip_leading")
TABLES = ("gear", "surfaces")


def used(spec):
    _, nose, main, half = spec["contact_m"]
    return {"wheelbase": main-nose, "wheel_track": 2*half, "nose_to_main": main-spec["nose_m"],
            "nose_to_tip_leading": spec["plan"]["ribs"][-1][1]-spec["nose_m"]}


def load(root):
    rows = []
    for name in TABLES:
        with (root/"data/traits"/(name+".csv")).open(encoding="utf8", newline="") as source:
            rows += csv.DictReader(source)
    return rows


def compare(fleet, rows):
    """(type, item, published or None, used) for every type, and what is absent."""
    table = {(r["aircraft"], r["item"]): r for r in rows if r["system"] in ("gear", "wing")}
    found, faults = [], []
    for name, spec in fleet.items():
        now = used(spec)
        for item in ITEMS:
            row = table.get((name, item))
            if row is None:
                faults.append(f"{name}: {item} has no row in data/traits, not even a missing one")
                continue
            found.append((name, item, float(row["value"]) if row["value"] else None, now[item]))
    return found, faults


def judge(found, limits):
    faults, gaps = [], {}
    for name, item, published, now in found:
        if published is None:
            continue
        gap = abs(now-published)
        if gap <= TOLERANCE:
            continue
        key = f"{name}/{item}"
        gaps[key] = gap
        if gap > limits.get(key, TOLERANCE)+5e-4:
            faults.append(f"{key}: published {published:.3f} m, used {now:.3f} m, "
                          f"limit {limits.get(key, TOLERANCE):.3f} m")
    return gaps, faults


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("action", choices=("check", "tighten", "report"))
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args(argv)
    fleet = json.loads((args.root/"data/fleet.json").read_text("utf8"))
    found, faults = compare(fleet, load(args.root))
    path = args.root/"data/traits/wheel_stations.json"
    limits = json.loads(path.read_text("utf8")) if path.exists() else {}
    gaps, over = judge(found, limits)
    if args.action == "report":
        for name, item, published, now in found:
            print(f"{name:14} {item:20} {now:8.3f} " +
                  ("missing" if published is None else f"{published:8.3f} {now-published:+.3f}"))
        return 0
    if args.action == "tighten":
        fresh = {k: round(min(v, limits.get(k, v)), 3) for k, v in sorted(gaps.items()) if k in limits or not path.exists()}
        path.write_text(json.dumps(fresh, indent=2)+"\n", encoding="utf8")
        gaps, over = judge(found, fresh)
    for fault in faults+over:
        print(fault, file=sys.stderr)
    known = sum(1 for _, _, published, _ in found if published is not None)
    print(f"stations: {known} published, {len(found)-known} not found, {len(gaps)} known differences")
    return 1 if faults+over else 0


if __name__ == "__main__":
    sys.exit(main())
