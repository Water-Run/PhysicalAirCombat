# SPDX-License-Identifier: GPL-3.0-or-later
"""Seat the installed city on the ground again after the terrain atlas changed.

python tools/city_regrade.py --before OLD.acd [--city DIR]
python tools/city_regrade.py --check [--runways ID...]

Buildings, roads, lamps and railways store the height of the ground they were
fitted to. A new runway grade leaves them floating or buried unless each moves
by the same amount. A deck keeps its own level once it stands two metres clear
of the ground: only the ground recorded below it changes. Between one and two
metres the two rules blend, so a ramp stays joined at both ends.

After any change to a runway in airfields.json:

  1. Keep a copy of data/terrain/strait.acd and run bake_terrain.py.
  2. Run this tool with --before and that copy. It is not repeatable: a second
     run would move everything twice, so it refuses ground that already fits.
  3. Run it with --check. It lists the largest gap of every layer around each
     runway and fails when one is above its limit.
"""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import struct
import zlib

import numpy as np
from scipy.spatial import cKDTree

import civic_geometry
import grade_blocks
import metro_batches
import shards
from road_corridors import SX, SZ

CITY, ATLAS = civic_geometry.CITY, civic_geometry.ATLAS
RAILS = 4000.
LAMPS = 2400.
# Arc length separates roads that cross at one place.
ARC = 100.


class Change:
    """Rise of the ground from one atlas to the next, in metres."""
    def __init__(self, before, after):
        self.pages = {}
        old, new = before.read_bytes(), after.read_bytes()
        head = struct.unpack_from("<4s6H", old)
        if head != struct.unpack_from("<4s6H", new):
            raise ValueError("The atlases cover different areas")
        _, west, south, nx, ny, _, _ = head
        for k in range(nx*ny):
            a, b = (raw[slice(*struct.unpack_from("<II", raw, 16+4*k))] for raw in (old, new))
            if a != b:
                lat, lon = south+k//nx, west+k % nx
                self.pages[lat, lon] = (self.read(after, lat, lon).astype(float)-self.read(before, lat, lon))

    @staticmethod
    def read(path, lat, lon):
        civic_geometry.ATLAS = path
        civic_geometry.tile.cache_clear()
        try:
            return civic_geometry.tile(lat, lon)
        finally:
            civic_geometry.ATLAS = ATLAS
            civic_geometry.tile.cache_clear()

    def boxes(self):
        """South, west, north and east of the changed ground in each page."""
        for (lat, lon), d in self.pages.items():
            y, x = np.nonzero(d)
            n = len(d)-1
            if len(y):
                yield lat+(y.min()-1)/n, lon+(x.min()-1)/n, lat+(y.max()+1)/n, lon+(x.max()+1)/n

    def __call__(self, lat, lon):
        lat, lon = np.atleast_1d(np.asarray(lat, float)), np.atleast_1d(np.asarray(lon, float))
        out = np.zeros(len(lat))
        row, column = np.floor(lat).astype(int), np.floor(lon).astype(int)
        for (south, west), d in self.pages.items():
            s = np.flatnonzero((row == south) & (column == west))
            n = len(d)-1
            x, z = (lon[s]-west)*n, (lat[s]-south)*n
            i, j = np.minimum(x.astype(int), n-1), np.minimum(z.astype(int), n-1)
            a, b = x-i, z-j
            out[s] = (1-b)*((1-a)*d[j, i]+a*d[j, i+1])+b*((1-a)*d[j+1, i]+a*d[j+1, i+1])
        return out


