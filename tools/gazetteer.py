# SPDX-License-Identifier: GPL-3.0-or-later
"""List every named bridge, landmark, main road and coast feature of the map.

python tools/gazetteer.py --extracts DIR --bounds FILE [--out data/gazetteer]

DIR holds one pickle per OSM extract from tools/gazetteer_extract.py. FILE holds
the coastal districts missing from those extracts. The model column is measured
from the installed scenery and never typed by hand. Data © OpenStreetMap
contributors, ODbL 1.0. airfields.csv comes from tools/gazetteer_airfields.py.
"""
import argparse
from collections import Counter, defaultdict
import csv
import json
import math
from pathlib import Path
import pickle
import re
import struct
import zlib

import numpy as np
from scipy.spatial import cKDTree
import shapely as sp
import street_pages

import shards
from civic_geometry import surface
from gazetteer_check import FIELDS, phase
from strait_pages import SOUTH, WEST, Reader

ROOT = Path(__file__).resolve().parents[1]
CITY = ROOT/"data/city"
METRES = np.array([100120., 110790.])
SOURCES = {"fujian": "福建省", "taiwan": "台湾", "guangdong": "广东省", "guangxi": "广西壮族自治区", "hainan": "海南省",
           "hunan": "湖南省", "hubei": "湖北省", "jiangxi": "江西省", "zhejiang": "浙江省", "anhui": "安徽省",
           "hong-kong": "香港", "macau": "澳门", "kyushu": "日本"}
# Province and lower levels do not share one numbering between the extracts.
TIERS = {"taiwan": ((4, 5, 6), (7, 8)), "hong-kong": ((6,), ()), "macau": ((6,), ()), "kyushu": ((4,), (7,))}
OUTER = {"臺灣省", "台湾省", "福建省", "臺灣", "中華民國", "香港", "Hong Kong"}
FORMS = {"cable-stayed": "斜拉桥", "suspension": "悬索桥", "arch": "拱桥", "truss": "桁架桥", "extradosed": "矮塔斜拉桥",
         "simple-suspension": "吊桥", "covered": "廊桥", "humpback": "拱桥", "movable": "开启桥", "swing": "开启桥",
         "bascule": "开启桥", "beam": "梁桥", "girder": "梁桥", "box-girder": "箱梁桥", "rigid-frame": "刚构桥",
         "portal-frame": "刚构桥", "cantilever": "悬臂桥", "floating": "浮桥"}
LANDMARKS = {"tower": "高塔或高楼", "lighthouse": "灯塔", "stadium": "体育场", "historic": "古迹", "attraction": "景点",
             "museum": "博物馆", "viewpoint": "观景点", "theme_park": "主题公园", "zoo": "动物园", "aquarium": "水族馆",
             "gallery": "美术馆", "theatre": "剧院", "arts_centre": "艺术中心", "place_of_worship": "宗教建筑",
             "university": "高校", "exhibition_centre": "会展中心", "conference_centre": "会展中心", "library": "图书馆",
             "marketplace": "市场", "station": "火车站", "building": "知名建筑", "peak": "山峰", "dam": "水坝",
             "power_plant": "电厂", "park": "公园", "scenic_area": "风景区", "monument": "纪念碑", "obelisk": "纪念碑",
             "telescope": "天文设施", "windmill": "风车"}
COASTS = {"island": "岛屿", "islet": "小岛礁", "archipelago": "群岛", "cape": "岬角", "bay": "海湾", "strait": "海峡或水道",
          "reef": "礁", "beach": "海滩", "shoal": "浅滩", "peninsula": "半岛", "tidalflat": "潮滩", "mud": "潮滩",
          "harbour": "港口", "breakwater": "防波堤", "mangrove": "红树林"}
ROADS = {"motorway": "高速公路", "trunk": "快速路或国道", "primary": "主干道"}
RAILS = {"rail", "light_rail", "subway", "monorail", "narrow_gauge"}
# Hong Kong outlines carry one script and their carriageways the other.
SCRIPT = str.maketrans("橋馬灣龍東門號車鐵國會館園廣學機場島臺", "桥马湾龙东门号车铁国会馆园广学机场岛台")
# Two marker sets carry their key in place of a name.
MARKS = {"pingtan": "平潭海峡公铁两用大桥", "daoqingzhou": "道庆洲大桥"}
WALKS = {"footway", "pedestrian", "cycleway", "path", "steps"}


