# SPDX-License-Identifier: GPL-3.0-or-later
"""Join the sectors of a PAC_AREA bake to the installed city.

python tools/annex.py --band DIR [--city DIR]

DIR is the data/city folder of the separate checkout that baked the new
sectors with the ordinary tools. Sectors of the same name take the place of
the old ones. Every other sector keeps its bytes, and so do the fitted deck
and track heights outside the bake.

Layers that cover the whole map are baked again from the joined sectors,
since each of these tools repeats the bytes of an unchanged region. Run
afterwards, in this order: transport_source.py, annex.py --network and --joins,
road_corridors.py, landmarks.py, then the steps of docs/scenery30.md. At the
end come shards.py keep and annex.py --slots, both with the earlier city.
"""
import argparse
from collections import Counter
import hashlib
import heapq
import json
import math
from pathlib import Path
import shutil
import struct
import tempfile
import zlib

import numpy as np

import metro_batches
import shards
import street_pages
from civic_geometry import ROOT
from strait_pages import CITY

SUFFIXES = ("blocks", "roads", "walls", "sfc", "spans", "cells", "json")
STATIONS = ROOT/"tools/below_grade_stations.json"
LIMIT = 100_000_000


def read(path):
    return json.loads(path.read_text("utf8"))


def combine(old, new, gone):
    """Tables by sector: new rows follow the rows that stay."""
    return {**{k: v for k, v in old.items() if k not in gone}, **new}


def sectors(city, band):
    rows, fresh = read(city/"districts.json"), read(band/"districts.json")
    gone = {r["key"] for r in fresh}
    shared = gone & {r["key"] for r in rows}
    for key in sorted(shared):
        for path in city.glob(key+".*"):
            path.unlink()
    for r in fresh:
        for suffix in SUFFIXES:
            source = band/f"{r['key']}.{suffix}"
            if source.is_file():
                if not 0 < source.stat().st_size < LIMIT:
                    raise ValueError("Empty or oversized layer "+source.name)
                shutil.copyfile(source, city/source.name)
    rows = [r for r in rows if r["key"] not in gone]+fresh
    (city/"districts.json").write_text(json.dumps(rows, ensure_ascii=False, indent=1)+"\n", "utf8", newline="\n")
    print(len(fresh), "sectors,", len(shared), "of them in place of old ones,", len(rows), "in all", flush=True)
    return gone


def tables(city, band, gone):
    from road_levels import dump
    clear = combine(read(city/"rail-clearance.json"), read(band/"rail-clearance.json"), gone)
    dump(city/"rail-clearance.json", clear, indent=None)
    marks, more = read(city/"bridge-markers.json"), read(band/"bridge-markers.json")
    names = {s["key"] for s in more["sites"]}
    marks["sites"] = [s for s in marks["sites"] if s["key"] not in names]+more["sites"]
    dump(city/"bridge-markers.json", marks, indent=None)
    return marks


def grades(path):
    """Shore grades number the nodes of the whole map frame."""
    from shore_grades import ENTRY, HEADER
    from strait_pages import EAST, NORTH, SOUTH, WEST
    raw = path.read_bytes()
    tag, west, south, width, height, step, count = HEADER.unpack_from(raw)
    if (west, south, width, height) == (WEST, SOUTH, EAST-WEST, NORTH-SOUTH):
        return
    rows = np.frombuffer(raw, [("id", "<u4"), ("before", "i1"), ("after", "u1")], offset=HEADER.size).copy()
    if len(rows) != count or rows.itemsize != ENTRY.size:
        raise ValueError("Damaged shore grades")
    x, y = rows["id"] % (width*step+1)+(west-WEST)*step, rows["id"]//(width*step+1)+(south-SOUTH)*step
    linear = y.astype("<i8")*((EAST-WEST)*step+1)+x
    if linear.max() >= 1 << 32 or not (np.diff(linear) > 0).all():
        raise ValueError("Shore grades outside the map")
    rows["id"] = linear
    path.write_bytes(HEADER.pack(tag, WEST, SOUTH, EAST-WEST, NORTH-SOUTH, step, count)+rows.tobytes())