class Ground:
    """The installed surface as the game reads it, without the small islands."""
    def __init__(self, city):
        raw = (city/"shore-grades.bin").read_bytes()
        tag, self.west, self.south, nx, _, self.r, _ = struct.unpack_from("<4s5HI", raw)
        if tag != b"SG01":
            raise ValueError("Unknown shore grades")
        self.grades = np.frombuffer(raw, [("id", "<u4"), ("before", "i1"), ("after", "u1")], offset=18)
        self.y, self.x = np.divmod(self.grades["id"].astype(int), nx*self.r+1)
        self.pages = {}

    def page(self, lat, lon):
        if (lat, lon) not in self.pages:
            h = civic_geometry.tile(lat, lon).astype(float)
            sea = h <= 0.
            i, j = self.x-(lon-self.west)*self.r, self.y-(lat-self.south)*self.r
            s = (i >= 0) & (i <= self.r) & (j >= 0) & (j <= self.r)
            h[j[s], i[s]] = self.grades["after"][s]
            self.pages[lat, lon] = h, sea
        return self.pages[lat, lon]

    def __call__(self, lat, lon):
        """Height, and whether the cell touches the original sea."""
        lat, lon = np.atleast_1d(np.asarray(lat, float)), np.atleast_1d(np.asarray(lon, float))
        out, coast = np.zeros(len(lat)), np.zeros(len(lat), bool)
        row, column = np.floor(lat).astype(int), np.floor(lon).astype(int)
        for south, west in np.unique(np.column_stack((row, column)), axis=0):
            s = np.flatnonzero((row == south) & (column == west))
            h, sea = self.page(int(south), int(west))
            n = len(h)-1
            x, z = (lon[s]-west)*n, (lat[s]-south)*n
            i, j = np.minimum(x.astype(int), n-1), np.minimum(z.astype(int), n-1)
            a, b = x-i, z-j
            out[s] = (1-b)*((1-a)*h[j, i]+a*h[j, i+1])+b*((1-a)*h[j+1, i]+a*h[j+1, i+1])
            coast[s] = sea[j, i] | sea[j, i+1] | sea[j+1, i] | sea[j+1, i+1]
        return np.maximum(0., out), coast


class Lines:
    """Centre lines of the roads of several districts, on the common origin of the lamps."""
    def __init__(self):
        self.rows = []

    def add(self, stations, lon, lat, east, north):
        x, z = (lon-119.+stations[:, 0]/east)*SX, (26.-lat+stations[:, 1]/north)*SZ
        a = np.column_stack((x, z, stations[:, 4]))
        n = len(a)//2
        self.rows.append(np.column_stack((a[:n], a[n:])))

    def finish(self):
        self.rows = np.concatenate(self.rows) if self.rows else np.zeros((0, 6))
        self.tree = cKDTree((self.rows[:, :2]+self.rows[:, 3:5])*.5) if len(self.rows) else None
        return self

    def locate(self, x, z, floor):
        """Index of the road whose recorded ground a lamp was given, position along it and the difference."""
        best, along, error = np.full(len(x), -1), np.zeros(len(x)), np.full(len(x), np.inf)
        if self.tree is None:
            return best, along, error
        at = np.column_stack((x, z))
        ids = self.tree.query(at, k=min(48, len(self.rows)), distance_upper_bound=150., workers=2)[1].reshape(len(x), -1)
        for k in range(ids.shape[1]):
            i = np.flatnonzero(ids[:, k] < len(self.rows))
            r = self.rows[ids[i, k]]
            d = r[:, 3:5]-r[:, :2]
            t = ((at[i]-r[:, :2])*d).sum(1)/np.maximum(1e-6, (d*d).sum(1))
            side = np.abs((at[i, 0]-r[:, 0])*d[:, 1]-(at[i, 1]-r[:, 1])*d[:, 0])/np.maximum(1e-3, np.hypot(*d.T))
            gap = np.abs(floor[i]-r[:, 2]*(1.-t)-r[:, 5]*t)
            use = (t > -.05) & (t < 1.05) & (side < 20.) & (gap < error[i])
            best[i[use]], along[i[use]], error[i[use]] = ids[i[use], k], t[use], gap[use]
        return best, along, error


def follow(rise):
    """Share of the ground's movement taken by something this far above it."""
    return np.clip(2.-rise, 0., 1.)


def road_pages(raw):
    at = 8
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        head = struct.unpack_from("<ii4I", raw, at)
        packed = raw[at+24:at+24+head[5]]
        yield head, bytearray(zlib.decompress(packed)), packed
        at += 24+head[5]


def road_stations(v, uv, u):
    """Centre, arc length, height above ground and recorded ground at both ends of each quad."""
    v, uv, u = v.astype(float), uv.astype(float), u.astype(float)
    return np.concatenate([np.column_stack(((v[:, a]+v[:, b])[:, ::2]*.5, uv[:, a, 1], v[:, a, 1]-u[:, a, 1], u[:, a, 1])) for a, b in ((0, 1), (3, 2))])


