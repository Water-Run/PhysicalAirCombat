# SPDX-License-Identifier: GPL-3.0-or-later
"""Fetch just the offline survey window, never a world archive or live map service."""
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from hashlib import sha256
import gzip
import json
import math
from pathlib import Path
import sys
import time
from urllib.request import Request, urlopen

from pmtiles.tile import deserialize_directory, deserialize_header, find_tile, zxy_to_tileid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/"tools"))
from plan_terrain import build_plan

CACHE = ROOT / "local/cache/caucasus"
DATA = ROOT / "data/development/caucasus"
MAP = json.loads((DATA / "map.json").read_text("utf8"))
PLAN = build_plan(MAP)
W, S, E, N = (PLAN["bounds_deg"][k] for k in ("west", "south", "east", "north"))
VECTOR = "https://build.protomaps.com/20260811.pmtiles"
DEM = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium"
ZOOM = MAP["vector_zoom"]
HEIGHT = MAP["terrain_zoom"]


def mercator(lon, lat, z):
    return (1 + lon / 180) * (1 << (z-1)), (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) * (1 << (z-1))


def tiles(z, west=W, south=S, east=E, north=N, padding=0):
    left, top = mercator(west, north, z)
    right, bottom = mercator(east, south, z)
    for y in range(math.floor(top-padding), math.ceil(bottom+padding)):
        for x in range(math.floor(left-padding), math.ceil(right+padding)):
            yield z, x, y


def fetch(url, offset=0, size=None):
    headers = {} if size is None else {"Range": f"bytes={offset}-{offset+size-1}"}
    headers["User-Agent"] = "PhysicalAirCombat/1.0 (+https://github.com/Water-Run/PhysicalAirCombat)"
    for attempt in range(4):
        try:
            with urlopen(Request(url, headers=headers), timeout=45) as r:
                if size is not None and (r.status != 206 or not r.headers["Content-Range"].startswith(f"bytes {offset}-")):
                    raise ValueError("invalid range response")
                data = r.read()
                if size is not None and len(data) != size:
                    raise ValueError("truncated response")
                return data
        except (OSError, ValueError):
            if attempt == 3:
                raise
            time.sleep(2 ** attempt)


def filename(coords, kind="pbf"):
    z, x, y = coords
    return CACHE / f"{z}-{x}-{y}.{kind}"


def terrain(coords):
    path = filename(coords, "png")
    if not path.exists():
        raw = fetch(DEM + "/%d/%d/%d.png" % coords)
        if raw[:8] != b"\x89PNG\r\n\x1a\n":
            raise ValueError(coords)
        path.write_bytes(raw)


def vectors(coords, pool):
    missing = [tile for tile in coords if not filename(tile).exists()]
    if not missing:
        return
    header = deserialize_header(fetch(VECTOR, 0, 127))

    @lru_cache(None)
    def directory(offset, length):
        return deserialize_directory(fetch(VECTOR, offset, length))

    def locate(tile):
        index = zxy_to_tileid(*tile)
        offset, length = header["root_offset"], header["root_length"]
        for _ in range(4):
            row = find_tile(directory(offset, length), index)
            if row is None:
                break
            if row.run_length:
                start = header["tile_data_offset"] + row.offset
                return start, start + row.length, tile
            offset, length = header["leaf_directory_offset"] + row.offset, row.length
        raise ValueError(f"missing source tile {tile}")

    # Coalesce adjacent Hilbert ranges into bounded requests (including repeated ocean tiles).
    batches = []
    for a, b, tile in sorted(map(locate, missing)):
        if not batches or a > batches[-1][-1][1] + 16384 or b - batches[-1][0][0] > 4000000:
            batches.append([])
        batches[-1].append((a, b, tile))

    def cut(batch):
        start = batch[0][0]
        raw = fetch(VECTOR, start, batch[-1][1]-start)
        for a, b, tile in batch:
            payload = raw[a-start:b-start]
            gzip.decompress(payload)
            filename(tile).write_bytes(payload)

    print(len(missing), "vector tiles in", len(batches), "ranges", flush=True)
    list(pool.map(cut, batches))


def survey(regional_only=False):
    CACHE.mkdir(parents=True, exist_ok=True)
    vectors_wanted = set(tiles(ZOOM))
    terrain_wanted = set(tiles(HEIGHT, padding=0.5/256))
    if not regional_only:
        for site in json.loads((DATA / "sites.json").read_text("utf8")):
            west, south, east, north = window(site)
            vectors_wanted.update(tiles(14, west, south, east, north))
            terrain_wanted.update(tiles(12, west, south, east, north, padding=0.5/256))
    with ThreadPoolExecutor(4) as pool:
        vectors(sorted(vectors_wanted), pool)
        print(len(terrain_wanted), "terrain tiles", flush=True)
        list(pool.map(terrain, sorted(terrain_wanted)))
    paths = [filename(t) for t in vectors_wanted] + [filename(t, "png") for t in terrain_wanted]
    hashes = "".join(f"{sha256(path.read_bytes()).hexdigest()}  {path.name}\n" for path in sorted(paths))
    if not regional_only:
        lock = DATA / "sources.sha256"
        if lock.exists() and lock.read_text("ascii") != hashes and "--update" not in sys.argv:
            raise ValueError("survey changed, inspect sources before --update")
        lock.write_text(hashes, encoding="ascii", newline="\n")
    print(len(paths), "sources", sum(p.stat().st_size for p in paths)//1000000, "MB")


def window(site):
    dx = 0.014 / math.cos(math.radians(site["lat"]))
    return site["lon"]-dx, site["lat"]-0.014, site["lon"]+dx, site["lat"]+0.014


if __name__ == "__main__":
    survey("--region" in sys.argv)
