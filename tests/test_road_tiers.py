# SPDX-License-Identifier: GPL-3.0-or-later
"""Widths at forks, bridge ends and district borders, on a few drawn roads."""
import pathlib
import sys
import unittest

import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import road_tiers


def chain(points):
    points = np.asarray(points, float)
    return points[:-1], points[1:]


def roads(*lines):
    """Quads of several centre lines at height 0."""
    start, end = (np.concatenate(p) for p in zip(*(chain(line) for line in lines)))
    axis = end-start
    span = np.hypot(*axis.T)
    return start, end, axis/span[:, None], np.zeros(len(start)), np.zeros(len(start)), span


class Tapers(unittest.TestCase):
    def setUp(self):
        straight = [(20.*i, 0.) for i in range(21)]
        angle = np.radians(6.)
        ramp = [(200.+20.*i*np.cos(angle), 20.*i*np.sin(angle)) for i in range(11)]
        self.geometry = roads(straight, ramp)
        self.width = np.array([15.]*10+[10.5]*10+[7.]*10)
        self.tier = np.array([1]*30)

    def solve(self, **extra):
        *shape, span = self.geometry
        return road_tiers.taper(self.width, *shape, span, self.tier, np.full(30, 40.), **extra)

    def test_road_keeps_its_width_at_a_fork(self):
        ends = self.solve()
        self.assertTrue(np.allclose(ends[:10], 15.))
        # The main branch leaves the fork as wide as it came, then narrows by a metre in ten.
        self.assertAlmostEqual(ends[10, 0], 15.)
        self.assertAlmostEqual(ends[10, 1], 13.)
        self.assertAlmostEqual(ends[19, 1], 10.5)
        self.assertTrue(np.allclose(ends[20:], 7.))

    def test_consecutive_quads_share_one_width(self):
        ends = self.solve()
        self.assertTrue(np.allclose(ends[:19, 1], ends[1:20, 0]))
        slope = np.abs(np.diff(ends, axis=1))[:, 0]/self.geometry[-1]
        self.assertLessEqual(slope.max(), .1+1e-9)

    def test_no_step_in_the_pavement_edge(self):
        *shape, _ = self.geometry
        raised, known = np.arange(30) >= 10, np.ones(30, bool)
        flat = np.repeat(self.width[:, None], 2, 1)
        self.assertGreater(road_tiers.steps(flat, *shape, raised, known)[1], 0)
        self.assertEqual(road_tiers.steps(self.solve(), *shape, raised, known)[1], 0)

    def test_limit_of_the_next_district(self):
        cap = np.full(60, np.inf)
        cap[0] = 9.
        ends = self.solve(cap=cap)
        self.assertAlmostEqual(ends[0, 0], 9.)
        self.assertAlmostEqual(ends[0, 1], 11.)
        self.assertAlmostEqual(ends[9, 1], 15.)

    def test_walls_stay_clear(self):
        *shape, span = self.geometry
        most = np.full(30, 40.)
        most[11] = 11.
        ends = road_tiers.taper(self.width, *shape, span, self.tier, most)
        self.assertLessEqual(ends[11].max(), 11.)


class Borders(unittest.TestCase):
    def test_two_districts_take_the_narrower_width(self):
        west = np.array([[0., 0., 2., 12.], [500., 0., 2., 9.]])
        east = np.array([[500.05, 0., 2., 7.5], [900., 0., 2., 7.5]])
        rows, gap = road_tiers.shared({"west": west, "empty": None, "east": east})
        self.assertEqual(len(gap), 1)
        for key in ("west", "east"):
            self.assertEqual(rows[key].shape, (1, 4))
            self.assertAlmostEqual(rows[key][0, 3], 7.5)

    def test_a_road_above_is_another_road(self):
        rows, gap = road_tiers.shared({"a": np.array([[0., 0., 2., 12.]]), "b": np.array([[0., 0., 9., 7.]])})
        self.assertEqual(len(gap), 0)


if __name__ == "__main__":
    unittest.main()
