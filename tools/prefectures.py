# SPDX-License-Identifier: GPL-3.0-or-later
"""Prefecture outlines for the whole planned map, and the lookup that uses them.

python tools/prefectures.py --extracts DIR --extra DIR

DIR holds the pickles of tools/gazetteer_extract.py. The extracts are cut at
sea, so eleven coastal outlines are open there. --extra holds one GeoJSON
search result for each of them. The outlines are simplified to about 300 m:
they sort scenery into regions and are no legal boundary.
© OpenStreetMap contributors, ODbL 1.0.
"""
import argparse
from functools import lru_cache
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FILE = ROOT/"data/gazetteer/prefectures.json"
WEST, SOUTH, EAST, NORTH = 109.75, 20., 125., 30.
SOURCES = {"fujian": "福建", "guangdong": "广东", "guangxi": "广西", "hainan": "海南", "hunan": "湖南", "hubei": "湖北",
           "jiangxi": "江西", "zhejiang": "浙江", "anhui": "安徽", "hong-kong": "香港", "taiwan": "台湾", "kyushu": "冲绳"}
LEVELS = {"taiwan": 4, "hong-kong": 4, "kyushu": 7}
EXTRA = {"福州市": "福建", "莆田市": "福建", "泉州市": "福建", "厦门市": "福建", "漳州市": "福建", "宁德市": "福建",
         "高雄市": "台湾", "上饶市": "江西", "九江市": "江西", "舟山市": "浙江", "澳门": "澳门"}


@lru_cache(maxsize=1)
def outlines():
    """Name, province, area and rings, smallest first: an enclave wins over what surrounds it."""
    out = []
    for row in json.loads(FILE.read_text("utf8"))["regions"]:
        rings = [(min(x), min(y), max(x), max(y), list(zip(x, y))) for x, y in ((r[0::2], r[1::2]) for r in row["rings"])]
        out.append((row["area"], row["province"], row["name"], rings))
    return sorted(out, key=lambda r: r[0])


def inside(ring, lon, lat):
    west, south, east, north, p = ring
    if not (west <= lon <= east and south <= lat <= north):
        return False
    odd, (a, b) = False, p[-1]
    for c, d in p:
        if (b > lat) != (d > lat) and lon < a+(c-a)*(lat-b)/(d-b):
            odd = not odd
        a, b = c, d
    return odd


def locate(lon, lat):
    """Province and prefecture of a point. Open sea belongs to nobody."""
    for _, province, name, rings in outlines():
        # Holes are kept as further rings, so an even number of hits is outside.
        if sum(inside(r, lon, lat) for r in rings) % 2:
            return province, name
    return "", ""


def build(extracts, extra):
    import pickle
    import shapely as sp
    frame = sp.box(WEST-.2, SOUTH-.2, EAST, NORTH+.2)
    found = {}
    for source, province in SOURCES.items():
        for level, name, zh, _, _, shape in pickle.loads((extracts/(source+".pkl")).read_bytes())["bounds"]:
            name = (zh or name).split(" /")[0].strip()
            shape = sp.from_wkb(shape)
            # Taiwan numbers its counties like its islets, and only a county is this large or a named city.
            if level != LEVELS.get(source, 5) or not name or source == "taiwan" and name[-1] not in "縣市":
                continue
            if name not in EXTRA and (source != "guangdong" or name.endswith("市")):
                key = province, name
                if key not in found or shape.area > found[key].area:
                    found[key] = shape
    for path in sorted(extra.glob("*.json")):
        for row in json.loads(path.read_text("utf8")):
            name = "澳门" if row["osm_id"] == 1867188 else row["name"]
            found[EXTRA[name], name] = sp.make_valid(sp.from_geojson(json.dumps(row["geojson"])))
    rows = []
    for (province, name), shape in sorted(found.items()):
        shape = sp.make_valid(shape).intersection(frame)
        shape = sp.make_valid(shape.simplify(.0008 if shape.area < .02 else .003))
        rings = []
        for part in sp.get_parts(shape):
            if part.geom_type == "Polygon" and part.area > 2.e-5:
                rings += [[round(v, 4) for p in ring.coords[:-1] for v in p] for ring in (part.exterior, *part.interiors)]
        if rings:
            rows.append({"province": province, "name": name, "area": round(shape.area, 4), "rings": rings})
    FILE.write_text('{"credit": "© OpenStreetMap contributors · ODbL 1.0",\n"regions": [\n'
                    +",\n".join(json.dumps(r, ensure_ascii=False, separators=(",", ":")) for r in rows)+"\n]}\n", "utf8", newline="\n")
    print(len(rows), "prefectures", FILE.stat().st_size, "bytes")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--extracts", type=Path, required=True)
    cli.add_argument("--extra", type=Path, required=True)
    build(**vars(cli.parse_args()))
