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
    def test_runways(self):
        """No tree on a runway or on the first 500 m beyond either end."""
        mask=Reader(CITY/"tree-clearance.grid")
        read=lru_cache(maxsize=32)(mask.read)
        fields=json.loads((ROOT/"data/airfields.json").read_text("utf8"))
        self.assertGreater(len(fields),50)
        for f in fields:
            a=np.radians(f["heading"])
            along,across=(v.ravel() for v in np.meshgrid(np.arange(-500.,f["length"]+501.,20.),np.arange(-35.,36.,10.)))
            lat=f["lat"]+(along*np.cos(a)-across*np.sin(a))/110790.
            lon=f["lon"]+(along*np.sin(a)+across*np.cos(a))/(111320.*np.cos(np.radians(f["lat"])))
            x,y=(np.floor(v*mask.divisions*mask.edge).astype(int) for v in (lon-WEST,lat-SOUTH))
            for i,j in sorted(set(zip(x//mask.edge,y//mask.edge))):
                page=read(int(i),int(j))
                self.assertIsNotNone(page,(f["id"],f["end"]))
                here=(x//mask.edge==i)&(y//mask.edge==j)
                self.assertTrue(np.all(page[mask.edge-1-y[here]%mask.edge,x[here]%mask.edge,0]),(f["id"],f["end"]))

    def test_vegetation_pages(self):
        mask=Reader(CITY/"tree-clearance.grid")
        self.assertEqual((mask.tag,mask.divisions,mask.edge,mask.channels),(b"TF01",8,1024,1))
        read=lru_cache(maxsize=32)(mask.read)
        seen=[0,0,0]
        # Routes are clipped at the chart limits, so the outer shoulder of a
        # road along the edge lies on the far side of it. Nothing is stored or
        # planted there. A shoulder may be out by half the width of its road.
        # An axis, or anything further away, is still a failure.
        limits=np.array([mask.columns,mask.rows])*mask.edge
        beyond=[0,0.]

        def check(points,region,reach):
            # The atlas directory counts from the south. Inside one page
            # the first row is on its north side, as in civil_pages.gd.
            xy=(points.reshape(-1,2)/(GRID*[1.,-1.])+[119.-WEST,26.-SOUTH])
            cell=np.floor(xy*(mask.divisions*mask.edge)).astype(int)
            out=((cell<0)|(cell>=limits)).any(axis=1)
            if out.any():
                size=limits/(mask.divisions*mask.edge)
                past=np.maximum(np.maximum(-xy[out],xy[out]-size),0.)*np.abs(GRID)
                past=np.linalg.norm(past,axis=1)
                allowed=np.broadcast_to(reach,points.shape[:-1]).reshape(-1)[out]
                if np.any(past>allowed+.05):
                    self.fail(f"Traffic corridor in {region} runs {past.max():.2f} m beyond the atlas")
                beyond[0]+=int(out.sum())
                beyond[1]=max(beyond[1],float(past.max()))
                xy,cell=xy[~out],cell[~out]
            x,y=cell.T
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
                half=.5*np.broadcast_to(width,len(pos))
                check(np.stack((pos-side,pos,pos+side)),region,np.stack((half,0.*half,half)))

        for d in json.loads((CITY/"districts.json").read_text("utf8")):
            key=d["key"]
            links=list(roads(CITY,key))
            if links:
                ends=np.concatenate([q[0] for q in links])
                shoulders(ends,np.concatenate([q[1] for q in links]),key)
                seen[0]+=len(ends)
            entries,spread=[],[]
            for xy,axis,right,_,width,_,_ in mouths(CITY,key):
                entries.extend(xy+axis*t+right*side*(width*.5+1.) for t in (-30.,0.,4.) for side in (-1.,0.,1.))
                spread.extend([30.+width*.5+1.]*9)
                seen[1]+=1
            if entries:check(np.array(entries),key,np.array(spread))
        for ends,width,_ in rails(CITY):
            shoulders(ends,width,"rail")
            seen[2]+=len(ends)
        print("Verified road, portal and track clearances",seen)
        print("Shoulder samples beyond the atlas",beyond[0],"furthest %.2f m"%beyond[1])
        report=json.loads((CITY/"transport.json").read_text("utf8"))
        self.assertGreater(seen[0],1_000_000)
        self.assertEqual(seen[1],report["road_portals"]+report["rail_portals"])
        self.assertGreater(seen[2],250_000)


if __name__=="__main__":
    unittest.main()
