# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake the landscape material atlas from the same ESA tiles as coast_water.

Grid north is the first row. Four independent intensities describe tree
cover, open-water fetch, exposed ground at the water edge and local building
density. None of these fields override physical height or collision data.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import struct
import zlib
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from scipy.ndimage import uniform_filter, maximum_filter
from strait_pages import EAST, NORTH, SOUTH, WEST

ROOT = Path(__file__).resolve().parents[1]
PIXELS = 1500
EDGE = PIXELS // 2
PAD = 64
TILES = [(x, y) for y in range(SOUTH, NORTH) for x in range(WEST, EAST)]
TARGET = ROOT/"data/surface/landcover.bin"
MAGIC = struct.pack("<4s4H", b"LC01", EDGE, WEST, SOUTH, len(TILES))

def sheets(folder: Path):
    result = {}
    for line in (ROOT/"data/terrain/coast.sha256").read_text("utf-8").splitlines():
        digest, name = line.split()
        source = folder/name
        raw = np.load(source, mmap_mode="r", allow_pickle=False)
        # coast.sha256 identifies the raster, independent of numpy headers.
        if hashlib.sha256(raw[0]).hexdigest() != digest:
            raise ValueError("WorldCover overview has changed: "+name)
        if raw.shape != (1, 4500, 4500) or raw.dtype != np.uint8:
            raise ValueError("Invalid overview: "+name)
        result[int(name[4:7]), int(name[1:3])] = raw[0]
    return result

def renew(src):
    """Blocks filled since the survey are bare ground, not water.

    data/terrain/reclaimed.json lists the same nodes whose height was raised."""
    path = ROOT/"data/terrain/reclaimed.json"
    if not path.exists():
        return src
    record = json.loads(path.read_text("utf-8"))
    step, width = record["step"], (EAST-WEST)*record["step"]+1
    y, x = np.divmod(np.asarray(record["filled"][0], np.int64), width)
    lon, lat = record["west"]+x/step, record["south"]+y/step
    src, half = dict(src), .5*PIXELS/step
    for key in set(zip((3*(lon//3)).astype(int).tolist(), (3*(lat//3)).astype(int).tolist())):
        if key not in src:
            continue
        src[key] = sheet = np.array(src[key])
        mine = (3*(lon//3) == key[0]) & (3*(lat//3) == key[1])
        for c, r in zip((lon[mine]-key[0])*PIXELS, (key[1]+3-lat[mine])*PIXELS):
            part = sheet[max(0, int(np.floor(r-half))):int(np.ceil(r+half)), max(0, int(np.floor(c-half))):int(np.ceil(c+half))]
            part[(part == 80) | (part == 0)] = 60
    return src

def neighbourhood(src, x, y):
    # Source tiles are three degrees across. The halo crosses all four
    # edges so that water colour and forest density do not jump at rebases.
    s = PIXELS
    out = np.zeros((s+2*PAD, s+2*PAD), np.uint8)
    for lon in range(x-1, x+2):
        for lat in range(y-1, y+2):
            west, south = 3*(lon//3), 3*(lat//3)
            tile = src.get((west,south))
            if tile is None:
                continue
            a, b = (south+2-lat)*s, (lon-west)*s
            j, i = PAD+(y-lat)*s, PAD+(lon-x)*s
            u, v = max(0,-j), max(0,-i)
            h, w = min(s, len(out)-j), min(s, len(out)-i)
            out[j+u:j+h,i+v:i+w] = tile[a+u:a+h,b+v:b+w]
    return out

def fields(area):
    tree = np.zeros_like(area)
    tree[area==10] = 255
    tree[area==20] = 97
    tree[area==95] = 185
    tree[area==30] = 17
    # Class 0 covers missing colour observations over open ocean. It
    # contributes to fetch only. It never marks land as physical water.
    wet = ((area==80)|(area==0)).astype(np.float32)
    near = uniform_filter(wet, size=15)
    offshore = uniform_filter(wet, size=119)
    fetch = .37*near+.63*offshore
    banks = maximum_filter((area==60).astype(np.uint8), size=5)
    marsh = maximum_filter(((area==90)|(area==95)).astype(np.uint8), size=5)
    coast = np.full_like(area, 96)
    coast[banks!=0] = 255
    coast[marsh!=0] = 0
    built = (area==50).astype(np.float32)
    city = .38*uniform_filter(built, size=9)+.62*uniform_filter(built, size=45)
    def reduce(channel):
        centre = channel[PAD:-PAD,PAD:-PAD]
        return centre.reshape(EDGE,2,EDGE,2).mean(axis=(1,3), dtype=np.float32)
    def levels(channel,n):
        return np.rint(np.rint(channel*n)*(255./n)).astype(np.uint8)
    return np.stack([levels(reduce(tree)/255.,15),levels(reduce(fetch),31),
                     np.rint(reduce(coast)).astype(np.uint8),levels(reduce(city),31)],axis=-1)

def unpack(data):
    if data[:12]!=MAGIC:
        raise ValueError("Grid signature mismatch")
    at = 12+8*len(TILES)
    for i, key in enumerate(TILES):
        start, length = struct.unpack_from("<II", data, 12+i*8)
        if start!=at or length<1 or start+length>len(data):
            raise ValueError(f"Invalid range {key}")
        body=zlib.decompress(data[start:start+length])
        if len(body)!=EDGE*EDGE*4:
            raise ValueError(f"Wrong pixel count {key}")
        yield key, body
        at+=length
    if at!=len(data):
        raise ValueError("Trailing data")

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT/"local/cache")
    parser.add_argument("--output", type=Path, default=TARGET)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--check", action="store_true")
    args=parser.parse_args()
    src=renew(sheets(args.cache))
    def bake(key):
        return zlib.compress(fields(neighbourhood(src,*key)).tobytes(),6)
    with ThreadPoolExecutor(max_workers=max(1,min(5,args.jobs))) as pool:
        packed=list(pool.map(bake,TILES))
    directory=bytearray(MAGIC)
    pos=12+8*len(TILES)
    for chunk in packed:
        directory.extend(struct.pack("<II",pos,len(chunk)))
        pos+=len(chunk)
    data=bytes(directory)+b"".join(packed)
    if args.check:
        for a,b in zip(unpack(data),unpack(args.output.read_bytes()),strict=True):
            if a!=b:raise ValueError(f"Changed surface {a[0]}")
    else:
        if sum(1 for _ in unpack(data))!=len(TILES):raise ValueError("Incomplete data")
        args.output.write_bytes(data)
    print(len(TILES),"tiles",len(data),"bytes",hashlib.sha256(data).hexdigest())

if __name__=="__main__":
    main()