def stations(before, after, gone):
    """Halls below ground, kept in the order of the survey."""
    text = before.read_text("utf8")
    doc, new = json.loads(text), read(after)
    rows = sorted([r for r in doc["excluded"] if r["zone"] not in gone]+new["excluded"],
                  key=lambda r: (r["zone"], r["index"]))
    body = ",\n".join("  "+json.dumps(r, separators=(",", ":")) for r in rows)
    STATIONS.write_text('{\n "credit": "'+doc["credit"]+'",\n "excluded": [\n'+body+"\n ]\n}\n", "utf8", newline="\n")
    print(len(rows), "stations below ground", flush=True)


def lots(city, gone):
    """Large buildings with a fitted outline are named by their row in a sector.

    A wider sector numbers its lots again and draws other estimated heights.
    The place tells which lot is meant.
    """
    path = ROOT/"tools/public_complexes.json"
    text = path.read_text("utf8")
    for entry in json.loads(text)["items"]:
        key = entry["zone"]
        if key not in gone:
            continue
        meta = read(city/(key+".json"))
        rows = np.fromfile(city/(key+".blocks"), "<f4", offset=40).reshape(-1, 10)
        (lat, lon), (east, north) = meta["origin"], meta["scale"]
        away = np.hypot(rows[:, 0]-(entry["lon"]-lon)*east, rows[:, 1]-(lat-entry["lat"])*north)
        i = int(np.argmin(away))
        if away[i] > .5 or abs(rows[i, 3]-entry["w"]) > .1 or abs(rows[i, 5]-entry["d"]) > .1:
            raise ValueError("Lost the lot "+key+" "+str(entry["index"]))
        head = '{"zone":"%s","index":%d,' % (key, entry["index"])
        line = next(v for v in text.split("\n") if head in v)
        new = line.replace(head, '{"zone":"%s","index":%d,' % (key, i))
        for name, value in (("seed", float(rows[i, 8])), ("w", round(float(rows[i, 3]), 3)),
                            ("d", round(float(rows[i, 5]), 3)), ("h", round(float(rows[i, 4]), 3))):
            was = '"%s":%s,' % (name, json.dumps(entry[name]))
            if new.count(was) != 1:
                raise ValueError("Unexpected entry "+head)
            new = new.replace(was, '"%s":%s,' % (name, json.dumps(value)))
        text = text.replace(line, new)
        print("lot", key, entry["index"], "->", i)
    path.write_text(text, "utf8", newline="\n")


def piers(city):
    """Road piers of the sectors that stand now. Adding up the two bakes
    counts the piers of a replaced sector twice."""
    total = 0
    for row in read(city/"districts.json"):
        r = np.fromfile(city/(row["key"]+".blocks"), "<f4", offset=40).reshape(-1, 10)
        total += int(((r[:, 7] == 5.) & (r[:, 9] == 3.) & np.isclose(r[:, 8], .57, atol=.0001)).sum())
    return total


def profiles(city, band, gone, raw):
    """Fitted decks. The joins at the edge of the bake must keep their height."""
    from refit_scenery import merge_rivers
    from road_levels import dump
    old, new = read(city/"bridge-profiles.json"), read(band/"bridge-profiles.json")
    names = {c["key"] for c in new["cases"]}
    joined = dict(old)
    joined["districts"] = sorted(set(old["districts"])-gone | set(new["districts"]))
    joined["removed_supports"] = old["removed_supports"]+new["removed_supports"]
    joined["cases"] = [c for c in old["cases"] if c["key"] not in names]+new["cases"]
    feet, more = old["footings"], new["footings"]
    joined["footings"] = {
        "inspected": piers(city),
        "districts": combine(feet["districts"], more["districts"], gone),
        "largest_gap_m": max(feet["largest_gap_m"], more["largest_gap_m"]),
        "max_top_change_m": max(feet["max_top_change_m"], more["max_top_change_m"])}
    joined["footings"]["fixed"] = sum(joined["footings"]["districts"].values())
    joined["contact_checks"] = {
        "roads": combine(old["contact_checks"]["roads"], new["contact_checks"]["roads"], gone),
        "rails": old["contact_checks"]["rails"]}
    joined["rivers"] = merge_rivers(city, raw, old["rivers"], new["rivers"], gone)
    dump(city/"bridge-profiles.json", joined)
    print({k: v for k, v in joined["rivers"].items() if not isinstance(v, dict)}, flush=True)


