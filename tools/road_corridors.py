# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate far road coverage and tunnel mouths from the installed transport mesh.

Data © OpenStreetMap contributors, ODbL 1.0, see data/city/NOTICE.txt.
Read the post-clearance pavement, real bridge decks, track chords and physical
portal supports. Never project the underground paths onto the mountain top.
Keep raster coverage and the estimated lamp contribution in separate channels.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import json
from math import cos, radians, sin, sqrt
from pathlib import Path
import struct
import zlib

import numpy as np
import street_pages
import shards

from strait_pages import CITY, HEIGHT, NORTH, Pages, WEST, WIDTH


SX, SZ = 100120., 110790.
# 3 × 3 pages give a 75 by 83 km area at the reference latitude.
DIV, EDGE = 4, 1280
RATE = DIV * EDGE
PITCH = 12000
GRID = np.array([SX, SZ])
MOTOR, TRUNK, BUS = 1, 2, 3


def offsets(lon, lat, east, north):
    return np.array([(lon - 119.) * SX, (26. - lat) * SZ]), GRID / [east, north]


def roads(city: Path, key: str):
    meta = json.loads((city / (key + ".json")).read_text("utf8"))
    lat, lon = meta["origin"]
    shift, scale = offsets(lon, lat, *meta["scale"])
    with street_pages.open_pages(city / (key + ".roads")) as f:
        tag, count = struct.unpack("<4sI", f.read(8))
        if tag != b"WL01":
            raise ValueError(key)
        for _ in range(count):
            _, _, nv, ni, size, packed = struct.unpack("<iiIIII", f.read(24))
            buf = zlib.decompress(f.read(packed))
            if nv % 4 or len(buf) != size or size != nv * 40 + ni * 4:
                raise ValueError(key)
            xyz = np.frombuffer(buf, "<f4", nv*3).reshape(-1, 4, 3)
            uv2 = np.frombuffer(buf, "<f4", nv*2, nv*32).reshape(-1, 4, 2)
            tag = uv2[:, 0, 0]
            cls = (tag // 64).astype(np.int32) & 3
            # The packed flag also encodes lane count and one-way routing.
            # Walls, soffits and guard rails have negative tags.
            keep = (tag > 0) & (cls != 0)
            if not keep.any():
                continue
            p = xyz[keep].reshape(-1, 2, 2, 3).mean(axis=2, dtype=np.float64)
            raised = np.max(p[:, :, 1] - uv2[keep, ::2, 1], axis=1) > .05
            coords = p[:, :, ::2]*scale+shift
            yield coords, tag[keep] % 64, cls[keep], raised
        if f.read(1):
            raise ValueError(f"Trailing road data in {key}")


def rails(city: Path):
    with shards.stream(city,"railways.rls") as f:
        tag, pages = struct.unpack("<4sI", f.read(8))
        if tag != b"RR02":
            raise ValueError("Expected current railway archive")
        for _ in range(pages):
            x, z, flags, n = struct.unpack("<iiII", f.read(16))
            rows = np.frombuffer(f.read(64*n), "<f4").reshape(n, 16)
            kind = flags & 7
            if kind > 1:
                continue
            a = rows[:, [3, 11]] + np.array([(x+.5)*4000., (z+.5)*4000.])
            b = a + rows[:, [2, 10]]
            gauge = ((flags >> 8) & 4095)*.001
            yield np.stack((a, b), axis=1), gauge+2.35, kind != 0


def mouths(city: Path, key: str):
    # Three pairs of supports and one cross beam per physical entrance.
    # Identify the beam by stock dimensions, then read the matching
    # abutment, since the direction of each bore is already in the mesh.
    with (city / (key + ".blocks")).open("rb") as f:
        tag, n, lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))
        if tag != b"BL01":
            raise ValueError(key)
        rows = np.frombuffer(f.read(), "<f4").reshape(n, 10)
    fixtures = rows[(rows[:, 7] == 6) & (rows[:, 9] == 3)]
    if not len(fixtures):
        return
    top = fixtures[np.abs(fixtures[:, 3]-4.32) < .001]
    piers = fixtures[np.abs(fixtures[:, 3]-4.2) < .001]
    if len(top)*7 != len(fixtures) or len(top)*2 != len(piers):
        raise ValueError(f"Unrecognized portal fittings at {key}")
    origin, scale = offsets(lon, lat, east, north)
    # Reading a beam and its actual bearing avoids inventing portals
    # at junctions or tags removed by airport and clearance checks.
    for roof in top:
        x, z, y, _, thick, depth, yaw = roof[:7].astype(float)
        axis = np.array([np.cos(yaw), -np.sin(yaw)])
        right = np.array([-axis[1], axis[0]])
        face = np.array([x, z])
        # The bearing was set out at the portal's latitude, not the
        # district origin. Reconstruct that metric even on a tile edge.
        lat0 = radians(26.-(face[1]*scale[1]+origin[1])/SZ)
        q = 1.-.00669437999014*sin(lat0)**2
        m = 6378137.*radians(1.)/sqrt(q)
        step = GRID/[m*cos(lat0), m*(1.-.00669437999014)/q]
        # road_furniture adds 1.48 m to the roof span and sets each
        # bearing 0.36 m beyond the clear opening. Model the same offset
        # here: a neighbouring parallel bore can be just centimetres away.
        support = face+right*step/scale*((depth-1.48)*.5+.36)
        delta = piers[:, :2]-support
        dist = np.einsum("ij,ij->i", delta, delta)
        dist[np.abs(piers[:,2]+piers[:,4]-y)>.01]=np.inf
        idx = int(np.argmin(dist))
        if dist[idx] > .025**2 or abs(piers[idx, 2]+piers[idx, 4]-y) > .01:
            raise ValueError(f"Missing portal abutment at {key}, {face}")
        height = float(piers[idx, 4])-1.5
        rail = height > 6.
        if abs(height-(6.7 if rail else 5.35)) > .01:
            raise ValueError(f"Unexpected tunnel height at {key}, {face}")
        opening = depth-1.48
        centre = face*scale+origin-axis*step
        yield centre, axis*step, right*step, y-height, opening, height, rail


