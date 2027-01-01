# SPDX-License-Identifier: GPL-3.0-or-later
"""End-to-end shaft indication, recorded phase and engine independence."""
from pathlib import Path
import math
import os
import sys
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator

DLL=None
START=dict(weather=0,scenario=0,runway=2,sandbox=1,testHeight=6000.,testSpeed=218.,
           testPitch=2.2,loadout=3,fuel=.75,assist=False,assistLevel=0,physicsHz=480,seed=2046)


class SingleSpool(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim=Simulator(DLL)
    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def test_jet_shaft_and_recorded_phase(self):
        for name,reference,count in [("Lightning-F6",8000.,2),("Mirage-2000-5",10600.,1)]:
            with self.subTest(model=name):
                previous=self.sim.start(**START,aircraft=name)
                for step in range(68):
                    flight=self.sim.frame(1,axes={"throttle":.82 if step<46 else .28})
                    self.assertEqual(len(flight["own"]["motors"]),count)
                    for k in range(count):
                        engine=flight["state"]["engines"][k]
                        rotor=flight["own"]["motors"][k]
                        self.assertAlmostEqual(engine["n1"],engine["n2"],places=5)
                        self.assertAlmostEqual(engine["rpm"],engine["n2"]*.01*reference,delta=.08)
                        self.assertEqual(rotor[0],rotor[3])
                        self.assertAlmostEqual(rotor[8],engine["rpm"],places=3)
                        old=previous["own"]["motors"][k]
                        delta=math.remainder(rotor[14]-old[14],math.tau)
                        self.assertAlmostEqual(delta,math.tau*rotor[8]/(60.*480.),delta=.00007)
                    previous=flight

    def test_tandem_engines_remain_independent(self):
        # An AI stand owns its power levers. Change one physical mounting
        # at a time while keeping both commands identical.
        for i in (0,1):
            # Blows below the yield of the mounting leave nothing. Above it each
            # one costs this engine more speed and the other none.
            previous,levels=None,0
            for step in range(6,40):
                self.sim.start(**START,aircraft="Lightning-F6")
                self.sim.request("fault",part=7+i,severity=step*.025)
                frame=self.sim.frame(steps=192)
                pair=frame["state"]["engines"]
                self.assertEqual(pair[1-i]["health"],1.)
                for engine in pair:self.assertEqual(engine["n1"],engine["n2"])
                if pair[i]["health"]>.995:continue
                if pair[i]["health"]<.05:break
                self.assertGreater(pair[1-i]["rpm"],pair[i]["rpm"])
                if previous:
                    self.assertLess(pair[i]["rpm"],previous[i]["rpm"])
                    self.assertAlmostEqual(pair[1-i]["rpm"],previous[1-i]["rpm"],delta=.2)
                previous=pair
                levels+=1
            self.assertGreaterEqual(levels,3)
            pair=previous
            self.assertGreater(pair[1-i]["rpm"]-pair[i]["rpm"],100.)

    def test_two_spool_fan_remains_distinct(self):
        self.sim.start(**START,aircraft="B737-800")
        frame=self.sim.frame(48,axes={"throttle":.79})
        self.assertGreater(abs(frame["state"]["engines"][0]["n1"]-frame["state"]["engines"][0]["n2"]),.1)
        self.assertEqual(frame["state"]["engines"][0]["rpm"],0.)


if __name__=="__main__":
    if len(sys.argv)>1 and not sys.argv[1].startswith("-"):
        DLL=Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG","0")
    unittest.main()
