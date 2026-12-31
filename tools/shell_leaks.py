# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure how much of the inside of each outer skin shows from outside.

native/tests/shell_leaks.gd paints the inner face of every skin sheet with its
own number. A coloured pixel is a place open to view. Only patches at least two
pixels wide and high count as open; thinner lines are listed as seams. Duct
linings, whose outer face shows from nowhere, do not count.

usage: shell_leaks.py FOLDER [--limits data/shell_leaks.json] [--write]
"""
import argparse
import json
from pathlib import Path
import sys
import numpy as np
from PIL import Image

LEVELS = 8


def numbers(path):
    """Undo the display curve and turn the colours back into skin numbers."""
    c = np.asarray(Image.open(path).convert("RGB")) / 255.
    lin = np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
    n = np.rint(lin * (LEVELS - 1)).astype(int)
    return n[..., 0] + LEVELS * n[..., 1] + LEVELS * LEVELS * n[..., 2]


def patches(mask):
    """Keep the pixels that belong to some full 2 x 2 block."""
    block = mask[:-1, :-1] & mask[1:, :-1] & mask[:-1, 1:] & mask[1:, 1:]
    out = np.zeros_like(mask)
    for dy, dx in ((0, 0), (1, 0), (0, 1), (1, 1)):
        out[dy:dy + block.shape[0], dx:dx + block.shape[1]] |= block
    return out


def measure(folder, entry):
    labels, pipe = entry["labels"], np.array(entry["pipe"])
    unit = (entry["metre"] * 100.) ** 2
    # A lining has its outer face buried between two walls. Whatever way it is
    # wound, seeing it from inside a duct is not a hole in the aircraft.
    faces = np.zeros((2, len(labels)))
    for name in entry["views"]:
        for k, f in enumerate((name, "outer-" + name)):
            n = numbers(folder / f)
            n[n >= len(labels)] = 0
            faces[k] = np.maximum(faces[k], np.bincount(n.ravel(), minlength=len(labels)))
    lining = faces[1] < .1 * faces[0]
    pipe = pipe | lining
    parts, seams, worst, total = {}, 0., (0., ""), 0.
    for name in entry["views"]:
        n = numbers(folder / name)
        n[n >= len(labels)] = 0
        view = name.removesuffix(".png").split("_", 1)[1].replace("_", "/")
        skin = (n > 0) & ~pipe[n]
        solid = patches(skin)
        area = solid.sum() * unit
        total += area
        seams = max(seams, (skin & ~solid).sum() * unit)
        worst = max(worst, (area, view))
        for k in np.unique(n[solid]):
            a = (n[solid] == k).sum() * unit
            if a > parts.get(labels[k], (0.,))[0]:
                y, x = np.nonzero(solid & (n == k))
                mid = [(np.median(x) - n.shape[1] / 2 + .5) * entry["metre"], (n.shape[0] / 2 - .5 - np.median(y)) * entry["metre"]]
                reach = max(np.ptp(x), np.ptp(y)) * entry["metre"]
                parts[labels[k]] = (a, [int(v) for v in view.split("/")], mid, reach)
    rank = sorted(parts.items(), key=lambda x: -x[1][0])
    return dict(mean_cm2=round(total / len(entry["views"]), 1), worst_cm2=round(worst[0], 1), view=worst[1],
                seams_cm2=round(seams, 1), centre=entry["centre"],
                parts={k: dict(cm2=round(a, 1), view=v, at_m=[round(q, 3) for q in m], reach_m=round(r, 3))
                       for k, (a, v, m, r) in rank[:16]})


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder", type=Path)
    p.add_argument("--limits", type=Path)
    p.add_argument("--write", action="store_true", help="store the present values as the limits")
    a = p.parse_args()
    book = json.loads((a.folder / "views.json").read_text())
    result = {m: measure(a.folder, e) for m, e in book.items()}
    (a.folder / "leaks.json").write_text(json.dumps(result, ensure_ascii=False, indent=1))
    for m, r in sorted(result.items(), key=lambda x: -x[1]["worst_cm2"]):
        print(f'{m:14s} worst {r["worst_cm2"]:8.0f} cm2 at {r["view"]:8s} mean {r["mean_cm2"]:7.0f}  seams {r["seams_cm2"]:6.0f}')
    if not a.limits:
        return 0
    if a.write:
        a.limits.write_text(json.dumps({m: r["worst_cm2"] for m, r in sorted(result.items())}, indent=1) + "\n")
        return 0
    limits = json.loads(a.limits.read_text())
    bad = [m for m, r in result.items() if r["worst_cm2"] > limits.get(m, 0.) * 1.02 + 5.]
    for m in bad:
        print(f"{m}: more open skin than before", file=sys.stderr)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
