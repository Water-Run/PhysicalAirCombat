# SPDX-License-Identifier: GPL-3.0-or-later
"""HS.121 1E asymmetric ground support, engine mounts and uncrewed tests."""
from pathlib import Path
import copy
import json
import math
import os
import sys
import unittest
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
import gear
from host import Simulator

DLL=None
KEY="Trident-1E"
FLEET=json.loads((ROOT/"data/fleet.json").read_text("utf8"))
SPEC=FLEET[KEY]
LEGS=json.loads((ROOT/"data/gear/Trident-1E.json").read_text("utf8"))["legs"]
CONFIG=dict(aircraft=KEY,weather=0,scenario=0,sandbox=1,testHeight=1900.,
            testSpeed=147.,loadout=3,assist=False,assistLevel=0,physicsHz=480,seed=2131)


class Trident(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def test_offset_and_moment_equilibrium(self):
        source=ROOT/"data/fdm/aircraft"/KEY/(KEY+".xml")
        stations=ElementTree.parse(source).findall(".//ground_reactions/contact")
        self.assertEqual([leg.get("name") for leg in stations],["Nose","Left","Right"])
        arms=[tuple(float(leg.findtext("location/"+axis))*.0254 for axis in "xyz") for leg in stations]
        self.assertAlmostEqual(arms[0][1],-.6096)
        self.assertAlmostEqual(arms[1][0]-arms[0][0],13.41)
        for arm,row in zip(arms,LEGS):
            x,y,z=row["axle"]
            for expected,value in zip((z,x,y-row["wheel"]["radius"]),arm):
                self.assertAlmostEqual(value,expected,places=5)
        # The native strut carries the load, see contact_share() in gear.hpp.
        for index,wheel in enumerate(stations):
            self.assertEqual(wheel.findtext("strut_force/function/property"),f"gear/oleo-{index}/reaction-lbf")

    def test_retract_and_four_abreast(self):
        self.assertEqual([leg["wheel"]["count"] for leg in LEGS],[2,4,4])
        self.assertEqual([leg["wheel"]["axles"] for leg in LEGS],[1,1,1])
        for leg in LEGS[1:]:
            row=leg["wheel"]
            self.assertGreater(row["centre_spacing"],2*row["spacing"])
            self.assertAlmostEqual(row["centre_spacing"]+2*row["spacing"],1.25)
        config={**CONFIG,"sandbox":0}
        up=self.sim.request("stand",config=config,steps=4)["own"]["mechanism"]
        self.assertAlmostEqual(up[0][1],math.pi/2)
        for i,sign in ((1,-1),(2,1)):
            self.assertAlmostEqual(up[i][1],-sign*math.pi/2)
            self.assertAlmostEqual(up[i][2],sign*math.pi/2)
            # Trunnion to axle in the bay. The strut shortens to this length
            # from wherever its own full extension puts the axle.
            leg=LEGS[i]
            self.assertAlmostEqual(leg["pivot"][1]-leg["axle"][1]-up[i][3],2.3669,places=4)
        sample=copy.deepcopy(LEGS[1])
        sample["wheel"]["spacing"]=sample["wheel"]["width"]*.95
        with self.assertRaises(SystemExit):
            gear.leg(Path("four.json"),"main",sample,SPEC["contact_m"][0])
        sample=copy.deepcopy(LEGS[1])
        sample["wheel"]["centre_spacing"]=.2
        with self.assertRaises(SystemExit):
            gear.leg(Path("clearance.json"),"main",sample,SPEC["contact_m"][0])
        sample=copy.deepcopy(LEGS[1])
        sample["retract"].update(shorten_m=.1,extend_m=.1)
        with self.assertRaises(SystemExit):
            gear.leg(Path("extension.json"),"main",sample,SPEC["contact_m"][0])

    def test_ai_formation_and_supports(self):
        entries=[i for i in self.sim.request("info")["aircraft"] if i["id"]==KEY]
        self.assertEqual(entries,[{"id":KEY,"modes":0,"player":False}])
        self.sim.start(aircraft="F-20",scenario=4,wingman=KEY,opponent="B737-800",weather=0,loadout=3)
        self.sim.frame(120)
        wing=self.sim.request("observe",slot=1)
        self.assertEqual(wing["own"]["id"],KEY)
        self.assertTrue(wing["state"]["tas"]>150. and not wing["state"]["destroyed"])
        layout={m["id"]:m for m in self.sim.request("inspection",slot=1)["members"]}
        for part in [7,8,16]:
            self.assertEqual(layout[part]["parent"],2)
        for part in [9,10]:
            self.assertEqual(layout[part]["parent"],11)
        self.assertAlmostEqual(layout[13]["center"][0],-.6096)
        self.assertLess(layout[7]["center"][0],-2.)
        self.assertGreater(layout[8]["center"][0],2.)
        self.assertAlmostEqual(layout[16]["center"][0],0.)
        self.assertGreater(layout[16]["center"][2],layout[8]["center"][2])

    def test_compound_linkage_fields_do_not_shift_the_axle(self):
        rows=copy.deepcopy(LEGS)
        for leg in rows[1:]:
            leg["retract"].update(pitch_sine_deg=13.,roll_start=.22,leaf_start=.012)
        with TemporaryDirectory() as tmp:
            base=Path(tmp)
            source=base/(KEY+".json")
            source.write_text(json.dumps({"id":KEY,"legs":rows}),encoding="utf8")
            values=gear.load(source,FLEET)
            self.assertEqual(values[1][14:],[math.radians(13.),.22,.012])
            line=gear.generate(base)
            axle=", ".join(str(v) for v in LEGS[1]["axle"])
            self.assertIn("0.22, 0.012, 0.0, {"+axle+"}, 0.267, 0.3, 4, 0.65",line)

    def test_load_reversal(self):
        for sign,pitch in [(-1,-4.),(1,5.)]:
            start=self.sim.start(**CONFIG,testPitch=pitch)
            frame=self.sim.frame(144)
            self.assertGreater(sign*(frame["state"]["nz"]-1.),.6)
            for flex in frame["own"]["flex"]:
                self.assertGreater(sign*flex[0],.1)
            self.assertLess(frame["state"]["fuel"],start["state"]["fuel"])
            for packet in [start,frame]:
                state=packet["state"]
                self.assertAlmostEqual(state["mass"]-state["fuel"],SPEC["mass_empty_equipped_kg"],delta=.03)
                self.assertAlmostEqual(sum(t["kg"] for t in state["tanks"]),state["fuel"],delta=.025)

    def test_three_independent_powerplants(self):
        self.assertEqual([e["id"] for e in SPEC["engines"]],["Spey511-5"]*3)
        for index,part in enumerate([7,8,16]):
            self.sim.start(**CONFIG,testPitch=1.)
            self.sim.frame(144)
            self.sim.request("fault",part=part,severity=1.37)
            packet=self.sim.frame(96)
            engines=packet["state"]["engines"]
            self.assertEqual(len(engines),3)
            damaged=engines[index]
            self.assertLess(damaged["health"],.84)
            for i,engine in enumerate(engines):
                if i!=index:
                    self.assertGreater(engine["health"],.92)
                    self.assertLess(damaged["thrust"],.85*engine["thrust"])


if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
