# SPDX-License-Identifier: GPL-3.0-or-later
"""Small positive and negative fixtures for geometry and lamp comparisons."""
from pathlib import Path
import sys
import unittest

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from exterior_check import Exterior, MODELS, PITCH, colour_test, door_contour, in_lip, openings
from crossing import make_scene


class Intake(unittest.TestCase):
    def test_apertures_and_eagle_upper_shoulders(self):
        counts = [2, 2, 2, 1, 2, 2, 1, 4]
        for key, count in zip(MODELS, counts, strict=True):
            with self.subTest(model=key):
                profiles = list(openings(key))
                self.assertEqual(len(profiles), count)
                for profile in profiles:
                    x, y, radius = profile[:3]
                    self.assertTrue(in_lip(profile, x, y))
                    self.assertFalse(in_lip(profile, x+2*radius, y))
                    if key == "F-15C":
                        # Both defects were above the legacy probe rectangle.
                        self.assertTrue(in_lip(profile, np.sign(x)*1.34, .48))

    def test_chroma_ignores_stationary_marks_and_neutral_light(self):
        off = np.zeros((12, 12, 3), np.uint8)
        off[:4] = [48, 0, 0]
        mask = np.ones(off.shape[:2], bool)
        mask[:, -2:] = False
        lit = off+10
        self.assertEqual(colour_test(off, lit, off, mask)["red"], 0)
        lit[4:8, :, 0] += 25
        lit[8:, :, 1] += 32
        stats = colour_test(off, lit, off, mask)
        self.assertEqual((stats["red"], stats["green"]), (40, 40))
        self.assertEqual((stats["peak_red"], stats["peak_green"]), (25, 32))
        self.assertEqual(stats["unstable"], 0)
        self.assertEqual(colour_test(off, lit, lit, mask)["unstable"], 120)


class Door(unittest.TestCase):
    def setUp(self):
        x, z = np.meshgrid(np.arange(-.8, .8, PITCH), np.arange(-.7, .7, PITCH))
        self.points = np.stack([x, .08*x+.02*z, z], axis=2)
        self.mask = (abs(x) < .60) & (abs(z) < .5)
        self.owners = np.where(self.mask, 1, 2)

    def measure(self):
        return door_contour(self.mask, self.points, ~self.mask, self.owners)

    def test_slope_is_not_a_step(self):
        self.points[:, :, 1] *= 8
        contour = self.measure()
        self.assertEqual(contour["raised_edge_m"], 0.)
        self.assertEqual(contour["flat_bulge_m2"], 0.)

    def test_flat_ridge_can_have_flush_edges(self):
        z = self.points[:, :, 2]
        x = self.points[:, :, 0]
        self.points[:, :, 1] -= .18*np.clip((.48-abs(z))/.13, 0., 1.)*np.clip((.58-abs(x))/.14, 0., 1.)
        contour = self.measure()
        self.assertEqual(contour["raised_edge_m"], 0.)
        self.assertGreater(contour["flat_bulge_m2"], .55)
        self.assertAlmostEqual(contour["peak_bulge_m"], .18)
        self.assertGreater(contour["flat_unmapped_m2"], .55)
        self.assertEqual(contour["mapped_neighbours"], 1.)

    def test_raised_perimeter(self):
        self.points[self.mask, 1] -= .04
        contour = self.measure()
        self.assertGreater(contour["raised_edge_m"], 4.)
        self.assertAlmostEqual(contour["max_raised_step_m"], .04, delta=.001)

    def test_gap_behind_a_curved_panel_is_not_a_flat_bulge(self):
        z = self.points[:, :, 2]
        self.points[:, :, 1] -= .10*(1.-(z/.5)**2)
        slit = (abs(z) < .005) & self.mask
        self.points[slit, 1] = .6
        self.owners[slit] = 3
        self.mask[slit] = False
        self.assertEqual(self.measure()["flat_bulge_m2"], 0.)

    def test_apparent_silhouette_must_have_a_real_continuation(self):
        surface = Exterior.__new__(Exterior)
        surface.leg = np.array([1, -1])
        surface.owners = np.zeros(2, int)
        tangent = np.array([1., 4., 0.])/np.sqrt(17.)
        for reach, expected in ((.055, True), (.023, False)):
            verts = [tangent*t+[0., 0., z] for t in (-.1, reach) for z in (-.1, .1)]
            surface.scene = make_scene(verts, [[0, 1, 2], [2, 1, 3]])
            wraps = surface.continuation(1, np.zeros(2, bool), np.zeros((1, 3)), np.array([4.]), 1, 1)
            self.assertEqual(bool(wraps[0]), expected)

    def test_fixed_neighbour_does_not_cancel_a_door_finding(self):
        surface = Exterior.__new__(Exterior)
        surface.leg = np.array([-1, -1])
        surface.owners = np.zeros(2, int)
        tangent = np.array([1., 4., 0.])/np.sqrt(17.)
        normal = np.array([4., -1., 0.])/np.sqrt(17.)
        verts = [tangent*t + .003*normal + [0., 0., z] for t in (-.1, .1) for z in (-.1, .1)]
        surface.scene = make_scene(verts, [[0, 1, 2], [2, 1, 3]])
        joins = []
        wrapped = surface.continuation(1, np.zeros(2, bool), np.zeros((1, 3)), np.array([4.]), 1, 1, joins)
        self.assertFalse(wrapped[0])
        np.testing.assert_allclose(joins[0]["normal_mm"], 3., atol=.001)


if __name__ == "__main__":
    unittest.main()
