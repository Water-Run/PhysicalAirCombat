# SPDX-License-Identifier: GPL-3.0-or-later
"""Land newer than the land cover: the rule on small cases, and the one list in every table made from it."""
import json
from pathlib import Path
import sys
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
import bake_terrain as dem
import land_cover
import reclaimed as r

DRY_MEANS = [0, 64, 128, 191, 255]


class Reclaimed(unittest.TestCase):
    def test_streets_are_counted_by_length(self):
        # A grid of streets every 500 m has 4 km on one km2, one lone road far less.
        box = np.zeros((40, 40))
        cell = 111.32/r.BLOCK*np.cos(np.radians(22.)), 110.79/r.BLOCK
        box[10:30, 10:30] = 4.*cell[0]*cell[1]
        found = r.density(box, 22.)
        self.assertAlmostEqual(float(found[20, 20]), 4., delta=.02)
        self.assertEqual(float(found[2, 2]), 0.)
        lone = np.zeros((40, 40))
        lone[20] = cell[0]
        self.assertLess(float(r.density(lone, 22.).max()), r.DENSE)

    def test_points_keep_the_length_of_a_way(self):
        p = np.array([[113.6, 22.6], [113.61, 22.6], [113.61, 22.605]])
        at, metres = r.along(p)
        self.assertAlmostEqual(float(metres.sum()), .01*111_320*np.cos(np.radians(22.6))+.005*110_790, delta=1.)
        self.assertLessEqual(float(metres.max()), 40.)
        self.assertTrue(((at[:, 0] >= 113.6) & (at[:, 0] <= 113.61)).all())

    def test_a_road_raises_the_corners_of_its_cells_only_at_sea(self):
        x, y = 113*dem.R+500, 22*dem.R+500
        at = np.array([[(x+.4)/dem.R, (y+.6)/dem.R]])
        nodes = r.supports(at, lambda q: q[:, 0] > x)
        self.assertEqual(nodes.tolist(), [[x+1, y], [x+1, y+1]])

    def test_a_road_on_the_slope_of_a_shore_moves_nothing(self):
        field = np.array([[2., -6., -6.], [2., -6., -6.]])
        at = np.array([[.1, .5], [.3, .5], [.4, .5], [1.5, .5]])
        self.assertEqual(r.afloat(field, at).tolist(), [False, False, True, True])

    def test_only_water_named_as_a_pond_is_raised(self):
        for tags in ({"natural": "water", "water": "pond"}, {"landuse": "aquaculture"}, {"landuse": "salt_pond"},
                     {"natural": "water", "landuse": "aquaculture"}):
            self.assertTrue(r.is_pond(tags), tags)
        for tags in ({"natural": "water"}, {"natural": "water", "water": "river"}, {"natural": "water", "water": "lagoon"},
                     {"landuse": "aquaculture", "water": "harbour"}, {"landuse": "reservoir"}):
            self.assertFalse(r.is_pond(tags), tags)

    def test_heights_come_from_the_dry_ground_nearby(self):
        x, y = 113*dem.R, 22*dem.R
        near = np.array([[x+i, y+j] for i in range(3) for j in range(3)])
        far = near+[300, 0]
        dry, height = np.concatenate((near, far)), np.repeat([3., 40.], 9)
        self.assertEqual(r.levels(np.array([[x+5, y+1]]), dry, height).tolist(), [3])
        # Beside a hill the fill stays a fill, and it never stands below 1 m.
        self.assertEqual(r.levels(np.array([[x+305, y+1]]), dry, height).tolist(), [r.HIGH])
        self.assertEqual(r.levels(np.array([[x+5, y+1]]), dry, height*.01).tolist(), [r.LOW])

    def test_islands_between_the_nodes_keep_their_own_mesh(self):
        from shapely import box
        corner = np.array([113*dem.R, 22*dem.R])
        archive = np.zeros((40, 40), np.int16)
        archive[20, 20] = 3
        at = lambda x, y, size: box(*((corner+[x-size, y-size])/dem.R), *((corner+[x+size, y+size])/dem.R))
        small, known, near = at(5.5, 5.5, .3), at(20, 20, .4), at(20.5, 20.5, .3)
        across = at(10, 10, .4)
        self.assertEqual(r.missed([small, known, near, across], archive, corner), [small, across])

    def test_islands_laid_before_the_fill_keep_their_shore(self):
        # West of the join the islands came after the fill.
        from coast_water import seated
        edge = json.loads((ROOT/"data/strait.json").read_text("utf8")).get("seated_deg")
        if not edge:
            self.skipTest("The installed fill ends at the join")
        y, x = seated(ROOT/"data/city", [])
        ry, rx, _ = dem.reclaimed_nodes()
        held = (y*r.COLUMNS+x)[x > (edge[0][0]-dem.WEST)*dem.R+1]
        self.assertGreater(len(held), 10000)
        self.assertFalse(np.isin(ry*r.COLUMNS+rx, held).any())

    def test_installed_tables_follow_the_list(self):
        from civic_geometry import tile
        record = json.loads(dem.RECLAIMED.read_text("utf8"))
        y, x, level = dem.reclaimed_nodes()
        self.assertGreater(len(y), 1000)
        ids = np.concatenate([record[k][0] for k in dem.KINDS])
        self.assertEqual(len(np.unique(ids)), len(ids))
        # Banks that are older than the fill keep the height they had.
        self.assertFalse(np.isin(record["kept"], ids).any())
        self.assertTrue(((level >= r.LOW) & (level <= r.HIGH)).all())
        boxes = json.loads((ROOT/"data/strait.json").read_text("utf8"))["reclaimed_deg"]
        lon, lat = dem.WEST+x/dem.R, dem.SOUTH+y/dem.R
        self.assertTrue(np.any([(lon > w) & (lon < e) & (lat > s) & (lat < n) for w, s, e, n in boxes], axis=0).all())
        filled = np.arange(len(y)) < len(record["filled"][0])
        cover = dict(land_cover.unpack(land_cover.TARGET.read_bytes()))
        exact = water = 0
        for a, b in set(zip(np.floor(lat).astype(int).tolist(), np.floor(lon).astype(int).tolist())):
            m = (np.floor(lat) == a) & (np.floor(lon) == b)
            v, u = y[m]-(a-dem.SOUTH)*dem.R, x[m]-(b-dem.WEST)*dem.R
            ground = tile(a, b)[v, u]
            # Only the grading of a runway may move one again, never below the sea.
            self.assertTrue((ground >= 1).all())
            exact += int((ground == level[m]).sum())
            page = np.frombuffer(cover[b, a], np.uint8).reshape(land_cover.EDGE, land_cover.EDGE, 4)
            k = filled[m]
            row = np.minimum(land_cover.EDGE-1, land_cover.EDGE-1-v[k]*land_cover.EDGE//dem.R)
            # A cell is the mean of four pixels. Bare ground is 255, marsh 0, and
            # water the default of 96, which none of these five sums can contain.
            shore = page[row, u[k]*land_cover.EDGE//dem.R, 2]
            water += int((~np.isin(shore, DRY_MEANS)).sum())
        self.assertGreater(exact/len(y), .99)
        self.assertEqual(water, 0)


if __name__ == "__main__":
    unittest.main()
