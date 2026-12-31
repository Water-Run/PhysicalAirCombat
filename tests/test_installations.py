#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Installed equipment lies inside the airframe, clear of the tanks, and agrees with the tables."""
import csv
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
KEEL, NOSE, TAIL = 0, 1, 2
WINGS = 3, 4, 5, 6
# The AI.23 sits in the centre body of the intake, ahead of the shell.
# Stations copied from tools/modeler/lightning.ts.
CENTRE_BODY = {"Lightning-F6": [[-7.394, .004, -.012, -.004], [-7.091, .155, -.163, .147], [-6.828, .269, -.277, .261],
                                [-6.733, .301, -.308, .294], [-6.58, .327, -.334, .32], [-6.397, .351, -.357, .345]]}
# Still to be fitted: share of the section now used. These may only fall.
KNOWN = {("Mirage-2000-5", "radar"): 1.044, ("MiG-29A", "radar"): 1.276,
         ("MiG-29A", "battery"): 1.008, ("F-15C", "radar"): 1.004}

# Boxes moved off the published panel station to stay ahead of the hinge line, metres.
MOVED = {("A380-841", "hydraulic1"): .52, ("A380-841", "hydraulic2"): .52, ("B707-320B", "hydraulic1"): 1.5}


def read(name):
    return json.loads((ROOT/name).read_text("utf8"))


def between(rows, z):
    """Linear section between stations [z, half width, bottom, top]."""
    if not rows[0][0] <= z <= rows[-1][0]:
        return None
    for a, b in zip(rows, rows[1:]):
        if z <= b[0]:
            u = (z-a[0])/max(1e-9, b[0]-a[0])
            return [p+(q-p)*u for p, q in zip(a[1:4], b[1:4])]


class Outline:
    """Fuselage section of the built shell. Types without one get a body of
    revolution: a parabolic nose 4.4 radii long and a straight tail cone."""
    def __init__(self, name, spec, key):
        path = ROOT/"data/shells"/(name+".json")
        shell = json.loads(path.read_text("utf8")) if path.is_file() else {}
        self.barrel = CENTRE_BODY.get(name) if key == "radar" and name in CENTRE_BODY else shell.get("barrel")
        # The F-20 and F-5E have neither a barrel nor a radius in the data.
        self.known = bool(self.barrel) or "body_radius" in spec
        if self.known and not self.barrel:
            self.radius, self.nose, self.length = spec["body_radius"], spec["nose_m"], spec["length_m"]

    def at(self, z):
        if self.barrel:
            return between(self.barrel, z)
        along = z-self.nose
        if not 0 < along < self.length:
            return None
        s, tail = min(1, along/(4.4*self.radius)), min(1, (self.length-along)/(6*self.radius))
        r = self.radius*(1-(1-s)**2)*tail
        return [r, -r, r]

    def share(self, key, center, half):
        """Largest use of the section by the box, 1 at the skin."""
        worst = 0
        for end in (-1, 1):
            section = self.at(center[2]+end*half[2])
            if section is None:
                return 99
            width, bottom, top = section
            middle, height = (top+bottom)/2, max(1e-6, (top-bottom)/2)
            # The antenna is round and fills its box, a case has corners.
            for sx, sy in (((1, 0), (0, 1), (0, -1)) if key == "radar" else ((1, 1), (1, -1))):
                x, y = abs(center[0])+sx*half[0], center[1]+sy*half[1]-middle
                worst = max(worst, (x/max(1e-6, width))**2+(y/height)**2)
        return worst**.5


def wing_section(plan, x):
    """Leading edge, trailing edge, mid height and thickness at a span station."""
    for a, b in zip(plan["ribs"], plan["ribs"][1:]):
        if a[0] <= x <= b[0]:
            u = (x-a[0])/(b[0]-a[0])
            return [p+(q-p)*u for p, q in zip(a[1:5], b[1:5])]
    return None


def overlap(a, b):
    """Depth to which two boxes run into each other, metres."""
    return min(p+q-abs(u-v) for u, v, p, q in zip(a[2], b[2], a[3], b[3]))


class Installations(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fleet, cls.fits = read("data/fleet.json"), read("data/installations.json")

    def test_inside(self):
        for name, fit in self.fits.items():
            for key, part, center, half in fit:
                # The infrared head looks out of the skin on purpose.
                if part in (KEEL, NOSE, TAIL) and key != "irst" and not key.startswith("tank"):
                    with self.subTest(aircraft=name, item=key):
                        outline = Outline(name, self.fleet[name], key)
                        if not outline.known:
                            continue
                        used = outline.share(key, center, half)
                        self.assertLessEqual(used, KNOWN.get((name, key), 1.))

    def test_wing(self):
        """Boxes in the wing stay ahead of the hinge line and inside a biconvex section."""
        for name, fit in self.fits.items():
            plan = self.fleet[name].get("plan", {})
            for key, part, center, half in fit:
                if part not in WINGS or key.startswith("tank"):
                    continue
                with self.subTest(aircraft=name, item=key):
                    for side in (-1, 1):
                        section = wing_section(plan, abs(center[0])+side*half[0])
                        self.assertIsNotNone(section)
                        lead, trail, middle, depth = section
                        for end in (-1, 1):
                            u = (center[2]+end*half[2]-lead)/(trail-lead)
                            self.assertGreater(u, 0)
                            self.assertLess(u, plan["hinge"])
                            self.assertLess(abs(center[1]-middle)+half[1], 2*u*(1-u)*depth)

    def test_clear(self):
        for name, fit in self.fits.items():
            for i, a in enumerate(fit):
                for b in fit[:i]:
                    if a[0].startswith("tank") and b[0].startswith("tank"):
                        continue
                    with self.subTest(aircraft=name, items=(b[0], a[0])):
                        self.assertLessEqual(overlap(a, b), 1e-9)

    def test_radar_table(self):
        with (ROOT/"data/traits/radar.csv").open(encoding="utf8", newline="") as source:
            listed = {r["aircraft"]: r["value"] for r in csv.DictReader(source) if r["item"] == "installed"}
        self.assertEqual(listed.keys(), self.fleet.keys())
        for name in self.fleet:
            fitted = any(row[0] == "radar" for row in self.fits.get(name, []))
            with self.subTest(aircraft=name):
                self.assertEqual(listed[name], "有" if fitted else "无")

    def test_equipment_table(self):
        """equipment.csv repeats the boxes in use, row for row."""
        with (ROOT/"data/traits/equipment.csv").open(encoding="utf8", newline="") as source:
            for row in csv.DictReader(source):
                if not row["used_by"]:
                    continue
                with self.subTest(aircraft=row["aircraft"], item=row["item"]):
                    index = int(row["used_by"].split("#")[1])
                    self.assertEqual(json.loads(row["value"]), self.fits[row["aircraft"]][index])

    def test_panel_station(self):
        """Service panels are published from the nose, so their boxes follow it when it is corrected."""
        with (ROOT/"data/traits/equipment.csv").open(encoding="utf8", newline="") as source:
            panels = {(r["aircraft"], r["item"][:-6]): json.loads(r["value"])[0]
                      for r in csv.DictReader(source) if r["item"].endswith("_panel")}
        for name, fit in self.fits.items():
            for key, _, center, _ in fit:
                if (name, key) in panels:
                    with self.subTest(aircraft=name, item=key):
                        station = center[2]-self.fleet[name]["nose_m"]
                        self.assertLess(abs(station-panels[name, key]), MOVED.get((name, key), .02))


if __name__ == "__main__":
    unittest.main()
