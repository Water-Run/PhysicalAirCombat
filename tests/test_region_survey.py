#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""No prefecture loses scenery, and the published table is the measured one."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
try:
    import region_survey as R
except ModuleNotFoundError as error:
    if error.name != "numpy":
        raise
    R = None


@unittest.skipUnless(R, "needs NumPy")
class RegionSurveyTests(unittest.TestCase):
    def test_table_matches_the_scenery(self):
        rows = R.measure()
        self.assertEqual(R.worse(rows), [])
        self.assertEqual(R.PAGE.read_text("utf8"), R.report(rows))

    def test_a_loss_is_reported(self):
        rows = [{k: v if k in ("province", "name", "stage") else float(v) for k, v in r.items()} for r in R.saved()]
        self.assertEqual(R.worse(rows), [])
        home = next(r for r in rows if (r["province"], r["name"]) == R.HOME)
        home["own_landmarks"] -= 1
        home["photo_m"] += 5
        self.assertEqual(len(R.worse(rows)), 2)

    def test_places(self):
        for lon, lat, name in ((119.30, 26.08, "福州市"), (118.32, 24.44, "金門縣"), (119.93, 26.16, "連江縣"), (113.55, 22.19, "澳门"), (113.26, 23.13, "广州市")):
            self.assertEqual(R.prefectures.locate(lon, lat)[1], name)
            grid = R.Grid()
            self.assertEqual(grid.names[int(grid(lon, lat))][1], name)


if __name__ == "__main__":
    unittest.main()