def _tracks(raw):
    """Head and rows of every page of RR02."""
    n, = struct.unpack_from("<I", raw, 4)
    at, out = 8, {}
    for _ in range(n):
        *key, count = struct.unpack_from("<iiII", raw, at)
        out[tuple(key)] = np.frombuffer(raw, "<f4", count*16, at+16).reshape(-1, 16)
        at += 16+64*count
    return out


def rails(city, before, edge):
    """The whole network, with the heights that were fitted outside the bake.

    Deck levels beside a fitted road bridge are not part of the railway bake.
    Their rows stand at the same place in both networks.
    """
    import railways
    from map_edges import SOURCES
    with tempfile.TemporaryDirectory(dir=city.parent) as folder:
        target = Path(folder)/"railways.rls"
        railways.generate(list(SOURCES), target, city=city)
        new, old = _tracks(target.read_bytes()), _tracks(before)
        moved = Counter()
        for key, rows in new.items():
            if key not in old or 119.+key[0]*4000./100120. < edge:
                continue
            prior = old[key]
            if prior.shape == rows.shape and key[0]-1 > (edge-119.)*100120./4000.:
                # The bake does not reach here. Piers set apart for a road keep their place too.
                moved["rows kept"] += int((prior != rows).any(axis=1).sum())
                new[key] = prior
                continue
            if prior.shape != rows.shape:
                # Batches on the old frame can hold a different set of masts.
                moved["pages left as baked"] += 1
                continue
            # Same plan position, other height: the fitted row stays.
            same = (prior[:, [3, 11]] == rows[:, [3, 11]]).all(axis=1)
            different = same & (prior != rows).any(axis=1)
            if different.any():
                rows = rows.copy()
                rows[different] = prior[different]
                new[key] = rows
                moved["rows kept"] += int(different.sum())
            moved["rows apart"] += int((~same).sum())
        blob = struct.pack("<4sI", b"RR02", len(new))+b"".join(
            struct.pack("<iiII", *k, len(r))+r.tobytes() for k, r in sorted(new.items()))
        for path in Path(folder).iterdir():
            if path.name not in ("railways.rls", "rail-clearance.json"):
                shutil.copyfile(path, city/path.name)
        clear = read(Path(folder)/"rail-clearance.json")
        stale = [k for k, v in read(city/"rail-clearance.json").items()
                 if v["skip"] and v["skip"] != clear.get(k, {}).get("skip")]
        print(dict(moved), "sectors with another clearance:", stale, flush=True)
        if stale:
            raise ValueError("The track clearance of a sector changed")
    return blob


def network(city):
    """Counts of the joined network. Lengths come from transport_source.py."""
    from outer_transport import fittings_at_ports
    from road_network import Owners
    from transport_source import STAGE
    from road_levels import dump
    rows = read(city/"districts.json")
    total = Counter(read(STAGE/"controls.json")["stats"])
    total.update(read(STAGE/"seams.json"))
    for row in rows:
        key = row["key"]
        stats = read(city/(key+".json"))["stats"]
        with street_pages.open_pages(city/(key+".roads")) as f:
            tag, n = struct.unpack("<4sI", f.read(8))
            for _ in range(n):
                _, _, nv, ni, raw, size = struct.unpack("<ii4I", f.read(24))
                page = zlib.decompress(f.read(size))
                tags = np.frombuffer(page, "<f4", nv*2, nv*32).reshape(-1, 4, 2)
                total["total_segments"] += int((tags[:, 0, 0] > 0.).sum())
        kinds = np.fromfile(city/(key+".blocks"), "<f4", offset=40).reshape(-1, 10)[:, 7]
        total["bus_platforms"] += int((kinds == 7.).sum())
        total["deck_sections"] += row["spans"]
        for name, field in (("transport_fittings",)*2, ("piers",)*2, ("piers_omitted",)*2,
                            ("housing_removed", "transport_clearance")):
            total[name] += stats.get(field, 0)
    for rail in portals(city, rows):
        total["rail_portals" if rail else "road_portals"] += 1
    total["excluded_segments"] = total["bridge_segments"]+total["flat_segments"]-total["total_segments"]
    if total["excluded_segments"] < 0:
        raise ValueError("Duplicate road segments")
    total["raised_bus_platforms"] = fittings_at_ports(Owners(rows))[1]["raised_bus_platforms"]
    total.pop("outside_segments", None)
    dump(city/"transport.json", dict(sorted(total.items())))
    shutil.copyfile(STAGE/"roads-map.rlm", city/"roads-map.rlm")
    print(dict(total), flush=True)


