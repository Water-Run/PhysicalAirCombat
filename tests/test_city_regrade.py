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


if __name__ == "__main__":
    unittest.main()
