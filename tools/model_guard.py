# SPDX-License-Identifier: GPL-3.0-or-later
"""Hard geometric regressions for the defects that slipped past the general survey.

Run after a fresh bake and movement.gd. Never substitute the parked pose
or an in-flight sample for the clean check. Ray hits include hidden gear.
"""
import argparse
import json
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh
from skin import BAKE, ROOT, gather
from shell_audit import ancestor_names, build_posed_scene, MOTION


def require(ok, message):
    if not ok:
        raise ValueError(message)


def axle_check(key, legs, nodes, samples):
    for k, leg in enumerate(legs[:3]):
        wheels = [i for i, n in enumerate(nodes) if n["part"] == 13+k and n["name"] == "wheel"]
        require(len(wheels) == 1, f"{key} axle {k}: missing or ambiguous")
        pivot, axle = np.array(leg["pivot"]), np.array(leg["axle"])
        rotation = leg["retract"]
        error = 0.
        for sample in samples:
            if sample["phase"] == "flight":
                continue
            f = np.clip((sample["legs"][k]-.105)/.796, 0., 1.)
            folded = 1-f*f*(3-2*f)
            pitch, roll = np.deg2rad([rotation["pitch_deg"], rotation["roll_deg"]])*folded
            x, y, z = axle-pivot
            x, y = x*np.cos(roll)-y*np.sin(roll), y*np.cos(roll)+x*np.sin(roll)
            y, z = y*np.cos(pitch)-z*np.sin(pitch), y*np.sin(pitch)+z*np.cos(pitch)
            got = sample["matrices"][str(wheels[0])][9:]
            error = max(error, np.linalg.norm(got-(pivot+[x,y,z])))
        require(error < .002, f"{key} axle {k}: displaced {error:.5f} m")
    nose = next(i for i, n in enumerate(nodes) if n["name"] == "wheel" and n["part"] == 13)
    clean = next(s for s in samples if s["phase"] == "clean")
    z = clean["matrices"][str(nose)][11]
    require(z < legs[0]["axle"][2]-.4, f"{key}: nose wheel retracts away from bay")


def check(key):
    model = BAKE / (key+".json")
    blob = BAKE / (key+".bin")
    path = MOTION / (key+".jsonl")
    require(path.stat().st_mtime_ns >= max(model.stat().st_mtime_ns,blob.stat().st_mtime_ns), f"{key} stale poses")
    doc = json.loads(model.read_text("utf8"))
    nodes = doc["nodes"]
    poses = [json.loads(s) for s in path.read_text("utf8").splitlines()]
    ready = [s for s in poses if s.get("phase") == "clean" and max(s["legs"]) < .01 and s["canopy"] < .01]
    require(ready and max(min(s["legs"]) for s in poses) > .99, f"{key}: incomplete physical travel")
    clean = ready[-1]
    ids = set(clean["matrices"])
    require(all(set(row["matrices"]) == ids for row in poses), f"{key}: disappearing actuator")
    for i in ids:
        require(int(i) < len(nodes) and (nodes[int(i)].get("binding") or nodes[int(i)]["name"]), f"{key} unknown actuator {i}")
    if key in ("J-7G","B737-800"):
        legs = json.loads((ROOT/"data/gear"/(key+".json")).read_text("utf8"))["legs"]
        axle_check(key, legs, nodes, poses)

    frames, xyz, _, _ = gather(doc, blob.read_bytes())
    names = [ancestor_names(nodes, i) for i in range(len(nodes))]
    def vertices(group, transparent=None):
        pieces=[]
        ids={id(n):i for i,n in enumerate(nodes)}
        for node,v,_,off in frames:
            if group not in names[ids[id(node)]]: continue
            if transparent is not None and doc["materials"][node["mat"]]["glass"] != transparent: continue
            pieces.append(xyz[off:off+len(v)])
        require(pieces, f"{key}: missing {group}")
        return np.concatenate(pieces)

    if key=="J-7G":
        wind=vertices("windscreen",True)
        bubble=vertices("bubble canopy",True)
        require(abs(wind[:,2].max()-bubble[:,2].min())<.001,"open seam at windscreen")
        require(abs(vertices("rear pressure frame")[:,2].min()-bubble[:,2].max())<.035,"open rear frame")
    if key=="MiG-29A":
        sockets=vertices("tail socket")
        for side in [-1,1]:
            tail=vertices("stabilator")
            blade=abs(tail[tail[:,0]*side>0,0]).min()
            shaft=abs(sockets[sockets[:,0]*side>0,0]).max()
            require(shaft >= blade+.015,f"tail bearing is not seated on side {side}")
        sleeve=vertices("exhaust collar")
        require(sleeve[:,2].min()<4.53<sleeve[:,2].max(),"collar does not bridge nacelle")
    if key=="B737-800":
        glass=vertices("window frames",True)
        require(np.ptp(glass[:,2])>28 and np.ptp(glass[:,0])>3.68,"missing glazing")
        require(sum(n["name"]=="crew member" for n in nodes)==2,"cockpit crew count")
        deck=vertices("passenger cabin")
        # The first overhead bin previously protruded through the roof.
        require(np.max(abs(deck[(deck[:,2]<-13.) & (deck[:,1]>1.),0])) < .97,"forward stowage outside fuselage")

    if key not in ("F-5A","J-7G","B737-800"):
        return len(poses)
    v,t,meta=build_posed_scene(doc,frames,clean["matrices"])
    select=np.array([kind!="interior" and not nodes[i]["props"].get("inside_part") for i,_,kind,_ in meta])
    scene=EmbreeScene()
    triangles=TriangleMesh(scene,v,np.ascontiguousarray(t[select]))
    require(triangles is not None,"no ray scene")
    index=np.flatnonzero(select)
    def cast(points,axis):
        o=np.ascontiguousarray(points,np.float32)
        d=np.broadcast_to(axis,o.shape).astype(np.float32).copy()
        hits=scene.run(o,d,query="INTERSECT")
        return [meta[index[h]][0] if h>=0 else -1 for h in hits]

    if key=="F-5A":
        for side in [-1,1]:
            points=[[side*(.686+x),y-.05,-2.44] for x in np.arange(-.118,.119,.004)
                    for y in np.arange(-.161,.166,.004) if (x/.12)**2+(y/.16)**2<1]
            hits=cast(points,[0,0,1])
            bad=[i for i in hits if i<0 or not ("duct" in names[i] or "front fan" in names[i])]
            require(not bad,f"intake side {side}: {len(bad)} rays cross unexpected geometry {set(bad)}")
    if key=="J-7G":
        a=np.arange(192)*(np.pi/96)
        hits=cast(np.column_stack([np.cos(a)*.337,.087+np.sin(a)*.337,np.full_like(a,6.42)]),[0,0,-1])
        require(all(i>=0 and "tailpipe socket" in names[i] for i in hits),"holes in exhaust attachment ring")
    if key=="B737-800":
        for side in [-1,1]:
            hits=cast([[side*x,-3.3,z] for x in np.arange(2.1,2.81,.013)
                       for z in np.arange(1.3,2.43,.013)],[0,1,0])
            require(not any(i>=0 and "gear swing" in names[i] for i in hits),"strut through closed wing door")
    return len(poses)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("models",nargs="*",default=["F-20","MiG-29A","F-5A","J-7G","B737-800"])
    failures=[]
    for key in cli.parse_args().models:
        try:
            print(key,check(key),"samples checked")
        except (ValueError,KeyError,OSError) as err:
            print("FAIL",key,err)
            failures.append(key)
    raise SystemExit(int(bool(failures)))
