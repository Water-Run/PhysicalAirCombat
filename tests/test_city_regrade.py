# SPDX-License-Identifier: GPL-3.0-or-later
"""Movement of roads and houses after the ground below them was raised."""
from pathlib import Path
import sys
import unittest

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"tools"))
import city_regrade


class Movement(unittest.TestCase):
    def solve(self, old, new, lat, lon):
        change = city_regrade.Change.__new__(city_regrade.Change)
        change.pages = {(22, 113): (np.array(old, float), np.array(new, float))}
        return change, change(lat, lon)

    def test_a_bank_over_the_sea_lifts_from_sea_level(self):
        # A road on a cell of the sea floor was fitted to 0 m, not to -4 m.
        change, d = self.solve([[-4., -4.], [-4., -4.]], [[3., 3.], [3., 3.]], [22.5, 22.25], [113.5, 113.75])
        self.assertTrue(np.allclose(d, 3.))
        self.assertEqual(len(list(change.boxes())), 1)

    def test_dry_ground_moves_by_the_difference(self):
        _, d = self.solve([[2., 2.], [2., 2.]], [[5., 2.], [2., 2.]], [22., 22.5, 23.5], [113., 113.5, 113.5])
        self.assertTrue(np.allclose(d, [3., .75, 0.]))

    def test_an_area_keeps_its_own_change(self):
        # Houses of a new area were fitted to the bare ground, those around it to the bank.
        bare, _ = self.solve([[0., 0.], [0., 0.]], [[3., 3.], [3., 3.]], [22.5], [113.5])
        bank, _ = self.solve([[3., 3.], [3., 3.]], [[1., 1.], [1., 1.]], [22.5], [113.5])
        whole = city_regrade.Split((113., 22., 113.5, 23.), bare, bank)
        self.assertTrue(np.allclose(whole([22.5, 22.5], [113.25, 113.75]), [3., -2.]))
        self.assertEqual(len(list(whole.boxes())), 2)

    def seat(self, level, coast, fields=()):
        # The ground rises from the sea to 7 m in the south and stays there in the north.
        change, _ = self.solve([[-6., -6.], [-6., -6.]], [[7., 7.], [0., 0.]], [22.], [113.])
        return city_regrade.Seat(change, lambda lat, lon: (np.full(len(lat), level), np.full(len(lat), coast)), fields)

    def test_rising_ground_lifts_only_what_it_reaches(self):
        # Fitted to the ground: 0. Before the sea mask: 5 and 23. Below the old ground: -1.
        at = np.full(4, 22.), np.full(4, 113.5), np.array([0., 5., 23., -1.])
        for road in (False, True):
            np.testing.assert_allclose(self.seat(7., True)(*at, road=road), [7., 2., 0., 7.])

    def test_a_closed_cell_gives_a_house_its_ground_and_a_road_no_step(self):
        at = np.full(3, 22.), np.full(3, 113.5), np.array([0., 5., 23.])
        seat = self.seat(7., False)
        np.testing.assert_allclose(seat(*at), [7., 2., -16.])
        np.testing.assert_allclose(seat(*at, road=True), [7., 2., 0.])

    def test_a_road_beside_a_runway_takes_the_graded_ground(self):
        field = dict(lat=22., lon=113.5, heading=90., length=3000., width=45.)
        at = np.full(1, 22.), np.full(1, 113.505), np.array([23.])
        np.testing.assert_allclose(self.seat(7., False, [field])(*at, road=True), [-16.])

    def landing(self, ground):
        # A bridge comes down at 4 % and runs on along the ground at 4 m. Pieces of 12 m, each with its own two ends.
        deck = np.maximum(4., 8.-.48*np.arange(30))
        row = np.column_stack((12.*np.arange(30), np.zeros(30), np.zeros(30), deck-4., np.full(30, 4.)))
        ends = np.arange(29), np.arange(29, 58)
        lift = city_regrade.eased(np.concatenate((row[:-1], row[1:])), ends, np.full(58, ground-4.))
        np.testing.assert_allclose(lift[1:29], lift[29:57])
        return deck, deck+np.append(lift[:29], lift[57])

    def test_a_bridge_landing_comes_down_to_sunken_ground_without_a_break(self):
        old, new = self.landing(0.)
        self.assertLessEqual(np.abs(np.diff(new)).max()/12., city_regrade.RAMP+1e-6)
        self.assertTrue((new <= old+1e-6).all() and (new >= 0.).all())
        np.testing.assert_allclose(new[:4], old[:4])
        np.testing.assert_allclose(new[-10:], 0.)

    def test_a_landing_that_stays_whole_only_follows_its_ground(self):
        old, new = self.landing(3.8)
        np.testing.assert_allclose(new, old-.2*city_regrade.follow(old-4.))


if __name__ == "__main__":
    unittest.main()
