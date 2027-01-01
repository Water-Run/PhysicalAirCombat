# SPDX-License-Identifier: GPL-3.0-or-later
"""Flat-shaded triangles in metres, east/up/south. Translation and yaw act on the whole site."""
import math
import struct
import zlib

import numpy as np


class Mesh:
    def __init__(self):
        self.points = []
        self.colours = []

    def face(self, colour, a, b, c, d=None):
        self.points.append((a, b, c))
        self.colours.append(colour)
        if d is not None:
            self.points.append((a, c, d))
            self.colours.append(colour)

    def wall(self, lower, upper, colour):
        for i in range(len(lower)):
            self.face(colour, lower[i-1], upper[i-1], upper[i], lower[i])

    def block(self, x, z, y, w, d, h, colour, roof=None):
        def ring(height):
            return [(x+u*w/2, height, z+v*d/2) for u, v in [(-1,-1), (1,-1), (1,1), (-1,1)]]
        top = ring(y+h)
        self.wall(ring(y), top, colour)
        self.face(roof or colour, *reversed(top))

    def lathe(self, x, z, profile, colour, aspect=1, sides=24, cap=True):
        """Stack sections (height, radius[, east offset, south offset]) along an axis."""
        last = None
        for section in profile:
            y, r = section[:2]
            cx, cz = (x+section[2], z+section[3]) if len(section) == 4 else (x, z)
            row = [(cx+r*math.cos(i*math.tau/sides), y, cz+r*math.sin(i*math.tau/sides)*aspect)
                   for i in range(sides)]
            if last:
                self.wall(last, row, colour)
            last = row
        if cap:
            for i, v in enumerate(row):
                self.face(colour, (cx, y, cz), v, row[i-1])

    def write(self, path, yaw=0, lift=0):
        points = np.array(self.points, dtype=float)
        angle = math.radians(yaw)
        co, si = math.cos(angle), math.sin(angle)
        points = points @ [[co, 0, si], [0, 1, 0], [-si, 0, co]]
        points[:, :, 1] += lift
        n = np.cross(points[:, 1]-points[:, 0], points[:, 2]-points[:, 0])
        norm = np.linalg.norm(n, axis=1)
        keep = norm > 1e-5
        n = n[keep] / norm[keep, None]
        # The Godot front face winds clockwise. Normals here are outward.
        vertices = points[keep, ::-1, :].astype("<f4")
        colours = np.array([(*bytes.fromhex(c), 255) for c in self.colours], dtype=np.float32)[keep]/255
        data = (vertices.tobytes() + np.repeat(n.astype("<f4"), 3, axis=0).tobytes()
                + np.repeat(colours.astype("<f4"), 3, axis=0).tobytes())
        path.write_bytes(struct.pack("<4sI", b"PAC1", len(vertices)*3) + zlib.compress(data, 6))
        return len(vertices)
