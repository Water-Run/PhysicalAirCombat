# SPDX-License-Identifier: GPL-3.0-or-later
"""Validate packed civil geometry and its matching terrain/obstacle records."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import struct
import zlib

import numpy as np
import shards
import street_pages

from strait_pages import ROOT, Reader, verify_source


def require(condition, label):
    if not condition:
        raise ValueError(str(label))


def mesh(path):
    with street_pages.open_pages(path) as stream:
        tag, count = struct.unpack("<4sI", stream.read(8))
        require(tag == b"WL01" and count <= 1000, path.name)
        vertices = 0
        largest = 0
        for _ in range(count):
            x, z, n, m, length, size = struct.unpack("<iiIIII", stream.read(24))
            require(n and m >= 3 and m%3 == 0 and length == 40*n+4*m and length <= 64*1024**2,
                    (path.name, x, z, n, m))
            raw = zlib.decompress(stream.read(size))
            require(len(raw) == length, path.name)
            require(np.isfinite(np.frombuffer(raw, "<f4", 10*n)).all(), (path.name, x, z))
            require(np.frombuffer(raw, "<u4", m, n*40).max() < n, (path.name, x, z, "index"))
            vertices += n
            largest = max(length, largest)
        require(not stream.read(1), (path.name, "trailing data"))
    return count, vertices, largest


def verify_district(city, record, summary):
    key = record["key"]
    report = json.loads((city/(key+".json")).read_text("utf8"))
    require(report["origin"] == [record["lat"], record["lon"]], key)
    if key.startswith("tw"):
        require(report["extract"] == "taiwan-261225.osm.pbf", (key, "source"))
    require(report["stats"].get("buildings", 0) == record["buildings"], (key, "footprints"))
    require(report["stats"].get("infill", 0) == record["infill"], (key, "infill"))
    with (city/(key+".blocks")).open("rb") as f:
        tag, count, lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))
        require(tag == b"BL01" and count == record["boxes"], key)
        require([lat, lon] == report["origin"] and [east, north] == report["scale"], key)
        blocks = np.fromfile(f, "<f4").reshape(count, 10)
    require(np.isfinite(blocks).all(), key)
    categories = np.bincount(blocks[:, 9].astype(int), minlength=4)
    require(len(categories) == 4 and np.all(categories[:3] == [
        record["buildings"], record["infill"], record["spans"]]), (key, categories))
    # Recompute the cell keys after sorting. Both render and contact readers
    # interpret the same byte offsets into this immutable BL01 file.
    with (city/(key+".cells")).open("rb") as f:
        tag, stride, n = struct.unpack("<4sII", f.read(12))
        cells = np.fromfile(f, "<i4").reshape(n, 7)
        require(tag == b"CX01" and stride == 1600, key)
        offset = cells[:, 3]
        lengths = cells[:, 4]
        require(np.array_equal(offset, np.cumsum(lengths)-lengths) and lengths.sum() == count, key)
        xy = np.floor(blocks[:, :2]/stride)
        require(np.array_equal(xy, np.repeat(cells[:, :2], lengths, axis=0)), (key, "spatial index"))
    with (city/(key+".spans")).open("rb") as f:
        tag, n = struct.unpack("<4sI", f.read(8))
        spans = np.fromfile(f, "<f4").reshape(n, 25)
        require(tag == b"SP01" and n == record["spans"] and np.isfinite(spans).all(), key)
    with (city/(key+".sfc")).open("rb") as f:
        tag, w, h = struct.unpack("<4sII", f.read(12))
        require(tag == b"SF01" and 4*w == record["width"] and 4*h == record["height"], key)
        require(len(zlib.decompress(f.read())) == w*h*2, key)
    for suffix in ("roads", "walls"):
        pages, vertices, largest = mesh(city/f"{key}.{suffix}")
        summary[suffix+"_pages"] += pages
        summary[suffix+"_vertices"] += vertices
        summary["peak_mesh_bytes"] = max(largest, summary["peak_mesh_bytes"])
        require(bool(vertices) == bool(record["buildings"] if suffix == "walls" else
                report["stats"].get("road_m", 0)+report["stats"].get("bridge_m", 0)), (key, suffix))
    summary["districts"] += 1
    summary.update({k:record[k] for k in ("buildings", "infill", "boxes", "spans")})


def verify(city):
    summary = Counter()
    registry = json.loads((city/"districts.json").read_text("utf8"))
    keys = {record["key"] for record in registry}
    require(len(keys) == len(registry), "Duplicate district")
    require(sum(k.startswith("tw") for k in keys) == 233, "Missing Taiwan main grid")
    for record in registry:
        verify_district(city, record, summary)
    with shards.stream(city,"bridges.batches") as f:
        tag, count = struct.unpack("<4sI", f.read(8))
        require(tag == b"BR01", tag)
        seen = set()
        for _ in range(count):
            x, z, n = struct.unpack("<iiI", f.read(12))
            require((x,z) not in seen and 0 < n <= 300000, (x,z,n))
            seen.add((x,z))
            raw = np.fromfile(f, "<f4", 12*n).reshape(n, 4, 3)
            require(np.isfinite(raw).all(), (x,z))
            require((np.floor(raw.mean(axis=1)[:,[0,2]]/12000.) == [x,z]).all(), (x,z))
            summary["distant_spans"] += n
        require(not f.read(1) and summary["distant_spans"] == summary["spans"], "Deck index")
    catalog = json.loads((city/"islets.json").read_text("utf8"))
    with (city/"islets.shore").open("rb") as f:
        tag, count, pitch, lon, lat, east, north = struct.unpack("<4sII4d", f.read(44))
        require((tag,count,pitch) == (b"SI01",catalog["cells"],12000), "Island index")
        require((lon,lat,east,north) == (119.31,26.057,100069.349705,110788.866478), "Island reference")
        area = 0.
        seen = set()
        for _ in range(count):
            x,z,n = struct.unpack("<iiI", f.read(12))
            require((x,z) not in seen and 0 < n <= 200000, (x,z,n))
            seen.add((x,z))
            faces = np.fromfile(f, "<f4", 9*n).reshape(n,3,3)
            require(np.isfinite(faces).all() and faces[:,:,1].min() >= 0., (x,z))
            a,b = (faces[:,1:]-faces[:,:1]).transpose(1,0,2)
            cross = a[:,2]*b[:,0]-a[:,0]*b[:,2]
            require((cross>0.).all(), (x,z,"island winding"))
            area += cross.sum(dtype=float)*.5
            summary["island_faces"] += n
        require(not f.read(1) and f.tell() == catalog["bytes"] and
                summary["island_faces"] == catalog["triangles"], "Shoreline count")
        require(abs(area-catalog["area_m2"])<3., "Shoreline plan area")
    for file, tag in [("metro.grid", b"WG02"), ("night.atlas", b"NL02"),
                      ("streets.grid", b"SC02")]:
        archive = Reader(city/file)
        require(archive.tag == tag, file)
        for y in range(archive.rows):
            for x in range(archive.columns):
                tile = archive.read(x,y)
                if tile is not None:
                    require(tile.any(), (file,x,y))
                    summary[file] += 1
    print(json.dumps(summary, sort_keys=True), flush=True)


def compare(data):
    from package_data import records
    count = size = peak = 0
    for source, name in records():
        dest = data/name
        n = source.stat().st_size
        require(n < 100_000_000, (name, "single file size"))
        require(dest.stat().st_size == n and sha256(source.read_bytes()).digest() ==
                sha256(dest.read_bytes()).digest(), name)
        count += 1
        size += n
        peak = max(n, peak)
    print("Verified", count, "packaged files,", size, "bytes, largest", peak, flush=True)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--data", type=Path, default=ROOT/"data")
    cli.add_argument("--compare", action="store_true", help="compare every packaged file to its source")
    cli.add_argument("--sources", action="store_true", help="verify the local Geofabrik source digests")
    opts = cli.parse_args()
    if opts.sources:
        for name in ("fujian-261225.osm.pbf", "taiwan-261225.osm.pbf"):
            verify_source(ROOT/"local/cache"/name)
    if opts.compare:
        compare(opts.data)
    verify(opts.data/"city")
