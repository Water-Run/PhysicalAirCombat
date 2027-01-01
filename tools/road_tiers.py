# SPDX-License-Identifier: GPL-3.0-or-later
"""Give installed roads one of five tiers, with the width and median that go with it.

python tools/road_tiers.py [KEY...] --extract FILE.osm.pbf... --work DIR --output DIR [--jobs N]

Without a key every installed district is done. --output is a copy of the city
folder and --work keeps the ways of each district between runs. Districts share
roads at their borders, so the widths are found twice: the second time each
border end takes the narrower of the two first answers.

  1 motorway          hard shoulder, barrier and planted strip, no crossings
  2 expressway, main  several lanes a side, planted median
  3 secondary         centre line, no median unless mapped as two carriageways
  4 street            no lane paint
  5 lane, village     narrow cement surface

The installed ways lost their class after the first bake. Each road quad is
matched again with its OpenStreetMap way by position, direction and the width
that way was given. A new width moves both edges, the parapets, the deck volume
and the lamps together, so a bridge still meets its approach. A quad that finds
no way keeps tier 0 and its present look. Data © OpenStreetMap contributors,
ODbL 1.0. Lane and shoulder sizes follow JTG B01-2014 and CJJ 37-2012.
"""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor
import json
from pathlib import Path
import pickle
import struct
import zlib

import numpy as np
from scipy.spatial import cKDTree

import city
import city_regrade
import road_lamps
import street_pages
from road_corridors import CITY, GRID, SX, SZ, offsets
from road_profile import MOTORWAY, MAIN, SECONDARY, STREET, LANE, TIER, SIZE, classify, cross_section

# Flag bits above lanes and one-way travel. See native/shaders/road.gdshader.
TIER_BIT, LINK = 128, 1024
RAIL, HEDGE, VERGE = -5., -6., -7.


def row(way, inside):
    """Tags, first widths, lanes, one-way, metric points and nodes of one way, or None when it is no road of ours."""
    nodes = [n for n in way.nodes if n.location.valid()]
    if len(nodes) < 2 or not inside(nodes):
        return None
    tags = {t.k: t.v for t in way.tags}
    kind = tags["highway"]
    if kind not in city.ROAD or tags.get("tunnel", "no") != "no" or tags.get("location") == "underground":
        return None
    one = tags.get("oneway") in ("yes", "1", "-1") or (tags.get("oneway") != "no" and (kind == "motorway" or kind.endswith("_link")))
    lanes = min(9, int(city.number(tags.get("lanes"))))
    # Two bakers gave the default width, and one of them halved a divided road.
    first = city.number(tags.get("width")) or lanes*3.4
    first = (first, first) if first else (city.ROAD[kind], city.ROAD[kind]*(.5 if one and kind in ("motorway", "trunk") else 1.))
    xy = np.array([((n.lon-119.)*SX, (26.-n.lat)*SZ) for n in nodes])
    kept = {k: tags[k] for k in ("highway", "width", "motorroad") if k in tags}
    return kept, first, lanes, one, xy, [n.ref for n in nodes]


def gather(extracts, records, folder, margin=.02):
    """Sort the ways of all extracts into one file per district. A way in two extracts is kept once per district."""
    import osmium
    boxes = []
    for r in records:
        x, y = r["width"]/2/100000+margin, r["height"]/2/110000+margin
        boxes.append((r["lon"]-x, r["lat"]-y, r["lon"]+x, r["lat"]+y))
    boxes = np.array(boxes)
    cells = defaultdict(list)
    for i, (west, south, east, north) in enumerate(boxes):
        for x in range(int(west*10), int(east*10)+1):
            for y in range(int(south*10), int(north*10)+1):
                cells[x, y].append(i)
    folder.mkdir(parents=True, exist_ok=True)
    held, seen = defaultdict(list), [set() for _ in records]
    for r in records:
        (folder/(r["key"]+".ways")).unlink(missing_ok=True)

    def flush():
        for i, rows in held.items():
            with (folder/(records[i]["key"]+".ways")).open("ab") as f:
                pickle.dump(rows, f, protocol=5)
        held.clear()

    count = 0
    for path in extracts:
        for way in osmium.FileProcessor(str(path)).with_locations().with_filter(osmium.filter.KeyFilter("highway")):
            if not way.is_way():
                continue
            owners = set()

            def inside(nodes):
                for n in nodes:
                    for i in cells.get((int(n.lon*10), int(n.lat*10)), ()):
                        w, s, e, t = boxes[i]
                        if i not in owners and w <= n.lon <= e and s <= n.lat <= t:
                            owners.add(i)
                return bool(owners)

            found = row(way, inside)
            for i in owners if found else ():
                if way.id not in seen[i]:
                    seen[i].add(way.id)
                    held[i].append(found)
                    count += 1
            if count > 400000:
                flush()
                count = 0
        flush()
        count = 0
        print(path.name, sum(map(len, seen)), "ways", flush=True)


def ways(folder, key):
    out = []
    path = folder/(key+".ways")
    if path.exists():
        with path.open("rb") as f:
            while True:
                try:
                    out += pickle.load(f)
                except EOFError:
                    return out
    return out


def size(tags, lanes, one):
    return cross_section(tags["highway"], lanes, one, city.number(tags.get("width")))


