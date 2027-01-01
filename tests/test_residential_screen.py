# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the Tainan estimate ledger against the deployed walls and contacts."""
import csv
import json
import math
from pathlib import Path
import struct
import sys
import unittest
import zlib

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from residential_screen import read,origin
import street_pages
CITY=ROOT/"data/city"
PROOF=read(ROOT/"tools/tainan_homes.json")


class Tainan(unittest.TestCase):
    def test_sample_and_roofs(self):
        key=PROOF["sector"]
        self.assertIn(PROOF["sha256"]+"  "+PROOF["source"],(CITY/"source.sha256").read_text("ascii"))
        with (CITY/(key+".blocks")).open("rb")as file:
            label,n,x,z,east,north=struct.unpack("<4sI4d",file.read(40))
            rows=np.fromfile(file,"<f4").reshape(-1,10)
        self.assertEqual(label,b"BL01")
        self.assertEqual(len(rows),n)
        a,b=origin()
        offsets=rows[:,:2].astype(float)-[(a-x)*east,(z-b)*north]
        distance=np.linalg.norm(offsets,axis=1)
        controls={}
        control_source={}
        sources=set()
        for i,osm,floors in PROOF["controls"]:
            self.assertNotIn(i,controls)
            # An OSM multipolygon can contain multiple separate houses.
            # Control rows are distinct and each fit uses one per grid cell.
            controls[i]=floors
            control_source[i]=osm
            sources.add(osm)
            self.assertTrue(299.9<=distance[i]<=1650.1)
            self.assertAlmostEqual(float(rows[i,4]),2.8+floors*3.08,delta=.002)
        self.assertGreaterEqual(len(controls),30)
        cells=np.floor(offsets/80.).astype(int)
        self.assertEqual(len({tuple(cells[i]) for i in controls}),PROOF["blocks"])
        expected={}
        ids=set()
        for i,osm,old,now,neighbours in PROOF["estimates"]:
            self.assertNotIn(osm,sources)
            self.assertNotIn(i,ids)
            sources.add(osm)
            ids.add(i)
            self.assertGreaterEqual(len(neighbours),6)
            self.assertEqual(len(neighbours),len({tuple(cells[j])for j in neighbours}))
            self.assertTrue(set(neighbours).issubset(controls))
            self.assertEqual(len(neighbours),len({control_source[j]for j in neighbours}))
            self.assertLess(distance[i],230.1)
            row=rows[i].astype(float)
            self.assertEqual(row[9],0.)
            width=np.sort(row[[3,5]])
            self.assertLess(width[0],9.)
            self.assertLess(float(width.prod()),150.)
            shape=np.sort(rows[neighbours][:,[3,5]].astype(float),axis=1)
            score=np.sum(np.log(shape/width)**2,axis=1)
            levels=[controls[j] for j in neighbours]
            self.assertGreater(old,max(max(levels),2.*np.median(levels)))
            self.assertEqual(round(float(np.average(levels,weights=1./(.01+score)))),now)
            self.assertAlmostEqual(row[4],round(2.8+3.08*now,2),delta=.002)
            token=(math.floor(row[0]/2000.),math.floor(row[1]/2000.),row[8])
            self.assertNotIn(token,expected)
            expected[token]=(row[2],row[4])
        self.assertEqual(len(expected),len(PROOF["estimates"]))
        self.assertGreater(len(expected),0)
        # Each rendered side must rise from the original foundation to
        # the collision top. Check the vertical UV as well as the roof.
        tested=0
        with street_pages.open_pages(CITY/(key+".walls")) as file:
            mark,pages=struct.unpack("<4sI",file.read(8))
            self.assertEqual(mark,b"WL01")
            for _ in range(pages):
                u,v,nv,ni,raw,size=struct.unpack("<ii4I",file.read(24))
                packed=file.read(size)
                targets=[k for k in expected if k[:2]==(u,v)]
                if not targets:continue
                data=zlib.decompress(packed)
                self.assertEqual(len(data),raw)
                points=np.frombuffer(data,"<f4",nv*3).reshape(-1,3)
                normal=np.frombuffer(data,"<f4",nv*3,12*nv).reshape(-1,3)
                uv=np.frombuffer(data,"<f4",nv*2,24*nv).reshape(-1,2)
                seed=np.frombuffer(data,"<f4",nv*2,32*nv).reshape(-1,2)[:,1]
                for item in targets:
                    floor,height=expected.pop(item)
                    mask=seed==item[2]
                    top=mask&(points[:,1]>floor)
                    wall=top&(normal[:,1]<.5)
                    self.assertTrue(wall.any()and (top&~wall).any()and (mask&~top).any())
                    np.testing.assert_allclose(points[top,1],floor+height,atol=.002,rtol=0)
                    np.testing.assert_allclose(points[mask&~top,1],floor-3.7,atol=.002,rtol=0)
                    np.testing.assert_allclose(uv[wall,1],height,atol=.002,rtol=0)
                    tested+=int(top.sum())
        self.assertFalse(expected)
        # Validate the relevant full-resolution sector screen against
        # the current records without fetching fresh OpenStreetMap data.
        w,h,d=rows[:,3],rows[:,4],rows[:,5]
        levels=(h-1.4)/3.14
        suspect=(rows[:,9]==0)&(np.abs(levels-np.rint(levels))<.0003)
        suspect&=(h>=35.)&(w*d<150.)&(np.minimum(w,d)<9.)&(h>4.5*np.minimum(w,d))
        with (ROOT/"docs/scenery30-height-screen.csv").open(encoding="utf8") as file:
            record=next(r for r in csv.DictReader(file)if r["sector"]==key)
        self.assertEqual(int(suspect.sum()),int(record["unverified_candidates"]))
        print(key,len(ids),"changed estimates",len(controls),"controls",tested,"top vertices")


if __name__=="__main__":unittest.main()
