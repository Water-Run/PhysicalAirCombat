# SPDX-License-Identifier: GPL-3.0-or-later
"""How finished the map is in every prefecture, measured against Fuzhou.

python tools/region_survey.py --write     measure and renew docs/region-survey.csv and .md
python tools/region_survey.py --check     fail when a prefecture got worse than the CSV
python tools/region_survey.py             print the table

Everything is counted from the installed scenery and the lists in
data/gazetteer. Nothing here is typed by hand. Needs NumPy.
"""
import argparse
from collections import Counter, defaultdict
import csv
import json
import math
from pathlib import Path
import re
import struct
import sys
import zlib

import numpy as np
import street_pages

from gazetteer_check import phase, scales, table
import prefectures

ROOT = Path(__file__).resolve().parents[1]
CITY = ROOT/"data/city"
CSV, PAGE = ROOT/"docs/region-survey.csv", ROOT/"docs/region-survey.md"
STEP = .01
HOME = "福建", "福州市"
# Columns where a smaller number is better. The rest may only grow.
LESS = {"missing_bridges", "missing_long_bridges", "missing_landmarks", "missing_airfields", "photo_m"}
FREE = {"province", "name", "stage", "land_km2", "sectors", "estimated"}
FIELDS = ("province name stage land_km2 sectors road_km tiered_pct main_road_pct outlined estimated outlined_pct storeys photo_m photo_pct "
          "own_landmarks missing_landmarks own_bridges missing_bridges missing_long_bridges airfields missing_airfields").split()


class Grid:
    """Prefecture of any point from a 0.01 degree raster of the outlines."""
    def __init__(self):
        self.west, self.south = 109.5, 19.5
        self.nx, self.ny = round((125.5-self.west)/STEP), round((30.5-self.south)/STEP)
        self.cells = np.zeros((self.ny, self.nx), np.int16)
        self.names = [("", "")]
        for _, province, name, rings in reversed(prefectures.outlines()):
            self.names.append((province, name))
            for j in range(max(0, int((min(r[1] for r in rings)-self.south)/STEP)), min(self.ny, int((max(r[3] for r in rings)-self.south)/STEP)+1)):
                lat, cuts = self.south+(j+.5)*STEP, []
                for west, south, east, north, p in rings:
                    if south <= lat <= north:
                        cuts += [a+(c-a)*(lat-b)/(d-b) for (a, b), (c, d) in zip(p, p[1:]+p[:1]) if (b > lat) != (d > lat)]
                cuts = np.clip(np.round((np.sort(cuts)-self.west)/STEP), 0, self.nx).astype(int)
                for a, b in zip(cuts[0::2], cuts[1::2]):
                    self.cells[j, a:b] = len(self.names)-1

    def __call__(self, lon, lat):
        i, j = np.floor((np.asarray(lon)-self.west)/STEP).astype(int), np.floor((np.asarray(lat)-self.south)/STEP).astype(int)
        ok = (i >= 0) & (i < self.nx) & (j >= 0) & (j < self.ny)
        return np.where(ok, self.cells[np.clip(j, 0, self.ny-1), np.clip(i, 0, self.nx-1)], 0)


def tiers(path):
    """Length of the paved quads and of those that carry a road tier, by 2 km page."""
    with street_pages.open_pages(path) as f:
        _, n = struct.unpack("<4sI", f.read(8))
        for _ in range(n):
            x, z, nv, _, _, size = struct.unpack("<ii4I", f.read(24))
            v = np.frombuffer(zlib.decompress(f.read(size)), "<f4", nv*10)
            p, style = v[:nv*3].reshape(-1, 4, 3), v[nv*8:].reshape(-1, 4, 2)[:, 0, 0]
            top = style > 0
            length = np.linalg.norm((p[top, 0]+p[top, 1]-p[top, 2]-p[top, 3])*.5, axis=1)
            # tools/road_tiers.py: width below 64, then flag bits, with the tier from bit 7 of the flags.
            tier = style[top].astype(np.int64) >> 13 & 7
            yield (x+.5)*2000, (z+.5)*2000, float(length.sum()), float(length[tier > 0].sum())


