# SPDX-License-Identifier: GPL-3.0-or-later
"""Provenance register for per-type numbers.

Two faults keep coming back in this project: one default serving many types,
and one quantity stored in several places. The tables in data/traits say where
each number comes from and which code reads it. This tool compares them with
the running data and counts the values several types share without evidence.
The counts are a ratchet: they may only go down.
"""
import argparse
from collections import defaultdict
import csv
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
HEADER = ["aircraft", "system", "item", "value", "unit", "kind", "source", "used_by", "note"]
KINDS = {"published", "photo", "fitted", "shared", "unsourced", "missing"}
EVIDENCE = {"published", "photo"}
# Names, flags and values that are meant to repeat across types. The lift with
# flaps is computed from the planform and data/high-lift.json, which are checked
# themselves, so equal wings have to give equal curves.
SKIP = {"name", "form", "role", "player", "engine", "engine_count", "engines", "navigation_only",
        "service", "sweep_delta", "speed", "flap_lift"}


def tables(root):
    rows, faults = [], []
    for path in sorted((root/"data/traits").glob("*.csv")):
        # Service years and sizes of weapons, checked by tests/armament_checks.cpp.
        if path.name.startswith("armament-"):
            continue
        with path.open(encoding="utf8", newline="") as source:
            reader = csv.reader(source)
            if next(reader, None) != HEADER:
                faults.append(f"{path.name}: header differs from {','.join(HEADER)}")
                continue
            for number, cells in enumerate(reader, 2):
                if len(cells) != len(HEADER):
                    faults.append(f"{path.name}:{number}: {len(cells)} columns, expected {len(HEADER)}")
                    continue
                rows.append(dict(zip(HEADER, cells), where=f"{path.name}:{number}"))
    return rows, faults


def number(text):
    try:
        return json.loads(text)
    except (ValueError, TypeError):
        return text


def same(a, b):
    if isinstance(a, bool) or isinstance(b, bool):
        return a is b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return abs(a-b) <= 1e-6*max(1., abs(a), abs(b))
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(map(same, a, b))
    return a == b


def field(document, path):
    for step in path.split("."):
        if isinstance(document, list):
            document = document[int(step)]
        else:
            document = document[step]
    return document


def named(identifier, text):
    """Whether the code holds this identifier, not merely as part of a longer word."""
    if not identifier:
        return False
    before = r"(?<!\w)" if re.match(r"\w", identifier) else ""
    after = r"(?!\w)" if re.search(r"\w$", identifier) else ""
    return re.search(before+re.escape(identifier)+after, text) is not None


def validate(rows, root):
    """Format, provenance, and agreement with the data the program reads."""
    faults, seen, texts, documents = [], {}, {}, {}
    for r in rows:
        where, key = r["where"], (r["aircraft"], r["system"], r["item"])
        if not all(key):
            faults.append(f"{where}: aircraft, system and item are required")
        if key in seen:
            faults.append(f"{where}: {'/'.join(key)} already given at {seen[key]}")
        seen[key] = where
        if r["kind"] not in KINDS:
            faults.append(f"{where}: unknown kind {r['kind']!r}")
        elif r["kind"] == "missing":
            if r["value"]:
                faults.append(f"{where}: a missing entry carries the value {r['value']}")
        else:
            if not r["value"]:
                faults.append(f"{where}: {r['kind']} without a value")
            if r["kind"] != "unsourced" and not r["source"]:
                faults.append(f"{where}: {r['kind']} without a source")
        for use in filter(None, re.split(r"\s*;\s*", r["used_by"])):
            name, mark, rest = use.partition("#")
            path = root/name
            if re.search(r":\d+$", name):
                faults.append(f"{where}: {use} is a line number, which drifts. Write file#identifier")
            elif not path.is_file():
                faults.append(f"{where}: {name} does not exist")
            elif mark and path.suffix == ".json" and not rest.startswith('"'):
                if name not in documents:
                    documents[name] = json.loads(path.read_text("utf8"))
                document = documents[name]
                try:
                    own = document[r["aircraft"]] if r["aircraft"] in document else document
                    live = field(own, rest)
                except (KeyError, IndexError, ValueError, TypeError):
                    faults.append(f"{where}: {use} not found for {r['aircraft']}")
                    continue
                if r["value"] and not same(number(r["value"]), live):
                    faults.append(f"{where}: table says {r['value']}, {use} holds {json.dumps(live)[:80]}")
            elif mark:
                if name not in texts:
                    texts[name] = path.read_text("utf8", errors="replace")
                if not named(rest, texts[name]):
                    faults.append(f"{where}: {name} no longer contains {rest!r}")
    return faults


def shared(rows, root):
    """Equal values on two or more types, unless each one has its own evidence."""
    groups = defaultdict(lambda: defaultdict(list))
    covered = set()
    for r in rows:
        if not r["value"]:
            continue
        for use in r["used_by"].split(";"):
            if use.strip().startswith("data/fleet.json#"):
                covered.add((r["aircraft"], use.strip().partition("#")[2]))
        groups[r["system"]+"/"+r["item"]][json.dumps(number(r["value"]))].append((r["aircraft"], r["kind"] in EVIDENCE))
    fleet = json.loads((root/"data/fleet.json").read_text("utf8"))
    for aircraft, spec in fleet.items():
        for name, value in spec.items():
            if name not in SKIP and (aircraft, name) not in covered:
                groups["fleet/"+name][json.dumps(value)].append((aircraft, False))
    found = {}
    for item, values in sorted(groups.items()):
        repeats = [(value, sorted(a for a, _ in users)) for value, users in values.items()
                   if len(users) > 1 and not all(proven for _, proven in users)]
        if repeats:
            found[item] = sorted(repeats, key=lambda pair: (-len(pair[1]), pair[0]))
    return found


def counts(found):
    return {item: sum(len(users) for _, users in repeats) for item, repeats in found.items()}


def compare(now, limits):
    return [f"{item}: {n} types share a value without evidence, limit {limits.get(item, 0)}"
            for item, n in now.items() if n > limits.get(item, 0)]


def main(argv=None):
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("action", choices=("check", "report", "tighten"))
    cli.add_argument("--root", type=Path, default=ROOT)
    options = cli.parse_args(argv)
    rows, faults = tables(options.root)
    faults += validate(rows, options.root)
    found = shared(rows, options.root)
    now = counts(found)
    store = options.root/"data/traits/limits.json"
    limits = json.loads(store.read_text("utf8")) if store.is_file() else {}
    if options.action == "report":
        for item, repeats in found.items():
            print(f"{item}: {now[item]}")
            for value, users in repeats:
                print(f"  {value[:72]}  {len(users)}: {' '.join(users)}")
        return 0
    if options.action == "tighten":
        grown = [m for m in compare(now, limits) if m.split(":")[0] in limits]
        if faults or grown:
            print("\n".join(faults+grown), file=sys.stderr)
            return 1
        store.write_text(json.dumps(now, indent=2, sort_keys=True)+"\n", "utf8")
        print(f"{len(now)} items, {sum(now.values())} shared entries")
        return 0
    faults += compare(now, limits)
    for message in faults:
        print(message, file=sys.stderr)
    kinds = defaultdict(int)
    for r in rows:
        kinds[r["kind"]] += 1
    print(f"{len(rows)} entries {dict(sorted(kinds.items()))}, {sum(now.values())} shared, {len(faults)} faults")
    return bool(faults)


if __name__ == "__main__":
    sys.exit(main())