def metres(a, b):
    k = math.cos(math.radians((a[1]+b[1])*.5))
    return math.hypot((a[0]-b[0])*111320*k, (a[1]-b[1])*110790)


def flat(points):
    return np.asarray(points, float)*METRES


def label(tags):
    text = tags.get("name:zh-Hans") or tags.get("name:zh") or tags.get("name", "")
    return re.sub(r"\s+", " ", text.replace(",", "，").replace('"', "")).strip()


def cite(ident, tags):
    link = "https://www.openstreetmap.org/"+{"n": "node", "w": "way", "r": "relation"}[ident[0]]+"/"+ident[1:]
    item = tags.get("wikidata", "")
    return link+(" https://www.wikidata.org/wiki/"+item if re.fullmatch(r"Q\d+", item) else "")


def number(tags, key):
    found = re.search(r"\d+(\.\d+)?", tags.get(key, ""))
    return float(found.group()) if found else 0.


class Regions:
    """Smallest matching district of each administrative tier."""
    def __init__(self, extracts, extra):
        self.rows = []
        for source, data in extracts.items():
            for level, name, zh, _, _, shape in data["bounds"]:
                if (zh or name) and (zh or name) not in OUTER:
                    self.rows.append((source, level, zh or name, sp.from_wkb(shape)))
        for level, name, zh, _, _, shape in extra:
            self.rows.append(("", level, zh or name, sp.from_wkb(shape)))
        self.tree = sp.STRtree([r[3] for r in self.rows])

    def at(self, source, lon, lat):
        found = sorted((self.rows[i] for i in self.tree.query(sp.Point(lon, lat), predicate="within")), key=lambda r: r[3].area)
        # The Guangdong extract also covers both special regions.
        for special in ("hong-kong", "macau"):
            own = [r for r in found if r[0] == special and r[1] == 6]
            if own:
                return SOURCES[special]+"/"+own[0][2]
        parts = [SOURCES[source]]
        for tier in TIERS.get(source, ((5,), (6,))):
            own = [r[2] for r in found if r[1] in tier and r[0] in (source, "")]
            if own:
                parts.append(own[0])
        return "/".join(parts)


    def locate(self, lon, lat):
        """For a point whose extract is unknown: the one with the deepest match."""
        return max((self.at(source, lon, lat) for source in SOURCES), key=lambda r: r.count("/"))


