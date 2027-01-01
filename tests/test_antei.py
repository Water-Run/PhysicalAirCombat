# SPDX-License-Identifier: GPL-3.0-or-later
"""Host and generated-data regression for the AI-only Antonov An-22A."""
import json
import math
import os
from pathlib import Path
import sys
import unittest
from xml.etree import ElementTree

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator, Rejected
from paired_rotor import Pair
from performance import paired_map

MODEL="An-22"
FLEET=json.loads((ROOT/"data/fleet.json").read_text("utf8"))
TYPE=FLEET[MODEL]
BASE=dict(aircraft=MODEL,runway=2,scenario=0,sandbox=1,physicsHz=480,seed=9307,
          weather=0,fuel=.75,assist=False,assistLevel=0,loadout=3,testHeight=6300.,
          testSpeed=161.1111,testPower=.695,testPitch=4.34)
DLL=None


class Antei(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def test_registration_and_installations(self):
        entries=[a for a in self.sim.request("info")["aircraft"] if a["id"]==MODEL]
        self.assertEqual(entries,[dict(id=MODEL,modes=0,player=False)])
        with self.assertRaises(Rejected):
            self.sim.start(aircraft=MODEL,scenario=0)
        p=self.sim.start(**BASE)
        self.assertEqual(len(p["state"]["crew"]),6)
        self.assertEqual(p["state"]["rounds"],0)
        self.assertFalse(p["state"]["radar"] or p["state"]["irst"])
        self.assertEqual(len(p["own"]["motors"]),4)
        self.assertEqual(len(p["own"]["legs"]),7)
        self.assertEqual(len(p["own"]["mechanism"]),7)
        members={m["id"]:m for m in self.sim.request("inspection",slot=0)["members"]}
        self.assertEqual([members[i]["parent"] for i in [7,8,16,17]],[3,4,3,4])
        self.assertEqual([members[i]["parent"] for i in [13,14,15,35,36,37,38]],[1,0,0,0,0,0,0])
        self.assertEqual([members[i]["parent"] for i in [11,12]],[9,10])
        contacts=ElementTree.parse(ROOT/"data/fdm/aircraft/An-22/An-22.xml").findall(".//ground_reactions/contact")
        self.assertEqual(len({c.get("name") for c in contacts}),14)
        print("Recorded crew, gear groups and tire contacts",6,7,len(contacts))

    def test_shaft_and_preview(self):
        stored=json.loads((ROOT/"data/thrust.json").read_text("utf8"))["NK12MA"]
        self.assertEqual(stored,paired_map(TYPE["engines"][0]))
        self.assertAlmostEqual(stored["thrust_n"]/1000,142.2,delta=2.)
        self.assertEqual(stored["rpm"],730)
        pair=Pair(dict(diameter_m=6.2,blades=8))
        self.assertGreater(pair.inertia,2000)
        self.assertLess(pair.inertia,4000)
        for j in [0.,.95,1.75,2.15,2.85]:
            for pitch in [14.,28.,36.,43.,49.,54.]:
                ct,cp=pair.loads(j,pitch)
                if ct>0:self.assertGreater(cp,j*ct)
        p=self.sim.start(**BASE)
        initial=p["state"]["fuel"]
        burned=0.
        for _ in range(60):
            p=self.sim.frame(16)
            s=p["state"]
            self.assertAlmostEqual(s["mass"]-s["fuel"],TYPE["mass_empty_equipped_kg"],delta=.04)
            self.assertAlmostEqual(s["fuel"],sum(t["kg"] for t in s["tanks"]),delta=.026)
            for motor in s["engines"]:
                self.assertAlmostEqual(motor["rpm"],730.,delta=1.)
                self.assertLess(motor["thrust"]*s["tas"],1000.*motor["kw"])
                self.assertAlmostEqual(motor["torque"],0.,delta=.01)
                burned+=motor["flow"]*16/(3600*480)
        used=initial-p["state"]["fuel"]
        self.assertAlmostEqual(used,burned,delta=.03)
        print("Cruise fuel debit and integral, kg",used,burned)
        off=self.sim.start(**dict(BASE,fuel=0.))
        self.assertAlmostEqual(off["state"]["mass"],TYPE["mass_empty_equipped_kg"],delta=.03)
        self.assertTrue(all(abs(motor["kw"])<.01 for motor in off["state"]["engines"]))

    def test_taxi_load_and_roll(self):
        def peak(**override):
            self.sim.start(**dict(BASE,testHeight=5.275,testSpeed=77.,testPower=.485,
                                  testGear=True,testPitch=1.2,testSink=1.2,**override))
            force=[0.]*7
            for _ in range(84):
                p=self.sim.frame(8)
                force=[max(a,b) for a,b in zip(force,p["state"]["gearLoad"],strict=True)]
                self.assertEqual(p["own"]["end"],0)
                for group,reading in zip(p["state"]["tyres"],p["own"]["strutMotion"],strict=True):
                    self.assertEqual(len(group),2)
                    if reading:
                        self.assertAlmostEqual(sum(reading[:3]),.5*sum(k["stroke"] for k in group),delta=.000005)
            return force
        light=peak(fuel=.05)
        heavy=peak(fuel=1.)
        port=peak(testBank=-.75)
        starboard=peak(testBank=.75)
        self.assertTrue(all(0.<a<b for a,b in zip(light,heavy,strict=True)))
        for i in (1,3,5):
            self.assertGreater(port[i],port[i+1])
            self.assertGreater(starboard[i+1],starboard[i])
            self.assertAlmostEqual(port[i],starboard[i+1],delta=.003*port[i])
        print("Peak support reactions 5/100% fuel, N",[round(v) for v in light],[round(v) for v in heavy])

    def test_reversal_and_dynamic_pressure(self):
        def load(speed,pitch):
            self.sim.start(**dict(BASE,testPitch=pitch,testSpeed=speed))
            result=self.sim.frame(144)
            return [result["state"]["nz"],result["own"]["aero"][0],result["own"]["flex"][0][0]]
        a=load(110.,6.4)
        b=load(161.111,6.4)
        negative=load(161.111,-4.)
        self.assertTrue(all(x<y for x,y in zip(a,b,strict=True)))
        self.assertTrue(all(x<0.<y for x,y in zip(negative,b,strict=True)))
        print("Positive 110 and 161 m/s, reversed at 161 m/s, g / N / m",a,b,negative)

    def test_local_damage_and_age(self):
        def trial(hours,stimulus):
            p=self.sim.start(**dict(BASE,lifeHours=hours))
            self.assertEqual(p["state"]["serviceLife"],8000)
            if stimulus:self.sim.request("fault",part=16,severity=stimulus)
            return self.sim.frame(144)
        young=trial(0.,0.)
        aged=trial(7500.,0.)
        self.assertEqual(young["state"]["integrity"],aged["state"]["integrity"])
        self.assertFalse(aged["debris"])
        light=trial(0.,.3)
        self.assertGreater(light["state"]["integrity"],.985)
        # Hit the engine harder and harder, from 1.3 m/s upwards. The mounting
        # springs back from the first blows. Past its yield every blow leaves
        # more damage, and more on an old airframe, until the engine goes.
        def outcome(hours):
            whole=young["state"]["integrity"]
            for step in range(10,41):
                p=trial(hours,step*.02)
                shed=sum(d["mass"] for d in p["debris"])
                self.assertAlmostEqual(p["state"]["mass"]-p["state"]["fuel"]+shed,TYPE["mass_empty_equipped_kg"],delta=.04)
                if p["debris"]:return step,last,p
                # The reading has four decimals, which the first yielding does not fill.
                self.assertLessEqual(p["state"]["integrity"],whole)
                if whole<.9995:self.assertLess(p["state"]["integrity"],whole)
                whole=p["state"]["integrity"];last=p
            self.fail("the hardest blow left the engine in place")
        fresh,partial,lost=outcome(0.)
        worn,_,_=outcome(7500.)
        self.assertGreater(fresh,10)
        self.assertLessEqual(worn,fresh)
        self.assertLess(partial["state"]["engines"][2]["health"],.96)
        new,old=trial(0.,.35),trial(7500.,.35)
        self.assertLess(old["state"]["integrity"],new["state"]["integrity"])
        self.assertEqual({d["part"] for d in lost["debris"]},{16})
        detached=[motor for motor in lost["own"]["motors"] if motor[13]]
        self.assertEqual(len(detached),1)
        self.assertTrue(all(m[5]==m[7]==m[8]==0 for m in detached))
        self.assertTrue(all(lost["state"]["engines"][i]["thrust"]>20000 for i in [1,3]))
        mass=lost["state"]["mass"]+sum(obj["mass"] for obj in lost["debris"])+lost["state"]["fuelReleasedKg"]
        self.assertAlmostEqual(mass,190727.,delta=.65)
        print("Same stimulus, 0 / 7500 h integrity",new["state"]["integrity"],old["state"]["integrity"],
              "stronger pulse, parent + parts + spill kg",mass)

    def test_formation(self):
        self.sim.start(aircraft="F-20",scenario=4,wingman=MODEL,opponent="B737-800",
                       weather=0,physicsHz=480,seed=9307,loadout=3)
        for _ in range(8):
            self.sim.frame(240)
            wing=self.sim.request("observe",slot=1)
            self.assertEqual(wing["own"]["id"],MODEL)
            self.assertEqual(wing["state"]["behavior"],"formation")
            self.assertEqual(wing["own"]["end"],0)
            self.assertTrue(math.isfinite(wing["state"]["nz"]))
            self.assertLess(abs(wing["state"]["roll"]),25.)
            self.assertGreater(wing["state"]["tas"],150.)
            self.assertFalse(wing["state"]["armed"])
        print("Formation 4 s, m/s, bank degrees, g",wing["state"]["tas"],wing["state"]["roll"],wing["state"]["nz"])


if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
