# SPDX-License-Identifier: GPL-3.0-or-later
"""Carry the static strut travel into the landing gear data.

    build/strut_travel print | python tools/strut_travel.py

The native program derives the travel per leg (include/aircombat/gear.hpp).
The parked height stays. Every wheel hangs lower at full extension by the
added travel and is drawn up by the same amount before it stows.
Then run tools/aircraft.py, tools/fleet.py, tools/gear.py and tools/aircraft.py.
"""
import json
import re
import sys
from pathlib import Path

DATA = Path(__file__).resolve().parents[1] / "data"
TABLE = DATA / "strut-travel.json"
# contact_m held the height of the parked aircraft (data/traits/gear.csv, parked_height).
PARKED = ("F-20", "B-52H", "H-6N", "Tu-154")


def shift(text, leg, field, index, value):
    """Change one number of one leg and keep the layout of the file."""
    start = [m.start() for m in re.finditer(r'"wheel":', text)][leg]
    pattern = (rf'"{field}":\s*\[\s*' + r'[^,\]]+,\s*' * index if index is not None else rf'"{field}":\s*')
    match = re.compile(pattern).search(text, start)
    end = re.compile(r"-?[0-9.]+(e-?\d+)?").match(text, match.end()).end()
    return text[:match.end()] + repr(round(value, 6)) + text[end:]


def convert(derived):
    fleet = json.loads((DATA / "fleet.json").read_text("utf-8"))
    table = json.loads(TABLE.read_text("utf-8")) if TABLE.exists() else {}
    result, files = {}, {}
    for name, legs in derived.items():
        a = fleet[name]
        old = a.get("reference_compression_m", .112)
        height = a["contact_m"][0]
        if name in table:
            parked, box = table[name]["parked_m"], table[name]["box_m"]
        else:
            parked, box = round(height if name in PARKED else height - old, 6), height
        main = legs[1]
        result[name] = dict(parked_m=parked, static_m=main, box_m=box, source="fitted")
        path = DATA / "gear" / (name + ".json")
        if not path.exists():
            continue
        text = path.read_text("utf-8")
        gear = json.loads(text)
        drop = parked + main - height
        rise = parked - (height - old)
        for i, leg in enumerate(gear["legs"]):
            before = leg.get("clearance_m", 0.)
            fit = leg.get("support", {})
            if fit.get("clearance_m") and str(fit.get("mount")).startswith("wing"):
                # An outrigger keeps its height over the ground.
                down, raised = rise, 0.
                text = shift(text, i, "clearance_m", None, fit["clearance_m"] + drop - rise)
            else:
                own = "oleo" in leg or a.get("strut_stroke_m")
                raised = round(main - legs[i], 4) if own else 0.
                down = drop - raised + before
            text = shift(text, i, "axle", 1, leg["axle"][1] - down)
            r = leg["retract"]
            drawn = r["shorten_m"] - r.get("extend_m", 0.) + down
            text = shift(text, i, "shorten_m", None, max(0., drawn))
            if "extend_m" in r:
                text = shift(text, i, "extend_m", None, max(0., -drawn))
            if "clearance_m" in leg:
                text = shift(text, i, "clearance_m", None, raised)
            elif raised:
                start = [m.start() for m in re.finditer(r'"wheel":', text)][i]
                start = text.index('"retract":', start)
                text = text[:start] + f'"clearance_m": {raised!r},\n      ' + text[start:]
        if "reference_compression_m" in gear:
            text = re.sub(r'("reference_compression_m":\s*)[0-9.]+', lambda m: m[1] + repr(main), text)
        else:
            text = re.sub(r'("id":\s*"[^"]+",)', lambda m: m[1] + f'\n  "reference_compression_m": {main!r},', text, count=1)
        json.loads(text)
        files[path] = text
    for path, text in files.items():
        path.write_text(text, "utf-8")
    TABLE.write_text("{\n" + ",\n".join(f'  "{k}": {json.dumps(v)}' for k, v in result.items()) + "\n}\n", "utf-8")


if __name__ == "__main__":
    convert(json.load(sys.stdin))
