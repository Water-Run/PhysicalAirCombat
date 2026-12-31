#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The lists in data/gazetteer agree with the installed scenery."""
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import gazetteer_check as G


class GazetteerTests(unittest.TestCase):
    def test_lists_match_scenery(self):
        G.summary()
        self.assertEqual(G.faults(), [])

    def test_offsets_are_reported(self):
        fields = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
        rows = G.table("airfields")
        notes = json.loads((G.FOLDER/"runway-notes.json").read_text("utf8"))["runways"]
        home = fields[0]
        self.assertEqual(home["id"], "YIXU")
        # The direction used until 2026-12-31, and a strip 25 m to its right.
        for change in ({"heading": 80.}, {"lat": home["lat"]-25/110790}):
            found = G.runway_faults([{**home, **change}, *fields[1:]], rows, notes)
            self.assertEqual(len(found), 1, found)
            self.assertIn("YIXU-08 is", found[0])
        # An accepted difference has to leave the list once the runway is right.
        found = G.runway_faults(fields, rows, {**notes, "YIXU-08": {"note": "", "status": "open"}})
        self.assertEqual(found, ["YIXU-08 now agrees with the public map; clear its status in runway-notes.json"])

    def test_every_open_runway_has_a_reason(self):
        notes = json.loads((G.FOLDER/"runway-notes.json").read_text("utf8"))["runways"]
        for key, row in notes.items():
            self.assertTrue(row["note"].strip(), key)
            self.assertIn(row.get("status", "open"), ("open", "explained"))


if __name__ == "__main__":
    unittest.main()