def measure(roads=True):
    grid = Grid()
    rows = defaultdict(Counter)
    best = {}
    photos = [(r["lon"], r["lat"], r["width"], r["height"], max(r["width"], r["height"])/1280) for r in json.loads((CITY/"regions.json").read_text("utf8"))]
    pages = CITY/"imagery.grid"
    imagery = None
    if pages.is_file():
        head = struct.unpack("<4s5H", pages.open("rb").read(14))
        imagery = head, np.frombuffer(pages.read_bytes()[14:14+4*(head[3]*head[4]+1)], "<u4")
    for d in json.loads((CITY/"districts.json").read_text("utf8")):
        east, north = scales(d["lat"])
        raw = np.fromfile(CITY/(d["key"]+".blocks"), "<f4", offset=40).reshape(-1, 10)
        lon, lat = d["lon"]+raw[:, 0]/east, d["lat"]-raw[:, 1]/north
        owner = grid(lon, lat)
        middle = int(grid(d["lon"], d["lat"]))
        rows[middle]["sectors"] += 1
        # Style 9 separates mapped walls from fitted blocks. Bases and roof parts are not counted twice.
        mapped = raw[:, 9] == 0
        fitted = (raw[:, 9] == 1) & (raw[:, 7] < 1.5)
        for k, n in zip(*np.unique(owner[mapped], return_counts=True)):
            rows[k]["outlined"] += int(n)
        for k, n in zip(*np.unique(owner[fitted], return_counts=True)):
            rows[k]["estimated"] += int(n)
        house = mapped | fitted
        size = np.full(len(raw), 111.)
        size[:] = 111195*math.cos(math.radians(d["lat"]))/1500
        inside = (lon >= 119+2048/12000) & (lon < 119+6144/12000) & (lat >= 26-1024/12000) & (lat < 26+3072/12000)
        size[inside] = 9.3
        for x, y, w, h, m in photos:
            inside = (abs(lon-x)*east < w/2) & (abs(lat-y)*north < h/2)
            size[inside] = np.minimum(size[inside], m)
        if imagery:
            (_, west, south, nx, ny, edge), index = imagery
            i, j = np.floor((lon-west)*8).astype(int), np.floor((lat-south)*8).astype(int)
            ok = (i >= 0) & (i < nx) & (j >= 0) & (j < ny)
            cell = np.where(ok, j*nx+i, 0)
            inside = ok & (index[cell+1] > index[cell])
            size[inside] = np.minimum(size[inside], 111195*math.cos(math.radians(d["lat"]))/8/edge)
        for k in np.unique(owner[house]):
            s = house & (owner == k)
            rows[k]["photo_houses"] += int((size[s] < 20).sum())
            rows[k]["photo_sum"] += float(size[s].sum())
            rows[k]["houses"] += int(s.sum())
        rows[middle]["storeys"] += json.loads((CITY/(d["key"]+".json")).read_text("utf8"))["stats"].get("tagged", 0)
        if roads:
            for x, z, length, tiered in tiers(CITY/(d["key"]+".roads")):
                k = int(grid(d["lon"]+x/east, d["lat"]-z/north))
                rows[k]["road"] += length
                rows[k]["tiered"] += tiered
    numbers = {name: i for i, name in enumerate(grid.names)}

    def owner_of(row):
        return int(grid(float(row["lon"]), float(row["lat"])))
    for r in table("roads"):
        cover = re.search(r"场景覆盖 (\d+)%", r["note"])
        total = re.search(r"合计 ([\d.]+) 公里", r["note"])
        if r["in_map"] == "now" and total:
            k = owner_of(r)
            rows[k]["main"] += float(total[1])
            rows[k]["main_drawn"] += float(total[1])*(int(cover[1]) if cover else 0)/100
    for r in table("bridges"):
        if r["in_map"] == "now":
            k = owner_of(r)
            size = re.search(r"约 (\d+) 米", r["note"])
            rows[k]["own_bridges"] += r["model"] == "built"
            rows[k]["missing_bridges"] += r["model"] == "missing"
            rows[k]["missing_long_bridges"] += r["model"] == "generic" and bool(re.search("斜拉|悬索", r["note"])) and bool(size) and int(size[1]) >= 400
    for r in table("landmarks"):
        if r["in_map"] == "now":
            k = owner_of(r)
            rows[k]["own_landmarks"] += r["model"] == "built"
            rows[k]["missing_landmarks"] += r["model"] == "missing"
    seen = {}
    for r in table("airfields"):
        if r["in_map"] == "now":
            site = r["id"].split("/")[0]
            seen[site] = owner_of(r), seen.get(site, (0, False))[1] or r["model"] == "built", r["kind"]
    for k, built, kind in seen.values():
        rows[k]["airfields"] += built
        # A closed field or an unverified strip needs a page, not a runway.
        rows[k]["missing_airfields"] += not built and kind not in ("历史", "待核")
    y = np.arange(grid.ny)*STEP+grid.south+STEP/2
    x = np.arange(grid.nx)*STEP+grid.west+STEP/2
    area = np.array([math.prod(scales(v))*STEP*STEP*1.e-6 for v in y])
    limits = json.loads((ROOT/"data/strait.json").read_text("utf8"))["chart_bounds_deg"]
    shown = (x > limits["west"]) & (x < limits["east"])
    out = []
    for name, k in numbers.items():
        if not k:
            continue
        own = grid.cells == k
        now = own & shown[None, :] & ((y > limits["south"]) & (y < limits["north"]))[:, None]
        r = rows[k]
        houses = r["outlined"]+r["estimated"]
        stages = [s for s in ("now", "phase1", "phase2", "phase3") if s == "now" and now.any()
                  or s != "now" and any(phase(x[i], y[j]) == s for j, i in np.argwhere(own)[::25])]
        if not stages:
            continue
        land = float((now*area[:, None]).sum())
        out.append(dict(zip(FIELDS, (*name, "+".join(stages), round(land), r["sectors"], round(r["road"]/1000), round(100*r["tiered"]/max(r["road"], 1)),
                   round(100*r["main_drawn"]/r["main"]) if r["main"] else 100, r["outlined"], r["estimated"], round(100*r["outlined"]/max(houses, 1), 1), r["storeys"],
                   round(r["photo_sum"]/r["houses"], 1) if r["houses"] else 0, round(100*r["photo_houses"]/max(r["houses"], 1)),
                   *(int(r[f]) for f in FIELDS[14:])))))
    order = {s: i for i, s in enumerate(("now", "phase1", "phase2", "phase3"))}
    out.sort(key=lambda r: (order[r["stage"].split("+")[0]], r["province"], -r["outlined"]-r["estimated"], r["name"]))
    return out


