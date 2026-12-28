# SPDX-License-Identifier: GPL-3.0-or-later
"""HS.121 1E registration, same-scale dimensions, tyre paths and apertures."""
import argparse
import json
from pathlib import Path
import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from model_guard import axle_check, require
from route_models import mesh
from shell_audit import ancestor_names, build_posed_scene
from skin import ROOT, BAKE, gather

KEY="Trident-1E"
MOTION=ROOT/"build/pictures/motion"


def trace():
    path=BAKE/f"{KEY}.json"
    raw=BAKE/f"{KEY}.bin"
    generated=ROOT/f"native/generated/{KEY}.scn"
    require(generated.stat().st_mtime_ns>=max(path.stat().st_mtime_ns,raw.stat().st_mtime_ns),"stale asset")
    spec=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[KEY]
    require(not spec["player"] and spec["engine_count"]==3,"unexpected crew or propulsion")
    require(all(u["id"]=="Spey511-5" for u in spec["engines"]),"wrong Spey")
    dims=mesh(BAKE,KEY)["dimensions_m"]
    require(np.allclose(dims,[34.97,28.96,8.23],atol=.012,rtol=0),"check neutral extents")
    document=json.loads(path.read_text("utf8"))
    nodes=document["nodes"]
    legs=json.loads((ROOT/f"data/gear/{KEY}.json").read_text("utf8"))["legs"]
    reports={"extent_m":list(map(float,dims))}
    def poses(suffix):
        file=MOTION/(KEY+suffix+".jsonl")
        require(file.stat().st_mtime_ns>=generated.stat().st_mtime_ns,"stale "+file.name)
        states=[json.loads(line) for line in file.open(encoding="utf8")]
        # gear_sweep numbers the initial rest frame zero. The regular
        # motion recorder increments the frame counter before writing.
        require(all(row["frame"]==index for index,row in enumerate(states,0 if suffix else 1)),"lost pose")
        axle_check(KEY,legs,nodes,states)
        return states
    sweep,states=poses("-sweep"),poses("")
    require(len(sweep)>1600 and max(sweep[0]["legs"]+sweep[-1]["legs"])<.0005 and
            max(min(p["legs"]) for p in sweep)>.9995 and
            all(b["tick"]==a["tick"]+1 for a,b in zip(sweep,sweep[1:])),"incomplete gear sweep")
    reports["travel_samples"]=len(sweep)
    reports["poses"]=len(states)
    bare=next(s for s in states if s["phase"]=="clean" and max(s["legs"])<.001)
    reports["axles"]=[]
    for leg in range(3):
        axle=next(i for i,n in enumerate(nodes) if n["part"]==leg+13 and n["name"]=="wheel")
        row=np.array([p["matrices"][str(axle)] for p in sweep])
        start=row[0,9:]
        down=row[int(np.argmax([p["legs"][leg] for p in sweep])),9:]
        count=len([n for n in nodes if n["parent"]==axle and n["name"]=="hub"])
        require(count==(4 if leg else 2),"transverse wheel count")
        if leg==0:
            require(start[0]>.66 and np.isclose(down[0],-.6096,atol=.002)
                    and np.ptp(row[:,11])<.003,"nose wheel must fold across the fuselage")
        else:
            require(.46<abs(start[0])<.69 and abs(row[0,2])>.999 and
                    abs(abs(down[0])-2.915)<.002,"four wheels must swivel into longitudinal order")
        reports["axles"].append({"tyres":count,"stowed_m":np.round(start,5).tolist(),
                                 "down_m":np.round(down,5).tolist()})
    flights=[s for s in states if s["phase"]=="flight"]
    g=np.array([p["nz"] for p in flights])
    require(len(g)>=64 and min(g)<.4 and max(g)>1.48,"unloaded flight check")
    reports["nz"]=[float(g.min()),float(g.max())]
    frames,*_=gather(document,raw.read_bytes())
    v,t,meta=build_posed_scene(document,frames,bare["matrices"],include_glass=True)
    owners=np.array([n for n,_,_,_ in meta])
    scene=EmbreeScene()
    model=TriangleMesh(scene,np.ascontiguousarray(v,np.float32),np.ascontiguousarray(t,np.int32))
    require(model is not None,"missing aircraft")
    return scene,owners,[ancestor_names(nodes,i) for i in range(len(nodes))],reports


