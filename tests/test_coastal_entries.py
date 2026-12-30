# SPDX-License-Identifier: GPL-3.0-or-later
"""Probe the installed artificial islands and both layers of the road approaches."""
import json
import math
from pathlib import Path
import struct
import sys
import unittest

import numpy as np
import shapely as sp

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from civic_geometry import scales
from coastal_entries import (
    METRES,ORIGIN,axis,dry_streams,elevation,grades,islands_at,land_roads,read,
)
CITY=ROOT/"data/city"
AREAS=read(ROOT/"tools/coastal_entries.json")["sites"]


class Entries(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pages=dry_streams(CITY/"islets.shore")
        cls.posts=grades(CITY/"shore-grades.bin")
        cls.sites={v["key"]:v for v in read(CITY/"landmarks.json")["sites"]}

    def test_supported_road_edges(self):
        centres=vertices=0
        for site in AREAS:
            shape,_,offset,paths=land_roads(CITY,site)
            edges=np.concatenate([sp.get_coordinates(q)[:-1]for q in paths])
            middles=np.array([q.centroid.coords[0]for q in paths])
            for points in (edges,middles):
                inside=points[sp.contains_xy(shape,*points.T)]
                ll=(inside+offset)/METRES+ORIGIN
                foundation=islands_at(ll,self.pages)
                self.assertGreater(float(foundation.min()),0.,site["site"])
                # 66 mm is the existing wear layer. The shore must not
                # overtop a ground lane even where its vertex has no DEM.
                self.assertLessEqual(float(foundation.max()),.066,site["site"])
                if points is edges:vertices+=len(ll)
                else:centres+=len(ll)
        self.assertGreater(centres,100)
        print(centres,"lane centres and",vertices,"lane vertices supported")

    def test_span_clearance(self):
        count=0
        areas=[sp.Polygon(s["outline"])for s in AREAS]
        extent=sp.union_all(areas)
        for r in read(CITY/"districts.json"):
            if not extent.intersects(sp.box(r["lon"]-r["width"]/190000.,r["lat"]-r["height"]/210000.,
                                            r["lon"]+r["width"]/190000.,r["lat"]+r["height"]/210000.)):
                continue
            key=r["key"]
            with (CITY/(key+".blocks")).open("rb")as source:
                _,_,lon,lat,e,n=struct.unpack("<4sI4d",source.read(40))
            raw=np.fromfile(CITY/(key+".spans"),"<f4",offset=8).reshape(-1,25)
            spans=raw[:,:24].reshape(-1,8,3).astype(float)
            keep=sp.contains_xy(extent,lon+spans[:,:,0].mean(axis=1)/e,
                                lat-spans[:,:,2].mean(axis=1)/n)
            if not keep.any():continue
            s=spans[keep]
            samples=np.concatenate([
                (1.-t)*((1.-r)*s[:,0]+r*s[:,1])+t*((1.-r)*s[:,4]+r*s[:,5])
                for t in (0.,.25,.5,.75,1.)for r in (.05,.5,.95)])
            ll=samples[:,[0,2]]/[e,-n]+[lon,lat]
            floor=np.maximum(elevation(ll,self.posts),islands_at(ll,self.pages))
            self.assertGreaterEqual(float(np.min(samples[:,1]+.066-floor)),-.002,key)
            count+=len(ll)
        self.assertGreater(count,1000)
        print(count,"samples on the shared SP01 upper surface")

    def test_open_inlets(self):
        seen=set()
        with (CITY/"landmarks.lmk").open("rb")as file:
            for site in AREAS:
                self.assertEqual(len(site["entries"]),6 if site["site"]=="east" else 2)
                for record in site["entries"]:
                    key="shore_entry_"+str(record["tunnel"])
                    arch=self.sites[key]
                    self.assertNotIn(key,seen)
                    seen.add(key)
                    for original in (record["tunnel"],record["road"],site["coast"]):
                        self.assertIn("w"+str(original),arch["source"])
                    x,y=record["point"]
                    self.assertAlmostEqual(x,arch["lon"],places=7)
                    self.assertAlmostEqual(y,arch["lat"],places=7)
                    base=arch["base"]
                    heights=np.array([[x,y]])
                    surface=max(float(elevation(heights,self.posts)[0]),float(islands_at(heights,self.pages)[0]))
                    self.assertGreater(surface,0.,key)
                    self.assertAlmostEqual(base,surface,delta=.01,msg=key)
                    start,n=arch["solids"]
                    file.seek(start)
                    boxes=np.fromfile(file,"<f4",n*24).reshape(-1,8,3).astype(float)
                    self.assertTrue(np.isfinite(boxes).all())
                    a,b=axis(record)
                    u=boxes[:,:,0]*a-boxes[:,:,2]*b
                    v=boxes[:,:,0]*b+boxes[:,:,2]*a
                    low,high=boxes[:,:,1].min(axis=1),boxes[:,:,1].max(axis=1)
                    # The lane under the lintel stays empty, with a real
                    # support on each side and a solid crossbeam overhead.
                    middle=(u.max(axis=1)>0.)&(u.min(axis=1)<11.)
                    crosses=(v.min(axis=1)<record["width"]*.5)&(v.max(axis=1)>-record["width"]*.5)
                    self.assertFalse((middle&crosses&(low<4.8)&(high>.15)).any(),key)
                    self.assertTrue((middle&crosses&(low>=4.8)&(high>5.5)).any(),key)
                    for side in [-1.,1.]:
                        flank=middle&((v*side).min(axis=1)>record["width"]*.5)
                        self.assertTrue((flank&(low<0.)&(high>5.)).any(),key)
                    self.assertTrue(arch["high"] and arch["low"])
        self.assertEqual(len(seen),8)


if __name__=="__main__":
    unittest.main()
