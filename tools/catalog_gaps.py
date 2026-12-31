# SPDX-License-Identifier: GPL-3.0-or-later
"""List what the airports and the manual still lack, from the real inventory.

Usage:
  godot --headless --path native -s res://tests/wiki_dump.gd -- --out=wiki.json
  python tools/catalog_gaps.py --wiki wiki.json --airports airports.csv \
      --runways runways.csv [--write]

The two CSV files are OurAirports exports. They are not redistributed.
Military airfields appear by their public listing name only.
"""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
import math
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT/"data"
BOOK = DATA/"airfield-guide"
SCOPE = ROOT/"tools/airfield_scope.json"
FIXED = ("large_airport", "medium_airport", "small_airport", "closed", "seaplane_base")
# Characters of running text below which an entry reads like a caption.
SHORT = {"airport": 200, "aircraft": 450, "equipment": 350, "concept": 260, "store": 200}
SHARED = 3
GENERIC = re.compile(r"^(运动场|公共商业建筑|综合楼|体育馆|體育館|行政大樓|教学楼|活動中心|室内体育馆|\d+栋教学楼|綜合球場)$")


def load(path):
    return json.loads(Path(path).read_text("utf8"))


def size(*parts):
    return sum(len(re.sub(r"\s", "", str(p or ""))) for p in parts)


def metres(a, b):
    k = math.cos(math.radians((a[0]+b[0])/2))
    return math.hypot((a[0]-b[0])*111195, (a[1]-b[1])*111195*k)


