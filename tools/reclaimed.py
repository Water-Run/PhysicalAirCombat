# SPDX-License-Identifier: GPL-3.0-or-later
"""Find land that is newer than the land cover and give it a height.

python tools/reclaimed.py [--check] [--banks OLD_SHORE_GRADES] [--leave LIST...]

The land cover is of 2021. The coastline, the mapped water and the roads are
of December 2026. Where they disagree the newer map wins, but not on the word
of the coastline alone: lagoons and ponds lie inside it as well. A node counts
as land when the archive has sea there, the coastline has land, no water is
mapped, and one of these holds.

- Streets drawn after 2021 lie around it, at least 1.5 km on one km2.
- A drawn road without a bridge crosses its cell below the drawn waterline,
  outside mapped water.
  Roads tagged as embankments count outside the coastline too.

- It lies in a mapped fish pond or salt pan, or on the dykes within 60 m of one.
  These keep one metre like the ponds of strait.low, and the water layer draws
  them. Rivers, canals, lagoons and harbours stay at the sea.

Islands that fall between the nodes stay out. strait_islets.py draws them with
their own outline, and a raised node would replace it. It has to have run once
with --extract.

There is no survey of these heights. Each node takes the inverse distance mean
of the eight nearest dry nodes, between 1 and 4 m. The result is one list,
data/terrain/reclaimed.json. bake_terrain.py puts the heights into the archive
that the picture, the water depth and the ground contact all read, and
land_cover.py takes the filled blocks out of the water colour. Run it after
coast_water.py and before any road is baked.

Roads and tracks that were fitted before the fill can break beside it. Once
the city has been seated, deck_steps.py finds those places and --leave keeps
the nodes around them in the sea. They are listed as left, and as kept too, so
coast_water.py has to run again.

Areas are listed as reclaimed_deg in data/strait.json. Map data (c)
OpenStreetMap contributors, ODbL 1.0.
"""
import argparse
import json
from pathlib import Path

import numpy as np
from scipy.ndimage import label, uniform_filter
from scipy.spatial import cKDTree

from bake_terrain import CACHE, DATA, DEST, EAST, KINDS, R, RECLAIMED, SOUTH, WEST, fetch, grid, strait_sea

SURVEYED = 1_017_200_000  # first way number of 2022
STREETS = {"trunk", "primary", "secondary", "tertiary", "residential", "living_street", "unclassified"}
DENSE = 1.5               # km of newer streets on one km2
BLOCK = 300               # street cells in a degree, 370 m
NEAR, LOW, HIGH = 60., 1, 4
DYKE = 60.                # metres from the edge of a pond
DRAWN = -.5               # ground.gdshader draws the sea below this height
METRES = np.array([102_500., 110_790.])
COLUMNS = (EAST-WEST)*R+1
CREDIT = "© OpenStreetMap contributors, ODbL 1.0"


def numbers(nodes):
    """Lattice ids, west to east and south to north."""
    return (nodes[:, 1]-SOUTH*R)*COLUMNS+nodes[:, 0]-WEST*R


def along(p, metres=40.):
    """Points on a line at most this far apart, and the length each stands for."""
    step = p[1:]-p[:-1]
    size = np.hypot(step[:, 0]*111_320*np.cos(np.radians(p[1:, 1])), step[:, 1]*110_790)
    count = np.maximum(1, np.ceil(size/metres).astype(int))
    i = np.repeat(np.arange(len(step)), count)
    t = np.concatenate([(np.arange(k)+.5)/k for k in count])[:, None]
    return p[i]+step[i]*t, (size/count)[i]


def roads(source, keys, box):
    """Density of the newer streets, points on drawn ground-level roads and on embankments."""
    import osmium
    from transport_source import mode
    w, s, e, n = box
    length = np.zeros((round((n-s)*BLOCK), round((e-w)*BLOCK)))
    seen, ground, walls = set(), [np.zeros((0, 2))], [np.zeros((0, 2))]
    for key in keys:
        reader = osmium.FileProcessor(str(source/(key+"-261225.osm.pbf"))).with_locations()
        for way in reader.with_filter(osmium.filter.KeyFilter("highway")):
            if not way.is_way() or way.id in seen:
                continue
            t = way.tags
            street = way.id >= SURVEYED and t["highway"].removesuffix("_link") in STREETS
            drawn = mode(t, False)
            if t.get("bridge", "no") != "no" or t.get("tunnel", "no") != "no" or drawn is not None and drawn[1] != 0:
                continue
            if drawn is None and not street:
                continue
            p = np.array([(q.lon, q.lat) for q in way.nodes if q.location.valid()])
            if len(p) < 2 or p[:, 0].max() < w or p[:, 0].min() > e or p[:, 1].max() < s or p[:, 1].min() > n:
                continue
            seen.add(way.id)
            at, metres = along(p)
            here = (at[:, 0] > w) & (at[:, 0] < e-1/R) & (at[:, 1] > s) & (at[:, 1] < n-1/R)
            at, metres = at[here], metres[here]
            if drawn is not None:
                wall = t.get("embankment", "no") != "no" or t.get("man_made") in ("embankment", "dyke", "breakwater")
                (walls if wall else ground).append(at)
            if street:
                x, y = ((at-[w, s])*BLOCK).astype(int).T
                np.add.at(length, (y, x), metres/1000)
    return density(length, s), np.concatenate(ground), np.concatenate(walls)