class Scenery:
    """What the installed map holds near a point."""
    def __init__(self):
        raw = shards.read(CITY, "bridges.batches")
        at, points = 8, []
        for _ in range(struct.unpack_from("<I", raw, 4)[0]):
            _, _, n = struct.unpack_from("<iiI", raw, at)
            v = np.frombuffer(raw, "<f4", n*12, at+12).reshape(n, 4, 3).mean(1).astype(float)
            points.append(np.c_[119.31+v[:, 0]/100069.349705, 26.057-v[:, 2]/110788.866478])
            at += 12+n*48
        raw, at = shards.read(CITY, "railways.rls"), 8
        for _ in range(struct.unpack_from("<I", raw, 4)[0]):
            x, z, flags, n = struct.unpack_from("<iiII", raw, at)
            v = np.frombuffer(raw, "<f4", n*16, at+16).reshape(n, 16).astype(float)
            if flags & 7 < 2:
                xz = v[:, [3, 11]]+v[:, [2, 10]]*.5+[(x+.5)*4000, (z+.5)*4000]
                points.append(np.c_[119.+xz[:, 0]/100120., 26.-xz[:, 1]/110790.])
            at += 16+n*64
        self.decks = cKDTree(flat(np.concatenate(points)))
        self.sites = json.loads((CITY/"landmarks.json").read_text("utf8"))["sites"]
        self.marks = [{"key": m["key"], "name": MARKS.get(m["name"], m["name"]), "lat": m["lat"], "lon": m["lon"]}
                      for m in json.loads((CITY/"bridge-markers.json").read_text("utf8"))["sites"]]
        self.mark_tree = cKDTree(flat([(m["lon"], m["lat"]) for m in self.marks]))
        self.used = set()
        self.streets = Reader(CITY/"streets.grid")
        self.pages = {}

    def bridge(self, name, pieces):
        """pieces holds (centre, end, end) of each mapped way of one crossing."""
        line = []
        for centre, first, last in pieces:
            for a, b in ((first, centre), (centre, last)):
                n = max(1, int(metres(a, b)/60))
                line += [(a[0]+(b[0]-a[0])*i/n, a[1]+(b[1]-a[1])*i/n) for i in range(n+1)]
        xy = flat(line)
        # Towers and cables stand on the crossing. A bend leaves its chord, so a shared name may lie further out.
        near = {i for q in self.mark_tree.query_ball_point(xy, 120.) for i in q}
        wide = {i for q in self.mark_tree.query_ball_point(xy, 900.) for i in q}
        found = near | {i for i in wide if stem(self.marks[i]["name"])[:2] == stem(name)[:2]}
        if found:
            self.used |= found
            return "built"
        return "generic" if self.decks.query(xy)[0].min() < 60 else "missing"

    def street(self, lon, lat):
        """True when the street mask has a road within one cell, about 28 m."""
        r = self.streets
        x, y = (lon-WEST)*r.divisions, (lat-SOUTH)*r.divisions
        key = int(x), int(y)
        if key not in self.pages:
            if len(self.pages) > 400:
                self.pages.clear()
            page = r.read(*key) if 0 <= key[0] < r.columns and 0 <= key[1] < r.rows else None
            self.pages[key] = None if page is None else page[:, :, 0] > 0
        page = self.pages[key]
        if page is None:
            return False
        c, w = int((x-key[0])*r.edge), int((1-(y-key[1]))*r.edge)
        return bool(page[max(0, w-2):w+3, max(0, c-2):c+3].any())

    def buildings(self, points):
        """Distance from each point to the nearest wall or block of the city."""
        points = np.asarray(points, float)
        out = np.full(len(points), np.inf)
        for tile in json.loads((CITY/"districts.json").read_text("utf8")):
            half = np.array([tile["width"]/METRES[0], tile["height"]/METRES[1]])*.5+.001
            use = np.flatnonzero((np.abs(points-[tile["lon"], tile["lat"]]) < half).all(1))
            if not len(use):
                continue
            with (CITY/(tile["key"]+".blocks")).open("rb") as f:
                _, n, lon, lat, east, north = struct.unpack("<4sI4d", f.read(40))
                rows = np.frombuffer(f.read(), "<f4").reshape(n, 10)
            xy = (points[use]-[lon, lat])*[east, -north]
            if n:
                near, i = cKDTree(rows[:, :2]).query(xy)
                out[use] = np.minimum(out[use], near-np.hypot(rows[i, 3], rows[i, 5])*.5)
            pages = {(int(a), int(b)) for a, b in np.floor(xy/2000)}
            with street_pages.open_pages(CITY/(tile["key"]+".walls")) as f:
                _, count = struct.unpack("<4sI", f.read(8))
                for _ in range(count):
                    x, z, nv, _, _, packed = struct.unpack("<ii4I", f.read(24))
                    if (x, z) not in pages:
                        f.seek(packed, 1)
                        continue
                    v = np.frombuffer(zlib.decompress(f.read(packed)), "<f4", nv*3).reshape(nv, 3)
                    out[use] = np.minimum(out[use], cKDTree(v[:, [0, 2]]).query(xy)[0])
        return out


def bridge_name(tags):
    for key in ("bridge:name", "name:zh-Hans", "name:zh", "name"):
        text = tags.get(key, "").strip()
        if not re.search(r"(桥|橋)([（(].{1,8}[)）])?$", text) or re.search(r"[-—－]", text):
            continue
        if re.search(r"(天桥|天橋|立交桥|立交橋|高架桥|高架橋|跨线桥|跨線橋|互通)([（(].{1,8}[)）])?$", text):
            continue
        return text
    if tags.get("man_made") == "bridge" and re.search(r"Bridge$", tags.get("name", "")) and not re.search("Foot|Flyover", tags["name"]):
        return tags["name"]
    return ""


def stem(name):
    text = re.sub(r"[（(].*?[)）]|\s", "", name).translate(SCRIPT)
    return re.sub(r"(东|西|南|北|上|下|左|右)(行|幅|线)$", "", text) or name


