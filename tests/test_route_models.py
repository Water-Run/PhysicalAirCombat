# SPDX-License-Identifier: GPL-3.0-or-later
"""Separate the route inventory, exporter output and simulated registrations."""
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import numpy as np

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
import route_models as audit


class Routes(unittest.TestCase):
    def test_rounds(self):
        self.assertEqual(len(audit.ROUTES),6)
        self.assertEqual(len(audit.MODELS),6)
        for number in (3,4,5):
            pair=[r for r in audit.ROUTES if r["round"]==number]
            self.assertEqual(sorted(r["pilot"] for r in pair),[False,True])
        keys=audit.requested(audit.ROUTES)
        self.assertEqual(len(keys),9)
        self.assertNotIn("Mirage-2000C",keys)
        self.assertNotIn("Tu-144D",keys)
        self.assertNotIn("H-6K",keys)
        for key in ("J-10A","B-52H"):
            record=audit.assess(ROOT,audit.MODELS[key],ROOT/"local/bake")
            self.assertTrue(record["profile"] and record["flight_xml"])
            self.assertEqual(record["issues"],[])

    def test_dimensions(self):
        # A transformed tetrahedron and a much larger internal control.
        with TemporaryDirectory() as directory:
            where=Path(directory)
            v=np.zeros((4,11),"<f4")
            v[1,0],v[2,1],v[3,2]=3.,4.,5.
            faces=np.asarray([0,1,2,1,2,3,2,3,0,3,0,1],"<u4")
            (where/"sample.bin").write_bytes(v.tobytes()+faces.tobytes())
            node=dict(part=0,props={},absolute=[0.,0.,-1.,0.,1.,0.,1.,0.,0.,9.,7.,2.],
                      mesh=[0,4,v.nbytes,12])
            internal={**node,"props":{"inside_part":True},"absolute":[100.,0.,0.,0.,100.,0.,0.,0.,100.,0.,0.,0.]}
            record=dict(format=1,key="sample",nodes=[node,internal])
            (where/"sample.json").write_text(json.dumps(record))
            result=audit.mesh(where,"sample")
            self.assertEqual(result["dimensions_m"],[3.,5.,4.])
            self.assertEqual(result["meshes"],1)
            faces[0]=4
            (where/"sample.bin").write_bytes(v.tobytes()+faces.tobytes())
            with self.assertRaises(ValueError):audit.mesh(where,"sample")

    def test_exporter_can_exit_without_a_fresh_asset(self):
        with TemporaryDirectory() as directory:
            root=Path(directory)
            bake=root/"local/bake"
            bake.mkdir(parents=True)
            (bake/"J-10A.json").write_text("{}")
            with patch("route_models.subprocess.run"):
                self.assertEqual(audit.fresh_export(root,["J-10A"]),["J-10A.bin","J-10A.json"])
            with self.assertRaises(ValueError):audit.mesh(bake,"J-10A")

    def test_vertical_and_twin_layouts_are_distinct(self):
        pair={"engine_count":2,"engines":[{"point":[1.,-2.,0.]},{"point":[1.,2.,0.]}]}
        stack={"engine_count":2,"engines":[{"point":[1.,0.,-1.]},{"point":[3.,0.,1.]}]}
        self.assertFalse(audit.layout_valid(pair,audit.MODELS["Lightning-F6"]))
        self.assertTrue(audit.layout_valid(stack,audit.MODELS["Lightning-F6"]))
        self.assertTrue(audit.layout_valid(pair,audit.MODELS["H-6N"]))
        self.assertFalse(audit.layout_valid(stack,audit.MODELS["H-6N"]))


if __name__=="__main__":unittest.main()
