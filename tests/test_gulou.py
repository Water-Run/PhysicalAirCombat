# SPDX-License-Identifier: GPL-3.0-or-later
"""Check local civic structures, packed exclusion indices and open grounds."""
from pathlib import Path
import json
import struct
import sys
import unittest

import numpy as np
import shapely as sp

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from civic_geometry import CITY, TRACK, scales
from civic_gulou import schools
from civic_gulou_map import GULOU
from civic_streets import local_obstacles


class GulouTests(unittest.TestCase):
    def test_sports_yards(self):
        site=schools(lambda *args:None)
        school_ids=[304538211,377236870,1346519450,1361425422,1361607475,1491323040]
        boundary=sp.union_all([sp.Polygon(GULOU[k]) for k in school_ids])
        self.assertTrue(set(school_ids).issubset(site.sources))
        buildings=[]
        for hull in site.blocks:
            footprint=sp.MultiPoint([(x,z) for x,y,z in hull]).convex_hull
            # A basketball hoop or goal post is not a teaching wing.
            if footprint.area>1.:
                buildings.append(footprint)
        buildings=sp.union_all(buildings)
        # A running track includes nested stripes. Compare only each
        # exterior sports polygon, not the markings inside the same pitch.
        fields=[shape for _,shape,_,mode,_,_ in site.pavement if mode==TRACK]
        fields.sort(key=sp.area,reverse=True)
        seen=[]
        for field in fields:
            if any(q.covers(field) for q in seen):continue
            self.assertLess(field.difference(boundary).area,.03)
            self.assertLess(field.intersection(buildings).area,.03)
            for other in seen:self.assertLess(other.intersection(field).area,.03)
            seen.append(field)
        self.assertEqual(len(seen),12)

    def test_road_clearance(self):
        # Project packed grade-level solids onto the source carriageways.
        # The upper canopies and concourses legitimately straddle tracks.
        book=json.loads((CITY/"landmarks.json").read_text("utf8"))
        rail={"fuzhou_south","xiamen_station","xiamen_north"}
        seen=set()
        with (CITY/"landmarks.lmk").open("rb") as stream:
            for site in book["sites"]:
                key=site["key"]
                if key not in rail and key!="sanfang" and not key.startswith("gulou_"):continue
                seen.add(key)
                roads,_=local_obstacles(site["lat"],site["lon"],715 if key in rail else 980)
                self.assertGreater(roads.area,100.)
                start,count=site["solids"]
                stream.seek(start)
                hulls=np.fromfile(stream,"<f4",count*24).reshape(-1,8,3)
                for hull in hulls:
                    if hull[:,1].min()>3.:continue
                    plan=sp.MultiPoint(hull[:,[0,2]]).convex_hull
                    if not roads.intersects(plan):continue
                    self.assertLess(plan.intersection(roads).area,.25,(key,plan.bounds))
        self.assertTrue(rail.issubset(seen))

    def test_lulei(self):
        # Compare the authored ground plan with every measured source part,
        # including the nested shafts rising through retail podiums.
        data=json.loads((ROOT/"tools"/"lulei.json").read_text("utf8"))
        record=json.loads((CITY/"landmarks.json").read_text("utf8"))
        site=next(q for q in record["sites"] if q["key"]=="lulei")
        self.assertEqual((site["lat"],site["lon"]),(data["lat"],data["lon"]))
        source=set(site["source"])
        with (CITY/"landmarks.lmk").open("rb") as stream:
            start,count=site["solids"]
            stream.seek(start)
            corners=np.fromfile(stream,"<f4",count*24).reshape(-1,8,3)
        plans=sp.convex_hull(sp.multipoints(corners[:,:,[0,2]].astype(float)))
        footprints=sp.union_all(plans,grid_size=.005)
        ways=set()
        for parcel in data["parcels"]:
            self.assertIn(parcel["way"],source)
            if parcel["use"]=="construction":
                self.assertFalse(parcel["parts"])
            for part in parcel["parts"]:
                self.assertIn(part["way"],source)
                self.assertNotIn(part["way"],ways)
                ways.add(part["way"])
                poly=sp.make_valid(sp.Polygon(part["vertices"]))
                self.assertGreater(poly.intersection(footprints).area/poly.area,.91,part["way"])
        self.assertEqual(len(ways),113)
        for river in data["rivers"]:self.assertIn(river["way"],source)

    def test_no_random_infill(self):
        with (CITY/"fuzhou.blocks").open("rb") as stream:
            _,n,lon,lat,dx,dz=struct.unpack("<4sI4d",stream.read(40))
            rows=np.fromfile(stream,"<f4",n*10).reshape(-1,10)
        book=json.loads((CITY/"landmarks.json").read_text("utf8"))
        zone=book["zones"]["fuzhou"]
        self.assertEqual(zone["count"],n)
        visible=rows[:,9]==1
        visible[zone["skip"]]=False
        lon_geo=rows[visible,0].astype(float)/dx+lon
        lat_geo=lat-rows[visible,1].astype(float)/dz
        names=set()
        for site in book["sites"]:
            key=site["key"]
            if key not in ("sanfang","lulei") and not key.startswith("gulou_"):continue
            names.add(key)
            east,north=scales(site["lat"])
            x=(lon_geo-site["lon"])*east
            z=(site["lat"]-lat_geo)*north
            for record in site["clear"]:
                area=sp.Polygon(record)
                self.assertFalse(sp.contains_xy(area,x,z).any(),key)
        self.assertTrue({"sanfang","gulou_schools","gulou_hospitals","gulou_dongjiekou",
                         "gulou_riverside"}.issubset(names))


if __name__=="__main__":
    unittest.main()
