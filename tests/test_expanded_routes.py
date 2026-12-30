# SPDX-License-Identifier: GPL-3.0-or-later
"""Check public route geometry and the map perimeter independently of the UI."""
from pathlib import Path
import sys
import unittest

import numpy as np

from test_transit import chart, CITY, LIMITS

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from map_edges import parts, XMAX, YMAX


class PublicChart(unittest.TestCase):
    def test_outside_and_reentry(self):
        pieces=list(parts([(LIMITS["west"]-1.,26.),(116.,26.),(115.,31.),(118.,27.),(126.,27.)]))
        self.assertEqual(len(pieces),2)
        self.assertEqual(pieces[0][0],(LIMITS["west"],26.))
        self.assertAlmostEqual(pieces[0][-1][1],YMAX)
        self.assertAlmostEqual(pieces[1][0][1],YMAX)
        self.assertAlmostEqual(pieces[1][-1][0],XMAX)
        self.assertFalse(list(parts([(118.,32.),(121.,35.)])))

    def test_regions(self):
        cities={"Fuzhou":(119.31,26.06),"Taipei":(121.54,25.05),"Kaohsiung":(120.3,22.63),
                "Nanchang":(115.88,28.68),"Wenzhou":(120.67,28.0),"Shantou":(116.7,23.38),
                "Meizhou":(116.12,24.29),"Shangrao":(117.94,28.44),"Quzhou":(118.87,28.96)}
        if LIMITS["west"]<114.:
            cities.update(Heyuan=(114.699,23.744),HongKong=(114.18,22.32),Shenzhen=(114.06,22.55),Ganzhou=(114.94,25.84))
        for path in (CITY/"railway-map.rlm",CITY/"roads-map.rlm"):
            pages,labels=chart(path)
            self.assertGreater(len(pages),200)
            self.assertLessEqual(len(pages),20000)
            self.assertTrue(all(LIMITS["south"]<=lat<LIMITS["north"] and LIMITS["west"]<=lon<LIMITS["east"] for lat,lon,_,_ in labels))
            raw=np.concatenate(list(pages.values()))
            pts=raw.reshape(-1,2).astype(float)
            self.assertTrue(np.isfinite(pts).all())
            delta=raw[:,2:]-raw[:,:2]
            # Rail subdivision measures physical arc length. The drawing
            # plane uses a fixed 100120 m per degree only for storage.
            if path.name=="railway-map.rlm":
                lat=26.-(raw[:,1]+raw[:,3])*.5/110790.
                delta[:,0]*=111320.*np.cos(np.deg2rad(lat))/100120.
            self.assertLess(np.linalg.norm(delta,axis=1).max(),8000.1)
            self.assertGreaterEqual(pts[:,0].min(),(LIMITS["west"]-119)*100120.-.05,path.name)
            self.assertGreaterEqual(pts[:,1].min(),(26-LIMITS["north"])*110790.-.05,path.name)
            self.assertLess(pts[:,0].max(),6*100120.,path.name)
            self.assertLessEqual(pts[:,1].max(),(26-LIMITS["south"])*110790.+.05,path.name)
            print(path.name,len(pages),"pages",len(pts)//2,"segments",len(labels),"labels")
            for city,(lon,lat) in cities.items():
                center=np.array([(lon-119.)*100120.,(26.-lat)*110790.])
                count=int(np.count_nonzero(np.sum((pts-center)**2,axis=1)<15500.**2))
                self.assertGreater(count,20,(city,path.name,count))


if __name__=="__main__":
    unittest.main()
