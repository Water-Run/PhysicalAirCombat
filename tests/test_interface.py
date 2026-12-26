# SPDX-License-Identifier: GPL-3.0-or-later
from pathlib import Path
import json
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator, Rejected

DLL = None
WASM = None


def flight_trace(sim):
    for aircraft in ["F-20", "MiG-29A", "F-15C", "J-7G", "J-10A"]:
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
        self.sim.request("advance",steps=70)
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
