# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the Tu-154M against the stand, suspension and folded wheel paths."""
import argparse
import json
from pathlib import Path
import numpy as np
from exterior_check import Exterior, ROOT, require
from model_guard import axle_check
from route_models import mesh

KEY="Tu-154"


def linkage(model,legs,states,travel,report):
    axle_check(KEY,legs,model.nodes,states)
    axle_check(KEY,legs,model.nodes,travel)
    require(len(travel)>=1700 and min(max(row["legs"]) for row in travel)<.001 and
            max(min(row["legs"]) for row in travel)>.999 and
            all(b["tick"]==a["tick"]+1 for a,b in zip(travel,travel[1:])),"incomplete cycle")
    require(max(travel[0]["legs"]+travel[-1]["legs"])<.001,"gear failed to return")
    report["axles"]=[]
    for i,leg in enumerate(legs):
        wheels=[k for k,node in enumerate(model.nodes) if node["part"]==13+i and node["name"]=="wheel"]
        wheels.sort(key=lambda k:model.nodes[k]["local"][11])
        require(len(wheels)==(3 if i else 1),"axles per leg")
        for k in wheels:
            count=sum(n["name"]=="hub" and n["parent"]==k for n in model.nodes)
            require(count==2,"each axle needs two independent tyre hubs")
        path=np.array([[row["matrices"][str(k)][9:] for k in wheels] for row in travel])
        up=path[0]
        down=path[np.argmax([row["legs"][i] for row in travel])]
        peak_speed=float(np.linalg.norm(np.diff(path,axis=0),axis=2).max())
        require(peak_speed<.049 and np.allclose(path[0],path[-1],atol=.0001),"wheel teleport")
        if i:
            require(np.allclose(np.diff(up[:,2]),-leg["wheel"]["axle_spacing"],atol=.001) and
                    np.allclose(np.diff(down[:,2]),leg["wheel"]["axle_spacing"],atol=.001),"wrong axle ordering")
            require(np.ptp(up[:,1])<.001 and np.ptp(down[:,1])<.001,"tilted at rest")
            require(np.ptp(path[:,:,1],axis=1).max()>2.10,"bogie did not turn through the vertical")
            require(np.max(np.abs(path[:,0]+path[:,2]-2.*path[:,1]))<.0001,"broken carrier")
            require(np.ptp(path[:,:,0])<.002,"wheel pod lateral alignment")
        else:require(up[0,2]>down[0,2]+2.,"nose must fold aft")
        report["axles"].append({"up_m":np.round(up,4).tolist(),"down_m":np.round(down,4).tolist(),
                                "peak_step_m":round(peak_speed,6)})
    parked=[s for s in states if s["phase"]=="parked"]
    strokes=np.array([s["compression"] for s in parked])
    require(strokes.shape==(3,3) and np.all(np.diff(strokes,axis=0)>.01),"suspension loading")
    flight=[x["nz"] for x in states if x["phase"]=="flight"]
    require(len(flight)>=64 and min(flight)<.5 and max(flight)>1.45,"load reversal")
    report["nz"]=[min(flight),max(flight)]
    report["parked_m"]=np.round(strokes[:,1],6).tolist()


def survey(model,legs,report):
    def probe(name,origins,direction,allowed):
        ids,_=model.cast(np.asarray(origins),direction)
        invalid=[int(i) for i in ids if i<0 or not any(s in model.paths[i] for s in allowed)]
        report[name]={"rays":len(ids),"unexpected":len(invalid),"nodes":sorted(set(invalid))}
    disk=[(r*np.sin(a),r*np.cos(a)) for r in np.linspace(.015,.371,16) for a in np.arange(64)*np.pi/32.]
    for sign in [-1,1]:
        probe("intake"+str(sign),[[sign*3.251+x,.014+y,9.913] for x,y in disk],
              [0,0,1],["intake duct","front fan"])
        probe("exhaust"+str(sign),[[sign*3.251+x,.014+y,17.121] for x,y in disk],[0,0,-1],["jet pipe"])
        z=np.linspace(-15.397,9.836,7801)
        ids,_=model.cast(np.column_stack([np.full_like(z,sign*2.26),np.full_like(z,.31),z]),[-sign,0,0])
        glazing=model.lookup(lambda i,n,path:"glazing" in path)[ids]
        spans=np.flatnonzero(np.diff(np.r_[0,glazing.astype(int),0])).reshape(-1,2)
        count=int(sum((b-a)*(z[1]-z[0])>.115 for a,b in spans))
        report["windows"+str(sign)]=count
        require(count==40,"cabin glazing")
    probe("centre_intake",[[x,2.61+y,8.106] for x,y in disk],[0,0,1],["intake duct"])
    probe("centre_exit",[[x,.013+y,20.486] for x,y in disk],[0,0,-1],["jet pipe"])
    for i,leg in enumerate(legs):
        x=leg["axle"][0]
        width=abs(leg["door"]["hinge"][0]-x)-.033
        start=leg["door"]["hinge"][2]-.5*leg["door"]["length"]
        end=leg["leaves"][0]["hinge"][2]+.5*leg["leaves"][0]["length"]
        probe("doors"+str(i),[[x+dx,-5.,z] for dx in np.linspace(-width,width,47)
             for z in np.linspace(start+.035,end-.035,113)],[0,1,0],["hinged door","forward leaf","door stop"])


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--output",type=Path)
    opts=cli.parse_args()
    model=Exterior(ROOT,KEY)
    baseline=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[KEY]
    require(not baseline["player"] and [u["id"] for u in baseline["engines"]]==["D30KU154-II"]*3,
            "incorrect variant or engines")
    dims=mesh(ROOT/"local/bake",KEY)["dimensions_m"]
    require(np.allclose(dims,[47.9,37.55,11.4],atol=.012,rtol=0),"body extents")
    legs=json.loads((ROOT/f"data/gear/{KEY}.json").read_text("utf8"))["legs"]
    def read(suffix):
        file=ROOT/f"build/pictures/motion/{KEY}{suffix}.jsonl"
        require(file.stat().st_mtime_ns>=(ROOT/f"native/generated/{KEY}.scn").stat().st_mtime_ns,"stale motion")
        return [json.loads(line) for line in file.open(encoding="utf8")]
    states=read("")
    travel=read("-sweep")
    report={"extent_m":list(map(float,dims)),"poses":len(states),"sweep":len(travel)}
    linkage(model,legs,states,travel,report)
    survey(model,legs,report)
    result=json.dumps(report,indent=2)
    if opts.output:opts.output.write_text(result+"\n",encoding="utf8",newline="\n")
    print(result)
    require(not any(v.get("unexpected",0) for v in report.values() if isinstance(v,dict)),"blocked apertures")


if __name__=="__main__":main()