def fittings(rows):
    """The parts of every tunnel mouth in a district, and the crossbeam that each belongs to.

    The offsets are those of road_furniture.fittings. The cell order of a
    district can separate the seven parts, and a parallel bore may stand
    centimetres away, so the nearest beam is not always the right one.
    """
    ids = np.flatnonzero((rows[:, 7] == 6) & (rows[:, 9] == 3))
    p = rows[ids].astype(float)
    top = np.abs(p[:, 3]-4.32) < .001
    beams, owner = p[top], ids.copy()
    clear = beams[:, 5]*.5-.74
    for i in np.flatnonzero(~top):
        q = p[i]
        x, z = q[0]-beams[:, 0], q[1]-beams[:, 1]
        along = x*np.cos(beams[:, 6])-z*np.sin(beams[:, 6])
        cross = np.abs(x*np.sin(beams[:, 6])+z*np.cos(beams[:, 6]))
        drop = beams[:, 2]-q[2]
        if abs(q[3]-4.2) < .001:
            error = np.abs(along)+np.abs(cross-clear-.36)+np.abs(drop-q[4])
        elif abs(q[3]-3.1) < .001:
            error = np.abs(along+3.5)+np.abs(cross-clear-.6)+np.minimum(np.abs(drop-6.5), np.abs(drop-7.85))
        else:
            error = np.abs(along)+np.abs(cross-clear+.17)+np.abs(drop-.57)
        error += np.abs(beams[:, 6]-q[6])
        k = int(np.argmin(error))
        if error[k] > .5:
            raise ValueError(f"Tunnel fitting without a beam at {q[:2]}, {error[k]:.2f} m")
        owner[i] = ids[top][k]
    return ids, owner


