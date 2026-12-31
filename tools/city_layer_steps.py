# SPDX-License-Identifier: GPL-3.0-or-later
"""Rank the jumps between scenery layers recorded by native/tests/layer_steps.gd.

python tools/city_layer_steps.py build/pictures/LABEL.jsonl [--limit 12]

Only the picture around the fixed point is kept, in tiles of 48 pixels. A step is the change of a tile between
two distances 0.4 % apart, less the median change of that tile over the nine
steps around it, which is the motion of the view. The layers whose census
changed at the same step are listed beside it. The return flight is compared
with the outward one at the same distance: a difference is hysteresis.
"""
import argparse
from collections import defaultdict
import json

import numpy as np

LUMA = np.array([.2126, .7152, .0722])
# Cells of the picture around the fixed point: there one step moves the ground
# by less than a pixel. A tile is three cells, or 48 pixels, wide and high.
WIDE, HIGH = 36, 12


def tiles(rows):
    v = np.array([r["tone"] for r in rows]).reshape(len(rows), HIGH, WIDE, 3)
    return v.reshape(len(rows), HIGH//3, 3, WIDE//3, 3, 3).mean((2, 4)).reshape(len(rows), -1, 3)


def load(path):
    runs = defaultdict(list)
    for line in open(path, encoding="utf8"):
        row = json.loads(line)
        runs[row["site"], row["hour"], row["way"]].append(row)
    return runs


def steps(rows):
    tone = tiles(rows)
    change = np.diff(tone, axis=0)
    pad = np.pad(change, ((4, 4), (0, 0), (0, 0)), mode="edge")
    drift = np.median(np.lib.stride_tricks.sliding_window_view(pad, 9, axis=0), axis=-1)
    return tone, change-drift


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("log")
    cli.add_argument("--limit", type=int, default=12)
    args = cli.parse_args()
    runs = load(args.log)
    found = []
    for (site, hour, way), rows in runs.items():
        tone, jump = steps(rows)
        light = jump@LUMA
        tint = np.abs(jump-light[..., None]).max(-1)
        size = np.abs(light)
        for i in np.argsort(-size.max(1))[:args.limit*4]:
            before, after = rows[i]["layers"], rows[i+1]["layers"]
            moved = {k: after.get(k, [0, 0])[1]-before.get(k, [0, 0])[1] for k in {*before, *after} if after.get(k) != before.get(k)}
            k = int(size[i].argmax())
            found.append((size[i, k], site, hour, way, rows[i]["range"], rows[i+1]["range"], k % (WIDE//3), k//(WIDE//3), light[i, k], tint[i, k],
                          int((size[i] > .01).sum()), sorted(moved.items(), key=lambda m: -abs(m[1]))[:4]))
        print(f"{site:8} {hour:4} {way:3} steps {len(rows)}: brightness step median {np.median(size.max(1)):.4f}, "
              f"p99 {np.quantile(size.max(1), .99):.4f}, largest {size.max():.4f}; colour largest {tint.max():.4f}")
    for (site, hour, way) in list(runs):
        if way == "in" and (site, hour, "out") in runs:
            d = np.abs((tiles(runs[site, hour, "in"])-tiles(runs[site, hour, "out"])[::-1])@LUMA)
            i = int(d.max(1).argmax())
            print(f"{site:8} {hour:4} return differs by {d.max():.4f} at {runs[site, hour, 'in'][i]['range']:.0f} m, median {np.median(d.max(1)):.4f}")
    found.sort(key=lambda r: -r[0])
    seen, shown = [], 0
    for row in found:
        near = (row[1], row[2], row[4])
        if any(near[:2] == s[:2] and abs(near[2]/s[2]-1) < .02 for s in seen):
            continue
        seen.append(near)
        print(f"{row[0]:.4f} {row[1]:8} {row[2]:4} {row[3]:3} {row[4]:8.0f} -> {row[5]:8.0f} m tile {row[6]:2},{row[7]:2} light {row[8]:+.4f} colour {row[9]:.4f} tiles {row[10]:3} {row[11]}")
        shown += 1
        if shown >= args.limit:
            break


if __name__ == "__main__":
    main()