def centres(city, key):
    """Deck rows of one sector, and both ends of each top on the common origin."""
    from road_levels import spans
    from transport_source import SX, SZ
    with (city/(key+".blocks")).open("rb") as f:
        _, _, lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))
    rows = spans(city/(key+".spans"))
    ends = rows[:, :24].reshape(-1, 2, 4, 3)[:, :, :2].mean(axis=2, dtype=float)
    return rows, (ends*[1./east, 1., 1./north]+[lon-119., 0., 26.-lat])*[SX, 1., SZ]


EASE, REACH = .3, 200.    # m


def reached(first, nodes, ends, limit=REACH):
    """Distance along the connected decks from each gap, for every chord end."""
    best, todo = {}, [(0., v, drop) for v, drop in first]
    heapq.heapify(todo)
    while todo:
        d, v, drop = heapq.heappop(todo)
        if v in best or d >= limit:
            continue
        best[v] = d, drop
        for i in nodes[v]:
            one, two = (w.tobytes() for w in np.round(ends[i], 2))
            step = float(np.hypot(*(ends[i, 0]-ends[i, 1])[[0, 2]]))
            heapq.heappush(todo, (d+step, two if one == v else one, drop))
    return best


def joins(city, band, before):
    """Level the decks that cross the edge of the bake.

    The bake saw only its own part of such a bridge, so the two parts can end
    at different heights. The fitted heights of the city before the bake cover
    the whole bridge. They go back on every chord that is connected to the gap.
    A gap of centimetres comes from a landing that moved, far away on the same
    deck. There the new profile stays, and runs out to the old height over 200 m.
    Run after --network, whose sections list the roads from sector to sector.
    """
    from scipy.spatial import cKDTree
    from road_levels import dump, intervals, patch_roads, patch_supports
    from road_network import ELEVATED
    from verify_road_joins import boundaries
    fresh = {r["key"] for r in read(band/"districts.json")}
    cache, starts, eases = {}, {}, {}
    for a, row, b, _ in boundaries(read(city/"districts.json")):
        if not row["code"] & ELEVATED or (a in fresh) == (b in fresh):
            continue
        level = {}
        for key in (a, b):
            if key not in cache:
                cache[key] = centres(city, key)
            ends = cache[key][1]
            d = np.hypot(ends[:, :, 0]-row["xy"][2], ends[:, :, 2]-row["xy"][3])
            level[key] = [(int(i), float(ends[i, e, 1]), int(e)) for i, e in np.argwhere(d < .02)]
        new, old = (a, b) if a in fresh else (b, a)
        gap, i, e, drop = min((abs(y-h), i, e, h-y) for i, y, e in level[new] for _, h, _ in level[old])
        if gap > EASE:
            starts.setdefault(new, []).append(i)
        elif gap > .02:
            eases.setdefault(new, []).append((i, e, drop))
    windows = read(city/"bridge-profiles.json")
    for key, first in eases.items():
        if key in starts:
            raise ValueError(f"{key}: a restored deck and an eased one on the same page")
        rows, ends = cache[key]
        nodes = {}
        for i, pair in enumerate(np.round(ends, 2)):
            for v in pair:
                nodes.setdefault(v.tobytes(), []).append(i)
        near = reached([(np.round(ends[i, e], 2).tobytes(), drop) for i, e, drop in first], nodes, ends)
        shift = np.zeros((len(rows), 2))
        for v, (d, drop) in near.items():
            ease = .5+.5*math.cos(math.pi*d/REACH)
            for i in nodes[v]:
                shift[i, [e for e in (0, 1) if np.round(ends[i, e], 2).tobytes() == v]] = drop*ease
        ids = np.flatnonzero(shift.any(axis=1))
        old = rows[ids, :24].reshape(-1, 2, 4, 3).copy()
        new = old.copy()
        new[:, :, :, 1] += shift[ids][:, :, None]
        patch_roads(city/(key+".roads"), old, new)
        patch_supports(city, key, old, new, np.zeros(len(ids), bool), {})
        rows = rows.copy()
        rows[ids, :24] = new.reshape(-1, 24)
        (city/(key+".spans")).write_bytes(struct.pack("<4sI", b"SP01", len(rows))+rows.tobytes())
        print(key, len(ids), "chords eased over", int(REACH), "m, up to", round(float(np.abs(shift).max()), 2), "m", flush=True)
    for key, first in starts.items():
        rows, ends = cache[key]
        nodes = {}
        for i, pair in enumerate(np.round(ends, 2)):
            for v in pair:
                nodes.setdefault(v.tobytes(), []).append(i)
        chain, todo = set(), list(first)
        while todo:
            i = todo.pop()
            if i not in chain:
                chain.add(i)
                todo += [j for v in np.round(ends[i], 2) for j in nodes[v.tobytes()]]
        ids = np.array(sorted(chain))
        was, seen = centres(before, key)
        d, at = cKDTree(seen[:, :, ::2].reshape(-1, 4)).query(ends[ids][:, :, ::2].reshape(-1, 4))
        if d.max() > .02:
            raise ValueError(f"{key}: the earlier city has no such deck within {d.max():.2f} m")
        old = rows[ids, :24].reshape(-1, 2, 4, 3).copy()
        new = old.copy()
        new[:, :, :, 1] = was[at, :24].reshape(-1, 2, 4, 3)[:, :, :, 1]
        # Only the edge may move. The far abutment stays on its bank.
        count = Counter(v.tobytes() for v in np.round(ends[ids], 2).reshape(-1, 3))
        rise = np.abs(new-old)[:, :, 0, 1]
        for k, e in np.ndindex(rise.shape):
            lonely = count[np.round(ends[ids[k], e], 2).tobytes()] == 1
            if lonely and rise[k, e] > .05 and ids[k] not in first:
                raise ValueError(f"{key}: the other end of the deck would move {rise[k, e]:.2f} m")
        patch_roads(city/(key+".roads"), old, new)
        patch_supports(city, key, old, new, np.zeros(len(ids), bool), {})
        rows = rows.copy()
        rows[ids, :24] = new.reshape(-1, 24)
        (city/(key+".spans")).write_bytes(struct.pack("<4sI", b"SP01", len(rows))+rows.tobytes())
        known = [i for a, n in windows["contact_checks"]["roads"].get(key, []) for i in range(a, a+n)]
        windows["contact_checks"]["roads"][key] = intervals(np.union1d(known, ids).astype(int))
        print(key, len(ids), "chords back to the earlier profile, up to", round(float(np.abs(new-old).max()), 2), "m", flush=True)
    if starts or eases:
        dump(city/"bridge-profiles.json", windows)
        metro_batches.ROOT = city
        metro_batches.rebuild_far()


