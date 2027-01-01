# SPDX-License-Identifier: GPL-3.0-or-later
"""Currents, depth, sediment and salinity of every river, lake and coast.

Rain runs off along the steepest descent of the terrain grid and collects in
the mapped water. Inside each body the flow follows the pressure field of a
steady sheet of water: what enters leaves at the mouth, wide reaches are slow
and narrow ones fast. Two tracers ride on that flow. Fresh water mixes with
the sea around the mouths, silt settles where the water is slow.

The last plane is the slope at which the sea floor leaves the coast: mapped
sand, tidal flat, rock and sea walls first, then the land cover and the relief
behind the water line. Around islets that the terrain grid has no node for,
the depth falls off from their mapped outline.

Sources: data/terrain/strait.acd, data/city/metro.water, littoral.grid,
islets.shore and shore-grades.bin, data/surface/ground.bin, and the ocean depth
of the same Mapzen terrain tiles that the elevation came from (ETOPO1), read
once from the public tile store into --cache.

Estimates, not surveys: long-term mean runoff, depth from discharge by
hydraulic geometry, one mixing rate, no tide, one slope for each kind of coast.

python tools/water_body.py --cache DIR [--jobs 6]
"""
import argparse
import heapq
import io
import math
from multiprocessing import Pool
from pathlib import Path
import struct
import time
import urllib.request

import numpy as np
from scipy import ndimage as nd
from scipy import sparse as sp
from scipy.sparse.csgraph import connected_components
from scipy.sparse.linalg import splu

import strait_pages

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT/"data/terrain/waters.bin"
WEST, NORTH, NX, NY, N = strait_pages.WEST, strait_pages.NORTH, strait_pages.WIDTH, strait_pages.HEIGHT, 512
SUB = 12
W, H = NX*N, NY*N
DY = 110_800./N
RUNOFF = .032e-6         # m3/s from one square metre, about 1.0 m a year
RUNOFF_TAIWAN = .055e-6
# Water that enters the map from outside, m3/s. Rounded long-term means, scaled
# from the next gauge downstream by the basin above the edge: estimates.
INFLOW = {
    "Hongshui": (23.72, 109.03, 2050.), "Yu": (22.68, 109.03, 1350.),
    "Long": (24.50, 109.03, 130.), "Duliu": (25.80, 109.03, 200.),
    "Qingshui": (26.78, 109.03, 300.),
    "Yangtze at Shashi": (29.97, 112.25, 12_000.), "Yangtze below Hankou": (29.97, 115.37, 22_500.)}
SPEED, DEPTH, REACH = 4., 6000., 20_000.
SHELF = 15_000.          # how far off the coast the river water is followed
MIXING = 150.            # m2/s, along a channel
TIDAL_MIXING = 1500.     # m2/s, on a coast with four metres of tide
SETTLING = 1.e-5         # m/s, fine silt
# Silt in the runoff by the slope of the land: what a field or a town on a plain
# gives is a tenth of what comes from hills. The young mountains of Taiwan lose
# many times more than the mainland. Estimates.
PLAIN, HILLS, TAIWAN = .1, .08, 3.
# Ponds and basins that hardly flow are dug or dammed, not cut by a stream.
# Fish ponds on the plains of the south are kept one and a half to two metres deep.
POND, IDLE = 1.5, .02    # m, m/s
# Slope of the floor at the water line. Representative values, not soundings.
SAND, MUD, WALL, ROCK = .022, .005, .4, .15
SLOPES = .004, .6        # range of the stored plane, logarithmic
BERTH = 5.               # m of water kept in front of a wall


def elevation_tile(key):
    """One degree of the ACD1 atlas, decoded as in src/terrain.cpp."""
    lat, lon = key
    data = (ROOT/"data/terrain/strait.acd").read_bytes()
    magic, west, south, nx, _, r, _ = struct.unpack_from("<4s6H", data)
    if magic != b"ACD1" or r != 900:
        raise ValueError("Unsupported terrain atlas")
    at, end = struct.unpack_from("<2I", data, 16+4*((lat-south)*nx+lon-west))
    out, value = [], 0
    while at < end:
        code = data[at]
        at += 1
        if code == 128:
            value = -6
            out += [value]*struct.unpack_from("<H", data, at)[0]
            at += 2
            continue
        if code == 129:
            value = struct.unpack_from("<h", data, at)[0]
            at += 2
        else:
            value += code-256 if code > 128 else code
        out.append(value)
    return key, np.array(out, np.int16).reshape(901, 901)


