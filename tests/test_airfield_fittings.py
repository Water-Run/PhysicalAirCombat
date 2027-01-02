# SPDX-License-Identifier: GPL-3.0-or-later
"""The drawn signs and lamps of a runway: where they stand, and that the contact bodies stand there too."""
from pathlib import Path
import json
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
DRAWN = (ROOT/"native/airfield.gd").read_text("utf8")
SOLID = (ROOT/"src/scenery.cpp").read_text("utf8")
PLACED = (ROOT/"include/aircombat/scenery.hpp").read_text("utf8")
BREAKS = (ROOT/"src/frangible.cpp").read_text("utf8")
PLACES = (ROOT/"tools/runway_signs.py").read_text("utf8")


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
        self.assertEqual(numbers(DRAWN, "var foot:=Vector3(float(row.side)*(state.width*.5+"), [23.545])
        self.assertEqual(numbers(PLACED, "double sign_offset_m="), [23.545])
        self.assertEqual(numbers(SOLID, "add({row->side*(r.width_m*.5+sign_offset_m),"), [.94])
        self.assertIn("signs->side*(.5*r.width_m+sign_offset_m)", BREAKS)
        self.assertAlmostEqual(numbers(PLACES, "INNER = ")[0]+.5*numbers(PLACES, "WIDE = ")[0], 23.545, places=3)
        # The drawing takes its boxes from the supports that break.
        self.assertIn("var boxes:Array=shape(SIGN)[0]", DRAWN)
        self.assertEqual(numbers(BREAKS, "constexpr double width=", 4), [4.09, 1.05, .189, .94])
        self.assertEqual(numbers(SOLID, ".94,-at},", 3), [4.09, 1.05, .189])
        # Side and stations of every runway: one table for the drawing, one for the contact bodies.
        drawn = json.loads((ROOT/"data/airfield-guide/signs.json").read_text("utf8"))
        solid = {}
        for line in (ROOT/"src/signs.inc").read_text("utf8").splitlines()[2:]:
            airport, end, side, *at = line.strip(" {},").replace("{", "").replace('"', "").split(", ")
            solid[airport+"-"+end] = {"side": int(side), "at": [float(v) for v in at]}
        self.assertEqual(drawn, solid)
        fields = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
        self.assertEqual(list(drawn), [f["id"]+"-"+f["end"] for f in fields])

    def test_yard_masts_and_barrier_are_solid_where_they_are_drawn(self):
        # The place across the strip, then the spacing along it.
        across = numbers(DRAWN, "var position_:Vector3=Vector3(")[0]
        self.assertEqual(numbers(SOLID, "add({212.,8.5,z}", 1, "SolidKind::light"), [.22])
        self.assertEqual(across, 212.)
        self.assertEqual(numbers(DRAWN, "position_:Vector3=Vector3(212.,0.,-(l*", 3), numbers(SOLID, "const auto z=-(length*", 3))
        # Table 3-1, column 11, code F: 51 m from the lane that it lights.
        self.assertGreaterEqual(across-133., 51.)
        barrier = numbers(DRAWN, "blocks.block(Vector3(-", 1, "43.-n*1.81")[0]
        self.assertEqual(numbers(SOLID, "add({-", 1, "SolidKind::sign"), [barrier])
        self.assertGreater(barrier, 140.)

    def test_wind_cones(self):
        # Annex 14, 5.1.1.3 and 5.1.1.4. The solver, the drawing and the search for a place agree.
        drawn = (ROOT/"native/wind_cones.gd").read_text("utf8")
        solver = (ROOT/"include/aircombat/wind_cone.hpp").read_text("utf8")
        places = (ROOT/"tools/wind_cones.py").read_text("utf8")
        self.assertEqual(numbers(drawn, "const LENGTH:="), numbers(solver, "double length="))
        self.assertEqual(numbers(drawn, "const MOUTH:="), numbers(solver, "mouth="))
        self.assertEqual(numbers(drawn, "const TAIL:="), numbers(solver, "tail=", 1, ";"))
        self.assertEqual(numbers(drawn, "const LINKS:="), numbers(solver, "int links="))
        self.assertEqual(numbers(drawn, "const POLE:="), numbers(places, "POLE = "))
        # Foot, bend and swivel of the pole that breaks, and the same three in the drawing.
        outer, foot, bend, swivel, reach = numbers(BREAKS, "constexpr double outer=", 5)
        self.assertEqual(numbers(drawn, "0:_beam(tool,Vector3.UP*", 3), [foot, bend, outer])
        self.assertEqual(numbers(drawn, "const POLE:="), [swivel])
        self.assertEqual(numbers(drawn, "return Vector3(cos(turn)*"), [reach])
        self.assertEqual(numbers(drawn, "var outer:="), numbers(places, "RING = "))
        self.assertEqual(numbers(drawn, "var inner:=outer-"), [1.2])

    def test_glide_path_lamps(self):
        # UFC 3-535-01: the inner side 15 m from the edge, up to 3 m more, and 9 m apart within 0.3 m.
        first, apart = numbers(DRAWN, "Vector3(-sign_*(w*.5+", 2)
        wide = numbers(BREAKS, "constexpr double wide=", 1, "sheet=.002")[0]
        self.assertEqual(numbers(BREAKS, "slope_offset_m=", 2), [first, apart])
        self.assertEqual(numbers(DRAWN, "z-sign_*minf(", 2), numbers(BREAKS, "const double out=std::min(", 1)+numbers(BREAKS, "r.length_m*", 1, "across=.5"))
        self.assertGreaterEqual(first-.5*wide, 15.)
        self.assertLessEqual(first-.5*wide, 18.)
        self.assertAlmostEqual(apart, 9., delta=.3)

    def test_edge_lamps(self):
        # Annex 14, 5.3.9.4: along the edge or within 3 m of it.
        beside = numbers(DRAWN, "var edge:=Vector3(side*(w*.5+")
        self.assertLessEqual(beside[0], 3.)
        self.assertEqual(numbers(BREAKS, "edge_offset_m="), beside)
        self.assertEqual(numbers(BREAKS, "edge_pitch_m="), numbers(DRAWN, "var count:=int(l/"))

    def test_signs_stay_out_of_the_glide_path_lamps(self):
        # The lamps stand to the left of each approach. Below 30 m the lowest beam still meets a sign.
        fields = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
        rows = json.loads((ROOT/"data/airfield-guide/signs.json").read_text("utf8"))
        for field in fields:
            row, length = rows[field["id"]+"-"+field["end"]], field["length"]
            lamps = min(326., length*.21)
            lamps = lamps if row["side"] < 0 else length-lamps
            self.assertGreaterEqual(min(abs(at-lamps) for at in row["at"]), 30., field["id"])


if __name__ == "__main__":
    unittest.main()
