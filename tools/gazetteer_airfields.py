# SPDX-License-Identifier: GPL-3.0-or-later
"""One list of every airfield, with one row per runway.

python tools/gazetteer_airfields.py --survey FILE.csv --extracts DIR --bounds FILE

tools/gazetteer_check.py --runways compares the scene with the result.

FILE.csv is the strip survey: site, class, runway and both mapped ends from
OpenStreetMap (ODbL 1.0), published sizes from OurAirports (public domain).
One row per runway. Published sizes go first; without one the mapped length
stays and is marked as fitted. Findings on single scene runways are kept in
data/gazetteer/runway-notes.json.
"""
import argparse
import csv
import json
from pathlib import Path
import pickle

from gazetteer_check import CODE, ENDS, FIELDS, FOLDER, ROOT, compare, line, pavements, phase, strips

def build(args):
    from gazetteer import Regions
    regions = Regions({p.stem: pickle.loads(p.read_bytes()) for p in sorted(args.extracts.glob("*.pkl"))}, pickle.loads(args.bounds.read_bytes()))
    fields = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    book = {e["key"] for e in json.loads((ROOT/"data/airfield-guide/catalog.json").read_text("utf8"))["entries"]}
    notes = json.loads((FOLDER/"runway-notes.json").read_text("utf8"))["runways"]
    scene = {f["id"] for f in fields}
    rows, used = [], set()
    with args.survey.open(encoding="utf-8-sig", newline="") as f:
        survey = list(csv.DictReader(f))
    for r in survey:
        lat, lon = float(r["lat"]), float(r["lon"])
        note = ["代号 "+r["code"]] if r["code"] else []
        ident = r["key"]
        if r["end_lat"]:
            a, b = (float(r["end_lat"]), float(r["end_lon"])), (float(r["opposite_lat"]), float(r["opposite_lon"]))
            heading, length = line(a, b)
            size = f"公布 {r['listed_length_m']}×{r['listed_width_m'] or '—'} 米" if r["listed_length_m"] else "无公布长宽，图上长为拟合"
            name = r["runway"] or "未标"
            note.append(f"跑道 {name}，真方位 {heading:.1f}°，图上长 {length:.0f} 米，{size}，两端 {a[0]:.6f} {a[1]:.6f} 至 {b[0]:.6f} {b[1]:.6f}")
            ident += "/"+name.replace("/", "-").replace("*", "")
        elif r["runway"]:
            note.append(f"跑道 {r['runway']}"+(f"，公布 {r['listed_length_m']}×{r['listed_width_m'] or '—'} 米" if r["listed_length_m"] else "")+"，公开地图没有画出两端")
            ident += "/"+r["runway"].replace("/", "-").replace("*", "")
        else:
            note.append("没有查到跑道位置")
        if r["elev_m"]:
            note.append(f"标高 {r['elev_m']} 米")
        if r["state"]:
            note.append(r["state"])
        base, n = ident, 2
        while ident in used:
            ident, n = f"{base}-{n}", n+1
        used.add(ident)
        rows.append([ident, r["name"], r["class"], regions.locate(lon, lat), lon, lat, phase(lon, lat),
                     "built" if r["code"] in scene else "missing", "yes" if r["key"] in book else "no", r["source"], note])
    # Attach the finding on each scene runway to the mapped strip it was compared with.
    mapped = strips([{"id": row[0], "note": "；".join(row[10])} for row in rows])
    index = {row[0]: row for row in rows}
    offsets = compare(fields, mapped)
    offsets.update({k: v for k, v in compare(fields, mapped+list(pavements(notes))).items() if v and not v["row"]})
    for key, offset in offsets.items():
        if key in notes and offset:
            row = index.get(offset["row"]) or next(r for r in rows if r[10][0] == "代号 "+key.split("-")[0])
            row[10].append(f"场景 {key.split('-')[1]}：{notes[key]['note']}")
            for link in notes[key].get("source", []):
                if link not in row[9]:
                    row[9] += " "+link
    order = {"now": 0, "phase1": 1, "phase2": 2, "phase3": 3}
    rows.sort(key=lambda r: (order[r[6]], r[3], r[1], r[0]))
    with (FOLDER/"airfields.csv").open("w", encoding="utf8", newline="") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(FIELDS)
        for r in rows:
            writer.writerow([*r[:4], f"{r[4]:.6f}", f"{r[5]:.6f}", *r[6:10], "；".join(r[10])])
    print("airfields.csv", len(rows), "rows", len({r["key"] for r in survey}), "sites")


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--survey", type=Path, required=True)
    cli.add_argument("--extracts", type=Path, required=True)
    cli.add_argument("--bounds", type=Path, required=True)
    build(cli.parse_args())


if __name__ == "__main__":
    main()
