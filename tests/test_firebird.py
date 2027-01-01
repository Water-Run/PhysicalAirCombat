# SPDX-License-Identifier: GPL-3.0-or-later
"""Independent J-10A load, motion and structural tests using aircombat_host."""
from pathlib import Path
import json
import os
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from host import Simulator

DLL = None
KEY = "J-10A"
GEAR = json.loads((ROOT / "data/gear/J-10A.json").read_text("utf8"))
SHELL = json.loads((ROOT / "data/shells/J-10A.json").read_text("utf8"))
AIRFRAME = json.loads((ROOT / "data/fleet.json").read_text("utf8"))[KEY]
CONFIG = dict(aircraft=KEY, scenario=0, weather=0, loadout=3, assist=False,
              assistLevel=0, bareControls=True, seed=26369, physicsHz=480)


class Firebird(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim = Simulator(DLL)

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def fly(self, pitch, failed=None, severity=1.5):
        initial = self.sim.start(**CONFIG)
        self.assertEqual(initial["own"]["eye"], SHELL["eye"])
        self.assertEqual(len(initial["own"]["motors"]), 1)
        axes = {"pitch": pitch, "throttle": .80}
        before = self.sim.frame(120, axes=axes, archive=True)
        if failed is not None:
            action = self.sim.request("fault", part=failed, severity=severity)
            self.assertEqual(action["tick"], before["tick"])
        final = self.sim.frame(220, axes=axes, archive=True)
        self.assertEqual(final["tick"], initial["tick"] + 340)
        for frame in (initial, before, final):
            state = frame["state"]
            self.assertFalse(state["destroyed"])
            self.assertEqual(len(state["engines"]), 1)
            self.assertGreater(state["engines"][0]["flow"], 0)
            self.assertAlmostEqual(sum(tank["kg"] for tank in state["tanks"]),
                                   state["fuel"], delta=.025)
            # A part that comes off leaves the aircraft, not the world.
            shed = sum(piece["mass"] for piece in frame["debris"])
            self.assertAlmostEqual(state["mass"] - state["fuel"] + shed,
                                   initial["state"]["mass"] - initial["state"]["fuel"], delta=.02)
            if failed is None or frame is not final:
                self.assertFalse(frame["debris"])
        self.assertLess(final["state"]["fuel"], initial["state"]["fuel"])
        self.assertEqual(final["state"]["fuelReleasedKg"], 0.)
        return final

    def test_opposite_incidence_changes_moment_and_bending(self):
        push = self.fly(-.55)
        pull = self.fly(.55)
        for sign, frame in ((-1, push), (1, pull)):
            own, state = frame["own"], frame["state"]
            for servo, flex in zip(own["servos"], own["flex"]):
                self.assertGreater(sign * servo[3], .12)
                self.assertGreater(sign * flex[0], .02)
            self.assertGreater(sign * state["qDegS"], 10.)
            self.assertGreater(sign * (state["nz"] - 1.), 1.)
            self.assertLess(abs(state["pDegS"]), .1)
        self.assertGreater(pull["own"]["intake"][0][0], push["own"]["intake"][0][0] + .005)

    def test_one_foreplane_at_a_time(self):
        intact = self.fly(.55)
        def module(frame, part):
            return next(m for m in frame["members"] if m["id"] == part)
        # The blow carries the mass of the foreplane at 32, 72 and 128 m/s.
        # Whether the root holds follows from its strength.
        for part, roll in ((9, -1.), (10, 1.)):
            severed = []
            for severity in (1., 1.5, 2.):
                damaged = self.fly(.55, part, severity)
                lost = [piece["part"] for piece in damaged["debris"]]
                self.assertIn(lost, ([], [part]))
                severed.append(bool(lost))
                changed = module(damaged, part)
                self.assertLess(changed["health"], module(intact, part)["health"])
                self.assertLess(changed["airForce"][1], module(intact, part)["airForce"][1])
                self.assertGreater(roll * (damaged["state"]["pDegS"] - intact["state"]["pDegS"]), .01)
                self.assertLess(damaged["state"]["qDegS"], intact["state"]["qDegS"])
                self.assertTrue(any(d["id"] == part for d in damaged["own"]["damage"]))
            self.assertEqual(severed, sorted(severed), "a harder blow spared the root")
            self.assertEqual({severed[0], severed[-1]}, {False, True})

    def test_parked_compression_follows_fuel(self):
        previous = None
        for fraction in (0., .75, 1.):
            state = self.sim.request("stand", config=dict(CONFIG, fuel=fraction), parked=True, steps=48)
            for _ in range(23):
                state = self.sim.request("stand", steps=48)
            own = state["own"]
            self.assertEqual(own["legs"], [1., 1., 1.])
            self.assertAlmostEqual(state["state"]["fuel"], fraction * AIRFRAME["fuel_capacity_kg"], delta=.1)
            self.assertAlmostEqual(own["compression"][1], own["compression"][2], places=5)
            if fraction == .75:
                self.assertAlmostEqual(own["compression"][1], GEAR["reference_compression_m"], delta=.001)
            if previous:
                self.assertGreater(own["compression"][1], previous["compression"][1])
                self.assertLess(own["flex"][0][0], previous["flex"][0][0])
            previous = own

    def test_running_steering_and_unpowered_contrast(self):
        for scenario in (1, 2):
            self.sim.start(**dict(CONFIG, scenario=scenario))
            for sign in (-1., 1.):
                t = self.sim.frame(288, buttons=[["parking", 0]],
                                   axes={"yaw": .8 * sign, "throttle": .10})
                self.assertTrue(t["state"]["wow"])
                if scenario == 1:
                    self.assertAlmostEqual(t["own"]["noseSteer"], 0., places=4)
                else:
                    self.assertGreater(sign * t["own"]["noseSteer"], .28)
                    self.assertGreater(abs(t["own"]["wheel"][0]), .003)

    def test_detached_mass_and_dry_airframe_balance(self):
        self.sim.start(**CONFIG)
        cmd = {"pitch": .55, "throttle": .8}
        initial = self.sim.frame(120, axes=cmd, archive=True)
        for _ in range(2):
            self.sim.request("fault", part=9, severity=2.)
            result = self.sim.frame(60, axes=cmd, archive=True)
        component = next(p for p in result["members"] if p["id"] == 9)
        self.assertTrue(component["detached"])
        pieces = [p for p in result["debris"] if p["owner"] == 0]
        self.assertEqual([p["part"] for p in pieces], [9])
        self.assertAlmostEqual(pieces[0]["mass"], component["mass"], delta=.05)
        dry = lambda f: f["state"]["mass"] - f["state"]["fuel"]
        self.assertAlmostEqual(dry(initial), dry(result) + sum(p["mass"] for p in pieces), delta=.05)


if __name__ == "__main__":
    if len(sys.argv) > 1 and not sys.argv[1].startswith("-"):
        DLL = Path(sys.argv.pop(1))
    os.environ.setdefault("JSBSIM_DEBUG", "0")
    unittest.main()