def bridges(extracts, regions, scene):
    groups = defaultdict(list)
    for source, data in extracts.items():
        for table, kind, ident, lon, lat, tags, extra in data["rows"]:
            if table not in ("bridge", "bridge_area"):
                continue
            name = bridge_name(tags)
            if name:
                box = extra.get("box")
                ends = extra.get("ends") or [box[:2], box[2:]]
                groups[stem(name)].append((source, name, kind if table == "bridge" else "", ident, [(lon, lat), *map(tuple, ends)], tags))
    out = []
    for members in groups.values():
        # Pieces of one crossing meet, or lie a carriageway or a pier gap apart.
        points = flat([p for m in members for p in m[4]])
        owner = np.repeat(np.arange(len(members)), 3)
        parent = list(range(len(members)))

        def root(i):
            while parent[i] != i:
                parent[i] = parent[parent[i]]
                i = parent[i]
            return i
        for i, j in cKDTree(points).query_pairs(1500.):
            parent[root(owner[i])] = root(owner[j])
        split = defaultdict(list)
        for i, m in enumerate(members):
            split[root(i)].append(m)
        for part in split.values():
            ends = np.array([p for m in part for p in m[4][1:]])
            low, high = ends.min(0), ends.max(0)
            span = metres(low, high)
            tags = {}
            for m in part:
                for k, v in m[5].items():
                    tags.setdefault(k, v)
            form = FORMS.get(tags.get("bridge:structure", ""), "") or FORMS.get(tags.get("bridge", ""), "")
            known = "wikidata" in tags or "wikipedia" in tags
            if not (span >= 500 or known and span >= 60 or form in ("斜拉桥", "悬索桥", "矮塔斜拉桥") and span >= 120
                    or form == "廊桥" or form == "拱桥" and span >= 200):
                continue
            lon, lat = map(float, (low+high)*.5)
            when = phase(lon, lat)
            if not when:
                continue
            kinds = {m[2] for m in part if m[2]}
            rail, road = kinds & RAILS, kinds-RAILS-WALKS
            what = "公铁两用桥" if rail and road else "铁路桥" if rail else "公路桥" if road else "人行桥" if kinds else "桥"
            ident = min((m[3] for m in part), key=lambda s: (s[0] != "r", int(s[1:])))
            note = [f"约 {round(span, -1):.0f} 米"]+([form] if form else [])+([tags["start_date"]+" 建成"] if tags.get("start_date") else [])
            if any(phase(*p) not in (when, "") for p in ends):
                note.append("跨越现图幅与扩容范围")
            place = max((regions.at(m[0], lon, lat) for m in part), key=lambda r: r.count("/"))
            out.append([("br-"+ident), Counter(m[1] for m in part).most_common(1)[0][0].replace(",", "，"), what, place, lon, lat, when,
                        scene.bridge(part[0][1], [m[4] for m in part]) if when == "now" else "missing", "no", cite(ident, tags), "，".join(note)])
    # Fitted bridges too short for the rules above, or without a name on the map.
    left = defaultdict(list)
    built = [(r[1], (r[4], r[5])) for r in out if r[7] == "built"]
    for i, mark in enumerate(scene.marks):
        if i not in scene.used and not any(name == mark["name"] and metres(at, (mark["lon"], mark["lat"])) < 10000 for name, at in built):
            left[re.sub(r"(东|西)通航段$|(南|北)汊$", "", mark["name"])].append(mark)
    for name, marks in left.items():
        mark = marks[0]
        out.append(["br-scene-"+mark["key"], name, "公路桥", regions.locate(mark["lon"], mark["lat"]), mark["lon"], mark["lat"], "now", "built",
                    "no", "https://www.openstreetmap.org/copyright", "场景里已有，公开地图没有同名的长桥"])
    return out


