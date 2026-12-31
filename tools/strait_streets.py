# SPDX-License-Identifier: GPL-3.0-or-later
"""Filter 4 m districts into a movable street and green-space window.

The road and park channels are for visual shading. Water comes from the
shared contact grid, and bridge decks remain independent geometry.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import struct
import zlib

import numpy as np
import shards
from PIL import Image

from strait_pages import CITY, Pages, WEST, SOUTH, WIDTH, HEIGHT

DIV = 8
EDGE = 1024
RATE = DIV*EDGE


def bounds(city, record):
    key = record["key"]
    meta = json.loads((city/(key+".json")).read_text("utf8"))
    east, north = meta["scale"]
    w = record["width"]*RATE/east
    h = record["height"]*RATE/north
    x = (record["lon"]-WEST)*RATE
    y = (SOUTH+HEIGHT-record["lat"])*RATE
    return tuple(round(v) for v in (x-w*.5, y-h*.5, x+w*.5, y+h*.5))


def cells(rect):
    x0, y0, x1, y1 = rect
    for y in range(max(0,y0//EDGE), min(HEIGHT*DIV,(y1-1)//EDGE+1)):
        for x in range(max(0,x0//EDGE), min(WIDTH*DIV,(x1-1)//EDGE+1)):
            yield x, y


def image(path, width, height):
    with path.open("rb") as stream:
        magic, w, h = struct.unpack("<4sII", stream.read(12))
        if magic != b"SF01":
            raise ValueError(path.name)
        raw = np.frombuffer(zlib.decompress(stream.read()), np.uint8).reshape(h, w, 2)
    # Filter independently to prevent transparency premultiplication.
    road = Image.fromarray(np.ascontiguousarray(raw[:,:,0]))
    parks = Image.fromarray(np.where(raw[:,:,1] == 124, 124, 0).astype(np.uint8))
    out = np.empty((height, width, 2), np.uint8)
    for k, channel in enumerate((road, parks)):
        part = np.asarray(channel.resize((width, height), Image.Resampling.BILINEAR))
        # Quantisation keeps the atlas small. Retain partially covered
        # lanes instead of treating every non-empty pixel as pavement.
        out[:,:,k] = np.minimum(240, (part.astype(np.uint16)+8) & 0xfff0)
    return out


def bake(city, out):
    pages = Pages(b"SC02", EDGE, 2, DIV)
    records = json.loads((city/"districts.json").read_text("utf8"))
    tasks = sorted((bounds(city, r), r["key"]) for r in records)
    pending = Counter(p for rect, _ in tasks for p in cells(rect))
    active = {}
    for index, (rect, key) in enumerate(tasks):
        x0, y0, x1, y1 = rect
        raster = image(city/(key+".sfc"), x1-x0, y1-y0)
        for x, y in cells(rect):
            if (x,y) not in active:
                active[x,y] = np.zeros((EDGE, EDGE, 2), np.uint8)
            block = active[x,y]
            left, top = x*EDGE, y*EDGE
            a, b = max(x0, left), min(x1, left+EDGE)
            c, d = max(y0, top), min(y1, top+EDGE)
            region = block[c-top:d-top, a-left:b-left]
            np.maximum(region, raster[c-y0:d-y0, a-x0:b-x0], out=region)
            pending[x,y] -= 1
            if pending[x,y] == 0:
                pages.add(x, HEIGHT*DIV-1-y, active.pop((x,y)))
        if index%40 == 0:
            print(index+1, "of", len(tasks), "pending", len(active),
                  "bytes", sum(map(len, pages.data)), flush=True)
    if active or not any(pages.data):
        raise ValueError("Incomplete street atlas")
    pages.save(out/"streets.grid")
    shards.settle(out)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--output", type=Path, default=CITY)
    args = cli.parse_args()
    bake(CITY, args.output)
