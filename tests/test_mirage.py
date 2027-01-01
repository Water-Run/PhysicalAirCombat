# SPDX-License-Identifier: GPL-3.0-or-later
"""Mirage 2000-5EI simulator checks. No operational aircraft data."""
import json
import math
import os
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator, Rejected

DLL=None
KEY="Mirage-2000-5"
DATA=ROOT/"data"
FLEET=json.loads((DATA/"fleet.json").read_text("utf8"))
SHELL=json.loads((DATA/f"shells/{KEY}.json").read_text("utf8"))
MODEL=FLEET[KEY]
LEGS=json.loads((DATA/f"gear/{KEY}.json").read_text("utf8"))["legs"]
PLAN=dict(aircraft=KEY,scenario=0,weather=0,physicsHz=480,runway=2,fuel=.75,
          assist=False,assistLevel=0,bareControls=True,seed=2046,loadout=3)
APPROACH=dict(sandbox=1,testPitch=3.6,testBank=0.,testSpeed=96.,testSink=.4,testGear=True,testHeight=4.06)


class Mirage(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)
    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def start(self,**options):
        return self.sim.start(**dict(PLAN,**options))

    def fly(self,ticks=480,axes=None,**options):
        self.start(**options)
        return self.sim.frame(ticks,axes=axes or {},archive=True)

    def test_ei_installation(self):
        inventory={m["id"]:m for m in self.sim.request("info")["aircraft"]}
        self.assertTrue(inventory[KEY]["player"])
        self.assertFalse(inventory["Mirage-2000C"]["player"])
        self.assertNotEqual(MODEL["lift"],FLEET["Mirage-2000C"]["lift"])
        self.assertEqual(len(MODEL["engines"]),1)
        self.assertEqual(MODEL["engines"][0]["id"],"M53P2")
        packet=self.start()
        self.assertEqual(packet["own"]["eye"],SHELL["eye"])
        self.assertEqual(len(packet["state"]["crew"]),1)
        pieces={m["id"]:m for m in self.sim.request("inspection",slot=0)["members"]}
        self.assertEqual(set(pieces),{0,1,2,3,4,5,6,7,11,13,14,15})
        self.assertEqual([pieces[i]["parent"] for i in (7,11,13,14,15)],[0,2,1,3,4])
        front,rear,radius=SHELL["engineCases"][0]
        core=pieces[7]
        self.assertAlmostEqual(core["center"][2],(front+rear)/2,places=4)
        self.assertAlmostEqual(core["half"][0],radius,places=4)

    def test_elevons_in_pitch(self):
        for sign in (-1.,1.):
            f=self.fly(axes={"pitch":sign*.18,"throttle":.63})
            left,right=f["own"]["servos"]
            self.assertEqual(left[3],0.)
            self.assertEqual(right[3],0.)
            for index in (0,1):
                self.assertAlmostEqual(left[index],right[index],places=4)
                self.assertLess(sign*left[index],-.026)
            s=f["state"]
            self.assertGreater(sign*s["qDegS"],4.)
            self.assertGreater(sign*(s["nz"]-1.),1.)
            self.assertLess(abs(s["pDegS"]),.03)

    def test_elevons_in_roll(self):
        rates=[]
        # Both elevons share the pitch trim. The roll demand moves them
        # equally far to either side of it.
        level=self.fly(axes={"throttle":.61})["own"]["servos"]
        for sign in (-1.,1.):
            f=self.fly(axes={"roll":sign*.5,"throttle":.61})
            left,right=f["own"]["servos"]
            for i in (0,1):
                self.assertAlmostEqual(left[i]+right[i],level[0][i]+level[1][i],delta=.0006)
                self.assertGreater(sign*left[i],.042)
            rate=f["state"]["pDegS"]
            self.assertGreater(rate*sign,70.)
            rates.append(rate)
        self.assertAlmostEqual(sum(rates),0.,delta=.61)

    def test_tick_rate_convergence(self):
        result=[]
        for hz in (120,240,480):
            f=self.fly(hz*2,dict(pitch=.17,roll=.18,throttle=.66),physicsHz=hz)
            self.assertEqual(f["own"]["end"],0)
            self.assertEqual(f["tick"],2*hz)
            result.append(f["state"])
        for key,margin in [("pitch",.1),("altitude",.14),("pDegS",.24),("nz",.02),("tas",.05)]:
            values=[s[key] for s in result]
            self.assertLess(max(values)-min(values),margin)

    def test_loss_of_outer_panel(self):
        # Change only the side of the failed carrier. An unbalanced wing
        # must create a real roll acceleration without a scripted attitude.
        for index,sign in ((5,-1.),(6,1.)):
            self.start()
            self.sim.request("fault",part=index,severity=1.3)
            result=self.sim.frame(240,axes={"pitch":.15},archive=True)
            self.assertGreater(sign*result["state"]["pDegS"],15.)
            self.assertLess(result["state"]["integrity"],1.)
            self.assertTrue(all(math.isfinite(v) for v in result["own"]["angles"]))

    def test_engine_work_and_fuel(self):
        levels=[]
        for throttle in (.0,.7,1.):
            first=self.start()
            initial=first["state"]
            flow=initial["engines"][0]["flow"]
            total=0.
            for _ in range(80):
                result=self.sim.frame(24,axes={"throttle":throttle})
                now=result["state"]["engines"][0]["flow"]
                total+=(flow+now)*.025/3600.
                flow=now
            state=result["state"]
            self.assertAlmostEqual(initial["fuel"]-state["fuel"],total,delta=.025)
            self.assertAlmostEqual(sum(t["kg"] for t in state["tanks"]),state["fuel"],delta=.025)
            self.assertAlmostEqual(state["mass"]-state["fuel"],initial["mass"]-initial["fuel"],delta=.024)
            levels.append((state["engines"][0],result["own"]["motors"][0],total))
        for field in ("n1","n2","egt","thrust","flow"):
            values=[e[field] for e,_,_ in levels]
            self.assertLess(values[0],values[1])
            self.assertLess(values[1],values[2])
        self.assertLess(levels[1][1][2],.01)
        self.assertGreater(levels[2][1][2],.8)
        self.assertGreater(levels[2][1][1],levels[1][1][1]+.3)
        self.assertGreater(levels[2][2],levels[1][2])

    def test_air_density_and_thrust(self):
        thrust=[]
        for height in (1600.,8700.):
            f=self.fly(600,{"throttle":.782},sandbox=1,testHeight=height,testSpeed=216.,testPitch=2.3)
            thrust.append(f["state"]["engines"][0]["thrust"])
        self.assertGreater(thrust[0],thrust[1]*1.3)

    def test_duct_follows_integrated_inlet_stroke(self):
        for speed in (231.,350.):
            rest=self.start(sandbox=1,testHeight=6000.,testSpeed=speed,testPitch=.84)
            self.assertEqual(rest["own"]["intake"][0][0],0.)
            samples=[]
            for _ in range(5):
                frame=self.sim.frame(steps=48)
                left,right=frame["own"]["intake"]
                self.assertAlmostEqual(left[0],right[0],places=4)
                samples.append(left[0])
            if speed<300.:
                self.assertEqual(samples,[0.]*5)
            else:
                self.assertGreater(samples[0],0.)
                self.assertGreater(samples[-1],samples[0])
                self.assertLess(samples[-1],1.)
                self.assertLess(samples[-1]-samples[-2],samples[1]-samples[0])

    def test_mica_magic_and_mass_balance(self):
        article=next(v for v in self.sim.request("info")["trialStores"] if v["id"]==35)
        self.assertFalse(article["massVerified"])
        self.assertEqual(article["kind"],"fragment")
        info=self.sim.request("loadout",config={"aircraft":KEY})
        mass=info["weights"][35]
        self.assertEqual((mass,info["weights"][39],info["weights"][40]),(112,112,90))
        self.assertEqual(self.sim.request("loadout",config={"aircraft":KEY,"stations":[0,0,35,35,35,35]})["stations"],[0,0,35,35,35,35])
        with self.assertRaises(Rejected):
            self.sim.request("loadout",config={"aircraft":KEY,"stations":[40,40,39,39,39,39]})
        self.assertEqual(info["options"],[[0,8,9,40],[0,8,9,40],[0,35],[0,35],[0,35],[0,35]])
        self.assertEqual(info["stations"],[40,40,35,35,35,35])
        with self.assertRaises(Rejected):
            self.sim.request("loadout",config={"aircraft":KEY,"stations":[35,35,0,0,0,0]})
        without=self.start()
        short=self.start(loadout=1)
        full=self.start(loadout=0)
        pieces={m["id"]:m for m in self.sim.request("inspection",slot=0)["members"]}
        self.assertEqual([pieces[i]["parent"] for i in range(26,30)],[0,0,0,0])
        for packet,count in [(without,0),(short,2),(full,4)]:
            body=packet["own"]
            self.assertEqual(sum(v[0]==35 for v in body["mounts"]),count)
            magic=2 if count else 0
            self.assertEqual(sum(v[0]==40 for v in body["mounts"]),magic)
            self.assertAlmostEqual(packet["state"]["mass"]-without["state"]["mass"],count*mass+90*magic,places=2)
            self.assertAlmostEqual(body["massCenter"][0],0.,places=4)
            first=sum(info["weights"][v[0]]*v[7][2] for v in body["mounts"] if v[0] in (35,40))
            self.assertAlmostEqual(body["massCenter"][2],first/packet["state"]["mass"],delta=.0003)
        # Compare each pair in isolation. The aft wing stations also move
        # the centre of mass, so the original clean-aircraft sign check
        # must use the same two wing stores on both sides of the comparison.
        wings=self.start(stations=[40,40,0,0,0,0])
        self.assertLess(short["own"]["massCenter"][2],wings["own"]["massCenter"][2])
        self.assertGreater(full["own"]["massCenter"][2],wings["own"]["massCenter"][2])
        legacy=self.start(stations=[0,0,35,35,0,0])
        self.assertLess(legacy["own"]["massCenter"][2],without["own"]["massCenter"][2])

    def test_inward_fold_and_rear_nose(self):
        stand=self.sim.request("stand",config=PLAN,steps=1)
        self.assertEqual([g["wheel"]["count"] for g in LEGS],[2,1,1])
        self.assertLess(stand["own"]["mechanism"][0][0],-1.)
        for k in (1,2):
            self.assertLess(stand["own"]["mechanism"][k][1]*LEGS[k]["pivot"][0],-1.)
        parked=self.sim.request("stand",config=PLAN,parked=True,steps=48)
        self.assertGreater(min(parked["own"]["legs"]),.99)
        for k in range(3):
            self.assertAlmostEqual(parked["own"]["mechanism"][k][5],0.,places=5)

    def test_gear_load_and_wind(self):
        results=[]
        for conditions in ({"fuel":.05},{"fuel":.75},{"fuel":.75,"wind_north":-2.,"wind_east":2.3,
                                                           "temperature":15.,"pressure_msl":1013.}):
            self.start(**APPROACH,**conditions)
            maxima=[0.]*3
            for _ in range(80):
                f=self.sim.frame(12)
                s=f["state"]
                self.assertEqual([len(group) for group in s["tyres"]],[2,1,1])
                self.assertEqual(f["own"]["end"],0)
                for k,group in enumerate(s["tyres"]):
                    movement=f["own"]["strutMotion"][k]
                    mean=sum(t["stroke"] for t in group)/len(group)
                    self.assertAlmostEqual(mean,sum(movement[:3]),delta=.000005)
                    self.assertGreaterEqual(s["struts"][k]["lossW"],0.)
                    self.assertLess(movement[1],movement[3])
                    maxima[k]=max(maxima[k],s["gearLoad"][k])
            self.assertGreater(min(maxima),1000.)
            results.append(maxima)
        for k in range(3):self.assertGreater(results[1][k],results[0][k])
        self.assertGreater(abs(results[2][2]-results[2][1]),10000.+abs(results[1][2]-results[1][1]))


if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
