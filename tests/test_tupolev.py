# SPDX-License-Identifier: GPL-3.0-or-later
"""Tu-154M AI installation and longitudinal six-wheel carrier checks."""
import copy
import json
import math
import os
from pathlib import Path
import sys
import unittest
from xml.etree import ElementTree

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
import gear
from host import Simulator

DLL=None
KEY="Tu-154"
SPEC=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[KEY]
LEGS=json.loads((ROOT/"data/gear/Tu-154.json").read_text("utf8"))["legs"]
TRIAL=dict(aircraft=KEY,weather=0,scenario=0,sandbox=1,testHeight=1900.,testSpeed=147.,
           loadout=3,assist=False,assistLevel=0,physicsHz=480,seed=2131)


class Tu154(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def test_geometry_and_contacts(self):
        self.assertEqual([leg["wheel"]["axles"] for leg in LEGS],[1,3,3])
        self.assertEqual(sum(leg["wheel"]["axles"]*leg["wheel"]["count"] for leg in LEGS),14)
        source=ROOT/f"data/fdm/aircraft/{KEY}/{KEY}.xml"
        wheel=ElementTree.parse(source).findall(".//ground_reactions/contact")
        self.assertEqual(len(wheel),3)
        for row,leg in zip(wheel,LEGS):
            position=[float(row.findtext("location/"+axis))*.0254 for axis in "xyz"]
            x,y,z=leg["axle"]
            centre=z+.5*(leg["wheel"]["axles"]-1)*leg["wheel"]["axle_spacing"]
            for expected,actual in zip((centre,x,y-leg["wheel"]["radius"]),position):
                self.assertAlmostEqual(actual,expected,places=5)
        self.assertAlmostEqual(SPEC["contact_m"][2]-SPEC["contact_m"][1],18.92)
        self.assertAlmostEqual(SPEC["contact_m"][3]*2,11.50)

    def test_carrier_stops_and_protocol(self):
        for model in ("Trident-1E",KEY):
            for down in (True,False):
                pkt=self.sim.request("stand",config={"aircraft":model,"loadout":3},parked=down,steps=8)
                state=pkt["own"]["mechanism"]
                self.assertEqual(len(state[0]),7)
                if model!=KEY:
                    self.assertEqual([len(a) for a in state[:3]],[7,7,7])
                    continue
                for k in [1,2]:
                    self.assertEqual(len(state[k]),8)
                    self.assertAlmostEqual(state[k][0]+state[k][7],0. if down else -math.pi)
                if down:self.assertEqual(state[1][7],0.)
                else:self.assertGreater(abs(state[1][0]-state[1][7]),.4)

    def test_invalid_hinges(self):
        for change in ("spacing","angle","order"):
            leg=copy.deepcopy(LEGS[1])
            if change=="spacing":leg["wheel"]["axle_spacing"]=.85
            if change=="angle":leg["retract"]["swivel_deg"]=90.
            if change=="order":leg["bogie"]["pitch_end"]=.18
            with self.assertRaises(SystemExit):
                gear.leg(Path(KEY+".json"),"main",leg,SPEC["contact_m"][0])

    def test_load_and_fuel(self):
        for sign,attitude in ((-1.,-4.),(1.,5.)):
            a=self.sim.start(**TRIAL,testPitch=attitude)
            b=self.sim.frame(144)
            self.assertGreater(sign*(b["state"]["nz"]-1.),.4)
            self.assertTrue(all(sign*row[0]>.04 for row in b["own"]["flex"]))
            self.assertLess(b["state"]["fuel"],a["state"]["fuel"])
            for f in (a,b):
                s=f["state"]
                self.assertAlmostEqual(s["mass"]-s["fuel"],SPEC["mass_empty_equipped_kg"],delta=.03)
                self.assertAlmostEqual(sum(t["kg"] for t in s["tanks"]),s["fuel"],delta=.03)

    def test_formation_and_independent_engines(self):
        self.assertFalse(SPEC["player"])
        self.assertEqual([engine["id"] for engine in SPEC["engines"]],["D30KU154-II"]*3)
        self.sim.start(aircraft="F-20",scenario=4,wingman=KEY,opponent="Trident-1E",weather=0,loadout=3)
        f=self.sim.frame(96)
        self.assertEqual([p["id"] for p in f["peers"]],[KEY,"Trident-1E"])
        parts={p["id"]:p for p in self.sim.request("inspection",slot=1)["members"]}
        for k in (7,8,16):self.assertEqual(parts[k]["parent"],2)
        for k in (9,10):self.assertEqual(parts[k]["parent"],11)
        for idx,part in enumerate((7,8,16)):
            self.sim.start(**TRIAL,testPitch=1.)
            self.sim.frame(144)
            self.sim.request("fault",part=part,severity=1.37)
            values=self.sim.frame(96)["state"]["engines"]
            self.assertEqual(len(values),3)
            for k,engine in enumerate(values):
                if k!=idx:
                    self.assertGreater(engine["health"],.9)
                    self.assertLess(values[idx]["thrust"],engine["thrust"]*.93)


if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
