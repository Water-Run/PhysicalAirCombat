# SPDX-License-Identifier: GPL-3.0-or-later
"""Wall area that buildings turn to the sun, per area of ground, for the whole map.

    python tools/city_shade.py [--city data/city] [--check KEY...]

Cast shadows end a few kilometres from the camera. Farther out streets would lie
in full sun and darken in one step on the way in. Buildings that stand
independently of each other leave the part exp(-L / tan(sun elevation)) of the
ground in the sun, where L is their mean width across the sun times their height,
summed per area of ground. A box of w by d is 2 (w + d) / pi wide on average over
all bearings. Nothing in this is fitted. --check traces the shadow of every box
in a square kilometre and prints it beside the formula.
"""
import argparse
import json
from pathlib import Path
import struct
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
# The same bounds and scale are in native/shaders/town_shade.gdshaderinc and
# native/atmosphere.gd.
WEST, NORTH, WIDTH, HEIGHT = 112., 29.25, 13., 8.
CELLS = 400      # per degree
FULL = 4.        # wall area per ground area at the value 255, stored as a square root


def blocks(path):
    raw = path.read_bytes()
    tag, n, lon, lat, east, north = struct.unpack("<4sI4d", raw[:40])
    if tag != b"BL01" or len(raw) != 40+40*n:
        raise ValueError(f"not a block table: {path}")
    return (lon, lat, east, north), np.frombuffer(raw, "<f4", offset=40).reshape(-1, 10)


def faces(row):
    """Mean area across the sun of every box, in square metres."""
    return 2/np.pi*(row[:, 3]+row[:, 5])*np.maximum(0., row[:, 4])


def band(row):
    """Distance class of a box, as tools/metro_batches.py sorts them. 0 goes first."""
    return np.where(row[:, 9] == 3, 3, np.where(row[:, 9] != 1, 4,
                    np.where((row[:, 4] > 28.) | (row[:, 8] < .093), 2,
                             np.where((row[:, 4] > 14.) | (row[:, 8] < .231), 1, 0))))


def gather(city):
    """Walls per ground of all boxes, and of the two classes that end first."""
    h, w = int(HEIGHT*CELLS), int(WIDTH*CELLS)
    total = np.zeros((3, h*w))
    count = 0
    for path in sorted(city.glob("*.blocks")):
        (lon, lat, east, north), row = blocks(path)
        u = (lon+row[:, 0]/east-WEST)*CELLS-.5
        v = (NORTH-lat+row[:, 1]/north)*CELLS-.5
        a = faces(row).astype(float)
        kind = band(row)
        i, j = np.floor(u).astype(int), np.floor(v).astype(int)
        fu, fv = u-i, v-j
        # Shared among the four nearest cells, as the sampler reads them back.
        for di, dj, part in ((0, 0, (1-fu)*(1-fv)), (1, 0, fu*(1-fv)), (0, 1, (1-fu)*fv), (1, 1, fu*fv)):
            x, y = i+di, j+dj
            ok = (x >= 0) & (x < w) & (y >= 0) & (y < h)
            total[0] += np.bincount(y[ok]*w+x[ok], (a*part)[ok], h*w)
            for k in 0, 1:
                one = ok & (kind == k)
                total[k+1] += np.bincount(y[one]*w+x[one], (a*part)[one], h*w)
        count += len(row)
    lat = NORTH-(np.arange(h)+.5)/CELLS
    cell = (111320./CELLS)**2*np.cos(np.radians(lat))
    return total.reshape(3, h, w)/cell[:, None], count


def hull(p):
    p = p[np.lexsort((p[:, 1], p[:, 0]))]

    def half(points):
        out = []
        for q in points:
            while len(out) > 1 and (out[-1][0]-out[-2][0])*(q[1]-out[-2][1])-(out[-1][1]-out[-2][1])*(q[0]-out[-2][0]) <= 0:
                out.pop()
            out.append(q)
        return out[:-1]
    return np.array(half(p)+half(p[::-1]))


