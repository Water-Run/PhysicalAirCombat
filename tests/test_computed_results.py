#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Physical results are computed. Places that still switch or time them may only become fewer."""
import json
from pathlib import Path
import re
import unittest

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


class ComputedResults(unittest.TestCase):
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