def district(city, key, change, count, before, after):
    path = city/(key+".blocks")
    header = path.read_bytes()[:40]
    _, boxes, lon, lat, east, north = struct.unpack("<4sI4d", header)
    # Everything is worked out before the first file is written.
    ready = {}

    def move(x, z):
        return change(lat-np.asarray(z, float)/north, lon+np.asarray(x, float)/east)

    # Tops first: sides, soffits, contact spans and boxes follow the deck above them.
    # A road stores one height for its whole width, that of its centre line.
    pages, stations = [], []
    raw = (city/(key+".roads")).read_bytes()
    for head, body, packed in road_pages(raw):
        q = np.frombuffer(body, "<f4", head[2]*10)
        n = head[2]
        v, uv, u = q[:3*n].reshape(-1, 4, 3), q[6*n:8*n].reshape(-1, 4, 2), q[8*n:].reshape(-1, 4, 2)
        top = u[:, 0, 0] > 0.
        pages.append((head, body, packed, v, uv, u, top))
        stations.append(road_stations(v[top], uv[top], u[top]))
    stations = np.concatenate(stations)
    drop = move(stations[:, 0], stations[:, 1])
    at = 0
    for *_, top in pages:
        n = 2*int(top.sum())
        if n:
            before.add(stations[at:at+n], lon, lat, east, north)
            moved = stations[at:at+n].copy()
            moved[:, 4] += drop[at:at+n]
            after.add(moved, lon, lat, east, north)
        at += n
    near = cKDTree(stations[:, :3]*(1., 1., ARC))
    plan = cKDTree(stations[:, :2])

    def follow_deck(tree, at):
        """Movement of the deck and of the ground at the closest road station."""
        gap, i = tree.query(at, distance_upper_bound=30.)
        found = np.isfinite(gap)
        i = np.minimum(i, len(stations)-1)
        return np.where(found, drop[i]*follow(stations[i, 3]), 0.), np.where(found, drop[i], 0.)

    out = bytearray(raw[:8])
    dirty = False
    for head, body, packed, v, uv, u, top in pages:
        s = np.flatnonzero(np.any(move(v[:, :, 0].ravel(), v[:, :, 2].ravel()).reshape(-1, 4) != 0., axis=1))
        if len(s):
            at = np.empty((len(s), 4, 3))
            at[:, :, :2], at[:, :, 2] = v[s][:, :, ::2], uv[s][:, :, 1]*ARC
            flat = np.flatnonzero(top[s])
            for pair in ((0, 1), (3, 2)):
                at[np.ix_(flat, pair)] = at[np.ix_(flat, pair)].mean(1, keepdims=True)
            deck, floor = follow_deck(near, at.reshape(-1, 3))
            v[s, :, 1] += deck.reshape(-1, 4)
            u[s, :, 1] += floor.reshape(-1, 4)
            packed = zlib.compress(body, 5)
            count["road faces"] += len(s)
            dirty = True
        out += struct.pack("<ii4I", *head[:5], len(packed))+packed
    if dirty:
        ready["roads"] = out

    spans = bytearray((city/(key+".spans")).read_bytes())
    m = struct.unpack_from("<I", spans, 4)[0]
    if m:
        rows = np.frombuffer(spans, "<f4", m*25, 8).reshape(m, 25)
        p = rows[:, :24].reshape(-1, 4, 3)
        centre = p.mean(1)
        s = np.flatnonzero(move(centre[:, 0], centre[:, 2]))
        if len(s):
            p[s, :, 1] += follow_deck(plan, centre[s][:, ::2])[0][:, None]
            rows[:, :24] = p.reshape(m, 24)
            ready["spans"] = spans
            count["span ends"] += len(s)

    rows = np.fromfile(path, "<f4", offset=40).reshape(boxes, 10)
    d = move(rows[:, 0], rows[:, 1])
    s = np.flatnonzero(d)
    walls = []
    if len(s):
        house, solid = s[rows[s, 9] < 2.], s[rows[s, 9] >= 2.]
        rows[house, 2] += d[house]
        rows[solid, 2] += follow_deck(plan, rows[solid, :2].astype(float))[0]
        ready["blocks"] = header+rows.tobytes()
        walls = [(float(rows[i, 0]), float(rows[i, 1]), float(rows[i, 8]), float(d[i])) for i in house if rows[i, 9] == 0.]
        count.update({"buildings": len(house), "mapped walls": len(walls), "road boxes": len(solid)})
        cells = bytearray((city/(key+".cells")).read_bytes())
        for k in range(struct.unpack_from("<I", cells, 8)[0]):
            a, size = struct.unpack_from("<II", cells, 12+28*k+12)
            struct.pack_into("<f", cells, 12+28*k+20, np.max(rows[a:a+size, 2]+rows[a:a+size, 4])+2.45)
        ready["cells"] = cells
    if walls:
        grade_blocks.walls(city/(key+".walls"), walls)
    for kind, data in ready.items():
        (city/(key+"."+kind)).write_bytes(data)


