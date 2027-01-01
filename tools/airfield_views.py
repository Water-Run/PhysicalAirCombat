# SPDX-License-Identifier: GPL-3.0-or-later
"""Cameras for looking at runways: straight down, from the side and on final.

Usage: python tools/airfield_views.py views.json RCPO-05 RCQS-04
       PAC_SCENERY_DATA=DATA PAC_CAPTURE_BATCH=NAME godot --path native \\
           -s res://tests/scenery_review.gd -- 2 region /absolute/path/views.json
With another data folder in PAC_SCENERY_DATA the same file gives the picture
before a change. Add --fields to take the runways from the newer list.
"""
import argparse
import json
from math import cos, radians, sin
from pathlib import Path

from civic_geometry import ROOT, scales


def cameras(field, side):
    east, north = scales(field["lat"])
    angle, length = radians(field["heading"]), field["length"]

    def at(along, right, up):
        return [round(field["lat"]+(along*cos(angle)-right*sin(angle))/north, 7),
                round(field["lon"]+(along*sin(angle)+right*cos(angle))/east, 7), up]

    height, name = field["alt"], field["id"]+"-"+field["end"]
    return [
        {"file": name+"-top", "point": at(length/2, 0, height+max(1500, length*1.05)), "pitch": -89.9, "heading": field["heading"]-90, "fov": 52.},
        {"file": name+"-side", "point": at(length*.18, -side*length*.22, height+length*.13), "target": at(length*.55, side*60, height), "fov": 52.},
        {"file": name+"-final", "point": at(-900, 0, height+60), "target": at(500, 0, height), "fov": 38.}]


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("output", type=Path)
    cli.add_argument("runways", nargs="+")
    cli.add_argument("--fields", type=Path, default=ROOT/"data/airfields.json")
    args = cli.parse_args()
    plans = json.loads((ROOT/"tools/airfield_plans.json").read_text("utf8"))["strips"]
    fields = json.loads(args.fields.read_text("utf8"))
    keys = [f["id"]+"-"+f["end"] for f in fields]
    views = []
    for key in args.runways:
        shared = {"runway": keys.index(key), "hour": 14.3, "day": 20817, "weather": 0, "seed": 7319, "archive": True, "warmup": 200}
        views += [shared | view for view in cameras(fields[keys.index(key)], plans.get(key, {}).get("side", 1))]
    args.output.write_text(json.dumps(views, indent=1)+"\n", "utf8")


if __name__ == "__main__":
    main()
