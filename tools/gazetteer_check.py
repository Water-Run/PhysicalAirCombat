# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare the lists in data/gazetteer with the scenery that is installed.

python tools/gazetteer_check.py [--missing]

Uses only the standard library, so it always runs with CTest. It fails when a
list and the scenery disagree. What the map still lacks is printed, not hidden:
--missing names every row, the default gives totals and the longest bridges.
"""
import argparse
from array import array
from collections import Counter, defaultdict
import csv
import json
import math
from pathlib import Path
import re
import struct
import sys

import shards

ROOT = Path(__file__).resolve().parents[1]
CITY = ROOT/"data/city"
FOLDER = ROOT/"data/gazetteer"
FIELDS = "id,name,kind,region,lon,lat,in_map,model,manual,source,note".split(",")
TABLES = "airfields", "bridges", "landmarks", "roads", "coast"
STAGES = "now", "phase1", "phase2", "phase3"
ENDS = re.compile(r"跑道 (\S+?)，真方位 ([\d.]+)°，图上长 (\d+) 米.*?两端 ([\d.]+) ([\d.]+) 至 ([\d.]+) ([\d.]+)")
CODE = re.compile(r"代号 (\w+)")
# Limits for a scene runway against the mapped one: degrees, and metres sideways.
TURN, SIDE = 1., 20.
CELL = 500.


def scales(lat):
    """Metres in a degree of longitude and of latitude on the WGS 84 ellipsoid."""
    q = 1.-.00669437999014*math.sin(math.radians(lat))**2
    a = 6378137.*math.radians(1.)/math.sqrt(q)
    return a*math.cos(math.radians(lat)), a*(1.-.00669437999014)/q


def phase(lon, lat):
    """Installed area first, then the three steps in docs/requirements/map-plan.md."""
    if 113.75 <= lon < 125 and 21 <= lat < 29:
        return "now"
    if 112 <= lon < 113.75 and 21 <= lat < 24:
        return "phase1"
    if 109.75 <= lon < 125 and 29 <= lat < 30:
        return "phase3"
    if 109.75 <= lon < 125 and 20 <= lat < 29:
        return "phase2"
    return ""


def table(name):
    with (FOLDER/(name+".csv")).open(encoding="utf8", newline="") as f:
        reader = csv.DictReader(f)
        if reader.fieldnames != FIELDS:
            raise ValueError(name+".csv has other columns")
        return list(reader)


def line(a, b):
    """True bearing and length between two points given as latitude, longitude."""
    east, north = scales((a[0]+b[0])*.5)
    x, y = (b[1]-a[1])*east, (b[0]-a[0])*north
    return math.degrees(math.atan2(x, y)) % 360, math.hypot(x, y)


def strips(rows):
    """Runways of the airfield list whose two ends are on the public map."""
    out = []
    for row in rows:
        found, code = ENDS.search(row["note"]), CODE.search(row["note"])
        if found:
            n = list(map(float, found.groups()[3:]))
            out.append({"id": row["id"], "code": code[1] if code else "", "name": found[1], "heading": float(found[2]),
                        "length": float(found[3]), "first": (n[0], n[1]), "last": (n[2], n[3])})
    return out


def pavements(notes):
    """Parallel pavements that a scene runway follows although the public map does not call them one."""
    for key, n in notes.items():
        if "strip" in n:
            a = n["strip"]["ends"]
            heading, length = line(a[:2], a[2:])
            yield {"id": "", "code": key.split("-")[0], "name": n["strip"]["name"], "heading": heading, "length": length, "first": tuple(a[:2]), "last": tuple(a[2:])}


def compare(fields, mapped):
    """Offsets of each scene runway from the closest mapped one of the same site."""
    sites = defaultdict(list)
    for s in mapped:
        sites[s["code"]].append(s)
    out = {}
    for f in fields:
        best = None
        for s in sites[f["id"]]:
            for first, last in ((s["first"], s["last"]), (s["last"], s["first"])):
                heading, length = line(first, last)
                turn = (f["heading"]-heading+180) % 360-180
                if abs(turn) > 8:
                    continue
                east, north = scales(first[0])
                x, y, a = (f["lon"]-first[1])*east, (f["lat"]-first[0])*north, math.radians(heading)
                # Sideways offset at the middle of the scene runway, positive to its right.
                side = x*math.cos(a)-y*math.sin(a)+f["length"]*.5*math.sin(math.radians(turn))
                along = x*math.sin(a)+y*math.cos(a)
                if best is None or abs(side) < abs(best["side"]):
                    best = {"strip": s["name"], "row": s["id"], "turn": turn, "side": side, "start": along,
                            "end": length-along-f["length"], "mapped": length, "length": f["length"]}
        out[f["id"]+"-"+f["end"]] = best
    return out


def outside(offset):
    return offset is None or abs(offset["turn"]) > TURN or abs(offset["side"]) > SIDE


def runway_faults(fields, rows, notes):
    """Runways off the public map without a finding, and findings that no longer apply."""
    out = []
    offsets = compare(fields, strips(rows)+list(pavements(notes)))
    for key, o in offsets.items():
        listed = notes.get(key, {}).get("status")
        if outside(o) and not listed:
            out.append(key+(" has no runway in airfields.csv" if o is None else f" is {o['turn']:+.2f} deg and {o['side']:+.0f} m sideways from the public map"))
        elif listed and not outside(o):
            out.append(key+" now agrees with the public map; clear its status in runway-notes.json")
    return out+[key+" in runway-notes.json is not a scene runway" for key in notes if key not in offsets]


def metres(lon, lat):
    return lon*100120., lat*110790.


def bridge_cells():
    """500 m cells holding a drawn road deck or an elevated railway."""
    cells = set()
    raw = memoryview(shards.read(CITY, "bridges.batches"))
    at = 8
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        n = struct.unpack_from("<iiI", raw, at)[2]
        v = array("f", raw[at+12:at+12+n*48].tobytes())
        cells.update((round((119.31+x/100069.349705)*100120./CELL), round((26.057-z/110788.866478)*110790./CELL)) for x, z in zip(v[0::12], v[2::12]))
        at += 12+n*48
    raw, at = memoryview(shards.read(CITY, "railways.rls")), 8
    for _ in range(struct.unpack_from("<I", raw, 4)[0]):
        px, pz, flags, n = struct.unpack_from("<iiII", raw, at)
        if flags & 7 < 2:
            v = array("f", raw[at+16:at+16+n*64].tobytes())
            east, south = 119.*100120.+(px+.5)*4000, 26.*110790.-(pz+.5)*4000
            cells.update((round((east+x)/CELL), round((south-z)/CELL)) for x, z in zip(v[3::16], v[11::16]))
        at += 16+n*64
    return cells


def faults():
    tables = {name: table(name) for name in TABLES}
    out = []
    for name, rows in tables.items():
        seen = Counter(r["id"] for r in rows)
        out += [f"{name}.csv repeats {k}" for k, n in seen.items() if n > 1]
        for r in rows:
            wrong = [k for k in ("id", "name", "kind", "region", "source") if not r[k].strip()]
            if r["in_map"] != phase(float(r["lon"]), float(r["lat"])):
                wrong.append("in_map")
            if r["model"] not in ("built", "generic", "missing") or r["in_map"] != "now" and r["model"] != "missing":
                wrong.append("model")
            if r["manual"] not in ("yes", "no"):
                wrong.append("manual")
            if not all(re.match(r"https?://\S+$", s) for s in r["source"].split()):
                wrong.append("source")
            if wrong:
                out.append(f"{name}.csv {r['id']} has a bad {', '.join(wrong)}")
    fields = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    notes = json.loads((FOLDER/"runway-notes.json").read_text("utf8"))["runways"]
    out += runway_faults(fields, tables["airfields"], notes)
    scene = {f["id"] for f in fields}
    for r in tables["airfields"]:
        code = CODE.search(r["note"])
        if (r["model"] == "built") != bool(code and code[1] in scene):
            out.append("airfields.csv "+r["id"]+" is marked "+r["model"])
    listed = {CODE.search(r["note"])[1] for r in tables["airfields"] if r["model"] == "built"}
    out += ["airfields.csv lacks "+k for k in sorted(scene-listed)]
    # Every fitted bridge and landmark of the scenery has a row that says so, and the other way round.
    built = [r for r in tables["bridges"] if r["model"] == "built"]
    marks = json.loads((CITY/"bridge-markers.json").read_text("utf8"))["sites"]
    reach = lambda a, b: math.dist(metres(float(a["lon"]), float(a["lat"])), metres(float(b["lon"]), float(b["lat"])))
    out += [f"bridges.csv has no built row near {m['key']} ({m['name']})" for m in marks if not any(reach(m, r) < 10000 for r in built)]
    out += [f"bridges.csv {r['id']} ({r['name']}) is marked built without towers or cables in the scenery"
            for r in built if not any(reach(m, r) < 10000 for m in marks)]
    sites = [s for s in json.loads((CITY/"landmarks.json").read_text("utf8"))["sites"]
             if not s["key"].startswith(("regional", "community")) and "terminal" not in s["key"]]
    shown = [r for r in tables["landmarks"] if r["model"] == "built"]
    out += [f"landmarks.csv has no built row near {s['key']} ({s['title']})" for s in sites if not any(reach(s, r) < 1500 for r in shown)]
    cells = bridge_cells()
    for r in tables["bridges"]:
        if r["model"] == "generic":
            x, y = (round(v/CELL) for v in metres(float(r["lon"]), float(r["lat"])))
            # The listed point is the middle of a box around the crossing. A bend leaves it to one side.
            size = re.search(r"约 (\d+) 米", r["note"])
            n = 2+int(float(size[1])*.25/CELL) if size else 2
            if not any((x+i, y+j) in cells for i in range(-n, n+1) for j in range(-n, n+1)):
                out.append(f"bridges.csv {r['id']} ({r['name']}) is marked generic without a deck in the scenery")
    return out


def summary(everything=False):
    for name in TABLES:
        rows = table(name)
        now = Counter(r["model"] for r in rows if r["in_map"] == "now")
        later = Counter(r["in_map"] for r in rows if r["in_map"] != "now")
        print(f"{name}: installed area built {now['built']}, generic {now['generic']}, missing {now['missing']}; "
              +", ".join(f"{k} {later[k]}" for k in STAGES[1:]))
        gaps = [r for r in rows if r["in_map"] == "now" and r["model"] == "missing"]
        if name == "bridges" and not everything:
            size = lambda r: -int(m[1]) if (m := re.search(r"约 (\d+) 米", r["note"])) else 0
            gaps = sorted(gaps, key=size)[:12]
        elif name != "airfields" and not everything:
            gaps = []
        for r in gaps:
            print("  missing", r["id"], r["name"], r["kind"], r["region"], r["lon"], r["lat"])


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("--missing", action="store_true", help="name every missing row of the installed area")
    cli.add_argument("--runways", action="store_true", help="offsets of every scene runway")
    args = cli.parse_args()
    if args.runways:
        notes = json.loads((FOLDER/"runway-notes.json").read_text("utf8"))["runways"]
        for key, o in compare(json.loads((ROOT/"data/airfields.json").read_text("utf8")), strips(table("airfields"))+list(pavements(notes))).items():
            print(key, "no mapped runway" if o is None else f"{o['side']:+.0f} m  {o['turn']:+.2f} deg  ends {o['start']:+.0f} {o['end']:+.0f} m{'  <<' if outside(o) else ''}")
        return
    summary(args.missing)
    found = faults()
    print("\n".join(found) or "The lists match the scenery.")
    sys.exit(bool(found))


if __name__ == "__main__":
    main()