class Page:
    """One 2 km batch of quads: position 3, normal 3, UV 2, style and ground."""
    def __init__(self, head, body):
        self.x, self.z, vertices, self.indices = head[:4]
        n = vertices
        f = np.frombuffer(body, "<f4", n*10)
        self.q = np.concatenate([f[:n*3].reshape(-1, 3), f[n*3:n*6].reshape(-1, 3), f[n*6:n*8].reshape(-1, 2), f[n*8:].reshape(-1, 2)], axis=1
                                ).reshape(-1, 4, 10).astype("<f4")
        self.top = int(np.count_nonzero(self.q[:, 0, 8] > 0.))

    def packed(self):
        v = self.q.reshape(-1, 10)
        index = 4*np.arange(len(self.q), dtype="<u4")[:, None]+np.array([0, 1, 2, 0, 2, 3], dtype="<u4")
        body = b"".join(v[:, a:b].tobytes() for a, b in ((0, 3), (3, 6), (6, 8), (8, 10)))+index.tobytes()
        packed = zlib.compress(body, 1)
        return struct.pack("<iiIIII", self.x, self.z, len(v), index.size, len(body), len(packed))+packed


def pages(path):
    for head, body in street_pages.pages(path.read_bytes()):
        yield Page(head, body)


MATCH = 1., 1., 1., .03


def storey(top, ground):
    """Height that tells two roads on one point apart. Two districts can hold
    another ground below the same road, native/shaders/road.gdshader puts it there."""
    return np.where(top-ground < .94, 0., top)


def rural(xy, city_folder):
    """No occupied blocks around: below the level that road lamps ask for."""
    return road_lamps.luminous_density(city_folder)(xy) < 14


class Network:
    """Sampled way centre lines for matching, and the crossings between them."""
    def __init__(self, rows, city_folder):
        self.tier, self.width, self.strip, self.old, self.lanes, self.link, self.one = ([] for _ in range(7))
        at, direction, owner = [], [], []
        meet = defaultdict(set)
        for i, (tags, old, lanes, one, xy, refs) in enumerate(rows):
            kind = tags["highway"]
            width, painted, strip = size(tags, lanes, one)
            tier = classify(kind, tags.get("motorroad") == "yes")
            self.tier.append(tier)
            self.width.append(width)
            self.strip.append(strip)
            self.old.append(np.clip(old, 2.8, 32.))
            self.lanes.append(min(painted, 15))
            self.link.append(kind.endswith("_link"))
            self.one.append(one)
            step = np.diff(xy, axis=0)
            length = np.hypot(*step.T)
            for a, d, n in zip(xy, step, length):
                if n < .05:
                    continue
                t = np.arange(0., n, 6.)[:, None]
                at.append(a+d/n*t)
                direction.append(np.repeat(d[None]/n, len(t), axis=0))
                owner.append(np.full(len(t), i))
            for j, ref in enumerate(refs):
                meet[ref].add((i, 0 < j < len(refs)-1))
                if j in (0, len(refs)-1):
                    meet[ref].add((i, True, "end"))
        self.at, self.direction, self.owner = np.concatenate(at), np.concatenate(direction), np.concatenate(owner)
        self.tree = cKDTree(self.at)
        for name in ("tier", "width", "strip", "old", "lanes", "link", "one"):
            setattr(self, name, np.array(getattr(self, name)))
        nodes = {}
        for *_, xy, refs in rows:
            nodes.update(zip(refs, xy))
        cross = [ref for ref, users in meet.items() if len({u[0] for u in users}) > 2 or (len({u[0] for u in users}) == 2 and any(u[1] is True and len(u) == 2 for u in users))]
        self.crossings = cKDTree(np.array([nodes[r] for r in cross]))

    def match(self, middle, heading, width):
        """Index of the way under each quad, or -1."""
        found = np.full(len(middle), -1)
        cost = np.full(len(middle), np.inf)
        near, ids = self.tree.query(middle, k=24, distance_upper_bound=9., workers=2)
        for k in range(ids.shape[1]):
            ok = np.isfinite(near[:, k])
            i = np.flatnonzero(ok)
            s = ids[i, k]
            d = middle[i]-self.at[s]
            side = np.abs(d[:, 0]*self.direction[s, 1]-d[:, 1]*self.direction[s, 0])
            turn = np.abs((heading[i]*self.direction[s]).sum(1))
            o = self.owner[s]
            fit = side+3.*np.minimum(np.abs(self.old[o]-width[i, None]).min(1), 2.)
            use = (turn > .92) & (side < 2.2) & (fit < cost[i])
            cost[i[use]], found[i[use]] = fit[use], o[use]
        return found


