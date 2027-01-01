# SPDX-License-Identifier: GPL-3.0-or-later
"""Seat the installed city on the ground again after the terrain atlas changed.

python tools/city_regrade.py --before OLD.acd [--city DIR]
python tools/city_regrade.py --reseat ID...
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
     Landmarks are not moved. If it names any, add --refit and run landmarks.py
     directly afterwards. Then run housing.py and neighbourhoods.py --reseat:
     the estates keep a copy of the blocks they replace, with their height.
  3. Run it with --check. It lists the largest gap of every layer around each
     runway and fails when one is above its limit.

After shore_grades.py --extend, run it with --banks and the earlier
shore-grades.bin. Roads and houses then follow the raised bank in the same way.
New sectors of a PAC_AREA bake know no bank at all: name their area with --inside.
"""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import struct
import zlib

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
import street_pages

import civic_geometry
import grade_blocks
import metro_batches
import shards
from road_corridors import SX, SZ, fittings, portals

CITY, ATLAS = civic_geometry.CITY, civic_geometry.ATLAS
RAILS = 4000.
LAMPS = 2400.
# Arc length separates roads that cross at one place.
ARC = 100.
ROAD, STEEPER, APART = .09, .03, .3   # a broken road: its grade, by how much it got steeper, metres away from the ground's own movement
RAMP = .06                            # grade of a bridge landing that is laid anew


