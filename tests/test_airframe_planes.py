# SPDX-License-Identifier: GPL-3.0-or-later
"""The station sampler is independent of aircraft ID, part order and graph scale."""
import contextlib
import io
from pathlib import Path
import sys
import unittest

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from airframe_planes import compare, cuts


class Planes(unittest.TestCase):
    def setUp(self):
        # Two disconnected panels leave an actual opening from x=2 to x=3.
        self.positions = np.array([[0, 1, 0], [2, 3, 0], [2, -1, 0],
                                   [3, 1, 0], [5, 3, 0], [5, -1, 0]], float)
        self.triangles = np.array([[0, 1, 2], [3, 4, 5]])
        self.doc = {"nodes": [{"name": "root", "parent": -1},
                              {"name": "surface", "parent": 0},
                              {"name": "guide", "parent": 0}]}
        self.frames = [({"name": "", "parent": i, "part": 7, "props": {}},
                        None, np.array([[0, 1, 2]]), (i - 1) * 3) for i in [1, 2]]
        self.profile = {"name": "sample", "axes": "xy", "parts": [7],
                        "median_m": .001, "peak_m": .002, "points_m": [[1, 0, 2]]}

    def measure(self, **profile):
        settings = self.profile | profile
        with contextlib.redirect_stdout(io.StringIO()):
            return compare(self.doc, self.frames, self.positions, [settings])[0]

    def test_no_convex_bridge(self):
        faces = self.positions[self.triangles]
        with self.assertRaisesRegex(ValueError, "Missing outline"):
            cuts(faces, [2.5], 0, 1)

    def test_shifted_datum_and_negative_image_y(self):
        result = self.measure(zero_px=[30., 20.], metres_per_px=[.1, -.1],
                              points_px=[[35., 10., 30.]], origin_m=[.5, 1., 0.])
        self.assertTrue(result[-1])
        np.testing.assert_allclose(result[2], [[-1., 1.]])

    def test_include_and_exclude_ancestors(self):
        self.assertTrue(self.measure(include=["surface"], exclude=["guide"])[-1])
        with self.assertRaisesRegex(ValueError, "Missing outline"):
            self.measure(exclude=["surface"])
        with self.assertRaisesRegex(ValueError, "No matching mesh"):
            self.measure(parts=[8])

    def test_single_outlier_must_not_average_away(self):
        sample = [[.5, .5, 1.5], [1., 0., 2.], [1.5, -.5, 2.51]]
        result = self.measure(points_m=sample)
        self.assertFalse(result[-1])
        self.assertAlmostEqual(result[3][-1, 1], -.01)

    def test_nonfinite_reference(self):
        with self.assertRaises(ValueError):
            self.measure(points_m=[[.5, .5, float("nan")]])


if __name__ == "__main__":
    unittest.main()
