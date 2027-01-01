# SPDX-License-Identifier: GPL-3.0-or-later
"""F.6 companion airframe, tandem cores, folding geometry and passive nose wheel."""
import json
import math
import os
from pathlib import Path
import sys
import unittest
from xml.etree import ElementTree

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator

DLL=None
KEY="Lightning-F6"
DATA=ROOT/"data"
PROFILE=json.loads((DATA/"fleet.json").read_text("utf8"))[KEY]
LEGS=json.loads((DATA/f"gear/{KEY}.json").read_text("utf8"))["legs"]
BASE=dict(aircraft=KEY,weather=0,scenario=0,runway=2,sandbox=1,testHeight=8100.,testSpeed=211.,
          testPitch=2.2,loadout=3,fuel=.75,assist=False,assistLevel=0,physicsHz=480,seed=728)
ARRIVAL=dict(BASE,testHeight=4.06,testSpeed=96.,testSink=.4,testPitch=3.6,testGear=True)

class Lightning(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)
    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def test_casing_offsets(self):
        register={row["id"]:row for row in self.sim.request("info")["aircraft"]}
        self.assertTrue(register[KEY]["player"])
        self.assertEqual([e["id"] for e in PROFILE["engines"]],["Avon301R"]*2)
        self.sim.start(**BASE)
        members={m["id"]:m for m in self.sim.request("inspection",slot=0)["members"]}
        self.assertEqual([members[i]["parent"] for i in (7,8,13,14,15)],[0,0,1,3,4])
        self.assertLess(members[7]["center"][2],members[8]["center"][2])
        self.assertLess(members[7]["center"][1],members[8]["center"][1])
        for i,e in enumerate(PROFILE["engines"]):
            core=members[7+i]
            x,y,z=core["center"]
            f,a,r=e["case_m"]
            self.assertAlmostEqual(x,0.)
            self.assertAlmostEqual(y,e["point"][2])
            self.assertAlmostEqual(z,(a+f)*.5,places=4)
            self.assertAlmostEqual(core["half"][2],(a-f)*.5,places=4)
            self.assertAlmostEqual(core["half"][0],r,places=4)
        ground=ElementTree.parse(DATA/f"fdm/aircraft/{KEY}/{KEY}.xml").findall(".//ground_reactions/contact")
        self.assertEqual([c.findtext("brake_group") for c in ground],["NONE","LEFT","RIGHT"])
        self.assertGreater(LEGS[0]["support"]["caster_trail_m"],0.)

    def test_player_start_and_controls(self):
        # Use the two ordinary hot/cold starting modes. The airborne
        # sandbox overrides canopy, landing gear and engine state.
        plan=dict(aircraft=KEY,runway=2,weather=0,physicsHz=480,loadout=3,
                  fuel=.75,assist=False,assistLevel=0,seed=728)
        for scenario in (0,1):
            start=self.sim.start(**plan,scenario=scenario)
            s,o=start["state"],start["own"]
            cold=bool(scenario)
            self.assertEqual(o["id"],KEY)
            self.assertEqual(s["powered"],not cold)
            self.assertEqual(o["legs"],[float(cold)]*3)
            self.assertAlmostEqual(o["canopy"],float(cold),places=4)
            self.assertEqual(len(o["motors"]),2)
            self.assertEqual(len(s["pressure"]),2)
            self.assertAlmostEqual(s["fuel"],PROFILE["fuel_capacity_kg"]*.75,places=1)
            self.assertTrue(all(math.isfinite(s[k]) for k in
                                ("heading","altitude","pitch","tas","mach","volts")))
            self.assertEqual(s["volts"]>20.,not cold)
            for i in range(2):
                self.assertEqual(s["pressure"][i]>.8,not cold)
                self.assertEqual(o["motors"][i][0]>.5,not cold)
        for demand in (-.5,.5):
            self.sim.start(**plan,scenario=0)
            s=self.sim.frame(steps=96,axes=dict(pitch=demand,roll=demand))["state"]
            self.assertGreater(s["qDegS"]*demand,1.)
            self.assertGreater(s["pDegS"]*demand,1.)

    def test_flight_and_fuel(self):
        start=self.sim.start(**BASE)
        used=0.
        for _ in range(24):
            f=self.sim.frame(steps=24)
            self.assertEqual(f["own"]["end"],0)
            self.assertEqual(len(f["state"]["crew"]),1)
            self.assertEqual(len(f["own"]["motors"]),2)
            self.assertTrue(all(m[7]>0. for m in f["own"]["motors"]))
            used+=sum(m[5] for m in f["own"]["motors"])*24./480./3600.
        self.assertGreater(used,0.)
        self.assertAlmostEqual(start["state"]["fuel"]-f["state"]["fuel"],used,delta=.05)

    def test_fold_and_swivel(self):
        rest=self.sim.request("stand",config=BASE,steps=1)["own"]
        for i,(case,leg) in enumerate(zip(rest["mechanism"],LEGS)):
            p,a=leg["pivot"],leg["axle"]
            pitch,roll,swivel,shortening=case[:4]
            dx=a[0]-p[0]
            dy=a[1]-p[1]+shortening
            dz=a[2]-p[2]
            flat=p[0]+dx*math.cos(roll)-dy*math.sin(roll)
            aft=p[2]+(dy*math.cos(roll)+dx*math.sin(roll))*math.sin(pitch)+dz*math.cos(pitch)
            if i:
                self.assertGreater(abs(flat),abs(p[0])+1.)
                self.assertGreater(aft,p[2]+1.)
                axis_y=math.cos(swivel)*math.sin(roll)*math.cos(pitch)+math.sin(swivel)*math.sin(pitch)
                self.assertGreater(abs(axis_y),.97)
            else:
                self.assertLess(aft,p[2]-1.)
                self.assertEqual(swivel,0.)

    def approach(self,**updates):
        self.sim.start(**dict(ARRIVAL,**updates))
        peak=[0.]*3
        yaw=0.
        for _ in range(96):
            f=self.sim.frame(steps=8)
            state,p=f["state"],f["own"]
            self.assertEqual(p["end"],0)
            self.assertEqual(len(p["legs"]),3)
            self.assertEqual(len(p["strutMotion"]),3)
            for j,(motion,tyres,leg) in enumerate(zip(p["strutMotion"],state["tyres"],state["struts"])):
                self.assertEqual(len(tyres),1)
                stroke=tyres[0]["stroke"]
                self.assertAlmostEqual(stroke,sum(motion[:3]),delta=.000004)
                self.assertGreaterEqual(leg["lossW"],0.)
                self.assertGreaterEqual(leg["springJ"],0.)
                self.assertLessEqual(motion[0],LEGS[j]["oleo"]["stroke_m"]+.00001)
                self.assertLess(motion[1],motion[3])
                peak[j]=max(peak[j],state["gearLoad"][j])
            yaw=max(yaw,abs(p["legSteer"][0]))
            self.assertEqual(p["legSteer"][1:],[0.,0.])
        return peak,yaw

    def test_load_path(self):
        empty,_=self.approach(fuel=.05)
        full,_=self.approach(fuel=1.)
        for i in range(3):
            self.assertGreater(empty[i],1000.)
        # Over half of the fuel lies in the wing, close to the main legs. They
        # carry the added weight. The nose wheel peaks as the nose drops, and
        # fuel ahead of and behind the legs only slows that down.
        for i in (1,2):self.assertGreater(full[i],empty[i]*1.2)
        left,_=self.approach(testBank=.75)
        right,_=self.approach(testBank=-.75)
        self.assertGreater((left[1]-left[2])*(right[2]-right[1]),1.e6)
        self.assertAlmostEqual(left[1],right[2],delta=left[1]*.008)

    def test_passive_steering(self):
        calm,straight=self.approach()
        cross,angle=self.approach(wind_north=-2.,wind_east=2.3,temperature=15.,pressure_msl=1013.)
        self.assertGreater(angle,.01+straight)
        self.assertGreater(abs(cross[1]-cross[2]),10000.+abs(calm[1]-calm[2]))

if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
