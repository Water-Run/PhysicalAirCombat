# SPDX-License-Identifier: GPL-3.0-or-later
"""B-52H flight, spoiler and independently mounted undercarriage checks."""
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
KEY="B-52H"
DATA=ROOT/"data"
PROFILE=json.loads((DATA/"fleet.json").read_text("utf8"))[KEY]
LEGS=json.loads((DATA/f"gear/{KEY}.json").read_text("utf8"))["legs"]
BASE=dict(aircraft=KEY,weather=0,scenario=0,runway=2,sandbox=1,testHeight=4560.,testSpeed=211.,
          testPitch=2.2,loadout=3,fuel=.75,assist=False,assistLevel=0,physicsHz=480,seed=6024)
ARRIVAL=dict(BASE,testHeight=4.1,testSpeed=77.,testSink=1.2,testPitch=1.2,testGear=True)

class Stratofortress(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)
    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def test_power_and_support_registration(self):
        models={row["id"]:row for row in self.sim.request("info")["aircraft"]}
        self.assertTrue(models[KEY]["player"])
        self.assertEqual([engine["id"] for engine in PROFILE["engines"]],["TF33-P-3"]*8)
        self.assertEqual([leg["wheel"]["count"] for leg in LEGS],[2]*4+[1,1])
        left,right=LEGS[-2:]
        self.assertAlmostEqual(right["pivot"][0]-left["pivot"][0],148.4*.3048,places=4)
        self.assertAlmostEqual(sum(leg["support"]["share"] for leg in LEGS),1.,places=6)
        for axis in (0,2):
            self.assertAlmostEqual(sum(leg["support"]["share"]*leg["axle"][axis] for leg in LEGS),0.,places=5)
        gear=ElementTree.parse(DATA/f"fdm/aircraft/{KEY}/{KEY}.xml").findall(".//ground_reactions/contact")
        self.assertEqual(len(gear),10)
        self.assertEqual(len(set(t.get("name") for t in gear)),10)
        self.assertEqual([t.findtext("brake_group") for t in gear],
                         ["LEFT"]*4+["RIGHT"]*4+["NONE"]*2)

    def test_independent_shafts_and_crew(self):
        first=self.sim.start(**BASE)
        after=self.sim.frame(120)
        self.assertEqual(len(after["state"]["crew"]),5)
        self.assertEqual(len(after["own"]["motors"]),8)
        self.assertTrue(all(m[7]>0. for m in after["own"]["motors"]))
        self.assertTrue(all(abs(a[14]-b[14])>.001 for a,b in zip(first["own"]["motors"],after["own"]["motors"])))
        self.assertLess(after["state"]["fuel"],first["state"]["fuel"])
        self.assertEqual(after["own"]["end"],0)
        contact={row["id"]:row for row in self.sim.request("inspection",slot=0)["members"]}
        self.assertEqual([contact[k]["parent"] for k in (7,8,16,17,18,19,20,21)],[3,4,3,4,5,6,5,6])
        self.assertEqual([contact[k]["parent"] for k in (13,14,15,35,36,37)],[0,0,0,0,5,6])

    def test_spoilers(self):
        spoiler=PROFILE["plan"]["spoiler"]
        stop,count=math.radians(spoiler["limit_deg"]),len(spoiler["panels"])
        for roll in (-1.,0.,1.):
            self.sim.request("stand",config=BASE,steps=2)
            for _ in range(7):p=self.sim.request("stand",steps=48,axes={"roll":roll})
            left,right=(side[1::2] for side in p["own"]["spoilers"])
            self.assertEqual((len(left),len(right)),(count,count))
            for up,want in [(left,max(0.,-roll)),(right,max(0.,roll))]:
                for angle in up:self.assertAlmostEqual(angle,want*stop,places=3)
        self.sim.request("stand",config=BASE,steps=2)
        for _ in range(9):
            p=self.sim.request("stand",steps=48,buttons=[["airbrake",1]])
        self.assertTrue(all(angle>.2 for side in p["own"]["spoilers"] for angle in side[1::2]))

    def collect_arrival(self,**conditions):
        cfg=dict(ARRIVAL,**conditions)
        self.sim.start(**cfg)
        peaks=[0.]*6
        roll=0.
        for _ in range(84):
            p=self.sim.frame(8)
            self.assertEqual(p["own"]["end"],0)
            self.assertEqual(len(p["own"]["legs"]),6)
            self.assertEqual(len(p["state"]["gearLoad"]),6)
            for i,(force,stroke,motion) in enumerate(zip(p["state"]["gearLoad"],p["own"]["compression"],p["own"]["strutMotion"])):
                peaks[i]=max(peaks[i],force)
                if motion:
                    # The visual compression channel is filtered. Compare
                    # instantaneous stroke against the individual patches.
                    patches=p["state"]["tyres"][i]
                    live=sum(t["stroke"] for t in patches)/len(patches)
                    self.assertAlmostEqual(live,sum(motion[:3]),delta=4.e-6)
                    self.assertGreaterEqual(stroke,0.)
                    self.assertGreaterEqual(p["state"]["struts"][i]["lossW"],0.)
                    self.assertLessEqual(motion[0],LEGS[i]["oleo"]["stroke_m"]+1.e-6)
                    self.assertGreaterEqual(motion[3],motion[1])
            roll=max(roll,abs(p["own"]["legSteer"][1]))
        return peaks,roll

    def test_droop_and_tandem_trucks(self):
        loaded,_=self.collect_arrival()
        light,_=self.collect_arrival(fuel=.05)
        self.assertGreater(min(loaded),1000.)
        for i in range(6):self.assertGreater(loaded[i],light[i])
        for a,b in [(0,3),(1,2),(4,5)]:
            self.assertAlmostEqual(loaded[a],loaded[b],delta=.01*loaded[a])

    def test_track_oriented_trucks(self):
        calm,straight=self.collect_arrival()
        wind,steering=self.collect_arrival(wind_north=-9.,wind_east=11.,temperature=15.,pressure_msl=1013.)
        self.assertGreater(steering,straight+.0001)
        self.assertGreater(abs(wind[4]-wind[5]),abs(calm[4]-calm[5])+1000.)

if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