def paint(image, shape, step):
    lo = np.maximum(0, np.floor(shape.min(0)/step).astype(int))
    hi = np.minimum(image.shape[::-1], np.ceil(shape.max(0)/step).astype(int)+1)
    if (hi <= lo).any():
        return
    x, z = np.meshgrid((np.arange(lo[0], hi[0])+.5)*step, (np.arange(lo[1], hi[1])+.5)*step)
    inside = np.ones(x.shape, bool)
    for a, b in zip(shape, np.roll(shape, -1, 0)):
        inside &= (b[0]-a[0])*(z-a[1])-(b[1]-a[1])*(x-a[0]) >= 0
    image[lo[1]:hi[1], lo[0]:hi[0]] |= inside


def trace(row, place, elevation, azimuth, step=2., rim=600.):
    """Part of the open ground of one square kilometre that lies in the sun."""
    size = int((1000+2*rim)/step)
    roof, shade = np.zeros((size, size), bool), np.zeros((size, size), bool)
    away = np.array([-np.sin(azimuth), np.cos(azimuth)])/np.tan(elevation)
    near = (abs(row[:, 0]-place[0]-500) < 500+rim) & (abs(row[:, 1]-place[1]-500) < 500+rim)
    for x, z, w, tall, d, turn in row[near][:, (0, 1, 3, 4, 5, 6)]:
        c, s = np.cos(turn), np.sin(turn)
        q = np.array([[-w, -d], [w, -d], [w, d], [-w, d]])*.5@np.array([[c, s], [-s, c]])
        q += [x-place[0]+rim, z-place[1]+rim]
        paint(roof, hull(q), step)
        paint(shade, hull(np.vstack([q, q+away*max(0., tall)])), step)
    k = int(rim/step)
    roof, shade = roof[k:-k, k:-k], shade[k:-k, k:-k]
    return 1-(shade & ~roof).sum()/(~roof).sum()


def check(city, keys):
    worst = 0.
    for key in keys:
        _, row = blocks(city/(key+".blocks"))
        cell = np.floor(row[:, (0, 1)]/1000).astype(int)
        places, count = np.unique(cell, axis=0, return_counts=True)
        for place in places[np.argsort(-count)[[0, min(40, len(count)-1)]]]*1000.:
            here = (row[:, (0, 1)] >= place).all(1) & (row[:, (0, 1)] < place+1000).all(1)
            walls = faces(row[here]).sum()/1e6
            for deg in (15, 25, 40, 60):
                real = np.mean([trace(row, place, np.radians(deg), np.radians(a)) for a in (100, 160, 230)])
                mean = np.exp(-walls/np.tan(np.radians(deg)))
                worst = max(worst, abs(real-mean))
                print(f"{key:14s} {here.sum():5d} boxes, walls {walls:.3f}, sun {deg:2d} deg: traced {real:.3f} formula {mean:.3f}")
    print(f"largest difference {worst:.3f}")
    return worst


def main():
    cli = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    cli.add_argument("--city", type=Path, default=ROOT/"data/city")
    cli.add_argument("--output", type=Path, default=ROOT/"data/surface/city-shade.webp")
    cli.add_argument("--check", nargs="*")
    args = cli.parse_args()
    if args.check is not None:
        raise SystemExit(check(args.city, args.check or ("fuzhou", "changle")) > .05)
    from PIL import Image
    walls, count = gather(args.city)
    image = np.round(255*np.sqrt(np.clip(walls/FULL, 0, 1))).astype(np.uint8)
    Image.fromarray(np.moveaxis(image, 0, 2)).save(args.output, lossless=True, method=6)
    print(json.dumps(dict(boxes=count, cells=int((image[0] > 0).sum()), largest=[round(float(v.max()), 3) for v in walls],
                          bytes=args.output.stat().st_size)))


if __name__ == "__main__":
    main()
