# SPDX-License-Identifier: GPL-3.0-or-later
"""Throats in inlet.hpp against the sections measured on the built ducts."""
import copy
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import inlet_sections as sections  # noqa: E402


class Sections(unittest.TestCase):
    def setUp(self):
        self.stored = json.loads(sections.STORE.read_text("utf8"))
        self.fits = sections.fits()

    def test_repository(self):
        self.assertEqual(set(self.stored["sections"]), set(sections.PASSAGES))
        faults, _ = sections.judge(self.stored, self.fits)
        self.assertEqual(faults, [])
        self.assertEqual(self.stored["short"], [])
        duct = self.stored["sections"]["J-8I"]
        flow, used = self.fits["J-8I"]
        self.assertGreaterEqual(min(duct["least"], duct["mouth"]), flow/sections.FULL_FLOW)
        self.assertEqual(used, duct["least"])

    def test_all_types_are_read(self):
        text = (ROOT/"include/aircombat/inlet.hpp").read_text("utf8")
        self.assertEqual(len(self.fits), text.count('    Fit{"'))

    def test_faults_are_noticed(self):
        fits = dict(self.fits)
        fits["F-20"] = (fits["F-20"][0], .25)  # chokes
        self.assertEqual(len(sections.judge(self.stored, fits)[0]), 2)
        fits["F-20"] = (self.fits["F-20"][0], .45)  # not the built one
        self.assertEqual(len(sections.judge(self.stored, fits)[0]), 1)
        other = copy.deepcopy(self.stored)
        other["sections"]["J-8I"]["least"] = .0289  # original rear branch
        self.assertEqual(len(sections.judge(other, self.fits)[0]), 1)
        other = copy.deepcopy(self.stored)
        other["short"].append("J-8I")
        other["sections"]["J-8I"].update(mouth=.31, least=.31)
        repaired = dict(self.fits)
        repaired["J-8I"] = (self.fits["J-8I"][0], .31)
        faults, _ = sections.judge(other, repaired)
        self.assertEqual(len(faults), 1)
        self.assertIn("take it off", faults[0])


if __name__ == "__main__":
    unittest.main()