def slots(city, before):
    """Point the list of fitted track rows at the pages of the joined network.

    The list counts pages from the west, so new pages shift every number.
    """
    from road_levels import dump, intervals
    old, new = (_tracks(shards.read(c, "railways.rls")) for c in (before, city))
    listed = read(before/"bridge-profiles.json")["contact_checks"]["rails"]
    number = {key: i for i, key in enumerate(new)}
    out = {}
    for i, (key, rows) in enumerate(old.items()):
        for first, count in listed.get(str(i), []):
            place = {r.tobytes(): j for j, r in enumerate(new.get(key, []))}
            at = [place.get(r.tobytes()) for r in rows[first:first+count]]
            if None in at:
                raise ValueError(f"Fitted track rows are missing on page {key}")
            out.setdefault(str(number[key]), []).extend(at)
    profile = read(city/"bridge-profiles.json")
    profile["contact_checks"]["rails"] = {k: intervals(np.unique(v)) for k, v in out.items()}
    profile["footings"]["inspected"] = piers(city)
    # Landings on a bank went up with it. Their digest describes the final city.
    links = np.concatenate([centres(city, key)[1][np.concatenate([np.arange(a, a+n) for a, n in runs])]
                            for key, runs in profile["rivers"]["routes"].items()]).reshape(-1, 3)
    from scipy.spatial import cKDTree
    tips = links[~np.isfinite(cKDTree(links).query(links, k=2, distance_upper_bound=.025)[0][:, 1])]
    if len(tips) != 2*profile["rivers"]["runs"]:
        raise ValueError("A river bridge lost its connection")
    tips = np.rint(tips*1000.).astype("<i8")
    tips = tips[np.lexsort((tips[:, 1], tips[:, 2], tips[:, 0]))]
    profile["rivers"]["ends_sha256"] = hashlib.sha256(tips.tobytes()).hexdigest()
    dump(city/"bridge-profiles.json", profile)
    print(sum(map(len, out.values())), "fitted track rows on", len(out), "pages")