def ponds(source, keys, box):
    """Mapped ponds, and every other mapped water."""
    import osmium
    import shapely as sp
    writer, shapes = osmium.geom.WKBFactory(), ([], [])
    for key in keys:
        areas = osmium.FileProcessor(str(source/(key+"-261225.osm.pbf"))).with_areas()
        for area in areas.with_filter(osmium.filter.KeyFilter("natural", "landuse", "waterway")):
            if not area.is_area():
                continue
            t = area.tags
            pond = is_pond(t)
            if not pond and t.get("natural") != "water" and t.get("waterway") not in ("riverbank", "dock"):
                continue
            try:
                shapes[not pond].append(bytes.fromhex(writer.create_multipolygon(area)))
            except RuntimeError:
                continue
    w, s, e, n = box
    trees = []
    for raw in shapes:
        g = sp.from_wkb(raw)
        b = sp.bounds(g)
        trees.append(sp.STRtree(g[(b[:, 0] < e) & (b[:, 2] > w) & (b[:, 1] < n) & (b[:, 3] > s)]))
    return trees


def is_pond(t):
    """Ponds behind dykes. Water without a kind may be anything and does not count."""
    kind = t.get("water")
    if kind not in (None, "pond", "fishpond", "salt_pond"):
        return False
    return kind is not None or t.get("landuse") in ("aquaculture", "salt_pond")


def density(length, south):
    """Kilometres on one km2, over five by five cells."""
    lat = south+(np.arange(len(length))+.5)/BLOCK
    area = (111.32/BLOCK)*(110.79/BLOCK)*np.cos(np.radians(lat))[:, None]
    return uniform_filter(length, 5, mode="constant")/area


def supports(points, sea):
    """Lattice nodes that carry a road, where the archive has sea. `sea` maps nodes to True."""
    cell = np.floor(points*R).astype(np.int64)
    nodes = np.unique((cell[:, None]+[[0, 0], [1, 0], [0, 1], [1, 1]]).reshape(-1, 2), axis=0)
    return nodes[sea(nodes)]


def levels(nodes, dry, height):
    """Inverse distance mean of the dry ground around each node, 1 to 4 m."""
    if not len(nodes):
        return np.zeros(0, np.int64)
    distance, near = cKDTree(dry/R*METRES).query(nodes/R*METRES, k=8)
    weight = 1/np.maximum(distance, NEAR)**2
    mean = (height[near]*weight).sum(1)/weight.sum(1)
    return np.clip(np.rint(mean), LOW, HIGH).astype(np.int64)


def heights(box, held):
    """The archive of a box as it is without this step, dry at the given shore supports.

    coast_footings.py runs after the fill and finds more of them, so the list
    in use when the land was found belongs to the record."""
    rows, cols = np.divmod(held, COLUMNS)
    w, s, e, n = (int(np.floor(v)) if k < 2 else int(np.ceil(v)) for k, v in enumerate(box))
    out = np.zeros(((n-s)*R+1, (e-w)*R+1), np.int16)
    for lat in range(s, n):
        for lon in range(w, e):
            sea = strait_sea(lon, lat, supports=False)
            y, x = rows-(lat-SOUTH)*R, cols-(lon-WEST)*R
            here = (y >= 0) & (y <= R) & (x >= 0) & (x <= R)
            sea[y[here], x[here]] = False
            out[(lat-s)*R:(lat-s+1)*R+1, (lon-w)*R:(lon-w+1)*R+1] = grid(fetch((lon, lat))[0], lon, lat, ocean=sea, reclaimed=False)
    return out, np.array([w*R, s*R])


def afloat(field, at):
    """Points on the lattice whose ground is drawn as sea."""
    i, j = np.floor(at).astype(np.int64).T
    u, v = (at-np.floor(at)).T
    low, high = field[j, i]*(1-u)+field[j, i+1]*u, field[j+1, i]*(1-u)+field[j+1, i+1]*u
    return low*(1-v)+high*v < DRAWN


