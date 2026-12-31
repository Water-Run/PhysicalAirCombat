# SPDX-License-Identifier: GPL-3.0-or-later
"""Reduce landcover.bin to one ground kind per cell for the simulation core.

The core has no decompressor, so rows are run-length coded: pairs of kind and
length - 1. Rows run south to north. Paved runways come from the airfield
table at run time and are not stored here.

python tools/ground_kind.py [--check]
"""
from __future__ import annotations
import argparse
from pathlib import Path
import struct
import zlib
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT/"data/surface/landcover.bin"
TARGET = ROOT/"data/surface/ground.bin"
STEP = 3  # source cells per stored cell
FIELD, FOREST, BARE, MARSH, BUILT = range(5)

def kinds(body: bytes, edge: int):
    # Channels of LC01: tree cover, open-water fetch, exposed ground, houses.
    a = np.frombuffer(body, np.uint8).reshape(edge, edge, 4)[::-1]
    n = edge//STEP
    mean = a.reshape(n, STEP, n, STEP, 4).mean(axis=(1, 3))
    out = np.full((n, n), FIELD, np.uint8)
    out[mean[..., 0] > 110] = FOREST
    out[mean[..., 2] > 176] = BARE
    out[mean[..., 2] < 48] = MARSH
    out[mean[..., 3] > 110] = BUILT
    return out

def runs(row):
    cuts = np.flatnonzero(np.diff(row))+1
    out = bytearray()
    for first, last in zip([0, *cuts], [*cuts, len(row)]):
        left = int(last-first)
        while left > 0:
            n = min(left, 256)
            out += bytes((int(row[first]), n-1))
            left -= n
    return bytes(out)

def build(data: bytes, columns: int):
    magic, edge, west, south, count = struct.unpack_from("<4s4H", data)
    if magic != b"LC01" or count % columns or edge % STEP:
        raise ValueError("Unexpected land cover layout")
    n, rows = edge//STEP, count//columns
    grid = np.empty((rows*n, columns*n), np.uint8)
    for i in range(count):
        start, length = struct.unpack_from("<II", data, 12+8*i)
        y, x = divmod(i, columns)
        grid[y*n:(y+1)*n, x*n:(x+1)*n] = kinds(zlib.decompress(data[start:start+length]), edge)
    packed = [runs(row) for row in grid]
    out = bytearray(struct.pack("<4s6H", b"GK01", n, west, south, columns, rows, 0))
    at = len(out)+4*(len(packed)+1)
    for row in packed:
        out += struct.pack("<I", at)
        at += len(row)
    out += struct.pack("<I", at)
    return bytes(out)+b"".join(packed), grid

def main():
    import sys
    sys.path.insert(0, str(ROOT/"tools"))
    from strait_pages import EAST, WEST
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check", action="store_true")
    args = cli.parse_args()
    data, grid = build(SOURCE.read_bytes(), EAST-WEST)
    share = np.bincount(grid.ravel(), minlength=5)/grid.size
    print(f"{len(data)/1e6:.2f} MB, field/forest/bare/marsh/built", np.round(100*share, 1), "%")
    if args.check:
        if not TARGET.is_file() or TARGET.read_bytes() != data:
            raise SystemExit("ground.bin does not match landcover.bin")
    else:
        TARGET.write_bytes(data)

if __name__ == "__main__":
    main()
