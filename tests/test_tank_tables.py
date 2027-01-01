#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Every tank holds its share of the rated fuel, inside the airframe and clear of the equipment."""
import json
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import fuel_tanks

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

    def test_volume(self):
        for name, layout in self.layouts.items():
            rated = self.fleet[name]["fuel_capacity_kg"]/fuel_tanks.DENSITY*1000.
            missing = sum(max(0., t["share"]*rated-1000.*t["volume"]) for t in layout["tanks"])
            with self.subTest(aircraft=name):
                self.assertLessEqual(missing, SHORT.get(name, 0.))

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