def saved():
    with CSV.open(encoding="utf8", newline="") as f:
        return list(csv.DictReader(f))


def worse(rows):
    """Every figure that moved the wrong way since the CSV was written."""
    old = {(r["province"], r["name"]): r for r in saved()}
    out = []
    for r in rows:
        before = old.pop((r["province"], r["name"]), None)
        if not before:
            continue
        # A share means little while an area is still being added to the map.
        for f in FIELDS:
            if f in FREE or before["stage"] != r["stage"]:
                continue
            a, b = float(before[f]), float(r[f])
            slack = max(1., abs(a)*.02) if f in ("road_km", "outlined", "storeys", "photo_m", "photo_pct", "outlined_pct", "main_road_pct", "tiered_pct") else 0.
            if (b-a if f in LESS else a-b) > slack:
                out.append(f"{r['province']}{r['name']} {f} {before[f]} -> {r[f]}")
    return out+[f"{p}{n} is no longer measured" for p, n in old]


def gaps(r, home):
    """What separates one prefecture from Fuzhou, in words."""
    out = []
    houses = r["outlined"]+r["estimated"]
    if r["tiered_pct"] < max(5, home["tiered_pct"]-5):
        out.append("道路未分级")
    if r["main_road_pct"] < min(95, home["main_road_pct"]):
        out.append(f"干道只画了 {r['main_road_pct']}%")
    if home["photo_pct"]-r["photo_pct"] > 10:
        out.append(f"近景影像 {r['photo_m']:g} 米每像素")
    if r["outlined_pct"] < home["outlined_pct"]*.7:
        out.append(f"真实轮廓楼只占 {r['outlined_pct']}%")
    share = lambda a: 1.e5*a["own_landmarks"]/max(a["outlined"]+a["estimated"], 1)
    if houses and share(r) < share(home)*.5:
        out.append(f"逐处建模的地标 {r['own_landmarks']} 处")
    if r["missing_long_bridges"]:
        out.append(f"{r['missing_long_bridges']} 座缆索桥没有桥塔")
    if r["missing_bridges"]:
        out.append(f"缺 {r['missing_bridges']} 座桥")
    if r["missing_airfields"]:
        out.append(f"缺 {r['missing_airfields']} 处机场")
    return "、".join(out) or "—"


