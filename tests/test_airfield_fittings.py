# SPDX-License-Identifier: GPL-3.0-or-later
"""The drawn signs and lamps of a runway: where they stand, and that the contact bodies stand there too."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
DRAWN = (ROOT/"native/airfield.gd").read_text("utf8")
SOLID = (ROOT/"src/scenery.cpp").read_text("utf8")
HUBS = (ROOT/"tools/terminal_hubs.py").read_text("utf8")


def numbers(text, before, count=1, after=""):
    """The numbers that follow a piece of code found exactly once."""
    at = [m.end() for m in re.finditer(re.escape(before), text) if after in text[m.end():m.end()+160]]
    if len(at) != 1:
        raise AssertionError(f"{len(at)} places for {before}")
    found = re.findall(r"(?<![\w.])\d*\.?\d+", text[at[0]:at[0]+160])
    return [float(v) for v in found[:count]]


class Fittings(unittest.TestCase):
    def test_signs_are_solid_where_they_are_drawn(self):
        # Offset and height, then the size of the panel.
        self.assertEqual(numbers(DRAWN, "var point:=Vector3(state.width*.5+", 2), [23.545, .94])
        self.assertEqual(numbers(SOLID, "add({r.width_m*.5+", 2, "SolidKind::sign"), [23.545, .94])
        self.assertEqual(numbers(DRAWN, "blocks.block(point,Vector3(", 3), [4.09, 1.05, .189])
        self.assertEqual(numbers(SOLID, "*.25*j},", 3), [4.09, 1.05, .189])
        # Stations along the runway.
        self.assertEqual(numbers(DRAWN, "var entry:=clampf(", 4), numbers(SOLID, "std::clamp(length*", 4, "120.")[:3]+[120.])
        self.assertEqual(numbers(DRAWN, "var z:="), [21.2])
        self.assertEqual(numbers(SOLID, "add({r.width_m*.5+", 3)[2], 21.2)

    def test_glide_path_lamps(self):
        # UFC 3-535-01: the inner side 15 m from the edge, up to 3 m more, and 9 m apart within 0.3 m.
        first, apart = numbers(DRAWN, "Vector3(-sign_*(w*.5+", 2)
        wide = numbers(DRAWN, "blocks.block(at-Vector3.UP*.38,Vector3(")[0]
        self.assertGreaterEqual(first-.5*wide, 15.)
        self.assertLessEqual(first-.5*wide, 18.)
        self.assertAlmostEqual(apart, 9., delta=.3)

    def test_edge_lamps(self):
        # Annex 14, 5.3.9.4: along the edge or within 3 m of it.
        self.assertLessEqual(numbers(DRAWN, "var edge:=Vector3(side*(w*.5+")[0], 3.)

    def test_signs_stay_off_the_taxi_links(self):
        # terminal_hubs.taxiway lays five of them, and this is how far apart they start.
        first, twice = numbers(HUBS, "u=", 2, "width=abs(x)-b")
        wide = numbers(HUBS, "s.paving(centre,-u,width,")[0]
        self.assertEqual([first, twice], [120., 240.])
        self.assertEqual(numbers(DRAWN, "if training_yard else "), [120.])
        self.assertGreater(numbers(DRAWN, "var z:=")[0], .5*wide+5.)


if __name__ == "__main__":
    unittest.main()
