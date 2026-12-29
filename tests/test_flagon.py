# SPDX-License-Identifier: GPL-3.0-or-later
"""Su-15TM native host tests. Each pair changes one simulator condition."""
import json
import math
import os
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator,Rejected

DLL=None
ID="Su-15TM"
FLEET=json.loads((ROOT/"data/fleet.json").read_text("utf8"))
FIT=FLEET[ID]
SHELL=json.loads((ROOT/"data/shells"/(ID+".json")).read_text("utf8"))
PLAN=dict(aircraft=ID,runway=2,scenario=0,physicsHz=480,weather=0,assist=False,
          assistLevel=0,fuel=.75,seed=1516,loadout=3)
RACK=dict(sandbox=1,testHeight=4200.,testPitch=4.3,testSpeed=185.,testGear=False,
          testPower=.6,testBank=0.,testSink=0.)
APPROACH=dict(RACK,testHeight=4.,testPitch=3.8,testSpeed=86.,testSink=1.2,testGear=True,testPower=.47)


class Flagon(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def start(self,**options):
        return self.sim.start(**dict(PLAN,**options))

    def functional(self,p):
        self.assertEqual(p["own"]["id"],ID)
        self.assertEqual(p["own"]["end"],0)
        self.assertEqual(len(p["state"]["crew"]),1)
        self.assertEqual(len(p["state"]["engines"]),2)
        self.assertEqual(len(p["own"]["flapJets"]),2)
        self.assertEqual(len(p["own"]["legs"]),3)
        self.assertTrue(all(math.isfinite(p["state"][k]) for k in ("tas","pitch","roll","nz","agl")))

    def test_type_and_carrying_structure(self):
        rows={r["id"]:r for r in self.sim.request("info")["aircraft"]}
        self.assertTrue(rows[ID]["player"])
        self.assertFalse(rows["Su-27S"]["player"])
        p=self.start()
        self.functional(p)
        self.assertEqual(p["state"]["rounds"],0)
        self.assertEqual(p["own"]["eye"],SHELL["eye"])
        self.assertEqual(p["state"]["serviceLife"],2300)
        self.assertEqual(FIT["engine_count"],2)
        self.assertAlmostEqual(p["state"]["mass"],10874.+5010.*.75,delta=.07)
        self.assertEqual([e["id"] for e in FIT["engines"]],["R13-300","R13-300"])
        parts={m["id"]:m for m in self.sim.request("inspection",slot=0)["members"]}
        self.assertEqual([parts[i]["parent"] for i in (7,8,11,13,14,15)],[0,0,2,1,3,4])
        self.assertNotIn(12,parts)
        for j in range(2):
            a,b,radius=SHELL["engineCases"][j]
            self.assertAlmostEqual(parts[7+j]["center"][2],(a+b)*.5,delta=.0002)
            self.assertAlmostEqual(parts[7+j]["half"][0],radius,delta=.0002)
        self.assertTrue(p["state"]["windscreen"]["heatable"])
        self.assertEqual(p["state"]["windscreen"]["wipers"],-1)
        with self.assertRaises(Rejected):
            self.sim.frame(1,buttons=[["wipers",1.]])
        print("Su-15TM nominal mass and eye",p["state"]["mass"],p["own"]["eye"])

    def test_lateral_commands_and_pitch(self):
        cases=[]
        for sign in (-1.,1.):
            self.start(**RACK)
            p=self.sim.frame(216,axes={"roll":sign*.42,"pitch":sign*.15,"yaw":sign*.14,"throttle":.62})
            self.functional(p)
            s=p["state"];left,right=p["own"]["servos"]
            self.assertLess(left[1]*right[1],0.)
            self.assertGreater(abs(left[3]-right[3]),.001)
            self.assertLess(max(abs(left[1]),abs(right[1])),math.radians(18.8))
            self.assertGreater(abs(left[4]),.001)
            self.assertAlmostEqual(left[4],right[4],delta=.003)
            cases.append([s["pDegS"],s["qDegS"],s["rDegS"]])
        self.assertLess(cases[0][0]*cases[1][0],0.)
        self.assertLess(cases[0][1],cases[1][1])
        print("Opposite inputs p/q/r deg/s",cases)

    def test_landing_mass_and_rolling_touchdown(self):
        def land(**change):
            self.start(**dict(APPROACH,**change))
            peak=[0.]*3
            stroke=[0.]*3
            # At the 480 Hz trial rate the second main can land fewer
            # than eight frames later. Resolve each contact, then measure
            # the peak and impulse independently of the first-touch order.
            first=[None]*3
            peak_time=[None]*3
            impulse=[0.]*3
            for _ in range(864):
                p=self.sim.frame(1)
                self.functional(p)
                for j,(wheels,assembly) in enumerate(zip(p["state"]["tyres"],p["own"]["strutMotion"],strict=True)):
                    self.assertEqual(len(wheels),2 if j==0 else 1)
                    if assembly:
                        self.assertAlmostEqual(sum(assembly[:3]),sum(w["stroke"] for w in wheels)/len(wheels),delta=.000005)
                for i,force in enumerate(p["state"]["gearLoad"]):
                    if force>10. and first[i] is None:first[i]=int(p["tick"])
                    if force>peak[i]:
                        peak[i],peak_time[i]=force,int(p["tick"])
                    impulse[i]+=force/p["hz"]
                stroke=[max(a,b) for a,b in zip(stroke,p["own"]["compression"],strict=True)]
            self.assertTrue(all(t is not None for t in first))
            return peak,stroke,first,peak_time,impulse
        low,x,*_=land(fuel=.15)
        high,y,*_=land(fuel=1.)
        left,_,lf,lp,li=land(testBank=-.74)
        right,_,rf,rp,ri=land(testBank=.74)
        print("Touchdown force N / stroke m 15%",low,x,"full",high,y,"banks",left,right)
        self.assertTrue(all(a>0. and b>a for a,b in zip(low[1:],high[1:],strict=True)))
        print("Main contacts, peaks, impulses N·s",lf,rf,lp,rp,li,ri)
        self.assertLess(lf[1],lf[2])
        self.assertLess(rf[2],rf[1])
        for a,b in [(1,2),(2,1)]:
            self.assertAlmostEqual(lf[a],rf[b],delta=1)
            self.assertGreaterEqual(lp[a],lf[a])
            self.assertGreaterEqual(rp[b],rf[b])
            self.assertAlmostEqual(left[a],right[b],delta=.009*left[a])
            self.assertAlmostEqual(li[a],ri[b],delta=.02*li[a])
        self.assertGreater(max(y[1:]),max(x[1:]))

    def test_steering(self):
        for scenario in (1,2):
            self.start(scenario=scenario)
            for direction in (-1.,1.):
                p=self.sim.frame(288,axes={"yaw":direction*.7,"throttle":.11},buttons=[["parking",0.]])
                self.functional(p)
                self.assertTrue(p["state"]["wow"])
                if scenario==1:self.assertAlmostEqual(p["own"]["noseSteer"],0.,delta=.002)
                else:self.assertGreater(direction*p["own"]["noseSteer"],.18)
                self.assertAlmostEqual(p["own"]["legSteer"][1],0.,delta=.0001)
                self.assertAlmostEqual(p["own"]["legSteer"][2],0.,delta=.0001)

    def test_lamp_drive_and_canopy(self):
        f=self.start(scenario=1)
        self.assertGreater(f["own"]["canopy"],.99)
        self.assertFalse(f["state"]["powered"])
        power=self.sim.frame(180,buttons=[["power",1.],["landing_lights",1.],["canopy",0.]])
        self.assertTrue(power["state"]["powered"])
        self.assertGreater(power["own"]["lampAngle"],0.)
        self.assertGreater(power["own"]["lampAmps"],0.)
        dark=self.sim.frame(120,buttons=[["power",0.]])
        held=self.sim.frame(240)
        self.assertFalse(held["state"]["powered"])
        self.assertFalse(held["own"]["landing"])
        self.assertAlmostEqual(dark["own"]["lampAngle"],held["own"]["lampAngle"],delta=.001)
        self.assertEqual(held["own"]["lampAmps"],0.)
        self.sim.frame(240,buttons=[["power",1.],["window_heat",1.]])
        for _ in range(8):p=self.sim.frame(240)
        self.assertLess(p["own"]["canopy"],.001)
        self.assertTrue(p["state"]["windscreen"]["heat"])
        self.assertAlmostEqual(p["own"]["lampAngle"],math.radians(84.),delta=.003)
        taxi=self.sim.frame(288,buttons=[["taxi_lights",1.]])
        self.assertTrue(taxi["own"]["taxi"] and not taxi["own"]["landing"])
        self.assertAlmostEqual(taxi["own"]["lampAngle"],math.radians(69.),delta=.004)
        print("Powered, held, landing and taxi lamp angles rad",
              [r["own"]["lampAngle"] for r in [power,held,p,taxi]])

    def test_flap_lines_and_isolated_engine(self):
        cases=[]
        for cut in (None,0,1):
            self.start(**dict(RACK,testPitch=7.2,testSpeed=106.,testFlaps=1.,testGear=True,testPower=.72))
            for _ in range(5):p=self.sim.frame(120,axes={"throttle":.69})
            self.assertTrue(all(j["kgS"]>0. for j in p["own"]["flapJets"]))
            if cut is not None:self.sim.frame(1,buttons=[["engine"+str(cut+1),0.]])
            for _ in range(6):p=self.sim.frame(120,axes={"throttle":.69})
            self.functional(p)
            jets=p["own"]["flapJets"]
            engines=p["state"]["engines"]
            for j in range(2):
                self.assertLessEqual(jets[j]["fraction"],.046001)
                if j==cut:
                    self.assertEqual(jets[j]["kgS"],0.)
                    self.assertFalse(engines[j]["run"])
                else:
                    self.assertGreater(jets[j]["kgS"],.11)
                    self.assertGreater(jets[j]["pressurePa"],5000.)
            cases.append([round(v["kgS"],4) for v in jets]+[p["state"]["rDegS"],p["state"]["nz"]])
        print("Blowing kg/s, yaw deg/s and g, both / port out / starboard out",cases)
        self.assertLess(cases[1][2]*cases[2][2],0.)

    def test_supply_and_clock(self):
        points=[]
        for hz in (240,480):
            initial=self.start(**dict(RACK,physicsHz=hz))
            flow=0.
            for i in range(48):
                p=self.sim.frame(hz//24,axes={"throttle":.742,"pitch":.035,"roll":-.036})
                self.functional(p)
                s=p["state"]
                self.assertAlmostEqual(s["mass"]-s["fuel"],10874.,delta=.05)
                self.assertAlmostEqual(sum(t["kg"] for t in s["tanks"]),s["fuel"],delta=.03)
                flow+=sum(e["flow"] for e in s["engines"])/(24.*3600.)
            consumed=initial["state"]["fuel"]-s["fuel"]
            self.assertAlmostEqual(consumed,flow,delta=.05)
            points.append((s["tas"],s["nz"],s["alpha"],consumed,flow))
        print("Matched 2 s TAS, g, alpha, fuel debit and integral",points)
        for a,b,tol in zip(points[0],points[1],[.34,.085,.185,.051,.051],strict=True):
            self.assertAlmostEqual(a,b,delta=tol)

    def test_ground_start_and_climb(self):
        self.start(scenario=1,fuel=.58)
        self.sim.frame(1,buttons=[["start",1.]])
        for index in range(180):
            p=self.sim.frame(240,axes={"throttle":0.})
            self.functional(p)
            if p["state"]["generator"] and all(e["n2"]>55. for e in p["state"]["engines"]):break
        self.assertTrue(p["state"]["powered"] and p["state"]["generator"])
        self.assertTrue(all(e["n2"]>55. for e in p["state"]["engines"]))
        self.assertLess(p["own"]["canopy"],.01)
        self.assertLess(p["state"]["tas"],3.)
        print("Cold run-up ready s",(index+1)/2,"pressure",p["state"]["pressure"])
        self.sim.frame(1,buttons=[["parking",0.],["flaps",25./45.]])
        airborne=False
        requested=False
        for step in range(320):
            s=p["state"]
            target=3.32+7.25*max(0.,min(1.,(s["cas"]-63.)/25.))
            pitch=max(-.25,min(.37,(target-s["pitch"])*.063-s["qDegS"]*.018))
            bank=max(-.18,min(.18,-.043*s["roll"]-.005*s["pDegS"]))
            command=[]
            if not s["wow"] and s["agl"]>5.5:
                airborne=True
                if not requested:command=[["gear",0.],["flaps",0.]];requested=True
            p=self.sim.frame(60,axes={"pitch":pitch,"roll":bank,"throttle":.96},buttons=command)
            self.functional(p)
            if airborne and p["state"]["agl"]>80. and max(p["own"]["legs"])<.01:break
        print("Simulator ground / climb s",(step+1)/8,"TAS, altitude, nose angle and legs",
              p["state"]["tas"],p["state"]["agl"],p["state"]["pitch"],p["own"]["legs"])
        self.assertTrue(airborne and p["state"]["agl"]>80.)
        self.assertLess(max(p["own"]["legs"]),.01)


if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
