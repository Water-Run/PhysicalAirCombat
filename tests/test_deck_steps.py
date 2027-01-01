# SPDX-License-Identifier: GPL-3.0-or-later
"""The rule for decks and tracks that break beside raised ground, on small cases."""
from pathlib import Path
import sys
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import bake_terrain as dem
import deck_steps as d

LAT, LON = 25., 119.


def chain(heights, ground, metres=30.):
    """A road to the north, one piece between each two heights."""
    lat = LAT+np.arange(len(heights))*metres/d.SZ
    p = np.column_stack((lat, np.full(len(heights), LON), heights, ground)).astype(float)
    return np.stack((p[:-1], p[1:]), axis=1)


class DeckSteps(unittest.TestCase):
    def found(self, old, new, lift, limit=d.ROAD, level=None):
        at = lambda v: lambda lat, lon: np.interp((lat-LAT)*d.SZ/30., np.arange(len(lift)), v)
        # Where a road lies on the ground is told by its own record.
        now = np.append(new[:, 0, 3], new[-1, 1, 3]) if level is None else level
        return [np.flatnonzero(m).tolist() for m in d.faults(old, new, limit, at(lift), at(now))]

    def test_an_abutment_that_leaves_its_span_behind(self):
        # The case at 26.345 N, 119.696 E: 8 m of fill under a track that bridges 2 m.
        old = chain([3.2, 2.3, 9.7], [3., 0., 0.])
        new = chain([11.2, 2.3, 9.7], [11., 7.6, 5.8])
        under, kink = self.found(old, new, [8., 7.6, 5.8], d.TRACK)
        self.assertEqual(under, [0, 1])
        self.assertIn(0, kink)

    def test_a_piece_that_took_other_ground_than_the_next(self):
        old = chain([23., 23., 23., 23.], [23., 23., 23., 23.])
        new = chain([30., 30., 18., 18.], [30., 30., 18., 18.])
        self.assertEqual(self.found(old, new, [7., 7., 7., 7.], level=[18., 18., 18., 18.]), [[], [1]])

    def test_a_road_on_a_steeper_slope_is_no_fault(self):
        old = chain([0., 0., 0.], [0., 0., 0.])
        new = chain([0., 4., 4.], [0., 4., 4.])
        self.assertEqual(self.found(old, new, [0., 4., 4.]), [[], []])

    def test_a_tunnel_stays_under_the_ground(self):
        old = chain([-5., -6.], [2., 3.])
        self.assertEqual(self.found(old, old, [0., 0.]), [[], []])

    def test_ends_that_no_longer_meet(self):
        old = chain([5., 5., 5.], [0., 0., 0.])
        new = old.copy()
        self.assertEqual(d.parted(old, new).tolist(), [0., 0.])
        new[1, :, 2] += .4
        np.testing.assert_allclose(d.parted(old, new), [0., .4], atol=1e-9)
        # A road that crosses above never met it.
        above = old[:1]+[0., 0., 6., 0.]
        self.assertEqual(d.parted(np.concatenate((old[:1], above)), np.concatenate((old[:1]+[0., 0., .5, 0.], above))).tolist(), [0., 0.])

    def test_ground_that_sank_under_a_road_but_not_under_a_bridge(self):
        p = np.concatenate((chain([12., 12.], [12., 12.]), chain([12., 12.], [2., 2.]), chain([2.3, 2.3], [2., 2.])))
        self.assertEqual(d.sunken(p, lambda lat, lon: np.full(len(lat), 2.)).tolist(), [10., 0., 0.])

    def test_the_nodes_around_a_point(self):
        y, x = 5*dem.R+10, 10*dem.R+20
        point = np.array([[dem.SOUTH+(y+.5)/dem.R, dem.WEST+(x+.5)/dem.R]])
        n = y*d.COLUMNS+x
        self.assertEqual(d.corners(point).tolist(), [n, n+1, n+d.COLUMNS, n+d.COLUMNS+1])


if __name__ == "__main__":
    unittest.main()
