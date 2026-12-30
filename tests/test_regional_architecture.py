# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the shipped landmark, plaza and large-building replacements."""
from pathlib import Path
from collections import Counter
import hashlib
import json
import math
import struct
import unittest
import zlib

import numpy as np
import shapely as sp

ROOT=Path(__file__).resolve().parents[1]
CITY=ROOT/"data/city"
SPECS=json.loads((ROOT/"tools/public_architecture.json").read_text("utf8"))["sites"]
GROUPS=json.loads((ROOT/"tools/public_complexes.json").read_text("utf8"))["items"]
BOOK=json.loads((CITY/"landmarks.json").read_text("utf8"))
SITES={r["key"]:r for r in BOOK["sites"]}


def solids(row):
    start,count=row["solids"]
    with (CITY/"landmarks.lmk").open("rb") as data:
        data.seek(start)
        return np.fromfile(data,"<f4",count*24).reshape(-1,8,3).astype(float)


def geometry(row,lod):
    points=[]
    target=CITY/("communities.lmk" if row.get("housing") else "landmarks.lmk")
    with target.open("rb") as stream:
        for pos,length,nv,ni in row[lod]:
            stream.seek(pos)
            raw=zlib.decompress(stream.read(length))
            if len(raw)!=nv*56+4*ni:raise ValueError(row["key"])
            a=np.frombuffer(raw,"<f4",nv*3).reshape(-1,3)
            points.append(a)
            if not np.isfinite(a).all():raise ValueError(row["key"])
            ids=np.frombuffer(raw,"<u4",ni,nv*56)
            if len(ids)%3 or ids.max()>=nv:raise ValueError(row["key"])
    return np.concatenate(points)


