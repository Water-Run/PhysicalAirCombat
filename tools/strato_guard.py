# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare the B-52H's 12 glazing apertures and deck positions in both scenes."""
import json
from collections import defaultdict
import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

from model_guard import require
from shell_audit import ancestor_names
from skin import BAKE, ROOT, gather

KEY="B-52H"


def glass(model,shift):
    meta=json.loads((BAKE/f"{model}.json").read_text("utf8"))
    frames,points,_,_=gather(meta,(BAKE/f"{model}.bin").read_bytes())
    names={id(n):ancestor_names(meta["nodes"],i) for i,n in enumerate(meta["nodes"])}
    panes=[]
    solid=[]
    inside=[]
    for n,verts,tri,start in frames:
        labels=names[id(n)]
        mat=meta["materials"][n["mat"]]
        if n["props"].get("inside_part"):continue
        if "glazing" in labels and mat["glass"]:
            vertex=points[start:start+len(verts)]
            links=defaultdict(set)
            for triangle in tri:
                for k in triangle:links[k].update(triangle)
            while links:
                todo=[next(iter(links))]
                kept=set()
                while todo:
                    i=todo.pop()
                    if i in kept:continue
                    kept.add(i)
                    todo.extend(links.pop(i))
                panes.append(vertex[sorted(kept)]+shift)
        elif not mat["glass"] and not any(t in labels for t in ("windshield wiper","flight deck")):
            solid.append(tri+start)
        if "flight deck" in labels:inside.append(points[start:start+len(verts)])
    require(len(panes)==12,f"{model} has {len(panes)} glass panels")
    require(sum(n["name"]=="windshield wiper" for n in meta["nodes"])==2,"wiper count")
    points=points+shift
    world=EmbreeScene()
    model_mesh=TriangleMesh(world,np.ascontiguousarray(points,np.float32),
                            np.ascontiguousarray(np.concatenate(solid),np.int32))
    require(model_mesh is not None,"empty shell")
    return sorted(panes,key=lambda v:v.mean(axis=0)[0]),world,model_mesh,inside


def main():
    shell=json.loads((ROOT/"data/shells"/(KEY+".json")).read_text("utf8"))
    eye=np.asarray(shell["eye"])
    cabin,environment,handle,_=glass(KEY+".pit",eye)
    exterior,body,carrier,items=glass(KEY,np.zeros(3))
    errors=[]
    flat=[]
    target=[]
    for pane,window in zip(cabin,exterior):
        gap=np.linalg.norm(pane[:,None]-window[None,:],axis=2)
        errors.append(max(np.max(gap.min(axis=0)),np.max(gap.min(axis=1))))
        centre=pane.mean(axis=0)
        _,_,axes=np.linalg.svd(pane-centre,full_matrices=False)
        flat.append(np.abs((pane-centre)@axes[2]).max())
        side=-1 if centre[0]<0 else 1
        origin=eye*[side*-1,1.,1.]
        # Every test point is an interior convex combination, including
        # points at 85% of the distance from a pane centre to each edge.
        for a,b in zip(pane,np.roll(pane,1,axis=0)):
            for u in np.arange(1,11)/11.:
                for v in (.1,.42,.68,.85):
                    q=centre*(1-v)+(a*u+b*(1-u))*v
                    target.append((origin,q))
    print("12 planar lights: worst residual / registration mm",max(flat)*1000,max(errors)*1000)
    require(max(flat)<.00001 and max(errors)<.00001,"different inner and outer glazing")
    origins,rays=[np.ascontiguousarray(v,np.float32) for v in zip(*target)]
    rays-=origins
    distance=np.linalg.norm(rays,axis=1)
    rays/=distance[:,None]
    for label,scene in (("outside",body),("deck",environment)):
        lengths=scene.run(origins,rays,query="DISTANCE")
        visible=lengths>distance-.001
        print(label,"clear",np.sum(visible),"/",len(visible))
        require(visible.all(),label+" blocked pane")
    sections=np.asarray([s if len(s)==6 else [*s,0,1] for s in shell["barrel"]])
    points=np.concatenate(items)
    x,y,z=points.T
    width,lo,hi,power=[np.interp(z,sections[:,0],sections[:,i]) for i in (1,2,3,5)]
    allowed=width*np.maximum(0.,1.-np.abs((2*y-lo-hi)/(hi-lo))**(2/power))**(power*.5)
    overlap=np.abs(x)-allowed
    print("crew deck",len(points),"vertices, minimum side clearance mm",-np.max(overlap)*1000,
          "at",points[np.argmax(overlap)])
    require(np.max(overlap)<-.003,"equipment through the pressure hull")


if __name__=="__main__":
    main()
