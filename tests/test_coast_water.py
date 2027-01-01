# SPDX-License-Identifier: GPL-3.0-or-later
"""Strait sea raster, connected channels and civil footing regression checks."""
from pathlib import Path
import sys
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
import bake_terrain as dem
import coast_footings as bases
import coast_water as coast


class Coast(unittest.TestCase):
    def test_native_sheet_seams(self):
        # Water crosses the east and north borders. Zero extends the
        # search through open ocean, but must not authorize a terrain cut.
        a = np.full((50,50),50,np.uint8)
        a[16:34,:] = 80
        a[16:34,:10] = 0
        b = np.full_like(a,50)
        b[16:34,:35] = 80
        b[:22,18:35] = 80
        b[35:48,34:49] = 80
        c = np.full_like(a,50)
        c[-23:,18:35] = 80
        tiles = {(21,117):a,(21,120):b,(24,120):c}
        groups = coast.open_components(tiles,tiles.__getitem__,((21,117),25,4))
        self.assertEqual(set(groups), set(tiles))
        for tile,values in tiles.items():
            ids,_ = coast.label(coast.neighbours(values))
            water = coast.inlets(np.isin(ids,list(groups[tile])),values)
            layer = coast.marine_samples(values,water,np.arange(50),np.arange(50))
            self.assertFalse(layer[values!=80].any())
            if values is b:
                self.assertFalse(layer[41,41])
                self.assertTrue(layer[22,5])
            if values is c:
                self.assertTrue(layer[45,25])

    def test_breakwater_and_narrow_river(self):
        chart = np.full((70,100),40,np.uint8)
        chart[:,:24] = 80
        chart[29:32,22:100] = 80
        chart[20:41,35:51] = 80
        chart[20:41,55:72] = 80
        chart[24:38,52:55] = 40
        ids,_ = coast.label(coast.neighbours(chart))
        wet = coast.inlets(ids==ids[25,8],chart)
        self.assertTrue(wet[30,24])
        self.assertTrue(wet[30,48])
        self.assertFalse(wet[30,64])
        self.assertFalse(wet[30,-1])
        self.assertFalse(wet[chart!=80].any())

    def test_dry_samples_are_land_and_not_a_bridge(self):
        chart = np.full((40,40),80,np.uint8)
        chart[20:,:] = 40
        chart[10,:] = 50    # a deck or a dyke one cell wide
        chart[30:,30:] = 90 # tidal marsh
        dry = coast.dry_samples(chart,np.arange(40),np.arange(40))
        self.assertTrue(dry[21:29,1:39].all())
        self.assertFalse(dry[:20].any())
        self.assertFalse(dry[31:,31:].any())

    def test_ponds_are_not_tidal_rivers(self):
        ocean = np.zeros((80,80),bool)
        ocean[:,:10] = True
        water = ocean.copy()
        water[20:32,10:60] = True   # an estuary of 12 cells, 1.4 km
        water[50:53,10:60] = True   # a creek of three cells
        water[60:75,40:60] = True   # wide ponds without a mouth
        river = coast.channels(water,ocean)
        self.assertTrue(river[20:32,12:55].all())
        self.assertFalse(river[50:53,16:].any())
        self.assertFalse(river[60:75,13:].any())

    def test_dykes_rise_with_the_ponds_and_bridges_do_not(self):
        solid = np.zeros((20,30),bool)
        solid[:,5] = solid[:,10] = solid[:,20] = True
        pond = np.zeros_like(solid)
        pond[:,6:10] = True             # the sea lies west of 5 and east of 10
        rise = coast.dykes(solid,pond)
        self.assertTrue(rise[1:-1,[5,10]].all())
        self.assertFalse(rise[:,20].any())

    def test_embanked_land_stands_above_the_sea(self):
        from civic_geometry import tile
        # The ponds of Haiou island in the Pearl River and the polders south of Shunde.
        for lat,lon in ((22,113),(23,113),(22,112)):
            low = dem.lattice(dem.coast_bits("strait.low",b"LL01"),lon,lat)
            land = tile(lat,lon)
            self.assertGreater(int(low.sum()),100)
            # The grading of a runway may cut one sample lower.
            self.assertGreater(float((land[low]>=dem.LOWLAND).mean()),.999)
            self.assertFalse((low & dem.strait_sea(lon,lat)).any())

    def test_worldcover_rejects_one_wet_pixel_on_land(self):
        land = np.full((15,15),40,np.uint8)
        land[7,7] = 80
        idx = np.array([7])
        self.assertFalse(coast.marine_samples(land,land==80,idx,idx)[0,0])
        land[6:9,6:9] = 80
        self.assertTrue(coast.marine_samples(land,land==80,idx,idx)[0,0])
        land[7,7] = 0
        self.assertFalse(coast.marine_samples(land,land==80,idx,idx)[0,0])

    def test_address_ownership(self):
        for low,high,reverse in [(115,125,False),(21,29,True)]:
            hits = np.zeros((high-low)*dem.R+1,int)
            for start in range((low//3)*3,high,3):
                at,local = coast.index_range(low,high,start,3,reverse)
                self.assertTrue(np.all((local>=0)&(local<4500)))
                hits[at] += 1
            self.assertTrue(np.all(hits==1))

    def test_bit_offsets_and_shared_endpoints(self):
        width = (dem.EAST-dem.WEST)*dem.R+1
        data = dem.coast_bits()
        held_y,held_x = dem.shore_support()
        self.assertTrue(len(held_y)>0)
        self.assertTrue(np.all(np.diff(held_y*width+held_x)>0))
        edges = {}
        for y in range(dem.SOUTH,dem.NORTH):
            for x in range(dem.WEST,dem.EAST):
                wet = dem.strait_sea(x,y)
                for row in [0,1,5,271,582,899,900]:
                    pos = ((y-dem.SOUTH)*dem.R+row)*width+(x-dem.WEST)*dem.R+np.arange(dem.R+1)
                    expected = (data[pos//8] >> (pos%8)) & 1
                    expected[np.isin(pos,held_y*width+held_x)] = 0
                    self.assertTrue(np.array_equal(wet[row], expected))
                if x>dem.WEST:
                    self.assertTrue(np.array_equal(wet[:,0], prior))
                if y>dem.SOUTH:
                    self.assertTrue(np.array_equal(wet[0],edges[x]))
                edges[x] = wet[-1].copy()
                prior = wet[:,-1].copy()

    def test_bilinear_footing(self):
        old = np.array([[8.,3.,6.,1.]]*4)
        changed = np.array([[-6.,3.,-6.,1.]]*4)
        w = bases.weights(np.array([.3,.3,.3,.3]),np.array([.2,.2,.2,.2]))
        base = np.array([1.,5.,19.,-1.])
        keep = bases.retain(old,changed,w,base)
        self.assertTrue(np.array_equal(keep.sum(axis=1),[1,2,2,1]))
        restored = (np.where(keep,old,changed)*w).sum(axis=1)
        self.assertTrue(np.all(restored>=np.minimum((old*w).sum(axis=1),base)))
        self.assertFalse(bases.retain(old,old,w,base).any())
        self.assertFalse(bases.retain(-old,-old-1,w,base).any())


if __name__=="__main__":
    unittest.main()