class Architecture(unittest.TestCase):
    def test_integrity(self):
        self.assertEqual(len(SITES),len(BOOK["sites"]))
        for file,key in [("landmarks.lmk","sha256"),("communities.lmk","housing_sha256")]:
            self.assertEqual(hashlib.sha256((CITY/file).read_bytes()).hexdigest(),BOOK[key])
        contacts=0
        for r in SPECS:
            key=r["key"]
            s=SITES[key]
            self.assertIn(r["osm"],s["source"])
            self.assertAlmostEqual(r["lat"],s["lat"],places=6)
            self.assertAlmostEqual(r["lon"],s["lon"],places=6)
            cells=solids(s)
            self.assertGreater(len(cells),0)
            self.assertTrue(np.isfinite(cells).all())
            contacts+=len(cells)
            top=float(cells[:,:,1].max())
            for lod in ("high","low"):
                p=geometry(s,lod)
                self.assertLessEqual(float(np.max(np.hypot(p[:,0],p[:,2]))),s["radius"]+.1,key)
                self.assertLessEqual(abs(top-float(p[:,1].max())),1.3,key)
            if r["height_source"] in ("published","osm"):
                self.assertLess(abs(top-r["height"]),1.5,key)
        print(len(SPECS),"public landmarks and",contacts,"contact cells verified")

    def test_futian_landmarks(self):
        towers=[r for r in SPECS if r["key"].startswith("shenzhen_plaza_")]
        self.assertEqual(len(towers),6)
        for tower in towers:
            self.assertEqual((tower["height"],tower["osm_height"]),(25.,20.))
            self.assertEqual(tower["height_source"],"published")
        self.assertEqual(sum(r["lon"]<114.0545 for r in towers),3)
        self.assertEqual(sum(r["lon"]>114.0545 for r in towers),3)
        exhibition=SITES["shenzhen_exhibition"]
        self.assertIn("w146862823",exhibition["source"])
        self.assertAlmostEqual(float(solids(exhibition)[:,:,1].max()),60.,delta=.3)
        # The park replaces only estimated infill and has no fictitious
        # solid floor extending over the local lakes.
        park=SITES["shenzhen_lianhua"]
        self.assertEqual(park["solids"][1],0)
        self.assertIn("w41281446",park["source"])
        self.assertGreater(len(park["clear"]),0)
        self.assertGreater(len(geometry(park,"low")),10000)

    def test_courtyards(self):
        totals=Counter()
        regions={}
        for item in GROUPS:
            key,index=item["zone"],item["index"]
            s=SITES[f"community_mass_{key}_{index}"]
            self.assertEqual(s["source_block"],[key,index])
            self.assertFalse(item["levels"] or item["tag"])
            if key not in regions:
                regions[key]=np.memmap(CITY/(key+".blocks"),dtype="<f4",offset=40,mode="r").reshape(-1,10)
            b=regions[key][index]
            self.assertEqual(b[9],0.)
            self.assertEqual(float(b[8]),item["seed"])
            self.assertAlmostEqual(float(b[4]),item["h"],delta=.006)
            self.assertIn(index,BOOK["zones"][key]["skip"])
            old=sp.Polygon(item["shell"],item.get("holes",[]))
            boxes=solids(s)
            # The first occupied floor reaches below the top of the
            # support. Ignore upper-storey setbacks and entrance awnings.
            floor=boxes[boxes[:,:,1].min(axis=1)<-3.]
            self.assertGreater(len(floor),0)
            area=sp.union_all(sp.convex_hull(sp.multipoints(floor[:,:,[0,2]])))
            self.assertLess(area.symmetric_difference(old).area,max(.6,old.area*.0002),(key,index))
            if old.area<item["w"]*item["d"]*.63:totals["open"]+=1
            if item["h"]>35.:
                self.assertLessEqual(float(boxes[:,:,1].max()),item["h"]+1.5,(key,index))
            self.assertTrue(s.get("housing",False))
            for lod in ("high","low"):self.assertGreater(len(geometry(s,lod)),3)
            totals["total"]+=1
        self.assertGreaterEqual(totals["total"],88)
        print(totals["total"],"large first floor outlines",totals["open"],"open setbacks")

    def test_below_grade_stations(self):
        refs=json.loads((ROOT/"tools/below_grade_stations.json").read_text("utf8"))["excluded"]
        rail=json.loads((CITY/"rail-clearance.json").read_text("utf8"))
        skipped=0
        retained=0
        hidden_ids=set()
        for r in refs:
            key,index=r["zone"],r["index"]
            self.assertIn(r["reason"],("underground","zero_storeys"))
            if any(record[0]==index for record in rail.get(key,{}).get("covers",[])):
                retained+=1
                continue
            with (CITY/(key+".blocks")).open("rb")as file:
                file.seek(40+index*40)
                block=struct.unpack("<10f",file.read(40))
            self.assertEqual(block[8],r["seed"])
            self.assertEqual(block[9],0.)
            self.assertIn(index,BOOK["zones"][key]["skip"])
            self.assertNotIn("regional_"+r["osm"],SITES)
            hidden_ids.add(r["osm"])
            skipped+=1
        self.assertIn("w864705250",hidden_ids)
        self.assertEqual(skipped+retained,len(refs))
        print(skipped,"underground station boxes omitted,",retained,"raised track covers retained")

    def test_aisles(self):
        for r in SPECS:
            if r["form"]!="church":continue
            row=SITES[r["key"]]
            body=solids(row)
            a=math.radians(r["yaw"])
            x=body[:,:,0]*math.cos(a)+body[:,:,2]*math.sin(a)
            z=body[:,:,2]*math.cos(a)-body[:,:,0]*math.sin(a)
            floor=body[0,:,1].max()
            # Examine a 1.25 m wide central aisle, above the floor
            # but below the roof and in front of the chancel.
            test=(np.abs(z.mean(axis=1))<.625+(z.max(axis=1)-z.min(axis=1))*.5)
            test&=(x.max(axis=1)>-.31*r["w"])&(x.min(axis=1)<.31*r["w"])
            test&=(body[:,:,1].min(axis=1)<floor+2.1)&(body[:,:,1].max(axis=1)>floor+.3)
            self.assertFalse(test.any(),r["key"])


if __name__=="__main__":
    unittest.main()