def elevation(jobs):
    grid = np.empty((NY*900+1, NX*900+1), np.int16)
    keys = [(NORTH-NY+j, WEST+i) for j in range(NY) for i in range(NX)]
    with Pool(jobs) as pool:
        for (lat, lon), t in pool.imap_unordered(elevation_tile, keys):
            j, i = (NORTH-1-lat)*900, (lon-WEST)*900
            grid[j:j+901, i:i+901] = t[::-1]
    return grid


def ocean_depth(cache):
    path = cache/"bathymetry.npz"
    z, n = 8, 256
    fx = lambda lon: (lon+180)/360*n
    fy = lambda lat: (1-np.arcsinh(np.tan(np.radians(lat)))/math.pi)/2*n
    x0, x1, y0, y1 = int(fx(WEST)), int(fx(WEST+NX)), int(fy(NORTH)), int(fy(NORTH-NY))
    if not path.is_file():
        from PIL import Image
        m = np.zeros(((y1-y0+1)*256, (x1-x0+1)*256), np.float32)
        for x in range(x0, x1+1):
            for y in range(y0, y1+1):
                link = f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
                with urllib.request.urlopen(link, timeout=60) as r:
                    a = np.asarray(Image.open(io.BytesIO(r.read())).convert("RGB"), float)
                m[(y-y0)*256:(y-y0+1)*256, (x-x0)*256:(x-x0+1)*256] = a[..., 0]*256+a[..., 1]+a[..., 2]/256-32768
        cache.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(path, m=m)
    m = np.load(path)["m"]
    lat = NORTH-(np.arange(H)+.5)/N
    lon = WEST+(np.arange(W)+.5)/N
    row, col = (fy(lat)-y0)*256-.5, (fx(lon)-x0)*256-.5
    out = nd.map_coordinates(m, np.meshgrid(row, col, indexing="ij"), order=1, mode="nearest")
    return np.maximum(0., -out)


def wet_cells(land):
    """Share of water in each cell and the open width between neighbours."""
    with (ROOT/"data/city/metro.water").open("rb") as f:
        head = struct.unpack("<4sII3d", f.read(36))
        if head != (b"WT03", W*SUB, H*SUB, WEST, NORTH, N*SUB):
            raise ValueError("Unsupported water archive")
        rows = np.fromfile(f, "<u4", H*SUB+1)
        edges = np.fromfile(f, "<u4")
    share = np.zeros((H, W), np.float32)
    inland = np.zeros((H, W), np.float32)
    east = np.zeros((H, W), np.uint8)
    south = np.zeros((H, W), np.uint8)
    col = np.minimum((np.arange(W*SUB)+.5)/(N*SUB)*900+.5, NX*900).astype(int)
    before = None
    for j in range(H):
        mark = np.zeros((SUB, W*SUB+1), np.int8)
        for k in range(SUB):
            e = edges[rows[j*SUB+k]:rows[j*SUB+k+1]]
            mark[k, e[::2]] += 1
            mark[k, e[1::2]] -= 1
        river = np.cumsum(mark, axis=1)[:, :-1] > 0
        lines = ((j*SUB+np.arange(SUB)+.5)/(N*SUB)*900+.5).astype(int)
        wet = river | (land[lines][:, col] <= 0)
        share[j] = wet.reshape(SUB, W, SUB).mean(axis=(0, 2))
        inland[j] = river.reshape(SUB, W, SUB).mean(axis=(0, 2))
        east[j, :-1] = (wet[:, SUB-1:-1:SUB] & wet[:, SUB::SUB]).sum(axis=0)
        if before is not None:
            south[j-1] = (before & wet[0]).reshape(W, SUB).sum(axis=1)
        before = wet[-1]
    return share, inland, east, south


def graded(land):
    """The terrain with the corrected shore nodes, as Terrain::region gives it."""
    data = (ROOT/"data/city/shore-grades.bin").read_bytes()
    magic, west, south, nx, ny, r, n = struct.unpack_from("<4s5HI", data)
    if magic != b"SG01" or r != 900:
        raise ValueError("Unsupported shore grades")
    row = np.frombuffer(data, np.dtype([("id", "<u4"), ("before", "i1"), ("after", "u1")]), n, 18)
    y, x = np.divmod(row["id"].astype(np.int64), nx*r+1)
    j, i = (NORTH-south)*900-y, x+(west-WEST)*900
    ok = (j >= 0) & (j < land.shape[0]) & (i >= 0) & (i < land.shape[1])
    land = land.copy()
    land[j[ok], i[ok]] = row["after"][ok]
    return land


