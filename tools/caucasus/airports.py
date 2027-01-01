# SPDX-License-Identifier: GPL-3.0-or-later
"""Civil chart references only. Never add these strips to the flight-plan database."""
import csv
import hashlib
import json
import re

from region import DATA, chart_xy
from sources import CACHE, W, S, E, N, fetch
from airfield_strips import SERVICE, metres, value

SNAPSHOT = "e47cce32ae8be0f132f3d74359b99f08858ae134"
SOURCE = "https://raw.githubusercontent.com/davidmegginson/ourairports-data/"+SNAPSHOT+"/"
DIGEST = {"airports": "bf8933bd6a70797f04dd34ca8561f8381b061cf209ddbcabade0bac25552f565",
          "runways": "7784b0c2a70de324c79cc2d9f7a3a7f3702984c740d37f49e0ef2f38dbf2c6fb"}
NAMES = {
    "LBBG": "布尔加斯", "LBWN": "瓦尔纳", "LRCK": "康斯坦察", "LRIA": "雅西", "LRTC": "图尔恰",
    "LTAC": "安卡拉埃森博阿", "LTAL": "卡斯塔莫努", "LTAP": "阿马西亚梅尔济丰", "LTAR": "锡瓦斯",
    "LTAS": "宗古尔达克", "LTAW": "托卡特", "LTBA": "伊斯坦布尔阿塔图尔克", "LTBG": "班德尔马",
    "LTBQ": "科贾埃利", "LTBR": "布尔萨耶尼谢希尔", "LTBU": "泰基尔达乔尔卢", "LTBY": "埃斯基谢希尔",
    "LTCB": "奥尔杜吉雷松", "LTCD": "埃尔津詹", "LTCE": "埃尔祖鲁姆", "LTCF": "卡尔斯", "LTCG": "特拉布宗",
    "LTCM": "锡诺普", "LTCO": "阿勒", "LTFH": "萨姆松恰尔尚巴", "LTFJ": "伊斯坦布尔萨比哈",
    "LTFM": "伊斯坦布尔", "LTFO": "里泽阿尔特温", "LUBL": "伯尔兹", "LUKK": "基希讷乌",
    "UBBF": "菲祖利", "UBBG": "占贾", "UBBN": "纳希切万", "UDSG": "久姆里希拉克", "UDYZ": "埃里温兹瓦尔特诺茨",
    "UGKO": "库塔伊西", "UGSB": "巴统", "UGSS": "苏呼米", "UGTB": "第比利斯", "UKCM": "马里乌波尔",
    "UKDD": "第聂伯罗", "UKDE": "扎波罗热", "UKDR": "克里维里赫", "UKFF": "辛菲罗波尔",
    "UKFK": "刻赤", "UKOH": "赫尔松", "UKOO": "敖德萨", "URKA": "阿纳帕", "URKG": "格连吉克",
    "URKK": "克拉斯诺达尔", "URML": "马哈奇卡拉", "URMM": "矿水城", "URMN": "纳尔奇克",
    "URMO": "弗拉季高加索", "URMS": "马加斯", "URMT": "斯塔夫罗波尔", "URRP": "顿河畔罗斯托夫普拉托夫",
    "URSS": "索契", "URWA": "阿斯特拉罕", "URWI": "埃利斯塔"
}


def rows(name):
    path = CACHE/(name+".csv")
    path.parent.mkdir(exist_ok=True, parents=True)
    if not path.exists():
        path.write_bytes(fetch(SOURCE+path.name))
    if hashlib.sha256(path.read_bytes()).hexdigest() != DIGEST[name]:
        raise ValueError("Unexpected OurAirports snapshot: "+name)
    with path.open(encoding="utf-8-sig", newline="") as f:
        yield from csv.DictReader(f)


def build():
    airports = {}
    for row in rows("airports"):
        code = row["icao_code"]
        if not row["iata_code"] or not re.fullmatch("[A-Z]{4}", code):
            continue
        if row["type"] not in ("large_airport", "medium_airport", "small_airport"):
            continue
        if SERVICE.search(row["name"]) or "closed" in row["name"].lower():
            continue
        lon, lat = float(row["longitude_deg"]), float(row["latitude_deg"])
        if not (W <= lon <= E and S <= lat <= N):
            continue
        point = chart_xy(lon, lat)
        if point:
            airports[row["id"]] = {"id": code, "name": row["name"], "zh_CN": NAMES.get(code, row["name"]),
                                   "point": point, "runways": []}
    for row in rows("runways"):
        field = airports.get(row["airport_ref"])
        if not field or row["closed"] != "0":
            continue
        ends = [(value(row[key+"_latitude_deg"]), value(row[key+"_longitude_deg"])) for key in ("le", "he")]
        if any(None in pt for pt in ends) or not 500 <= metres(*ends) <= 6500:
            continue
        points = [chart_xy(lon, lat) for lat, lon in ends]
        if all(points) and points not in field["runways"] and points[::-1] not in field["runways"]:
            field["runways"].append(points)
    fields = sorted((a for a in airports.values() if a["runways"]), key=lambda a: a["id"])
    if len({a["id"] for a in fields}) != len(fields):
        raise ValueError("Duplicate airport code")
    (DATA/"airports.json").write_text(json.dumps(fields, ensure_ascii=False, indent=2)+"\n", "utf8", newline="\n")
    print(len(fields), "chart references,", sum(len(f["runways"]) for f in fields), "strips")


if __name__ == "__main__":
    build()