class Change:
    """Rise of the ground from one atlas to the next, in metres."""
    def __init__(self, before, after, banks=(None, None)):
        self.pages = {}
        old, new = before.read_bytes(), after.read_bytes()
        head = struct.unpack_from("<4s6H", old)
        if head != struct.unpack_from("<4s6H", new):
            raise ValueError("The atlases cover different areas")
        _, west, south, nx, ny, _, _ = head
        # New bank nodes move the surface on an unchanged atlas too.
        moved = set()
        if banks[0] and banks[1]:
            rows = np.setxor1d(banks[0].rows, banks[1].rows)["id"].astype(int)
            y, x = np.divmod(rows, banks[0].nx*banks[0].r+1)
            r = banks[0].r
            moved = {(int(j), int(i)) for dy in (0, 1) for dx in (0, 1)
                     for j, i in np.unique(np.column_stack((banks[0].south+(y-dy)//r, banks[0].west+(x-dx)//r)), axis=0)}
        for k in range(nx*ny):
            a, b = (raw[slice(*struct.unpack_from("<II", raw, 16+4*k))] for raw in (old, new))
            lat, lon = south+k//nx, west+k % nx
            if a != b or (lat, lon) in moved:
                self.pages[lat, lon] = self.read(before, lat, lon, banks[0]), self.read(after, lat, lon, banks[1])

    @staticmethod
    def read(path, lat, lon, banks):
        civic_geometry.ATLAS = path
        civic_geometry.tile.cache_clear()
        try:
            h = civic_geometry.tile(lat, lon).astype(float)
            if banks:
                banks.lay(h, lat, lon)
            return h
        finally:
            civic_geometry.ATLAS = ATLAS
            civic_geometry.tile.cache_clear()

    def boxes(self):
        """South, west, north and east of the changed ground in each page."""
        for (lat, lon), (old, new) in self.pages.items():
            y, x = np.nonzero(new-old)
            n = len(old)-1
            if len(y):
                yield lat+(y.min()-1)/n, lon+(x.min()-1)/n, lat+(y.max()+1)/n, lon+(x.max()+1)/n

    def __call__(self, lat, lon):
        lat, lon = np.atleast_1d(np.asarray(lat, float)), np.atleast_1d(np.asarray(lon, float))
        out = np.zeros(len(lat))
        row, column = np.floor(lat).astype(int), np.floor(lon).astype(int)
        for (south, west), (old, new) in self.pages.items():
            s = np.flatnonzero((row == south) & (column == west))
            n = len(old)-1
            x, z = (lon[s]-west)*n, (lat[s]-south)*n
            i, j = np.minimum(x.astype(int), n-1), np.minimum(z.astype(int), n-1)
            a, b = x-i, z-j
            # Nothing stands on the sea floor: below the sea the ground counts as 0.
            out[s] = np.subtract(*(np.maximum(0., (1-b)*((1-a)*d[j, i]+a*d[j, i+1])+b*((1-a)*d[j+1, i]+a*d[j+1, i+1])) for d in (new, old)))
        return out


class Banks:
    """The raised nodes of shore-grades.bin. Each replaces one node of the atlas that lies in the sea."""
    def __init__(self, raw):
        self.head = struct.unpack_from("<4s5HI", raw)
        tag, self.west, self.south, self.nx, _, self.r, _ = self.head
        if tag != b"SG01":
            raise ValueError("Unknown shore grades")
        self.rows = np.frombuffer(raw, [("id", "<u4"), ("before", "i1"), ("after", "u1")], offset=18)
        self.y, self.x = np.divmod(self.rows["id"].astype(int), self.nx*self.r+1)

    def lay(self, h, lat, lon):
        i, j = self.x-(lon-self.west)*self.r, self.y-(lat-self.south)*self.r
        s = (i >= 0) & (i <= self.r) & (j >= 0) & (j <= self.r)
        h[j[s], i[s]] = self.rows["after"][s]

    def pick(self, use):
        self.rows, self.y, self.x = self.rows[use], self.y[use], self.x[use]

    def renewed(self):
        """The same table on the installed atlas. A node that is dry there needs no bank."""
        base = np.zeros(len(self.rows), int)
        row, column = np.minimum(self.y//self.r, self.head[4]-1), np.minimum(self.x//self.r, self.nx-1)
        for j, i in np.unique(np.column_stack((row, column)), axis=0):
            s = np.flatnonzero((row == j) & (column == i))
            base[s] = civic_geometry.tile(int(self.south+j), int(self.west+i))[self.y[s]-j*self.r, self.x[s]-i*self.r]
        rows = self.rows.copy()
        rows["before"] = np.minimum(base, 0)
        rows = rows[base <= 0]
        return struct.pack("<4s5HI", *self.head[:6], len(rows))+rows.tobytes()


class Split:
    """One change inside an area and another one around it."""
    def __init__(self, area, inner, outer):
        self.area, self.inner, self.outer = area, inner, outer
        self.pages = {**outer.pages, **inner.pages}

    def boxes(self):
        yield from self.outer.boxes()
        yield from self.inner.boxes()

    def __call__(self, lat, lon):
        lat, lon = np.atleast_1d(np.asarray(lat, float)), np.atleast_1d(np.asarray(lon, float))
        west, south, east, north = self.area
        out = self.outer(lat, lon)
        s = np.flatnonzero((lon > west) & (lon < east) & (lat > south) & (lat < north))
        out[s] = self.inner(lat[s], lon[s])
        return out


class Ground:
    """The installed surface as the game reads it, without the small islands."""
    def __init__(self, city, banks=None):
        self.banks = banks or Banks((city/"shore-grades.bin").read_bytes())
        self.pages = {}

    def page(self, lat, lon):
        if (lat, lon) not in self.pages:
            h = civic_geometry.tile(lat, lon).astype(float)
            sea = h <= 0.
            self.banks.lay(h, lat, lon)
            self.pages[lat, lon] = h, sea
        return self.pages[lat, lon]

    def __call__(self, lat, lon):
        """Height, and whether the cell touches the original sea."""
        out, coast = self.bed(lat, lon)
        return np.maximum(0., out), coast

    def bed(self, lat, lon):
        """The same without the cut at sea level. Below -0.5 m it is drawn as sea."""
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
        return out, coast


class Seat:
    """Movement of things that carry the height of the ground they were fitted to."""
    def __init__(self, change, ground, fields=()):
        self.change, self.ground, self.boxes, self.fields = change, ground, list(change.boxes()), fields

    def near(self, lat, lon):
        return np.any([(lat >= s) & (lat <= n) & (lon >= w) & (lon <= e) for s, w, n, e in self.boxes], axis=0)

    def __call__(self, lat, lon, recorded, road=False):
        """The rise of the ground. The recorded height can predate the present
        shore and stand metres above it. Rising ground then lifts a thing only
        as far as it reaches it. A house in a cell that a fill has closed takes
        the new ground itself. A road does so beside a runway only: elsewhere
        it would break off at the edge of that cell."""
        lat, lon = np.asarray(lat, float), np.asarray(lon, float)
        d = self.change(lat, lon)
        i = np.flatnonzero(self.near(lat, lon))
        if len(i):
            level, coast = self.ground(lat[i], lon[i])
            step = level-recorded[i]
            own = ~coast & (np.abs(step-d[i]) > .11)
            if road and own.any():
                own &= np.any([zone(f, lat[i], lon[i]) for f in self.fields] or [np.zeros(len(i), bool)], axis=0)
            d[i] = np.where(own, step, np.where(d[i] > 0., np.minimum(np.maximum(step, 0.), d[i]), d[i]))
        return d


class Settled(Seat):
    """Movement of roads and houses whose record differs from the installed ground.

    Several runways were graded after the roads around them were fitted, with
    no copy of the older atlas. The gap itself is then the movement. Ground
    under a deck clear of it is only recorded anew, as after any other change.
    The sea mask came after the roads, so nothing is lowered on a coastal cell.
    """
    def __init__(self, fields, ground):
        self.ground, self.boxes, self.fields = ground, [], fields
        for f in fields:
            a, (east, north) = math.radians(f["heading"]), civic_geometry.scales(f["lat"])
            u = np.array([-1200., -1200., f["length"]+1200., f["length"]+1200.])
            v = np.array([-1900., 1900., -1900., 1900.])
            lat, lon = f["lat"]+(u*math.cos(a)-v*math.sin(a))/north, f["lon"]+(u*math.sin(a)+v*math.cos(a))/east
            self.boxes.append((lat.min(), lon.min(), lat.max(), lon.max()))

    def change(self, lat, lon):
        return np.zeros(np.size(lat))

    def near(self, lat, lon):
        lat, lon = np.asarray(lat, float), np.asarray(lon, float)
        return np.any([zone(f, lat, lon) for f in self.fields], axis=0)

    def __call__(self, lat, lon, recorded, road=False):
        lat, lon = np.asarray(lat, float), np.asarray(lon, float)
        d = np.zeros(len(lat))
        i = np.flatnonzero(self.near(lat, lon))
        if len(i):
            level, coast = self.ground(lat[i], lon[i])
            step = level-recorded[i]
            use = (step > .11) | (step < -.11) & ~coast
            d[i[use]] = step[use]
        return d


class Lines:
    """Centre lines of the roads of several districts, on the common origin of the lamps."""
    def __init__(self):
        self.rows = []

    def add(self, stations, lon, lat, east, north, held=None):
        """held is how much higher the deck stays than its distance to the ground alone would leave it."""
        x, z = (lon-119.+stations[:, 0]/east)*SX, (26.-lat+stations[:, 1]/north)*SZ
        a = np.column_stack((x, z, stations[:, 4]))
        n = len(a)//2
        held = np.zeros(2*n) if held is None else held
        self.rows.append(np.column_stack((a[:n], a[n:], held[:n], held[n:])))

    def finish(self):
        self.rows = np.concatenate(self.rows) if self.rows else np.zeros((0, 8))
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


def eased(stations, ends, drop):
    """Movement of the decks over ground that moves by drop.

    A deck within 2 m of the ground follows it and a higher one stays. Where
    the ground under a bridge landing sinks by metres, that alone would break
    the road between the two. The landing then comes down at RAMP, or at its
    old grade where that is steeper, until it meets the lower road.
    ends are the two stations of each piece.
    """
    lift = drop*follow(stations[:, 3])
    a, b = ends
    old = stations[:, 3]+stations[:, 4]
    run = np.hypot(*(stations[b, :2]-stations[a, :2]).T)
    was, now = (np.abs(h[b]-h[a])/np.maximum(run, .5) for h in (old, old+lift))
    torn = (run > 2.) & (now > ROAD) & (now > was+STEEPER) & (np.minimum(drop[a], drop[b]) < 0.)
    torn &= np.abs((lift[b]-lift[a])-(drop[b]-drop[a])) > APART
    if not torn.any():
        return lift
    # Pieces that share an end carry copies of it.
    at = np.column_stack((stations[:, :2], old))
    links = cKDTree(at).query_pairs(.05, output_type="ndarray")
    node = connected_components(coo_matrix((np.ones(len(links)), links.T), (len(at),)*2), directed=False)[1]
    top = np.full(node.max()+1, -np.inf)
    np.maximum.at(top, node, old+lift)
    live = np.zeros(len(top), bool)
    live[node[np.concatenate((a[torn], b[torn]))]] = True
    i, j, fall = np.concatenate((node[a], node[b])), np.concatenate((node[b], node[a])), np.tile(np.maximum(RAMP, was)*run, 2)
    while True:
        level = np.full(len(top), -np.inf)
        np.maximum.at(level, j, np.where(live[i], top[i]-fall, -np.inf))
        higher = level > top+.001
        if not higher.any():
            break
        top[higher] = level[higher]
        live |= higher
    return np.where(live[node], top[node]-old, lift)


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


class Decks:
    """Centre lines of the road tops of one district with their height before and after."""
    def __init__(self, old, new):
        ends = [np.stack([f[:, a]+f[:, b] for a, b in ((0, 1), (3, 2))], 1)*.5 for f in (old, new)]
        self.at, self.lift = ends[0], ends[1][:, :, 1]-ends[0][:, :, 1]
        self.half = np.hypot(*(old[:, 0]-old[:, 1])[:, ::2].T)*.5
        middle = self.at.mean(1)[:, ::2]
        self.reach = np.hypot(*(self.at[:, 0]-self.at[:, 1])[:, ::2].T).max(initial=0.)*.5
        self.tree = cKDTree(middle) if len(middle) else None

    def __call__(self, x, z, top):
        """Distance from this top to the closest deck over the point, and the movement of that deck."""
        if self.tree is None:
            return np.inf, 0.
        i = np.array(self.tree.query_ball_point((x, z), self.reach+12.), int)
        a, b = self.at[i, 0], self.at[i, 1]
        d = (b-a)[:, ::2]
        t = np.clip(((x-a[:, 0])*d[:, 0]+(z-a[:, 2])*d[:, 1])/np.maximum(1e-6, (d*d).sum(1)), 0., 1.)
        side = np.hypot(a[:, 0]+t*d[:, 0]-x, a[:, 2]+t*d[:, 1]-z)
        gap = np.abs(a[:, 1]*(1.-t)+b[:, 1]*t-top)
        gap[side > self.half[i]+2.] = np.inf
        if not len(gap) or not np.isfinite(gap.min()):
            return np.inf, 0.
        k = int(np.argmin(gap))
        return gap[k], self.lift[i[k], 0]*(1.-t[k])+self.lift[i[k], 1]*t[k]


def supports(rows, ids, decks, ground):
    """Raise and lengthening of the boxes under and beside a road.

    Boxes on one spot are one support. They follow the deck that the support
    reaches, not whichever road is closest in plan. The lowest one also
    follows the ground down when that sinks further than the deck.
    """
    rise, longer = np.zeros(len(ids)), np.zeros(len(ids))
    _, group = np.unique(np.round(rows[ids, :2], 2), axis=0, return_inverse=True)
    group = group.ravel()
    for g in range(group.max(initial=-1)+1):
        s = np.flatnonzero(group == g)
        gap, lift = min(decks(*map(float, (rows[i, 0], rows[i, 1], rows[i, 2]+rows[i, 4]))) for i in ids[s])
        if not np.isfinite(gap):
            continue
        rise[s] = lift
        low = s[np.argmin(rows[ids[s], 2])]
        longer[low] = max(0., lift-ground[low])
    return rise, longer


def district(city, key, seat, count, before, after):
    path = city/(key+".blocks")
    header = path.read_bytes()[:40]
    _, boxes, lon, lat, east, north = struct.unpack("<4sI4d", header)
    # Everything is worked out before the first file is written.
    ready = {}

    def place(x, z):
        return lat-np.asarray(z, float)/north, lon+np.asarray(x, float)/east

    def touched(x, z):
        return seat.near(*place(x, z))

    # Tops first: sides, soffits, contact spans and boxes follow the deck above them.
    # A road stores one height for its whole width, that of its centre line.
    pages, stations, edges = [], [], []
    raw = street_pages.classic((city/(key+".roads")).read_bytes())
    for head, body, packed in road_pages(raw):
        q = np.frombuffer(body, "<f4", head[2]*10)
        n = head[2]
        v, uv, u = q[:3*n].reshape(-1, 4, 3), q[6*n:8*n].reshape(-1, 4, 2), q[8*n:].reshape(-1, 4, 2)
        top = u[:, 0, 0] > 0.
        pages.append((head, body, packed, v, uv, u, top))
        stations.append(road_stations(v[top], uv[top], u[top]))
        # Corners in the order of their stations, two for each.
        edges += [np.column_stack((v[top][:, a, ::2], uv[top][:, a, 1]*ARC)).astype(float) for pair in zip((0, 3), (1, 2)) for a in pair]
    bare = not stations
    if bare:
        # No road at all: one station beyond every building keeps the lookups below valid.
        stations, edges = [np.array([[1e7, 1e7, 0., 0., 0.]])], [np.array([[1e7, 1e7, 0.]])]
    stations = np.concatenate(stations)
    drop = seat(*place(stations[:, 0], stations[:, 1]), stations[:, 4], road=True)
    at, ends = 0, []
    for *_, top in pages:
        n = int(top.sum())
        ends.append(np.arange(at, at+n)+np.array([[0], [n]]))
        at += 2*n
    lift = np.zeros(1) if bare else eased(stations, np.concatenate(ends, axis=1), drop)
    held = lift-drop*follow(stations[:, 3])
    count["eased road ends"] += int((held > .001).sum())
    at = 0
    for *_, top in pages:
        n = 2*int(top.sum())
        if n:
            before.add(stations[at:at+n], lon, lat, east, north)
            moved = stations[at:at+n].copy()
            moved[:, 4] += drop[at:at+n]
            after.add(moved, lon, lat, east, north, held[at:at+n])
        at += n
    near = cKDTree(stations[:, :3]*(1., 1., ARC))
    order, k = [np.zeros(1, int)] if bare else [], 0
    for *_, top in pages:
        n = int(top.sum())
        order += [np.arange(k, k+n)]*2+[np.arange(k+n, k+2*n)]*2
        k += 2*n
    edge, order = cKDTree(np.concatenate(edges)), np.concatenate(order)
    plan = cKDTree(stations[:, :2])

    def follow_deck(tree, at):
        """Movement of the deck and of the ground at the closest road station."""
        gap, i = tree.query(at, distance_upper_bound=30.)
        found = np.isfinite(gap)
        i = np.minimum(i, len(stations)-1)
        if tree is near and len(order):
            # Below its own edge a side belongs to that road, however close another centre line is.
            gap, j = edge.query(at, distance_upper_bound=.05)
            own = np.isfinite(gap)
            i, found = np.where(own, order[np.minimum(j, len(order)-1)], i), found | own
        return np.where(found, lift[i], 0.), np.where(found, drop[i], 0.)

    out = bytearray(raw[:8])
    dirty = False
    corners, lifts, tops = [np.empty((0, 3))], [np.empty(0)], []
    for head, body, packed, v, uv, u, top in pages:
        s = np.flatnonzero(np.any(touched(v[:, :, 0].ravel(), v[:, :, 2].ravel()).reshape(-1, 4), axis=1))
        old = v[top].astype(float)
        tops.append((old, old))
        if len(s):
            at = np.empty((len(s), 4, 3))
            at[:, :, :2], at[:, :, 2] = v[s][:, :, ::2], uv[s][:, :, 1]*ARC
            flat = np.flatnonzero(top[s])
            for pair in ((0, 1), (3, 2)):
                at[np.ix_(flat, pair)] = at[np.ix_(flat, pair)].mean(1, keepdims=True)
            deck, floor = follow_deck(near, at.reshape(-1, 3))
            if not floor.any():
                out += struct.pack("<ii4I", *head)+packed
                continue
            corners.append(v[s].reshape(-1, 3).astype(float))
            v[s, :, 1] += deck.reshape(-1, 4)
            lifts.append(v[s, :, 1].ravel()-corners[-1][:, 1])
            tops[-1] = old, v[top].astype(float)
            u[s, :, 1] += floor.reshape(-1, 4)
            packed = zlib.compress(body, 5)
            count["road faces"] += int(floor.reshape(-1, 4).any(1).sum())
            dirty = True
        out += struct.pack("<ii4I", *head[:5], len(packed))+packed
    if dirty:
        ready["roads"] = out

    spans = bytearray((city/(key+".spans")).read_bytes())
    m = struct.unpack_from("<I", spans, 4)[0]
    if m:
        rows = np.frombuffer(spans, "<f4", m*25, 8).reshape(m, 25)
        p = rows[:, :24].reshape(-1, 4, 3)
        # A span end is a copy of road corners. Two roads can cross in plan
        # there, so it takes the movement of the corners it was copied from.
        corners, lifts = np.concatenate(corners), np.concatenate(lifts)
        gap, i = cKDTree(corners).query(p.reshape(-1, 3), distance_upper_bound=.003) if len(corners) else (np.full(4*len(p), np.inf), 0)
        shift = np.where(np.isfinite(gap), np.append(lifts, 0.)[i], 0.).reshape(-1, 4)
        s = np.flatnonzero(shift.any(1))
        if len(s):
            p[s, :, 1] += shift[s]
            rows[:, :24] = p.reshape(m, 24)
            ready["spans"] = spans
            count["span ends"] += len(s)

    rows = np.fromfile(path, "<f4", offset=40).reshape(boxes, 10)
    d = seat(*place(rows[:, 0], rows[:, 1]), rows[:, 2].astype(float))
    solids = rows[:, 9] >= 2.
    d[solids] = touched(rows[solids, 0], rows[solids, 1])
    s = np.flatnonzero(d)
    walls = []
    if len(s):
        house, solid = s[rows[s, 9] < 2.], s[rows[s, 9] >= 2.]
        gate, beam = fittings(rows)
        rows[house, 2] += d[house]
        rise, longer = np.zeros(boxes), np.zeros(boxes)
        # The seven parts of a tunnel mouth stay together, under their beam.
        frame = np.unique(beam[touched(rows[beam, 0], rows[beam, 1])]) if len(beam) else beam
        if len(frame):
            rise[frame] = follow_deck(plan, rows[frame, :2].astype(float))[0]
        rise[gate] = rise[beam]
        solid = np.setdiff1d(solid, gate)
        if tops:
            rise[solid], longer[solid] = supports(rows, solid, Decks(*map(np.concatenate, zip(*tops))), seat.change(*place(rows[solid, 0], rows[solid, 1])))
        rows[:, 2] += (rise-longer).astype("<f4")
        rows[:, 4] += longer.astype("<f4")
        count["tunnel mouths"] += int(np.count_nonzero(rise[np.unique(beam)]))
        ready["blocks"] = header+rows.tobytes()
        walls = [(float(rows[i, 0]), float(rows[i, 1]), float(rows[i, 8]), float(d[i])) for i in house if rows[i, 9] == 0.]
        count.update({"buildings": len(house), "mapped walls": len(walls), "road boxes": int(np.count_nonzero(rise+longer))})
        cells = bytearray((city/(key+".cells")).read_bytes())
        for k in range(struct.unpack_from("<I", cells, 8)[0]):
            a, size = struct.unpack_from("<II", cells, 12+28*k+12)
            struct.pack_into("<f", cells, 12+28*k+20, np.max(rows[a:a+size, 2]+rows[a:a+size, 4])+2.45)
        ready["cells"] = cells
    if walls:
        grade_blocks.walls(city/(key+".walls"), walls)
    for kind, data in ready.items():
        if kind == "roads":
            street_pages.save(city/(key+".roads"), bytes(data))
        else:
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


def lamps(city, change, count, before, after, near=None):
    pages = list(lamp_pages(city))
    out = bytearray(struct.pack("<4sI", b"RL01", len(pages)))
    for (x, z, n), packed in pages:
        body = bytearray(zlib.decompress(packed))
        v = np.frombuffer(body, "<f4").reshape(n, 16)
        px, pz = v[:, 3].astype(float)+(x+.5)*LAMPS, v[:, 11].astype(float)+(z+.5)*LAMPS
        d = change(26.-pz/SZ, 119.+px/SX)
        s = np.flatnonzero(d if near is None else near(26.-pz/SZ, 119.+px/SX))
        if len(s):
            i, t, error = before.locate(px[s], pz[s], v[s, 12].astype(float))
            use = error < .05
            if near is not None:
                # A lamp a little off the road beside it belongs to that road.
                # Another road above or below is metres away.
                r = before.rows[i]
                v[s, 12] += np.where((error < .8) & ~use, r[:, 2]*(1.-t)+r[:, 5]*t-v[s, 12], 0.)
                use = error < .8
            step = after.rows[i]-before.rows[i]
            d = np.where(use, step[:, 2]*(1.-t)+step[:, 5]*t, d[s])
            v[s, 7] += d*follow(v[s, 7]-v[s, 12])+np.where(use, step[:, 6]*(1.-t)+step[:, 7]*t, 0.)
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
        for head, body, _ in road_pages(street_pages.classic((city/(r["key"]+".roads")).read_bytes())):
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


def fitted(city, change, banks):
    """True when the houses on changed ground already stand on the new one.

    A few always do: their height is from before the sea mask, and a bank can
    bring back just that ground."""
    ground = Ground(city, banks)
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
    return new > 3*old


def touches(r, boxes):
    x, y = r["width"]*.5/math.cos(math.radians(r["lat"]))/111000., r["height"]*.5/110000.
    return any(r["lat"]+y >= s and r["lat"]-y <= n and r["lon"]+x >= w and r["lon"]-x <= e for s, w, n, e in boxes)


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--before", type=Path, help="the atlas the city was fitted to")
    cli.add_argument("--banks", type=Path, help="the shore-grades.bin the city was fitted to, after shore_grades.py --extend")
    cli.add_argument("--inside", type=float, nargs=4, metavar=("WEST", "SOUTH", "EAST", "NORTH"), help="with --banks: districts centred in this area were baked before any bank was laid, so every node there is new to them")
    cli.add_argument("--check", action="store_true", help="only measure the gaps around the runways")
    cli.add_argument("--runways", nargs="*", default=(), metavar="ID")
    cli.add_argument("--reseat", nargs="+", default=(), metavar="ID", help="close the gaps that --check finds around these runways, without an older atlas")
    cli.add_argument("--refit", action="store_true", help="accept landmarks on changed ground: landmarks.py runs after this")
    cli.add_argument("--city", type=Path, default=CITY)
    args = cli.parse_args()
    if args.check+bool(args.before or args.banks)+bool(args.reseat) != 1:
        cli.error("give one of --before, --banks, --reseat and --check")
    if args.check:
        faults = check(args.city, args.runways)
        print("\n".join(faults) or "Everything is seated")
        return int(bool(faults))
    if args.city.resolve() != CITY.resolve():
        # The bakers below resolve their files from these names.
        metro_batches.ROOT = grade_blocks.CITY = args.city
    banks = Banks((args.city/"shore-grades.bin").read_bytes())
    count = Counter()
    before, after = Lines(), Lines()
    if args.reseat:
        fields = [f for f in json.loads((civic_geometry.ROOT/"data/airfields.json").read_text("utf8")) if f["id"] in args.reseat]
        seat = Settled(fields, Ground(args.city, banks))
        for r in json.loads((args.city/"districts.json").read_text("utf8")):
            if touches(r, seat.boxes):
                district(args.city, r["key"], seat, count, before, after)
        lamps(args.city, seat.change, count, before.finish(), after.finish(), seat.near)
        if count["span ends"]:
            metro_batches.rebuild_far()
        if count["tunnel mouths"]:
            portals(args.city)
        return print(json.dumps(dict(count)))
    renewed = banks.renewed()
    earlier = Banks(args.banks.read_bytes()) if args.banks else banks
    whole = change = inner = Change(args.before or ATLAS, ATLAS, (earlier, Banks(renewed)))
    west, south, east, north = args.inside or (0., 0., 0., 0.)
    if args.inside:
        # A node on the edge also carries the ground of the cell inside it.
        lat, lon = earlier.south+earlier.y/earlier.r, earlier.west+earlier.x/earlier.r
        earlier.pick((lon < west-1e-9) | (lon > east+1e-9) | (lat < south-1e-9) | (lat > north+1e-9))
        inner = Change(ATLAS, ATLAS, (earlier, Banks(renewed)))
        whole = Split(args.inside, inner, change)
    if not list(whole.boxes()):
        return print("The ground did not change")
    if fitted(args.city, whole, Banks(renewed)):
        raise SystemExit("The city already stands on this ground")
    index = json.loads((args.city/"landmarks.json").read_text("utf8"))["sites"]
    ring = [(s, abs(whole(s["lat"]+s["radius"]*b/110790., s["lon"]+s["radius"]*a/96000.)[0])) for s in index for a, b in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))]
    if any(d for _, d in ring) and not args.refit:
        raise SystemExit(f"These landmarks need landmarks.py afterwards, add --refit: {sorted({s['key'] for s, d in ring if d})}")
    ground = Ground(args.city, Banks(renewed))
    fields = json.loads((civic_geometry.ROOT/"data/airfields.json").read_text("utf8"))
    seat, fresh = Seat(change, ground, fields), Seat(inner, ground, fields)
    for r in json.loads((args.city/"districts.json").read_text("utf8")):
        own = fresh if west < r["lon"] < east and south < r["lat"] < north else seat
        if touches(r, own.boxes):
            district(args.city, r["key"], own, count, before, after)
    railways(args.city, whole, count)
    lamps(args.city, whole, count, before.finish(), after.finish())
    if count["span ends"]:
        metro_batches.rebuild_far()
    if count["tunnel mouths"]:
        portals(args.city)
    count["bank nodes now dry"] = len(banks.rows)-len(Banks(renewed).rows)
    (args.city/"shore-grades.bin").write_bytes(renewed)
    print(json.dumps(dict(count)))


if __name__ == "__main__":
    raise SystemExit(main())