def number(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def sentences(text):
    return [s.strip() for s in re.split(r"[。！？\n]", str(text)) if len(s.strip()) >= 12]


def shared_ratio(texts):
    """Share of each entry's text that also stands in two or more others."""
    seen = defaultdict(set)
    for key, text in texts.items():
        for s in sentences(text):
            seen[s].add(key)
    out = {}
    for key, text in texts.items():
        rows = sentences(text)
        total = sum(map(len, rows))
        out[key] = sum(len(s) for s in rows if len(seen[s]) >= SHARED)/total if total else 0
    return out


def runway_check(strip, reference, published):
    """Difference between a scene strip, the official figure and the public table."""
    official = [int(n.replace(",", "")) for n in re.findall(r"\d[\d,]*", published or "")][:2]
    agrees = len(official) == 2 and abs(strip["length"]-official[0]) <= 30 and abs(strip["width"]-official[1]) <= 3
    if len(official) == 2 and not agrees:
        return f'与官方尺寸不同（官方 {official[0]} × {official[1]} m，场景 {strip["length"]:.0f} × {strip["width"]:.0f} m）'
    reference = [r for r in reference if re.search(r"\d", r["le_ident"])]
    if not reference:
        return "官方尺寸一致" if agrees else "公开表无跑道"
    marks = {strip["end"].lstrip("0"), strip["opposite"].lstrip("0")}
    match = None
    for row in reference:
        ends = {row["le_ident"].lstrip("0"), row["he_ident"].lstrip("0")}
        if marks == ends:
            match = row
            break
    if match is None:
        have = "、".join(f'{r["le_ident"]}/{r["he_ident"]}' for r in reference)
        return f"编号不同（公开表 {have}）"
    notes = []
    length = number(match["length_ft"])
    if length and not agrees:
        delta = strip["length"]-length*.3048
        if abs(delta) > 30:
            notes.append(f"长度差 {delta:+.0f} m")
    width = number(match["width_ft"])
    if width and not agrees and abs(strip["width"]-width*.3048) > 3:
        notes.append(f'宽度差 {strip["width"]-width*.3048:+.0f} m')
    ends = []
    for side in ("le", "he"):
        point = number(match[side+"_latitude_deg"]), number(match[side+"_longitude_deg"])
        if None not in point:
            ends.append(metres(point, (strip["lat"], strip["lon"])))
    if ends and min(ends) > 120:
        notes.append(f"入口点差 {min(ends):.0f} m")
    if not notes:
        return "官方尺寸一致" if agrees else "公开表一致" if length else "公开表无长度"
    return "，".join(notes)


def airports(args, box):
    fields = load(DATA/"airfields.json")
    places = load(BOOK/"places.json")
    english = load(BOOK/"places-en.json")
    photos = load(BOOK/"photos.json")
    index = {row["key"]: row for row in load(BOOK/"catalog.json")["entries"]}
    scope = load(SCOPE)
    chart = (ROOT/"native/navmap.gd").read_text("utf8")
    marks_references = "references" in chart
    bounds = load(DATA/"strait.json")["chart_bounds_deg"]
    strips = defaultdict(list)
    for f in fields:
        strips[f["id"]].append(f)
    table = defaultdict(list)
    with open(args.runways, encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            table[row["airport_ref"]].append(row)
    rows, covered = [], set()

    def photo_keys(code):
        return [k for k in photos if k.split("-")[0] == code and not k.endswith(("-model", "-satellite", "-apron"))]

    with open(args.airports, encoding="utf-8-sig", newline="") as stream:
        listing = list(csv.DictReader(stream))
    for item in listing:
        lat, lon = float(item["latitude_deg"]), float(item["longitude_deg"])
        if not (box[0] <= lon <= box[2] and box[1] <= lat <= box[3]):
            continue
        if item["type"] not in FIXED or (item["type"] == "closed" and "heli" in item["name"].lower()):
            continue
        key = "oa-"+item["id"]
        entry = index.get(key)
        old = bounds["west"] <= lon < bounds["east"] and bounds["south"] <= lat < bounds["north"]
        row = {"key": key, "area": "现有图幅" if old else "扩容", "code": item["icao_code"] or "", "iata": item["iata_code"],
               "lat": lat, "lon": lon, "strips": [], "page": 0, "photo": 0, "runway": "", "gaps": []}
        if entry:
            row.update(name=entry["name"], kind=entry["category"], status=entry["status"])
        else:
            extra = scope["listed"].get(key)
            if not extra:
                raise SystemExit(f'{key} {item["name"]}: add a Chinese name and class to {SCOPE.name}')
            row.update(name=extra["name"], kind=extra["kind"], status="未收录")
        scene = entry["scene_id"] if entry else ""
        if scene:
            covered.add(scene)
            row["code"] = scene
            place = places[scene]
            row["strips"] = [f'{f["end"]}/{f["opposite"]}' for f in strips[scene]]
            row["page"] = size(place["story"], place["history"])
            row["english"] = size(english.get(scene, {}).get("story", ""), english.get(scene, {}).get("history", ""))
            row["photo"] = len(photo_keys(scene))
            row["sources"] = len(place["sources"])
            row["runway"] = "；".join(runway_check(f, table[item["id"]], place["runways"].get(f["end"], {}).get("published")) for f in strips[scene])
            row["published"] = all(place["runways"].get(f["end"], {}).get("published") for f in strips[scene])
            sat = photos.get(place["satellite"], {}).get("frame", {})
            wide = sat.get("width_m")
            row["pixel"] = round(wide/1920, 1) if wide else None
            for name, gap in (("standard", "缺飞行区等级"), ("construction", "缺建设时间"), ("opened", "缺通航时间")):
                if not place[name]:
                    row["gaps"].append(gap)
            if row["page"] < SHORT["airport"]:
                row["gaps"].append("正文过短")
            if not row["photo"]:
                row["gaps"].append("无实拍")
            if not row["published"]:
                row["gaps"].append("缺公开跑道尺寸")
            if any(not part.endswith("一致") for part in row["runway"].split("；")):
                row["gaps"].append("跑道待核")
            row["chart"] = True
        else:
            row["page"] = size(entry["reason"]) if entry else 0
            row["chart"] = bool(entry) and marks_references
            if not entry:
                row["gaps"].append("无条目")
            else:
                if entry["status"] == "待核":
                    row["gaps"].append("类别待核")
                if row["page"] < 60:
                    row["gaps"].append("只有一句话")
            if not row["chart"]:
                row["gaps"].append("航图无标志")
            if row["kind"] in ("民用", "军民合用") and item["type"] != "closed":
                row["gaps"].append("无场景跑道")
        rows.append(row)
    missing = set(strips)-covered
    if missing:
        raise SystemExit(f"Scene airports without a public record: {sorted(missing)}")
    for extra in scope["unlisted"]:
        lat, lon = extra["lat"], extra["lon"]
        if not (box[0] <= lon <= box[2] and box[1] <= lat <= box[3]):
            continue
        old = bounds["west"] <= lon < bounds["east"] and bounds["south"] <= lat < bounds["north"]
        rows.append({"key": extra["source"], "area": "现有图幅" if old else "扩容", "code": extra.get("code", ""), "iata": "",
                     "lat": lat, "lon": lon, "strips": [], "page": 0, "photo": 0, "runway": "", "chart": False, "name": extra["name"],
                     "kind": extra["kind"], "status": "未收录", "gaps": ["无条目", "航图无标志"]})
    return rows


def manual(wiki):
    """One row per aircraft, engine, seat, sensor, store and article."""
    rows = []

    def add(kind, key, title, length, short, english, photo, related, model, sources, extra=()):
        gaps = list(extra)
        if length == 0:
            gaps.insert(0, "无条目")
        elif length < short:
            gaps.append("正文过短")
        if length and not english:
            gaps.append("缺英文")
        if photo is not None and not photo:
            gaps.append("无实拍")
        if related:
            gaps.append("照片为近型")
        if model is False:
            gaps.append("无模型")
        if length and not sources:
            gaps.append("未列来源")
        rows.append({"kind": kind, "key": key, "name": title, "length": length, "english": bool(english), "photo": bool(photo),
                     "related": bool(related), "model": model, "gaps": gaps})

    for code, a in wiki["aircraft"].items():
        past = a["history"]
        titles = [r[0] for r in past["zh_CN"]]
        length = size(*a["text"], *(r[1] for r in past["zh_CN"])) if a["story"] else 0
        photo = a["photo"]
        add("机型", code, a["shown"], length, SHORT["aircraft"], past["en"], bool(photo) and photo["loads"], photo.get("related"),
            bool(a.get("meshes", [0])[0]), any("资料" in t for t in titles))
    articles = wiki["articles"]
    shared = shared_ratio({k: "。".join([a["lead"], a["principle"], a["observe"], a["limits"], a["concept"]]) for k, a in articles.items()})
    names = {"engine": "发动机", "scanner": "传感器", "seat": "座椅", "": "原理"}
    for code, a in articles.items():
        exhibit = code.startswith(("engine-", "sensor-", "seat-"))
        kind = names[a["model"] or ("engine" if code.startswith("engine-") else "")]
        body = [a["lead"], a["principle"], a["observe"], a["limits"]]
        extra = [f"雷同 {shared[code]:.0%}"] if shared[code] >= .25 else []
        if exhibit:
            translated = a["history_en"] and a["history_en"] != a["history"] and a["intro_en"]
            photo = a["photo"]
            listed = any("资料" in r[0] for r in a["history"])
            add(kind, code, a["title"], size(*body, *(r[1] for r in a["history"])), SHORT["equipment"], translated,
                bool(photo) and photo["loads"], photo.get("related"), bool(a.get("meshes", [a["model"] in ("scanner", "seat")])[0]), listed, extra)
        else:
            if not a["figure"]:
                extra.append("无图示")
            # The page itself has no reference list, whatever docs/handbook.md says.
            add(kind, code, a["title"], size(*body, a["concept"]), SHORT["concept"], a["english"], None, False, None, "sources" in a, extra)
    for code, s in wiki["stores"].items():
        photo = s["photo"]
        length = size(s["intro"] or (s["notes"][2] if s["notes"] else ""), *(r[1] for r in s["history"]))
        add("副油箱" if s["tank"] else "挂载", "store-"+code, s["title"], length, SHORT["store"], s["history_en"] and s["history_en"] != s["history"],
            bool(photo) and photo["loads"], photo.get("related"), bool(s.get("meshes", [0])[0]), bool(s["notes"] and s["notes"][3]))
    shown = {e.removeprefix("engine-") for e in articles if e.startswith("engine-")}
    for code, e in wiki["engines"].items():
        if code in shown:
            continue
        add("发动机", "engine-"+code, code, 0, 0, False, False, False, e["form"], False, [] if e["table"] else ["无性能表"])
    return rows


def places_in_game(wiki):
    """Landmarks, bridges and weather that the flight shows but the manual never names."""
    source = "".join((ROOT/"native"/n).read_text("utf8") for n in ("wiki_catalog.gd", "wiki_history.gd", "home.gd"))
    sites = load(DATA/"city/landmarks.json")["sites"]
    crafted, areas = [], []
    for s in sites:
        bulk = re.match(r"(regional_|community_|shore_entry_|jiangxin_yard_|shenzhen_plaza_)", s["key"])
        if "terminal" in s["key"]:
            continue
        (areas if bulk else crafted).append(s)
    named = {s["title"] for s in areas if s["title"] and not GENERIC.match(s["title"])}
    bridges = []
    for s in load(DATA/"city/bridge-markers.json")["sites"]:
        if re.search(r"[一-鿿]", s["name"]) and s["name"] not in bridges:
            bridges.append(s["name"])
    return {"crafted": [(s["key"], s["title"], s["title"] in source) for s in crafted], "regional": len(areas), "regional_named": len(named),
            "bridges": [(b, b in source) for b in bridges], "weather": wiki["weather"], "weather_page": "weather" in wiki["articles"]}


def cell(value):
    return str(value).replace("|", "／")


def yes(value):
    return "有" if value else "—"


def report(air, book, world, wiki, box, digest):
    out = []
    say = out.append
    now = [r for r in air if r["area"] == "现有图幅"]
    new = [r for r in air if r["area"] == "扩容"]
    scene = [r for r in now if r["strips"]]
    refs = [r for r in now if not r["strips"]]
    kinds = defaultdict(list)
    for r in book:
        kinds[r["kind"]].append(r)
    fields = load(DATA/"airfields.json")

    def tally(rows, gap):
        return sum(1 for r in rows if any(g.startswith(gap) for g in r["gaps"]))

    say("# 机场与手册缺漏总表\n")
    say("本页由 [tools/catalog_gaps.py](../tools/catalog_gaps.py) 从实际装入游戏的清单生成，不手工改写。逐项明细见 [catalog-gaps.csv](catalog-gaps.csv)。\n")
    say(f"- 图幅取 {box[0]:g}°–{box[2]:g}° E、{box[1]:g}°–{box[3]:g}° N。现有图幅为 113.75°–125° E、21°–29° N。")
    say(f"- 机场对照 [OurAirports](https://ourairports.com/data/) 公开名录（SHA-256 `{digest[:16]}…`），名录缺的通用机场按 [OpenStreetMap](https://www.openstreetmap.org/copyright) 具名场址补列。直升机场不计。")
    say("- 军用与军民合用机场的位置、跑道和公开历史见[机场名单](catalog-gaps-airfields.md)，只用公开地图和名录，不写驻场单位、装备和防护设施。")
    say("- 各系统从哪里读取气温、气压、密度和风，见[环境数据的公共入口](catalog-gaps-environment.md)。")
    say("- 进气道怎样影响推力，与公开数据差多少，见[进气道联动发动机](catalog-gaps-inlet.md)。")
    say("- 手册内容取自 `native/tests/wiki_dump.gd` 的导出，与游戏内手册使用同一套条目、照片和展品。")
    say(f'- 正文过短的界线（去空白字数）：机场 {SHORT["airport"]}，机型 {SHORT["aircraft"]}，设备 {SHORT["equipment"]}，原理 {SHORT["concept"]}，挂载 {SHORT["store"]}。同一句话出现在 {SHARED} 个以上条目时计入雷同。\n')
    say("## 总数\n")
    say("| 类别 | 游戏内数量 | 有条目 | 正文过短 | 有雷同 | 无实拍 | 照片为近型 | 缺英文 | 未列来源 |")
    say("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    no_english = sum(1 for r in scene if not r["english"])
    say(f'| 机场（有场景跑道） | {len(scene)} 场 {len(fields)} 条 | {len(scene)} | {tally(scene, "正文过短")} | — | {tally(scene, "无实拍")} | — | {no_english} | {sum(1 for r in scene if not r["sources"])} |')
    say(f'| 机场（现有图幅，仅资料） | {len(refs)} | {len(refs)-tally(refs, "无条目")} | {tally(refs, "只有一句话")} | — | {len(refs)} | — | — | — |')
    for kind in ("机型", "发动机", "传感器", "座椅", "挂载", "副油箱", "原理"):
        rows = kinds[kind]
        photo = "—" if kind == "原理" else tally(rows, "无实拍")
        say(f'| {kind} | {len(rows)} | {len(rows)-tally(rows, "无条目")} | {tally(rows, "正文过短")} | {tally(rows, "雷同")} | {photo} | {tally(rows, "照片为近型")} | {tally(rows, "缺英文")} | {tally(rows, "未列来源")} |')
    done = sum(1 for _, _, hit in world["crafted"] if hit)
    say(f'| 地标（逐处建模） | {len(world["crafted"])} | {done} | — | — | {len(world["crafted"])} | — | — | — |')
    say(f'| 桥梁（有航图或航标） | {len(world["bridges"])} | {sum(1 for _, h in world["bridges"] if h)} | — | — | {len(world["bridges"])} | — | — | — |')
    say(f'| 天气状态 | {len(world["weather"])} | 合用 1 篇 | — | — | — | — | 1 | 1 |\n')
    say(f'另有 {world["regional"]} 组按用途和轮廓生成的区域建筑，其中 {world["regional_named"]} 个不同名称。数量多而单体资料少，不逐个写条目。\n')

    say("## 补全顺序\n")
    fighters = [r for r in kinds["机型"] if "无条目" in r["gaps"]]
    civil = [r for r in new if r["kind"] in ("民用运输", "国际运输")]
    say("按一次飞行或一次翻阅会碰到的机会、缺口的严重程度排列。\n")
    order = [
        ("现有图幅的机场页", f'{tally(scene, "正文过短")} 场正文不足 {SHORT["airport"]} 字，{tally(scene, "无实拍")} 场没有实拍，{tally(scene, "跑道待核")} 场跑道与官方或公开数据有差别。每次选起降机场都会看到。'),
        ("现有图幅的资料机场", f'{len(refs)} 处在航图上没有标志，{tally(refs, "类别待核")} 处类别待核，{tally(refs, "无条目")} 处名录外通用场址没有条目。福清龙田等常被搜索（U1068）。'),
        ("福州义序", "核对军用与民航属性、始建与改建时间、等级，换清晰副图（U1093）。"),
        ("原理条目", f'{tally(kinds["原理"], "缺英文")} 篇在非中文界面仍显示中文，{tally(kinds["原理"], "未列来源")} 篇页内没有来源，{tally(kinds["原理"], "无图示")} 篇没有图示。所有语言的读者都会遇到。'),
        ("未装模型的机型", f'配置库 {len(kinds["机型"])} 型里 {len(fighters)} 型没有手册条目，搜索不到。补资料条目，注明尚无可飞模型。'),
        ("设备条目", f'传感器和座椅共 {len(kinds["传感器"])+len(kinds["座椅"])} 篇，{tally(kinds["传感器"]+kinds["座椅"], "雷同")} 篇套用相同段落，{tally(kinds["传感器"]+kinds["座椅"], "无实拍")} 篇没有实拍，{tally(kinds["传感器"]+kinds["座椅"], "缺英文")} 篇没有英文沿革。'),
        ("地标、桥梁和天气", f'{len(world["crafted"])} 处逐处建模的地标、{len(world["bridges"])} 座桥没有条目，{len(world["weather"])} 种天气合用一篇。'),
        ("挂载与发动机照片", f'挂载 {tally(kinds["挂载"], "无实拍")} 件、发动机 {tally(kinds["发动机"], "无实拍")} 型没有实拍。副油箱 {tally(kinds["副油箱"], "缺英文")} 件缺英文。'),
        ("扩容范围的运输机场", f'{len(civil)} 场需要跑道、场景和页面，地形整平与净空随后跟进。'),
        ("扩容范围的其余场址", f'{len(new)-len(civil)} 处通用、历史和军用场址按资料条目收录。')]
    for i, (name, why) in enumerate(order, 1):
        say(f"{i}. **{name}**　{why}")
    say("")

    say("## 现有图幅内有场景跑道的机场\n")
    say("“跑道对照”先比场景与机场官方公布的长宽，再比公开表的编号和入口点。长度差 30 m、宽度差 3 m、入口点差 120 m 以内算一致。没有官方尺寸时长宽也比公开表。正文字数不含跑道附注。\n")
    say("| 机场 | 代号 | 类别 | 场景跑道 | 跑道对照 | 正文 | 英文 | 实拍 | 来源 | 副图 m/像素 | 缺漏 |")
    say("| --- | --- | --- | --- | --- | ---: | :-: | ---: | ---: | ---: | --- |")
    for r in sorted(scene, key=lambda r: (-len(r["gaps"]), r["code"])):
        rest = [g for g in r["gaps"] if g != "跑道待核"]
        say(f'| {cell(r["name"])} | {r["code"]} | {r["kind"]} | {"、".join(r["strips"])} | {r["runway"]} | {r["page"]} | {yes(r["english"])} | {r["photo"]} | {r["sources"]} | {r["pixel"] or "—"} | {"、".join(rest) or "—"} |')
    say("\n副图统一取自约 10 m 网格的年度合成影像，放大到页面后必然模糊。换成同场址的清晰实拍才能解决 U1093。\n")

    def listing(rows):
        say("| 场址 | 代号 | 类别 | 现状 | 航图标志 | 条目 | 缺漏 |")
        say("| --- | --- | --- | --- | :-: | :-: | --- |")
        for r in sorted(rows, key=lambda r: (rank.get(r["kind"], 9), r["name"])):
            say(f'| {cell(r["name"])} | {r["code"] or r["iata"] or "—"} | {r["kind"]} | {r["status"]} | {yes(r["chart"])} | {yes(r["status"] != "未收录")} | {"、".join(r["gaps"])} |')
        say("")
    rank = {k: i for i, k in enumerate(("国际运输", "民用运输", "民用", "军民合用", "在建", "通用", "历史", "待核", "军用"))}
    say("## 现有图幅内仅有资料或未收录的场址\n")
    say("这些场址都没有场景跑道、实拍和跑道来源。\n")
    listing(refs)
    say("## 扩容范围内的场址\n")
    say("全部没有场景跑道、航图标志、条目和照片。军民合用属性在逐场写条目时按官方资料确认，表中先统一记作民用运输。\n")
    listing(new)

    say("## 手册条目\n")
    for kind in ("机型", "发动机", "传感器", "座椅", "挂载", "副油箱", "原理"):
        rows = kinds[kind]
        blank = [r for r in rows if "无条目" in r["gaps"]]
        have = [r for r in rows if r not in blank]
        say(f"### {kind}\n")
        say("| 条目 | 字数 | 英文 | 实拍 | 模型 | 缺漏 |")
        say("| --- | ---: | :-: | :-: | :-: | --- |")
        for r in sorted(have, key=lambda r: (-len(r["gaps"]), r["length"])):
            view = "不适用" if r["model"] is None else yes(r["model"])
            picture = "不适用" if kind == "原理" else "近型" if r["related"] else yes(r["photo"])
            say(f'| {cell(r["name"])} | {r["length"]} | {yes(r["english"])} | {picture} | {view} | {"、".join(r["gaps"]) or "—"} |')
        say("")
        if blank:
            say(f'没有条目（{len(blank)}）：{"、".join(cell(r["name"]) for r in blank)}。\n')
    say("### 地标与桥梁\n")
    say(f'逐处建模而没有条目的地标（{sum(1 for _, _, h in world["crafted"] if not h)}）：{"、".join(t for _, t, h in world["crafted"] if not h)}。\n')
    say(f'没有条目的桥梁（{sum(1 for _, h in world["bridges"] if not h)}）：{"、".join(b for b, h in world["bridges"] if not h)}。\n')
    say("### 天气\n")
    say(f'可选状态有{"、".join(world["weather"])}，只有“云、阵风与强对流”一篇。台风、降水和能见度各缺一篇。\n')
    say("## 没有覆盖的部分\n")
    say("- 民航局公报列出全国 270 个颁证运输机场的总数，本表按省份核对图幅内的运输机场，没有拿到带坐标的官方名单。")
    say("- 通用机场更新很快，公开名录和开放地图都有遗漏。表内数量是下限。")
    say("- 模型一栏只确认展品能载入且有可见网格，外形是否准确按[实拍验收](model-verification.md)另查。")
    say("- 照片型号目前只按登记的近型标记统计，还没有逐张目视复核。")
    return "\n".join(out)+"\n"


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--wiki", type=Path, required=True)
    cli.add_argument("--airports", type=Path, required=True)
    cli.add_argument("--runways", type=Path, required=True)
    cli.add_argument("--box", type=float, nargs=4, default=(109.75, 20, 125, 30), metavar=("WEST", "SOUTH", "EAST", "NORTH"))
    cli.add_argument("--write", action="store_true", help="update docs/catalog-gaps.md and .csv")
    args = cli.parse_args()
    wiki = load(args.wiki)
    air = airports(args, args.box)
    book = manual(wiki)
    world = places_in_game(wiki)
    digest = hashlib.sha256(args.airports.read_bytes()).hexdigest()
    text = report(air, book, world, wiki, args.box, digest)
    print("airports", Counter((r["area"], r["kind"]) for r in air))
    print("manual", Counter(r["kind"] for r in book), "gaps", Counter(re.sub(r" \d+%", "", g) for r in book for g in r["gaps"]))
    if not args.write:
        return
    (ROOT/"docs/catalog-gaps.md").write_text(text, "utf8")
    with (ROOT/"docs/catalog-gaps.csv").open("w", encoding="utf8", newline="") as stream:
        sheet = csv.writer(stream, lineterminator="\n")
        sheet.writerow(["类别", "标识", "名称", "范围或字数", "实拍", "缺漏"])
        for r in air:
            sheet.writerow(["机场·"+r["kind"], r["code"] or r["iata"] or r["key"], r["name"], r["area"], r["photo"], "、".join(r["gaps"])])
        for r in book:
            sheet.writerow([r["kind"], r["key"], r["name"], r["length"], int(r["photo"]), "、".join(r["gaps"])])
        for key, title, hit in world["crafted"]:
            sheet.writerow(["地标", key, title, 0, 0, "" if hit else "无条目"])
        for name, hit in world["bridges"]:
            sheet.writerow(["桥梁", name, name, 0, 0, "" if hit else "无条目"])


if __name__ == "__main__":
    main()
