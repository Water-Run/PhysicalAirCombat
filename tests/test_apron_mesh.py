# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify the actual cooked boarding equipment around the large passenger hubs.

The graphics archives contain interleaved *arrays*, with an independent
index buffer per batch. Preserve vertex order when joining batches, since
the bound can fall between two sides of a single tyre or shoe.
"""
from pathlib import Path
import json
import sys
import unittest
import zlib

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
CITY=ROOT/"data/city"
sys.path.insert(0,str(ROOT/"tools"))
from civic_geometry import scales,surface

# Paint is part of each generated part, not a sampled output pixel.
# A box has 4 walls and a cap. A tread has n quads and an n-gon end.
PARTS={
    "aircraft tyre":("272a2a",8*5),
    "worker shoe":("2f3635",5*4),
    "vehicle tyre":("24282a",10*5),
    "cart tyre":("303234",5*4),
}


def parts(site,level):
    library="communities.lmk" if site.get("housing") else "landmarks.lmk"
    result={label:[]for label in PARTS}
    if not 0<len(site[level])<=128:raise ValueError("Runtime batch limit")
    with (CITY/library).open("rb")as file:
        for start,size,nv,ni in site[level]:
            file.seek(start)
            raw=zlib.decompress(file.read(size))
            if len(raw)!=56*nv+ni*4:raise ValueError("Batch length")
            positions=np.frombuffer(raw,"<f4",nv*3).reshape(-1,3)
            normals=np.frombuffer(raw,"<f4",nv*3,12*nv).reshape(-1,3)
            colors=np.frombuffer(raw,"<f4",nv*4,40*nv).reshape(-1,4)[:,:3]
            indices=np.frombuffer(raw,"<u4",ni,56*nv)
            if ni%3 or indices.max()>=nv:raise ValueError("Mesh index")
            if not np.isfinite(np.frombuffer(raw,"<f4",14*nv)).all():
                raise ValueError("Non-finite geometry")
            length=np.linalg.norm(normals,axis=1)
            if np.max(np.abs(length-1.))>.005:raise ValueError("Surface normal")
            rgb=np.rint(colors*255.).astype(np.uint32)
            packed=(rgb[:,0]<<16)|(rgb[:,1]<<8)|rgb[:,2]
            for label,(paint,_)in PARTS.items():
                xyz=positions[packed==int(paint,16)]
                if len(xyz):result[label].append(xyz)
    return {label:np.concatenate(values).reshape(-1,PARTS[label][1],3).astype(float)
            for label,values in result.items() if values}


class BoardingMesh(unittest.TestCase):
    def test_apron_support(self):
        sites=json.loads((CITY/"landmarks.json").read_text("utf8"))["sites"]
        cases=[s for s in sites if s["key"]in ("terminal_vhhh","terminal_zgsz")]
        self.assertEqual(len(cases),2)
        for site in cases:
            key=site["key"]
            count=len(site["boarding"])
            self.assertEqual(count,len(site["parked"]),key)
            east,north=scales(site["lat"])
            # Use the exported nose sections to select the relevant
            # ground-service vehicles. Roof parking is a different deck.
            start,n=site["solids"]
            with (CITY/"landmarks.lmk").open("rb")as file:
                file.seek(start)
                blocks=np.fromfile(file,"<f4",n*24).reshape(-1,8,3).astype(float)
            noses=np.array([blocks[i:i+8][:,[0,1,4,5]].mean(axis=(0,1))
                            for i,_ in site["parked"]])[:,[0,2]]
            high=parts(site,"high")
            low=parts(site,"low")
            self.assertEqual(set(high),set(PARTS))
            self.assertEqual(len(high["aircraft tyre"]),count*6)
            self.assertEqual(len(high["worker shoe"]),count*4)
            self.assertGreaterEqual(len(high["cart tyre"]),count*4)
            np.testing.assert_allclose(high["aircraft tyre"],low["aircraft tyre"],atol=.001)
            for label,shapes in high.items():
                # The same ACD datum is used to fit the models. The apron
                # mesh rides 87 mm above that surface to avoid z-fighting.
                floor=shapes[np.arange(len(shapes)),np.argmin(shapes[:,:,1],axis=1)]
                radius=np.linalg.norm(floor[:,None,[0,2]]-noses[None,:,:],axis=-1)
                contact=floor[radius.min(axis=1)<22.5]
                self.assertGreaterEqual(len(contact),4*count,(key,label))
                distance=[y+site["base"]-surface(site["lat"]-z/north,site["lon"]+x/east)-.087
                          for x,y,z in contact]
                error=float(np.abs(distance).max())
                self.assertLess(error,.02,(key,label))
                print(key,label,len(contact),"maximum contact gap (m)",round(error,4))


if __name__=="__main__":
    unittest.main()
