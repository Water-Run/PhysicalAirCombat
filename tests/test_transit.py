# SPDX-License-Identifier: GPL-3.0-or-later
"""Inspect the same transit files used by the client and the C++ scene."""
from collections import Counter
import json
from pathlib import Path
import struct
import sys
import unittest

import numpy as np

CITY = Path(__file__).resolve().parents[1]/"data/city"
MAP = json.loads((CITY.parent/"strait.json").read_text("utf8"))
LIMITS = MAP.get("chart_bounds_deg",MAP["bounds_deg"])
sys.path.insert(0,str(CITY.parents[1]/"tools"))
import shards


def rail_cells():
    with shards.stream(CITY,"railways.rls") as stream:
        tag,n = struct.unpack("<4sI",stream.read(8))
        if tag != b"RR02" or not 0 < n <= 120000:
            raise ValueError("Invalid rail directory")
        for _ in range(n):
            x,y,code,count = struct.unpack("<iiII",stream.read(16))
            if not 0 < count <= 250000:
                raise ValueError("Invalid rail page")
            rows = np.fromfile(stream,"<f4",count*16).reshape(count,16)
            yield x,y,code,rows
        if stream.read(1):
            raise ValueError("Trailing rail geometry")


def chart(path):
    pages = {}
    with path.open("rb") as stream:
        tag,n = struct.unpack("<4sI",stream.read(8))
        if tag != b"RM02" or not 0 < n <= 20000:
            raise ValueError("Invalid chart directory")
        for _ in range(n):
            x,z,code,count = struct.unpack("<iiII",stream.read(16))
            if code >= 12 or not 0 < count <= 250000 or (x,z,code) in pages:
                raise ValueError("Invalid chart key")
            rows = np.fromfile(stream,"<f4",count*4).reshape(count,4)
            if not np.isfinite(rows).all():
                raise ValueError("Invalid chart coordinates")
            pages[x,z,code] = rows
        size, = struct.unpack("<I",stream.read(4))
        labels = json.loads(stream.read(size))
        if stream.read(1):
            raise ValueError("Trailing chart data")
    return pages,labels


