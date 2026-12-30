# SPDX-License-Identifier: GPL-3.0-or-later
"""Sample connected ocean on the Strait elevation lattice.

Inputs are the 4,500-square ESA WorldCover overviews used by surface_data.
An open strait is a single component across source sheets. Cropping before
labelling would strand bays along one page and flood lakes on the next.
"""
import argparse
from collections import defaultdict, deque
from hashlib import sha256
from pathlib import Path
import struct
import zlib

import numpy as np
from scipy.ndimage import binary_dilation, label, maximum_filter, minimum_filter

from bake_terrain import CACHE, DEST, EAST, NORTH, R, SOUTH, WEST

PIXELS = 1500
STEP = 3
WATER = 80
# Reject estuary branches narrower than a few DEM cells. WorldCover
# deliberately uses the same class for inland rivers and the open sea.
WINDOW = 7
# Let water reach around breakwaters through a mapped harbour entrance.
# Stop after about two kilometres instead of following river branches
# indefinitely inland. This is a chart heuristic, not a tidal simulation.
INLET_STEPS = 32
SHEETS = [(lat, lon) for lat in range(21, 30, STEP) for lon in range(111, 126, STEP)
          if (lat, lon) != (27, 123)]  # No WorldCover sheet. All four HGTs lie below sea level.
SEED = (22., 119.5)


def cover(path):
    sheet = np.load(path, mmap_mode="r", allow_pickle=False)
    if sheet.shape != (1, STEP * PIXELS, STEP * PIXELS) or sheet.dtype != np.uint8:
        raise ValueError("Unexpected WorldCover overview " + path.name)
    return sheet[0]


def neighbours(values):
    # In deep water the WorldCover overviews are often NoData. Use those
    # pixels only for connectivity. They cannot authorize an elevation edit.
    return minimum_filter((values == WATER) | (values == 0), size=WINDOW, mode="nearest")


def open_components(sheets, read, point):
    """Union components across a tile seam only where adjacent water cells meet."""
    graph = defaultdict(set)
    east, north = {}, {}
    start_tile, row, col = point
    seed = None

    def join(tile, a, neighbour, b):
        valid = (a != 0) & (b != 0)
        for i, j in set(zip(a[valid].tolist(), b[valid].tolist())):
            graph[tile, i].add((neighbour, j))
            graph[neighbour, j].add((tile, i))

    for tile in sorted(sheets):
        y, x = tile
        regions, _ = label(neighbours(read(tile)))
        if tile == start_tile:
            seed = int(regions[row, col])
        left, lower = (y, x-STEP), (y-STEP, x)
        if left in east:
            join(tile, regions[:, 0], left, east[left])
        if lower in north:
            join(tile, regions[-1], lower, north[lower])
        # Keep just one edge per neighbour. Release the label raster before
        # loading the next 20 MP source.
        east[tile] = regions[:, -1].copy()
        north[tile] = regions[0].copy()
        del regions
    if not seed:
        raise ValueError("Open-strait datum not on water")
    active = defaultdict(set)
    todo = deque([(start_tile, seed)])
    while todo:
        tile, component = todo.popleft()
        if component in active[tile]:
            continue
        active[tile].add(component)
        todo.extend(graph[tile, component])
    return active


def index_range(low, high, source, extent, reverse=False):
    """Map global DEM nodes to one unambiguous WorldCover cell each.

    WorldCover rows run from the north downward. At an exact sheet edge,
    choose the east and south sample, clamping the outer map boundary.
    Integer arithmetic avoids an occasional one-cell shift after adding
    the longitude to a small floating point offset.
    """
    grid = np.arange((high-low)*R+1)
    pixels = ((grid[-1]-grid) if reverse else grid) * PIXELS // R
    pixels = np.minimum(pixels, (high-low)*PIXELS-1)
    offset = (high-source-extent if reverse else source-low) * PIXELS
    local = pixels-offset
    valid = (local >= 0) & (local < extent*PIXELS)
    return grid[valid], local[valid]


def marine_samples(values, shore, rows, cols):
    """Do not cut through dry headlands touched by one boundary sample."""
    loc = np.ix_(rows, cols)
    support = np.zeros((len(rows), len(cols)), np.uint8)
    for dy in (-1, 0, 1):
        rr = np.clip(rows+dy, 0, values.shape[0]-1)
        for dx in (-1, 0, 1):
            cc = np.clip(cols+dx, 0, values.shape[1]-1)
            support += values[np.ix_(rr, cc)] == WATER
    return shore[loc] & (values[loc] == WATER) & (support >= 5)


def inlets(core, values):
    water = values == WATER
    # Do not start the flood on a NoData pixel on the far side of a bank.
    shore = maximum_filter(core, size=WINDOW, mode="nearest") & water
    return binary_dilation(shore, mask=water, iterations=INLET_STEPS)


def sample(cache, update=False):
    paths = {tile:cache/("N%02dE%03d-map.npy" % tile) for tile in SHEETS}

    def read(tile):
        return cover(paths[tile])

    manifest = DEST/"coast.sha256"
    hashes = "".join(f"{sha256(read(tile)).hexdigest()}  {paths[tile].name}\n" for tile in SHEETS)
    if update:
        manifest.write_text(hashes, encoding="ascii", newline="\n")
    if hashes != manifest.read_text("ascii"):
        raise ValueError("WorldCover overview changed. Review before --update-hashes.")
    lat, lon = SEED
    source = (int(lat)//STEP*STEP, int(lon)//STEP*STEP)
    anchor = (source, int((source[0]+STEP-lat)*PIXELS), int((lon-source[1])*PIXELS))
    ocean = open_components(SHEETS, read, anchor)
    out = np.zeros(((NORTH-SOUTH)*R+1, (EAST-WEST)*R+1), dtype=bool)
    for tile, ids in sorted(ocean.items()):
        lat, lon = tile
        yy, rows = index_range(SOUTH, NORTH, lat, STEP, True)
        xx, cols = index_range(WEST, EAST, lon, STEP)
        values = read(tile)
        regions, count = label(neighbours(values))
        keep = np.zeros(count+1, dtype=bool)
        keep[list(ids)] = True
        # Restore the shore from the connected core. Only original Class 80
        # may be marked. A NoData or dry pixel is never converted to sea.
        shore = inlets(keep[regions], values)
        out[np.ix_(yy, xx)] = marine_samples(values, shore, rows, cols)
        del regions, shore
    return out


def pack(ocean):
    h, w = ocean.shape
    if (h, w) != ((NORTH-SOUTH)*R+1, (EAST-WEST)*R+1):
        raise ValueError("Incorrect mask size")
    grid = np.packbits(ocean, bitorder="little")
    return struct.pack("<4s5H", b"OC01", WEST, SOUTH, R, w, h) + zlib.compress(grid, level=6)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--cache", type=Path, default=CACHE)
    flags = cli.add_mutually_exclusive_group()
    flags.add_argument("--update-hashes", action="store_true")
    flags.add_argument("--check", action="store_true")
    args = cli.parse_args()
    data = sample(args.cache, args.update_hashes)
    payload = pack(data)
    target = DEST/"strait.sea"
    if args.check:
        prior = target.read_bytes()
        # zlib versions may emit different encodings of the same raster.
        offset = struct.calcsize("<4s5H")
        if prior[:offset] != payload[:offset] or zlib.decompress(prior[offset:]) != zlib.decompress(payload[offset:]):
            raise SystemExit("Ocean survey diverged")
    else:
        target.write_bytes(payload)
    print("WorldCover ocean samples", int(data.sum()), "bytes", len(payload), sha256(payload).hexdigest())
