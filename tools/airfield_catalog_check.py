# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare the stored airport index with the public OurAirports snapshot.

Usage: python tools/airfield_catalog_check.py path/to/airports.csv
The original CSV is not redistributed. No position is copied into the book.
Use the same snapshot for exact reproduction. A new edition needs review.
"""
import argparse
from collections import Counter
import csv
import hashlib
import json
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]


def verify(snapshot):
    index=json.loads((ROOT/"data/airfield-guide/catalog.json").read_text("utf8"))
    config=json.loads((ROOT/"data/strait.json").read_text("utf8"))
    bounds=config.get("chart_bounds_deg",config["bounds_deg"])
    if hashlib.sha256(snapshot.read_bytes()).hexdigest()!=index["source_sha256"]:
        raise ValueError("Different source snapshot")
    keys={row["key"]:row["source_type"] for row in index["entries"]}
    inside=Counter()
    selected={}
    with snapshot.open(encoding="utf-8-sig",newline="") as stream:
        for item in csv.DictReader(stream):
            # A strip listed as a heliport enters the book only with its scene.
            if keys.get("oa-"+item["id"])=="heliport":selected["oa-"+item["id"]]=item["type"]
            if not (bounds["west"]<=float(item["longitude_deg"])<bounds["east"] and
                    bounds["south"]<=float(item["latitude_deg"])<bounds["north"]):continue
            group=item["type"]
            inside[group]+=1
            if group=="closed" and "heli" in item["name"].lower():continue
            if group not in ("large_airport","medium_airport","small_airport","closed"):continue
            key="oa-"+item["id"]
            if key in selected:raise ValueError("Non-unique source key")
            selected[key]=group
    if keys!=selected or len(keys)!=len(index["entries"]):
        raise ValueError("Catalog entries differ from public source")
    print(len(keys),"records checked against",sum(inside.values()),"in-bounds listings",dict(inside))


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("snapshot",type=Path)
    verify(cli.parse_args().snapshot)