def railways(city, change, count):
    raw = bytearray(shards.read(city, "railways.rls"))
    at = 8
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        x, z, code, n = struct.unpack_from("<iiII", raw, at)
        r = np.frombuffer(raw, "<f4", n*16, at+16).reshape(n, 16)
        at += 16+64*n
        px, pz, kind = r[:, 3].astype(float)+(x+.5)*RAILS, r[:, 11].astype(float)+(z+.5)*RAILS, code & 7
        d0 = change(26.-pz/SZ, 119.+px/SX)
        if kind in (0, 1, 4):
            d1 = change(26.-(pz+r[:, 10])/SZ, 119.+(px+r[:, 2])/SX)
            s = np.flatnonzero((d0 != 0.) | (d1 != 0.))
            if not len(s):
                continue
            moved = []
            for d, k in ((d0[s], 12), (d1[s], 13)):
                rise = np.abs(r[s, k])
                y = d*follow(rise)
                r[s, k] = np.copysign(rise+y-d, r[s, k])
                moved.append(y)
            r[s, 7] += moved[0]
            r[s, 6] += moved[1]-moved[0]
        else:
            s = np.flatnonzero(d0)
            if not len(s):
                continue
            pier = np.hypot(r[s, 0], r[s, 8]) > 1.
            if kind == 2 and pier.any():
                # The footing follows the ground and the cap stays under the deck.
                r[s[pier], 5] -= d0[s[pier]]
            ground = np.array([civic_geometry.surface(26.-b/SZ, 119.+a/SX) for a, b in zip(px[s], pz[s])])-d0[s]
            r[s, 7] += d0[s]*np.where(pier & (kind == 2), 1., follow(r[s, 7]-ground))
        count["railway parts"] += len(s)
    if count["railway parts"]:
        (city/"railways.rls").write_bytes(raw)
        shards.settle(city)


def lamp_pages(city):
    raw = shards.read(city, "roadlights.batches")
    at = 8
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        x, z, n, size = struct.unpack_from("<iiII", raw, at)
        yield (x, z, n), raw[at+16:at+16+size]
        at += 16+size


def lamps(city, change, count, before, after):
    pages = list(lamp_pages(city))
    out = bytearray(struct.pack("<4sI", b"RL01", len(pages)))
    for (x, z, n), packed in pages:
        body = bytearray(zlib.decompress(packed))
        v = np.frombuffer(body, "<f4").reshape(n, 16)
        px, pz = v[:, 3].astype(float)+(x+.5)*LAMPS, v[:, 11].astype(float)+(z+.5)*LAMPS
        d = change(26.-pz/SZ, 119.+px/SX)
        s = np.flatnonzero(d)
        if len(s):
            i, t, error = before.locate(px[s], pz[s], v[s, 12].astype(float))
            use = error < .05
            step = after.rows[i]-before.rows[i]
            d = np.where(use, step[:, 2]*(1.-t)+step[:, 5]*t, d[s])
            v[s, 7] += d*follow(v[s, 7]-v[s, 12])
            v[s, 12] += d
            packed = zlib.compress(body, 6)
            count["lamps"] += len(s)
            count["lamps without a road"] += int((~use).sum())
        out += struct.pack("<iiII", x, z, n, len(packed))+packed
    if count["lamps"]:
        (city/"roadlights.batches").write_bytes(out)
        shards.settle(city)