def verify(scene,owners,names,report):
    def cast(origins,axis):
        p=np.ascontiguousarray(origins,np.float32)
        d=np.ascontiguousarray(np.broadcast_to(axis,p.shape),np.float32)
        result=scene.run(p,d,query="INTERSECT")
        return np.where(result>=0,owners[result],-1)
    def test(tag,origins,axis,expected):
        ids=cast(origins,axis)
        bad=[int(i) for i in ids if i<0 or not any(t in names[i] for t in expected)]
        report[tag]={"rays":len(ids),"unexpected":len(bad),"nodes":sorted(set(bad))}
    disk=[(r*np.sin(a),r*np.cos(a)) for r in np.linspace(.01,.256,14) for a in np.arange(64)*np.pi/32.]
    for side in [-1,1]:
        test("pod_inlet_"+str(side),[[2.677*side+x,-.496+y,5.907] for x,y in disk],
             [0,0,1],["front fan","intake duct"])
        test("pod_exhaust_"+str(side),[[2.677*side+x,-.496+y,15.918] for x,y in disk],
             [0,0,-1],["jet pipe"])
        z=np.linspace(-11.267,5.181,4001)
        ids=cast(np.column_stack((np.full_like(z,side*3.62),np.full_like(z,.281),z)),[-side,0,0])
        panes=np.asarray([i>=0 and "glazing" in names[i] for i in ids],bool)
        spans=np.flatnonzero(np.diff(np.r_[0,panes.astype(int),0])).reshape(-1,2)
        wide=[(a,b) for a,b in spans if (b-a)*(z[1]-z[0])>.151]
        report["windows_"+str(side)]=len(wide)
        require(len(wide)==24,"cabin window count")
    test("centre_inlet",[[x,2.109+y,4.977] for x,y in disk],[0,0,1],["intake duct"])
    test("centre_exhaust",[[x,.254+y,15.682] for x,y in disk],[0,0,-1],["jet pipe"])
    for side in [-1,1]:
        test("bay"+str(side),[[side*x,-4.211,z] for x in np.linspace(.083,3.131,87)
             for z in np.linspace(.819,2.4,29)],[0,1,0],["hinged door","inner leaf","recessed door stop"])
        # The full side silhouette is obscured by the outer wing. Probe
        # from inboard of that wing to detect an overcut upper jamb.
        pos=np.asarray([[side*2.18,y,z] for z in np.linspace(.723,2.473,61)
                        for y in np.linspace(-.486,-.374,11)],np.float32)
        direction=np.tile(np.asarray([-side,0.,0.],np.float32),(len(pos),1))
        dist=scene.run(pos,direction,query="DISTANCE")
        require(np.isfinite(dist).all() and float(dist.max())<.5,"hole above wheel bay")
        report["shoulder"+str(side)]={"rays":len(pos),"min_abs_x_m":round(2.18-float(dist.max()),4)}
    test("nose_bay",[[x,-4.211,z] for x in np.linspace(-1.121,1.222,87)
         for z in np.linspace(-12.174,-11.424,21)],[0,1,0],["hinged door","forward leaf","recessed door stop"])


def main():
    arg=argparse.ArgumentParser(description=__doc__)
    arg.add_argument("--output",type=Path)
    options=arg.parse_args()
    scene,ids,names,report=trace()
    verify(scene,ids,names,report)
    result=json.dumps(report,indent=2)
    if options.output:options.output.write_text(result+"\n",encoding="utf8",newline="\n")
    print(result)
    require(not any(v.get("unexpected",0) for v in report.values() if isinstance(v,dict)),
            "unexpected ray through wheel bay, cowl or cabin")


if __name__=="__main__":main()
