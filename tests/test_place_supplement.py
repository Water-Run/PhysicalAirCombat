# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the separately loaded place layer and geographic alias context."""
from collections import Counter
import json
from pathlib import Path
import unittest

CITY=Path(__file__).resolve().parents[1]/"data/city"
MAP=json.loads((CITY.parent/"strait.json").read_text("utf8"))
LIMITS=MAP.get("chart_bounds_deg",MAP["bounds_deg"])


class IslandGeography(unittest.TestCase):
    def test_points(self):
        meta=json.loads((CITY/"place-supplement.json").read_text("utf8"))
        self.assertEqual(meta["format"],1)
        rows=meta["entries"]
        self.assertEqual(len(rows),len({tuple(r[1:3])for r in rows}))
        self.assertGreater(len(rows),1300)
        self.assertGreater(sum(1 for r in rows if r[4]),600)
        names={r[3] for r in rows}
        for n in ("香港島","九龍","新界","大嶼山","花蓮縣","臺東縣","屏東縣","金門縣","連江縣",
                  "綠島","蘭嶼","金門本島","烈嶼（小金門）","澎湖本島","南竿島","北竿島","鼓浪屿",
                  "海坛岛","東引島","龜山島","石垣島","西表島","波照間島","多良間島"):
            self.assertTrue(n in names,n)
        old=json.loads((CITY/"place-names.json").read_text("utf8"))
        seats={n for k,_,_,n in old if k==0}
        self.assertTrue(set(("河源市","源城区","紫金县","和平县","东源县","龙川县","连平县"))<=seats)
        counties=Counter(name for *_,name,_,kind,_ in rows if kind=="county")
        self.assertTrue(counties and max(counties.values())==1)
        self.assertFalse(set(counties)&seats)
        for rank,y,x,name,variants,kind,ref in rows:
            self.assertTrue(LIMITS["west"]<=x<LIMITS["east"] and LIMITS["south"]<=y<LIMITS["north"])
            self.assertIn(rank,(3,4,5,6))
            self.assertIn(kind,("county","district","island","islet","archipelago"))
            self.assertNotRegex(name,r"无名|無名|^未命名|[-－]\d+$|^\d+$")
            self.assertRegex(ref,r"^[nwr]\d+$")
            self.assertTrue(all(isinstance(q,str) and q for q in variants.values()))
        print(len(rows),"supplementary labels",dict(Counter(r[0]for r in rows)))


if __name__=="__main__":
    unittest.main()