def shift(points, start, end, side0, side1, move):
    """Push points outward, away from the axis of their quad, by one length at its start and one at its end."""
    out = points.copy()
    for k, (centre, side) in enumerate(((start, side0), (start, side0), (end, side1), (end, side1))):
        across = ((points[:, k, ::2]-centre)*side).sum(1)
        out[:, k, ::2] += side*(np.sign(across)*move[:, k//2])[:, None]
    return out


def widen(book, key, net, city_folder, border=None):
    """New quads of one district. `border` has the widths that the districts around it gave to the shared ends."""
    meta = json.loads((city_folder/(key+".json")).read_text("utf8"))
    lat, lon = meta["origin"]
    delta, scale = offsets(lon, lat, *meta["scale"])
    batch = list(pages(city_folder/(key+".roads")))
    stats = Counter()
    tops = np.concatenate([p.q[:p.top] for p in batch]).astype(float)
    page = np.repeat(np.arange(len(batch)), [p.top for p in batch])
    start, end = tops[:, :2, :3:2].mean(1), tops[:, 2:, :3:2].mean(1)
    half0, half1 = (tops[:, 1, :3:2]-tops[:, 0, :3:2])*.5, (tops[:, 2, :3:2]-tops[:, 3, :3:2])*.5
    side0, side1 = (h/np.maximum(1e-6, np.hypot(*h.T))[:, None] for h in (half0, half1))
    axis = end-start
    axis /= np.maximum(1e-6, np.hypot(*axis.T))[:, None]
    middle = (start+end)*.5
    style = tops[:, 0, 8]
    flags = np.floor(style/64.).astype(int)
    width = style-64.*flags
    raised = np.max(tops[:, ::2, 1]-tops[:, ::2, 9], axis=1) > .05
    way = net.match(middle*scale+delta, axis*scale/np.hypot(*(axis*scale).T)[:, None], width)
    known = way >= 0
    dedicated = (flags & 3) == 3
    known &= ~dedicated
    tier = np.where(known, net.tier[way], 0)
    # One answer for a whole way, so that its surface does not change at every
    # gap between the houses.
    span = np.hypot(*(end-start).T)
    country = rural(middle*scale+delta, city_folder)
    share = np.bincount(way[known], (span*country)[known], len(net.tier))/np.maximum(.01, np.bincount(way[known], span[known], len(net.tier)))
    country = np.where(known, share[way] > .5, country)
    tier[(tier == STREET) & country] = LANE
    # Outside the built-up area the strip is a narrow paved shoulder.
    target = np.where(known, np.minimum(32., net.width[way]+net.strip[way]*np.where(country, .4, 1.)), width)
    target[(tier == LANE)] = np.minimum(target[tier == LANE], 5.)
    stats.update({f"tier {t}": int((tier == t).sum()) for t in range(6)})
    # Leave a metre to each wall, and a metre between two carriageways.
    grow = (target-width)*.5
    walls = wall_points(city_folder, key)
    near = walls.query(middle, k=1, distance_upper_bound=40., workers=2)[0]
    reach = np.hypot(*(end-start).T)*.5
    close = np.flatnonzero((grow > 0) & (near < width*.5+grow+1.+reach))
    room = np.full(len(grow), np.inf)
    for i in close:
        q = walls.data[walls.query_ball_point(middle[i], width[i]*.5+grow[i]+1.+reach[i])]-middle[i]
        if len(q):
            along, across = np.abs(q@axis[i]), np.abs(q[:, 0]*axis[i, 1]-q[:, 1]*axis[i, 0])
            use = (along < reach[i]+.5) & (across > width[i]*.3)
            if use.any():
                room[i] = max(0., across[use].min()-1.-width[i]*.5)
                grow[i] = min(grow[i], room[i])
    hill = hillside(city_folder, meta, tops, start, end, side0, side1, width, np.where(known, grow, 0.))
    stats["decks held back by a slope"] = int((hill < grow).sum())
    room = np.minimum(room, hill)
    grow = np.minimum(grow, room)
    gap, pair = neighbours(middle, axis, width, raised, tops[:, 0, 1])
    both = np.isfinite(gap)
    spare = gap[both]-1.
    want = grow[both]+grow[pair[both]]
    tight = want > np.maximum(0., spare)
    part = np.where(tight, np.maximum(0., spare)/np.maximum(.01, want), 1.)
    i = np.flatnonzero(both)
    grow[i] = np.where(grow[i] > 0, grow[i]*np.clip(part, 0., 1.), grow[i])
    # One width along each way: a street does not pinch at every house.
    grow = np.minimum(settle(grow, way, known, middle), room)
    new = np.round(width+2.*grow, 1)
    new = np.where(known, new, width)
    level = axis, tops[:, 0, 1], tops[:, 2, 1]
    both_ends = np.column_stack([np.concatenate([start, end])*scale+delta, np.concatenate([storey(tops[:, c, 1], tops[:, c, 9]) for c in (0, 2)])])
    cap, hold = np.full(2*len(new), np.inf), 0.
    if border is not None and len(border):
        # Two roads can end on one point. The width they had tells them apart.
        d, i = cKDTree(border[:, :4]*MATCH).query(np.column_stack([both_ends, np.tile(width, 2)])*MATCH, distance_upper_bound=.15)
        cap[np.isfinite(d)] = border[i[np.isfinite(d)], 4]
        hold = np.where(np.isfinite(d), border[np.minimum(i, len(border)-1), 5], 0.)
    ends = taper(new, start, end, *level, span, tier, width+2.*room, cap=cap, hold=hold)
    ends[~known] = width[~known, None]
    for label, widths in (("before", np.repeat(width[:, None], 2, 1)), ("after", ends)):
        stats["bridge ends with a step "+label], stats["of them in the edge of the road "+label] = steps(widths, start, end, *level, raised, known)[:2]
    grow = (ends-width[:, None])*.5
    new = np.where(known, np.round(ends.mean(1), 1), width)
    lanes = np.where(known, np.clip(net.lanes[way], 1, 15), (flags >> 2) & 15)
    lanes = np.where(known & (tier <= 3), np.minimum(lanes, np.maximum(1, np.round(new/3.2).astype(int))), lanes)
    code = np.where(known, (flags & 3) | (lanes << 2) | (flags & 64) | tier*TIER_BIT | net.link[way]*LINK, flags)
    cut = openings(start*scale+delta, end*scale+delta, net.crossings)
    strips = medians(middle, start, end, axis, span*(cut[:, 1]-cut[:, 0]), new, raised, tops[:, 0, 1], tier, way, net)
    first = 0
    for number, p in enumerate(batch):
        n = p.top
        s = slice(first, first+n)
        first += n
        q = p.q.astype(float)
        top = q[:n]
        top[:, :, :3] = shift(top[:, :, :3], start[s], end[s], side0[s], side1[s], grow[s])
        top[:, :, 6] *= (ends[s]/width[s][:, None])[:, [0, 0, 1, 1]]
        top[:, :, 8] = (code[s]*64.+new[s])[:, None]
        if len(q) > n:
            rest = q[n:]
            a = rest[:, :2, :3:2].mean(1)
            tree = cKDTree(start[s])
            d, ids = tree.query(a, k=np.arange(1, min(24, n)+1), distance_upper_bound=24., workers=2)
            best, cost = np.full(len(rest), -1), np.full(len(rest), np.inf)
            for k in range(ids.shape[1]):
                ok = np.flatnonzero(np.isfinite(d[:, k]))
                j = ids[ok, k]
                same = np.abs(tops[s][j, 0, 7]-rest[ok, 0, 7])+np.abs(tops[s][j, 2, 7]-rest[ok, 2, 7])
                along = np.abs(((a[ok]-start[s][j])*axis[s][j]).sum(1))
                across = np.abs(((a[ok]-start[s][j])*side0[s][j]).sum(1))-width[s][j]*.5
                fit = same*10.+along+np.maximum(0., across)*5.
                use = (fit < cost[ok]) & (same < .02) & (along < .3) & (across < .1)
                cost[ok[use]], best[ok[use]] = fit[use], j[use]
            use = best >= 0
            stats["bridge faces"] += len(rest)
            stats["bridge faces without a road"] += int((~use).sum())
            j = best[use]
            rest[use, :, :3] = shift(rest[use, :, :3], start[s][j], end[s][j], side0[s][j], side1[s][j], grow[s][j])
            soffit = use & (rest[:, 0, 8] == -1.)
            rest[soffit, 1:3, 6] = ends[s][best[soffit]]
        added = furniture(top, start[s], end[s], side0[s], side1[s], ends[s], tier[s], net, way[s], strips[s], cut[s], raised[s])
        stats["median and rail faces"] += len(added)
        p.q = np.concatenate([top, q[n:], added]).astype("<f4")
    book["stats"] = dict(stats)
    return batch, dict(start=start, end=end, side0=side0, side1=side1, axis=axis, grow=grow, width=width, new=new, corner=tops[:, :, :3], page=page,
                       tier=tier, ends=np.column_stack([both_ends, ends.T.ravel(), np.tile(width, 2)])[np.tile(known, 2)])


def hillside(city_folder, meta, tops, start, end, side0, side1, width, grow, clear=.9, step=.25):
    """Growth on each side that keeps the edge of a deck out of a slope beside it.

    The edge moves out level. Close to the ground, below `clear`, a deck is
    landing and its edge may run into the bank.
    """
    ground = city_regrade.Ground(city_folder)
    (lat, lon), (east, north) = meta["origin"], meta["scale"]
    room = np.full(len(grow), np.inf)
    rows = np.flatnonzero((grow > 0.) & (np.max(tops[:, :, 1]-tops[:, :, 9], axis=1) > .05))

    def height(points, level):
        return level-ground(lat-points[:, 1]/north, lon+points[:, 0]/east)[0]

    for t in (0., .25, .5, .75, 1.):
        i = rows
        centre = start[i]*(1.-t)+end[i]*t
        # Corners 0 and 3 lie on one side, 1 and 2 on the other.
        levels = [tops[i, a, 1]*(1.-t)+tops[i, b, 1]*t for a, b in ((0, 3), (1, 2))]
        high = height(centre, (levels[0]+levels[1])*.5) > clear
        side = side0[i]*(1.-t)+side1[i]*t
        for sign, level in ((-1., levels[0]), (1., levels[1])):
            j = np.flatnonzero(high)
            out = 0.
            while len(j):
                out += step
                j = j[out-step < grow[i[j]]]
                if not len(j):
                    break
                edge = centre[j]+sign*side[j]*(width[i[j]]*.5+out)[:, None]
                met = height(edge, level[j]) < .02
                room[i[j[met]]] = np.minimum(room[i[j[met]]], out-step)
                j = j[~met]
    return room


def wall_points(city_folder, key):
    """Ground outline of every building, about every two metres."""
    out = []
    for head, body in street_pages.pages((city_folder/(key+".walls")).read_bytes()):
        out.append(np.frombuffer(body, "<f4", head[2]*3).reshape(-1, 3)[:, ::2])
    with (city_folder/(key+".blocks")).open("rb") as f:
        n = struct.unpack("<4sI4d", f.read(40))[1]
        b = np.fromfile(f, "<f4").reshape(n, 10)
    b = b[b[:, 9] < 2.]
    c, s = np.cos(b[:, 6]), np.sin(b[:, 6])
    for u in np.linspace(-.5, .5, 7):
        for v in (-.5, .5):
            for x, z in ((u*b[:, 3], v*b[:, 5]), (v*b[:, 3], u*b[:, 5])):
                out.append(np.stack([b[:, 0]+c*x+s*z, b[:, 1]-s*x+c*z], axis=1))
    return cKDTree(np.unique(np.round(np.concatenate(out).astype(float), 1), axis=0))


def neighbours(middle, axis, width, raised, level):
    """Clear strip to the closest parallel road on the left at the same height."""
    tree = cKDTree(middle)
    gap, pair = np.full(len(middle), np.inf), np.full(len(middle), -1)
    ids = tree.query(middle, k=28, distance_upper_bound=46., workers=2)[1]
    for k in range(1, ids.shape[1]):
        i = np.flatnonzero(ids[:, k] < len(middle))
        j = ids[i, k]
        d = middle[j]-middle[i]
        # The side vector of a quad is to the right of travel.
        left = d[:, 0]*axis[i, 1]-d[:, 1]*axis[i, 0]
        along = np.abs((d*axis[i]).sum(1))
        parallel = np.abs((axis[i]*axis[j]).sum(1)) > .97
        clear = left-(width[i]+width[j])*.5
        use = parallel & (left > 2.) & (along < 24.) & (np.abs(level[i]-level[j]) < 1.5) & (raised[i] == raised[j]) & (clear < gap[i])
        gap[i[use]], pair[i[use]] = clear[use], j[use]
    return gap, pair


def settle(grow, way, known, middle):
    """Lower quartile over 120 m along one way, so a limit is approached gently."""
    out = grow.copy()
    order = np.argsort(way, kind="stable")
    order = order[known[order]]
    for ids in np.split(order, np.flatnonzero(np.diff(way[order]))+1):
        if len(ids) < 2 or np.ptp(grow[ids]) < .05:
            continue
        near = cKDTree(middle[ids]).query_ball_point(middle[ids], 60.)
        out[ids] = [np.quantile(grow[ids[n]], .25) for n in near]
    return out


def openings(start, end, crossings, clear=16., steps=33):
    """First and last fraction of each quad that keeps clear of the crossings."""
    cut = np.tile([0., 1.], (len(start), 1))
    reach = np.hypot(*(end-start).T)*.5
    ids = np.flatnonzero(crossings.query((start+end)*.5, workers=2)[0] < clear+reach)
    t = np.linspace(0., 1., steps)
    at = start[ids, None]+(end-start)[ids, None]*t[:, None]
    free = crossings.query(at.reshape(-1, 2), workers=2)[0].reshape(-1, steps) >= clear
    for i, row in zip(ids, free):
        edge = np.flatnonzero(np.diff(np.concatenate([[False], row, [False]]).astype(int)))
        runs = edge.reshape(-1, 2)
        a, b = runs[np.argmax(runs[:, 1]-runs[:, 0])] if len(runs) else (0, 1)
        cut[i] = t[a], t[b-1]
    return cut


def joints(start, end, axis, low, high):
    """Ends of quads that lie on one point and face each other, by where the road goes on.

    Ends are numbered as all starts, then all ends. Where a road splits, the
    branch that keeps its direction and width best is the road itself. The
    others lie on its surface at the fork.
    """
    at = np.concatenate([np.column_stack([start, low]), np.column_stack([end, high])])
    # Direction in which the road leaves each end.
    out = np.concatenate([-axis, axis])
    pairs = cKDTree(at).query_pairs(.06, output_type="ndarray")
    turn = -(out[pairs[:, 0]]*out[pairs[:, 1]]).sum(1)
    return pairs[turn > .94], turn[turn > .94]


def through(pairs, turn, width, tier):
    """Of the joints, those between an end and its own continuation, and the rest."""
    n = len(width)
    cost = (1.-turn)*40.+np.abs(width[pairs[:, 0] % n]-width[pairs[:, 1] % n])*.5+2.*(tier[pairs[:, 0] % n] != tier[pairs[:, 1] % n])
    taken = np.zeros(2*n, bool)
    main = np.zeros(len(pairs), bool)
    for k in np.argsort(cost, kind="stable"):
        a, b = pairs[k]
        if not taken[a] and not taken[b]:
            taken[a] = taken[b] = main[k] = True
    return pairs[main], pairs[~main]


def taper(width, start, end, axis, low, high, span, tier, most, rate=.1, cap=np.inf, hold=0.):
    """Widths at both ends of each quad, so that roads that continue meet at one width.

    The wider one narrows by a metre in ten, a taper of 1:20 on each side. At a
    fork the main branch starts as wide as the road before it and narrows
    beyond the fork, so that no edge of the pavement ends in a step. `most` is
    the width that the walls next to a quad leave, and `cap` a limit at each
    end from outside. `hold` is the width of a road beyond the border that
    stays as it is: a narrower one here widens towards it.
    """
    n = len(width)
    pairs, turn = joints(start, end, axis, low, high)
    pairs, side = through(pairs, turn, width, tier)
    alone = np.ones(2*n, bool)
    alone[pairs.ravel()] = False
    branch = np.concatenate([side[alone[side[:, 0]]], side[alone[side[:, 1]]][:, ::-1]])
    flat = np.tile(width.astype(float), 2)
    other = np.concatenate([np.arange(n, 2*n), np.arange(n)])
    limit, most = np.tile(rate*span, 2), np.tile(np.maximum(width, most), 2)
    fork = np.zeros(2*n, bool)
    fork[side.ravel()] = True
    split = pairs[fork[pairs].any(1)]
    # Extra width at the forks, carried along the narrower road until it is used up.
    flat[split] = np.minimum(flat[split].max(1)[:, None], most[split])
    for _ in range(80):
        before = flat.copy()
        flat = np.minimum(most, np.maximum(flat, flat[other]-limit))
        joined = flat[pairs]
        raised = (joined > width[pairs % n]+1e-9).any(1)
        flat[pairs[raised]] = np.minimum(joined[raised].max(1)[:, None], most[pairs[raised]])
        if np.allclose(before, flat):
            break
    flat = np.minimum(flat, cap)
    for _ in range(200):
        before = flat.copy()
        flat[pairs] = flat[pairs].min(1)[:, None]
        # A branch stays within the surface that it leaves.
        np.minimum.at(flat, branch[:, 0], flat[branch[:, 1]])
        flat = np.minimum(flat, flat[other]+limit)
        if np.array_equal(before, flat):
            break
    flat[pairs] = flat[pairs].min(1)[:, None]
    if np.any(hold):
        for _ in range(200):
            before = flat.copy()
            flat = np.maximum(np.maximum(flat, hold), flat[other]-limit)
            flat[pairs] = flat[pairs].max(1)[:, None]
            if np.array_equal(before, flat):
                break
        flat = np.where(np.asarray(hold) > 0., hold, flat)
    return flat.reshape(2, n).T


def steps(ends, start, end, axis, low, high, raised, known, least=.5):
    """Ends of a bridge where the edge of the pavement jumps by more than `least` in width.

    Returns those against any road on the other side, and those that remain
    when the widest road on the other side is the one that counts.
    """
    n = len(ends)
    pairs, _ = joints(start, end, axis, low, high)
    flat, up, own = ends.T.ravel(), np.tile(raised, 2), np.tile(known, 2)
    facing = np.zeros(2*n)
    for a, b in ((0, 1), (1, 0)):
        np.maximum.at(facing, pairs[:, a], flat[pairs[:, b]])
    head = pairs[(up[pairs[:, 0]] != up[pairs[:, 1]]) & own[pairs].all(1)]
    every = np.abs(flat[head[:, 0]]-flat[head[:, 1]]) > least
    return int(every.sum()), int((every & ((flat[head]-facing[head]).max(1) > least)).sum()), head[every]


def medians(middle, start, end, axis, span, width, raised, level, tier, way, net):
    """Width of the strip each quad lays on its left, at its start and its end.

    Two carriageways in opposite directions each lay half of the strip between
    them. Beside a carriageway in the same direction the right one lays it all.
    """
    gap, pair = neighbours(middle, axis, width, raised, level)
    one = np.zeros(len(tier), bool)
    one[way >= 0] = net.one[way[way >= 0]] & ~net.link[way[way >= 0]]
    use = np.isfinite(gap) & (gap > .8) & (gap < 14.) & (tier > 0) & (tier <= 3) & one & ~raised & (span > .5)
    use[use] &= one[pair[use]] & (tier[pair[use]] <= 3)
    out = np.zeros((len(tier), 2))
    ids = np.flatnonzero(use)
    facing = (axis[ids]*axis[pair[ids]]).sum(1) < 0.
    part = np.where(facing, .5, 1.)*gap[ids]
    order = np.argsort(way[ids], kind="stable")
    ids, part = ids[order], part[order]
    for q in np.split(np.arange(len(ids)), np.flatnonzero(np.diff(way[ids]))+1):
        if not len(q):
            continue
        at = middle[ids[q]]
        near = cKDTree(at).query_ball_point(at, 45.)
        run = np.array([span[ids[q[n]]].sum() for n in near])
        smooth = np.array([np.quantile(part[q[n]], .25) for n in near])
        smooth[run < 40.] = 0.
        # Neighbouring quads meet at one width.
        shared = defaultdict(list)
        ends = [[(round(p[0], 1), round(p[1], 1)) for p in e[ids[q]]] for e in (start, end)]
        for e in ends:
            for key, w in zip(e, smooth):
                shared[key].append(w)
        for k, e in enumerate(ends):
            out[ids[q], k] = [np.mean(shared[key]) if min(shared[key]) > 0. else w for key, w in zip(e, smooth)]
    return out


def furniture(top, start, end, side0, side1, width, tier, net, way, strips, cut, raised):
    """Barrier, planted median and roadside rail of divided surface roads."""
    faces = []

    def add(use, offsets_, heights, style, normal=None):
        # Offsets along the side vectors, each a number, one per quad, or one
        # per quad for the start and for the end.
        q = np.zeros((len(use), 4, 10))
        a, b = (np.broadcast_to(np.asarray(o, float).reshape(-1, 2) if np.ndim(o) == 2 else np.asarray(o, float).reshape(-1, 1), (len(use), 2)) for o in offsets_)
        def between(first, last, side):
            t = cut[use, side].reshape((-1,)+(1,)*(first.ndim-1))
            return first+(last-first)*t

        for k, (off, y) in enumerate(((a, heights[0]), (b, heights[1]), (b, heights[1]), (a, heights[0]))):
            n = k//2
            q[:, k, :3:2] = between(start[use], end[use], n)+between(side0[use], side1[use], n)*between(off[:, 0], off[:, 1], n)[:, None]
            for m in (1, 7, 9):
                q[:, k, m] = between(top[use, 0, m], top[use, 2, m], n)
            q[:, k, 1] += y
        if normal is None:
            q[:, :, 4] = 1.
        else:
            q[:, :2, 3:6:2], q[:, 2:, 3:6:2] = side0[use, None]*normal, side1[use, None]*normal
        # Across the strip, or up a standing face.
        q[:, 1, 6], q[:, 2, 6] = np.abs(b-a).T if normal is None else np.full((2, len(use)), abs(heights[1]-heights[0]))
        q[:, :, 8] = style
        # The renderer turns the normal of a face seen from behind. Its front
        # is the side from which the corners run clockwise.
        across = np.cross(q[:, 1, :3]-q[:, 0, :3], q[:, 2, :3]-q[:, 0, :3])
        back = (across*q[:, 0, 3:6]).sum(1) > 0.
        q[back] = q[back][:, [3, 2, 1, 0]]
        faces.append(q)

    def wall(use, inner, thick, height, style):
        inner = np.broadcast_to(np.asarray(inner, float).reshape(len(use), -1), (len(use), 2))
        outer = inner-np.broadcast_to(np.asarray(thick, float).reshape(-1, 1) if np.ndim(thick) < 2 else thick, (len(use), 2))
        add(use, (inner, inner), (0., height), style, 1.)
        add(use, (outer, outer), (0., height), style, -1.)
        add(use, (outer, inner), (height, height), style)

    one = np.zeros(len(tier), bool)
    one[way >= 0] = net.one[way[way >= 0]]
    link = np.zeros(len(tier), bool)
    link[way >= 0] = net.link[way[way >= 0]]
    clear = ((cut[:, 1]-cut[:, 0])*np.hypot(*(end-start).T) > .5) & ~raised & one & ~link
    half = width*.5  # at the start and at the end
    strip = np.flatnonzero(strips.max(1) > 0.)
    if len(strip):
        edge = -half[strip]
        add(strip, (edge-strips[strip], edge), (.12, .12), VERGE)
        body = strip[(tier[strip] >= 2) & (strips[strip].min(1) > .7)]
        if len(body):
            deep = np.minimum(strips[body]-.35, .9)
            wall(body, -half[body]-strips[body]+deep, deep, .86, HEDGE)
    motor = np.flatnonzero(clear & (tier == 1))
    if len(motor):
        wall(motor, half[motor]+.42, .1, .74, RAIL)
        divided = motor[strips[motor].min(1) > .5]
        if len(divided):
            wall(divided, -half[divided]-.32, .1, .74, RAIL)
    return np.concatenate(faces) if faces else np.zeros((0, 4, 10))


def volumes(city_folder, output, key, road):
    """Move the contact spans and deck boxes of the same quads."""
    corner = {}
    for i, c in enumerate(np.round(road["corner"][:, [0, 1, 2]].reshape(-1, 9), 2)):
        corner[c[:3].tobytes(), c[6:9].tobytes()] = i
    raw = bytearray((city_folder/(key+".spans")).read_bytes())
    n = struct.unpack_from("<I", raw, 4)[0]
    rows = np.frombuffer(raw, "<f4", n*25, 8).reshape(n, 25).astype(float)
    p = rows[:, :24].reshape(n, 2, 4, 3)
    found = np.array([corner.get((np.round(a, 2).tobytes(), np.round(b, 2).tobytes()), -1) for a, b in zip(p[:, 0, 0], p[:, 1, 1])], dtype=int)
    use = np.flatnonzero(found >= 0)
    j = found[use]
    for k, side in enumerate((road["side0"], road["side1"])):
        for m, sign in enumerate((-1, 1, -1, 1)):
            p[use, k, m, ::2] += side[j]*(sign*road["grow"][j, k])[:, None]
    rows[:, :24] = p.reshape(n, 24)
    (output/(key+".spans")).write_bytes(bytes(raw[:8])+rows.astype("<f4").tobytes()+bytes(raw[8+n*100:]))
    head = (city_folder/(key+".blocks")).read_bytes()
    b = np.frombuffer(head, "<f4", offset=40).reshape(-1, 10).copy()
    deck = np.flatnonzero((b[:, 9] >= 2.) & (b[:, 7] == 5.))
    centre = (road["start"]+road["end"])*.5
    d, i = cKDTree(centre).query(b[deck, :2].astype(float), distance_upper_bound=.35)
    ok = np.isfinite(d)
    ratio = road["new"][i[ok]]/road["width"][i[ok]]
    b[deck[ok], 5] *= ratio.astype("<f4")
    (output/(key+".blocks")).write_bytes(head[:40]+b.astype("<f4").tobytes())
    return {"spans": n, "spans without a road": int((found < 0).sum()), "deck boxes": len(deck), "deck boxes without a road": int((~ok).sum())}


def lamps(before, after, keys):
    """Exchange the lamps of some districts for those of their new kerbs."""
    import shards
    raw = shards.read(before, "roadlights.batches")
    at, rows = 8, []
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        x, z, n, size_ = struct.unpack_from("<iiII", raw, at)
        v = np.frombuffer(zlib.decompress(raw[at+16:at+16+size_]), "<f4").reshape(n, 16)
        rows.append(np.column_stack((v[:, [3, 11]]+(np.array([x, z])+.5)*road_lamps.TILE, v[:, 7], v[:, 12], v[:, 10]*-1., v[:, 2], v[:, 13:15],
                                     (v[:, 7]-v[:, 12]) > .55, v[:, 15])))
        at += 16+size_
    rows = np.concatenate(rows).astype(float)
    own = road_lamps.propose(before, keys)
    d = cKDTree(own[:, :2]).query(rows[:, :2], distance_upper_bound=.3)[0]
    keep = rows[~np.isfinite(d)]
    new = road_lamps.prune(after, keys, road_lamps.propose(after, keys))
    near = cKDTree(keep[:, :3]).query(new[:, :3], distance_upper_bound=8.)[0]
    road_lamps.write(np.concatenate([keep, new[~np.isfinite(near)]]), after)


def survey(job):
    """First pass: the widths at the ends near the border of one district."""
    key, work, folder = job
    rows = ways(work, key)
    if not rows or not next(pages(folder/(key+".roads")), None):
        return key, None
    _, road = widen({}, key, Network(rows, folder), folder)
    return key, road["ends"]


def district(job):
    key, work, folder, output, border = job
    rows = ways(work, key)
    book = {}
    batch, road = widen(book, key, Network(rows, folder), folder, border)
    (output/(key+".roads")).write_bytes(street_pages.compact(struct.pack("<4sI", b"WL01", len(batch))+b"".join(p.packed() for p in batch)))
    solid = volumes(folder, output, key, road)
    wide = {t: [np.round(np.percentile(road[k][road["tier"] == t], [10, 50, 90]), 1).tolist() for k in ("width", "new")]
            for t in range(1, 6) if (road["tier"] == t).any()}
    return key, {**book["stats"], **solid, "width before and after": wide}, road["ends"]


def shared(found, rim=.15, fixed=()):
    """Per district, the ends that another district also has: place, width before,
    the narrower of the new widths, and the width itself where the other district
    is fixed. Rows of `found` hold the place, the new width and the one before."""
    keys = [k for k, e in found.items() if e is not None]
    at = np.concatenate([found[k] for k in keys])
    owner = np.repeat(np.arange(len(keys)), [len(found[k]) for k in keys])
    pairs = cKDTree(at[:, :3]).query_pairs(rim, output_type="ndarray")
    pairs = pairs[owner[pairs[:, 0]] != owner[pairs[:, 1]]]
    both = np.concatenate([pairs, pairs[:, ::-1]])
    # Where several roads end on the point, the one of the same width goes on.
    far = np.abs(at[both[:, 0], 4]-at[both[:, 1], 4])
    both = both[np.lexsort((far, both[:, 0]))]
    both = both[np.unique(both[:, 0], return_index=True)[1]]
    gap = np.abs(at[pairs[:, 0], 3]-at[pairs[:, 1], 3])
    still = np.array([k in fixed for k in keys])[owner[both[:, 1]]]
    rows = np.column_stack([at[both[:, 0]][:, [0, 1, 2, 4]], at[both, 3].min(1), np.where(still, at[both[:, 1], 3], 0.)])
    return {k: rows[owner[both[:, 0]] == i] for i, k in enumerate(keys)}, gap


def standing(job):
    """Ends and widths of the roads of a district that is not widened now."""
    key, folder = job
    meta = json.loads((folder/(key+".json")).read_text("utf8"))
    lat, lon = meta["origin"]
    delta, scale = offsets(lon, lat, *meta["scale"])
    tops = [p.q[:p.top, :, :3].astype(float) for p in pages(folder/(key+".roads"))]
    if not tops:
        return key, None
    q = np.concatenate(tops)
    left, right = (np.concatenate([q[:, a], q[:, b]]) for a, b in ((0, 3), (1, 2)))
    middle = (left+right)*.5
    width = np.hypot(*(left-right)[:, ::2].T)
    ground = np.concatenate([p.q[:p.top, :, 9].astype(float) for p in pages(folder/(key+".roads"))])
    low = np.concatenate([ground[:, [0, 1]].mean(1), ground[:, [3, 2]].mean(1)])
    return key, np.column_stack([middle[:, ::2]*scale+delta, storey(middle[:, 1], low), width, width])


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("keys", nargs="*")
    cli.add_argument("--extract", type=Path, nargs="+", help="read the ways again")
    cli.add_argument("--work", type=Path, required=True)
    cli.add_argument("--city", type=Path, default=CITY)
    cli.add_argument("--output", type=Path, required=True, help="a copy of the city folder")
    cli.add_argument("--jobs", type=int, default=4)
    args = cli.parse_args()
    if args.output.resolve() == args.city.resolve():
        cli.error("--output must be a copy, a district cannot be widened twice")
    registry = json.loads((args.city/"districts.json").read_text("utf8"))
    records = [r for r in registry if not args.keys or r["key"] in args.keys]
    if args.extract:
        gather(args.extract, records, args.work)
    keys = [r["key"] for r in records]
    with ProcessPoolExecutor(args.jobs) as pool:
        found = dict(pool.map(survey, [(k, args.work, args.city) for k in keys]))
        # Roads that go on into a district left as it is narrow to its width.
        beside = [r["key"] for r in registry if r["key"] not in keys and any(
            abs(r["lon"]-o["lon"]) < (r["width"]+o["width"])/180_000.+.02 and abs(r["lat"]-o["lat"]) < (r["height"]+o["height"])/220_000.+.02 for o in records)]
        found.update(pool.map(standing, [(k, args.city) for k in beside]))
        border, gap = shared(found, fixed=set(beside))
        print("border ends", len(gap), "apart by more than 0.5 m before", int((gap > .5).sum()), flush=True)
        keys = [k for k in keys if found[k] is not None]
        book = {}
        for key, stats, ends in pool.map(district, [(k, args.work, args.city, args.output, border[k]) for k in keys]):
            book[key], found[key] = stats, ends
            print(key, json.dumps(stats), flush=True)
    gap = shared(found)[1]
    print("after", int((gap > .5).sum()))
    (args.work/"tiers.json").write_text(json.dumps(book, indent=1)+"\n", "utf8")
    lamps(args.city, args.output, keys)


if __name__ == "__main__":
    main()
