# SPDX-License-Identifier: GPL-3.0-or-later
"""Inspect the H-6N clean frame, independent folding gear and flight decks."""
import argparse
import json
from pathlib import Path

import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

from exterior_check import Exterior, ROOT, require
from route_models import mesh
from tupolev_guard import linkage

KEY="H-6N"


def cockpit(bake,body):
    """Probe from both design eyes. Exclude clear panes, retain the frames."""
    key=KEY+".pit"
    meta=json.loads((bake/(key+".json")).read_text("utf8"))
    binary=np.memmap(bake/(key+".bin"),dtype=np.uint8,mode="r")
    scene=EmbreeScene()
    offsets=0
    parts,triangles,owners,panels=[],[],[],{}
    for i,node in enumerate(meta["nodes"]):
        if "mesh" not in node:continue
        paint=meta["materials"][node["mat"]]
        if paint["glass"]:continue
        start,n,index,k=node["mesh"]
        points=np.frombuffer(binary,"<f4",11*n,start).reshape(-1,11)[:,:3]
        transform=np.asarray(node["absolute"],np.float32).reshape(4,3)
        points=points@transform[:3]+transform[3]
        tri=np.frombuffer(binary,"<u4",k,index).reshape(-1,3)
        parts.append(points)
        triangles.append(tri+offsets)
        owners.extend([i]*len(tri))
        offsets+=n
        if paint["label"] in ("primary","rpm_pair","powerplant","alerts"):
            panels[i]=(paint["label"],points)
    geometry=TriangleMesh(scene,np.ascontiguousarray(np.concatenate(parts)),
                          np.ascontiguousarray(np.concatenate(triangles),dtype=np.int32))
    require(geometry is not None and len(panels)==8,"paired displays missing")
    owners=np.asarray(owners)
    roll=[]
    for seat in range(2):
        origin=np.array([0.,0.,0.],np.float32)
        if seat:origin[0]=-2*body["eye"][0]
        ray=np.array([[x,y,-1.] for x in np.linspace(-.086,.086,25) for y in np.linspace(-.052,.052,17)],np.float32)
        hits=scene.run(np.repeat(origin[None,:],len(ray),axis=0),ray,query="INTERSECT")
        require(hits[len(ray)//2]<0 and np.mean(hits<0)>.75,"forward view blocked")
        score={}
        for i,(label,points) in panels.items():
            centre=points.mean(axis=0)
            if abs(centre[0]-origin[0])>.45:continue
            # Centre and four inset corners of the active glass.
            targets=np.vstack((centre,centre+(points-centre)*.68))
            directions=np.ascontiguousarray(targets-origin,np.float32)
            hit=scene.run(np.repeat(origin[None,:],len(directions),axis=0),directions,query="INTERSECT")
            score[label]=int(np.count_nonzero((hit>=0)&(owners[hit]==i)))
        require(set(score)=={"primary","rpm_pair","powerplant","alerts"},"display allocation")
        require(min(score.values())>=4,"glare shield or control obstructs a display")
        roll.append(dict(clear=int((hits<0).sum()),rays=len(ray),panel_samples=score))
    return roll


def survey(model,legs,report):
    def probe(name,points,direction,allow):
        ids,_=model.cast(np.asarray(points),direction)
        blocked=[int(q) for q in ids if q<0 or not any(n in model.paths[q] for n in allow)]
        report[name]=dict(total=len(ids),unexpected=len(blocked),nodes=sorted(set(blocked)))
    for sign in (-1,1):
        for inlet in (True,False):
            r=.695 if inlet else .552
            x=sign*2.361
            y=-.041 if inlet else -.1485
            z=-6.613 if inlet else 5.536
            disk=[[x+s*np.sin(a),y+s*np.cos(a),z] for s in np.linspace(.016,r,18)
                  for a in np.arange(72)*np.pi/36]
            probe(("inlet" if inlet else "exhaust")+str(sign),disk,[0,0,1 if inlet else -1],
                  ["front fan","intake duct"] if inlet else ["jet pipe"])
    for i,leg in enumerate(legs):
        x=leg["axle"][0]
        w=abs(leg["door"]["hinge"][0]-x)-.03
        a=leg["door"]["hinge"][2]-leg["door"]["length"]*.5
        b=leg["leaves"][0]["hinge"][2]+leg["leaves"][0]["length"]*.5
        probe("doors"+str(i),[[x+dx,-4.972,z] for dx in np.linspace(-w,w,47)
              for z in np.linspace(a+.035,b-.035,113)],[0,1,0],["hinged door","forward leaf","door stop"])


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--output",type=Path)
    args=cli.parse_args()
    model=Exterior(ROOT,KEY)
    body=json.loads((ROOT/f"data/shells/{KEY}.json").read_text("utf8"))
    legs=json.loads((ROOT/f"data/gear/{KEY}.json").read_text("utf8"))["legs"]
    spec=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[KEY]
    require(spec["player"] and len(spec["engines"])==2,"type or engine count")
    require([body["eye"][q] for q in (2,0,1)]==spec["eye_m"],"eye datum")
    extent=mesh(ROOT/"local/bake",KEY)["dimensions_m"]
    probe=body["barrel"][0][0]-body["receiver"][0][0]
    require(np.allclose(extent,[34.8+probe,33.,10.36],atol=.012,rtol=0.),"envelope including probe")
    def read(suffix):
        path=ROOT/f"build/pictures/motion/{KEY}{suffix}.jsonl"
        require(path.stat().st_mtime_ns>=(ROOT/f"native/generated/{KEY}.scn").stat().st_mtime_ns,"stale movement")
        return [json.loads(s) for s in path.open(encoding="utf8")]
    controls,travel=read(""),read("-sweep")
    report=dict(extent_m=list(map(float,extent)),probe_m=round(probe,3),poses=len(controls),sweep=len(travel))
    linkage(model,legs,controls,travel,report,main_rows=2)
    survey(model,legs,report)
    report["cockpit"]=cockpit(ROOT/"local/bake",body)
    text=json.dumps(report,indent=2,allow_nan=False)
    if args.output:args.output.write_text(text+"\n",encoding="utf8",newline="\n")
    print(text)
    require(not any(x.get("unexpected",0) for x in report.values() if isinstance(x,dict)),"obstructed aperture")


if __name__=="__main__":main()