def islets():
    """Triangles of the fine islets, longitude and latitude of the corners."""
    data = (ROOT/"data/city/islets.shore").read_bytes()
    magic, pages, pitch, lon, lat, east, north = struct.unpack_from("<4s2I4d", data)
    if magic != b"SI01":
        raise ValueError("Unsupported islets")
    at, out = 44, []
    for _ in range(pages):
        i, j, n = struct.unpack_from("<2iI", data, at)
        v = np.frombuffer(data, "<f4", n*9, at+12).reshape(n, 3, 3).astype(float)
        at += 12+36*n
        out.append(np.stack((lon+(v[..., 0]+(i+.5)*pitch)/east, lat-(v[..., 2]+(j+.5)*pitch)/north), -1))
    return np.concatenate(out)


def around_islets(land, sea, depth, dx):
    """Mean depth of the wet part of a cell where a rocky foot rises to an islet."""
    fine = N*SUB
    corner = islets()
    x, y = (corner[..., 0]-WEST)*fine-.5, (NORTH-corner[..., 1])*fine-.5
    mark = {}
    for a, b in zip(x, y):
        i0, i1 = math.ceil(a.min()), math.floor(a.max())
        j0, j1 = math.ceil(b.min()), math.floor(b.max())
        # A sliver between two samples still counts as one.
        if i0 > i1 or j0 > j1:
            hit = [(int(round(b.mean())), int(round(a.mean())))]
        else:
            gx, gy = np.meshgrid(np.arange(i0, i1+1), np.arange(j0, j1+1))
            turn = [(a[(k+1) % 3]-a[k])*(gy-b[k])-(b[(k+1) % 3]-b[k])*(gx-a[k]) for k in range(3)]
            inside = np.all(np.stack(turn) >= 0, 0) | np.all(np.stack(turn) <= 0, 0)
            hit = zip(gy[inside].tolist(), gx[inside].tolist())
        for j, i in hit:
            mark.setdefault((j//(64*SUB), i//(64*SUB)), []).append((j, i))
    out, changed = depth.copy(), 0
    for (bj, bi), points in mark.items():
        # Blocks of 64 cells with a rim of two.
        j0, i0 = bj*64-2, bi*64-2
        near = [p for dj in (-1, 0, 1) for di in (-1, 0, 1) for p in mark.get((bj+dj, bi+di), ())]
        j, i = np.array(near).T
        j, i = j-j0*SUB, i-i0*SUB
        ok = (j >= 0) & (j < 68*SUB) & (i >= 0) & (i < 68*SUB)
        dry = np.zeros((68*SUB, 68*SUB), bool)
        dry[j[ok], i[ok]] = True
        if not dry.any() or j0 < 0 or i0 < 0 or j0+68 > H or i0+68 > W:
            continue
        off = nd.distance_transform_edt(~dry, sampling=(DY/SUB, float(dx[j0+34, 0])/SUB))
        foot = np.where(dry, 0., .05+ROCK*off).reshape(68, SUB, 68, SUB).sum((1, 3))
        wet = (~dry).reshape(68, SUB, 68, SUB).sum((1, 3))
        # Cells without any water keep a film, or their neighbours are cut off.
        foot = np.maximum(.3, foot/np.maximum(wet, 1))[2:-2, 2:-2]
        w = np.s_[j0+2:j0+66, i0+2:i0+66]
        lower = sea[w] & (foot < out[w])
        changed += int(lower.sum())
        out[w] = np.where(lower, foot, out[w])
    return out, changed


def coast_slope(land, sea, dx):
    """Slope of the floor at the nearest coast, and where that coast is close."""
    from strait_pages import Reader, WEST as LEFT, SOUTH as BOTTOM
    # Rise of the ground over the first 300 m behind the water.
    dry = land > 0
    beach = dry & nd.binary_dilation(~dry, np.ones((3, 3)))
    rise = nd.maximum_filter(np.where(dry, land, 0), 7)
    j, i = np.nonzero(beach)
    keep = (j < NY*900) & (i < NX*900)
    j, i = j[keep], i[keep]
    grade = rise[j, i]/300.
    # Kinds of ground on that strip.
    data = (ROOT/"data/surface/ground.bin").read_bytes()
    magic, edge, west, south, wide, high, _ = struct.unpack_from("<4s6H", data)
    if magic != b"GK01":
        raise ValueError("Unsupported ground table")
    starts = np.frombuffer(data, "<u4", edge*high+1, 16)
    kinds = np.empty((edge*high, edge*wide), np.uint8)
    for k in range(edge*high):
        run = np.frombuffer(data, np.uint8, starts[k+1]-starts[k], starts[k]).reshape(-1, 2)
        kinds[k] = np.repeat(run[:, 0], run[:, 1].astype(int)+1)
    lon, lat = WEST+i/900, NORTH-j/900
    a = np.clip(((lat-south)*edge).astype(int), 0, edge*high-1)
    b = np.clip(((lon-west)*edge).astype(int), 0, edge*wide-1)
    field, forest, bare, marsh, built = range(5)
    kind = kinds[a, b]
    # A hill goes on below the water, less steep where sand and silt settle.
    slope = np.clip(SAND+.6*np.maximum(0., grade-.05), SAND, .3)
    slope[(kind == marsh) & (grade < .05)] = MUD
    slope[(kind == bare) & (grade < .12)] = SAND
    # Quays and reclaimed yards often count as bare ground. Along a built-up
    # shore the water ends at a wall, unless a beach is mapped there.
    town = nd.uniform_filter((kinds == built).astype(np.float32), 5)[a, b] > .3
    slope[((kind == built) | town) & (grade < .12)] = WALL
    total = np.zeros((H, W), np.float32)
    weight = np.zeros((H, W), np.float32)
    cell = (np.minimum(j*N//900, H-1), np.minimum(i*N//900, W-1))
    np.add.at(total, cell, np.log(slope).astype(np.float32))
    np.add.at(weight, cell, 1.)
    houses = np.zeros((H, W), np.float32)
    np.add.at(houses, cell, town.astype(np.float32))
    houses = nd.uniform_filter(houses, 7) > .5*nd.uniform_filter(weight, 7)
    say = {"land cover": len(slope)}
    # Mapped materials of the shore count for more: a pixel is 17 m across.
    pages = Reader(ROOT/"data/city/littoral.grid")
    per = pages.edge*pages.divisions//N
    n = pages.edge//per
    for y in range(pages.rows):
        for x in range(pages.columns):
            at = y*pages.columns+x
            if pages.offsets[at] == pages.offsets[at+1]:
                continue
            r = pages.read(x, y) > 127
            left = round((LEFT+x/pages.divisions-WEST)*N)
            top = round((NORTH-BOTTOM-(y+1)/pages.divisions)*N)
            if left < 0 or top < 0 or left+n > W or top+n > H:
                continue
            box = np.s_[top:top+n, left:left+n]
            count = lambda m: m.reshape(n, per, n, per).sum((1, 3)).astype(np.float32)
            sand, stone, silt = count(r[..., 0] & ~r[..., 1]), count(r[..., 1] & ~r[..., 0]), count(r[..., 0] & r[..., 1])
            # Stone is a mapped sea wall next to houses, and rock elsewhere.
            town = houses[box]
            for name, m, s in (("sand", sand, SAND), ("flat", silt, MUD), ("wall", stone*town, WALL), ("rock", stone*~town, ROCK)):
                m = np.minimum(m, 24.)
                total[box] += m*math.log(s)
                weight[box] += m
                say[name] = say.get(name, 0)+int((m > 0).sum())
    known = weight > 0
    # The coast lends its slope to the water in front of it, smoothly along
    # the shore, and the open sea keeps the slope of sand.
    soft = lambda v: nd.gaussian_filter(v, .8, mode="nearest")
    total, weight = soft(total), soft(weight)
    far, near = nd.distance_transform_edt(~known, return_indices=True)
    log = (total/np.maximum(weight, 1e-6))[near[0], near[1]]
    log = np.where(far < 6, log, math.log(SAND))
    return np.exp(log), far, say


def drainage(height, share, sea):
    """Receiver of every cell on the way to the sea or the edge of the map."""
    # Wide water lies lowest, so that a river keeps to its own bed and does
    # not leave through a ditch.
    broad = nd.uniform_filter(np.minimum(share, 1.), 3)
    level = height.astype(np.float32)-(20.+60.*broad)*(share > .02)
    receiver = np.full(H*W, -1, np.int64)
    done = sea.ravel().copy()
    rim = np.zeros((H, W), bool)
    rim[[0, -1]] = rim[:, [0, -1]] = True
    shore = nd.binary_dilation(sea, np.ones((3, 3))) & sea
    start = np.flatnonzero((shore | (rim & ~sea)).ravel())
    flat = level.ravel().tolist()
    heap = [(0. if done[k] else flat[k], int(k)) for k in start]
    done[start] = True
    heapq.heapify(heap)
    order = []
    around = [(-1, 0), (0, -1), (0, 1), (1, 0), (-1, -1), (-1, 1), (1, -1), (1, 1)]
    taken = done.tolist()
    give = receiver.tolist()
    push, pop = heapq.heappush, heapq.heappop
    while heap:
        z, k = pop(heap)
        order.append(k)
        j, i = divmod(k, W)
        for dj, di in around:
            a, b = j+dj, i+di
            if 0 <= a < H and 0 <= b < W:
                q = a*W+b
                if not taken[q]:
                    taken[q] = True
                    give[q] = k
                    push(heap, (max(z, flat[q]), q))
    return np.array(give), np.array(order)


def solve(matrix, right, parts):
    """Direct solution, one connected body of water after another."""
    out = np.zeros(right.shape)
    order = np.argsort(parts, kind="stable")
    cut = np.flatnonzero(np.diff(parts[order]))+1
    groups = np.split(order, cut)
    small = [g for g in groups if len(g) < 20000]
    batches, now, size = [], [], 0
    for g in small:
        now.append(g)
        size += len(g)
        if size > 60000:
            batches.append(np.concatenate(now))
            now, size = [], 0
    if now:
        batches.append(np.concatenate(now))
    batches += [g for g in groups if len(g) >= 20000]
    for g in batches:
        block = matrix[g][:, g].tocsc()
        out[g] = splu(block, permc_spec="MMD_AT_PLUS_A", options=dict(SymmetricMode=True),
                      diag_pivot_thresh=0.).solve(right[g])
    return out


def among_water(value, water, size=5):
    """Mean of a cell value over the water near by. Land does not dilute it."""
    weight = nd.uniform_filter(water.astype(np.float32), size)
    total = nd.uniform_filter(np.where(water, value, 0.).astype(np.float32), size)
    return np.where(water, total/np.maximum(weight, 1e-6), 0.)


def open_sea(sea):
    """Sea at least three cells wide, with its ragged shore. A creek is not."""
    block = np.ones((3, 3), bool)
    return sea & nd.binary_dilation(nd.binary_opening(sea, block), block)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--cache", type=Path, required=True)
    cli.add_argument("--jobs", type=int, default=6)
    args = cli.parse_args()
    began = time.time()
    say = lambda *a: print(f"{time.time()-began:6.1f}", *a, flush=True)
    land = elevation(args.jobs)
    share, inland, east, south = wet_cells(land)
    lat = NORTH-(np.arange(H)+.5)/N
    dx = (111_320.*np.cos(np.radians(lat))/N)[:, None]
    area = np.broadcast_to(dx*DY, (H, W))
    at = lambda n: np.minimum(((np.arange(n)+.5)/N*900+.5).astype(int), 900*n//N)
    height = land[at(H)][:, at(W)]
    sea = (share > .5) & (inland < .25) & (height <= 0)
    say("water share", round(float(share.mean()), 4), "sea", int(sea.sum()), "inland", int((inland > .02).sum()))

    # Bridges, weirs and dams cut the mapped water by less than two cells. The
    # river goes on below them.
    trace = 1
    hidden = nd.binary_closing(share > .35, np.ones((5, 5)), border_value=0) & (share <= .35)
    share = np.where(hidden, np.maximum(share, .36), share)
    wet = share > .05
    east[:, :-1] = np.where(wet[:, :-1] & wet[:, 1:], np.maximum(east[:, :-1], trace), east[:, :-1])
    south[:-1] = np.where(wet[:-1] & wet[1:], np.maximum(south[:-1], trace), south[:-1])
    receiver, order = drainage(height, share, sea)
    say("drainage", len(order))
    lon = WEST+(np.arange(W)+.5)/N
    taiwan = (lon[None, :] > 119.9) & (lat[:, None] < 25.4)
    gain = (np.where(taiwan, RUNOFF_TAIWAN, RUNOFF)*area*~sea).ravel()
    ground = nd.uniform_filter(np.maximum(height, 0).astype(np.float32), 3)
    rise, run = np.gradient(ground)
    slope = nd.uniform_filter(np.hypot(rise/DY, run/dx), 5)
    load = gain*(np.clip(slope/HILLS, PLAIN, 1.)*np.where(taiwan & (slope > HILLS), TAIWAN, 1.)).ravel()
    for name, (a, o, q) in INFLOW.items():
        # The widest water on a strip along the edge, 15 km either way.
        j, i = int((NORTH-a)*N), int((o-WEST)*N)
        top, left = max(0, j-(70 if i < 70 else 12)), max(0, i-(12 if i < 70 else 70))
        window = share[top:j+(71 if i < 70 else 13), left:i+(13 if i < 70 else 71)]
        open_ = nd.uniform_filter(window, 3)
        if open_.max() < .1:
            # A gorge too narrow for the map still has the lowest ground.
            open_ = -height[top:j+(71 if i < 70 else 13), left:i+(13 if i < 70 else 71)].astype(float)
        dj, di = np.unravel_index(np.argmax(open_), window.shape)
        say("inflow", name, round(NORTH-(top+dj)/N, 3), round(WEST+(left+di)/N, 3), round(float(window[dj, di]), 2))
        gain[(top+dj)*W+left+di] += q
        load[(top+dj)*W+left+di] += q
    flux, mud = gain.copy().tolist(), load.copy().tolist()
    give = receiver.tolist()
    for k in reversed(order.tolist()):
        if give[k] >= 0:
            flux[give[k]] += flux[k]
            mud[give[k]] += mud[k]
    flux, mud = np.array(flux), np.array(mud)
    say("largest discharge m3/s", [round(v) for v in np.sort(flux)[-3:]])

    reach = np.maximum(nd.distance_transform_edt(share > .5, sampling=(DY, float(dx.mean())))-.5*DY,
                       .5*share*DY)
    offshore = nd.distance_transform_edt(sea, sampling=(DY, float(dx.mean())))
    body = (share > .02) & ((east > 0) | (np.roll(east, 1, 1) > 0) | (south > 0) | (np.roll(south, 1, 0) > 0))
    domain = body & (offshore < SHELF)
    ocean = ocean_depth(args.cache)
    # Depth of a channel from its discharge, Leopold and Maddock type.
    stream = np.where(body, flux.reshape(H, W), 0.)
    near = nd.maximum_filter(stream, 7)
    wide = nd.maximum_filter(near, 19)
    stream = np.where(reach > 600., wide, near)
    bed = np.clip(.27*np.maximum(stream, .05)**.39, .5, 20.)
    bed = np.maximum(bed, np.minimum(25., .022*np.maximum(0., nd.maximum_filter(reach, 5)-250.))*(inland > .3))
    shelf = np.maximum(np.minimum(ocean, .8+.03*offshore), np.minimum(6., .7+.0025*offshore))
    # The two scales meet smoothly in the estuaries.
    salt = nd.uniform_filter(sea.astype(np.float32), 9)
    depth = np.where(share > .02, bed*(1-salt)+shelf*salt, shelf)
    depth = np.where(sea & (offshore > SHELF), np.maximum(ocean, 3.), depth)
    shore = graded(land)
    bank, coast, kinds = coast_slope(shore, sea, dx)
    say("coast", kinds, "slope p5, 50, 95", np.round(np.percentile(bank[sea & (coast < 2)], [5, 50, 95]), 3))
    # Ships lie at a wall, and a cliff goes on under water: the 200 m table
    # must leave room for that next to the coast.
    foot = np.minimum(BERTH, bank*.5*DY)*(bank > .05)
    depth = np.where(sea & (coast < 2) & (salt > .3), np.maximum(depth, foot), depth)
    depth, count = around_islets(shore, sea, depth, dx)
    say("cells at islets", count)

    index = np.full(H*W, -1, np.int64)
    cells = np.flatnonzero(domain)
    index[cells] = np.arange(len(cells))
    n = len(cells)
    d = depth.ravel()
    links = []
    for pairs, step, ratio in ((east, 1, DY/dx), (south, W, dx/DY)):
        g = (pairs/float(SUB)*ratio).ravel()
        a = np.flatnonzero((pairs.ravel() > 0) & domain.ravel())
        a = a[a+step < H*W]
        a = a[index[a+step] >= 0]
        links.append((index[a], index[a+step], g[a]*.5*(d[a]+d[a+step])))
    # A narrow channel may touch its next cell only at a corner.
    a = cells[receiver[cells] >= 0]
    step = np.abs(receiver[a]-a)
    a = a[((step == W-1) | (step == W+1)) & (index[receiver[a]] >= 0)]
    links.append((index[a], index[receiver[a]], trace/SUB*.5*(d[a]+d[receiver[a]])))
    first = np.concatenate([v[0] for v in links])
    second = np.concatenate([v[1] for v in links])
    g = np.concatenate([v[2] for v in links])
    outer = (domain & (offshore > SHELF-1.5*DY)).ravel()[cells]
    _, parts = connected_components(sp.coo_matrix((np.ones(len(g)), (first, second)), (n, n)), directed=False)
    say("domain", n, "bodies", parts.max()+1, "largest", int(np.bincount(parts).max()))

    # Water crosses from cell to cell of the drainage. Inside one body the
    # pressure field carries it, everywhere else it enters or leaves there.
    source = np.zeros(n)
    k = order
    to = receiver[k]
    inside = to >= 0
    k, to = k[inside], to[inside]
    ik, it = index[k], index[to]
    same = (ik >= 0) & (it >= 0)
    same[same] = parts[ik[same]] == parts[it[same]]
    np.add.at(source, it[(it >= 0) & ~same], flux[k[(it >= 0) & ~same]])
    # Silt of the water that comes in over land, as a share of that water.
    brought, water = load[cells].copy(), gain[cells].copy()
    np.add.at(brought, it[(it >= 0) & ~same], mud[k[(it >= 0) & ~same]])
    np.add.at(water, it[(it >= 0) & ~same], flux[k[(it >= 0) & ~same]])
    np.add.at(source, ik[(ik >= 0) & ~same], -flux[k[(ik >= 0) & ~same]])
    # A path that cuts a corner over land comes back to the same water. The
    # river takes that share through its own bed.
    away = k[(ik >= 0) & (it < 0)]
    spot = receiver[away]
    walking = np.ones(len(away), bool)
    for _ in range(20000):
        walking &= spot >= 0
        walking[walking] = index[spot[walking]] < 0
        if not walking.any():
            break
        spot[walking] = receiver[spot[walking]]
    back = spot >= 0
    a, b = index[away[back]], index[spot[back]]
    kept = (b >= 0) & (parts[a] == parts[b])
    np.add.at(source, a[kept], flux[away[back][kept]])
    np.add.at(source, b[kept], -flux[away[back][kept]])
    for end in (a[kept], b[kept]):
        np.add.at(brought, end, mud[away[back][kept]])
        np.add.at(water, end, flux[away[back][kept]])
    brought /= np.maximum(water, 1e-12)
    say("paths that return", int(kept.sum()))
    source += gain[cells]
    leaves = (receiver[cells] < 0) & ~sea.ravel()[cells]
    source[leaves] -= flux[cells[leaves]]
    held = np.zeros(parts.max()+1, bool)
    held[parts[outer]] = True
    balance = np.bincount(parts, source)
    # A lagoon below sea level has no mapped way out. It drains where it is
    # widest.
    for part in np.flatnonzero(~held & (np.abs(balance) > 1e-3)):
        mine = np.flatnonzero(parts == part) if np.abs(balance[part]) > 5. else None
        if mine is None:
            continue
        outer[mine[np.argmax(offshore.ravel()[cells[mine]])]] = True
        held[part] = True
        say("closed water", len(mine), "cells", round(float(balance[part]), 1), "m3/s")
    source -= np.where(held[parts], 0., balance[parts]/np.bincount(parts)[parts])

    diagonal = np.bincount(first, g, n)+np.bincount(second, g, n)
    lap = sp.coo_matrix((np.r_[-g, -g, diagonal*(1+1e-9)+1e-9+np.where(outer, 1e6, 0.)],
                         (np.r_[first, second, np.arange(n)], np.r_[second, first, np.arange(n)])), (n, n)).tocsr()
    head = solve(lap, source, parts)
    flow = g*(head[first]-head[second])
    say("flow")
    mid = np.zeros((2, n))
    count = [len(links[0][0]), len(links[1][0])]
    for axis, part in enumerate((slice(0, count[0]), slice(count[0], count[0]+count[1]))):
        for end in (first, second):
            np.add.at(mid[axis], end[part], .5*flow[part])
    wet = share.ravel()[cells]
    # The open width across the flow is the square root of the wet share.
    width = np.sqrt(np.maximum(wet, .01))
    lane = np.broadcast_to(dx, (H, W)).ravel()[cells]
    speed_e = mid[0]/(DY*width*d[cells])
    speed_n = -mid[1]/(lane*width*d[cells])
    pace = np.hypot(speed_e, speed_n)
    limit = np.minimum(1., 3.5/np.maximum(pace, 1e-9))
    speed_e, speed_n, pace = speed_e*limit, speed_n*limit, pace*limit
    # A narrow pond or ditch stands as deep as a wide one. Only moving water
    # takes its depth from the discharge. The survey calls one cell of a tidal
    # creek sea and the next one river, so both measures are shares of the
    # water around and not a choice for each cell.
    idle = np.zeros(H*W, np.float32)
    idle[cells] = np.clip(2.-pace/IDLE, 0., 1.)
    broad = open_sea(sea)
    still = among_water(idle.reshape(H, W), domain)*(1.-among_water(broad, domain | sea))
    depth = np.where(domain, depth+still*np.maximum(0., POND-depth), depth)
    say("standing water", int((still > .5).sum()), "cells")
    say("speed m/s median, p95, max", np.round(np.percentile(pace, [50, 95, 100]), 3))

    # Upwind advection with mixing. Rows balance what a cell gains and loses.
    down = np.maximum(flow, 0.)
    up = np.maximum(-flow, 0.)
    tidal = salt.ravel()[cells]
    mix = g*(MIXING+(TIDAL_MIXING-MIXING)*.5*(tidal[first]+tidal[second]))
    enters = np.maximum(source, 0.)
    loss = np.bincount(second, down+mix, n)+np.bincount(first, up+mix, n)
    rows = np.r_[second, first]
    cols = np.r_[first, second]
    vals = np.r_[-(down+mix), -(up+mix)]
    tracers = []
    still = np.clip(1.-(pace/.3)**2, 0., 1.)*SETTLING*(area.ravel()[cells]*wet)
    for sink, carried in ((0., 1.), (still, brought)):
        keep = loss+enters+sink+1e-6+np.where(outer, 1e9, 0.)
        m = sp.coo_matrix((np.r_[vals, keep], (np.r_[rows, np.arange(n)], np.r_[cols, np.arange(n)])), (n, n)).tocsr()
        c = solve(m, (enters+1e-6*~held[parts])*carried, parts)
        tracers.append(np.clip(c, 0., 1.))
    fresh, silt = tracers
    fresh[~held[parts]] = 1.
    say("tracers", "fresh", np.round(np.percentile(fresh, [5, 50, 95]), 2), "silt", np.round(np.percentile(silt, [5, 50, 95]), 2))

    planes = np.zeros((6, H, W), np.float32)
    for plane, value in zip((0, 1, 4, 5), (speed_e, speed_n, fresh, silt)):
        planes[plane].ravel()[cells] = value
    # Neighbouring dry cells repeat the nearest water, so that a filtered
    # lookup close to the bank reads the river and not the field.
    far, near = nd.distance_transform_edt(~domain & ~(sea & (offshore >= SHELF)), return_indices=True)
    spread = (far > 0) & (far < 7)
    for plane in (0, 1, 4, 5):
        planes[plane][spread] = planes[plane][near[0][spread], near[1][spread]]
    depth[spread] = depth[near[0][spread], near[1][spread]]
    # The widest open water within 2 km. Waves reach an open beach from there,
    # while a pond or a dock stays as small as it is.
    room = nd.maximum_filter(np.where(domain | sea, reach, 0.), 21)
    room[spread] = room[near[0][spread], near[1][spread]]
    stirred = among_water(broad | (planes[4] < .5), domain | sea)
    stirred[spread] = stirred[near[0][spread], near[1][spread]]
    planes[5] = np.maximum(planes[5], .12*np.exp(-depth/4.)*stirred)
    dry = (far >= 7)
    depth[dry], room[dry] = 0., 0.
    code = np.empty((7, H, W), np.uint8)
    for p in (0, 1):
        code[p] = np.rint(128+127*np.sign(planes[p])*np.sqrt(np.minimum(1., np.abs(planes[p])/SPEED)))
    code[2] = np.rint(255*np.log1p(np.clip(depth, 0, DEPTH)/.5)/math.log1p(DEPTH/.5))
    code[3] = np.rint(255*np.log1p(np.clip(room, 0, REACH)/10.)/math.log1p(REACH/10.))
    code[4] = np.rint(255*planes[4])
    # Clear water needs the finer steps.
    code[5] = np.rint(255*np.sqrt(np.clip(planes[5], 0, 1)))
    code[5][dry] = 0
    low, top = SLOPES
    code[6] = np.rint(255*np.log(np.clip(bank, low, top)/low)/math.log(top/low))
    code[6] = np.minimum(255, code[6].astype(int)//3*3+1)
    code[6][dry | (coast >= 6)] = np.rint(255*math.log(SAND/low)/math.log(top/low))
    # Coarser steps where nobody can tell, for longer runs of equal values.
    for p in (0, 1):
        code[p][np.abs(planes[p]) < .012] = 128
    code[2] = np.where(depth > 35., code[2]//3*3+1, code[2])
    code[3] = np.minimum(code[3].astype(int)//6*6+3, 255)*(code[3] > 0)
    code[4] = np.minimum(255, (code[4].astype(int)+2)//4*4)
    code[5] = np.minimum(255, (code[5].astype(int)+1)//2*2)
    blobs = []
    for j in range(NY):
        for i in range(NX):
            flat = code[:, j*N:(j+1)*N, i*N:(i+1)*N].reshape(7*N, N)
            out = bytearray()
            for row in flat:
                cut = np.flatnonzero(np.r_[True, row[1:] != row[:-1]])
                run = np.diff(np.r_[cut, N])
                for v, m in zip(row[cut].tolist(), run.tolist()):
                    while m > 0:
                        out += bytes((v, min(m, 256)-1))
                        m -= 256
            blobs.append(bytes(out))
    base = 20+4*(len(blobs)+1)
    offsets = np.cumsum([base]+[len(b) for b in blobs])
    with TARGET.open("wb") as f:
        f.write(struct.pack("<4s8H", b"WB01", WEST, NORTH, NX, NY, N, 7, 0, 0))
        f.write(offsets.astype("<u4").tobytes())
        for b in blobs:
            f.write(b)
    np.savez_compressed(args.cache/"waters.npz", code=code, share=np.rint(share*100).astype(np.uint8), flux=flux.reshape(H, W).astype(np.float32))
    say("written", TARGET.stat().st_size)


if __name__ == "__main__":
    main()
