# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure the baked J-7G hanger pads against the stationary wing mesh."""
import json

import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

from model_guard import require
from shell_audit import ancestor_names
from skin import BAKE, ROOT, gather


def find_surface(points, faces, x, z, y, direction):
    scene = EmbreeScene()
    target = TriangleMesh(scene, np.ascontiguousarray(points, np.float32),
                         np.ascontiguousarray(np.concatenate(faces), np.int32))
    require(target is not None, "empty fitting")
    origins = np.array([x, np.full_like(x, y), z], np.float32).T.copy()
    rays = np.zeros_like(origins)
    rays[:, 1] = direction
    distance = scene.run(origins, rays, query="DISTANCE")
    require(np.isfinite(distance).all() and max(distance)<.65, "fitting misses its support")
    return y + direction * distance


def main():
    doc = json.loads((BAKE/"J-7G.json").read_text("utf8"))
    frame, points, _, _ = gather(doc, (BAKE/"J-7G.bin").read_bytes())
    nodes = doc["nodes"]
    active = {id(node): ancestor_names(nodes,i) for i,node in enumerate(nodes)}
    profile = json.loads((ROOT/"data/fleet.json").read_text("utf8"))["J-7G"]
    ribs = np.asarray(profile["plan"]["ribs"])
    for slot, (x,y,z) in enumerate(profile["stations"][:4]):
        panel = 3 + slot%2 + (2 if abs(x)>ribs[profile["plan"]["division"],0] else 0)
        wing, bracket = [], []
        for node, _, faces, offset in frame:
            labels = active[id(node)]
            if node["part"]==panel and not node["props"].get("inside_part") and not node["props"].get("joint"):
                wing.append(faces+offset)
            if node["part"]==24+slot and not {"tank adapter","store"}.intersection(labels):
                bracket.append(faces+offset)
        # Two transverse tracks across the front, centre and rear of the pad.
        dx,dz = np.meshgrid([-.017,.017],np.linspace(-.363,.011 if slot>=2 else .263,11))
        xx,zz = x+dx.ravel(),z+dz.ravel()
        skin = find_surface(points,wing,xx,zz,y+.126,1.)
        cap = find_surface(points,bracket,xx,zz,y+.45,-1.)
        gap = skin-cap
        require(np.min(gap)>-.010 and np.max(gap)<.002, f"hanger {slot} outside the skin {gap}")
        lead,aft = [np.interp(abs(xx),ribs[:,0],ribs[:,j]) for j in (1,2)]
        require((zz < lead+(aft-lead)*profile["plan"]["hinge"]).all(), "pad reached the flap")
        print(f"{slot}: {len(gap)} rays, skin minus pad {1000*gap.min():.3f} .. {1000*gap.max():.3f} mm")


if __name__=="__main__":
    main()
