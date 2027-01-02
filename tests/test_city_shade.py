# SPDX-License-Identifier: GPL-3.0-or-later
"""The mean shade of streets against traced shadows, and one scale for tool, shader and scene."""
from pathlib import Path
import re
import sys
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import city_shade  # noqa: E402


class Shade(unittest.TestCase):
    def town(self, n, seed, tall):
        rng = np.random.default_rng(seed)
        row = np.zeros((n, 10))
        row[:, (0, 1)] = rng.uniform(-700, 1700, (n, 2))
        row[:, 3], row[:, 5] = rng.uniform(8, 30, n), rng.uniform(8, 16, n)
        row[:, 4], row[:, 6] = rng.uniform(.3*tall, 1.7*tall, n), rng.uniform(0, np.pi, n)
        return row

    def test_formula(self):
        for n, tall in ((1500, 9.), (3000, 20.)):
            row = self.town(n, 7, tall)
            here = ((row[:, (0, 1)] >= 0) & (row[:, (0, 1)] < 1000)).all(1)
            walls = city_shade.faces(row[here]).sum()/1e6
            for deg in (20, 45):
                sun = np.radians(deg)
                real = np.mean([city_shade.trace(row, (0., 0.), sun, a, step=4.) for a in (.4, 2.)])
                self.assertAlmostEqual(real, np.exp(-walls/np.tan(sun)), delta=.05, msg=f"{n} boxes, {deg} deg")
        # Without the elevation of the sun the agreement must fail.
        self.assertGreater(abs(real-np.exp(-walls/np.tan(np.radians(15)))), .05)

    def test_one_scale(self):
        shader = (ROOT/"native/shaders/town_shade.gdshaderinc").read_text("utf8")
        scene = (ROOT/"native/town_shade.gd").read_text("utf8")
        self.assertEqual(float(re.search(r"walls=([\d.]+)\*stored\*stored", shader)[1]), city_shade.FULL)
        box = [float(v) for v in re.search(r"Rect2\(([^)]*)\)", scene)[1].split(",")]
        self.assertEqual(box, [city_shade.WEST, city_shade.NORTH, city_shade.WIDTH, -city_shade.HEIGHT])

    def test_bands(self):
        row = np.zeros((5, 10), np.float32)
        row[:, 9] = 1
        row[:, 8] = (.5, .2, .05, .5, .5)
        row[:, 4] = (8, 8, 8, 20, 40)
        self.assertEqual(city_shade.band(row).tolist(), [0, 1, 2, 1, 2])
        # The ground takes over at the distances where the houses sink.
        shader = (ROOT/"native/shaders/town_shade.gdshaderinc").read_text("utf8")
        self.assertIn("vec2(.93,1.49)", shader)
        index = (ROOT/"native/district_index.gd").read_text("utf8")
        city = (ROOT/"native/city.gd").read_text("utf8")
        for ends in re.search(r"lod_distance=\[(.*?)\] if compact else \[(.*?)\]", index).groups():
            self.assertIn("["+",".join(ends.split(",")[:3])+"]", city)

    def test_map(self):
        raw = (ROOT/"data/surface/city-shade.webp").read_bytes()
        self.assertEqual(raw[12:16], b"VP8L")
        bits = int.from_bytes(raw[21:25], "little")
        self.assertEqual(((bits & 16383)+1, (bits >> 14 & 16383)+1),
                         (int(city_shade.WIDTH*city_shade.CELLS), int(city_shade.HEIGHT*city_shade.CELLS)))


if __name__ == "__main__":
    unittest.main()
