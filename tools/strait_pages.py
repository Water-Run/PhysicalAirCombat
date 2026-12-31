# SPDX-License-Identifier: GPL-3.0-or-later
"""Random-access WGS84 image pages for the strait. North is at image row 0.

The directory is indexed south to north, with X increasing fastest. Each
directory entry points at one zlib stream. Equal offsets mean all-zero pixels.
"""
import json
import hashlib
from pathlib import Path
import struct
import zlib

import numpy as np

import shards

ROOT = Path(__file__).resolve().parents[1]
CITY = ROOT/"data/city"
MAP = json.loads((ROOT/"data/strait.json").read_text("utf8"))["bounds_deg"]
WEST, SOUTH, EAST, NORTH = (MAP[k] for k in ("west", "south", "east", "north"))
WIDTH, HEIGHT = EAST-WEST, NORTH-SOUTH
HEADER = struct.Struct("<4sHHHHHHI")
STEP = 6144
WATER_TAG = b"WT03" if WIDTH*STEP>65535 else b"WT02"
WATER_COLUMN = "<u4" if WATER_TAG==b"WT03" else "<u2"


def verify_source(path):
    manifest = (CITY/"source.sha256").read_text("ascii").splitlines()
    expected = {name:tag for tag, name in (line.split() for line in manifest)}
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1 << 20), b""):
            digest.update(chunk)
    if digest.hexdigest() != expected.get(path.name):
        raise ValueError(f"Unexpected Geofabrik extract {path.name}")


class Pages:
    def __init__(self, tag, edge, channels, subdivisions=1):
        self.edge = edge
        self.channels = channels
        self.columns = WIDTH*subdivisions
        self.rows = HEIGHT*subdivisions
        self.header = HEADER.pack(tag, WEST, SOUTH, WIDTH, HEIGHT, subdivisions, edge, channels)
        self.data = [b""]*(self.columns*self.rows)

    def add(self, x, y, image):
        if not 0 <= x < self.columns or not 0 <= y < self.rows:
            raise ValueError(f"Page {x}, {y} outside the map")
        if image.dtype != np.uint8 or image.shape != (self.edge, self.edge, self.channels):
            raise ValueError("Unexpected page dimensions")
        if image.any():
            self.data[y*self.columns+x] = zlib.compress(image.tobytes(), 6)

    def save(self, path):
        offset = len(self.header)+4*(len(self.data)+1)
        offsets = [offset]
        for frame in self.data:
            offset += len(frame)
            offsets.append(offset)
        if offset >= 100_000_000 and path.name not in shards.GRIDS:
            raise ValueError(f"Split {path.name} before distribution")
        with path.open("wb") as out:
            out.write(self.header)
            out.write(np.asarray(offsets, dtype="<u4").tobytes())
            for frame in self.data:
                out.write(frame)
        print(path.name, sum(bool(frame) for frame in self.data), "pages", offset, "bytes", flush=True)


class Reader:
    def __init__(self, path):
        self.data = shards.read(path.parent, path.name)
        tag, w, s, width, height, sub, edge, channels = HEADER.unpack_from(self.data)
        if (w, s, width, height) != (WEST, SOUTH, WIDTH, HEIGHT):
            raise ValueError("Unexpected geographic extent")
        self.tag, self.divisions, self.edge, self.channels = tag, sub, edge, channels
        self.columns, self.rows = width*sub, height*sub
        n = self.columns*self.rows+1
        offsets = np.frombuffer(self.data, "<u4", n, HEADER.size)
        if offsets[0] != HEADER.size+4*n or offsets[-1] != len(self.data) or (offsets[1:] < offsets[:-1]).any():
            raise ValueError("Invalid page offsets")
        self.offsets = offsets

    def read(self, x, y):
        if not 0 <= x < self.columns or not 0 <= y < self.rows:
            raise ValueError(f"Page {x}, {y} outside the map")
        i = x+y*self.columns
        a, b = self.offsets[i:i+2]
        if a == b:
            return None
        raw = zlib.decompress(self.data[a:b])
        return np.frombuffer(raw, np.uint8).reshape(self.edge, self.edge, self.channels)