# Largest accepted gap in metres.
LIMITS = {"houses": .11, "roads": .11, "lamps": .11, "railways": .02}


def zone(field, lat, lon):
    """Inside the ground that tools/bake_terrain.py may grade for this runway."""
    a = math.radians(field["heading"])
    east, north = civic_geometry.scales(field["lat"])
    x, z = (np.asarray(lon)-field["lon"])*east, (np.asarray(lat)-field["lat"])*north
    u, v = x*math.sin(a)+z*math.cos(a), x*math.cos(a)-z*math.sin(a)
    return (np.abs(v) < 1900.) & (u > -1200.) & (u < field["length"]+1200.)


def survey(city, fields):
    """Height of every seated object near the runways over the ground below it, as (lat, lon, gap, coast)."""
    ground = Ground(city)
    zones = json.loads((city/"districts.json").read_text("utf8"))
    out = {name: [] for name in LIMITS}
    lines = Lines()

    def near(lat, lon, spare=0.):
        lat, lon = np.asarray(lat, float), np.asarray(lon, float)
        return np.any([(np.abs(lat-f["lat"]) < .06+spare) & (np.abs(lon-f["lon"]) < .066+spare) for f in fields], axis=0)

    def note(name, lat, lon, level):
        g, coast = ground(lat, lon)
        out[name].append(np.column_stack((lat, lon, level-g, coast)))

    for r in zones:
        x, y = r["width"]*.5/math.cos(math.radians(r["lat"]))/111000., r["height"]*.5/110000.
        if not any(abs(r["lat"]-f["lat"]) < y+.06 and abs(r["lon"]-f["lon"]) < x+.066 for f in fields):
            continue
        with (city/(r["key"]+".blocks")).open("rb") as f:
            _, n, lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))
            b = np.fromfile(f, "<f4").reshape(n, 10).astype(float)
        b = b[b[:, 9] < 2.]
        p = lat-b[:, 1]/north, lon+b[:, 0]/east
        s = near(*p)
        note("houses", p[0][s], p[1][s], b[s, 2])
        for head, body, _ in road_pages((city/(r["key"]+".roads")).read_bytes()):
            n = head[2]
            q = np.frombuffer(body, "<f4", n*10)
            v, uv, u = q[:3*n].reshape(-1, 4, 3), q[6*n:8*n].reshape(-1, 4, 2), q[8*n:].reshape(-1, 4, 2)
            top = u[:, 0, 0] > 0.
            if not top.any():
                continue
            t = road_stations(v[top], uv[top], u[top])
            p = lat-t[:, 1]/north, lon+t[:, 0]/east
            s = near(*p)
            if s.any():
                lines.add(t, lon, lat, east, north)
                note("roads", p[0][s], p[1][s], t[s, 4])
    lines.finish()
    for (x, z, n), packed in lamp_pages(city):
        if not near(26.-(z+.5)*LAMPS/SZ, 119.+(x+.5)*LAMPS/SX, .02):
            continue
        v = np.frombuffer(zlib.decompress(packed), "<f4").reshape(n, 16).astype(float)
        px, pz = v[:, 3]+(x+.5)*LAMPS, v[:, 11]+(z+.5)*LAMPS
        i, t, error = lines.locate(px, pz, v[:, 12])
        out["lamps"].append(np.column_stack((26.-pz/SZ, 119.+px/SX, np.where(i < 0, np.nan, error), np.zeros(n))))
    raw, at = shards.read(city, "railways.rls"), 8
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        x, z, code, n = struct.unpack_from("<iiII", raw, at)
        if code & 7 in (0, 1, 4) and near(26.-(z+.5)*RAILS/SZ, 119.+(x+.5)*RAILS/SX, .03):
            r = np.frombuffer(raw, "<f4", n*16, at+16).reshape(n, 16).astype(float)
            px, pz = r[:, 3]+(x+.5)*RAILS, r[:, 11]+(z+.5)*RAILS
            note("railways", 26.-pz/SZ, 119.+px/SX, r[:, 7]-np.abs(r[:, 12]))
        at += 16+64*n
    return {name: np.concatenate(rows) if rows else np.zeros((0, 4)) for name, rows in out.items()}


