# SPDX-License-Identifier: GPL-3.0-or-later
"""Local mission construction and ownership through the installed host API."""
from __future__ import annotations
import ctypes
import json
import math
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/"tools"))
from host import Rejected, Simulator


def member(aircraft, team=0, control=1, loadout=3, **extra):
    return dict(aircraft=aircraft, team=team, control=control, loadout=loadout, **extra)


def seats(frame):
    return sorted([frame["own"], *frame["peers"]], key=lambda x: x["slot"])


def plan(rows, scenario=8, **extra):
    return dict(scenario=scenario, aircraft=rows[0]["aircraft"], participants=rows,
                weather=0, physicsHz=540, seed=2026, **extra)


class LocalParticipants(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sim = Simulator(DLL)

    @classmethod
    def tearDownClass(cls):
        cls.sim.close()

    def start(self, config):
        return self.sim.request("start", config=config, director=True)

    def test_non_destructive_preview(self):
        rows = [member("F-15C", control=0), member("MiG-29A", rightM=-200.),
                member("F-20", 1), member("J-7G", 1, speedMps=196., upM=35.)]
        current = self.start(plan(rows[:2], 4))
        cfg = plan(rows)
        preview = self.sim.request("departure", config=cfg, includeParticipants=True)
        self.assertEqual(len(preview["participantStarts"]), len(rows))
        after = self.sim.request("observe", director=True)
        self.assertEqual([p["id"] for p in seats(current)], [p["id"] for p in seats(after)])
        self.assertEqual(after["tick"], current["tick"])
        started = self.start(cfg)
        for pos, actual in zip(preview["participantStarts"], seats(started), strict=True):
            self.assertEqual(pos["leader"], actual["leader"])
            for arg, out, tolerance in zip(pos["position"], actual["position"], (1e-5, 1e-5, 1.0)):
                self.assertAlmostEqual(arg, out, delta=tolerance)

    def test_presets_and_local_observation(self):
        for scenario in (4, 5, 8, 9, 10, 11):
            with self.subTest(scenario=scenario):
                rows = [member("F-15C"), member("F-20", loadout=0), member("MiG-29A", int(scenario != 4))]
                if scenario != 4:
                    rows.append(member("J-7G", 1, loadout=1))
                cfg = plan(rows, scenario)
                start = self.start(cfg)
                self.assertTrue(start["allAI"])
                self.assertEqual([x["slot"] for x in seats(start)], list(range(len(rows))))
                self.assertEqual([x["leader"] for x in seats(start)], [-1, 0, 0] if scenario == 4 else [-1, 0, -1, 2])
                for actor, row in zip(seats(start), rows):
                    self.assertEqual((actor["id"], actor["team"], actor["control"], actor["loadout"]),
                                     (row["aircraft"], row["team"], 1, row["loadout"]))
                after = self.sim.frame(32, axes=dict(pitch=.8, roll=-.5), buttons=[["gear", 1]])
                self.assertEqual(after["tick"], 32)
                self.assertFalse(after["state"]["gearDown"])
                self.assertEqual(len(seats(after)), len(rows))
                self.assertTrue(all(x["end"] == 0 for x in seats(after)))
                self.assertNotEqual(after["own"]["position"], start["own"]["position"])
                self.assertTrue(all(x["state"]["behavior"] != "manual" for x in after["peers"]))
                viewed = self.sim.request("observe", slot=len(rows)-1)
                self.assertEqual(viewed["own"]["id"], rows[-1]["aircraft"])
                self.assertEqual(viewed["tick"], 32)
                self.assertTrue(viewed["allAI"])
                with self.assertRaises(Rejected):
                    self.sim.request("input", axes={"roll": .2})

    def test_one_member_can_change_equipment(self):
        first = member("F-15C", control=0, fuel=.5, centerTank=17, externalFuel=.35)
        wing = member("F-15C", fuel=.6)
        target = member("Mirage-2000-5", 1, stations=[9, 8, 0, 0, 0, 0])
        original = self.start(plan([first, wing, target]))
        self.assertFalse(original["allAI"])
        self.assertEqual(original["state"]["control"], 0)
        a = seats(original)
        self.assertEqual([x[0] for x in a[2]["mounts"][:6]], target["stations"])
        self.assertEqual(a[0]["centerTank"], 17)
        self.assertAlmostEqual(a[0]["externalFuelKg"], .35*a[0]["externalCapacityKg"], places=4)
        self.assertEqual(a[1]["externalFuelKg"], 0.)
        # The neighbouring F-15 has the same type. Only the selected
        # instance may pick up the mass and fuel of this tank pair.
        changed = dict(wing, wingTanks=[17, 17], externalFuel=.4)
        b = seats(self.start(plan([first, changed, target])))
        self.assertEqual(a[0], b[0])
        self.assertEqual(a[2], b[2])
        self.assertGreater(b[1]["state"]["mass"], a[1]["state"]["mass"])
        self.assertGreater(b[1]["externalCapacityKg"], 0.)
        self.assertAlmostEqual(b[1]["externalFuelKg"], .4*b[1]["externalCapacityKg"], places=4)
        self.assertEqual(b[1]["state"]["fuel"], a[1]["state"]["fuel"])
        moved = self.sim.frame(16, buttons=[["gear", 1]], director=True)
        self.assertTrue(moved["state"]["gearDown"])
        self.assertFalse(any(x["state"]["gearDown"] for x in moved["peers"]))
        with self.assertRaises(Rejected):
            self.sim.request("control", slot=1, mode=0)
        with self.assertRaises(Rejected):
            self.sim.request("control", slot=0, mode=2)
        self.sim.request("control", slot=0, mode=1)
        observed = self.sim.frame(1, buttons=[["gear", 0]])
        self.assertTrue(observed["allAI"])
        self.assertEqual(observed["state"]["control"], 1)

    def test_map_offsets_and_independent_speed(self):
        anchor = dict(latitude=26.002, longitude=119.301, heading=90., height=2450.,
                      seaLevel=True, fixedAltitude=True, speed=172., separation=6200., offset=300.)
        crew = [member("F-15C", speedMps=190.), member("F-20", rightM=220., trailM=360., upM=55., speedMps=166.),
                member("J-7G", 1, speedMps=173.), member("MiG-29A", 1, rightM=180., trailM=290., upM=-75.)]
        initial = self.start(plan(crew, airStart=anchor))
        own, wing, other, last = seats(initial)
        self.assertAlmostEqual(initial["state"]["targetSpeed"], 190., places=4)
        self.assertAlmostEqual(wing["state"]["targetSpeed"], 166., places=4)
        self.assertAlmostEqual(other["state"]["targetSpeed"], 173., places=4)
        self.assertAlmostEqual(initial["state"]["heading"], 90., delta=.01)
        self.assertAlmostEqual(other["state"]["heading"], 270., delta=.01)
        self.assertAlmostEqual(own["position"][2], 2450., delta=.05)
        self.assertAlmostEqual(wing["position"][2]-own["position"][2], 55., delta=.05)
        self.assertAlmostEqual(last["position"][2]-other["position"][2], -75., delta=.05)

        def east(a, b):
            return (b[1]-a[1])*111390.*math.cos(math.radians(.5*(a[0]+b[0])))

        self.assertAlmostEqual(east(own["position"], wing["position"]), -360., delta=.8)
        self.assertAlmostEqual(east(other["position"], last["position"]), 290., delta=.8)
        self.assertAlmostEqual(east(own["position"], other["position"]), 6200., delta=3.)
        self.assertLess(wing["position"][0], own["position"][0])
        self.assertGreater(last["position"][0], other["position"][0])

    def test_eight_aircraft_and_ai_only_lead(self):
        rows = [member(name, i % 2) for i, name in enumerate(
            ["F-5A", "F-15C", "J-12", "MiG-29A", "F-20", "J-7G", "J-8I", "Lightning-F6"])]
        config = plan(rows)
        initial = self.sim.start(**config)
        self.assertEqual(len(seats(initial)), 8)
        self.assertEqual([x["leader"] for x in seats(initial)], [-1, -1, 0, 1, 0, 1, 0, 1])
        self.assertEqual(len({tuple(x["position"]) for x in seats(initial)}), 8)
        self.assertTrue(initial["allAI"])
        with self.assertRaises(Rejected):
            self.sim.request("control", slot=0, mode=0)
        self.assertEqual(self.sim.frame(12, slot=5)["slot"], 5)
        self.assertEqual(self.sim.request("observe")["tick"], 12)

    def test_ai_recording_does_not_take_control(self):
        cfg = plan([member("F-15C"), member("F-20"), member("MiG-29A", 1), member("J-7G", 1)], 10)
        self.sim.start(**cfg)
        expected = self.sim.frame(12, slot=2, archive=True, packedDebris=True)
        # The observer's current hardware state may accompany a recording.
        # It cannot steer the viewed aircraft or alter its switches.
        self.sim.start(**cfg)
        request = dict(op="frame", steps=12, slot=2, archive=True, packedDebris=True,
                       axes=dict(roll=.75, throttle=0.), buttons=[["gear", 1], ["flaps", 1, .5]])
        read = self.sim.lib.ac_recorded_frame
        read.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.POINTER(ctypes.c_char_p)]
        read.restype = ctypes.c_char_p
        members = ctypes.c_char_p()
        actual = json.loads(read(self.sim.handle, json.dumps(request).encode(), ctypes.byref(members)))
        self.assertTrue(members.value)
        actual["members"] = json.loads(members.value)
        self.assertEqual(actual, expected)
        slots = self.sim.lib.ac_recorded_slots
        slots.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int), ctypes.c_int]
        slots.restype = ctypes.c_int
        numbers = (ctypes.c_int * 4)()
        self.assertEqual(slots(self.sim.handle, numbers, 4), 4)
        self.assertEqual(list(numbers), [2, 0, 1, 3])

    def test_rejected_layouts_do_not_replace_session(self):
        crew = [member("F-15C", control=0), member("MiG-29A", 1)]
        self.start(plan(crew))
        self.sim.frame(4)
        invalid = [
            plan([crew[0]]), plan(crew + [member("J-7G")]*7), plan(crew, players=2),
            plan(crew, 0), plan(crew, 4), plan(crew, sandbox=1),
            plan([crew[0], member("F-20")]),
            plan([member("F-15C", 1), crew[0]]),
            plan([member("F-5A", control=0), crew[1]]),
            plan([crew[0], member("J-7G", 1, control=0)]),
            plan([crew[0], member("B737-800", 1)], 9),
            plan([crew[0], member("An-22", 1)], 10),
            plan([crew[0], member("F-15C", rightM=0., trailM=0., upM=0.)], 4),
            plan([crew[0], member("F-20", upM=-3000.)], 4),
        ]
        for bad in [dict(team=2), dict(control=2), dict(aircraft="missing"),
                    dict(speedMps=406.), dict(rightM=-12501.), dict(trailM=12501.), dict(upM=3001.),
                    dict(loadout=4), dict(fuel=1.01), dict(externalFuel=-.01),
                    dict(stations=[1]), dict(centerTank=17), dict(wingTanks=[17, 17])]:
            invalid.append(plan([crew[0], dict(crew[1], **bad)]))
        for cfg in invalid:
            with self.subTest(cfg=cfg):
                with self.assertRaises(Rejected):
                    self.start(cfg)
                frame = self.sim.request("observe")
                self.assertEqual(frame["tick"], 4)
                self.assertEqual(frame["slot"], 0)
                self.assertEqual(frame["own"]["id"], "F-15C")

    def test_old_network_and_old_formation(self):
        self.sim.start(aircraft="F-20", scenario=8, players=2)
        remote = self.sim.request("observe", slot=1, director=True)
        self.assertNotIn("allAI", remote)
        self.assertEqual(remote["state"]["control"], 2)
        self.sim.request("input", slot=1, buttons=[["nav_lights", 0]])
        self.assertFalse(self.sim.frame(1, slot=1)["state"]["navigationLights"])
        self.sim.start(aircraft="F-15C", scenario=4, wingman="F-20", opponent="MiG-29A")
        formation = self.sim.request("observe", director=True)
        self.assertNotIn("allAI", formation)
        self.assertEqual([x["id"] for x in seats(formation)], ["F-15C", "F-20", "MiG-29A"])


if __name__ == "__main__":
    DLL = Path(sys.argv.pop(1)).resolve() if len(sys.argv)>1 else None
    unittest.main()
