# SPDX-License-Identifier: GPL-3.0-or-later
"""Small deterministic fixtures for the headless mesh gate. No baked game assets required."""
from io import StringIO
import json
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import numpy as np

import articulation as art
import crossing
import model_guard
import verify_fleet


REST = np.vstack([np.eye(3), [0., 0., 0.]])
LEGS = [{"wheel": {"radius": .4}}]


def node(name, parent=-1, part=13):
    return {"parent": parent, "name": name, "part": part, "props": {}, "absolute": REST.ravel().tolist()}


def mover(name, pose=REST):
    return SimpleNamespace(node=node(name), poses=[(0, pose)], base=REST)


def sample(phase, frame, ids, shift=0.):
    poses = {str(i): REST.copy() for i in ids}
    poses["1"][3, 0] += shift
    return {"phase": phase, "frame": frame, "tick": frame, "gear": .6, "canopy": 0.,
            "noseSteer": 0., "compression": [0.], "load": [0.], "legs": [.6],
            "matrices": {i: m.ravel().tolist() for i, m in poses.items()}}


def fixture(moving, reverse=False, legacy=False):
    # A small edge through a large perpendicular face. Exchanging the two
    # sizes leaves only fixed -> mobile intersections in the second case.
    nodes = [node("skin", part=0), node("wheel")]
    ids = [1]
    if moving:
        nodes.append(node("sliding door"))
        ids.append(2)
    x, y = (1., .2) if reverse else (.2, 1.)
    wheel = [[-x, 0, -x], [x, 0, -x], [0, 0, x]]
    panel = [[-y, -y, 0], [y, -y, 0], [0, y, 0]]
    still = panel if not moving else [[4, 3, 1], [5, 3, 1], [5, 4, 1]]
    xyz = np.asarray(still+wheel+(panel if moving else []), dtype=float)
    frames = [(n, None, np.array([[0, 1, 2]]), 3*i) for i, n in enumerate(nodes)]
    samples = [sample("extend", 0, ids), sample("extend", 1, ids, 2.),
               sample("extend", 2, ids), sample("retract", 3, ids)]

    def collect(tally, parts, actuator):
        return art.summarize_pairs(nodes, samples, LEGS, tally, parts, actuator)
    return crossing.scan(nodes, frames, xyz, samples, set(ids), collect=None if legacy else collect)