def landmarks(extracts, regions, scene):
    kept = {}
    for source, data in extracts.items():
        for table, kind, ident, lon, lat, tags, _ in data["rows"]:
            when, name = phase(lon, lat), label(tags)
            if table != "landmark" or not when or not name:
                continue
            tall, floors = number(tags, "height"), number(tags, "building:levels")
            known = "wikidata" in tags or "wikipedia" in tags
            if kind == "tower" and not (tall >= 200 or floors >= 60 or known):
                continue
            if kind == "building" and source == "hong-kong" and not (tall >= 100 or "wikipedia" in tags or "historic" in tags):
                continue
            key = name, round(lon*50), round(lat*50)
            if key in kept and len(kept[key][2]) >= len(tags):
                continue
            kept[key] = source, kind, tags, ident, lon, lat, when, name, tall, floors
    rows = list(kept.values())
    own = {}
    for site in scene.sites:
        fitted = "generic" if site["key"].startswith(("regional", "community")) else "built"
        for ref in site.get("source", []):
            ref = str(ref)
            own[ref if ref[0] in "nwr" else "w"+ref] = fitted
    for site in json.loads((ROOT/"tools/public_architecture.json").read_text("utf8"))["sites"]:
        own[site["osm"]] = "built"
    special = [s for s in scene.sites if not s["key"].startswith(("regional", "community"))]
    tree = cKDTree(flat([(s["lon"], s["lat"]) for s in special]))
    titles = [stem(s["title"]) for s in special]
    refs = {(str(r) if str(r)[0] in "nwr" else "w"+str(r)): i for i, s in enumerate(special) for r in s.get("source", [])}
    listed = set()
    now = [i for i, r in enumerate(rows) if r[6] == "now"]
    near = dict(zip(now, scene.buildings([(rows[i][4], rows[i][5]) for i in now])))
    out = []
    for i, (source, kind, tags, ident, lon, lat, when, name, tall, floors) in enumerate(rows):
        model = "missing"
        if when == "now":
            model = own.get(ident, "")
            if not model:
                around = tree.query_ball_point(flat([(lon, lat)])[0], 400)
                if any(stem(name) in titles[j] or titles[j] in stem(name) for j in around):
                    model = "built"
                elif kind in ("peak", "park", "scenic_area"):
                    model = "generic"
                else:
                    model = "generic" if near[i] < 40 else "missing"
        note = ([f"高 {tall:g} 米"] if tall else [])+([f"{floors:g} 层"] if floors else [])
        if when == "now" and kind in ("peak", "park", "scenic_area") and model == "generic":
            note.append("只有通用地形、地表和林木")
        if stem(name) in titles:
            listed.add(titles.index(stem(name)))
        if ident in refs:
            listed.add(refs[ident])
        out.append(["lm-"+ident, name, LANDMARKS[kind], regions.at(source, lon, lat), lon, lat, when, model, "no", cite(ident, tags), "，".join(note)])
    # Fitted sites without a landmark of their own on the map. Terminals are in airfields.csv.
    seen = [(titles[i], (special[i]["lon"], special[i]["lat"])) for i in listed]
    for i, site in enumerate(special):
        at = site["lon"], site["lat"]
        if i in listed or "terminal" in site["key"] or any(t == titles[i] and metres(at, b) < 1000 for t, b in seen):
            continue
        seen.append((titles[i], at))
        ref = next((str(r) for r in site.get("source", [])), "")
        link = cite(ref if ref[0] in "nwr" else "w"+ref, {}) if ref else "https://www.openstreetmap.org/copyright"
        out.append(["lm-scene-"+site["key"], site["title"].replace(",", "，"), "知名建筑", regions.locate(site["lon"], site["lat"]),
                    site["lon"], site["lat"], "now", "built", "no", link, "场景里已有"])
    return out


