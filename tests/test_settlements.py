# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify levels of detail, mounted obstacle data and terrain masks agree."""
from collections import Counter
from pathlib import Path
import json,struct,sys,unittest
import numpy as np

ROOT=Path(__file__).resolve().parents[1]
CITY=ROOT/"data/city"
sys.path.insert(0,str(ROOT/"tools"))

class Districts(unittest.TestCase):
    def test_density(self):
        summary=Counter()
        for record in json.loads((CITY/"districts.json").read_text("utf8")):
            key=record["key"]
            report=json.loads((CITY/(key+".json")).read_text("utf8"))
            census=report["settlements"]
            self.assertEqual(census.pop("model"),"settlement-2")
            summary.update(census)
            data=CITY/(key+".blocks")
            with data.open("rb") as stream:
                magic,n,*_=struct.unpack("<4sI4d",stream.read(40))
                rows=np.fromfile(stream,dtype="<f4").reshape(-1,10)
            self.assertEqual((magic,n,len(rows)),(b"BL01",record["boxes"],record["boxes"]))
            self.assertEqual(int((rows[:,9]==1).sum()),record["infill"])
            self.assertEqual(sum(census.values()),record["infill"])
            summary["mapped"]+=record["buildings"]
            index=(CITY/(key+".cells")).read_bytes()
            sig,size,count=struct.unpack_from("<4sII",index)
            self.assertEqual(sig,b"CX01")
            self.assertEqual(len(index),12+count*28)
            end=0
            for u,v,t,offset,number,h,radius in struct.iter_unpack("<iiiIIff",index[12:]):
                self.assertEqual(offset,end)
                self.assertGreater(number,0)
                end=offset+number
            self.assertEqual(end,n)
        self.assertGreater(summary["mapped"],0)
        self.assertGreater(summary["urban"],summary["suburbs"])
        self.assertGreater(summary["suburbs"],summary["hills"])
        print(summary)
    @unittest.skipUnless((ROOT/"local/cache/N24E117-map.npy").exists(),"Bake cache optional")
    def test_only_eligible_neighborhoods(self):
        from filter_estates import refine
        for r in json.loads((CITY/"districts.json").read_text("utf8")):
            with (CITY/(r["key"]+".blocks")).open("rb") as stream:
                _,_,*origin=struct.unpack("<4sI4d",stream.read(40))
                rows=np.fromfile(stream,dtype="<f4").reshape(-1,10)
            stats={}
            kept=refine(rows.copy(),*origin,stats)
            self.assertTrue(np.array_equal(rows,kept),r["key"])

if __name__=="__main__":unittest.main()
