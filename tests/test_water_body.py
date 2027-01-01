# SPDX-License-Identifier: GPL-3.0-or-later
"""Depth and silt must not jump between the cells of one narrow channel."""
import sys
import unittest
from pathlib import Path

import numpy as np

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
import water_body as body


class Channels(unittest.TestCase):
    def setUp(self):
        # A creek two cells wide runs east into the sea. The survey marks every
        # other cell of it as sea.
        self.water=np.zeros((40,80),bool)
        self.water[19:21,:60]=True
        self.water[:,60:]=True
        self.sea=np.zeros_like(self.water)
        self.sea[19:21,:60:2]=True
        self.sea[:,60:]=True

    def test_creek_is_not_open_sea(self):
        broad=body.open_sea(self.sea)
        self.assertFalse(broad[:,:58].any())
        self.assertTrue(broad[:,60:].all())

    def test_share_is_smooth_along_the_creek(self):
        mixed=body.among_water(self.sea,self.water)
        creek=mixed[19,10:50]
        self.assertLess(float(np.abs(np.diff(creek)).max()),.25)
        # Away from the creek the coast keeps its whole share up to the shore.
        self.assertTrue(np.allclose(mixed[:12,60:],1.,atol=1e-5))
        self.assertFalse(mixed[~self.water].any())


if __name__=="__main__":
    unittest.main()
