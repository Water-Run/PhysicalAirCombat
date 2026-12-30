# SPDX-License-Identifier: GPL-3.0-or-later
"""Scan the two complete stabilators against the aft body and fin fairings.

Use freshly baked geometry and the native poses from movement.gd.
The shaft must occupy the centre of its bearing. Only that named, coaxial
piece is allowed into the body, never the root rib, blade or tip.
"""
import argparse
import json
import numpy as np

from check_external_stores import Surface, combine, meshes
from crossing import MOTION, sample_rows, validate_samples
from model_guard import require
from shell_audit import ancestor_names
from skin import BAKE, ROOT


def scan(key):
    nodes=json.loads((BAKE/(key+".json")).read_text("utf8"))["nodes"]
    profile=json.loads((ROOT/"data/shells"/(key+".json")).read_text("utf8"))
    raw=list(meshes(key))
    with (MOTION/(key+".jsonl")).open(encoding="utf8") as stream:
        samples=sample_rows(stream)
    validate_samples(nodes,samples)
    require(any(row.get("phase")=="flight" for row in samples),"include the flight phases")
    names=[ancestor_names(nodes,i) for i in range(len(nodes))]
    def collect(include):
        return combine((v,t,m) for i,n,v,t,m in raw if include(n,names[i]))

    # Exclude the two tailplanes, other unrelated actuators and internal
    # frames. Keep the static bearing, skin, both engines and fin bases.
    body_points,body_indices=collect(lambda n,a:n["part"] in (2,3,4,7,8,11,12) and
                            not n["props"].get("inside_part") and
                            not {"rudder","variable nozzle","flap","aileron"}.intersection(a))
    sockets=collect(lambda n,a:"tail socket" in a)[0]
    root=profile["tailplane"][0][0]
    for side,part in [(-1,9),(1,10)]:
        joint=next(i for i,n in enumerate(nodes) if n["part"]==part and n["name"]=="stabilator")
        base=np.asarray(nodes[joint]["absolute"]).reshape(4,3)
        axis=side*np.asarray(nodes[joint]["props"]["axis"])
        require(np.linalg.norm(np.asarray(profile["tailPin"])*[side,1,1]-base[3])<1.e-5,
                "physical axis and visible pivot differ")
        shaft=collect(lambda n,a:n["part"]==part and "root spindle" in a)[0]
        local=shaft-base[3]
        axial=local@axis
        radii=np.linalg.norm(local-axial[:,None]*axis,axis=1)
        require(np.max(radii)<.053 and np.min(axial)>-.17 and np.max(axial)<.11,
                "spindle does not lie along the root axis")
        require(np.max(shaft[:,0]*side)>root+.008 and
                np.min(shaft[:,0]*side)<np.max(sockets[:,0]*side)-.015,"unseated spindle")
        pts,tri=collect(lambda n,a:n["part"]==part and "stabilator" in a and "root spindle" not in a)
        require(abs(np.min(side*pts[:,0])-root)<.001,"unexpected root rib or separate tip fitting")
        # Every point within the root skin faces the airframe. The
        # material of the pin must not poke through either aerodynamic face.
        blade=Surface(((pts-base[3])@np.linalg.inv(base[:3]),tri))
        along=shaft[:,0]*side>root+.003
        for sign in (-1.,1.):
            rays=np.zeros_like(shaft[along])
            rays[:,1]=sign
            depth=blade.scene.run(np.ascontiguousarray(shaft[along]-base[3],np.float32),rays,query="DISTANCE")
            require(len(depth)>0 and np.max(depth)<.21 and np.min(depth)>.001,"shaft through stabilator")

        # Clip only whole fixed triangles outside the swept volume, so
        # crossing tests retain the real vertices and edge connectivity.
        matrices=np.array([row["matrices"][str(joint)] for row in samples]).reshape(-1,4,3)
        require(np.max(matrices[:,1,2])>.30 and np.min(matrices[:,1,2])<-.30,
                "missing opposite deflections")
        poses=blade.pts@matrices[:,:3]+matrices[:,None,3]
        lo=poses.min((0,1))-.01
        hi=poses.max((0,1))+.01
        bb=body_points[body_indices]
        overlap=np.all((bb.min(1)<=hi)&(bb.max(1)>=lo),axis=1)
        require(overlap.any(),"no neighbouring metal in the scan")
        static=Surface((body_points,body_indices[overlap]))
        hits=0
        for m in matrices:
            hits+=static.crossings(blade.lines@m[:3]+m[3])
            hits+=blade.crossings((static.lines-m[3])@m[:3].T)
        print(key,side,len(samples),"frames, axle radius %.2f mm, flex %.1f..%.1f mm,"%
            (1000*np.max(radii),1000*(np.min(matrices[:,3,1])-base[3,1]),
             1000*(np.max(matrices[:,3,1])-base[3,1])),hits,"blade crossings")
        require(hits==0,"moving tailplane intersects static metal")


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("models",nargs="*",default=["F-15C","MiG-29A"])
    for model in cli.parse_args().models:
        scan(model)
