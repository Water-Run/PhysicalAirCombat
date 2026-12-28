# SPDX-License-Identifier: GPL-3.0-or-later
"""Rasterise the same full-resolution inland water grid for contact and display.

WT02 uses a row directory and uint16 wet-run endpoints instead of reserving
one bit per sample for nearly three billion mostly dry or open-sea cells.
"""
import argparse
from pathlib import Path
import struct

import numpy as np
from rasterio.features import rasterize
from rasterio.transform import from_bounds
import shapely
from shapely.geometry import box, LineString
import json

from strait_pages import CITY, WEST, SOUTH, NORTH, WIDTH, HEIGHT, STEP, Pages, ROOT


def bodies(inputs):
    for source in inputs:
        count = 0
        with source.open("rb") as stream:
            for raw in stream:
                if not raw.startswith((b'["water"', b'["line_water"')):
                    continue
                tag, pts, extra, *_ = json.loads(raw)
                if tag == "water":
                    body = shapely.Polygon(pts, extra)
                    if not body.is_valid:
                        body = shapely.make_valid(body)
                else:
                    body = LineString(pts).buffer(extra/213000., quad_segs=2)
                if not body.is_empty:
                    count += 1
                    yield body
        print(source.parent.name, count, "water features", flush=True)


def transitions(row):
    # Half-open [start, end) intervals. The width fits in one uint16,
    # including a final wet cell at the east edge.
    return np.flatnonzero(np.diff(row, prepend=np.uint8(0), append=np.uint8(0))).astype("<u2")


def build(inputs, out=CITY):
    table = shapely.STRtree(list(bodies(inputs)))
    pages = Pages(b"WG02", STEP//2, 1)
    width, height = WIDTH*STEP, HEIGHT*STEP
    if width > 65535:
        raise ValueError("Water extent exceeds uint16")
    offsets = [0]
    data = bytearray()
    wet = 0
    pad = 2
    margin = pad/STEP
    # One latitude band at a time. Bit packing keeps the entire strip below
    # 48 MiB, and allows adjacent water runs to merge at integer longitudes.
    for j in reversed(range(HEIGHT)):
        strip = np.zeros((STEP, width//8), np.uint8)
        for i in range(WIDTH):
            x, y = WEST+i, SOUTH+j
            bounds = (x-margin, y-margin, x+1+margin, y+1+margin)
            ids = table.query(box(*bounds))
            if not len(ids):
                continue
            n = STEP+2*pad
            raster = rasterize(((table.geometries[k], 1) for k in ids),
                               out_shape=(n, n), transform=from_bounds(*bounds, n, n), dtype="uint8")
            bits = raster[pad:-pad, pad:-pad]
            wet += int(bits.sum())
            strip[:, i*STEP//8:(i+1)*STEP//8] = np.packbits(bits, axis=1, bitorder="little")
            # Exactly the four cells that will be tested in flight. 63 is
            # the original visual convention (0, 63, 126, 189, 252).
            visual = (bits[::2, ::2]+bits[::2, 1::2]+bits[1::2, ::2]+bits[1::2, 1::2])*63
            pages.add(i, j, visual[..., None])
        for packed in strip:
            if packed.any():
                data.extend(transitions(np.unpackbits(packed, bitorder="little")).tobytes())
            offsets.append(len(data)//2)
        print("Latitude", SOUTH+j, "wet cells so far", wet, flush=True)
    out.mkdir(parents=True, exist_ok=True)
    path = out/"metro.water"
    with path.open("wb") as stream:
        stream.write(struct.pack("<4sII3d", b"WT02", width, height, WEST, NORTH, STEP))
        stream.write(np.array(offsets, dtype="<u4").tobytes())
        stream.write(data)
    if path.stat().st_size >= 100_000_000:
        raise ValueError("Water file must be split")
    print("Inland water", wet, "cells", len(data)//4, "runs", path.stat().st_size, "bytes", flush=True)
    pages.save(out/"metro.grid")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--output", type=Path, default=CITY)
    args = cli.parse_args()
    build([ROOT/f"local/bake/{name}/public.jsonl" for name in ("province", "islands")], args.output)
