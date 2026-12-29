# SPDX-License-Identifier: GPL-3.0-or-later
"""Probe the packed vegetation exclusions at road, rail and portal shoulders."""
from functools import lru_cache
import json
from pathlib import Path
import sys
import unittest

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from road_corridors import GRID, mouths, rails, roads
from strait_pages import CITY, SOUTH, WEST, Reader


class TransportClearance(unittest.TestCase):
    def test_vegetation_pages(self):
        mask=Reader(CITY/"tree-clearance.grid")
        self.assertEqual((mask.tag,mask.divisions,mask.edge,mask.channels),(b"TF01",8,1024,1))
        read=lru_cache(maxsize=32)(mask.read)
        seen=[0,0,0]

        def check(points,region):
            # The atlas directory counts from the south. Inside one page
            # the first row is on its north side, as in civil_pages.gd.
            xy=(points.reshape(-1,2)/(GRID*[1.,-1.])+[119.-WEST,26.-SOUTH])
            x,y=np.floor(xy*(mask.divisions*mask.edge)).astype(int).T
            cells=y//mask.edge*mask.columns+x//mask.edge
            order=np.argsort(cells,kind="stable")
            for ids in np.split(order,np.flatnonzero(np.diff(cells[order]))+1):
                if not len(ids):continue
                j,i=divmod(int(cells[ids[0]]),mask.columns)
                page=read(i,j)
                self.assertIsNotNone(page,(region,i,j))
                rejected=page[mask.edge-1-y[ids]%mask.edge,x[ids]%mask.edge,0]==0
                if np.any(rejected):
                    self.fail(f"Unprotected traffic corridor in {region} at {xy[ids[rejected][0]]}")

        def shoulders(endpoints,width,region):
            axis=endpoints[:,1]-endpoints[:,0]
            length=np.maximum(np.linalg.norm(axis,axis=1),.001)
            side=axis[:,::-1]*[-1.,1.]*(.5*width/length)[:,None]
            # Sample both shoulders and the original axis, avoiding an
            # assumption that any neighbouring road has already cleared it.
            for pos in (endpoints[:,0],endpoints.mean(axis=1),endpoints[:,1]):
                check(np.stack((pos-side,pos,pos+side)),region)

        for d in json.loads((CITY/"districts.json").read_text("utf8")):
            key=d["key"]
            links=list(roads(CITY,key))
            if links:
                ends=np.concatenate([q[0] for q in links])
                shoulders(ends,np.concatenate([q[1] for q in links]),key)
                seen[0]+=len(ends)
            entries=[]
            for xy,axis,right,_,width,_,_ in mouths(CITY,key):
                entries.extend(xy+axis*t+right*side*(width*.5+1.) for t in (-30.,0.,4.) for side in (-1.,0.,1.))
                seen[1]+=1
            if entries:check(np.array(entries),key)
        for ends,width,_ in rails(CITY):
            shoulders(ends,width,"rail")
            seen[2]+=len(ends)
        print("Verified road, portal and track clearances",seen)
        report=json.loads((CITY/"transport.json").read_text("utf8"))
        self.assertGreater(seen[0],1_000_000)
        self.assertEqual(seen[1],report["road_portals"]+report["rail_portals"])
        self.assertGreater(seen[2],250_000)


if __name__=="__main__":
    unittest.main()