def missed(shapes, archive, corner):
    """Islands that lie between the nodes. strait_islets.py gives them a mesh of their own, with their true outline."""
    import shapely as sp
    out = []
    for shape in shapes:
        x0, y0, x1, y1 = np.array(shape.bounds)*R-np.tile(corner, 2)
        if shape.area > .05 or x0 < 0 or y0 < 0 or x1 >= archive.shape[1]-1 or y1 >= archive.shape[0]-1:
            continue
        x, y = np.arange(int(np.ceil(x0)), int(x1)+1), np.arange(int(np.ceil(y0)), int(y1)+1)
        u, v = np.meshgrid(x, y)
        if np.any(archive[v, u][sp.contains_xy(shape, (u+corner[0])/R, (v+corner[1])/R)] > 0):
            continue
        at = shape.representative_point()
        u, v = at.x*R-corner[0], at.y*R-corner[1]
        i, j = int(u), int(v)
        row = archive[j:j+2, i]*(1-u+i)+archive[j:j+2, i+1]*(u-i)
        if row[0]*(1-v+j)+row[1]*(v-j) <= 0:
            out.append(shape)
    return out


def survey(source, box, keys, db, water, graded, held, left):
    """Nodes and heights of the blocks, of the roads and of the ponds in one box."""
    import shapely as sp
    from shore_grades import inside, runways
    from strait_islets import islands
    w, s, e, n = box
    archive, corner = heights(box, held)
    fixed = np.zeros(archive.shape, bool)
    gy, gx = graded[0]+SOUTH*R-corner[1], graded[1]+WEST*R-corner[0]
    here = (gy >= 0) & (gy < len(archive)) & (gx >= 0) & (gx < archive.shape[1])
    fixed[gy[here], gx[here]] = True
    # Strictly inside the box. Its edges belong to the sectors next door.
    y, x = np.ogrid[:archive.shape[0], :archive.shape[1]]
    allowed = (x+corner[0] > w*R) & (x+corner[0] < e*R) & (y+corner[1] > s*R) & (y+corner[1] < n*R)
    open_ = (archive <= 0) & ~fixed & allowed
    isles = sp.STRtree(missed(islands(), archive, corner))
    nodes = np.argwhere(open_)[:, ::-1]+corner
    nodes = nodes[isles.query(sp.points(nodes/R), predicate="intersects")[0]]
    open_[nodes[:, 1]-corner[1], nodes[:, 0]-corner[0]] = False
    look = lambda q: open_[q[:, 1]-corner[1], q[:, 0]-corner[0]]
    clear = np.argwhere((archive > 0) & ~fixed)
    height = archive[clear[:, 0], clear[:, 1]].astype(float)
    clear = clear[:, ::-1]+corner

    dense, ground, walls = roads(source, keys, box)
    nodes = np.argwhere(open_)[:, ::-1]+corner
    col, row = ((nodes/R-[w, s])*BLOCK).astype(int).T
    nodes = nodes[dense[np.minimum(row, len(dense)-1), np.minimum(col, dense.shape[1]-1)] >= DENSE]
    def dry(p):
        ok = inside(db, p) & ~runways(p)
        ok[water.query(sp.points(p), predicate="intersects")[0]] = False
        return ok
    nodes = nodes[dry(nodes/R)]
    filled = np.column_stack((nodes, levels(nodes, clear, height)))
    # Only roads drawn in the sea need a bank. Those on the slope of a shore keep the shoreline they have.
    field = np.where(fixed, np.maximum(archive, 1), archive).astype(np.float32)
    # Kept nodes are dry by their own bank or mesh, except those that went back to the sea.
    gy, gx = left[0]+SOUTH*R-corner[1], left[1]+WEST*R-corner[0]
    here = (gy >= 0) & (gy < len(archive)) & (gx >= 0) & (gx < archive.shape[1])
    field[gy[here], gx[here]] = archive[gy[here], gx[here]]
    wet = lambda p: p[afloat(field, p*R-corner)]
    ground = wet(ground)
    bank = supports(np.concatenate((ground[dry(ground)], wet(walls))), look)
    bank = bank[~np.isin(numbers(bank), numbers(nodes)) & ~runways(bank/R)]
    # What is left of the ponds around them.
    basins, others = ponds(source, keys, box)
    rest = np.argwhere(open_)[:, ::-1]+corner
    rest = rest[~np.isin(numbers(rest), np.concatenate((numbers(nodes), numbers(bank)))) & ~runways(rest/R)]
    at = sp.points(rest/R)
    beside = np.zeros(len(rest), bool)
    beside[basins.query(at, predicate="dwithin", distance=DYKE/METRES[0])[0]] = True
    beside[others.query(at, predicate="intersects")[0]] = False
    rest = rest[beside]
    rest = rest[inside(db, rest/R)]
    return filled, np.column_stack((bank, levels(bank, clear, height))), np.column_stack((rest, np.full(len(rest), LOW)))


