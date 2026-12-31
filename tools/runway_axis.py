# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure a runway axis on the annual optical composite of an airfield.

python tools/runway_axis.py YIXU [--guide data/airfield-guide]

Starting from the mapped ends in data/gazetteer/airfields.csv, take a cross
section every 25 m, find the paved band in each, and fit a line. This gives a
second opinion on the mapped direction from ESA WorldCover / Sentinel-2 data
(CC BY 4.0). A 10 m cell limits single sections, not the fitted line.
"""
import argparse
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates

from gazetteer_check import ROOT, scales, strips, table


def measure(image, frame, first, last, half=70.):
    height, width = image.shape[:2]
    cell = frame["width_m"]/width
    east, north = scales(frame["centre_lat"])

    def pixel(lat, lon):
        return np.array([width*.5+(lon-frame["centre_lon"])*east/cell, height*.5-(lat-frame["centre_lat"])*north/cell])

    def place(p):
        return frame["centre_lat"]-(p[1]-height*.5)*cell/north, frame["centre_lon"]+(p[0]-width*.5)*cell/east
    # Pavement is grey between grass strips: red minus green stands out.
    tone = gaussian_filter(image[:, :, 0]-image[:, :, 1], 1.)
    a, b = pixel(*first), pixel(*last)
    t = np.arange(-half/cell, half/cell+.01, .25)
    for _ in range(8):
        axis = b-a
        length = np.hypot(*axis)
        axis /= length
        side = np.array([-axis[1], axis[0]])
        s = np.arange(60/cell, length-60/cell, 25/cell)
        at = a+s[:, None, None]*axis+t[None, :, None]*side
        v = map_coordinates(tone, [at[:, :, 1]-.5, at[:, :, 0]-.5], order=1)
        low = np.percentile(v, 20, axis=1, keepdims=True)
        w = np.clip(v-low-.45*(v.max(1, keepdims=True)-low), 0, None)
        centre, band = np.empty(len(s)), np.empty(len(s))
        for n, row in enumerate(w):
            i = j = k = int(np.argmax(np.where(np.abs(t) < 30/cell, row, -1)))
            while i and row[i-1] > 0:
                i -= 1
            while j < len(row)-1 and row[j+1] > 0:
                j += 1
            centre[n] = row[i:j+1]@t[i:j+1]/max(row[i:j+1].sum(), 1e-9)
            band[n] = (j-i)*.25*cell
        # Taxiway joints and aprons widen the band. Leave those sections out.
        use = (band > 25) & (band < 85)
        if use.sum() < 20:
            raise SystemExit("Too few clear sections on this image")
        for _ in range(4):
            line = np.polyfit(s[use], centre[use], 1)
            miss = centre-np.polyval(line, s)
            use &= np.abs(miss) < max(2.5*miss[use].std(), .3)
        shift = np.polyval(line, [0, length])
        a, b = a+side*shift[0], b+side*shift[1]
        if np.abs(shift).max() < .002:
            break
    axis = b-a
    return math.degrees(math.atan2(axis[0], -axis[1])) % 360, place(a), place(b), int(use.sum()), len(s), miss[use].std()*cell


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("sites", nargs="+")
    cli.add_argument("--guide", type=Path, default=ROOT/"data/airfield-guide")
    args = cli.parse_args()
    frames = json.loads((args.guide/"photos.json").read_text("utf8"))
    for code in args.sites:
        frame = frames[code+"-satellite"]["frame"]
        if frame.get("grid_per_degree", 0) < 12000:
            print(code, "has only the coarse overview; a direction cannot be measured")
            continue
        image = np.asarray(Image.open(args.guide/(code+"-satellite.jpg")).convert("RGB"), float)
        for strip in (s for s in strips(table("airfields")) if s["code"] == code):
            heading, a, b, used, total, miss = measure(image, frame, strip["first"], strip["last"])
            if miss > 5.:
                print(f"{code} {strip['name']} no clear axis on the image, residual {miss:.0f} m")
                continue
            print(f"{code} {strip['name']} image {heading:.2f} map {strip['heading']:.2f} deg, {used} of {total} sections, residual {miss:.1f} m, "
                  f"axis through {a[0]:.6f},{a[1]:.6f} and {b[0]:.6f},{b[1]:.6f}")


if __name__ == "__main__":
    main()