class Coverage:
    """Bilinear area deposition in a continuous geographic pixel grid.

    A sample on a tile boundary contributes to both neighbours. Split
    the global pixel addresses into pages only after this operation.
    """

    def __init__(self):
        self.samples = defaultdict(list)
        self.metrics = Counter()

    def points(self, xy, day, light):
        uv = (xy / GRID + [119.-WEST, NORTH-26.])*RATE-.5
        lower = np.floor(uv).astype(np.int32)
        delta = uv-lower
        coefficients = np.column_stack((day, light))
        for j in range(2):
            weight_y = delta[:, 1] if j else 1.-delta[:, 1]
            y = lower[:, 1]+j
            for i in range(2):
                weight_x = delta[:, 0] if i else 1.-delta[:, 0]
                x = lower[:, 0]+i
                inside = ((x >= 0) & (x < WIDTH*RATE) & (y >= 0) & (y < HEIGHT*RATE))
                address = (y//EDGE)*(WIDTH*DIV)+x//EDGE
                order = np.argsort(address, kind="stable")
                order = order[inside[order]]
                if not len(order):
                    continue
                cuts = np.flatnonzero(np.diff(address[order]))+1
                rgb = coefficients*(weight_x*weight_y)[:, None]
                index = (y % EDGE)*EDGE+(x % EDGE)
                for ids in np.split(order, cuts):
                    page = int(address[ids[0]])
                    self.samples[page].append((index[ids], rgb[ids].astype("<f4")))

    def lines(self, xy, width, glow):
        if not len(xy):
            return
        d = xy[:, 1]-xy[:, 0]
        length = np.linalg.norm(d, axis=1)
        # Mid-point integration with a spacing below half a texel.
        n = np.maximum(1, np.ceil(length/(SX/RATE*.37)).astype(np.int32))
        if np.any(n > 4096):
            raise ValueError("Unbounded corridor chord")
        first = np.cumsum(n)-n
        owner = np.repeat(np.arange(len(n)), n)
        t = (np.arange(len(owner))+.5-first[owner])/n[owner]
        sample = xy[owner, 0]+d[owner]*t[:, None]
        area = length*width*(RATE**2/(SX*SZ))/n
        self.points(sample, area[owner], (area*glow)[owner])

    def save(self, path: Path):
        pages = Pages(b"TC01", EDGE, 2, DIV)
        while self.samples:
            addr, records = self.samples.popitem()
            index = np.concatenate([r[0] for r in records])
            value = np.concatenate([r[1] for r in records])
            use, group = np.unique(index, return_inverse=True)
            use = use.ravel()
            image = np.zeros((EDGE*EDGE, 2), np.uint8)
            for i in range(2):
                energy = np.bincount(group.ravel(), value[:, i])
                # Limit overlapping lanes smoothly and retain narrow track
                # coverage. This is optical coverage, not a new road width.
                image[use, i] = np.rint(255.*(-np.expm1(-energy))).astype(np.uint8)
            row, col = divmod(addr, WIDTH*DIV)
            pages.add(col, HEIGHT*DIV-1-row, image.reshape(EDGE, EDGE, 2))
        if not any(pages.data):
            raise ValueError("No road coverage")
        self.metrics["pages"] = sum(bool(tile) for tile in pages.data)
        pages.save(path)


def write_portals(groups, path: Path):
    with path.open("wb") as f:
        f.write(struct.pack("<4sI", b"TP01", len(groups)))
        for key, batch in sorted(groups.items()):
            array = np.asarray(batch, dtype="<f4").reshape(-1, 16)
            if not np.all(np.isfinite(array)) or not 0 < len(array) < 65000:
                raise ValueError(f"Invalid portal batch {key}")
            f.write(struct.pack("<iiI", *key, len(array)))
            f.write(array.tobytes())


def gather(city, key, groups, total):
    """Add the tunnel mouths of one district to their 12 km cells."""
    for pos, axis, side, base, w, h, rail in mouths(city, key):
        cell = np.floor(pos/PITCH).astype(np.int32)
        x, z = pos-(cell+.5)*PITCH
        # Local X goes into the tunnel. Y is vertical. Z points
        # toward the observer's right.
        groups[tuple(cell)].append([axis[0], 0., side[0], x,
                                    0., 1., 0., base, axis[1], 0., side[1], z,
                                    w, h, float(rail), 0.])
        total["rail_portals" if rail else "road_portals"] += 1


def portals(city: Path):
    """Write the tunnel mouths again after their fittings moved."""
    groups, total = defaultdict(list), Counter()
    for record in json.loads((city/"districts.json").read_text("utf8")):
        gather(city, record["key"], groups, total)
    write_portals(groups, city/"portals.batches")
    return total


def build(city: Path, output: Path, raw_portals=False):
    output.mkdir(exist_ok=True, parents=True)
    coverage = Coverage()
    active = []
    groups = defaultdict(list)
    total = coverage.metrics

    def emit():
        if not active:
            return
        p = np.concatenate([t[0] for t in active])
        width = np.concatenate([t[1] for t in active])
        cls = np.concatenate([t[2] for t in active])
        elevated = np.concatenate([t[3] for t in active])
        active.clear()
        glow = np.choose(cls, [0., 1., .76, .64])
        coverage.lines(p, width, glow*(1.+.15*elevated))
        total["road_segments"] += len(p)
        total["road_km"] += float(np.linalg.norm(p[:, 1]-p[:, 0], axis=1).sum()*.001)

    for row, record in enumerate(json.loads((city / "districts.json").read_text("utf8"))):
        key = record["key"]
        active.extend(roads(city, key))
        if row % 6 == 5:
            emit()
        if row % 100 == 0:
            print(f"{row} districts, {total['road_segments']} main-road segments", flush=True)
        gather(city, key, groups, total)
    emit()
    for p, width, elevated in rails(city):
        coverage.lines(p, width, .08 if elevated else .025)
        total["rail_segments"] += len(p)
    from road_portal_nodes import daylight,read_pages
    masks={} if raw_portals else read_pages(city)
    for key, rows in groups.items():
        data = np.asarray(rows)[daylight(masks,key,len(rows))]
        if not len(data):continue
        shift = (np.asarray(key)+.5)*PITCH
        pos = data[:, [3, 11]]+shift
        # Anchor a lamp contribution to the entrance, not a chain of
        # lights across a mountain. The full bore receives no coverage.
        area = np.clip(data[:, 12]/15., .36, 1.4)
        coverage.points(pos-data[:, [0, 8]]*5., np.zeros(len(pos)), area*.65)
    expected = json.loads((city/"transport.json").read_text("utf8"))
    for name in ("rail_portals", "road_portals"):
        if total[name] != expected[name]:
            raise ValueError(f"Portal count mismatch, {name}")
    write_portals(groups, output/"portals.batches")
    coverage.save(output/"corridors.grid")
    print(json.dumps(dict(total), indent=2, sort_keys=True))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--city", type=Path, default=CITY)
    parser.add_argument("--output", type=Path, default=CITY)
    parser.add_argument("--raw-portals",action="store_true",help="Build the unmasked TP01 directory for a new OSM extract")
    options = parser.parse_args()
    build(options.city, options.output,options.raw_portals)
