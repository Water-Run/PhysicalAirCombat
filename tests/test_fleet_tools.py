# SPDX-License-Identifier: GPL-3.0-or-later
"""Small synthetic regressions for the offline fleet inspection tools.

Run with the skin.py dependencies. No exported scenes or flight logs needed.
"""
from pathlib import Path
import json
import sys
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import crossing
from model_guard import axle_check, wheel_basis


def pose(x=0., y=0., z=0.):
    return [1., 0., 0., 0., 1., 0., 0., 0., 1., x, y, z]


def node(name, parent=-1, part=0):
    return dict(name=name, parent=parent, part=part, props={}, absolute=pose(), local=pose())


class Planforms(unittest.TestCase):
    def test_wing_area_matches_reference(self):
        """Cross-check two independent columns of the table.

        The rib stack comes from root chord, taper and sweep. The reference
        area is entered separately. Swapped or mistyped columns show up as a
        wing many times larger than its own reference.
        """
        for name, a in json.loads((ROOT/"data/fleet.json").read_text("utf8")).items():
            ribs = a["plan"]["ribs"]
            chord = [r[2]-r[1] for r in ribs]
            exposed = sum((q[0]-p[0])*(c+d)/2. for p, q, c, d in zip(ribs, ribs[1:], chord, chord[1:]))
            gross = 2.*(exposed+ribs[0][0]*chord[0])
            with self.subTest(aircraft=name):
                self.assertLess(chord[-1], chord[0]*1.001)
                self.assertGreater(gross/a["area_m2"], .7)
                # A variable wing is stored swept forward, and a glove or
                # body section counts here but not in every reference.
                self.assertLess(gross/a["area_m2"], 1.6)
                if "taper" in a:
                    self.assertTrue(.05 <= a["taper"] <= 1.01 and 0. <= a["wing_sweep"] <= 75., a["taper"])


class Crossings(unittest.TestCase):
    def setUp(self):
        self.nodes = [node("skin"), node("wheel", part=14), node("tyre", 1, 14),
                      node("hinged door", part=14), node("panel", 3, 14)]
        # The wheel holds still as the door crosses it on the second sample.
        self.samples = [dict(frame=i, gear=g, legs=[g]*3, matrices={"1": pose(), "3": pose(z=z)})
                        for i, (g, z) in enumerate([(0., 2.), (1., 0.), (0., 2.)])]

    def test_reverse_owner_and_stationary_partner(self):
        xy = [[-1., -1., 0.], [1., -1., 0.], [0., 1., 0.]]
        yz = [[0., -.1, -.5], [0., .1, .5], [0., -.1, .5]]
        xyz = np.vstack([yz, xy, np.array(yz)+[.25, 0., 0.]])
        frames = [(self.nodes[n], None, np.array([[0, 1, 2]]), offset)
                  for n, offset in [(0, 0), (2, 3), (4, 6)]]
        movers = crossing.validate_samples(self.nodes, self.samples, True)
        result = crossing.scan(self.nodes, frames, xyz, self.samples, movers, {"wheel"})
        rows = {r["kind"]: r for r in result}
        self.assertEqual(rows["reverse"]["other"], "0/0 skin")
        self.assertEqual(rows["reverse"]["poses"], 1)
        self.assertEqual(rows["mutual"]["first_frame"], 1)
        self.assertEqual(rows["mutual"]["poses"], 2)
        self.assertEqual(rows["mutual"]["other"], "2/14 tyre")

    def test_near_endpoint_does_not_hide_second_wall(self):
        verts = np.array([[x, y, z] for z in (.0001, .25) for x, y in ((-1, -1), (1, -1), (0, 1))])
        scene = crossing.make_scene(verts, np.arange(6).reshape(2, 3))
        _, points, ids = crossing.pierce(scene, np.zeros((1, 3)), np.array([[0., 0., .5]]))
        self.assertEqual(list(ids), [1])
        self.assertAlmostEqual(points[0, 2], .25)

    def test_door_outside_contact_bounds_can_close_a_bay(self):
        vertices = np.array([[x, y, z] for z in (-1., 1.) for x, y in
                             ((-1., -1.), (1., -1.), (1., 1.), (-1., 1.))])
        faces = [[0, 1, 2], [2, 3, 0]]
        for i in range(4):
            j = (i+1) % 4
            faces.extend([[i, j, j+4], [j+4, i+4, i]])
        walls = crossing.make_scene(vertices, np.array(faces))
        lid = np.array([[4, 5, 6], [6, 7, 4]])
        door = crossing.Mover(3, self.nodes, vertices, [(4, lid)], [lid])
        opened = dict(matrices={"3": pose(x=4.)})
        door.track([self.samples[1], self.samples[1], opened, self.samples[1]])
        point = np.zeros((1, 3))
        moving = crossing.MovingCover([door])
        self.assertTrue(crossing.expose(point, 1, crossing.MovingCover([]), walls)[0])
        self.assertFalse(crossing.expose(point, 1, moving, walls)[0])
        self.assertTrue(crossing.expose(point, 2, moving, walls)[0])
        self.assertFalse(crossing.expose(point, 3, moving, walls)[0])

    def test_missing_matrix_and_incomplete_cycle_fail(self):
        with self.assertRaisesRegex(ValueError, "incomplete"):
            crossing.validate_samples(self.nodes, self.samples[:-1], True)
        self.samples[1]["matrices"].pop("3")
        with self.assertRaisesRegex(ValueError, "actuator"):
            crossing.validate_samples(self.nodes, self.samples, True)

    def test_dropped_tick_fails_even_when_frames_are_renumbered(self):
        for row, tick in zip(self.samples, (12, 13, 15)):
            row["tick"] = tick
        with self.assertRaisesRegex(ValueError, "incomplete"):
            crossing.validate_samples(self.nodes, self.samples, True)