class ArticulationTests(unittest.TestCase):
    def test_inclined_journal_is_limited_to_its_axis(self):
        door=mover("hinged door")
        door.node["props"]["motion"]={"door_axis":[0.,-.15,1.]}
        pose=REST.copy()
        pose[3]=[.3,0,0]
        door.poses.append((1,pose))
        for x,status in ((.01,"joint"),(.05,"interference")):
            self.assertEqual(art.classify(door,None,LEGS,False,1,np.array([[x+.3,-.15,1.]]))[0],status)

    def test_wing_bearing_uses_independent_rail_samples(self):
        cover=node("hinged door",part=14)
        cover["props"]["motion"]={"door_axis":[0,0,1]}
        leg={"pivot":[-2,0,.8]}
        # Uniform support shift. Body height, wheelbase and control
        # commands are fixed. Only the recorded edge displacements vary.
        curve=[0,375,0]*22
        rows=[{"rails":[curve,[0]*66],"legs":[0,t,0]} for t in (0.,.5,1.)]
        shift,turn=model_guard.wing_bearing("Lightning-F6",leg,1,[cover],rows)
        np.testing.assert_allclose(shift[:,1],[.0375,.01875,0.])
        np.testing.assert_allclose(turn,np.tile(np.eye(3),(3,1,1)),atol=1.e-8)
        rows[0]["rails"][0]=[0,0,0,0,200,0]*11
        _,turn=model_guard.wing_bearing("Lightning-F6",leg,1,[cover],rows)
        self.assertGreater(turn[0,1,2],0)
        np.testing.assert_allclose(np.linalg.det(turn),np.ones(3),atol=1.e-7)
        rows[0]["rails"]=[]
        with self.assertRaises(ValueError):
            model_guard.wing_bearing("Lightning-F6",leg,1,[cover],rows)

    def test_legacy_axle_height_and_local_suspension(self):
        shift=np.array([-.0001,-.05597,-.000156])
        position=model_guard.carrier_displacement
        np.testing.assert_allclose(position(shift,1.,.1675,[]),[-.0001,0.,-.000156])
        np.testing.assert_allclose(position(shift,1.,.1675,[[.14,.0275,0.,.55]]),shift)
        np.testing.assert_allclose(position(shift,.6,.1675,[]),shift)
        np.testing.assert_allclose(position(shift,1.,0.,[]),shift)
        np.testing.assert_allclose(position(-shift,1.,.02,[]),[.0001,.03597,.000156])
        self.assertEqual(shift[1],-.05597)

    def test_legacy_visibility_path(self):
        entry, = fixture(False, legacy=True)
        self.assertEqual(entry["kind"], "forward")
        self.assertGreater(entry["exposed"], 0)

    def test_reverse_edges(self):
        for reverse in (False, True):
            report = fixture(False, reverse)
            self.assertEqual(report["counts"], {"interference": 1})
            pair = report["pairs"][0]
            self.assertEqual(pair["directions"], ["reverse" if reverse else "forward"])
            self.assertEqual(pair["witness"]["meshB"]["name"], "skin")

    def test_mutual_and_repeat_passes(self):
        report = fixture(True)
        pair, = report["pairs"]
        self.assertEqual(pair["directions"], ["mutual"])
        self.assertEqual(pair["status"], "interference")
        self.assertEqual(pair["b"]["name"], "sliding door")
        self.assertEqual([(i["phase"], i["frames"]) for i in pair["intervals"]],
                         [("extend", [0, 0]), ("extend", [2, 2]), ("retract", [3, 3])])

    def test_sleeve_cannot_hide_tyre(self):
        wheel, shaft = mover("wheel"), mover("oleo")
        for radius, expect in ((.08, "joint"), (.36, "interference")):
            status, _, _ = art.classify(wheel, shaft, LEGS, True, 0, np.array([[0., radius, 0.]]))
            self.assertEqual(status, expect)
        self.assertEqual(art.classify(wheel, mover("hinged door"), LEGS, True, 0,
                                     np.array([[0., .01, 0.]]))[0], "interference")

    def test_fixed_trunnion_has_finite_length_and_radius(self):
        support = node("trunnion mount")
        legs = [{"wheel": {"radius": .4}, "retract": {"pitch_deg": 80., "roll_deg": 0.}}]
        for x, y, status in [(.35, .08, "joint"), (.45, .08, "interference"), (.35, .22, "interference")]:
            points = np.array([[x, y, 0.]])
            result = art.classify(mover("gear swing"), None, legs, False, 0, points, support)
            self.assertEqual(result[0], status)

    def test_canopy_limit_and_hinge(self):
        pose = np.vstack([[[1., 0., 0.], [0., 0., 1.], [0., -1., 0.]], [0., 0., 0.]])
        cover = mover("canopy hinge")
        cover.poses.append((1, pose))
        for p, frame, status in [([.4, 0., .001], 1, "joint"), ([0., 0., .4], 1, "interference"),
                                 ([0., 0., .4], 0, "review")]:
            self.assertEqual(art.classify(cover, None, LEGS, False, frame, np.array([p]))[0], status)

    def test_combined_release_and_tilt(self):
        fraction=np.array([0.,.18,.59,1.,.59,.18,0.])
        track=np.tile(REST.reshape(12),(len(fraction),1))
        guide={"release_guide":[0.,.123,-.013],"tilt":.72}
        track[:,9:]=fraction[:,None]*guide["release_guide"]
        for i,angle in enumerate([0.,0.,.36,.72,.36,0.,0.]):
            track[i,:9]=model_guard.rotation_matrix(0,angle).T.ravel()
        model_guard.canopy_path(track,fraction,guide,[0.,.06,-1.11])
        with self.assertRaisesRegex(ValueError,"did not clear"):
            model_guard.canopy_path(track,fraction,guide,[0.,0.,0.])
        for column,diagnosis in [(3,"tilt"),(11,"rail")]:
            bad=track.copy()
            bad[4,column]+=.003
            with self.assertRaisesRegex(ValueError,diagnosis):
                model_guard.canopy_path(bad,fraction,guide,[0.,.06,-1.11])

    def test_slide_only_travel(self):
        fraction=np.array([0.,1.,0.])
        track=np.tile(REST.reshape(12),(3,1))
        for travel in [.31,.14]:
            guide={"release_guide":[0.,0.,travel],"tilt":0.}
            track[1,11]=travel
            if travel>.15:model_guard.canopy_path(track,fraction,guide)
            else:
                with self.assertRaisesRegex(ValueError,"did not clear"):
                    model_guard.canopy_path(track,fraction,guide)

    def test_phase_restart_and_missing_delta(self):
        row = sample("extend", 0, [1])
        delta = {"phase": "extend", "matrices": {}, "delta": True}
        rows = crossing.sample_rows(StringIO(json.dumps(row)+"\n"+json.dumps(delta)))
        self.assertEqual(rows[0]["matrices"], rows[1]["matrices"])
        with self.assertRaises(ValueError):
            crossing.sample_rows(StringIO(json.dumps(delta)))

    def test_failed_samples_never_use_previous_report(self):
        with patch.object(verify_fleet, "run", side_effect=[4, 0, 1, 0, 0]) as run, patch("sys.stderr", StringIO()):
            self.assertEqual(verify_fleet.mechanisms(["a", "b", "c"], "godot", {}), ["a", "b"])
            self.assertEqual(run.call_count, 5)
            self.assertEqual(run.call_args_list[1].args[0][-1], "b")


if __name__ == "__main__":
    unittest.main()
