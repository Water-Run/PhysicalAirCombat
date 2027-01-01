#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare two versions of one flight on a machine that others use too.

Other work only ever adds time to a frame. Fly both versions in turn, several
rounds each, and keep the least time of every frame:

  godot --path native --disable-vsync -s res://tests/woodland_pass.gd -- 2 old foothill 75 --cost
  godot --path native --disable-vsync -s res://tests/woodland_pass.gd -- 2 new foothill 75 --cost
  python3 tools/frame_least.py build/pictures/woodland/old/foothill-cost.jsonl \\
                               build/pictures/woodland/new/foothill-cost.jsonl

Each run appends one row of GPU milliseconds. Delete the files to start again.
"""
import json
import sys
from statistics import median


def least(path):
    with open(path, encoding="utf-8") as file:
        rows = [json.loads(line) for line in file if line.strip()]
    if not rows or len({len(row) for row in rows}) != 1:
        raise SystemExit(f"{path}: rows of one length are needed")
    frames = [min(frame) for frame in zip(*rows)]
    rounds = " ".join(f"{median(row):.2f}" for row in rows)
    print(f"{path}: {len(rows)} rounds, medians {rounds}; "
          f"least per frame: median {median(frames):.2f}, "
          f"p95 {sorted(frames)[int(.95 * (len(frames) - 1))]:.2f} ms")
    return frames


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    old, new = (least(path) for path in sys.argv[1:])
    if len(old) != len(new):
        raise SystemExit("the two flights differ in length")
    print(f"difference, median over frames: {median(b - a for a, b in zip(old, new)):+.2f} ms")


if __name__ == "__main__":
    main()
