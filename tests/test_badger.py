# SPDX-License-Identifier: GPL-3.0-or-later
"""H-6N flight-only registration, drive channels and wheel supports."""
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
KEY="H-6N"
DATA=ROOT/"data"
FLEET=json.loads((DATA/"fleet.json").read_text("utf8"))
SPEC=FLEET[KEY]
LEGS=json.loads((DATA/f"gear/{KEY}.json").read_text("utf8"))["legs"]
BODY=json.loads((DATA/f"shells/{KEY}.json").read_text("utf8"))
TRIAL=dict(aircraft=KEY,weather=0,scenario=0,sandbox=1,testHeight=1850.,testSpeed=172.,
           testPitch=1.5,loadout=3,assist=False,assistLevel=0,physicsHz=480,seed=55334)


class Badger(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def test_independent_registration(self):
        seats={r["id"]:r for r in self.sim.request("info")["aircraft"]}
        self.assertTrue(seats[KEY]["player"])
        self.assertEqual(seats[KEY]["modes"],1)
        self.assertFalse(seats["H-6K"]["player"])
        self.assertNotEqual(SPEC["form"],FLEET["H-6K"]["form"])
        self.assertEqual(len(SPEC["engines"]),2)
        self.assertEqual([e["id"] for e in SPEC["engines"]],["D30KP2"]*2)
        self.assertAlmostEqual(sum(e["point"][1] for e in SPEC["engines"]),0.)
        self.assertEqual(SPEC["eye_m"],[BODY["eye"][i] for i in (2,0,1)])
        self.assertAlmostEqual(BODY["barrel"][-1][0]-BODY["barrel"][0][0],34.8)
        self.assertAlmostEqual(BODY["barrel"][0][0]-BODY["receiver"][0][0],1.042)
        # Height above the ground of the parked aircraft, on compressed struts.
        self.assertAlmostEqual(BODY["fin"][-1][0]+SPEC["contact_m"][0]-SPEC["reference_compression_m"],10.36)
        self.assertEqual(SPEC["plan"]["slat_start_m"],SPEC["span_m"]*.5)

    def test_front_hatch_only(self):
        first=self.sim.start(**TRIAL)
        self.assertEqual(len(first["state"]["crew"]),4)
        self.assertFalse(any(member["ejected"] for member in first["state"]["crew"]))
        for i in range(3):
            self.sim.frame(1,buttons=[["eject",1]])
        last=self.sim.frame(236)
        self.assertTrue(last["own"]["escape"]["hoodAway"])
        self.assertEqual([m["ejected"] for m in last["state"]["crew"]],[True,False,False,False])
        self.assertLess(last["state"]["mass"],first["state"]["mass"]-100.)
        self.assertFalse(last["state"]["crew"][1]["lost"])

    def test_wheels(self):
        wheelbase=SPEC["contact_m"][2]-SPEC["contact_m"][1]
        self.assertAlmostEqual(wheelbase,10.91)
        self.assertAlmostEqual(LEGS[2]["axle"][0]-LEGS[1]["axle"][0],9.77)
        self.assertEqual([v["wheel"]["axles"] for v in LEGS],[1,2,2])
        self.assertEqual(sum(v["wheel"]["axles"]*v["wheel"]["count"] for v in LEGS),10)
        cfg=DATA/f"fdm/aircraft/{KEY}/{KEY}.xml"
        wheel=ElementTree.parse(cfg).findall(".//ground_reactions/contact")
        self.assertEqual(len(wheel),3)
        for row,leg in zip(wheel,LEGS):
            pos=[float(row.findtext("location/"+axis))*.0254 for axis in "xyz"]
            x,y,z=leg["axle"]
            centre=z+.5*leg["wheel"]["axle_spacing"]
            for got,ref in zip(pos,(centre,x,y-leg["wheel"]["radius"])):
                self.assertAlmostEqual(got,ref,places=5)
        for down in (True,False):
            packet=self.sim.request("stand",config={"aircraft":KEY,"loadout":3},parked=down,steps=8)
            pose=packet["own"]["mechanism"]
            self.assertEqual([len(row) for row in pose[:3]],[7,8,8])
            for i in (1,2):
                self.assertAlmostEqual(pose[i][0]+pose[i][7],0. if down else -math.pi)

    def test_reject_bad_carriers(self):
        for what in ("too_close","swivel","one_axle","negative_stroke"):
            leg=copy.deepcopy(LEGS[1])
            if what=="too_close":leg["wheel"]["axle_spacing"]=1.09
            if what=="swivel":leg["retract"]["swivel_deg"]=25.
            if what=="one_axle":leg["wheel"].update(axles=1,axle_spacing=0.)
            if what=="negative_stroke":leg["bogie"]["pitch_end"]=.1
            with self.assertRaises(SystemExit):
                gear.leg(Path(KEY+".json"),"main",leg,SPEC["contact_m"][0])
        a=gear.leg(Path(KEY+".json"),"main",LEGS[1],SPEC["contact_m"][0])[0]
        b=gear.leg(Path(KEY+".json"),"main",LEGS[2],SPEC["contact_m"][0])[0]
        self.assertEqual(gear.mirrored(a,True),gear.mirrored(b,False))
        b["bogie"]["pitch_end"]-=.01
        self.assertNotEqual(gear.mirrored(a,True),gear.mirrored(b,False))

    def test_switches_change_thrust_without_structural_damage(self):
        results=[]
        for failed in (0,1):
            a=self.sim.start(**TRIAL)
            self.sim.frame(240,buttons=[[f"engine{failed+1}",0]])
            b=self.sim.frame(320)
            st=b["state"]
            motors=st["engines"]
            self.assertFalse(motors[failed]["run"])
            self.assertTrue(motors[1-failed]["run"])
            self.assertLess(motors[failed]["thrust"],motors[1-failed]["thrust"]*.15)
            self.assertEqual(len(b["debris"]),0)
            self.assertAlmostEqual(st["mass"]-st["fuel"],SPEC["mass_empty_equipped_kg"],delta=.03)
            self.assertAlmostEqual(sum(t["kg"] for t in st["tanks"]),st["fuel"],delta=.03)
            self.assertLess(st["fuel"],a["state"]["fuel"])
            results.append(st["heading"]-a["state"]["heading"])
        self.assertLess(results[0],-.1)
        self.assertGreater(results[1],.1)

    def test_load_reversal(self):
        for angle,sign in [(-5.,-1.),(6.,1.)]:
            a=self.sim.start(**dict(TRIAL,testPitch=angle))
            b=self.sim.frame(144)
            self.assertFalse(b["state"]["destroyed"])
            self.assertGreater(sign*(b["state"]["nz"]-1.),.6)
            self.assertLess(b["state"]["mass"],a["state"]["mass"])
            for side in b["own"]["rails"]:
                self.assertGreater(sign*side[13]*.0001,.025)

    def strike(self,part,severity):
        self.sim.start(**TRIAL)
        before=self.sim.frame(144)
        parents={r["id"]:r["parent"] for r in self.sim.request("inspection",slot=0)["members"]}
        self.assertEqual([parents[i] for i in (7,8,13,14,15)],[3,4,1,3,4])
        self.sim.request("fault",part=part,severity=severity)
        after=self.sim.frame(12,archive=True)
        # Snapshots round masses and omit small released particles.
        old,new,loose=before["state"],after["state"],after["debris"]
        dry=new["mass"]-new["fuel"]+sum(r["mass"]-r.get("fuelKg",0.) for r in loose)
        self.assertAlmostEqual(dry,old["mass"]-old["fuel"],delta=5.)
        # Fuel leaves the count through the aircraft's own ledger, or through
        # the torn end of a tank that has gone with the wing.
        gone=old["fuel"]-new["fuel"]-sum(r.get("fuelKg",0.) for r in loose)-new["fuelReleasedKg"]+old["fuelReleasedKg"]
        self.assertGreater(gone,-.1)
        if not any("vent" in r for r in loose):self.assertLess(gone,5.)
        return after,{q["part"]:q for q in after["debris"]}

    def test_engine_mounting_is_the_fuse_of_the_root(self):
        # The engine sits in the wing root. Its mounting is made for the loads
        # of the engine, the root for those of the wing. So the mounting shears
        # first, and no blow on the engine opens the root.
        for side in (0,1):
            gone=[]
            for severity in (.2,.3,.4,.5,.7,1.,1.5,2.):
                after,debris=self.strike(7+side,severity)
                root=next(m["health"] for m in after["members"] if m["id"]==3+side)
                self.assertIn(set(debris),(set(),{7+side}))
                gone.append(bool(debris))
                self.assertGreater(root,.98)
                for tank in after["state"]["tanks"][:2]:self.assertGreater(tank["kg"],6000.)
            self.assertEqual(gone,sorted(gone),"a harder blow spared the mounting")
            self.assertEqual({gone[0],gone[-1]},{False,True})

    def test_broken_root_takes_what_hangs_from_it(self):
        for side in (0,1):
            whole={3+side,5+side,7+side,14+side}
            lost=[]
            health=1.1
            for severity in (.7,.8,.9,1.,1.2,1.5,2.):
                after,debris=self.strike(3+side,severity)
                # What hangs from the root can be shaken off it. When the root
                # goes, all of it goes along.
                self.assertLessEqual(set(debris),whole)
                root=next(m["health"] for m in after["members"] if m["id"]==3+side)
                self.assertLess(root,health) if root else self.assertEqual(set(debris),whole)
                health=root
                lost.append(set(debris))
                tanks=after["state"]["tanks"]
                self.assertGreater(tanks[1-side]["kg"],6000.)
                if 3+side in debris:
                    # The engine leaves with the root, or its mounting sheared.
                    self.assertEqual(debris[7+side].get("carrier",debris[3+side]["serial"]),debris[3+side]["serial"])
                    self.assertLess(tanks[side]["kg"],.01)
                else:self.assertGreater(tanks[side]["kg"],6000.)
            self.assertTrue(all(a<=b for a,b in zip(lost,lost[1:])),"a harder blow spared a part")
            self.assertEqual([lost[0],lost[-1]],[set(),whole])


if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