def roads(extracts, regions, scene):
    table = defaultdict(lambda: {"length": 0., "points": [], "names": Counter(), "bridge": 0., "lit": 0., "oneway": 0.})
    for source, data in extracts.items():
        for (kind, ref, name), row in data["roads"].items():
            first = re.split(r"[;；/ ]+", ref.strip())[0] if ref else ""
            if not first and not name:
                continue
            for lon, lat, length in row["pts"]:
                when = phase(lon, lat)
                if not when:
                    continue
                item = table[source, kind, first, "" if first else name, when]
                share = length/max(row["len"], 1)
                item["length"] += length
                item["points"].append((lon, lat, length))
                for k in ("bridge", "lit", "oneway"):
                    item[k] += row[k]*share
                item["names"].update({n: v*share for n, v in row["names"].items() if n})
    out = []
    for (source, kind, ref, name, when), item in table.items():
        if item["length"] < {"motorway": 1000, "trunk": 2000, "primary": 5000}[kind]:
            continue
        places = Counter()
        for lon, lat, length in item["points"][::max(1, len(item["points"])//40)]:
            places[regions.at(source, lon, lat)] += length
        middle = np.average(np.array(item["points"])[:, :2], axis=0, weights=np.array(item["points"])[:, 2])
        lon, lat, _ = min(item["points"], key=lambda p: metres(p, middle))
        title = item["names"].most_common(1)[0][0] if item["names"] else ref
        # Provinces reuse numbers and one number has a separate row per extract.
        ident = "rd-"+"-".join((source, kind, ref or "名"+name, when)).replace(" ", "").replace(",", "，")
        note = [ref] if ref else []
        note.append(f"图上单线合计 {item['length']/1000:.1f} 公里")
        if item["bridge"] > 1000:
            note.append(f"其中桥梁 {item['bridge']/1000:.1f} 公里")
        model = "missing"
        if when == "now":
            sample = item["points"][::max(1, len(item["points"])//200)]
            weight = sum(p[2] for p in sample)
            cover = sum(p[2] for p in sample if scene.street(p[0], p[1]) or scene.decks.query(flat([p[:2]])[0])[0] < 60)/max(weight, 1)
            model = "generic" if cover >= .5 else "missing"
            note.append(f"场景覆盖 {cover*100:.0f}%")
        if len(places) > 1:
            note.append("经过 "+"、".join(p.split("/")[-1] for p, _ in places.most_common(8)))
        out.append([ident, title.replace(",", "，"), ROADS[kind], places.most_common(1)[0][0], lon, lat, when, model, "no",
                    "https://www.openstreetmap.org/copyright", "，".join(note)])
    return out


def coast(extracts, regions):
    kept = {}
    for source, data in extracts.items():
        for table, kind, ident, lon, lat, tags, extra in data["rows"]:
            when, name = phase(lon, lat), label(tags)
            if table != "coast" or not when or not re.search("[\u3040-\u9fff]", name):
                continue
            key = name, COASTS[kind], round(lon*40), round(lat*40)
            area = extra.get("area", 0)
            if key not in kept or area > kept[key][0]:
                kept[key] = area, source, kind, ident, lon, lat, when, name, tags
    out = []
    for area, source, kind, ident, lon, lat, when, name, tags in kept.values():
        model, note = "missing", [f"面积约 {area/1e6:.2g} 平方公里"] if area > 5000 and area < 5e9 else []
        if when == "now":
            wet = kind in ("bay", "strait")
            around = [surface(lat+y*.0009, lon+x*.0009) for y in (-1, 0, 1) for x in (-1, 0, 1)
                      if 21 <= lat+y*.0009 < 29 and 112 <= lon+x*.0009 < 125]
            seen = min(around) <= 0 if wet else max(around) > 0
            model = "generic" if seen or kind == "archipelago" else "missing"
            if not seen and kind != "archipelago":
                note.append("场景此处为陆地" if wet else "场景此处为海面")
        out.append(["co-"+ident, name, COASTS[kind], regions.at(source, lon, lat), lon, lat, when, model, "no", cite(ident, tags), "，".join(note)])
    return out


def save(path, rows):
    order = {"now": 0, "phase1": 1, "phase2": 2, "phase3": 3}
    rows = sorted(rows, key=lambda r: (order[r[6]], r[3], r[2], r[1], r[0]))
    if len({r[0] for r in rows}) != len(rows):
        raise ValueError("Duplicate rows in "+path.name)
    with path.open("w", encoding="utf8", newline="") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(FIELDS)
        for r in rows:
            writer.writerow([*r[:4], f"{r[4]:.6f}", f"{r[5]:.6f}", *r[6:]])
    print(path.name, len(rows), dict(Counter(r[6] for r in rows)), "现图幅", dict(Counter(r[7] for r in rows if r[6] == "now")), flush=True)


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--extracts", type=Path, required=True)
    cli.add_argument("--bounds", type=Path, required=True)
    cli.add_argument("--out", type=Path, default=ROOT/"data/gazetteer")
    args = cli.parse_args()
    extracts = {p.stem: pickle.loads(p.read_bytes()) for p in sorted(args.extracts.glob("*.pkl"))}
    if extracts.keys() != SOURCES.keys():
        raise SystemExit("Missing extracts "+" ".join(sorted(SOURCES.keys()-extracts.keys())))
    regions, scene = Regions(extracts, pickle.loads(args.bounds.read_bytes())), Scenery()
    args.out.mkdir(parents=True, exist_ok=True)
    save(args.out/"bridges.csv", bridges(extracts, regions, scene))
    save(args.out/"roads.csv", roads(extracts, regions, scene))
    save(args.out/"coast.csv", coast(extracts, regions))
    save(args.out/"landmarks.csv", landmarks(extracts, regions, scene))


if __name__ == "__main__":
    main()