class Railways(unittest.TestCase):
    def test_actually_loaded(self):
        report=json.loads((CITY/"railways.json").read_text("utf8"))
        counts=Counter()
        profiles=set()
        gauges=set()
        services=set()
        lengths=Counter()
        for x,z,code,r in rail_cells():
            kind=code&7
            self.assertLessEqual(kind,4)
            self.assertTrue(np.isfinite(r).all())
            self.assertLess(np.abs(r[:,[3,11]]).max(),2050.)
            counts[str(kind)]+=len(r)
            if kind>=2:
                self.assertEqual(code,kind)
                continue
            main,inner=(code>>8)&4095,code>>20
            self.assertGreaterEqual(main,450)
            self.assertLessEqual(main,2000)
            self.assertLess(inner,main)
            if inner:self.assertGreaterEqual(inner,450)
            gauges.add((main,inner))
            family=(code>>3)&3
            profiles.add(code)
            services.add((family,kind))
            # Same projected metres and physical chord length as in the baker.
            lat=26.-((z+.5)*4000.+r[:,11]+.5*r[:,10])/110790.
            dx=r[:,2]*(111320./100120.)*np.cos(np.deg2rad(lat))
            d=np.hypot(dx,r[:,10])
            self.assertLessEqual(float(d.max()),38.01)
            self.assertGreater(float(d.min()),.01)
            lengths[kind]+=float(d.sum(dtype=float))
            if kind==0:
                np.testing.assert_allclose(r[:,12],.22,rtol=1e-5)
                np.testing.assert_allclose(np.abs(r[:,13]),.22,rtol=1e-5)
        self.assertEqual(dict(counts),report["instances"])
        required={(545,0),(762,0),(1067,0),(1372,0),(1435,0),(1880,0),(1067,762)}
        if LIMITS["west"]<114.:required.add((1432,0))
        self.assertTrue(required.issubset(gauges),required-gauges)
        self.assertTrue(all(450<=g<=2000 and (inner==0 or 450<=inner<g) for g,inner in gauges))
        self.assertEqual(services,{(service,mode) for service in range(3) for mode in range(2)})
        self.assertGreaterEqual(len(profiles),12)
        self.assertAlmostEqual(lengths[0],report["land_m"],delta=2.)
        self.assertAlmostEqual(lengths[1],report["bridge_m"],delta=2.)

    def test_chart(self):
        report=json.loads((CITY/"railways.json").read_text("utf8"))
        pages,labels=chart(CITY/"railway-map.rlm")
        self.assertEqual(len(labels),report["station_labels"])
        self.assertEqual(sum(bool(mask&2) for _,_,_,mask in labels),report["urban_labels"])
        self.assertEqual(sum(bool(mask&4) for _,_,_,mask in labels),report["highspeed_labels"])
        self.assertTrue(all(LIMITS["south"]<=lat<LIMITS["north"] and LIMITS["west"]<=lon<LIMITS["east"] and name and 0<mask<8
                            for lat,lon,name,mask in labels))
        kinds=Counter()
        for (_,_,code),rows in pages.items():
            kinds[code]+=len(rows)
        self.assertTrue(all(kinds[i]>0 for i in (0,1,2,4,5,6,7,8,9,10)))
        self.assertGreater(report["raised_platforms"],0)
        self.assertGreater(report["unknown_subway_m"],0)

    def test_clearance(self):
        counts=json.loads((CITY/"railways.json").read_text("utf8"))
        records=json.loads((CITY/"rail-clearance.json").read_text("utf8"))
        size=0
        for key,rule in records.items():
            with (CITY/(key+".blocks")).open("rb") as stream:
                tag,n,*_=struct.unpack("<4sI4d",stream.read(40))
                self.assertEqual((tag,n),(b"BL01",rule["count"]))
                flags=np.fromfile(stream,"<f4",count=n*10).reshape(n,10)[:,9]
            self.assertEqual(sorted(set(rule["skip"])),rule["skip"])
            self.assertTrue((flags[rule["skip"]]==1.).all(),key)
            for i,seed,top,x,y in rule.get("covers",[]):
                self.assertEqual(flags[i],0.,key)
                self.assertTrue(np.isfinite([seed,top,x,y]).all())
            size+=len(rule["skip"])
        self.assertEqual(size,counts["excluded_infill"])


class Roads(unittest.TestCase):
    def test_routes(self):
        pages,labels=chart(CITY/"roads-map.rlm")
        self.assertEqual({c for x,y,c in pages},{0,1,2,4,5,6,8,9,10})
        report=json.loads((CITY/"transport.json").read_text("utf8"))
        self.assertEqual(report["labels"],len(labels))
        self.assertGreater(sum(1 for q in labels if q[3]&4),40)
        self.assertEqual(report["flat_segments"]+report["bridge_segments"],
                         report["total_segments"]+report["excluded_segments"])
        self.assertGreater(report["bridge_seams"],500)
        self.assertGreater(report["bus_seams"],0)
        self.assertGreater(report["road_portals"],0)
        self.assertGreater(report["rail_portals"],0)
        self.assertGreater(report["raised_bus_platforms"],0)

    def test_portals_and_platforms(self):
        report=json.loads((CITY/"transport.json").read_text("utf8"))
        records=json.loads((CITY/"districts.json").read_text("utf8"))
        portals=platforms=canopies=0
        for record in records:
            with (CITY/(record["key"]+".blocks")).open("rb") as f:
                f.seek(40)
                values=np.fromfile(f,"<f4").reshape(-1,10)
            frame=values[values[:,7]==6.]
            self.assertEqual(len(frame)%7,0)
            self.assertTrue(np.all(frame[:,9]==3.))
            portals+=len(frame)//7
            platforms+=int(np.sum(values[:,7]==7.))
            canopies+=int(np.sum((values[:,7]==8.) & (values[:,5]>2.)))
        self.assertEqual(portals,report["rail_portals"]+report["road_portals"])
        self.assertEqual(platforms,report["bus_platforms"])
        self.assertEqual(platforms,canopies)


if __name__=="__main__":
    unittest.main()
