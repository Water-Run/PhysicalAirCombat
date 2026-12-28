# SPDX-License-Identifier: GPL-3.0-or-later
"""Build the small native index of photographs from reproducible sortie inputs."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
from collections import defaultdict

ROOT = Path(__file__).resolve().parents[1]
ALBUM = ROOT / "native/gallery"
OUTPUT = ROOT / "native/flight_album.gd"
SCENES = ROOT / "tools/photos"

# Only include scenery that has actually passed a visual review. The areas
# below refer to baked city patches, not administrative boundaries. A city
# with no local coverage gets no substitute view from a different city.
REGIONS = {
    "fuzhou": ("福州", ["fuzhou", "changle", "jinfeng", "fz0705"]),
    "xiamen": ("厦门", ["gaoqi", "xiamen", "haicang", "xiangan", "tongan"]),
    "jinmen": ("金门", ["jincheng"]),
    "taipei": ("台北", ["tw112000"]),
    "hualien": ("花莲", ["tw111300"]),
    "kaohsiung": ("高雄", ["tw030411"]),
}


def load(path):
    return json.loads(path.read_text(encoding="utf8"))


def literal(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def build():
    rows = []
    ids = set()
    areas = {a["key"]: a for a in load(ROOT / "data/city/districts.json")}
    airports = load(ROOT / "data/airfields.json")
    aircraft = set(load(ROOT / "data/fleet.json"))
    kinds = defaultdict(set)
    by_subject = defaultdict(set)
    for file in sorted(SCENES.glob("*.json")):
        for code, scene in load(file).items():
            if not re.fullmatch("[a-z0-9][a-z0-9-]{1,53}", code) or code in ids:
                raise ValueError(f"Duplicate or invalid still: {code}")
            ids.add(code)
            cfg = scene["start"]
            spec = scene["gallery"]
            category, item = spec["subject"].split(":")
            if category not in ("air", "map", "store", "field"):
                raise ValueError(f"Unknown subject: {code}")
            if category == "map" and item not in REGIONS:
                raise ValueError(f"Unverified location: {code}")
            field = airports[cfg.get("runway", 0)]
            capture = scene["capture"]
            if (capture["field"] != field["id"] or capture["width"] < 1600 or capture["quality"] not in range(4)
                    or capture["settle"] < 4 or len(capture["position"]) != 3 or len(capture["angles"]) != 3):
                raise ValueError(f"Invalid shot record: {code}")
            if sha256((ALBUM / (code + ".webp")).read_bytes()).hexdigest() != capture["image_sha256"]:
                raise ValueError(f"Update the original shot record for the replacement picture: {code}")
            if category == "field" and field["id"] != item:
                raise ValueError(f"Wrong runway: {code}")
            if category == "air" and (item not in aircraft or item not in
                                     [cfg.get(k) for k in ("aircraft", "wingman", "opponent", "testPeer", "opposingWingman")]):
                raise ValueError(f"Unregistered aircraft: {code}")
            kinds[category].add(item)
            # Count each mission once, regardless of how many angles were shot.
            if category == "air" and "requires" not in spec:
                by_subject[item].add(json.dumps(cfg, sort_keys=True))
            if len(scene["cameras"]) != 1 or len(scene["ticks"]) != 1:
                raise ValueError(f"One selected view per entry: {code}")
            focus = spec["focus"]
            if len(focus) != 2 or not all(0 <= v <= 1 for v in focus):
                raise ValueError(f"Invalid crop focus: {code}")
            row = {"id": code, "subject": spec["subject"], "caption": spec["caption"],
                   "scene": spec.get("scene", code), "weather": cfg["weather"],
                   "hour": cfg["hour"], "day": cfg["day"], "lat": field["lat"], "lon": field["lon"]}
            if "requires" in spec:
                row["requires"] = spec["requires"]
            rows.append(literal(row)[:-1] + ',"focus":Vector2(' + literal(focus)[1:-1] + ')}')
    boxes = {}
    for place in sorted(kinds["map"]):
        name, districts = REGIONS[place]
        regions = []
        for key in districts:
            block = areas[key]
            if block["buildings"] <= 0:
                raise ValueError(f"No mapped building footprints at {key}")
            regions.append([block["lat"], block["lon"], block["height"] / 2, block["width"] / 2])
        boxes[place] = [name, regions]
    content = ("# SPDX-License-Identifier: GPL-3.0-or-later\n"
               "# Generated with tools/flight_album.py from tools/photos.\n"
               "extends RefCounted\nconst REGIONS:=" + literal(boxes) +
               "\nconst PHOTOS:=[\n    " + ",\n    ".join(rows) + "\n]\n")
    return content, kinds, by_subject, ids


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Fail on stale index or incomplete album")
    args = parser.parse_args()
    content, kinds, by_subject, ids = build()
    if args.check:
        if OUTPUT.read_text(encoding="utf8") != content:
            raise SystemExit("Regenerate native/flight_album.gd")
        for model in kinds["air"]:
            if len(by_subject[model]) < 4:
                raise SystemExit(f"Fewer than four distinct scenes for {model}")
        files = {p.stem for p in ALBUM.glob("*.webp")}
        if files != ids:
            raise SystemExit(f"Missing or unused photos: {sorted(files ^ ids)}")
        for code in ids:
            if not (ALBUM / (code + ".webp.import")).is_file():
                raise SystemExit("Missing Godot import: " + code)
    else:
        OUTPUT.write_text(content, encoding="utf8", newline="\n")
    print(f"{len(ids)} stills: " + ", ".join(f"{len(items)} {key}" for key, items in sorted(kinds.items())))


if __name__ == "__main__":
    main()
