# SPDX-License-Identifier: GPL-3.0-or-later
"""J-8I rig checks. Read the actual Godot motion and clean positions."""
from __future__ import annotations
import json
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh
from model_guard import axle_check, gear_clearance, require
from crossing import scan, validate_samples
from check_external_stores import Surface, combine, meshes, overlaps
from shell_audit import build_posed_scene, ancestor_names, MOTION
from skin import BAKE, ROOT, gather

MODEL = "J-8I"

def read_tests(suffix, newest):
    file = MOTION / f"{MODEL}{suffix}.jsonl"
    require(file.stat().st_mtime_ns >= newest, f"stale {file.name}")
    return [json.loads(line) for line in file.read_text("utf8").splitlines()]

def check_clearances(nodes, sweep):
    """Keep relative motion within each gear assembly in the regression.

    Group vertices by their nearest rigid ancestor. The liner, inner leaf,
    outer door and fork all share a part ID but have different transforms.
    Test both edge directions. Bearing and hub mates are not free surfaces.
    """
    members = {"hinged door", "inner leaf", "gear swing", "oleo", "wheel", "upright fork",
               "bay lining", "flap", "aileron", "tip", "left root", "right root"}
    groups = {}
    for node_id, node, vertices, faces, world in meshes(MODEL):
        owner = node_id
        while owner >= 0 and nodes[owner]["name"] not in members:
            owner = nodes[owner]["parent"]
        if owner < 0:
            continue
        tag = (node["part"], nodes[owner]["name"])
        groups.setdefault(tag, (owner, []))[1].append((vertices, faces, world))
    tracks = {}
    solids = {}
    for tag, (i, sections) in groups.items():
        world, faces = combine(sections)
        base = np.asarray(nodes[i]["absolute"], np.float64).reshape(4, 3)
        local = np.ascontiguousarray((world - base[3]) @ np.linalg.inv(base[:3]), np.float32)
        solids[tag] = Surface((local, faces))
        key = str(i)
        if key in sweep[0]["matrices"]:
            tracks[tag] = np.asarray([frame["matrices"][key] for frame in sweep], np.float64).reshape(-1, 4, 3)
        else:
            require(tag[1] in {"bay lining", "left root", "right root"}, f"missing motion {tag}")
            tracks[tag] = np.broadcast_to(base, (len(sweep), 4, 3))

    def compare(a, b):
        for source, target in ((a, b), (b, a)):
            moving, fixed = tracks[source].copy(), tracks[target]
            moving[:, 3] -= fixed[:, 3]
            relative = moving @ np.linalg.inv(fixed[:, :3])
            solid = solids[source]
            count, frame = overlaps(solid.pts, solid.faces, relative, solids[target])
            require(not count, f"{source} crossed {target} in frame {frame}, {count} edges")

    for leg in (13, 14, 15):
        moving = ["hinged door", "wheel", "oleo", "gear swing"]
        if leg != 13:
            moving.extend(["inner leaf", "upright fork"])
            compare((leg, "inner leaf"), (leg, "hinged door"))
            door = tracks[(leg, "hinged door")]
            leaf = tracks[(leg, "inner leaf")]
            # Both begin at zero rotation. Free the outer lip first.
            require(np.any((abs(door[:, 0, 1]) > .02) & (abs(leaf[:, 0, 1]) < .0001)),
                    "missing release offset on main door")
        for member in moving:
            compare((leg, member), (leg, "bay lining"))
    plan = json.loads((ROOT / "data/planforms.json").read_text("utf8"))[MODEL]
    for part, side in ((3, -1), (4, 1)):
        tag = (part, "flap")
        points = solids[tag].pts @ tracks[tag][0, :3] + tracks[tag][0, 3]
        require(abs(np.min(side * points[:, 0]) - plan["flap_start_m"]) < .002, "flap intrudes into fuselage")
        compare((part+2, "tip"), (part+2, "aileron"))
    print("Verified door sequencing, bay walls, flap roots and tip caps.", flush=True)


def check():
    info, binary = (BAKE / (MODEL + ext) for ext in [".json", ".bin"])
    newest = max(info.stat().st_mtime_ns, binary.stat().st_mtime_ns)
    doc = json.loads(info.read_text("utf8"))
    nodes = doc["nodes"]
    regular, sweep = (read_tests(suffix, newest) for suffix in ["", "-sweep"])
    require(len(regular) > 100 and len(sweep) > 1000, "incomplete motion sequence")
    require(sweep[0]["gear"] < .001 and max(f["gear"] for f in sweep) > .999 and sweep[-1]["gear"] < .001,
            "gear did not return to the uplock")
    legs = json.loads((ROOT / "data/gear/J-8I.json").read_text("utf8"))["legs"]
    axle_check(MODEL, legs, nodes, regular + sweep)
    print("Axle and wheel basis checked in",len(regular)+len(sweep),"states",flush=True)
    clean = [s for s in regular if s["phase"] == "clean" and max(s["legs"]) < .001 and s["canopy"] < .001][-1]
    frames, xyz, _, _ = gather(doc, binary.read_bytes())
    v,t,meta=build_posed_scene(doc,frames,clean["matrices"])
    scene=EmbreeScene()
    geometry=TriangleMesh(scene,v,t)
    def hit(origins,direction):
        points=np.asarray(origins,dtype=np.float32)
        directions=np.tile(np.array(direction,np.float32),(len(points),1))
        indices=scene.run(points,directions,query="INTERSECT")
        return [ancestor_names(nodes,meta[j][0]) if j>=0 else [] for j in indices]

    dimensions=np.ptp(xyz,axis=0)
    print("Model envelope (m)",dimensions,flush=True)
    require(abs(dimensions[0]-9.344)<.03 and abs(dimensions[2]-21.52)<.03,"incorrect span or length")
    a=np.arange(96)*np.pi/48
    probes=[[r*np.cos(t),r*np.sin(t),-10.15] for r in np.linspace(.015,.53,16) for t in a]
    inlet=hit(probes,[0,0,1])
    require(all("intake duct" in path for path in inlet),"obstruction or hole in inlet")
    for side in [-1,1]:
        probes=[[side*.54+r*np.cos(t),.017+r*np.sin(t),8.5] for r in np.linspace(.018,.318,16) for t in a]
        exhaust=hit(probes,[0,0,-1])
        require(all("jet pipe" in path for path in exhaust),f"obstruction in exhaust {side}")
        probes=[[side*1.7,-.91,z] for z in [3.86,4.5,5.7,6.37]]
        require(all("ventral fin" in path for path in hit(probes,[-side,0,0])),f"missing ventral fin {side}")
    require("ventral fin" not in hit([[0,-1.85,4.93]],[0,1,0])[0],"incorrect centreline ventral fin")
    print("Verified inlet, twin exhausts and two offset keels",flush=True)
    # Both directions and all actuators are retained. Hidden wheels count.
    free = {"canopy hinge", "flap", "aileron", "front fan"}
    movers = validate_samples(nodes, regular)
    require(max(row["canopy"] for row in regular) > .95, "insufficient canopy travel")
    require({nodes[i]["name"] for i in movers} >= free, "missing actuator")
    collisions = scan(nodes, frames, xyz, regular, movers, only=free)
    require(not collisions, f"canopy, wing or fan crossing {collisions[:1]}")
    print("Verified canopy, fore and aft seals, wing roots and compressor clearances.", flush=True)
    check_clearances(nodes,sweep)
    gear_clearance(doc,frames,sweep)
    print("Wheel, oleo and fork separation verified over",len(sweep),"samples.",flush=True)

if __name__=="__main__":
    check()