def islets(city, before, edge):
    """Keep the contact mesh of the islands outside the bake.

    strait_islets.py knows only the raw shore lines. River islets and the
    surveyed shores at the tunnel mouths were added to the earlier mesh.
    """
    import shapely as sp
    from coastal_entries import HEADER, METRES, ORIGIN, PITCH, dry_streams, island_surface
    new, old = (dry_streams(c/"islets.shore") for c in (city, before))
    west = math.floor((edge-ORIGIN[0])*METRES[0]/PITCH)
    sites = [s for s in read(ROOT/"tools/coastal_entries.json")["sites"] if min(x for x, _ in s["outline"]) < edge]

    pages = {k: v for k, v in new.items() if k[0] < west}
    pages.update({k: v for k, v in old.items() if k[0] >= west})
    # The data frame can reach further north and south than it did. There the
    # shore lines are new. Inside the earlier frame no page may be.
    frame, high = read(before.parent/"strait.json")["bounds_deg"], ORIGIN[1]
    for key in [k for k in new if k[0] >= west and k not in old]:
        north, south = high-key[1]*PITCH/abs(METRES[1]), high-(key[1]+1)*PITCH/abs(METRES[1])
        if south >= frame["south"] and north <= frame["north"]:
            raise ValueError(f"A new island outside the bake on page {key}")
        pages[key] = new[key]
    # A surveyed site inside the bake is laid again below its new roads.
    for site in sites:
        home, mesh, _ = island_surface(city, site)
        outline = sp.Polygon(site["outline"])
        for key, faces in list(pages.items()):
            at = (faces[:, :, [0, 2]].mean(axis=1, dtype=float)+(np.array(key)+.5)*PITCH)/METRES+ORIGIN
            pages[key] = faces[~sp.contains_xy(outline, *at.T)]
        pages[home] = np.concatenate([pages.get(home, mesh[:0]), mesh.astype("<f4")])
    pages = {k: v for k, v in sorted(pages.items()) if len(v)}
    blob = HEADER.pack(b"SI01", len(pages), PITCH, *ORIGIN, METRES[0], -METRES[1])+b"".join(
        struct.pack("<iiI", *k, len(v))+v.tobytes() for k, v in pages.items())
    faces = np.concatenate(list(pages.values())).astype(float)
    a, b = faces[:, 1]-faces[:, 0], faces[:, 2]-faces[:, 0]
    note = {**read(before/"islets.json"), **read(city/"islets.json"), "bytes": len(blob), "cells": len(pages),
            "triangles": len(faces), "area_m2": round(float(np.abs(a[:, 2]*b[:, 0]-a[:, 0]*b[:, 2]).sum())*.5)}
    (city/"islets.shore").write_bytes(blob)
    (city/"islets.json").write_text(json.dumps(note, sort_keys=True, indent=2)+"\n", "utf8", newline="\n")
    print("islets", note, flush=True)
    island_tracks(city, pages)