def groups(nodes, least=.3):
    """Connected areas of at least this many km2, largest first."""
    if not len(nodes):
        return []
    low = nodes[:, :2].min(0)
    m = np.zeros(nodes[:, :2].max(0)-low+1, bool)
    m[tuple((nodes[:, :2]-low).T)] = True
    number, count = label(m, np.ones((3, 3)))
    which = number[tuple((nodes[:, :2]-low).T)]
    out = []
    for k in range(1, count+1):
        part = nodes[which == k]
        lon, lat = part[:, :2].mean(0)/R
        km2 = len(part)*(111.32/R)*(110.79/R)*np.cos(np.radians(lat))
        if km2 >= least:
            out.append((round(float(km2), 2), round(float(lat), 3), round(float(lon), 3)))
    return sorted(out, reverse=True)


def within(ids, boxes):
    """The numbered nodes in the whole degrees that the boxes touch."""
    y, x = np.divmod(ids, COLUMNS)
    lon, lat = WEST+x/R, SOUTH+y/R
    return ids[np.any([(lon >= np.floor(w)) & (lon <= np.ceil(e)) & (lat >= np.floor(s)) & (lat <= np.ceil(n))
                       for w, s, e, n in boxes], axis=0)]


def build(source, keys, boxes, kept, supports, left):
    from shore_grades import land, mapped_water
    db, water, graded, sunk = land(source, keys), mapped_water(source, keys), np.divmod(kept, COLUMNS), np.divmod(left, COLUMNS)
    record = {name: [] for name in KINDS}
    for box in boxes:
        for name, rows in zip(record, survey(source, box, keys, db, water, graded, supports, sunk)):
            record[name].append(rows)
    out = dict(credit=CREDIT, step=R, west=WEST, south=SOUTH, kept=kept.tolist(), left=left.tolist(), supports=supports.tolist())
    for name, parts in record.items():
        rows = np.concatenate(parts) if parts else np.zeros((0, 3), np.int64)
        ids, first = np.unique(numbers(rows), return_index=True)
        print(name, len(ids), "nodes, heights", dict(zip(*(v.tolist() for v in np.unique(rows[first, 2], return_counts=True)))), groups(rows[first])[:12])
        out[name] = [ids.tolist(), rows[first, 2].tolist()]
    return out


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--source", type=Path, default=CACHE)
    cli.add_argument("--extracts", nargs="+", default=["fujian", "guangdong", "guangxi"], help="must close the mainland coast")
    cli.add_argument("--banks", type=Path, help="start over, with the shore-grades.bin from before the fill and the installed shore supports. "
                     "Without it the nodes named in the last list are kept: later banks and supports follow the fill.")
    cli.add_argument("--leave", type=Path, nargs="+", default=(), help="lists of deck_steps.py with nodes that stay as they were")
    cli.add_argument("--check", action="store_true")
    args = cli.parse_args()
    area = json.loads((DATA/"strait.json").read_text("utf8"))
    boxes = area.get("reclaimed_deg", [])
    if args.banks:
        from coast_water import banks, seated
        y, x = (np.concatenate(v) for v in zip(banks(args.banks), seated(DATA/"city", area.get("seated_deg", []))))
        kept = np.unique(within(y*COLUMNS+x, boxes))
        supports = within(np.array(json.loads((DATA/"city/shore-foundations.json").read_text("utf8"))["cells"], np.int64), boxes)
        left = np.zeros(0, np.int64)
    else:
        last = json.loads(RECLAIMED.read_text("utf8"))
        kept, supports, left = (np.array(last.get(k, []), np.int64) for k in ("kept", "supports", "left"))
    for path in args.leave:
        left = np.union1d(left, np.setdiff1d(np.array(json.loads(path.read_text("utf8")), np.int64), kept))
    kept = np.union1d(kept, left)
    text = json.dumps(build(args.source, args.extracts, boxes, kept, supports, left), ensure_ascii=False, separators=(",", ":"))+"\n"
    if args.check:
        if text != RECLAIMED.read_text("utf8"):
            raise SystemExit("The list of reclaimed land diverged")
    else:
        RECLAIMED.write_text(text, "utf8", newline="\n")


if __name__ == "__main__":
    main()
