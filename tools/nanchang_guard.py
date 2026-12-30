# SPDX-License-Identifier: GPL-3.0-or-later
"""Check both visible J-12 carrier alternatives against the model surfaces."""
import json
import numpy as np

from check_external_stores import BAKE, Surface, combine, meshes, payload
from model_guard import require
from shell_audit import ancestor_names
from skin import ROOT


def ordinate(target,x,y,z,sign):
    a=np.column_stack((x,np.full_like(x,y),z)).astype(np.float32)
    d=np.zeros_like(a)
    d[:,1]=sign
    dist=target.scene.run(a,d,query="DISTANCE")
    require((dist<1.).all(),"ray missed a pad at "+str(a[np.argmax(dist)]))
    return y+sign*dist


def main():
    key="J-12"
    nodes=json.loads((BAKE/(key+".json")).read_text("utf8"))["nodes"]
    spec=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key]
    geometry=list(meshes(key))
    for i,(x,y,z) in enumerate(spec["stations"][:2]):
        wing=Surface(combine((v,t,m) for k,n,v,t,m in geometry if n["part"]==i+3
                 and not n["props"].get("inside_part") and not n["props"].get("joint")))
        for label,code in (("dry adapter",12),("tank adapter",23)):
            block=Surface(combine((v,t,m) for k,n,v,t,m in geometry if n["part"]==i+24
                    and label in ancestor_names(nodes,k)))
            model=payload(code)
            xx,zz=np.meshgrid([-.009,0.,.009],np.linspace(-.268,.019,21))
            dx=xx.ravel()
            dz=zz.ravel()
            contact=ordinate(wing,x+dx,y+.27,z+dz,1.)
            ceiling=ordinate(block,x+dx,y+.72,z+dz,-1.)
            low=ordinate(block,x+dx,y-.15,z+dz,1.)
            high=y+ordinate(model,dx,.42,dz,-1.)
            overhead=1000*(contact-ceiling)
            below=1000*(low-high)
            require(np.min(overhead)>-6. and np.max(overhead)<0.,"panel separation")
            require(np.max(below)<.5,"floating display attachment")
            print(i,label,"skin gap",np.round([overhead.min(),overhead.max()],3),
                  "lower gap",np.round([below.min(),below.max()],3),"mm")


if __name__=="__main__":
    main()
