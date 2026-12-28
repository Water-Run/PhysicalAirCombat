# SPDX-License-Identifier: GPL-3.0-or-later
"""J-8I rig checks. Read the actual Godot motion and clean positions."""
from __future__ import annotations
import json
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh
from model_guard import axle_check, gear_clearance, require
from shell_audit import build_posed_scene, ancestor_names, MOTION
from skin import BAKE, ROOT, gather

MODEL = "J-8I"

def read_tests(suffix, newest):
    file = MOTION / f"{MODEL}{suffix}.jsonl"
    require(file.stat().st_mtime_ns >= newest, f"stale {file.name}")
    return [json.loads(line) for line in file.read_text("utf8").splitlines()]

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
    require(abs(dimensions[0]-9.344)<.09 and abs(dimensions[2]-21.52)<.09,"incorrect span or length")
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
    gear_clearance(doc,frames,sweep)
    print("Wheel, oleo and fork separation verified over",len(sweep),"samples.",flush=True)

if __name__=="__main__":
    check()
