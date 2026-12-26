#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Plan the FlightGear STG lookup paths for an integer-degree region offline."""

import argparse
import json
from pathlib import Path


DEFAULT_REGION = Path(__file__).resolve().parents[1] / "data" / "strait.json"


def build_plan(region):
    """Enumerate whole 1° chunks and their SimGear buckets in south-to-north rows."""
    if not isinstance(region, dict) or region.get("crs") != "WGS84":
        raise ValueError("expected a WGS84 region")
    if not isinstance(region.get("id"), str) or not region["id"].strip():
        raise ValueError("expected a nonempty region id")
    bounds = region.get("bounds_deg")
    axes = ("west", "south", "east", "north")
    if not isinstance(bounds, dict) or any(type(bounds.get(k)) is not int for k in axes):
        raise ValueError("bounds_deg requires integer west, south, east and north")
    west, south, east, north = (bounds[k] for k in axes)
    if not (0 <= west < east <= 180 and 0 <= south < north <= 62):
        raise ValueError("supported range: 0 <= west < east <= 180, 0 <= south < north <= 62")

    directories = set()
    chunks = []
    for lat in range(south, north):
        # SGBucket::sg_bucket_span changes width at 22° N and again at 62° N.
        columns = 8 if lat < 22 else 4
        for lon in range(west, east):
            directory = f"e{lon // 10 * 10:03d}n{lat // 10 * 10:02d}"
            directories.add(directory)
            # SGBucket::gen_index reserves three bits for x even in four-column rows.
            base = ((lon + 180) << 14) | ((lat + 90) << 6)
            chunks.append({
                "base_path": f"{directory}/e{lon:03d}n{lat:02d}",
                "west_deg": lon,
                "south_deg": lat,
                "bucket_width_deg": 1 / columns,
                "bucket_ids": [base | (y << 3) | x for y in range(8) for x in range(columns)],
            })
    return {
        "id": region["id"],
        "crs": region["crs"],
        "bounds_deg": bounds,
        "directories_10deg": sorted(directories),
        "bucket_height_deg": 1 / 8,
        "bucket_count": sum(len(chunk["bucket_ids"]) for chunk in chunks),
        "chunks_1deg": chunks,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--region", type=Path, default=DEFAULT_REGION, help="region JSON (default: strait)")
    parser.add_argument("--output", type=Path, help="write the full JSON manifest")
    args = parser.parse_args()
    try:
        plan = build_plan(json.loads(args.region.read_text(encoding="utf-8")))
        if args.output:
            if args.output.resolve() == args.region.resolve():
                parser.error("output cannot overwrite the region definition")
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(json.dumps(plan, indent=2) + "\n", encoding="utf-8")
    except (ValueError, OSError) as error:
        parser.error(str(error))
    print(f"{plan['id']} | {', '.join(plan['directories_10deg'])} | "
          f"{len(plan['chunks_1deg'])} chunks | {plan['bucket_count']} buckets")


if __name__ == "__main__":
    main()
