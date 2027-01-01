# SPDX-License-Identifier: GPL-3.0-or-later
"""Roads over open water without a bridge: the rule, and the installed map against its table."""
import csv
from pathlib import Path
import sys
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import roads_at_sea as r

EAST, NORTH = 100_000., 110_000.


def coast(lat, lon):
    """Land west of 120 E at 2 m, a 100 m wide pond in it, the sea to the east."""
    x = (np.asarray(lon)-120.)*EAST
    return np.where(x > 0., -6., np.where(np.abs(x+1000.) < 50., -6., 2.))


class RoadsAtSea(unittest.TestCase):
    def flags(self, x, top=.1):
        x = np.atleast_1d(np.asarray(x, float))
        return r.afloat(coast, np.full(len(x), 23.), 120.+x/EAST, np.full(len(x), top), EAST, NORTH).tolist()

    def test_open_water_only(self):
        # Inland, across the pond, along the shore, and well out at sea.
        self.assertEqual(self.flags([-500., -1000., 20., 600.]), [False, False, False, True])

    def test_a_deck_is_no_road_at_sea(self):
        self.assertEqual(self.flags([600.], top=12.), [False])

    def test_ground_at_sea_level_is_land(self):
        # Low land is stored as 0 m and drawn as land. Only the sea lies below.
        flat = lambda lat, lon: np.zeros(np.shape(lon))
        one = np.array([23.]), np.array([120.])
        self.assertFalse(r.afloat(flat, *one, np.array([.1]), EAST, NORTH)[0])

    def test_nets_join_touching_cells(self):
        groups = r.nets({(0, 0): 2., (1, 1): 3., (1, 2): 1., (9, 9): 4.})
        self.assertEqual([(g["km"], g["cells"]) for g in groups], [(6., 3), (4., 1)])

    def test_growth_is_reported(self):
        area = lambda v: dict(kind="area", name="a", share_pct=str(v))
        net = lambda lat, km: dict(kind="net", name="", lat=str(lat), lon="120.", sea_km=str(km))
        before = [area(.05), net(23., 9.)]
        self.assertEqual(r.worse([area(.05), net(23.01, 9.2)], before), [])
        self.assertEqual(len(r.worse([area(.06), net(23., 20.), net(24., 9.)], before)), 3)

    def test_installed_map(self):
        before = list(csv.DictReader(r.TABLE.open(encoding="utf-8")))
        self.assertEqual(r.worse(r.survey(r.CITY, 4), before), [])


if __name__ == "__main__":
    unittest.main()
