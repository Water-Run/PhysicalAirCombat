# SPDX-License-Identifier: GPL-3.0-or-later
"""Review moving-mesh crossings of fixed skin after tests/movement.gd.

Reads the rest frame used by skin.py and actual actuator matrices from
the native stand. Metal-on-metal bearing contacts are reported too. This
is a broad diagnostic, not a certificate of clearance for shader vertices.
"""
import argparse
from pathlib import Path
import json
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh
from skin import gather, BAKE, ROOT

MOTION=ROOT/"build/pictures/motion"

def sweep(key):
    doc=json.loads((BAKE/(key+".json")).read_text("utf8"))
    frames,xyz,_,_=gather(doc,(BAKE/(key+".bin")).read_bytes())
    samples=[json.loads(line) for line in (MOTION/(key+".jsonl")).read_text("utf8").splitlines()]
    nodes=doc["nodes"]
    movers=set(map(int,samples[0]["matrices"]))
    static=[]
    static_ids=[]
    moving={}
    ids={id(obj):i for i,obj in enumerate(nodes)}
    for node,_,index,offset in frames:
        if node["props"].get("inside_part"):continue
        which=ids[id(node)]
        while which>=0 and which not in movers:which=nodes[which]["parent"]
        if which<0:
            static.append(index+offset)
            static_ids.extend([ids[id(node)]]*len(index))
        else:
            moving.setdefault(which,[]).append(index+offset)
    scene=EmbreeScene()
    fixed=np.ascontiguousarray(np.concatenate(static),dtype=np.int32)
    shell=TriangleMesh(scene,xyz,fixed)
    assert shell is not None
    report=[]
    for which,chunks in moving.items():
        node=nodes[which]
        triangles=np.concatenate(chunks)
        edges=np.concatenate([triangles[:,[0,1]],triangles[:,[1,2]],triangles[:,[2,0]]])
        edges=np.unique(np.sort(edges,axis=1),axis=0)
        base=np.asarray(node['absolute']).reshape(4,3)
        lines=(xyz[edges]-base[3])@np.linalg.inv(base[:3])
        lines=lines[np.linalg.norm(lines[:,0]-lines[:,1],axis=1)>.005]
        if not len(lines):continue
        delta=lines[:,1]-lines[:,0]
        seen=set()
        worst=0
        contacts={}
        bounds={}
        first=None
        best=0
        for sample in samples:
            pose=sample['matrices'][str(which)]
            fingerprint=tuple(round(v,4) for v in pose)
            if fingerprint in seen:continue
            seen.add(fingerprint)
            mat=np.asarray(pose).reshape(4,3)
            origins=np.ascontiguousarray(lines[:,0]@mat[:3]+mat[3],np.float32)
            rays=np.ascontiguousarray(delta@mat[:3],np.float32)
            lengths=np.linalg.norm(rays,axis=1)
            rays/=lengths[:,None]
            dist=scene.run(origins,rays,query="DISTANCE")
            hit=(dist>.0015)&(dist<lengths-.0015)
            count=int(hit.sum())
            if not best and count:first=sample['frame']
            if count>best:
                best=count;worst=sample['frame']
                hits=scene.run(origins[hit],rays[hit],query="INTERSECT")
                impact=origins[hit]+rays[hit]*dist[hit,None]
                contacts={}
                for obj in np.unique(hits):
                    node_id=static_ids[obj]
                    label=f"{node_id}/{nodes[node_id]['part']}"
                    contacts[label]=contacts.get(label,0)+int(np.sum(hits==obj))
                    points=impact[hits==obj]
                    if label not in bounds:bounds[label]=[points.min(0),points.max(0)]
                    else:
                        bounds[label][0]=np.minimum(bounds[label][0],points.min(0))
                        bounds[label][1]=np.maximum(bounds[label][1],points.max(0))
        row=dict(joint=node['name'],part=node['part'],node=which,first=first,worst=worst,intersections=best,edges=len(lines),distinct=len(seen),contacts=contacts,points={k:np.round(v,3).astype(float).tolist() for k,v in bounds.items()})
        report.append(row)
    dest=MOTION/(key+"-crossings.json")
    dest.write_text(json.dumps(report,indent=2),encoding="utf8")
    print(key,len(samples),"poses",len(report),"moving groups",sum(bool(r['intersections']) for r in report),"review")
    print(" ".join(f"{r['joint']}/{r['part']}={r['intersections']}@{r['worst']}" for r in report if r["intersections"]))

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("aircraft",nargs="*",default=["MiG-29A","F-20","F-5A","J-7G","F-15C","J-12","B737-800"])
    for key in parser.parse_args().aircraft:sweep(key)
