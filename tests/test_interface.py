# SPDX-License-Identifier: GPL-3.0-or-later
from pathlib import Path
import ctypes
import os
from unittest.mock import patch
import json
import math
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator, Rejected

DLL = None
WASM = None


def flight_trace(sim):
    for aircraft in ["F-20", "MiG-29A", "F-15C", "J-7G", "J-10A", "J-8I", "F-CK-1A"]:
        sim.start(aircraft=aircraft, weather=1)
        for axes in [{}, {"roll":.15,"pitch":.12},{"roll":-.13,"pitch":.05},{"throttle":.7},{}]:
            f=sim.frame(60,axes=axes)
            yield [f["tick"],*f["own"]["position"],*f["own"]["angles"],f["state"]["tas"],f["state"]["fuel"]]


class Contract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def test_residual_cockpit(self):
        # With one commanded shutdown the live machine and the coasting
        # one must remain distinguishable after the FDM hand-off.
        for part,count in [(1,1),(2,2)]:
            self.sim.start(aircraft="B737-800",scenario=0,weather=0,loadout=3,sandbox=1,
                           testPower=.71,testSpeed=215.,testHeight=7000.,testPitch=2.,
                           physicsHz=540,assist=False,assistLevel=0)
            before=self.sim.frame(3,buttons=[["engine1",0],["lamp_test",1],["panel_lights",1]])
            self.assertTrue(before["own"]["alarm"] and before["own"]["panelLights"])
            for _ in range(count):
                self.sim.request("fault",part=part,severity=2.)
                frame=self.sim.frame(30)
            state,body=frame["state"],frame["own"]
            self.assertEqual(body["end"],1)
            self.assertEqual(state["standbyGyro"]["mounted"],part==2)
            self.assertEqual(body["panelLights"],part==2)
            self.assertEqual(bool(body["alarm"]),state["powered"] and part==2)
            self.assertEqual([e["stage"] for e in state["engines"]],[4,3])
            self.assertEqual([m[4] for m in body["motors"]],[4,3])
            self.assertEqual(state["engines"][0]["thrust"],0.)
            self.assertGreater(state["engines"][1]["thrust"],0.)

    def test_released_gear(self):
        def separate():
            frame=self.sim.request("fault",part=14,severity=2.)
            for _ in range(4):
                if frame["own"].get("releasedGear"):break
                frame=self.sim.frame(1)
            part=next(d for d in frame["debris"] if d["part"]==14)
            last=next(d for d in frame["own"]["releasedGear"] if d["part"]==14)
            self.assertEqual(frame["own"]["legs"][1],0.)
            self.assertEqual(frame["state"]["gearLoad"][1],0.)
            self.assertEqual(frame["own"]["wheelRate"][1],0.)
            self.assertEqual(part["wheelTurn"],0.)
            return last

        for model in ("J-8I","Su-15TM","H-6N"):
            for mode in ("up","down","moving"):
                frame=self.sim.start(aircraft=model,sandbox=1,physicsHz=120,testHeight=1500.,
                                     testSpeed=140.,testPitch=2.,testGear=mode=="down",
                                     loadout=3,weather=0,assist=False,assistLevel=0)
                self.assertNotIn("releasedGear",frame["own"])
                if mode=="moving":frame=self.sim.frame(160,buttons=[["gear",1]])
                last=separate()
                self.assertAlmostEqual(last["travel"],frame["own"]["legs"][1],delta=.01)
                if mode!="moving":self.assertEqual(last["mechanism"],frame["own"]["mechanism"][1])
                else:self.assertTrue(.1<last["travel"]<.9)
                again=self.sim.frame(8,buttons=[["gear",int(mode=="up")]])
                self.assertEqual(last,next(d for d in again["own"]["releasedGear"] if d["part"]==14))

        self.sim.start(aircraft="J-8I",sandbox=1,testTouchdown=True,testHeight=.2,testPitch=2.,
                       testSpeed=72.,testSink=.65,physicsHz=540,loadout=3,weather=0,assist=False,assistLevel=0)
        for _ in range(36):
            rolling=self.sim.frame(8)
            rate=rolling["own"]["wheelRate"][1]
            if rate>25.:break
        self.assertGreater(rate,25.)
        last=separate()
        self.assertGreater(last["compression"],0.)
        for n in range(1,5):
            packet=self.sim.frame(1)
            turn=next(d["wheelTurn"] for d in packet["debris"] if d["part"]==14)
            expected=rate*(-math.expm1(-.29*n/540.))/.29
            self.assertAlmostEqual(math.remainder(turn-expected,math.tau),0.,delta=.0001)

    def test_initial_wheel_load(self):
        cfg=dict(aircraft="J-12",weather=0,runway=0,fuel=.75,loadout=0,physicsHz=540)
        for scenario in (1,2):
            start=self.sim.start(**cfg,scenario=scenario)
            state=start["state"]
            self.assertEqual(start["tick"],0)
            self.assertTrue(state["wow"])
            loads=state["gearLoad"]
            self.assertTrue(all(force>0. for force in loads))
            self.assertAlmostEqual(sum(loads)/(state["mass"]*9.80665),1.,delta=.005)
            self.assertAlmostEqual(loads[1],loads[2],delta=1.)
            for before,after in zip(loads,self.sim.frame(1)["state"]["gearLoad"]):
                self.assertLess(abs(after-before),.005*before)
        airborne=self.sim.start(**cfg,scenario=0)["state"]
        self.assertFalse(airborne["wow"])
        self.assertTrue(all(load==0. for load in airborne["gearLoad"]))

    def test_b52_wiper(self):
        cfg=dict(aircraft="B-52H",weather=0,sandbox=1,testHeight=1800,
                 testSpeed=170,testPitch=1,loadout=3,physicsHz=540)
        readings=[]
        for speed in (0,1,2):
            s=self.sim.start(**cfg)["state"]["windscreen"]
            self.assertTrue(s["heatable"])
            self.assertEqual(s["wipers"],0)
            f=self.sim.frame(81,buttons=[["wipers",speed]])
            state=f["state"]
            pane=state["windscreen"]
            readings.append((f["own"]["wipe"],state["electrical"]["loadW"]))
            self.assertEqual(pane["wipers"],speed)
            self.assertAlmostEqual(f["own"]["wipe"],.5-.5*math.cos(math.tau*pane.get("phase",0.)),delta=1.e-5)
        for i,amps in enumerate((1.8,2.9),1):
            self.assertGreater(readings[i][0],readings[i-1][0])
            self.assertAlmostEqual(readings[i][1]-readings[0][1],28.*amps,places=5)
        parked=self.sim.frame(900,buttons=[["wipers",0],["window_heat",1]])
        self.assertTrue(parked["state"]["windscreen"]["heat"])
        self.assertEqual(parked["own"]["wipe"],0.)
        self.sim.start(**cfg,testCold=True)
        off=self.sim.frame(54,buttons=[["power",0],["wipers",2]])
        self.assertFalse(off["state"]["powered"])
        self.assertEqual(off["own"]["wipe"],0.)

    def test_control_timeline(self):
        config=dict(aircraft="F-15C",weather=0,sandbox=1,testSpeed=190,
                    testHeight=1800,testPitch=1,loadout=0,assist=False,assistLevel=0)
        for hz in (30,60,120,240,360,480,540,720):
            with self.subTest(hz=hz):
                self.sim.start(**config,physicsHz=hz)
                # Out of order, including two transitions at the same
                # instant. A new body has only half a tick of flight.
                f=self.sim.frame(1,buttons=[["nav_lights",1,1.],["flaps",.5,.5],
                                            ["jettison",1,.5],["nav_lights",0]])
                events=[(e["key"],e["fraction"]) for e in f["events"] if e["key"]!="spawn"]
                self.assertEqual(events,[("nav_lights",0.),("flaps",.5),("jettison",.5),("nav_lights",1.)])
                self.assertEqual(f["state"]["supplySamples"],2)
                self.assertTrue(f["state"]["navigationLights"])
                self.assertTrue(f["debris"])
                for body in f["debris"]:
                    self.assertAlmostEqual(body["age"],.5/hz,delta=.000051)
                self.assertEqual(self.sim.frame()["state"]["supplySamples"],1)
        for phase in (0.,1.):
            self.sim.start(**config,physicsHz=540)
            body=self.sim.frame(1,buttons=[["jettison",1,phase]])["debris"][0]
            self.assertAlmostEqual(body["age"],(1.-phase)/540.,delta=.000051)
        self.sim.start(**config,physicsHz=540)
        self.sim.request("input",buttons=[["gear",1,.25]])
        self.assertFalse(self.sim.request("observe")["state"]["gearDown"])
        f=self.sim.frame()
        self.assertTrue(f["state"]["gearDown"])
        self.assertEqual(next(e["fraction"] for e in f["events"] if e["key"]=="gear"),.25)

    def test_same_release_time_across_clocks(self):
        # Two inert display stores. Their ages measure how much of a
        # half-second request elapsed *after* the same absolute command.
        for hz in (30,60,120,240,360,480,540,720):
            with self.subTest(hz=hz):
                start=self.sim.start(aircraft="Lightning-F6",weather=0,sandbox=1,testHeight=1800,
                                     testSpeed=190,testPitch=1,loadout=0,assist=False,physicsHz=hz)
                end=self.sim.frame(hz//2,buttons=[["jettison",1,.125]])
                event=next(e for e in end["events"] if e["key"]=="jettison")
                self.assertAlmostEqual((event["tick"]+event["fraction"])/hz,.0625,places=10)
                self.assertEqual([d["store"] for d in end["debris"]],[36,36])
                self.assertTrue(all(d["age"]==.4375 for d in end["debris"]))
                initial=start["state"]["mass"]-start["state"]["fuel"]
                remaining=end["state"]["mass"]-end["state"]["fuel"]
                self.assertAlmostEqual(initial-remaining,sum(d["mass"] for d in end["debris"]),delta=.02)

    def test_axis_and_button_batching(self):
        cfg=dict(aircraft="F-15C",physicsHz=540,weather=0,sandbox=1,
                 testSpeed=190,testHeight=1800,testPitch=1,loadout=0,assist=False)
        previous=dict(roll=-.27,pitch=.4,yaw=-.2,throttle=.56,brake=.1,brake_left=.4,brake_right=0.,split=-.1)
        current=dict(roll=.5,pitch=-.1,yaw=.3,throttle=.85,brake=.3,brake_left=.1,brake_right=.4,split=.25)
        actions=[["gear",1,1.75],["flaps",.5,2.25],["jettison",1,3.5],["airbrake",1,6.]]
        def run(sizes):
            self.sim.start(**cfg)
            offset=0
            events=[]
            for count in sizes:
                buttons=[[key,value,(stamp-offset)/count] for key,value,stamp in actions
                         if offset<=stamp<offset+count]
                ramp=dict(axes=current,prevAxes=previous)
                if count!=8:ramp["axisTicks"]=[offset,8]
                f=self.sim.frame(count,buttons=buttons,**ramp)
                events.extend(f["events"])
                offset+=count
            return events,f["tick"],f["own"],f["state"],f["debris"]
        reference=run([8])
        self.assertEqual(reference,run([2,3,3]))
        self.assertEqual(reference,run([1]*8))
        for invalid in ([-1,8],[2,2],[0,0],[0,8.5],[1]):
            with self.assertRaises(Rejected):
                self.sim.frame(1,axes=current,prevAxes=previous,axisTicks=invalid)
        self.assertEqual(self.sim.request("observe")["tick"],8)
        baseline=self.sim.request("observe")
        for bad in (["bad_name",1,.5],["mode",8,.75],["wipers",4,1.]):
            with self.assertRaises(Rejected):
                self.sim.frame(4,buttons=[["gear",0],bad])
            self.assertEqual(self.sim.request("observe"),baseline)
        # Holding a control does not resend a new throttle setting after
        # an engine start has returned the lever to idle.
        held=dict(throttle=.7,roll=0.,pitch=0.,yaw=0.)
        self.sim.start(**cfg)
        batch=self.sim.frame(8,axes=held,prevAxes=held,buttons=[["start",1,.25]])
        self.assertEqual(batch["state"]["throttle"],0.)
        self.sim.start(**cfg)
        for i in range(8):
            single=self.sim.frame(1,axes=held if not i else None,buttons=[["start",1]] if i==2 else [])
        self.assertEqual(batch["state"],single["state"])

    def test_parallel_tape_is_the_same_world(self):
        # Compare the entire decoded tree including optional groups.
        # Each session is single-owner and takes exactly the same steps.
        cfg = dict(aircraft="MiG-29A", physicsHz=480, weather=4, runway=0,
                   seed=29, weatherSeed=29, scenario=4, wingman="F-5A")
        inputs = [
            {"op":"frame","steps":i,"archive":True,"packedDebris":True,
             "axes":{"throttle":.74,"roll":.06},"director":bool(i%2)}
            for i in (1, 6, 11, 16, 24)
        ]
        self.sim.start(**cfg)
        reference = [self.sim.request(**request) for request in inputs]
        for workers in (0, 1, 3):
            with self.subTest(workers=workers), patch.dict(os.environ, PAC_FRAME_WORKERS=str(workers)), Simulator(DLL) as probe:
                probe.start(**cfg)
                slots = probe.lib.ac_recorded_slots
                slots.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int), ctypes.c_int]
                slots.restype = ctypes.c_int
                recorded = probe.lib.ac_recorded_frame
                recorded.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_char_p)]
                recorded.restype = ctypes.c_char_p
                separate = ctypes.c_char_p()
                def sample(data):
                    result = json.loads(recorded(probe.handle, data, ctypes.byref(separate)))
                    if separate.value:
                        self.assertNotIn("members", result)
                        result["members"] = json.loads(separate.value)
                        count = slots(probe.handle, None, 0)
                        visible = (ctypes.c_int * count)()
                        self.assertGreater(count, 0)
                        self.assertEqual(slots(probe.handle, visible, count - 1), 0)
                        self.assertEqual(slots(probe.handle, visible, count), count)
                        self.assertEqual(list(visible), [result["slot"]] + [a["slot"] for a in result["peers"]])
                    else:
                        self.assertEqual(slots(probe.handle, None, 0), 0)
                    return result
                for request, expected in zip(inputs, reference):
                    self.assertEqual(sample(json.dumps(request).encode()), expected)
                self.assertFalse(sample(b"{")["ok"])
                self.assertIsNone(separate.value)
                last = sample(b'{"op":"frame","steps":1}')
                self.assertNotIn("members", last)
                self.assertEqual(last["tick"], reference[-1]["tick"] + 1)

    def test_air_exercise_slots_and_starts(self):
        cfg = dict(aircraft="F-20", wingman="F-5A", opponent="J-8I", opposingWingman="F-CK-1A",
                   physicsHz=120, weather=0, runway=0)
        for scenario, distance in [(5, 22500), (8, 5750), (9, 32000), (10, 32000), (11, 1725)]:
            with self.subTest(scenario=scenario):
                player = self.sim.start(**cfg, scenario=scenario)
                view = self.sim.request("observe", director=True)
                peers = view["peers"]
                expected = [(1, "J-8I")]
                if scenario in (5, 10):
                    expected = [(0, "F-5A"), (1, "J-8I"), (1, "F-CK-1A")]
                self.assertEqual([(p["team"], p["id"]) for p in peers], expected)
                self.assertEqual([p["slot"] for p in peers], list(range(1, len(expected)+1)))
                own = view["own"]["position"]
                other = next(p for p in peers if p["team"] == 1)["position"]
                # Approximate horizontal distance is enough to distinguish
                # the starts. The runway projection includes a 475 m offset.
                north = (other[0]-own[0])*111100
                east = (other[1]-own[1])*111100*math.cos(math.radians(own[0]))
                self.assertAlmostEqual(math.hypot(north, east), math.hypot(distance, 475),
                                       delta=.006*distance)
                if scenario in (9, 10):
                    self.assertFalse(any(p["team"] for p in player["peers"]))
                frame = self.sim.frame(120)
                self.assertEqual(frame["objective"], 0)
                # At 32 km the opponent flies head-on and shows the radar
                # its smallest echo. It comes into range within seconds.
                for _ in range(7 if scenario in (9, 10) else 0):
                    if any(not t["friendly"] for t in frame["state"]["tracks"]):
                        break
                    frame = self.sim.frame(120)
                self.assertTrue(any(not t["friendly"] for t in frame["state"]["tracks"]))
                if scenario == 10:
                    self.assertTrue(any(t["friendly"] for t in frame["state"]["tracks"]))

    def test_air_exercise_compatibility(self):
        # Clear air: a cloud between the two would hide the opponent.
        legacy = self.sim.start(scenario=8, duelLayout=0, weather=0)
        current = self.sim.start(scenario=8, weather=0)
        self.assertEqual(legacy["own"]["position"], current["own"]["position"])
        self.assertNotEqual(legacy["peers"][0]["position"], current["peers"][0]["position"])
        for wrong in (dict(scenario=12), dict(scenario=8, duelLayout=2), dict(scenario=9, players=2),
                      dict(scenario=10, opposingWingman="Trident-1E"),
                      dict(scenario=10, wingman="Tu-154"), dict(scenario=11, opponent="B737-800")):
            with self.subTest(config=wrong), self.assertRaises(Rejected):
                self.sim.start(**wrong)

    def test_wing_wake(self):
        """One aircraft meets no wake. The field is off where a recording asks."""
        for extra in ({},{"wingWake":1},{"wingWake":0}):
            self.sim.start(scenario=0,weather=0,**extra)
            wake=self.sim.frame(12)["state"]["wingWake"]
            self.assertEqual([wake[k] for k in ("north","east","up","across")],[0,0,0,0])
            self.assertEqual(wake["circulation"]!=0,extra.get("wingWake",1)!=0)

    def test_take_off_convenience(self):
        # source: 0 keyboard, 2 stick. A recording made before the setting
        # leaves it out and keeps the rule of its time.
        for extra,level,source,held in [({"flightConvenience":False},2,0,True),({"flightConvenience":False},0,2,True),
                                        ({"flightConvenience":True},2,0,False),({"flightConvenience":True},0,2,False),
                                        ({},2,0,False),({},0,0,True),({},2,2,True)]:
            with self.subTest(extra=extra,level=level,source=source):
                start=self.sim.start(scenario=2,weather=0,assist=level>0,assistLevel=level,**extra)
                self.assertTrue(start["state"]["parking"])
                frame=self.sim.frame(30,axes={"throttle":.9,"source":source})
                self.assertEqual(frame["state"]["parking"],held)
        # A brake the pilot has set stays set.
        self.sim.start(scenario=2,weather=0,flightConvenience=True)
        frame=self.sim.frame(30,axes={"throttle":.9,"source":2},buttons=[["parking",1]])
        self.assertTrue(frame["state"]["parking"])

    def test_inspect_does_not_advance(self):
        self.sim.start(aircraft="MiG-29A")
        a=self.sim.frame(12)
        report=self.sim.request("inspection")
        self.assertEqual(a["tick"],report["tick"])
        self.assertEqual([p["id"] for p in report["members"] if p["payload"]>0],[24,25,26,27,28,29])
        self.assertEqual(self.sim.frame(1)["tick"],a["tick"]+1)

    def test_hours_do_not_tear_paint(self):
        poses=[self.sim.request("stand",config=dict(aircraft="MiG-29A",lifeHours=h,
                initialHealth=1.,scenario=0),steps=3) for h in [0,2500,5000]]
        self.assertEqual(poses[0]["own"]["finishAge"],0)
        self.assertLess(poses[1]["own"]["finishAge"],poses[2]["own"]["finishAge"])
        for f in poses:
            self.assertGreater(f["state"]["integrity"],.99)
            self.assertFalse(any(p["detached"] or p.get("openedM2",0)>0 or
                                 p["lostSkin"]>0 for p in f["own"]["damage"]))

    def test_design_life_and_seed(self):
        for aircraft, hours in (("MiG-29A",2500),("F-20",4000)):
            old=self.sim.start(aircraft=aircraft,wearMode=2,seed=3,serviceLife=12)["state"]
            repeat=self.sim.start(aircraft=aircraft,wearMode=2,seed=3)["state"]
            another=self.sim.start(aircraft=aircraft,wearMode=2,seed=87)["state"]
            self.assertEqual(old["serviceLife"],hours)
            self.assertEqual(old,repeat)
            self.assertNotEqual(old["lifeHours"],another["lifeHours"])
            self.assertGreater(old["lifeHours"],hours*.9)
            self.assertLess(old["integrity"],1.)
        frame=self.sim.start(aircraft="MiG-29A",scenario=4)
        first=next(a for a in frame["peers"] if a["id"]=="F-5A")
        self.assertEqual([m[0] for m in first["mounts"]],[0,0,10,10,0,0])
        self.assertEqual(len(first["motors"]),2)

    def test_jet_fan_phase(self):
        # The same engine drives both intakes of the F-20. Its phase is
        # independent of snapshot cadence, and repeats on a fresh flight.
        def capture(group):
            self.sim.start(aircraft="F-20", scenario=0, weather=0, seed=28, physicsHz=480)
            values = []
            for _ in range(96 // group):
                m = self.sim.frame(group, axes={"throttle": .12})["own"]["motors"][0]
                self.assertTrue(-math.pi-.00001 <= m[14] <= math.pi+.00001)
                values.append(m[14])
            return values
        dense = capture(1)
        self.assertEqual(dense[11::12], capture(12))
        steps = [math.remainder(b-a, math.tau) for a,b in zip(dense, dense[1:])]
        self.assertTrue(all(0. < step < math.pi for step in steps))
        # The same N1 that drives the inlet tones must advance the fan on
        # the model, independent of nacelle size. The wire rounds N1 to 1e-4.
        for model, rpm, count in (("B737-800",5175,2), ("A320-214",5000,2), ("A340-313",4785,4)):
            self.sim.start(aircraft=model, sandbox=1, testHeight=1500, testSpeed=138,
                           testPitch=0., testSink=0., testGear=False, physicsHz=480, weather=0)
            fans = self.sim.frame(1)["own"]["motors"]
            self.assertEqual(len(fans), count)
            for fan in fans:
                self.assertTrue(0. < fan[14] < math.pi)
                self.assertAlmostEqual(fan[14], math.tau*rpm*fan[0]/(60*480), delta=.000064)

    def test_clock_and_log(self):
        self.sim.start(aircraft="F-20",environmentRate=0,pilotTolerance=0)
        a=self.sim.frame(540,archive=True)
        self.assertEqual(a["hz"],540)
        self.assertEqual(a["state"]["time"],1)
        self.assertEqual(a["state"]["environmentTime"],0)
        self.assertEqual(a["state"]["crew"][0]["tolerance"],0)
        self.assertIn("equipment",a["members"][1])
        f=self.sim.frame(1,buttons=[["nav_lights",0],["landing_lights",0]])
        self.assertEqual(len(f["events"]),2)
        self.assertEqual(f["events"][0]["timeMs"],1000)
        self.assertLess(f["events"][0]["seq"],f["events"][1]["seq"])

    def test_weather(self):
        a=self.sim.start(weather=0,wind_north=3.8,wind_east=-2.61,temperature=9.,pressure_msl=1014.5)
        self.assertAlmostEqual(a["state"]["wind"][0],3.8,places=2)
        self.assertAlmostEqual(a["state"]["wind"][1],-2.61,places=2)
        with self.assertRaises(Rejected):
            self.sim.start(wind_north=-4.,wind_east=2.,pressure_msl=-4.,temperature=3.)

    def test_weather_sample(self):
        for weather in (0,2):
            self.sim.start(weather=weather,aircraft="F-15C",seed=146)
            a=self.sim.frame(12)["state"]
            b=self.sim.request("observe")["state"]
            self.assertEqual(a["atmosphere"],b["atmosphere"])
            sample=a["atmosphere"]
            self.assertAlmostEqual(sample["wingWindDelta"],sample["shear"]*2,delta=.00016)
            self.assertEqual(sample["wingWindDelta"]==0,weather==0)

    def test_liner_load(self):
        samples,loads=[],[]
        for fuel in (0.,.75,1.):
            f=self.sim.request("stand",config={"aircraft":"B737-800","fuel":fuel,"loadout":3},
                               parked=True,steps=48)
            for _ in range(23):f=self.sim.request("stand",steps=48)
            y=f["own"]["rails"][0][-5]*.0001
            stroke=f["own"]["compression"]
            self.assertAlmostEqual(stroke[1],stroke[2])
            samples.append((y,stroke[1]))
            loads.append(f["state"]["mass"])
        # The tabulated travel belongs to 75% fuel. The gas stiffens as it closes.
        table=json.loads((Path(__file__).resolve().parents[1]/"data/strut-travel.json").read_text("utf-8"))
        self.assertAlmostEqual(samples[1][1],table["B737-800"]["static_m"],places=4)
        rate=[(b[1]-a[1])/(n-m) for a,b,m,n in zip(samples,samples[1:],loads,loads[1:])]
        self.assertGreater(rate[0],rate[1])
        self.assertGreater(rate[1],0.)
        # Compare wing relative to the unloaded fuselage. A full fuel
        # selection has no passenger and freight mass on this stand.
        self.assertAlmostEqual(samples[2][0]-samples[0][0],-.10,delta=.008)

    def test_assisted_cross_gust(self):
        bank=[]
        for assist in (True,False):
            self.sim.start(aircraft="F-15C",weather=3,assist=assist,bareControls=not assist,scenario=0,physicsHz=480)
            s=self.sim.frame(1200)["state"]
            self.assertEqual(s["assist"],assist)
            self.assertGreater(abs(s["atmosphere"]["wingWindDelta"]),.1)
            bank.append(abs(s["roll"]))
        self.assertGreater(bank[0],.05)
        self.assertLess(bank[0],.65*bank[1])

    def test_cockpit_drives(self):
        for model in ("J-7G","F-20","MiG-29A","F-15C"):
            cfg={"aircraft":model,"scenario":0,"loadout":3}
            self.sim.start(**cfg)
            f=self.sim.frame(24,axes={"throttle":.82,"split":.4,"brake_left":.8},
                             buttons=[["trim",.55],["roll_trim",-.15],["yaw_trim",.2]])["state"]
            self.assertAlmostEqual(f["pitchTrim"],.55)
            self.assertAlmostEqual(f["column"][1],.38*.55,places=3)
            self.assertLess(f["column"][0],0.)
            self.assertGreater(f["column"][2],0.)
            self.assertGreater(f["pedal"][0],f["pedal"][1])
            twin=len(f["engines"])==2
            self.assertAlmostEqual(f["engines"][0]["lever"],.492 if twin else .82,places=3)
            if twin:self.assertAlmostEqual(f["engines"][1]["lever"],.82,places=3)

    def test_handbook_stand(self):
        for model in ("MiG-29A","F-15C","J-7G","F-20"):
            frame=self.sim.request("stand",config={"aircraft":model,"loadout":3})
            radar=frame["scanner"]
            self.assertEqual(len(radar["size"]),3)
            self.assertTrue(min(radar["size"])>0 and radar["center"][2]<0)
            self.assertTrue(0<radar["sweep"]<90 and radar["rate"]>0)
            self.assertEqual(frame["seat"]["drogues"],2 if model=="MiG-29A" else 1)
            self.assertGreater(frame["seat"]["mass"],0)
        other=self.sim.request("stand",config={"aircraft":"J-12","loadout":3})
        self.assertNotIn("scanner",other)
        self.assertGreater(other["seat"]["mass"],0)
        self.assertNotIn("seat",self.sim.request("stand",config={"aircraft":"A340-313","loadout":3}))

    def test_new_transport_seats(self):
        for model, count in (("B737-800",2),("H-6N",4),("B-52H",5)):
            start=self.sim.start(aircraft=model,scenario=0,loadout=3)
            crew=start["state"]["crew"]
            self.assertEqual(len(crew),count)
            self.assertEqual(crew[0]["eye"],start["own"]["eye"])
            self.assertLess(crew[0]["eye"][0],0.)
            self.assertAlmostEqual(-crew[0]["eye"][0],crew[1]["eye"][0])
            self.assertEqual(len({tuple(person["eye"]) for person in crew}),count)
            if model=="B737-800":
                self.assertFalse(start["own"]["escape"]["available"])
                self.assertNotIn("seat",self.sim.request("stand",config=dict(aircraft=model,loadout=3)))
                self.assertAlmostEqual(crew[1]["eye"][2],-15.251,places=3)
                cold=self.sim.start(aircraft=model,scenario=1,loadout=3)
                self.assertFalse(cold["state"]["powered"])
                self.assertTrue(cold["state"]["wow"])

    def test_nanchang_pair(self):
        base = dict(aircraft="J-12",loadout=0)
        fit = self.sim.request("loadout",config=base)
        self.assertEqual(fit["stations"], [12,12,0,0,0,0])
        self.assertEqual([set(v) for v in fit["options"][:2]], [{0,12,23}]*2)
        self.assertTrue(all(v==[0] for v in fit["options"][2:]))
        for stores in ([23,23,0,0,0,0],[0]*6,[12,12,0,0,0,0]):
            result=self.sim.request("loadout",config=dict(base,stations=stores))
            self.assertEqual(result["stations"],stores)
        live=self.sim.start(**base)
        self.assertTrue(live["own"]["escape"]["available"])
        self.assertFalse(live["state"]["radar"])
        after=self.sim.frame(steps=8,buttons=[["radar",1]])
        self.assertFalse(after["state"]["radar"])

    def test_fit(self):
        config={"aircraft":"MiG-29A","stations":[7,0,4,5,0,5]}
        fit=self.sim.request("loadout",config=config)
        self.assertEqual(fit["stations"],config["stations"])
        self.assertEqual(fit["mass"],[294,204])
        self.assertEqual(self.sim.request("loadout",config={"aircraft":"MiG-29A"})["stations"],[7,7,5,5,5,5])
        for op in ("stand","start"):
            rows=self.sim.request(op,config=config)["own"]["mounts"]
            self.assertEqual([row[0] for row in rows],config["stations"])
            self.assertEqual([row[6] for row in rows],[249,0,45,102,0,102])
            self.assertTrue(rows[4][7][0]<rows[2][7][0]<rows[0][7][0]<0)
        for bad in ([7,7,7,7,0,0],[2,0,0,0,0,0],[0,0,0,0,0,1],[5,5],[True]*6):
            with self.assertRaises(Rejected):
                self.sim.start(aircraft="MiG-29A",stations=bad)

    def test_barrel_history(self):
        for model,count,support in (("F-15C",6,4),("J-10A",2,1),("F-CK-1A",6,1)):
            cfg=dict(aircraft=model,scenario=0,loadout=3,physicsHz=120,weather=0)
            f=self.sim.request("loadout",config=cfg)["guns"][0]
            self.assertEqual((f["barrels"],f["support"]),(count,support))
            if model=="J-10A":
                self.assertIn("GSh-23",f["name"])
                self.assertLess(f["muzzle"][0],0.)
                self.assertLess(f["muzzle"][1],0.)
                self.assertGreater(f["halfSpacing"][0],0.)
            else:
                self.assertEqual(f["halfSpacing"],[0.,0.,0.])
            self.sim.start(**cfg)
            frame=self.sim.frame(29,axes={"cannon":True},buttons=[["arm",1]])
            shots=[ev for ev in frame["events"] if ev["key"]=="gun"]
            self.assertGreater(len(shots),count)
            self.assertEqual([e["barrel"] for e in shots],[i%count for i in range(len(shots))])
            self.assertTrue(all(e["gunName"]==f["name"] for e in shots))
            self.assertEqual([e["tracer"] for e in shots],[i%5==0 for i in range(len(shots))])
            self.assertTrue(all(e["muzzleJ"]>0. and sum(v*v for v in e["axis"])>.99 for e in shots))
            self.assertTrue(all(o["tracer"] or not o["traceLight"] for o in frame["objects"]))
            self.assertEqual([o["barrel"] for o in frame["objects"]],[e["barrel"] for e in shots])
            meter=frame["state"]["combat"]["feeds"][0]
            self.assertEqual(meter["nextBarrel"],len(shots)%count)
            self.assertAlmostEqual(meter["heatJ"],sum(meter["barrelJ"]),delta=.04)
            self.assertTrue(all(value>0. for value in meter["barrelJ"]))

    def test_gun_belts(self):
        # Loadouts choose a response per real feed. Test bodies keep a
        # separate identity, even when the receiver also carries a gun.
        def active(frame):
            return [g["roundKind"] for g in frame["state"]["combat"]["feeds"]]
        for airframe,selected in (("F-20",[1,3]),("J-12",[3,2]),("J-10A",[1]),
                                  ("F-15C",[3]),("F-CK-1A",[2]),("J-7G",[3]),("MiG-29A",[2])):
            base=dict(aircraft=airframe,scenario=0,weather=0,loadout=3,physicsHz=120)
            plan=dict(base,gunBelts=selected)
            normal=self.sim.request("loadout",config=base)
            fit=self.sim.request("loadout",config=plan)
            self.assertEqual([g["roundKind"] for g in fit["guns"]],selected)
            self.assertEqual([g["standardKind"] for g in fit["guns"]],
                             [g["roundKind"] for g in normal["guns"]])
            self.assertEqual(fit["mass"],normal["mass"])
            self.assertEqual(fit["stations"],normal["stations"])
            initial=self.sim.start(**plan)
            self.assertEqual(active(initial),selected)
            event=self.sim.frame(1,axes={"cannon":True},buttons=[["arm",1]])
            self.assertEqual([e["roundKind"] for e in event["events"] if e["key"]=="gun"],selected)
            self.assertEqual([o["roundKind"] for o in event["objects"]],selected)
            self.assertEqual(event["state"]["rounds"],initial["state"]["rounds"]-len(selected))
            self.assertEqual(active(self.sim.start(**base)),[g["roundKind"] for g in normal["guns"]])
        for invalid in (False,{},[3],[0,0,0],[True,1],[0,"2"],[0,2.5],[-1,0],[3,4]):
            with self.assertRaises(Rejected):
                self.sim.request("loadout",config=dict(aircraft="F-20",gunBelts=invalid))
        with self.assertRaises(Rejected):
            self.sim.start(aircraft="B737-800",gunBelts=[1])
        dual=self.sim.start(aircraft="F-20",scenario=4,wingman="F-20",gunBelts=[3,2])
        self.assertEqual(active(dual),[3,2])
        self.assertEqual(active(self.sim.request("observe",slot=1)),[1,1])
        pair=[dict(aircraft="F-20",team=0,control=0,gunBelts=[1,3]),
              dict(aircraft="J-10A",team=1,control=1,gunBelts=[2])]
        self.assertEqual(active(self.sim.start(aircraft="F-20",scenario=8,participants=pair)),[1,3])
        self.assertEqual(active(self.sim.request("observe",slot=1)),[2])
        trial=self.sim.start(aircraft="J-10A",sandbox=2,gunBelts=[1],testGun=16,testRoundKind=2)
        self.assertEqual(active(trial),[1])
        self.assertEqual(trial["objects"][0]["roundKind"],2)

    def test_feed_meters(self):
        for aircraft,capacity in (("J-7G",[60]),("J-12",[80,120]),("F-15C",[940])):
            cfg=dict(aircraft=aircraft,scenario=0,loadout=3,physicsHz=120,weather=0)
            fixture=self.sim.request("loadout",config=cfg)["guns"]
            first=self.sim.start(**cfg)
            self.assertEqual([row["rounds"] for row in fixture],capacity)
            self.assertEqual(first["state"]["rounds"],sum(capacity))
            f=self.sim.frame(1,axes={"cannon":True},buttons=[["arm",1]])
            loads=f["state"]["combat"]["feeds"]
            self.assertEqual([row["rounds"] for row in loads],[n-1 for n in capacity])
            self.assertTrue(all(row["heatJ"]>0 and row["connected"] and row["coolingW"]>0. for row in loads))
            events=[ev for ev in f["events"] if ev["key"]=="gun"]
            self.assertEqual([e["feed"] for e in events],list(range(len(capacity))))
            self.assertEqual([e["articleId"] for e in events],[o["id"] for o in f["objects"]])
            if aircraft=="J-12":
                self.assertEqual([row["boreMm"] for row in loads],[30,23])
                self.assertGreater(loads[0]["heatJ"],loads[1]["heatJ"])
                self.assertLess(fixture[0]["muzzle"][0],0.)
                self.assertGreater(fixture[1]["muzzle"][0],0.)
            cool=self.sim.frame(60,axes={"cannon":False},buttons=[["arm",0]])["state"]["combat"]["feeds"]
            for before,after in zip(loads,cool):
                self.assertLess(after["heatJ"],before["heatJ"])
                self.assertEqual(after["rounds"],before["rounds"])

    def test_store_receiver(self):
        # A rail spends cooling capacity, not the cell carried into flight.
        start=self.sim.start(aircraft="J-7G",scenario=0,weather=0,physicsHz=120)
        initial=start["state"]["storeMeter"]
        self.assertEqual(initial["code"],14)
        self.assertFalse(initial["active"])
        running=self.sim.frame(60,buttons=[["arm",1]])["state"]["storeMeter"]
        self.assertTrue(running["active"])
        self.assertLess(running["cold"],initial["cold"])
        self.assertLess(running["temperature"],initial["temperature"])
        self.assertEqual(running["charge"],1.)
        for _ in range(3):
            self.assertEqual(running,self.sim.request("observe")["state"]["storeMeter"])
        off=self.sim.frame(30,buttons=[["arm",0]])["state"]["storeMeter"]
        self.assertGreater(off["phase"],running["phase"])  # motor coasts
        self.assertEqual(off["powerW"],0.)
        self.assertEqual(off["cold"],running["cold"])
        self.assertNotIn("storeMeter",self.sim.start(aircraft="B737-800",loadout=3)["state"])

        def replay(batches):
            self.sim.start(aircraft="F-15C",scenario=8,weather=0,physicsHz=120)
            ready=self.sim.frame(168,buttons=[["arm",1],["mode",2],["lock",1]])["state"]["storeMeter"]
            self.assertGreater(ready["reading"],0.)
            self.sim.frame(1,axes={"trigger":True})
            for n in batches:
                f=self.sim.frame(n,axes={"trigger":False})
            shot=next(x for x in f["objects"] if x["owner"]==0)
            sensor=shot["detector"]
            self.assertGreater(shot["motorSeconds"],0.)
            self.assertAlmostEqual(shot["motorSeconds"],shot["age"],delta=.001)
            self.assertEqual(shot["type"],ready["code"])
            self.assertEqual(shot["signalSource"],"active")
            self.assertAlmostEqual(shot["signalLevel"],sensor["reading"],places=4)
            self.assertAlmostEqual(shot["battery"],sensor["charge"],places=4)
            self.assertLess(sensor["charge"],ready["charge"])
            self.assertLess(sensor["housingC"],ready["housingC"])
            self.assertEqual(f["state"]["storeMeter"]["charge"],1.)
            return ready,sensor
        self.assertEqual(replay([50]),replay([1,16,15,18]))

    def test_station_choices_round_trip(self):
        for aircraft in ("F-20","MiG-29A","J-7G","F-15C"):
            for preset in range(4):
                cfg={"aircraft":aircraft,"loadout":preset}
                fit=self.sim.request("loadout",config=cfg)
                for i,w in enumerate(fit["stations"]):
                    self.assertIn(w,fit["options"][i],(aircraft,preset,i))
                    self.assertLess(w,len(fit["weights"]))
                for side in (0,1):
                    self.assertEqual(fit["mass"][side],sum(fit["weights"][w] for w in fit["stations"][side::2]))
                self.assertEqual(self.sim.request("loadout",config=dict(cfg,stations=fit["stations"])),fit)
        fit=self.sim.request("loadout",config={"aircraft":"J-7G"})
        self.assertEqual(fit["stations"],[14,14,13,13,0,0])
        self.assertEqual(fit["mass"],[198,198])
        # No public record shows the PL-2 on the J-7G, armament-service.csv.
        self.assertTrue(all({13,14}<=set(opts) and 12 not in opts for opts in fit["options"][:4]))
        self.assertEqual(fit["options"][4:],[[0],[0]])
        for op in ("stand","start"):
            data=self.sim.request(op,config={"aircraft":"MiG-29A","stations":[15,15,4,4,5,5]})
            self.assertEqual([r[0] for r in data["own"]["mounts"]],[15,15,4,4,5,5])

    def test_eagle_stations(self):
        cfg = dict(aircraft="F-15C", loadout=0)
        default = self.sim.request("loadout", config=cfg)
        self.assertEqual(default["stations"], [38,38,3,3,38,38,38,38])
        self.assertEqual(sum(default["mass"]), 6*157+2*86)
        self.assertEqual([41 in row for row in default["options"]],[True]*4+[False]*4)
        self.assertEqual([42 in row for row in default["options"]],[False]*4+[True]*4)
        older=self.sim.request("loadout",config=dict(cfg,stations=[2,2,2,2,42,42,42,42]))
        self.assertEqual(sum(older["mass"]),4*(86+231))
        for code in (16,37,38):
            fit=self.sim.request("loadout",config=dict(cfg,stations=[code]*8))
            self.assertEqual(fit["stations"],[code]*8)
            self.assertEqual(fit["weights"][code],157)
            self.assertTrue(all(set([16,37,38])<=set(r) for r in fit["options"]))
        old = self.sim.request("loadout", config=dict(cfg,stations=[6,6,3,3,6,6]))
        self.assertEqual(old["stations"], [0,0,3,3,6,6,6,6])
        self.assertEqual([6 in row for row in old["options"]],[False]*4+[True]*4)
        self.assertEqual(self.sim.request("loadout",config=dict(cfg,stations=[6,16,3,3,6,6]))["stations"],
                         [0,16,3,3,6,6,6,0])
        for pair in ([6,6,3,3,6,6,0,0],[6,6,3,3,6,6,16,16]):
            with self.assertRaises(Rejected):
                self.sim.request("loadout",config=dict(cfg,stations=pair))
        for op in ("stand","start"):
            f = self.sim.request(op, config=cfg)
            self.assertEqual([int(m[0]) for m in f["own"]["mounts"]], default["stations"])
            self.assertEqual(len({tuple(m[7]) for m in f["own"]["mounts"]}), 8)
        members = self.sim.request("inspection")["members"]
        parents={int(m["id"]):m["parent"] for m in members}
        self.assertEqual([parents[k] for k in range(28,32)], [0]*4)
        with self.assertRaises(Rejected):
            self.sim.start(aircraft="MiG-29A",stations=[0]*8)

    def test_wet_stations_are_distinct_from_legacy_missile_slots(self):
        choices={
            "F-15C":(17,0), "MiG-29A":(18,0), "F-20":(19,19), "F-5A":(20,20),
            "J-7G":(21,22), "J-12":(0,23), "J-10A":(24,25), "J-8I":(27,0),
            "F-CK-1A":(0,28), "B737-800":(0,0)
        }
        for aircraft,(center,paired) in choices.items():
            with self.subTest(aircraft=aircraft):
                cfg=dict(aircraft=aircraft,externalFuel=.35,centerTank=center,loadout=3)
                fit=self.sim.request("loadout",config=cfg)
                self.assertEqual(fit["centerOptions"],[0,center] if center else [0])
                self.assertEqual(fit["wingOptions"],[0,17] if aircraft=="F-15C" else [0])
                if paired:
                    self.assertIn(paired,fit["options"][0])
                    cfg["stations"]=[paired,paired,0,0,0,0]
                if aircraft=="F-15C":
                    self.assertTrue(all(16 in row for row in fit["options"]))
                    cfg["stations"]=[16]*8
                    cfg["wingTanks"]=[17,17]
                fit=self.sim.request("loadout",config=cfg)
                pose=self.sim.request("stand",config=cfg)["own"]
                n=8 if aircraft in ("F-15C","F-CK-1A") else 6
                self.assertEqual(len(fit["stations"]),n)
                self.assertEqual(fit["stations"],[row[0] for row in pose["mounts"][:n]])
                self.assertAlmostEqual(sum(fit["mass"]),sum(row[6] for row in pose["mounts"]),places=6)
                self.assertAlmostEqual(pose["externalFuelKg"],.35*pose["externalCapacityKg"],places=4)
                self.assertEqual(pose["centerTank"],center)
                for row in pose["mounts"]:
                    code=int(row[0])
                    self.assertAlmostEqual(fit["weights"][code],fit["dryWeights"][code]+.35*fit["capacity"][code])
                    if fit["capacity"][code] > 0:
                        self.assertAlmostEqual(row[8]+fit["dryWeights"][code],row[6],places=4)
                        self.assertEqual(row[9],fit["capacity"][code])
                        self.assertEqual(row[12]["openingM2"],0)
                        self.assertEqual(len(row[12]["apparentG"]),3)
                        self.assertNotIn("outlet",row[12])
        j10=self.sim.request("loadout",config={"aircraft":"J-10A"})
        self.assertEqual(j10["stations"],[0,0,26,26,14,14])
        self.assertEqual(j10["capacity"][26],0)
        j8=self.sim.request("loadout",config={"aircraft":"J-8I","centerTank":27,"externalFuel":.75})
        self.assertEqual(j8["stations"],[43,43,43,43,0,0])
        self.assertFalse(any(12 in options for options in j8["options"]))
        old=self.sim.request("loadout",config={"aircraft":"J-8I","stations":[12,12,0,0,0,0]})
        self.assertEqual(old["stations"],[43,43,0,0,0,0])
        with self.assertRaises(Rejected):
            self.sim.request("loadout",config={"aircraft":"J-12","stations":[43,43,0,0,0,0]})
        self.assertEqual(j8["centerTank"],27)
        self.assertAlmostEqual(j8["capacity"][27],632.)
        self.assertAlmostEqual(sum(j8["mass"]),4*76+59+.75*632)

    def test_idf_tandem_belly_stations(self):
        cfg = dict(aircraft="F-CK-1A", physicsHz=480, loadout=0, weather=0)
        stock = self.sim.request("loadout", config=cfg)
        self.assertEqual(stock["stations"], [0, 0, 0, 0, 29, 29, 30, 30])
        self.assertEqual(stock["options"][6:], [[0, 30], [0, 30]])
        self.assertEqual(stock["centerOptions"], [0])
        for slot in (6, 7):
            rails = [0] * 8
            rails[slot] = 30
            single = self.sim.request("loadout", config=dict(cfg, stations=rails))
            self.assertEqual(single["weights"][30],182.)
            self.assertEqual(single["mass"], [91., 91.])
        legacy = self.sim.request("loadout", config=dict(cfg, stations=[0, 0, 31, 31, 29, 29]))
        self.assertEqual(legacy["stations"], [0, 0, 31, 31, 29, 29, 0, 0])
        cfg.update(stations=[28, 28, 31, 31, 29, 29, 30, 30], externalFuel=.75)
        start = self.sim.request("start", config=cfg)
        self.assertAlmostEqual(start["own"]["externalFuelKg"], .75 * .79 * 1041 * 2, places=4)
        self.assertEqual(len(start["own"]["mounts"]), 8)
        for _ in range(40):
            end = self.sim.frame(12)
        moved = start["own"]["externalFuelKg"] - end["own"]["externalFuelKg"]
        self.assertGreater(moved, 0.)
        self.assertAlmostEqual(start["state"]["mass"] - end["state"]["mass"],
                               start["state"]["fuel"] + moved - end["state"]["fuel"], delta=.025)

    def test_chingkuo_flaperon_differential(self):
        def response(speed, roll, packets=25):
            self.sim.start(aircraft="F-CK-1A", weather=0, scenario=0, seed=82, physicsHz=480,
                           assist=False, airStart={"height": 1800, "speed": speed}, loadout=3)
            for i in range(packets):
                packet = self.sim.frame(12, axes={"roll": roll},
                                        buttons=[["flaps", 1]] if not i else [])
            self.loaded = packet
            return packet["own"]["servos"], packet["own"]["angles"][0]

        craft = json.loads((ROOT/"data/fleet.json").read_text("utf8"))["F-CK-1A"]
        # The leading edge drive of src/sections.cpp. Its valve loop yields by
        # the unbalanced hinge moment over twice inertia, damping and gain.
        area, length = craft["area_m2"]*.043, craft["chord_m"]*.113
        inertia = max(.069, craft["mass_empty_equipped_kg"]*.043*.104*length**2*.326)
        stiffness = 2*inertia*53*51

        def nose_moment(packet, side):
            own = packet["own"]
            wind = -.069*math.radians(packet["state"]["alpha"])
            return own["qbar"]*area*length*.116*math.sin(own["servos"][side][2]-wind)

        # The air holds the flaps back at the higher speed. That shows only
        # once they have had the time to travel further.
        low, _ = response(105, 0., 125)
        slow = self.loaded
        high, _ = response(229, 0., 125)
        fast = self.loaded
        self.assertEqual(slow["state"]["flaps"], fast["state"]["flaps"])
        for side in range(2):
            self.assertGreater(low[side][0], high[side][0] + .03)
            self.assertGreater(low[side][1], high[side][1] + .02)
            # Both noses are told to droop fully. The drive is strong enough
            # for either load, so they differ by no more than it yields.
            # The reading has four decimals.
            loads = [nose_moment(p, side) for p in (slow, fast)]
            self.assertLess(max(map(abs, loads)), area*length*5120.*.5)
            self.assertLess(low[side][2], -.2)
            self.assertLessEqual(abs(low[side][2]-high[side][2]),
                                 abs(loads[1]-loads[0])/stiffness+.0001)
        low, _ = response(105, 0.)
        right, bank = response(105, .7)
        left, reverse = response(105, -.7)
        self.assertGreater(bank, 8.)
        self.assertLess(reverse, -8.)
        self.assertAlmostEqual(bank, -reverse, delta=.6)
        self.assertAlmostEqual(right[0][1], left[1][1], delta=.002)
        self.assertAlmostEqual(right[1][1], left[0][1], delta=.002)
        self.assertAlmostEqual(sum(s[1] for s in right), 2 * low[0][1], delta=.003)

    def test_chingkuo_cold_ground_load(self):
        contacts = []
        _, nose, main, _ = json.loads((ROOT/"data/fleet.json").read_text("utf8"))["F-CK-1A"]["contact_m"]
        along = main/(main-nose)
        for fraction in (.25, .75, 1.):
            self.sim.start(aircraft="F-CK-1A", scenario=1, weather=0, weatherSeed=20,
                           seed=82, physicsHz=480, fuel=fraction, loadout=3)
            self.sim.request("advance", steps=960)
            sample = self.sim.request("observe")
            self.assertTrue(sample["state"]["wow"])
            self.assertFalse(sample["own"]["damage"])
            compression = sample["own"]["compression"]
            self.assertAlmostEqual(compression[1], compression[2], delta=.0007)
            self.assertGreater(min(compression), 0.)
            # The model origin sinks with both the nose and the main legs.
            contacts.append((sample["state"]["agl"], compression[1], along*compression[0]+(1.-along)*compression[1]))
        for light, heavy in zip(contacts, contacts[1:]):
            self.assertLess(light[1], heavy[1])
            self.assertGreater(light[0], heavy[0])
            self.assertAlmostEqual(light[0] - heavy[0], heavy[2] - light[2], delta=.0015)

    def test_finback_cowl_and_external_inventory(self):
        def sample(speed, cold):
            cfg=dict(aircraft="J-8I", sandbox=1, testHeight=1500, testSpeed=speed, testSink=0,
                     testPitch=1, testGear=False, testCold=cold, weather=0, physicsHz=480,
                     fuel=.575, loadout=0, centerTank=27, externalFuel=.75, seed=82, weatherSeed=20)
            initial=self.sim.request("start",config=cfg)
            self.assertEqual(initial["own"]["externalFuelKg"],474.)
            self.assertEqual(initial["own"]["centerTank"],27)
            for _ in range(24):
                packet=self.sim.frame(12)
            moved=initial["own"]["externalFuelKg"]-packet["own"]["externalFuelKg"]
            burn=initial["state"]["mass"]-packet["state"]["mass"]
            self.assertAlmostEqual(burn,initial["state"]["fuel"]+moved-packet["state"]["fuel"],delta=.025)
            self.assertGreaterEqual(burn,0.)
            return packet["own"]["intake"],moved

        slow,transfer=sample(35,False)
        fast,_=sample(180,False)
        idle,stopped=sample(35,True)
        self.assertGreater(transfer,0.)
        self.assertEqual(stopped,0.)
        for i in range(2):
            self.assertGreater(slow[i][0],fast[i][0])
            self.assertGreater(slow[i][0],idle[i][0])
            self.assertAlmostEqual(slow[i][0]*.411,slow[i][3][0],delta=.001)

    def test_finback_main_gear_under_weight(self):
        # This is a contact rig. All runs start above the same runway,
        # with the same pitch, sink, speed and cold engines.
        height, compression = [], []
        for fuel in (.25, .75, 1.):
            cfg = dict(aircraft="J-8I", sandbox=1, testHeight=4., testSpeed=25., testSink=1.7,
                       testPitch=0., testGear=True, testCold=True, weather=0, physicsHz=480,
                       fuel=fuel, loadout=3, weatherSeed=22, seed=382)
            start = self.sim.request("start", config=cfg)
            self.assertFalse(start["state"]["wow"])
            # The aircraft falls two metres, four times the certified energy,
            # and rebounds. Read the weight on the wheels after it has settled.
            self.sim.request("advance", steps=3360)
            trial = self.sim.request("observe")
            self.assertTrue(trial["state"]["wow"])
            self.assertLess(abs(trial["state"]["climb"]), .1)
            left, right = trial["own"]["compression"][1:3]
            self.assertAlmostEqual(left, right, delta=.002)
            height.append(trial["state"]["agl"])
            compression.append((left + right) / 2)
        self.assertGreater(height[0], height[1])
        self.assertGreater(height[1], height[2])
        self.assertLess(compression[0], compression[1])
        self.assertLess(compression[1], compression[2])
        self.assertAlmostEqual(height[0] - height[2], compression[2] - compression[0], delta=.003)

    def test_reject_invalid_wet_adapters(self):
        for model,entry in [
            ("J-8I",{"centerTank":26}),("J-10A",{"centerTank":27}),
            ("F-15C",{"centerTank":16}),("F-15C",{"wingTanks":[17,18]}),
            ("F-15C",{"wingTanks":[17]}),("F-15C",{"centerTank":True}),
            ("F-15C",{"stations":[17]*8}),("F-15C",{"externalFuel":1.01}),
            ("F-20",{"wingTanks":[19,19]}),("F-20",{"stations":[0,0,19,0,0,0]}),
            ("MiG-29A",{"centerTank":17}),("MiG-29A",{"externalFuel":-.1}),
            ("J-10A",{"stations":[0,0,25,25,0,0]}),("J-10A",{"centerTank":25}),
            ("B737-800",{"centerTank":18}),("B737-800",{"stations":[23,23,0,0,0,0]})
        ]:
            with self.subTest(model=model,entry=entry),self.assertRaises(Rejected):
                self.sim.request("loadout",config=dict(aircraft=model,**entry))

    def test_selective_tank_release(self):
        cfg=dict(aircraft="F-15C",stations=[16]*8,centerTank=17,wingTanks=[17,17],fuel=.5,externalFuel=.65,weather=0)
        first=self.sim.start(**cfg)
        pre=self.sim.frame(120)
        self.assertGreater(pre["own"]["externalFlowKgS"],0.)
        self.assertLess(pre["own"]["externalFuelKg"],first["own"]["externalFuelKg"])
        self.assertEqual(pre["own"]["storesCd"],first["own"]["storesCd"])
        dropped=self.sim.frame(1,buttons=[["jettison_tanks",1]])
        self.assertEqual(dropped["own"]["centerTank"],0)
        self.assertEqual(dropped["own"]["wingTanks"],[0,0])
        self.assertEqual(dropped["state"]["weapon"],16)
        self.assertEqual(dropped["own"]["externalFuelKg"],0.)
        self.assertEqual([int(m[1]) for m in dropped["own"]["mounts"]],[0]*8+[3]*3)
        self.assertEqual([p["station"] for p in dropped["debris"]],[8,9,10])
        self.assertAlmostEqual(sum(p["fuelKg"] for p in dropped["debris"]),pre["own"]["externalFuelKg"],places=4)
        self.assertLess(dropped["own"]["storesCd"],pre["own"]["storesCd"])
        self.assertGreater(dropped["own"]["massCenter"][1],pre["own"]["massCenter"][1])
        # Selecting another type of the same family as a wingman must
        # never copy the player's custom fuel inventory into it.
        same=self.sim.start(**cfg,scenario=4,wingman="F-15C")
        other=next(plane for plane in same["peers"] if plane["id"]=="F-15C")
        self.assertEqual(other["externalFuelKg"],0.)

    def assert_inert_pass(self, start, frame, events, expected):
        # Keep the entire encounter. Filtering for the expected outcome
        # alone hides both a different terminal event and duplicate charges.
        contacts = [e for e in events if e["key"] in
                    ("direct", "proximity", "inert_contact", "inert_exit", "ricochet")]
        self.assertEqual([e["key"] for e in contacts], [expected])
        hit = contacts[0]
        incoming, = start["objects"]
        self.assertEqual(hit["articleId"], incoming["id"])
        self.assertEqual(hit["weapon"], incoming["type"])
        self.assertEqual(hit["target"], 0)
        self.assertTrue(0 <= hit["fraction"] <= 1)
        self.assertEqual(hit["fuze"], "inert")
        self.assertEqual(hit["burstWorkJ"], 0.)
        self.assertNotIn("sourceJ", hit)
        self.assertNotIn("spread", hit)
        self.assertGreater(hit["contactWorkJ"], 0.)
        self.assertAlmostEqual(hit["workJ"], hit["contactWorkJ"], delta=.02)
        self.assertAlmostEqual(hit["kineticJ"], hit["exitJ"]+hit["contactWorkJ"], delta=.04)
        self.assertAlmostEqual(sum(r["contactWorkJ"] for r in hit["received"]), hit["workJ"], delta=.04)
        self.assertGreater(sum(r["pathM"] for r in hit["received"]), 0.)
        carried = [o for o in frame["objects"] if o["id"] == incoming["id"]]
        loose = [p for p in frame["debris"] if p["part"] == -1 and p["mass"] == incoming["massKg"]]
        gain = frame["state"]["mass"]-start["state"]["mass"]
        if expected == "inert_contact":
            self.assertEqual(hit["exitJ"], 0.)
            self.assertEqual(len(carried), 1)
            self.assertEqual(carried[0]["type"], incoming["type"])
            self.assertEqual(carried[0]["attached"], hit["target"])
            self.assertEqual(carried[0]["part"], hit["part"])
            self.assertEqual(carried[0]["massKg"], incoming["massKg"])
            self.assertGreater(gain, 60.)
            self.assertFalse(loose)
        else:
            self.assertGreater(hit["exitJ"], 0.)
            self.assertFalse(carried)
            self.assertEqual(len(loose), 1)
            self.assertLessEqual(gain, 0.)

    def test_sandbox(self):
        # The original transverse pass stays in the body. One at twice the
        # speed leaves it again. The change lies between 75 and 90 m/s.
        for mode,speed in ((1,260),(2,260),(3,260),(4,260),(5,60),(5,120)):
            with self.subTest(mode=mode,speed=speed):
                cfg=dict(aircraft="F-20",weather=0,scenario=0,loadout=3,sandbox=mode,assist=False,
                         testHeight=35 if mode==1 else 1150,testSpeed=160,testSink=28 if mode==1 else 0,
                         testRelative=speed)
                start=self.sim.request("start",config=cfg)
                self.assertAlmostEqual(start["state"]["agl"],cfg["testHeight"],delta=.5)
                events=[]
                for _ in range(round(start['hz']*(2.1 if mode==1 else .525)/9)):
                    frame=self.sim.request("frame",steps=9)
                    stamps=[(e["tick"],e["fraction"],e["seq"]) for e in frame["events"]]
                    self.assertEqual(stamps,sorted(stamps))
                    events.extend(frame["events"])
                if mode==5:
                    self.assert_inert_pass(start,frame,events,"inert_contact" if speed==60 else "inert_exit")
                else:
                    self.assertIn(["","impact","direct","proximity","proximity"][mode],[e["key"] for e in events])
        for bad in (dict(testHeight=-1),dict(testSpeed=40,testSink=50),dict(players=2),dict(testDirection=4)):
            with self.assertRaises(Rejected):self.sim.request("start",config=dict(sandbox=1,**bad))

    def test_air_start(self):
        cfg=dict(aircraft="F-15C",wingman="F-15C",opponent="F-15C",scenario=4,weather=0,
                 airStart=dict(height=9300,speed=298,lateral=22,trail=26,step=4))
        f=self.sim.start(**cfg)
        self.assertEqual([v["id"] for v in f["peers"]],["F-15C","F-15C"])
        self.assertAlmostEqual(f["state"]["tas"],298.,delta=.1)
        self.assertGreater(f["own"]["position"][2],9300.)
        for a,dy in zip(f["peers"],[4,-4]):
            self.assertAlmostEqual(a["position"][2]-f["own"]["position"][2],dy,delta=.01)
            self.assertGreater(sum(x*x for x in a["velocity"]),290.**2)
        self.assertGreater(self.sim.frame(45)["state"]["tas"],293.)
        for invalid in [dict(scenario=1),dict(players=2),dict(airStart=[]),
                        dict(airStart=dict(lateral=0)),dict(airStart=dict(height=-1))]:
            with self.assertRaises(Rejected):
                self.sim.start(**{**cfg,**invalid})

    def test_pair_editor(self):
        cfg=dict(aircraft="F-15C",loadout=3,weather=0,sandbox=1,testHeight=1250,testSpeed=130,
                 testPitch=1,testPair=True,testPeer="MiG-29A",testPeerSpeed=176,
                 testAspect=90,testLead=.45,testOffset=-5,assist=False,physicsHz=720)
        path=self.sim.request("trial_path",config=cfg)
        self.assertEqual(path["velocity"],[176,0,130])
        # The wing of the Eagle lies 0.2 m higher over the model origin than it
        # did when this pass was set up, so the other aircraft does as well.
        for above in [.2,25]:
            frame=self.sim.start(**cfg,testVertical=above)
            self.assertEqual(frame["peers"][0]["id"],cfg["testPeer"])
            self.assertAlmostEqual(frame["peers"][0]["position"][2]-frame["own"]["position"][2],above,delta=.1)
            hits=[]
            # Resolve the first contact against the actual poses bracketing
            # the substep. The new lower radome meets the Eagle's left
            # inboard panel before the old raised nose cleared it.
            frame=self.sim.frame(264)
            self.assertFalse(any(e["key"]=="collision" for e in frame["events"]))
            for _ in range(120):
                previous=frame
                frame=self.sim.frame(1)
                hits.extend(e for e in frame["events"] if e["key"]=="collision")
                if hits:
                    break
            if above>1:
                self.assertFalse(hits)
            else:
                self.assertEqual([(e["actor"],e["part"]) for e in hits[:2]],[(0,3),(1,1)])
                self.assertTrue(all(e["workJ"]>0 for e in hits[:2]))
                self.assertEqual(hits[0]["position"],hits[1]["position"])
                self.assertEqual(hits[0]["fraction"],hits[1]["fraction"])
                def local_hit(a,b,hit):
                    u=hit["fraction"]
                    lat,lon,height=[x+(y-x)*u for x,y in zip(a["position"],b["position"])]
                    p,q,h=hit["position"]
                    # Tangent plane over the few metres of separation.
                    north=(p-lat)*110800.
                    east=(q-lon)*111320.*math.cos(math.radians(lat))
                    _,pitch,hdg=map(math.radians,a["angles"])
                    along=east*math.sin(hdg)+north*math.cos(hdg)
                    return (east*math.cos(hdg)-north*math.sin(hdg),
                            h-height-along*math.sin(pitch),-along)
                x,y,z=local_hit(previous["own"],frame["own"],hits[0])
                self.assertTrue(-2.1<x<-1.55 and .3<y<.66 and -2.45<z<-1.86,(x,y,z))
                x,y,z=local_hit(previous["peers"][0],frame["peers"][0],hits[1])
                self.assertTrue(abs(x)<.18 and -.28<y<-.05 and -9.73<z<-9.37,(x,y,z))
        for field,bad in [("testPeer","missing"),("testAspect",190),("testPeerSink",-175),("testLead",0),
                          ("testPeerFuelKg",-1),("testPeerFuelKg",1.e6)]:
            with self.assertRaises(Rejected):self.sim.start(**{**cfg,field:bad})
        # A fixed mass is independent of the lead aircraft's fuel fraction.
        for kg in (0., 1800.):
            trial=self.sim.start(**{**cfg,"testPeerFuelKg":kg})
            self.assertEqual(trial["peers"][0]["id"],cfg["testPeer"])

    def test_payload_catalog(self):
        rows=self.sim.request("info")["trialStores"]
        catalog={r["id"]:r for r in rows}
        self.assertEqual(len(rows),len(catalog))
        self.assertEqual(set(catalog),{2,3,4,5,6,7,10,11,12,13,14,15,16,26,29,30,31,32,33,34,35,37,38,39,40,41,42,43})
        self.assertFalse(catalog[35]["massVerified"])
        self.assertEqual({r["kind"]:r["id"] for r in rows if r["default"]},
                         {"fragment":10,"rod":7})
        for k,kg in [(10,4.5),(3,9.4),(7,39.),(6,40.),(16,23.),(37,23.),(38,18.),(42,39.),(43,11.3)]:
            self.assertEqual(catalog[k]["massKg"],kg)
            self.assertTrue(catalog[k]["massVerified"])
        # Guidance and warhead are independent. In particular AIM-7M
        # has a different assembly from its early continuous-rod relatives.
        for k in [2,3,6,10,11,12,13,14,16,29,30,32,33,34,35,37,38,39,40,41,43]:
            self.assertEqual(catalog[k]["kind"],"fragment")
        for k in [4,5,7,15,42]:
            self.assertEqual(catalog[k]["kind"],"rod")
        for row in rows:
            self.assertTrue(row["source"])
            self.assertEqual(row["massVerified"],row["massKg"]>0)
            for group,kind in [(3,"fragment"),(4,"rod"),(5,None)]:
                cfg=dict(aircraft="MiG-29A",sandbox=group,testWeapon=row["id"])
                if not kind or row["kind"]==kind:
                    self.assertEqual(self.sim.request("trial_path",config=cfg)["model"],row["id"])
                else:
                    with self.assertRaises(Rejected):self.sim.request("trial_path",config=cfg)
                    with self.assertRaises(Rejected):self.sim.start(**cfg)
        for group,model in [(3,10),(4,7)]:
            self.assertEqual(self.sim.start(sandbox=group)["objects"][0]["type"],model)

    def test_payload_exhibit(self):
        active = self.sim.start(aircraft="F-15C", loadout=0, weather=0)
        def evaluate(code, mode, **values):
            row = self.sim.request("store_exhibit", type=code, mode=mode, **values)
            self.assertEqual(row["type"],code)
            self.assertAlmostEqual(row["contactWorkJ"]+row["burstWorkJ"],row["workJ"],delta=.04)
            self.assertAlmostEqual(row["contactWorkJ"]+row["exitJ"],row["kineticJ"],delta=.04)
            self.assertAlmostEqual(sum(s[2] for s in row["samples"]),row["workJ"],delta=.04)
            self.assertGreaterEqual(row["exitJ"],0)
            self.assertLessEqual(row["burstWorkJ"],row["sourceJ"]+.01)
            return row

        for article in self.sim.request("info")["trialStores"]:
            code = article["id"]
            inert = evaluate(code,2)
            self.assertEqual(inert["outcome"],"inert")
            self.assertGreater(inert["workJ"],0)
            self.assertEqual(inert["sourceJ"],0.)
            self.assertNotIn("spread",inert)
            if article["kind"]=="unknown":
                with self.assertRaises(Rejected): evaluate(code,0)
                with self.assertRaises(Rejected): evaluate(code,1)
                continue
            direct = evaluate(code,1)
            self.assertEqual(direct["outcome"],"direct")
            self.assertEqual(direct["contactWorkJ"],inert["contactWorkJ"])
            self.assertEqual(direct["gap"],0)
            near = evaluate(code,0)
            self.assertEqual(near["outcome"],"proximity")
            self.assertLess(near["timeMs"],direct["timeMs"])
            self.assertAlmostEqual(near["gap"],near["clearance"],delta=.001)
            self.assertEqual(near["contactWorkJ"],0)
            self.assertTrue(near["separated"])
            self.assertNotIn("casing",inert)
            self.assertFalse(inert["separated"])
            self.assertEqual(inert["movingKg"],0.)
            self.assertGreater(near["caseJ"],0.)
            self.assertGreater(near["airJ"],0.)
            self.assertGreater(near["escapedJ"],0.)
            self.assertGreater(near["spreadMs"],0.)
            self.assertNotIn("firstTransferMs",inert)
            self.assertNotIn("lastTransferMs",inert)
            for trial in (near,direct):
                times=[v[6] for v in trial["samples"] if not v[4]]
                if times:
                    self.assertEqual(trial["firstTransferMs"],min(times))
                    self.assertEqual(trial["lastTransferMs"],max(times))
                    self.assertLessEqual(trial["lastTransferMs"],trial["spreadMs"])
                else:
                    self.assertNotIn("firstTransferMs",trial)
            self.assertAlmostEqual(near["airJ"]+near["escapedJ"]+near["burstWorkJ"],near["sourceJ"],delta=.03)
            self.assertAlmostEqual(near["movingKg"]+near["remnantKg"],inert["remnantKg"],delta=.00001)
            self.assertEqual(len(near["casing"]),2)
            self.assertAlmostEqual(sum(s[3] for s in near["casing"]),near["remnantKg"],delta=.00001)
            self.assertAlmostEqual(sum(s[3]*s[4] for s in near["casing"]),0.,delta=.001)
            self.assertAlmostEqual(near["origin"][2],near["centre"][2]+near["casing"][0][1],delta=.0002)
            self.assertTrue(all(0<=v[6]<=near["spreadMs"] and 0<=v[7]<32 for v in near["samples"]))
            self.assertEqual(len(near["transfer"]),32)
            for (allocated,spent),(air,escape) in zip(near["directions"],near["transfer"]):
                self.assertAlmostEqual(allocated,spent+air+escape,delta=.02)
            high=evaluate(code,0,height=12000.)
            self.assertLess(high["density"],near["density"])
            self.assertLess(high["airJ"],near["airJ"])
            self.assertEqual(high["sourceJ"],near["sourceJ"])
            self.assertEqual(high["origin"],near["origin"])
            self.assertGreater(near["burstWorkJ"],0)
            self.assertEqual("arc" in near,article["kind"]=="rod")
            self.assertEqual(len(near["directions"]),32)
            self.assertAlmostEqual(sum(v[0] for v in near["directions"]),near["sourceJ"],delta=.17)
            self.assertAlmostEqual(sum(v[1] for v in near["directions"]),near["burstWorkJ"],delta=.17)
            self.assertTrue(all(0<=used<=offered for offered,used in near["directions"]))
            self.assertNotIn("cells",near)
            clear = evaluate(code,0,y=12)
            self.assertEqual(clear["outcome"],"miss")
            self.assertEqual(clear["samples"],[])
            self.assertEqual(clear["workJ"],0)
        initial = evaluate(14,0,geometry=True)
        self.assertGreater(len(initial["cells"]),12)
        self.assertTrue(all(len(row[1])==8 for row in initial["cells"]))
        self.assertNotEqual(evaluate(14,0,x=2)["samples"],initial["samples"])
        self.assertEqual(evaluate(14,0,geometry=True),initial)
        for arg in (dict(type=8),dict(type=36),dict(type=28),dict(type=44),dict(mode=3),dict(mode=.3),
                    dict(x=True),dict(y=13),dict(x=-13.),dict(height=True),dict(height=15001)):
            with self.assertRaises(Rejected):
                self.sim.request("store_exhibit",**({"type":14}|arg))
        observed = self.sim.request("observe")
        self.assertEqual(observed["tick"],active["tick"])
        self.assertEqual(observed["own"]["mounts"],active["own"]["mounts"])
        self.assertEqual(observed["own"]["damage"],active["own"]["damage"])

    def test_motor_exhibit(self):
        flight=self.sim.start(aircraft="F-15C",loadout=0,weather=0)
        for code in (3,6,7,15,16,26,30,35,37,38,39,40,41,42,43):
            burning=self.sim.request("store_curve",type=code)
            failed=self.sim.request("store_curve",type=code,failed=True)
            rows=burning["samples"]
            mass=rows[0][4]
            self.assertGreater(burning["propellantKg"],0.)
            self.assertAlmostEqual(mass-rows[-1][4],burning["propellantKg"],places=3)
            self.assertGreater(rows[1][5],0.)
            self.assertEqual(rows[-1][1:4],[0,0,0])
            self.assertTrue(all(a[0]<b[0] and a[2]>=b[2] and a[4]>=b[4] for a,b in zip(rows,rows[1:])))
            self.assertTrue(all(row[1:]==[0.,1.,0.,mass,0.] for row in failed["samples"]))
            self.assertEqual(burning,self.sim.request("store_curve",type=code))
            thin=self.sim.request("store_curve",type=code,height=11000)
            self.assertLess(thin["pressurePa"],burning["pressurePa"])
            self.assertEqual(burning["samples"],thin["samples"])
            self.assertEqual(burning["impulseNs"],thin["impulseNs"])
            self.assertGreater(thin["jets"][16][1],burning["jets"][16][1])
            self.assertTrue(all(jet==[0.,0.,0.,0.] for jet in failed["jets"]))
            self.assertTrue(all(t==15. for t in failed["wallC"]))
            self.assertGreater(burning["wallC"][-2],burning["wallC"][-1])
            self.assertGreater(burning["wallC"][-1],failed["wallC"][-1])
            self.assertAlmostEqual(burning["impulseNs"][-1],2065.*burning["propellantKg"],delta=.15)
        for invalid in [-1,True,15000.01]:
            with self.assertRaises(Rejected):self.sim.request("store_curve",type=3,height=invalid)
        for code in [-1,1,8,9,17,32,36,999]:
            with self.assertRaises(Rejected):self.sim.request("store_curve",type=code)
        observed=self.sim.request("observe")
        self.assertEqual(observed["tick"],flight["tick"])
        self.assertEqual(observed["own"]["mounts"],flight["own"]["mounts"])

    def test_jet_on_fixed_skin(self):
        def sample(probe,failed=False):
            return self.sim.request("store_curve",type=3,heatProbe=probe,failed=failed)["heating"]
        close=sample(1)
        distant=sample(2)
        self.assertGreater(close[-1]["skinJ"],distant[-1]["skinJ"])
        self.assertGreater(close[-1]["charM2"],0.)
        self.assertGreater(close[-2]["riseK"],close[-1]["riseK"])
        for row in close+distant:
            self.assertAlmostEqual(row["storedJ"]+row["lostJ"],row["skinJ"],delta=.001)
            self.assertLessEqual(row["skinJ"],row["jetJ"])
        self.assertTrue(all(not row["skinJ"] for row in sample(3)+sample(1,True)))
        with self.assertRaises(Rejected):sample(4)

    def test_trial_rehearsal(self):
        # Virtual material samples only. Rehearsal never changes an ongoing
        # session and must preserve the requested offset, including misses.
        sim=self.sim
        start=dict(aircraft="B737-800",weather=0,scenario=0,loadout=3,sandbox=1,
                   testHeight=2400.,testSpeed=165.,testPitch=2.,physicsHz=480,
                   assist=False,assistLevel=0)
        sim.start(**start)
        before=sim.frame(3)
        cfg=dict(start,sandbox=2,testAzimuth=-90.,testElevation=0.,testRelative=200.,
                 testRange=300.,testVertical=2.,physicsHz=540,testRoundCount=3)
        def view(**kw):
            return sim.request("trial_path",config={**cfg,**kw})
        nominal=view()
        self.assertEqual(nominal,view(testRunIn=False))
        self.assertNotIn("samples",nominal)
        cfg["testRunIn"]=True
        run=view()
        self.assertTrue(run["rehearsed"])
        self.assertEqual(nominal["duration"],run["duration"])
        self.assertEqual(nominal["offsets"],run["offsets"])
        self.assertEqual(nominal["velocity"],run["velocity"])
        self.assertGreater(math.dist(nominal["start"],run["start"]),1.)
        self.assertEqual(run["samples"][0],run["start"])
        self.assertEqual(run["samples"][-1],run["marker"])
        mark=[x+v*nominal["duration"] for x,v in zip(nominal["start"],nominal["velocity"])]
        self.assertLess(math.dist(run["marker"],mark),.001)
        self.assertAlmostEqual(math.hypot(*mark),2.,places=3)
        self.assertGreater(view(testRange=420.)["duration"],run["duration"])
        self.assertEqual(view(),run)
        raised=view(testVertical=45.)
        for a,b in zip(raised["samples"],run["samples"]):
            self.assertLess(math.dist([x-y for x,y in zip(a,b)],[21.5*z for z in mark]),.001)
        self.assertNotEqual(view(testPitch=7.)["start"],run["start"])
        self.assertEqual(view(),run)
        after=sim.frame(3)
        self.assertEqual([before["tick"],after["tick"],after["hz"]],[3,6,480])
        sim.start(**start)
        sim.frame(3)
        reference=sim.frame(3)
        self.assertEqual(after["own"]["position"],reference["own"]["position"])
        self.assertEqual(after["own"]["angles"],reference["own"]["angles"])
        # Check an actual pass with a single inert sample, and a control
        # where the requested height clears the airframe by a wide margin.
        for height,expected in ((0.,True),(45.,False)):
            actual=dict(cfg,sandbox=5,testRoundCount=1,testWeapon=3,testVertical=height)
            f=sim.start(**actual)
            self.assertEqual(len(f["objects"]),1)
            contact=[]
            for _ in range(38):
                f=sim.frame(24)
                contact.extend(e for e in f["events"] if e["key"] in ("inert_contact","inert_exit","ricochet"))
                if contact:break
            self.assertEqual(bool(contact),expected)
            if expected:
                self.assertGreater(contact[0]["workJ"],0.)
                self.assertEqual(contact[0]["target"],0)

    def test_trial_pattern(self):
        cfg=dict(aircraft="J-10A",sandbox=2,testAzimuth=-51.,testElevation=15.,testRange=82.,
                 testPitch=7.,testBank=39.,testRoundCount=24,testRoundDensity=3.)
        path=self.sim.request("trial_path",config=cfg)
        velocities=path["velocity"]
        points=path["offsets"]
        self.assertEqual(len(points),24)
        self.assertEqual(len(self.sim.start(**cfg)["objects"]),24)
        for dim in zip(*points):
            self.assertAlmostEqual(sum(dim),0.,places=3)
        for point in points:
            self.assertLess(abs(sum(a*b for a,b in zip(point,velocities))),.025)
        loose=self.sim.request("trial_path",config=dict(cfg,testRoundDensity=.75))
        for p,q in zip(points,loose["offsets"]):
            self.assertLess(max(abs(2.*a-b) for a,b in zip(p,q)),.0002)
        for key,bad in [("testRoundCount",65),("testRoundCount",0),("testRoundCount",1.5),
                        ("testRoundDensity",.01),("testRoundDensity",110.)]:
            with self.assertRaises(Rejected):
                self.sim.start(**dict(cfg,**{key:bad}))

    def test_trial_gun_selection(self):
        guns=self.sim.request("info")["guns"]
        self.assertEqual([g["id"] for g in guns],list(range(len(guns))))
        self.assertEqual({g["boreMm"] for g in guns},{20,23,30})
        fitted=self.sim.request("loadout",config=dict(aircraft="J-12"))["guns"]
        self.assertEqual([g["rounds"] for g in fitted],[80,120])
        self.assertEqual([guns[g["gun"]]["boreMm"] for g in fitted],[30,23])
        self.assertEqual(self.sim.request("loadout",config=dict(aircraft="B737-800"))["guns"],[])
        cfg=dict(aircraft="B737-800",sandbox=2,testRoundCount=3,testRelative=325.,testRange=60.)
        old=self.sim.request("trial_path",config=cfg)
        self.assertEqual((old["gun"],old["massKg"]),(0,.102))
        for gun in guns:
            case=dict(cfg,testGun=gun["id"])
            path=self.sim.request("trial_path",config=case)
            self.assertEqual(path["velocity"],old["velocity"])
            self.assertEqual(path["offsets"],old["offsets"])
            self.assertEqual(path["massKg"],gun["massKg"])
            self.assertEqual(path["gun"],gun["id"])
        for k in (0,3,5,9,16,22,23):
            frame=self.sim.start(**cfg,testGun=k)
            self.assertEqual(len(frame["objects"]),3)
            self.assertTrue(all(item["gun"]==k and item["massKg"]==guns[k]["massKg"]
                                and item["roundKind"]==guns[k]["roundKind"]
                                and item["boreMm"]==guns[k]["boreMm"] for item in frame["objects"]))
        for k in (9,16):
            g=guns[k]
            self.assertEqual((g["massKg"],g["speedMps"],g["rpm"],g["roundKind"]),(.175,715,3000,3))
            for key in range(4):
                setup=dict(cfg,testGun=k,testRoundKind=key)
                path=self.sim.request("trial_path",config=setup)
                self.assertEqual(path["roundKind"],key or g["roundKind"])
                self.assertEqual(path["velocity"],old["velocity"])
                self.assertTrue(all(o["roundKind"]==path["roundKind"]
                                    for o in self.sim.start(**setup)["objects"]))
        for invalid in (-1,4,1.25,True,"3"):
            with self.assertRaises(Rejected):
                self.sim.request("trial_path",config=dict(cfg,testRoundKind=invalid))
        for invalid in (-1,1.25,len(guns),True,"3"):
            with self.assertRaises(Rejected):
                self.sim.request("trial_path",config=dict(cfg,testGun=invalid))

    def test_gun_air_track(self):
        for hz in (30,120,540,720):
            cfg=dict(aircraft="F-15C",sandbox=2,weather=0,loadout=3,assist=False,assistLevel=0,
                     testGun=5,testRelative=400.,testRange=200.,testVertical=44.,testAzimuth=90.,
                     testHeight=2400.,testSpeed=160.,testRunIn=True,physicsHz=hz)
            reference=self.sim.request("trial_path",config=cfg)
            cfg["testGunAir"]=True
            measured=self.sim.request("trial_path",config=cfg)
            self.assertTrue(measured["airDrag"])
            self.assertEqual(reference["samples"],measured["baseline"])
            self.assertEqual(reference["velocity"],measured["velocity"])
            self.assertEqual(reference["marker"],measured["marker"])
            self.assertEqual(reference["start"],measured["start"])
            self.assertEqual(measured["samples"][0],reference["start"])
            self.assertGreater(math.dist(measured["marker"],measured["samples"][-1]),.1)
            self.assertGreater(measured["airLossJ"][-1],0.)
            self.assertTrue(all(x<=y for x,y in zip(measured["airLossJ"],measured["airLossJ"][1:])))
            first=self.sim.start(**cfg)
            last=self.sim.frame(hz//2)
            self.assertEqual(len(last["objects"]),1)
            shot=last["objects"][0]
            self.assertTrue(shot["airDrag"])
            self.assertAlmostEqual(shot["airLossJ"],measured["airLossJ"][-1],delta=.02)
            self.assertAlmostEqual(shot["windWorkJ"],measured["windWorkJ"][-1],delta=.02)
            altitude=shot["position"][2]-last["own"]["position"][2]
            self.assertAlmostEqual(altitude,measured["samples"][-1][1],delta=.003)
            launch=first["objects"][0]
            drop=launch["position"][2]-shot["position"][2]
            self.assertAlmostEqual(launch["kineticJ"]+9.80665*drop*shot["massKg"]+shot["windWorkJ"],
                                   shot["kineticJ"]+shot["airLossJ"],delta=.035)
            self.assertEqual(measured,self.sim.request("trial_path",config=cfg))
            self.assertEqual(last["tick"],self.sim.request("observe")["tick"])
            flat=self.sim.request("trial_path",config=dict(cfg,testRunIn=False))
            self.assertTrue(flat["airDrag"] and "baseline" not in flat)
            frozen=self.sim.start(**dict(cfg,testGunAir=False))
            self.assertFalse(frozen["objects"][0]["airDrag"])
            self.assertEqual(self.sim.frame(2)["objects"][0]["airLossJ"],0.)
        with self.assertRaises(Rejected):
            self.sim.request("trial_path",config=dict(cfg,testGunAir=1))

    def test_gsh_impact(self):
        base=dict(sandbox=2,scenario=0,weather=0,loadout=3,assist=False,testGun=16,
                  testGunAir=True,testRoundCount=1,testRelative=715.,testRange=60.,
                  testAzimuth=-90,testSpeed=160.,testHeight=1150.)
        def impact(model,mode,hz,azimuth=-90):
            cfg=dict(base,aircraft=model,testRoundKind=mode,physicsHz=hz,testAzimuth=azimuth)
            first=self.sim.start(**cfg)["objects"][0]
            frame=self.sim.frame(round(.15*hz))
            hits=[e for e in frame["events"] if e["key"]=="direct" and e.get("gun")==16]
            self.assertEqual(len(hits),1)
            hit=hits[0]
            self.assertEqual(hit["articleId"],first["id"])
            self.assertEqual(hit["roundKind"],mode or 3)
            self.assertEqual(first["roundKind"],hit["roundKind"])
            self.assertAlmostEqual(hit["kineticJ"],hit["contactWorkJ"]+hit.get("shellJ",0.)+
                                   hit["exitJ"]+hit.get("carryJ",0.),delta=.03)
            self.assertAlmostEqual(hit["workJ"],hit["contactWorkJ"]+hit["burstWorkJ"],delta=.02)
            self.assertAlmostEqual(sum(r["workJ"] for r in hit["received"]),hit["workJ"],delta=.08)
            if "reserveJ" in hit:
                self.assertEqual(hit["exitJ"],0.)
                self.assertNotIn("backJ",hit)
                self.assertIn("releaseOffset",hit)
                self.assertEqual(len(hit["releaseOffset"]),3)
                self.assertGreater(math.dist(hit["releaseOffset"],(0.,0.,0.)),0.)
                self.assertLessEqual(0.,hit["firstTransferMs"])
                self.assertLessEqual(hit["firstTransferMs"],hit["lastTransferMs"])
                self.assertLessEqual(hit["lastTransferMs"],hit["spreadMs"])
                self.assertFalse(any(o.get("gun")==16 for o in frame["objects"]))
                self.assertAlmostEqual(hit["movingKg"],first["massKg"],delta=1e-6)
                self.assertNotIn("sourceJ",hit)
                self.assertAlmostEqual(hit["reserveJ"],hit["scatterJ"]+hit["thermalJ"],delta=.02)
                self.assertAlmostEqual(hit["carryJ"]+hit["scatterJ"],hit["burstWorkJ"]+hit["airJ"]+
                                       hit["escapedJ"]+hit["recoilJ"],delta=.04)
                self.assertAlmostEqual(hit["rimJ"],sum(r.get("rimJ",0.) for r in hit["received"]),delta=.06)
                self.assertLessEqual(hit["rimJ"],hit["thermalJ"])
                self.assertGreater(hit["releaseDelay"],0.)
                lights=[m for m in frame.get("metal",[]) if m[0]==hit["seq"]]
                self.assertTrue(all(not m[8] for m in lights if len(m)==9))
                spots=[m for m in lights if len(m)==11]
                self.assertEqual(len(spots),hit["visibleFragments"])
                self.assertLessEqual(len(spots),8)
                self.assertEqual(len(spots),len({m[9] for m in spots}))
                self.assertTrue(all(m[5]>0. and m[6]>0. and m[10]>=0. for m in spots))
            else:
                self.assertEqual(hit["burstWorkJ"],0.)
                for field in ("sourceJ","scatterJ","carryJ","thermalJ","rimJ","releaseOffset",
                              "releaseDelay","visibleFragments","firstTransferMs","lastTransferMs"):
                    self.assertNotIn(field,hit)
                outgoing=[o for o in frame["objects"] if o["id"]==first["id"]]
                if hit["exitJ"]>0.:
                    self.assertIn("backJ",hit)
                    self.assertEqual(len(outgoing),1)
                    self.assertEqual(outgoing[0]["gun"],16)
                    self.assertEqual(outgoing[0].get("shellJ",0.),hit.get("shellJ",0.))
                else:
                    self.assertEqual(hit["exitJ"],0.)
                    self.assertNotIn("backJ",hit)
                    self.assertFalse(outgoing)
            return hit
        for rate in (30,120,540,720):
            # Same speed, gun and ammunition. The fighter breaks the shell
            # from the side and from ahead, the thin shell of a transport
            # only when it is passed lengthwise.
            for model,azimuth,rupture,stops in (("F-20",-90,True,False),("F-20",0,True,True),("B737-800",-90,False,False)):
                with self.subTest(rate=rate,model=model,azimuth=azimuth):
                    solid,cold,hot=[impact(model,k,rate,azimuth) for k in (1,2,0)]
                    self.assertEqual(solid["kineticJ"],cold["kineticJ"])
                    self.assertEqual(cold["kineticJ"],hot["kineticJ"])
                    self.assertNotIn("shellJ",solid)
                    self.assertNotIn("reserveJ",solid)
                    self.assertEqual(solid["exitJ"]==0.,stops)
                    self.assertGreater(cold["shellJ"],0.)
                    self.assertEqual(hot["shellJ"],cold["shellJ"])
                    self.assertEqual(hot["contactWorkJ"],cold["contactWorkJ"])
                    self.assertEqual("reserveJ" in hot,rupture)
                    self.assertEqual("reserveJ" in cold,rupture)
                    if rupture:
                        self.assertEqual(hot["releaseOffset"],cold["releaseOffset"])
                        self.assertEqual(hot["releaseDelay"],cold["releaseDelay"])
                        self.assertEqual(hot["reserveJ"],cold["reserveJ"])
                        self.assertEqual(cold["rimJ"],0.)
                        self.assertGreater(hot["rimJ"],0.)
                    else:
                        self.assertGreater(cold["exitJ"],0.)
                        self.assertEqual(hot["exitJ"],cold["exitJ"])
                        self.assertLess(cold["exitJ"],solid["exitJ"])
            light=impact("B737-800",3,rate)
            self.assertGreater(light["shellJ"],0.)
            self.assertGreater(light["exitJ"],0.)
            self.assertNotIn("reserveJ",light)

    def test_round_surfaces(self):
        # Observe the same contact on arrival, from a paused frame and
        # after the visible edge emissions have decayed.
        cfg=dict(aircraft="B737-800",sandbox=2,scenario=0,weather=0,loadout=3,
                 assist=False,testGun=3,testRoundCount=1,testRelative=325.,testRange=60.,
                 testAzimuth=-90,testSpeed=160.,testHeight=1150.,physicsHz=120)
        recorded=[]
        for _ in range(2):
            launch=self.sim.start(**cfg)
            self.assertNotIn("metal",launch)
            marks=[]
            direct=None
            for i in range(60):
                frame=self.sim.frame(1)
                for e in frame["events"]:
                    if e["key"]=="direct":direct=e
                if "metal" in frame:
                    marks.append((frame["tick"],frame["metal"]))
                    self.assertEqual(frame["metal"],self.sim.request("observe")["metal"])
                    self.assertTrue(all(0<=r[1]<=.18 and r[5]>0 for r in frame["metal"]))
            self.assertNotIn("metal",frame)
            self.assertIsNotNone(direct)
            self.assertTrue(marks)
            self.assertEqual(direct["articleId"],launch["objects"][0]["id"])
            self.assertGreater(direct["backDelay"],0.)
            self.assertLessEqual(direct["entryJ"]+direct["backJ"],direct["workJ"]+.02)
            self.assertGreater(math.dist(direct["backOffset"],[0.,0.,0.]),.1)
            front=next((t,r) for t,row in marks for r in row if not r[-1])
            back=next((t,r) for t,row in marks for r in row if r[-1])
            self.assertGreaterEqual(back[0],front[0])
            self.assertEqual(front[1][2],direct["position"])
            self.assertNotEqual(back[1][2],front[1][2])
            self.assertAlmostEqual((back[0]-front[0])/120.-back[1][1]+front[1][1],direct["backDelay"],delta=.000003)
            recorded.append(marks)
        self.assertEqual(*recorded)
        self.sim.start(**dict(cfg,testVertical=48.))
        self.assertNotIn("metal",self.sim.frame(25))

    def test_gun_exit_ownership(self):
        for hz in (30,120,540,720):
            cfg=dict(aircraft="B737-800",sandbox=2,scenario=0,weather=0,loadout=3,
                     assist=False,testGun=3,testRoundCount=1,testRelative=325.,testRange=60.,
                     testAzimuth=-90,testSpeed=160.,testHeight=1150.,physicsHz=hz)
            before=self.sim.start(**cfg)
            initial=before["objects"][0]
            direct=[]
            for _ in range(5):
                frame=self.sim.frame(max(1,hz//12))
                direct.extend(e for e in frame["events"] if e["key"]=="direct")
            self.assertEqual(len(direct),1)
            contact=direct[0]
            self.assertGreater(contact["exitJ"],0)
            self.assertGreaterEqual(len(contact["received"]),2)
            self.assertAlmostEqual(contact["contactWorkJ"]+contact["exitJ"],contact["kineticJ"],delta=.03)
            self.assertEqual(len(frame["objects"]),1)
            surviving=frame["objects"][0]
            self.assertEqual(surviving["id"],initial["id"])
            self.assertEqual(surviving["gun"],initial["gun"])
            self.assertEqual(surviving["massKg"],initial["massKg"])
            initial_speed=math.dist(initial["velocity"],before["own"]["velocity"])
            exit_speed=math.dist(surviving["velocity"],frame["own"]["velocity"])
            self.assertGreater(exit_speed,0.)
            self.assertLess(exit_speed,initial_speed)
            self.assertAlmostEqual(exit_speed/initial_speed,math.sqrt(contact["exitJ"]/contact["kineticJ"]),delta=.025)

    def test_trial_models(self):
        cfg=dict(aircraft="F-20",weather=0,sandbox=5,loadout=3,testHeight=1150,testSpeed=160,
                 testRelative=60,testAzimuth=-90,testElevation=0,testRange=13,physicsHz=720)
        for key in [2,3,4,5,6,7,10,11,12,13,14,15]:
            frame=self.sim.start(**cfg,testWeapon=key)
            self.assertEqual(frame["objects"][0]["type"],key)
            self.assertGreater(frame["objects"][0]["qbar"],0)
        self.assertEqual(self.sim.request("trial_path",config=cfg)["velocity"],[60,0,0])
        tilted=self.sim.request("trial_path",config=dict(cfg,testElevation=30))
        self.assertAlmostEqual(tilted["velocity"][1],-30)
        for k,bad in [("testAzimuth",270),("testElevation",-100),("testRange",1000),("testWeapon",8)]:
            with self.assertRaises(Rejected):self.sim.start(**{**cfg,k:bad})
        for mode,contact,event,speed in [(5,False,"inert_contact",60),(5,False,"inert_exit",120),
                                         (4,False,"proximity",245),(4,True,"direct",245),(2,False,"direct",245)]:
            model=3 if mode==5 else 7
            start=self.sim.start(**dict(cfg,sandbox=mode,testWeapon=model,testContact=contact,
                                        testRelative=speed,testRange=13 if mode==5 else 78))
            events=[]
            for _ in range(13):
                f=self.sim.frame(24)
                events.extend(f["events"])
            if mode==5:
                self.assertEqual(start["objects"][0]["type"],model)
                self.assert_inert_pass(start,f,events,event)
                continue
            hits=[e for e in events if e["key"] in ("direct","proximity","inert_contact","inert_exit","ricochet")]
            self.assertEqual([e["key"] for e in hits],[event])
            self.assertEqual(hits[0]["weapon"],1 if mode==2 else model)
            self.assertTrue(0<=hits[0]["fraction"]<=1)
            self.assertAlmostEqual(hits[0]["contactWorkJ"]+hits[0]["burstWorkJ"],hits[0]["workJ"],delta=.06)
            self.assertLessEqual(hits[0]["burstWorkJ"],hits[0].get("sourceJ",0.)+.01)
            if mode==2:
                self.assertAlmostEqual(hits[0]["kineticJ"],hits[0]["exitJ"]+hits[0]["contactWorkJ"],delta=.04)
                self.assertGreater(sum(r["pathM"] for r in hits[0]["received"]),0)
                self.assertAlmostEqual(sum(r["contactWorkJ"] for r in hits[0]["received"]),hits[0]["workJ"],delta=.04)
                self.assertEqual(hits[0]["burstWorkJ"],0)
                self.assertNotIn("spread",hits[0])
            elif event=="proximity":
                self.assertEqual(hits[0]["contactWorkJ"],0)
                self.assertEqual(hits[0]["spread"],"continuous")
            if event=="proximity":self.assertIn("arc",hits[0])

    def test_surface_receipt(self):
        for model in ("J-7G", "B737-800"):
            with self.subTest(model=model):
                # Keep the original AIM-9M geometry fixed when the editor default changes.
                cfg=dict(aircraft=model,weather=0,scenario=0,loadout=3,sandbox=3,assist=False,testWeapon=3,
                         physicsHz=360,testHeight=1250,testSpeed=179,testOffset=-.5,
                         testVertical=.3,testRelative=265,testDirection=0)
                start=self.sim.request("start",config=cfg)
                self.assertFalse(any(p.get("openedM2",0)>0 for p in start["own"]["damage"]))
                for _ in range(90):
                    frame=self.sim.request("frame",steps=1)
                    receipt=next((e for e in frame["events"] if e["key"]=="proximity"),None)
                    if receipt:break
                self.assertIsNotNone(receipt)
                self.assertGreater(receipt["workJ"],0)
                losses=[e for e in frame["events"] if e["key"]=="shedding"]
                self.assertTrue(losses)
                self.assertTrue(all(e["timeMs"]>=receipt["timeMs"] for e in losses))
                self.assertTrue(any(p.get("openedM2",0)>0 for p in frame["own"]["damage"]))
                self.assertGreater(frame["state"]["integrity"],.95)

    def test_ai_subjects(self):
        for model in ("A340-313","F-5A"):
            with self.subTest(model=model):
                with self.assertRaises(Rejected):
                    self.sim.start(aircraft=model)
                result=self.sim.start(aircraft=model,sandbox=1,testHeight=80,testSpeed=110,loadout=3)
                self.assertEqual(result["own"]["id"],model)
                self.assertEqual(self.sim.frame(5)["tick"],5)

    def test_reject(self):
        self.sim.start()
        for q in [dict(op="frame",steps=7201),dict(op="frame",slot=1),dict(op="input",axes={"roll":7}),
                  dict(op="start",config={"aircraft":"F-5E"}),dict(op="observe",slot=-1),
                  dict(op="frame",buttons=[["not_a_button",1]])]:
            with self.subTest(request=q),self.assertRaises(Rejected):
                self.sim.request(**q)
        self.assertEqual(self.sim.request("observe")["tick"],0)

    def test_seats(self):
        a=self.sim.start(players=2,scenario=8)
        self.assertFalse(a["peers"])
        self.assertEqual(len(self.sim.request("observe",director=True)["peers"]),1)
        self.sim.request("input",slot=1,axes={"roll":.25})
        self.sim.request("advance",steps=round(a["hz"]*70/120))
        self.assertGreater(self.sim.request("observe",slot=1)["state"]["roll"],5.)
        self.assertLess(abs(self.sim.request("observe",slot=0)["state"]["roll"]),1.)

    def test_replayable(self):
        a=list(flight_trace(self.sim));b=list(flight_trace(self.sim))
        self.assertEqual(a,b)

    def test_wasm(self):
        if WASM is None:
            self.skipTest("Pass path to aircombat.mjs to compare WebAssembly and native traces")
        output=subprocess.run(["node",str(ROOT/"tests/wasm_check.mjs"),str(WASM)],cwd=ROOT,
                              check=True,text=True,capture_output=True,timeout=45)
        trace=json.loads(output.stdout.splitlines()[-1])
        native=list(flight_trace(self.sim))
        self.assertEqual(len(native),len(trace))
        for sample,ref in zip(trace,native):
            self.assertEqual(len(sample),9)
            for value,reference,tolerance in zip(sample,ref,[0,2e-7,2e-7,.01,.005,.005,.005,.005,.02]):
                self.assertLessEqual(abs(value-reference),tolerance)
        print("WebAssembly vs host peak deltas", [max(abs(a[j]-b[j]) for a,b in zip(trace,native)) for j in range(9)])


if __name__=="__main__":
    if len(sys.argv)>1:
        DLL=Path(sys.argv.pop(1)).resolve()
    if len(sys.argv)>1:
        WASM=Path(sys.argv.pop(1)).resolve()
    unittest.main()
