#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Tank geometry, the registered target and the usable load are checked separately."""
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import fuel_tanks
import airframe_baseline

# Volume that the round body and the estimated wing of these types leave out, litres. These may only fall.
# The rated fuel of the J-7G has no published source, and its photographed hull is slimmer than the old one.
SHORT = {"B707-320B": 17040, "A340-313": 8215, "F-16C": 566, "F-5A": 535, "A-7E": 893, "U-2S": 1946, "MiG-27K": 90, "J-7G": 251}
# Share of a tank that tools/tank_bays.py check may find inside something else.
LIMIT = .02


def read(name):
    return json.loads((ROOT/name).read_text("utf8"))


class FuelTanks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fleet, cls.fits, cls.table = read("data/fleet.json"), read("data/installations.json"), fuel_tanks.table()
        cls.layouts = {k: fuel_tanks.layout(k, a, cls.table[k]) for k, a in cls.fleet.items()}

    def test_every_type(self):
        self.assertEqual(self.table.keys(), self.fleet.keys())
        for name, entry in self.table.items():
            with self.subTest(aircraft=name):
                self.assertIn(entry["kind"], ("published", "fitted"))
                self.assertTrue(entry["source"])

    def test_component_baseline(self):
        self.assertGreater(airframe_baseline.run(), 0)

    def test_moving_leading_edges(self):
        edges = [(1., 2., .115), (1.8, 2.8, .14)]
        bay = dict(zip(fuel_tanks.BAY, [1., 1.95, .1, .55, .5]))
        self.assertAlmostEqual(fuel_tanks.hinge_gap(edges, [bay]), -.04)
        fixed = fuel_tanks.clear_hinges(edges, bay)
        self.assertAlmostEqual(fuel_tanks.hinge_gap(edges, [fixed]), fuel_tanks.HINGE_CLEARANCE)
        ribs = [[1., 0., 2., 0., .2], [2., .5, 1.5, .05, .1]]
        self.assertAlmostEqual(fuel_tanks.bay_volume(ribs, fixed), fuel_tanks.bay_volume(ribs, bay), places=6)
        self.assertIsNone(fuel_tanks.hinge_gap(edges, [dict(bay, inner_m=.1, outer_m=1.)]))
        with self.assertRaises(ValueError):
            fuel_tanks.clear_hinges(edges, dict(bay, back=.15))

    def test_volume(self):
        for name, layout in self.layouts.items():
            spec = self.fleet[name]
            rated = fuel_tanks.rated_kg(spec)/fuel_tanks.DENSITY*1000.
            missing = sum(max(0., t["share"]*rated-1000.*t["volume"]) for t in layout["tanks"])
            with self.subTest(aircraft=name):
                self.assertLessEqual(missing, SHORT.get(name, 0.))
                self.assertEqual(self.table[name].get("short", 0), max(0, round(rated-1000.*sum(layout["volume"]))))
                self.assertEqual(spec["fuel_capacity_kg"], fuel_tanks.usable_kg(spec, layout))
                self.assertEqual("rated_fuel_capacity_kg" in spec, missing > 0.)
                for tank in layout["tanks"]:
                    self.assertLessEqual(spec["fuel_capacity_kg"]*tank["share"], tank["volume"]*fuel_tanks.DENSITY)

    def test_capacity_uses_limiting_tank_and_can_recover(self):
        # Twice the required total room can still leave one wing too small.
        spec = {"fuel_capacity_kg": 790.}
        wing = dict(share=.25, volume=.125)
        layout = {"tanks": [wing, wing.copy(), dict(share=.5, volume=2.)]}
        self.assertEqual(fuel_tanks.usable_kg(spec, layout), 395.)
        restricted = dict(fuel_capacity_kg=395., rated_fuel_capacity_kg=790.)
        wing["volume"] = .5
        self.assertEqual(fuel_tanks.usable_kg(restricted, layout), 395.)
        layout["tanks"][1]["volume"] = .5
        self.assertEqual(fuel_tanks.usable_kg(restricted, layout), 790.)

    def test_bay_integral_crosses_ribs(self):
        # Unit chord growing to two and back, thickness proportional to chord.
        ribs = [[0., 0., 1., 0., .1], [.25, 0., 2., 0., .2], [1., 0., 1., 0., .1]]
        bay = dict(zip(fuel_tanks.BAY, [0., 1., .2, .7, .8]))
        self.assertAlmostEqual(fuel_tanks.bay_volume(ribs, bay), .1*.5*.8*7./3.)

    def test_cells(self):
        """Boxes of one tank do not overlap, and stay clear of the equipment."""
        for name, layout in self.layouts.items():
            boxes = [(c, h) for _, c, h, _ in layout["cells"]]
            units = [(r[0], r[2], r[3]) for r in self.fits.get(name, []) if not r[0].startswith("tank")]
            with self.subTest(aircraft=name):
                for i, (c, h) in enumerate(boxes):
                    for q, g in boxes[:i]:
                        self.assertLess(min(a+b-abs(u-v) for u, v, a, b in zip(c, q, h, g)), 1e-3)
                    for key, q, g in units:
                        self.assertLess(min(a+b-abs(u-v) for u, v, a, b in zip(c, q, h, g)), 1e-3, key)

    def test_cabin_floor(self):
        """No fuel among or over the passengers. The floor of an airliner lies below the middle of its body."""
        for name, spec in self.fleet.items():
            if spec["role"] == "liner":
                for _, centre, half in self.table[name].get("cells", []):
                    self.assertLess(centre[1]+half[1], .1*spec["body_radius"], name)

    def test_round_body(self):
        """Types without a mesh: the cells stay in the body of revolution."""
        for name, layout in self.layouts.items():
            spec = self.fleet[name]
            if (ROOT/"data/shells"/(name+".json")).exists() or name == "F-5E":
                continue
            r = spec["body_radius"]
            for _, c, h, _ in layout["cells"]:
                with self.subTest(aircraft=name, cell=c):
                    corner = ((abs(c[0])+h[0])**2+(abs(c[1])+h[1])**2)**.5
                    self.assertLess(corner, 1.02*r)
                    self.assertGreater(c[2]-h[2], spec["nose_m"])
                    self.assertLess(c[2]+h[2], spec["nose_m"]+spec["length_m"])

    def test_mesh(self):
        """The meshes are not in the repository. Their check is recorded with the tanks that it saw."""
        seen = read("data/validation/tank-fit.json")
        drawn = {p.stem for p in (ROOT/"data/shells").glob("*.json")} | {"F-5E"}
        self.assertEqual(seen.keys(), drawn)
        for name, row in seen.items():
            with self.subTest(aircraft=name):
                self.assertEqual(row["tanks"], fuel_tanks.fingerprint(self.table[name]),
                                 "bake the model and run tools/tank_bays.py check")
                self.assertLessEqual(max(row["faults"].values(), default=0.), LIMIT)
                self.assertNotIn("leading edge", row["faults"])
                self.assertEqual(row["seen"], 0, "tank walls that can be seen from outside")

    def test_pumps(self):
        """The drawn and damaged pump bays are the ones that the feed system uses."""
        for name, rows in self.fits.items():
            listed = {r[0]: r[1:] for r in rows if r[0].startswith("tank")}
            if listed:
                with self.subTest(aircraft=name):
                    self.assertEqual(listed, {f"tank{i+1}": p for i, p in enumerate(self.layouts[name]["pumps"]) if p})


if __name__ == "__main__":
    unittest.main()
