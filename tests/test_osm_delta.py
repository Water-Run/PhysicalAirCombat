# SPDX-License-Identifier: GPL-3.0-or-later
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
import osm_delta as delta


def sample(out):
    def building(n,x,levels=4,rotated=False):
        y=25.986
        ring=[[x,y],[x+.00043,y],[x+.00043,y+.0002],[x,y+.0002]]
        if rotated:ring=ring[1:]+ring[:1]
        return dict(type="Feature",id="w"+str(n),geometry=dict(type="Polygon",coordinates=[ring+[ring[0]]]),
            properties={"building":"apartments","building:levels":str(levels),"name":"楼栋 "+str(n)})
    before=[building(1,119.376),building(2,119.377),building(3,119.378),
            building(4,119.379),building(6,119.38)]
    after=[building(1,119.376,rotated=True),building(2,119.377,21),building(3,119.3781),
           building(5,119.3796),building(6,119.38015,7)]
    after[3]["properties"]["name"]="</script><script>bad()</script>"
    for key,features in (("a",before),("b",after)):
        src=out/(key+".geojson")
        src.write_text(delta.pack({"type":"FeatureCollection","features":features}),"utf8")
        delta.index(src,out/(key+".sqlite"),"fixture")
    return delta.compare(out/"a.sqlite",out/"b.sqlite",out/"change")


class MapDelta(unittest.TestCase):
    def test_changes(self):
        with tempfile.TemporaryDirectory() as folder:
            out=Path(folder)
            report=sample(out)
            self.assertEqual(report["total"],5)
            self.assertEqual(report["changes"],{k:1 for k in ["tags","new","removed","geometry","both"]})
            self.assertTrue(report["districts"])
            self.assertTrue(report["pages_1_8_degree"])
            self.assertNotIn("</script><script>bad",(out/"change/index.html").read_text("utf8"))
            for key in ("before","after"):
                got=json.loads((out/f"change/{key}.geojson").read_text("utf8"))
                self.assertEqual(len(got["features"]),4)
            same=delta.compare(out/"a.sqlite",out/"a.sqlite",out/"same")
            self.assertFalse(same["changes"])
            delta.index(out/"b.geojson",out/"other.sqlite","elsewhere")
            with self.assertRaises(ValueError):
                delta.compare(out/"a.sqlite",out/"other.sqlite",out/"wrong")
            small=delta.compare(out/"a.sqlite",out/"b.sqlite",out/"clip",
                                (119.37801,25.9860,119.37805,25.9861))
            self.assertEqual(small["changes"],{"geometry":1})

    def test_seams(self):
        a=delta.Coverage()
        _,pages=a.affected((119.12499,26.12499,119.12501,26.12501))
        self.assertEqual(len(pages),4)
        self.assertEqual(len(a.districts),len(json.loads((ROOT/"data/city/districts.json").read_text("utf8"))))


if __name__=="__main__":unittest.main()
