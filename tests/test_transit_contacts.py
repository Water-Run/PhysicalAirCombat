# SPDX-License-Identifier: GPL-3.0-or-later
"""Contacts seen only in flight are sorted by what causes them."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import transit_contacts  # noqa: E402


def row(joint, part, node, other, total=4, kind="forward", poses=9):
    return {"kind": kind, "poses": poses, "joint": joint, "part": part, "node": node, "other": other, "total": total, "exposed": 0,
            "points": {"x": [[0., 0., 0.], [1., 1., 1.]]}}


class TransitContacts(unittest.TestCase):
    stand = [row("gear", 14, 9, "2/1 hull")]
    straight = [row("gear", 14, 9, "2/1 hull"), row("inlet cowl", 7, 5, "2/1 hull"),
                row("engine suspension", 16, 4, "3/5 skin", 4, "forward", 1)]
    flight = straight+[row("station", 26, 6, "3/5 skin"), row("station", 26, 6, "4/2 hull"),
                       row("aileron", 5, 7, "8/5 "), row("rudder", 9, 7, "2/1 hull"),
                       row("leading edge", 5, 3, "6/26 ", 2, "mutual"),
                       row("inlet cowl", 7, 5, "2/1 hull", 3)]

    def write(self, folder, flight):
        for state, rows in zip(transit_contacts.STATES, (self.stand, flight, self.straight)):
            (folder/f"A-{state}-crossings2.json").write_text(json.dumps(rows), "utf8")

    def test_kinds(self):
        found = transit_contacts.classify(*map(transit_contacts.pairs, (self.stand, self.flight, self.straight)))
        self.assertEqual([(kind, key[0], total) for kind, key, total, _, _ in found],
                         [("solid", "inlet cowl", 7), ("bending", "leading edge", 2), ("bending", "station", 4),
                          ("seat", "engine suspension", 4), ("skin", "station", 4), ("surface", "aileron", 4), ("surface", "rudder", 4)])

    def test_contact_only_with_a_straight_wing_counts(self):
        found = transit_contacts.classify({}, {}, transit_contacts.pairs(self.straight[1:]))
        self.assertEqual(found[0][0], "solid")

    def test_list_only_shrinks(self):
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            known = folder/"known.json"
            run = lambda action: transit_contacts.main([action, "A", "--motion", name, "--known", str(known)])
            self.write(folder, self.flight)
            self.assertEqual(run("check"), 1)
            self.assertEqual(run("tighten"), 0)
            self.assertEqual(json.loads(known.read_text("utf8")),
                             {"A": {"inlet cowl p7 / 1 hull": 7, "leading edge p5 / 26": 2, "station p26 / 2 hull": 4}})
            self.assertEqual(run("check"), 0)
            self.write(folder, self.flight+[row("inlet cowl", 7, 5, "2/1 hull")])
            self.assertEqual(run("tighten"), 1)
            self.write(folder, self.straight)
            self.assertEqual(run("tighten"), 0)
            self.assertEqual(json.loads(known.read_text("utf8")), {"A": {"inlet cowl p7 / 1 hull": 4}})

    def test_absent_result_is_a_fault(self):
        with tempfile.TemporaryDirectory() as name:
            self.assertEqual(transit_contacts.main(["check", "A", "--motion", name]), 1)


if __name__ == "__main__":
    unittest.main()