class Axles(unittest.TestCase):
    def setUp(self):
        self.legs = json.loads((ROOT / "data/gear/A340-313.json").read_text("utf8"))["legs"]
        self.nodes = []
        down, up = {}, {}
        self.centres = []
        for k, leg in enumerate(self.legs):
            pivot, axle = np.array(leg["pivot"]), np.array(leg["axle"])
            w, r = leg["wheel"], leg["retract"]
            pitch, roll = np.deg2rad([r["pitch_deg"], r["roll_deg"]])
            c, s = np.cos(pitch), np.sin(pitch)
            rx = np.array([[1, 0, 0], [0, c, -s], [0, s, c]])
            c, s = np.cos(roll), np.sin(roll)
            rz = np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])
            for j in range(w["axles"]):
                i = len(self.nodes)
                self.centres.append(i)
                wheel = node("wheel", part=13+k if k < 3 else 0)
                if k >= 3:
                    wheel["props"]["leg"] = k
                self.nodes.append(wheel)
                wheel["local"] = pose(z=(j-(w["axles"]-1)*.5)*w["axle_spacing"])
                for side in (-1, 1):
                    hub = node("hub", i)
                    hub["local"] = pose(side*w["spacing"]*.5)
                    self.nodes.append(hub)
                p = axle + [0., 0., j*w["axle_spacing"]]
                down[str(i)] = pose(*p)
                up[str(i)] = pose(*(pivot+rx @ rz @ (p-pivot+[0., r["shorten_m"], 0.])))
        self.samples = [dict(phase="clean", gear=0., legs=[0.]*3, matrices=up),
                        dict(phase="travel", gear=1., legs=[1.]*3, matrices=down)]

    def test_rear_axle_and_centre_leg(self):
        self.assertEqual(len(self.centres), 6)
        axle_check("A340-313", self.legs, self.nodes, self.samples)
        for i in (self.centres[2], self.centres[-1]):
            with self.subTest(wheel=i):
                p = self.samples[0]["matrices"][str(i)]
                p[10] += .01
                with self.assertRaisesRegex(ValueError, "displaced"):
                    axle_check("A340-313", self.legs, self.nodes, self.samples)
                p[10] -= .01

    def test_hub_orbit(self):
        self.nodes[self.centres[1]+1]["local"][11] += .02
        with self.assertRaisesRegex(ValueError, "off axle"):
            axle_check("A340-313", self.legs, self.nodes, self.samples)

    def test_measured_angle_is_not_reduced_twice_during_retraction(self):
        row = dict(steer=1., noseSteer=.12, wheel=[0., 0., 0.])
        pitch = np.pi/4
        basis = wheel_basis(row, 0, .5, pitch, 0., self.legs[0]["retract"], np.zeros(3))
        self.assertAlmostEqual(-basis[0, 2], np.sin(.12))
        row.pop("noseSteer")
        legacy = wheel_basis(row, 0, .5, pitch, 0., self.legs[0]["retract"], np.zeros(3))
        self.assertAlmostEqual(-legacy[0, 2], np.sin(.26))

    def test_steering_and_spin_do_not_displace_the_axles(self):
        down = self.samples[1]
        down.update(steer=1., wheel=[np.pi/2, np.pi/2, 0.])
        # Only the left bogie rolls. Both its axles must rotate around -X.
        for i in self.centres[1:3]:
            down["matrices"][str(i)][:9] = [1., 0., 0., 0., 0., -1., 0., 1., 0.]
        nose = down["matrices"][str(self.centres[0])]
        for angle in (.37, -.37, 0., None):
            down["noseSteer"] = angle
            a = .52 if angle is None else angle
            c, s = np.cos(a), np.sin(a)
            nose[:9] = [c, 0., s, s, 0., -c, 0., 1., 0.]
            axle_check("A340-313", self.legs, self.nodes, self.samples)
        nose[2] *= -1.
        with self.assertRaisesRegex(ValueError, "steering or spin"):
            axle_check("A340-313", self.legs, self.nodes, self.samples)
        nose[2] *= -1.
        down["matrices"][str(self.centres[2])][5] = 1.
        with self.assertRaisesRegex(ValueError, "steering or spin"):
            axle_check("A340-313", self.legs, self.nodes, self.samples)


if __name__ == "__main__":
    unittest.main()
