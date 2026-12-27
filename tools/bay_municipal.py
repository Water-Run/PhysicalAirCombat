# SPDX-License-Identifier: GPL-3.0-or-later
"""Stage the southern Fujian scenery without touching a working installation.

Input files are licensed separately (see data/city and data/surface notices).
Run from the project root. The outputs in local/bake/bay-ready are candidates
for review. Publish only files listed in manifest.json, with towns.webp under
data/surface and the district products under data/city.
"""
import argparse
import json
import math
from pathlib import Path
import shutil
import shapely
from shapely.geometry import box
import city
import coast_municipal
import county_masks
import county_surface
import metro_batches
import metro_source
import metro_water
import municipal
import night_atlas
import railways

HOME = city.OUTPUT
STAGE = city.ROOT / "local/bake/bay-stage"
OUT = city.ROOT / "local/bake/bay-ready"
SOURCES = (
    ("bay", city.SOURCE, (117.79, 24.20, 118.98, 25.14)),
    ("kinmen", city.SOURCE.with_name("taiwan-261225.osm.pbf"), (118.18, 24.34, 118.51, 24.56)),
)
HUBS = json.loads(Path(__file__).with_name("bay_districts.json").read_text("utf8"))
KEYS = {r["key"] for r in HUBS}
# The new coast lattice intersects the southern edge of these old sectors.
# Keep their geographic ownership and update obstacle heights on both sides.
JOIN = {"pt0200", "pt0300"}


def original(name):
    records = json.loads((HOME / name).read_text("utf8"))
    return [r for r in records if r["key"] not in KEYS and not r["key"].startswith("xmq")]


def prepare(refresh):
    STAGE.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    seen = set()
    with (STAGE / "public.jsonl").open("wb") as stream:
        for name, source, bounds in SOURCES:
            folder = STAGE.parent / name
            if refresh:
                metro_source.extract(source, folder=folder, bounds=bounds, fuzhou=False)
            count = 0
            with (folder / "public.jsonl").open("rb") as f:
                for line in f:
                    if line in seen:
                        continue
                    seen.add(line)
                    stream.write(line)
                    count += 1
            if not count:
                raise ValueError(f"Missing civil geometry in {folder}")
            print(name, count, "unique records", flush=True)


def sectors(covered):
    # Keep the western bay, straits and connection to Putian continuous,
    # omitting open water and cells already taken by the town atlases.
    coast = shapely.union_all([
        box(117.842, 24.33, 118.491, 24.82),
        box(118.20, 24.59, 118.90, 25.04),
    ])
    for j in range(5):
        for i in range(6):
            x, y = 117.91 + i * .18, 24.373 + j * .156
            tile = box(x-.09, y-.078, x+.09, y+.078)
            if tile.intersection(coast).difference(covered).area < .002:
                continue
            q = 1.-.00669437999014*math.sin(math.radians(y))**2
            w = city.A*math.cos(math.radians(y))/math.sqrt(q)*.18
            h = city.A*(1.-.00669437999014)/q**1.5*.156
            yield dict(key=f"xmq{i:02}{j:02}", lon=round(x, 6), lat=round(y, 6),
                       width=math.ceil(w/8)*8, height=math.ceil(h/8)*8)


def districts():
    city.OUTPUT = coast_municipal.OUTPUT = OUT
    municipal.STAGE = STAGE
    old = original("districts.json")
    bounds = [municipal.extent(r) for r in old]
    hubs = [municipal.extent(r) for r in HUBS]
    outer = list(sectors(shapely.union_all(bounds + hubs)))
    targets = HUBS + outer
    municipal.partition(targets)
    built = []
    for region in targets:
        key = region["key"]
        area = municipal.extent(region)
        override = [r for r in old + built if municipal.extent(r).intersects(area)]
        report = coast_municipal.build_district(region, key in KEYS, override)
        if report:
            path = OUT / (key + ".json")
            desc = json.loads(path.read_text("utf8"))
            desc["extract"] = [source.name for _, source, _ in SOURCES]
            path.write_text(json.dumps(desc, indent=2)+"\n", encoding="utf8", newline="\n")
            built.append(report)
    assert KEYS <= {r["key"] for r in built}
    (OUT / "districts.json").write_text(json.dumps(old + built, ensure_ascii=False, indent=1)+"\n",
                                         encoding="utf8", newline="\n")
    # Preserve record order, including the atlas indices of earlier builds.
    rows = original("regions.json") + HUBS
    assert len(rows) <= 64
    data = ",\n".join("  "+json.dumps(r, ensure_ascii=False, separators=(",",":")) for r in rows)
    (OUT / "regions.json").write_text("[\n"+data+"\n]\n", encoding="utf8", newline="\n")


def indexes():
    old = original("districts.json")
    city.OUTPUT = coast_municipal.OUTPUT = OUT
    municipal.STAGE = STAGE
    municipal.partition([r for r in old if r["key"] in JOIN], metro_source.STAGE/"public.jsonl")
    path = OUT/"districts.json"
    records = json.loads(path.read_text("utf8"))
    for index, region in enumerate(old):
        if region["key"] not in JOIN:
            continue
        area = municipal.extent(region)
        override = [r for r in old[:index] if municipal.extent(r).intersects(area)]
        records[index] = coast_municipal.build_district(region, False, override)
        assert records[index] and records[index]["key"] == region["key"]
    path.write_text(json.dumps(records, ensure_ascii=False, indent=1)+"\n", encoding="utf8", newline="\n")
    # Never hard-link inputs. The batch compiler sorts .blocks in place.
    for item in old:
        if item["key"] in JOIN:
            continue
        for suffix in (".blocks", ".spans", ".roads", ".sfc"):
            src = HOME / (item["key"]+suffix)
            if src.is_file():
                shutil.copyfile(src, OUT / src.name)
    metro_batches.ROOT = OUT
    metro_batches.bake()
    railways.generate(railways.SOURCE, OUT / "railways.rls", city=OUT)
    county_masks.REGION = OUT
    county_masks.build()
    night_atlas.generate(OUT)
    metro_water.OUTPUT = OUT
    metro_water.bake([STAGE / "public.jsonl"])


def surface():
    county_surface.REGIONS = original("regions.json") + HUBS
    county_surface.OUT = OUT
    county_surface.main()


def manifest():
    files = set()
    for r in json.loads((OUT/"districts.json").read_text("utf8")):
        if r["key"] not in (KEYS | JOIN) and not r["key"].startswith("xmq"):
            continue
        for suffix in (".blocks", ".cells", ".walls", ".roads", ".sfc", ".json", ".spans"):
            name = r["key"] + suffix
            files.add(name)
    files.update(("towns.webp", "regions.json", "districts.json", "bridges.batches", "night.atlas",
                  "railways.rls", "railway-map.rlm", "rail-clearance.json", "towns.grid",
                  "metro.water", "metro.grid"))
    for name in files:
        assert (OUT/name).is_file(), name
    (OUT/"manifest.json").write_text(json.dumps(sorted(files), indent=1)+"\n", encoding="utf8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--refresh", action="store_true", help="extract both local Geofabrik PBFs")
    parser.add_argument("--only", choices=("districts", "indexes", "surface", "manifest"))
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    if args.only in (None, "districts"):
        prepare(args.refresh)
        districts()
    if args.only in (None, "indexes"):
        indexes()
    if args.only in (None, "surface"):
        surface()
    if args.only in (None, "manifest"):
        manifest()