def check(city, names=()):
    """Print the largest gap of each layer around each runway. Return those above their limit."""
    fields = [f for f in json.loads((civic_geometry.ROOT/"data/airfields.json").read_text("utf8")) if not names or f["id"] in names]
    layers = survey(city, fields)
    faults = []
    print("runway    "+"".join(f"{name+' m':>14}{'of':>8}" for name in LIMITS)+"   on the coast")
    for f in fields:
        line, coast = f"{f['id']+'-'+f['end']:10}", 0
        for name, limit in LIMITS.items():
            rows = layers[name]
            rows = rows[zone(f, rows[:, 0], rows[:, 1]) & np.isfinite(rows[:, 2])]
            # The sea mask and the bank grades came after the houses. That
            # difference belongs to the coast, not to a runway.
            shore = (rows[:, 3] > 0) & (np.abs(rows[:, 2]) > limit)
            coast += int(shore.sum())
            rows = rows[~shore]
            worst = float(np.max(np.abs(rows[:, 2]), initial=0.))
            line += f"{worst:14.3f}{len(rows):8}"
            if worst > limit:
                faults.append(f"{f['id']}-{f['end']}: {name} {worst:.2f} m, {int((np.abs(rows[:, 2]) > limit).sum())} above {limit} m")
        print(f"{line}{coast:15}")
    return faults


def fitted(city, change):
    """True when the houses on changed ground already stand on the new one."""
    ground = Ground(city)
    old = new = 0
    for r in json.loads((city/"districts.json").read_text("utf8")):
        with (city/(r["key"]+".blocks")).open("rb") as f:
            _, n, lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))
            if (math.floor(lat), math.floor(lon)) not in change.pages and not touches(r, change.boxes()):
                continue
            b = np.fromfile(f, "<f4").reshape(n, 10).astype(float)
        b = b[b[:, 9] < 2.]
        p = lat-b[:, 1]/north, lon+b[:, 0]/east
        d = change(*p)
        s = np.abs(d) > .2
        gap = b[s, 2]-ground(p[0][s], p[1][s])[0]
        new += int((np.abs(gap) < .1).sum())
        old += int((np.abs(gap+d[s]) < .1).sum())
    return new > old


def touches(r, boxes):
    x, y = r["width"]*.5/math.cos(math.radians(r["lat"]))/111000., r["height"]*.5/110000.
    return any(r["lat"]+y >= s and r["lat"]-y <= n and r["lon"]+x >= w and r["lon"]-x <= e for s, w, n, e in boxes)


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--before", type=Path, help="the atlas the city was fitted to")
    cli.add_argument("--check", action="store_true", help="only measure the gaps around the runways")
    cli.add_argument("--runways", nargs="*", default=(), metavar="ID")
    cli.add_argument("--city", type=Path, default=CITY)
    args = cli.parse_args()
    if args.check == bool(args.before):
        cli.error("give either --before or --check")
    if args.check:
        faults = check(args.city, args.runways)
        print("\n".join(faults) or "Everything is seated")
        return int(bool(faults))
    if args.city.resolve() != CITY.resolve():
        # The bakers below resolve their files from these names.
        metro_batches.ROOT = grade_blocks.CITY = args.city
    change = Change(args.before, ATLAS)
    boxes = list(change.boxes())
    if not boxes:
        return print("The ground did not change")
    if fitted(args.city, change):
        raise SystemExit("The city already stands on this ground")
    index = json.loads((args.city/"landmarks.json").read_text("utf8"))["sites"]
    ring = [(s, change(s["lat"]+s["radius"]*b/110790., s["lon"]+s["radius"]*a/96000.)[0]) for s in index for a, b in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))]
    if any(d for _, d in ring):
        raise SystemExit(f"Fit these landmarks again: {sorted({s['key'] for s, d in ring if d})}")
    count = Counter()
    before, after = Lines(), Lines()
    for r in json.loads((args.city/"districts.json").read_text("utf8")):
        if touches(r, boxes):
            district(args.city, r["key"], change, count, before, after)
    railways(args.city, change, count)
    lamps(args.city, change, count, before.finish(), after.finish())
    if count["span ends"]:
        metro_batches.rebuild_far()
    print(json.dumps(dict(count)))


if __name__ == "__main__":
    raise SystemExit(main())