def island_tracks(city, pages):
    """Railway records on the islands, once the islands are back.

    The railway bake comes earlier and knows the elevation alone. A record
    holds the absolute deck and its rise above the ground. The deck stays. The
    rise, and the foot of a pier, follow the island.
    """
    from city_regrade import Ground
    from coastal_entries import CHART, METRES, ORIGIN, PITCH, islands_at
    ground, raw, at, count = Ground(city), bytearray(shards.read(city, "railways.rls")), 8, Counter()
    corners = np.array([[i, j] for i, j in pages], dtype=float)
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        x, z, code, n = struct.unpack_from("<iiII", raw, at)
        r = np.frombuffer(raw, "<f4", n*16, at+16).reshape(n, 16)
        at += 16+64*n
        kind = code & 7
        if kind not in (0, 1, 2, 4):
            continue
        first = r[:, [3, 11]].astype(float)+(np.array([x, z])+.5)*4000.
        for k in range(1 if kind == 2 else 2):
            points = CHART+(first+k*r[:, [2, 10]])/[100120., -110790.]
            cells = np.floor((points-ORIGIN)*METRES/PITCH)
            lo, hi = cells.min(axis=0)-1, cells.max(axis=0)+1
            close = [tuple(c) for c in corners[((corners >= lo) & (corners <= hi)).all(axis=1)].astype(int)]
            if not close:
                continue
            island = islands_at(points, {c: pages[c] for c in close})
            floor = np.maximum(ground(points[:, 1], points[:, 0])[0], island)
            height = r[:, 7].astype(float)+k*r[:, 6]
            pier = kind == 2
            gap = floor-(height+.48 if pier else height-np.abs(r[:, 12+k]))
            use = (island > 0.) & (np.abs(gap) > .0005)
            if pier:
                use &= np.hypot(r[:, 0], r[:, 8]) > 1.
            s = np.flatnonzero(use)
            if not len(s):
                continue
            if pier:
                r[s, 7] += gap[s]
                r[s, 5] -= gap[s]
                if (r[s, 5] < .35).any():
                    raise ValueError("A pier ends above the island")
            else:
                rise = height[s]-floor[s]
                if kind != 1 or (rise < .13).any():
                    raise ValueError("An island meets a track on the ground")
                r[s, 12+k] = np.copysign(rise, r[s, 12+k])
            count["piers" if pier else "track ends"] += len(s)
    if count:
        (city/"railways.rls").write_bytes(raw)
        shards.settle(city)
    print("tracks over islands", dict(count), flush=True)


def portals(city, rows):
    from road_corridors import mouths
    for row in rows:
        for *_, rail in mouths(city, row["key"]):
            yield rail


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--band", type=Path, help="data/city of the checkout with the new sectors")
    p.add_argument("--raw", type=Path, help="the same sectors before bridge levels were fitted")
    p.add_argument("--stations", type=Path, help="below_grade_stations.json of that checkout")
    p.add_argument("--edge", type=float, help="longitude east of which fitted track heights stay")
    p.add_argument("--network", action="store_true", help="recount the joined network after transport_source.py")
    p.add_argument("--joins", type=Path, metavar="DIR", help="with --band: level the decks at its edge, from the data/city before the join")
    p.add_argument("--slots", type=Path, metavar="DIR", help="renumber the fitted track rows, from the data/city before the join")
    p.add_argument("--islets", type=Path, metavar="DIR", help="with --edge: after strait_islets.py, keep the islands of the data/city before the join")
    p.add_argument("--city", type=Path, default=CITY)
    args = p.parse_args()
    if args.islets and args.edge:
        return islets(args.city, args.islets, args.edge)
    if args.slots:
        return slots(args.city, args.slots)
    if args.joins and args.band:
        return joins(args.city, args.band, args.joins)
    if args.network:
        return network(args.city)
    if not (args.band and args.raw and args.stations and args.edge):
        p.error("--band, --raw, --stations and --edge belong together")
    before = shards.read(args.city, "railways.rls")
    gone = sectors(args.city, args.band)
    tables(args.city, args.band, gone)
    stations(STATIONS, args.stations, gone)
    lots(args.city, gone)
    for name in ("metro.grid", "metro.water", "shore-foundations.json"):
        shutil.copyfile(args.band/name, args.city/name)
    grades(args.city/"shore-grades.bin")
    profiles(args.city, args.band, gone, args.raw)
    tracks = rails(args.city, before, args.edge)
    (args.city/"railways.rls").write_bytes(tracks)
    metro_batches.ROOT = args.city
    metro_batches.rebuild_far()


if __name__ == "__main__":
    main()
