# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate the offline handbook index from the same rows as armament_checks."""
import csv
import json
import re


def generate(root):
    def rows(name):
        with (root / "data/traits" / (name + ".csv")).open(encoding="utf8", newline="") as file:
            return list(csv.DictReader(file))

    # The installed component list includes AI aircraft. Never grant access
    # to a seat, store or station merely by recording a historical fit.
    installed = {p.stem for p in (root / "native/components/known/aircraft").glob("*.json")}
    eras = {row["aircraft"]: row for row in rows("armament-era")}
    articles = {row["weapon"]: row["store"] for row in rows("armament-types")}
    header = (root / "include/aircombat/flight.hpp").read_text("utf8")
    tokens = re.search(r"enum class Weapon\s*\{([^}]+)\}", header).group(1).split(",")
    codes = {name.strip(): i for i, name in enumerate(tokens)}
    if len(codes) != len(tokens) or list(codes)[:2] != ["none", "gun"] or tokens[-1].strip() != "count":
        raise ValueError("review store IDs")
    service = {}
    for row in rows("armament-service"):
        key = row["aircraft"]
        if key not in installed:
            continue
        era = eras.get(key)
        if not era or not era["operator"] or not era["fit_year"].isdigit():
            raise ValueError("missing reference operator or year for " + key)
        page = service.setdefault(key, {"year": era["fit_year"], "operator": era["operator"], "rows": []})
        model = articles[row["weapon"]]
        code = codes[model] if model and not model.startswith("~") else 0
        entry = {k: row[k] for k in ("weapon", "operator", "from", "to", "basis", "confidence", "source", "note")}
        if not entry["source"].startswith("https://"):
            raise ValueError("missing source for " + key)
        # Dates documented as a production milestone do not establish
        # when the operator released that item to a unit.
        if "量产年份" in row["note"]:
            entry["production"] = True
        if "使用方机型上限" in row["note"]:
            entry["upperBound"] = True
        entry["code"] = code
        page["rows"].append(entry)
    for key in sorted(service):
        page = service[key]
        page["rows"].sort(key=lambda r: (bool(page["operator"] and page["operator"] != r["operator"]),
                                          r["from"], r["weapon"]))
    # One record per line keeps the diff local to the row under review.
    lines = ["{"]
    for name in sorted(service):
        entry = service[name]
        prefix = json.dumps({k: entry[k] for k in ("year", "operator")}, ensure_ascii=False)
        lines.append(f'  "{name}": ' + prefix[:-1] + ', "rows": [')
        for row in entry["rows"]:
            lines.append("    " + json.dumps(row, ensure_ascii=False) + ",")
        lines[-1] = lines[-1][:-1]
        lines.append("  ]},")
    lines[-1] = lines[-1][:-1]
    return "\n".join([*lines, "}", ""])
