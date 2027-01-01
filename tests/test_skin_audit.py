# SPDX-License-Identifier: GPL-3.0-or-later
"""The closed-skin check must pass a sewn seam and still catch a bad joint."""
import importlib.util
from pathlib import Path
import sys
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))


def tube(z0, r0, z1, r1, steps, phase=0.):
    a = phase + np.arange(steps + 1) * 2 * np.pi / steps
    ring = lambda z, r: np.stack([r * np.cos(a), r * np.sin(a), np.full(len(a), z)], 1)
    xyz = np.concatenate([ring(z0, r0), ring(z1, r1)])
    j, n = np.arange(steps), steps + 1
    return xyz, np.concatenate([np.stack([j, j + 1, j + n + 1], 1), np.stack([j, j + n + 1, j + n], 1)])


@unittest.skipUnless(importlib.util.find_spec("embreex"), "embreex is not installed")
class Seams(unittest.TestCase):
    def count(self, *sheets):
        """Length of bad joint between skins, in cells of 2 cm."""
        import skin_audit
        shut = object.__new__(skin_audit.Closed)
        offset, points, faces, owner = 0, [], [], []
        for i, (xyz, tri) in enumerate(sheets):
            points.append(xyz); faces.append(tri + offset); owner += [i] * len(tri); offset += len(xyz)
        shut.xyz = np.concatenate(points).astype(np.float32).astype(np.float64)
        shut.faces, shut.owner = np.concatenate(faces).astype(np.int32), np.array(owner)
        n = np.cross(*(shut.xyz[shut.faces[:, k]] - shut.xyz[shut.faces[:, 0]] for k in (1, 2)))
        shut.normal = n / np.linalg.norm(n, axis=1)[:, None]
        shut.scene = skin_audit.make_scene(shut.xyz, shut.faces)
        shut.sphere = skin_audit.directions(skin_audit.VIEWS)
        shut.kind = {i: "skin" for i in range(len(sheets))}
        return sum(row[0] for row in shut.overlaps())

    def test_sewn_seam_is_clean(self):
        # In this attitude rounding finds contacts along the shared ring, as it
        # did on the inlet of the A340. They used to count as 10 cm of overlap.
        a, b = .016440104115153276, -.03393763658946495
        turn = np.array([[np.cos(b), 0, np.sin(b)], [0, 1, 0], [-np.sin(b), 0, np.cos(b)]]) @ \
            np.array([[1, 0, 0], [0, np.cos(a), -np.sin(a)], [0, np.sin(a), np.cos(a)]])
        pair = []
        for xyz, tri in (tube(-.105, .956, 0, .935, 64), tube(0, .935, .23, .93, 64)):
            pair.append((xyz @ turn.T + [-2.32282354183849, -2.4226935931811777, 5.293319459276593], tri))
        self.assertEqual(self.count(*pair), 0)

    def test_unequal_steps_are_caught(self):
        self.assertGreater(self.count(tube(-1, .8, .01, .9, 56), tube(0, .9, 1, .95, 80)), 20)

    def test_shallow_crossing_is_caught(self):
        self.assertGreater(self.count(tube(-1, .88, 1, .92, 64), tube(-1, .92, 1, .88, 64, .03)), 20)

    def test_crossing_beside_a_seam_is_caught(self):
        # The two share their front ring, and the second cuts back through the first.
        a, b = tube(0, .9, 1, .95, 64), tube(0, .9, 1, .95, 64)
        bent = np.concatenate([b[0][:65], tube(.5, .935, 1, .90, 64)[0]])
        tri = np.concatenate([b[1], b[1] + 65])
        self.assertGreater(self.count(a, (bent, tri)), 20)


if __name__ == "__main__":
    unittest.main()
