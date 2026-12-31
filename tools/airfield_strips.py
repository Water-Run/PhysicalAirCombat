# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure every fixed-wing strip in the map area from public sources.

Usage: python tools/airfield_strips.py --airports airports.csv --runways runways.csv \
           --osm osm_runways.json [--write]

airports.csv and runways.csv are OurAirports exports (public domain).
osm_runways.json is an Overpass answer for aeroway=runway with "out tags geom"
(OpenStreetMap contributors, ODbL 1.0). None of the inputs is redistributed.
Lengths are measured between the mapped ends, which can include overruns.
"""
import argparse
from collections import defaultdict
import csv
import json
import math
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
BOOK = ROOT/"data/airfield-guide"
SERVICE = re.compile(r"Air Base|Airbase|Army|Naval|Air Force|\bRAF\b")
HEADER = ["key", "name", "code", "class", "area", "lat", "lon", "elev_m", "runway", "true_heading_deg", "mapped_length_m", "listed_length_m",
          "listed_width_m", "surface", "end_lat", "end_lon", "opposite_lat", "opposite_lon", "state", "source"]


def metres(a, b):
    k = math.cos(math.radians((a[0]+b[0])/2))
    return math.hypot((a[0]-b[0])*111195, (a[1]-b[1])*111195*k)


def bearing(a, b):
    k = math.cos(math.radians((a[0]+b[0])/2))
    return math.degrees(math.atan2((b[1]-a[1])*k, b[0]-a[0])) % 360


def value(text):
    try:
        return float(text)
    except (TypeError, ValueError):
        return None


def designator(heading):
    return f"{(round(heading/10)-1) % 36+1:02d}"


def label(ref, heading):
    """Lower end first. A star marks numbers derived from the true heading."""
    ends = [e.strip() for e in ref.replace(" L", "L").replace(" R", "R").split("/")]
    if len(ends) == 2:
        return "/".join(sorted(ends, key=lambda e: int(re.search(r"\d+", e).group()) if re.search(r"\d+", e) else 99))
    low, high = sorted((designator(heading), designator(heading+180)))
    return f"{low}/{high}*"


def dated(text, verb):
    """Dates in the guide are sometimes bare; name the event they refer to."""
    return text+verb if re.fullmatch(r"[\d 年月日]+", text) else text


def strips(document):
    out = []
    for way in document["elements"]:
        points = [(p["lat"], p["lon"]) for p in way.get("geometry", ())]
        tags = way.get("tags", {})
        if len(points) < 2:
            continue
        a, b = points[0], points[-1]
        if a == b:
            a, b = max(((p, q) for p in points for q in points), key=lambda pair: metres(*pair))
        if bearing(a, b) >= 180:
            a, b = b, a
        state = "停用" if any(k.startswith(("disused", "abandoned")) for k in tags) else "在建" if any("construction" in str(v) or "construction" in k for k, v in tags.items()) else ""
        out.append({"id": way["id"], "a": a, "b": b, "ref": tags.get("ref", ""), "surface": tags.get("surface", ""), "state": state})
    return joined(out)


def joined(pieces):
    """One runway is sometimes drawn as several ways laid end to end."""
    pieces = sorted(pieces, key=lambda s: -metres(s["a"], s["b"]))
    changed = True
    while changed:
        changed = False
        for i, one in enumerate(pieces):
            for other in pieces[i+1:]:
                if metres(one["a"], other["a"]) > 6000 or abs((bearing(one["a"], one["b"])-bearing(other["a"], other["b"])+90) % 180-90) > 1:
                    continue
                if min(metres(one["b"], other["a"]), metres(one["a"], other["b"])) > 40:
                    continue
                first, last = (one, other) if metres(one["b"], other["a"]) <= 40 else (other, one)
                one["a"], one["b"] = first["a"], last["b"]
                pieces.remove(other)
                changed = True
                break
            if changed:
                break
    return pieces


def listed(rows, heading):
    """The directory row closest in direction, if any."""
    best = None
    for row in rows:
        ident = re.match(r"\d+", row["le_ident"])
        if not ident:
            continue
        gap = abs((int(ident.group())*10-heading+90) % 180-90)
        if gap <= 15 and (best is None or bool(value(row["length_ft"])) > bool(value(best["length_ft"]))):
            best = row
    return best


def collect(args):
    scope = json.loads((ROOT/"tools/airfield_scope.json").read_text("utf8"))
    index = {r["key"]: r for r in json.loads((BOOK/"catalog.json").read_text("utf8"))["entries"]}
    chart = json.loads((ROOT/"data/strait.json").read_text("utf8"))["chart_bounds_deg"]
    table = defaultdict(list)
    with open(args.runways, encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            table[row["airport_ref"]].append(row)
    sites = {}
    with open(args.airports, encoding="utf-8-sig", newline="") as stream:
        for r in csv.DictReader(stream):
            lat, lon = float(r["latitude_deg"]), float(r["longitude_deg"])
            if not (args.box[0] <= lon <= args.box[2] and args.box[1] <= lat <= args.box[3]):
                continue
            key = "oa-"+r["id"]
            entry, extra = index.get(key), scope["listed"].get(key)
            if r["type"] == "heliport" and key not in scope["history"]:
                continue
            if not entry and not extra and key not in scope["history"]:
                continue
            kind = entry["category"] if entry else extra["kind"] if extra else "军用"
            kind = scope["class_now"].get(key, kind)
            inside = chart["west"] <= lon < chart["east"] and chart["south"] <= lat < chart["north"]
            sites[key] = {"key": key, "id": r["id"], "name": entry["name"] if entry else extra["name"] if extra else {"oa-5512": "龙潭机场", "oa-571687": "新社机场"}[key],
                          "code": (entry or {}).get("scene_id") or r["icao_code"], "class": kind, "area": "现有图幅" if inside else "扩容",
                          "at": (lat, lon), "elev": value(r["elevation_ft"]), "scene": bool(entry and entry["scene_id"])}
    groups, loose = defaultdict(list), []
    for strip in strips(json.loads(Path(args.osm).read_text("utf8"))):
        middle = (strip["a"][0]+strip["b"][0])/2, (strip["a"][1]+strip["b"][1])/2
        near = min(sites.values(), key=lambda s: metres(middle, s["at"]))
        if metres(middle, near["at"]) < 3500:
            groups[near["key"]].append(strip)
        else:
            loose.append(strip)
    rows = []
    for key, site in sites.items():
        base = {"key": key, "name": site["name"], "code": site["code"], "class": site["class"], "area": site["area"],
                "lat": round(site["at"][0], 5), "lon": round(site["at"][1], 5), "elev_m": round(site["elev"]*.3048) if site["elev"] is not None else ""}
        used = set()
        for strip in sorted(groups[key], key=lambda s: -metres(s["a"], s["b"])):
            length, heading = metres(strip["a"], strip["b"]), bearing(strip["a"], strip["b"])
            if len(groups[key]) > 1 and length < (1200 if strip["state"] == "在建" else 500):
                continue
            match = listed(table[site["id"]], heading)
            if match:
                used.add(match["id"])
            size, wide = (value(match["length_ft"]), value(match["width_ft"])) if match else (None, None)
            rows.append(base | {"runway": label(strip["ref"], heading), "true_heading_deg": round(heading, 1),
                                "mapped_length_m": round(length), "listed_length_m": round(size*.3048) if size else "", "listed_width_m": round(wide*.3048) if wide else "",
                                "surface": strip["surface"], "end_lat": round(strip["a"][0], 6), "end_lon": round(strip["a"][1], 6),
                                "opposite_lat": round(strip["b"][0], 6), "opposite_lon": round(strip["b"][1], 6), "state": strip["state"],
                                "source": f'https://www.openstreetmap.org/way/{strip["id"]}'})
        for row in table[site["id"]]:
            size = value(row["length_ft"])
            if row["id"] in used or not size or groups[key]:
                continue
            ends = [value(row[k]) for k in ("le_latitude_deg", "le_longitude_deg", "he_latitude_deg", "he_longitude_deg")]
            rows.append(base | {"runway": f'{row["le_ident"]}/{row["he_ident"]}', "true_heading_deg": value(row["le_heading_degT"]) or "", "mapped_length_m": "",
                                "listed_length_m": round(size*.3048), "listed_width_m": round(value(row["width_ft"])*.3048) if value(row["width_ft"]) else "",
                                "surface": row["surface"], **dict(zip(("end_lat", "end_lon", "opposite_lat", "opposite_lon"), (e if e is not None else "" for e in ends))),
                                "state": "", "source": "https://ourairports.com/data/"})
        if not any(r["key"] == key for r in rows):
            rows.append(base | {"source": "https://ourairports.com/data/"})
    return rows, sites, scope, index, groups


def scene_check(groups, index):
    """Largest differences between the scene strips and the mapped ones."""
    owner = {r["scene_id"]: k for k, r in index.items() if r["scene_id"]}
    out = []
    for f in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
        best = None
        for strip in groups[owner[f["id"]]]:
            heading = bearing(strip["a"], strip["b"])
            turn = abs((heading-f["heading"]+90) % 180-90)
            if turn > 8 or metres(strip["a"], strip["b"]) < 500:
                continue
            start = strip["a"] if abs((heading-f["heading"]+180) % 360-180) < 90 else strip["b"]
            other = strip["b"] if start is strip["a"] else strip["a"]
            axis = math.radians(bearing(start, other))
            north, east = (f["lat"]-start[0])*111195, (f["lon"]-start[1])*111195*math.cos(math.radians(start[0]))
            along, side = north*math.cos(axis)+east*math.sin(axis), east*math.cos(axis)-north*math.sin(axis)
            if best is None or abs(side) < abs(best[1]):
                best = along, side, metres(start, other), turn, strip["id"]
        out.append((f, best))
    return out


def report(rows, sites, scope, index, checks):
    places = json.loads((BOOK/"places.json").read_text("utf8"))
    out = ["# 图幅内军用与军民合用机场\n", "本页由 [tools/airfield_strips.py](../tools/airfield_strips.py) 生成，供场景、航图和手册共用。全部固定翼场址（含民航和通用）的跑道端点见 [catalog-gaps-airfields.csv](catalog-gaps-airfields.csv)。\n",
           "- 位置、标高和公布长度来自 [OurAirports](https://ourairports.com/data/)（公有领域）。跑道端点来自 [OpenStreetMap](https://www.openstreetmap.org/copyright)（ODbL 1.0），取自 2026 年 12 月 31 日的数据。",
           "- “图上长度”是公开地图所绘两端的距离，可能包含端外道面，不等于公布的可用长度。带 * 的跑道编号按真方位推算，地图上没有标注。",
           "- 历史只写建成、改建和民航使用。没有查到可靠记录的写明未查到。不写驻场单位、装备和防护设施。\n"]
    by = defaultdict(list)
    for r in rows:
        by[r["key"]].append(r)
    order = {"军用": 0, "历史": 1, "军民合用": 2}
    for area in ("现有图幅", "扩容"):
        chosen = [s for s in sites.values() if s["area"] == area and (s["class"] in ("军用", "军民合用") or s["key"] in scope["history"])]
        out.append(f"## {area}（{len(chosen)} 处）\n")
        out += ["| 机场 | 类别 | 位置 | 标高 m | 跑道 | 真方位 | 图上长度 m | 公布长 × 宽 m | 场景 | 公开历史 | 出处 |", "| --- | --- | --- | ---: | --- | ---: | ---: | --- | :-: | --- | --- |"]
        for s in sorted(chosen, key=lambda s: (order.get(s["class"], 3), s["name"])):
            note = scope["history"].get(s["key"])
            if note:
                text, links = note["text"], note["sources"]
            elif s["scene"]:
                p = places[s["code"]]
                text = "，".join(x for x in (dated(p["construction"], "始建"), dated(p["opened"], "通航")) if x)+"。"+p["history"]
                links = p["sources"][:2]
            else:
                text, links = "未查到。", []
            lines = by[s["key"]]
            field = lambda name: "<br>".join(str(r.get(name, "") or "—") for r in lines)
            listed_size = "<br>".join(f'{r.get("listed_length_m") or "—"} × {r.get("listed_width_m") or "—"}' for r in lines)
            strips_ = "<br>".join((r.get("runway") or "—")+(f'（{r["state"]}）' if r.get("state") else "") for r in lines)
            maps = [r["source"] for r in lines if "openstreetmap" in r["source"]]
            cite = " ".join(f"[{i}]({u})" for i, u in enumerate(dict.fromkeys(links+maps), 1))
            out.append(f'| {s["name"]}{" "+s["code"] if s["code"] else ""} | {s["class"]} | {s["at"][0]:.4f}, {s["at"][1]:.4f} | {lines[0]["elev_m"] if lines[0]["elev_m"] != "" else "—"} | {strips_} | {field("true_heading_deg")} | {field("mapped_length_m")} | {listed_size} | {"有" if s["scene"] else "—"} | {text} | {cite} |')
        out.append("")
    out += ["## 现有场景跑道与公开地图的差别\n", "沿跑道方向的差取场景入口点相对地图端点的位置，正值表示在端点以内。入口内移和端外道面会造成正常差别。横向差超过 25 m、方向差超过 1° 或长度差超过 150 m 的列在这里。\n",
            "| 跑道 | 横向差 m | 沿向差 m | 方向差 ° | 场景长 m | 图上长 m | 地图 |", "| --- | ---: | ---: | ---: | ---: | ---: | --- |"]
    absent = []
    for f, best in checks:
        name = f'{f["name"]} {f["id"]} {f["end"]}'
        if best is None:
            absent.append(name)
            continue
        along, side, length, turn, way = best
        if abs(side) > 25 or turn > 1 or abs(length-f["length"]) > 150:
            out.append(f'| {name} | {side:+.0f} | {along:+.0f} | {turn:.1f} | {f["length"]:.0f} | {length:.0f} | [路径](https://www.openstreetmap.org/way/{way}) |')
    out.append("\n公开地图上没有找到同方向跑道："+("、".join(absent) or "无")+"。")
    return "\n".join(out)+"\n"


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--airports", required=True)
    cli.add_argument("--runways", required=True)
    cli.add_argument("--osm", required=True)
    cli.add_argument("--box", type=float, nargs=4, default=(109.75, 20, 125, 30))
    cli.add_argument("--write", action="store_true")
    args = cli.parse_args()
    rows, sites, scope, index, groups = collect(args)
    text = report(rows, sites, scope, index, scene_check(groups, index))
    if not args.write:
        print(text)
        return
    (ROOT/"docs/catalog-gaps-airfields.md").write_text(text, "utf8")
    with (ROOT/"docs/catalog-gaps-airfields.csv").open("w", encoding="utf8", newline="") as stream:
        sheet = csv.DictWriter(stream, HEADER, restval="", lineterminator="\n")
        sheet.writeheader()
        sheet.writerows(sorted(rows, key=lambda r: (r["area"], r["class"], r["key"])))
    print(len(sites), "sites", len(rows), "rows", sum(bool(r.get("mapped_length_m")) for r in rows), "mapped strips")


if __name__ == "__main__":
    main()
