#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Physical results are computed. Places that still switch or time them may only become fewer."""
from collections import Counter
import json
from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
LIMITS = ROOT/"data/traits/state-limits.json"


def plain(text):
    """Source without comments and strings. Line breaks stay in place."""
    keep = lambda m: "\n"*m.group().count("\n")
    return re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', keep, text, flags=re.S)


def places(rule):
    found = []
    for name in rule["files"]:
        paths = sorted(ROOT.glob(name))
        if not paths:
            raise FileNotFoundError(name)
        for path in paths:
            text = plain(path.read_text("utf8"))
            for hit in re.finditer(rule["pattern"], text):
                found.append(f"{path.relative_to(ROOT).as_posix()}:{text.count(chr(10), 0, hit.start())+1}")
    return found


def shared_coefficients():
    """Numbers and curves of the flight models that nearly every airframe shares."""
    fleet = []
    for path in sorted((ROOT/"data/fdm/aircraft").glob("*/*.xml")):
        values = {}

        def walk(node, where):
            count = {}
            for child in node:
                key = child.tag+":"+child.get("name", "")
                count[key] = count.get(key, 0)+1
                walk(child, f"{where}/{key}#{count[key]}")
            if node.tag in ("value", "min", "max", "tableData"):
                values[where] = " ".join((node.text or "").split())
        walk(ET.parse(path).getroot().find("aerodynamics"), "aerodynamics")
        fleet.append(values)
    common = set.intersection(*(set(v) for v in fleet))
    # One or two exceptions do not make the rest individual.
    most = lambda k: Counter(v[k] for v in fleet).most_common(1)[0][1]
    return sorted(k for k in common if most(k) >= .9*len(fleet))


class ComputedResults(unittest.TestCase):
    def test_airframes_have_their_own_aerodynamics(self):
        most = json.loads((ROOT/"data/traits/shared-coefficients.json").read_text("utf8"))["most"]
        found = shared_coefficients()
        self.assertEqual(len(found), most, "coefficients shared by the whole fleet: "+", ".join(found))

    def test_counts_only_fall(self):
        for name, rule in json.loads(LIMITS.read_text("utf8")).items():
            with self.subTest(name):
                found = places(rule)
                self.assertLessEqual(len(found), rule["most"],
                    "a physical result is switched or timed instead of computed: "+", ".join(found))
                self.assertEqual(len(found), rule["most"], f"now {len(found)}; lower the limit in {LIMITS.name}")

    def test_comments_do_not_count(self):
        self.assertEqual(plain('a; // approach(x)\n"approach(" /* End::wreck\n */b').strip(), "a; \n \nb")


if __name__ == "__main__":
    unittest.main()