def report(rows):
    now = [r for r in rows if "now" in r["stage"].split("+") and r["land_km2"] >= 20]
    home = next(r for r in rows if (r["province"], r["name"]) == HOME)
    total = Counter()
    for r in now:
        total.update({f: r[f] for f in FIELDS[3:] if not f.endswith("pct") and f != "photo_m"})
    behind = Counter()
    for r in now:
        for word in ("道路未分级", "干道只画", "近景影像", "真实轮廓楼", "逐处建模", "缆索桥没有桥塔", "座桥、", "处机场"):
            behind[word] += word in gaps(r, home)+"、"
    text = f"""# 各地级市完成度

本页由 [tools/region_survey.py](../tools/region_survey.py) 从已装入的地景量出，不手工改写。数值表见 [region-survey.csv](region-survey.csv)。以福州为准，逐列比较。台湾按县市，冲绳按市町村。

- 轮廓楼指有公开地图轮廓的楼体，估算楼按聚落和地表补建。有层数一列按分区中心归属，其余按每栋楼的位置归属。
- 近景影像取每栋楼所在处最细一层卫星底图的像素边长平均值。小于 20 米计入覆盖。
- 干道覆盖取高速、国道和主干道在场景里画出的长度比例，区内没有干道的记 100。道路分级指路面带有五级道路的宽度与分隔带。
- 地标只数逐处建模的，按每十万栋楼的处数与福州比较。缆索桥只数 400 米以上的斜拉桥和悬索桥。
- 缺机场不计历史场址和类别待核的场址。行政区轮廓简化到约 300 米，不代表法定界线。

地理数据 © [OpenStreetMap 贡献者](https://www.openstreetmap.org/copyright)，ODbL 1.0。

## 合计

现有图幅内 {len(now)} 个地级行政区，{total['sectors']:,} 个分区，道路 {total['road_km']:,} 公里，轮廓楼 {total['outlined']:,} 栋，估算楼 {total['estimated']:,} 栋，逐处建模的地标 {total['own_landmarks']} 处，单独建模的桥 {total['own_bridges']} 座，有场景的机场 {total['airfields']} 处。

| 与福州的差距 | 地区数 |
| --- | ---: |
| 道路没有五级外观（福州 {home['tiered_pct']}%） | {behind['道路未分级']} |
| 干道覆盖低于福州（福州 {home['main_road_pct']}%） | {behind['干道只画']} |
| 近景影像较粗（福州平均 {home['photo_m']:g} 米每像素，覆盖 {home['photo_pct']}%） | {behind['近景影像']} |
| 轮廓楼比例不到福州的七成（福州 {home['outlined_pct']:g}%） | {behind['真实轮廓楼']} |
| 地标密度不到福州一半（福州 {home['own_landmarks']} 处） | {behind['逐处建模']} |
| 有缆索桥没做桥塔 | {behind['缆索桥没有桥塔']} |
| 有机场没做场景 | {behind['处机场']} |

## 现有图幅

| 地区 | 道路 km | 分级 % | 干道覆盖 % | 轮廓楼 | 估算楼 | 轮廓 % | 有层数 | 影像 m/像素 | 影像覆盖 % | 地标 | 桥 | 机场 | 与福州的差距 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
"""
    for r in now:
        text += (f"| {r['province']}{'' if r['province'] == r['name'] else ' '+r['name']} | {r['road_km']:,} | {r['tiered_pct']} | {r['main_road_pct']} | {r['outlined']:,} | {r['estimated']:,} | "
                 f"{r['outlined_pct']:g} | {r['storeys']:,} | {r['photo_m']:g} | {r['photo_pct']} | {r['own_landmarks']} | {r['own_bridges']} | {r['airfields']} | {gaps(r, home)} |\n")
    later = [r for r in rows if r["stage"] != "now"]
    text += "\n## 扩图范围\n\n这些地区全部或部分在计划的扩图范围内，装入前不计完成度。\n\n| 期次 | 地区 |\n| --- | --- |\n"
    for stage, title in (("phase1", "第 1 期"), ("phase2", "第 2 期"), ("phase3", "第 3 期")):
        names = [r["province"]+("" if r["province"] == r["name"] else r["name"]) for r in later if stage in r["stage"].split("+")]
        if names:
            text += f"| {title} | {'、'.join(names)} |\n"
    return text


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--write", action="store_true")
    cli.add_argument("--check", action="store_true")
    args = cli.parse_args()
    rows = measure()
    if args.check:
        found = worse(rows)
        print("\n".join(found) or f"{len(rows)} prefectures, none worse than the record.")
        sys.exit(bool(found))
    if args.write:
        with CSV.open("w", encoding="utf8", newline="") as f:
            writer = csv.DictWriter(f, FIELDS, lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
        PAGE.write_text(report(rows), "utf8", newline="\n")
    else:
        print(report(rows))


if __name__ == "__main__":
    main()
