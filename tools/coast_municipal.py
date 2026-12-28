# SPDX-License-Identifier: GPL-3.0-or-later
"""Build Ningde, Putian, Xiapu, offshore islands, and linking coastal corridors
using the exact same Fuzhou municipal pipeline:
  city.surface() -> city.District.measured() (courtyards + Delaunay roofs) ->
  roadways.build() (multi-lane roads + bridge decks/piers) ->
  municipal.add_blocks() (street-oriented urban/suburban blocks) ->
  filter_estates.refine() (settlement-2) ->
  metro_batches.bake() (bridges.batches + .cells) ->
  county_surface.py + county_masks.py (10m Sentinel-2 RGB+NIR + 4m masks) ->
  metro_water.py + night_atlas.py (expanded 24.875..27.125 hydrology & lights).
"""
import json
import math
from pathlib import Path
import numpy as np
import shapely
from shapely.geometry import box

import city
import municipal
import roadways
import filter_estates
import metro_batches
import county_masks
import county_surface
import metro_water
import night_atlas
from metro_source import STAGE

ROOT = city.ROOT
OUTPUT = city.OUTPUT

NEW_HUB_KEYS = {"ningde", "sanduao", "xiapu", "yushan", "putian", "xiuyu", "meizhou", "nanri"}


def coastal_outer_sectors(fuzhou_zone, core_hubs):
    """Add seamless Fuzhou-style 0.20 x 0.17 deg outer corridor sectors linking
    Putian/Meizhou/Nanri <-> Fuzhou <-> Ningde/Sanduao/Xiapu/Yushan without
    overlapping Fuzhou's administrative area or any core hub."""
    covered = shapely.union_all([fuzhou_zone] + [municipal.extent(item) for item in core_hubs])
    corridors = shapely.union_all([
        box(118.70, 25.00, 119.65, 25.62),  # Putian / Xiuyu / Meizhou / Nanri corridor
        box(119.35, 26.52, 120.52, 27.08),  # Ningde / Sanduao / Xiapu / Yushan corridor
    ])
    out = []
    for iy in range(14):
        for ix in range(13):
            x = 118.25 + (ix + 0.5) * 0.2
            y = 24.875 + (iy + 0.5) * 0.17
            tile = box(x - 0.1, y - 0.085, x + 0.1, y + 0.085)
            rem = corridors.intersection(tile).difference(covered)
            if rem.area < 0.0015:
                continue
            q = 1.0 - 0.00669437999014 * math.sin(math.radians(y)) ** 2
            w = city.A * math.cos(math.radians(y)) / math.sqrt(q) * 0.2
            h = city.A * (1.0 - 0.00669437999014) / (q ** 1.5) * 0.17
            prefix = "pt" if y < 26.0 else "nd"
            out.append(dict(
                key=f"{prefix}{ix:02d}{iy:02d}",
                lon=round(x, 6),
                lat=round(y, 6),
                width=int(math.ceil(w / 8.0) * 8),
                height=int(math.ceil(h / 8.0) * 8),
            ))
    return out


def build_district(region, core, override_boxes, exclude_poly=None, *, infill=True):
    city.set_region(region)
    city.OVERRIDDEN[:] = [(d["lon"], d["lat"], d["width"], d["height"]) for d in override_boxes]
    key = region["key"]
    data = municipal.read_tile(key)
    if not core and not any(data.values()):
        xx, yy = np.meshgrid(np.arange(0, city.W, 30), np.arange(0, city.H, 30))
        if (municipal.cover(xx, yy) & 31).max() < 4:
            return None
    masks = city.surface(data)
    if exclude_poly is not None:
        from rasterio.features import rasterize
        import shapely.affinity
        excl = shapely.affinity.affine_transform(
            exclude_poly,
            [city.EAST, 0.0, 0.0, -city.NORTH, -city.LON * city.EAST, city.LAT * city.NORTH],
        )
        blocked = rasterize([(excl, 1)], out_shape=(city.H, city.W), transform=city.TRANSFORM, dtype="uint8")[::-1]
        masks[4][blocked > 0] = 255
    scene = city.District()
    scene.rand = np.random.default_rng(350100 + sum((i + 1) * ord(c) for i, c in enumerate(key)))
    scene.measured(data, masks[4], masks[1])
    roadways.build(scene, data, masks[4], city.ij, city.BOUNDS, OUTPUT / (key + ".roads"))
    if infill:
        municipal.add_blocks(scene, data, masks, core)
    if not scene.boxes and not scene.stats.get("road_m") and not core:
        return None
    census = {"model": filter_estates.MODEL}
    scene.boxes = filter_estates.refine(
        np.asarray(scene.boxes, dtype="<f4").reshape(-1, 10),
        city.LON, city.LAT, city.EAST, city.NORTH, census
    )
    scene.stats["infill"] = int(np.count_nonzero(scene.boxes[:, 9] == 1))
    scene.write(census)
    print(
        f"BUILT {key:8s} core={int(core)}: {len(scene.boxes):5d} volumes "
        f"({scene.stats['buildings']} mapped, {scene.stats['infill']} infill), "
        f"{len(scene.spans)} spans, {scene.stats.get('road_m', 0)} m roads",
        flush=True,
    )
    return dict(
        region,
        boxes=len(scene.boxes),
        spans=len(scene.spans),
        buildings=int(scene.stats["buildings"]),
        infill=int(scene.stats["infill"]),
    )


def main():
    regions = json.loads((OUTPUT / "regions.json").read_text("utf8"))
    new_hubs = [r for r in regions if r["key"] in NEW_HUB_KEYS]
    fuzhou_hubs = [{"key": "fuzhou", "lon": 119.31, "lat": 26.057, "width": 32000, "height": 24000}] + [
        r for r in regions if r["key"] not in NEW_HUB_KEYS
    ]
    existing_all = json.loads((OUTPUT / "districts.json").read_text("utf8"))
    # Preserve all original Fuzhou districts (fuzhou + 12 county seats + fz* outer sectors).
    fuzhou_districts = [
        d for d in existing_all
        if d["key"] not in NEW_HUB_KEYS and not d["key"].startswith(("pt", "nd"))
    ]
    fuzhou_zone = municipal.admin_area()
    outer = coastal_outer_sectors(fuzhou_zone, fuzhou_hubs + new_hubs)
    targets = new_hubs + outer
    print(f"Partitioning public.jsonl for {len(new_hubs)} core hubs + {len(outer)} coastal sectors...", flush=True)
    municipal.partition(targets)

    built = []
    override = list(fuzhou_hubs)
    for region in new_hubs:
        rep = build_district(region, True, override, exclude_poly=fuzhou_zone)
        if rep is not None:
            built.append(rep)
            override.append(region)
    for region in outer:
        rep = build_district(region, False, override, exclude_poly=fuzhou_zone)
        if rep is not None:
            built.append(rep)
            override.append(region)

    merged = fuzhou_districts + built
    (OUTPUT / "districts.json").write_text(
        json.dumps(merged, indent=1, ensure_ascii=False) + "\n",
        encoding="utf8",
        newline="\n",
    )
    print(f"Updated districts.json: {len(fuzhou_districts)} Fuzhou + {len(built)} coast = {len(merged)} districts", flush=True)

    print("Baking .cells & distant bridges.batches...", flush=True)
    metro_batches.bake()

    print("Baking 4m county_masks (towns.grid)...", flush=True)
    county_masks.build()

    print("Baking 10m Sentinel-2 county_surface (towns.webp)...", flush=True)
    county_surface.main()

    print("Baking continuous hydrology (metro.water + metro.grid)...", flush=True)
    metro_water.bake()

    print("Baking night_atlas...", flush=True)
    night_atlas.generate()
    print("COAST FUZHOU-STANDARD SCENERY COMPLETE!", flush=True)


if __name__ == "__main__":
    main()
