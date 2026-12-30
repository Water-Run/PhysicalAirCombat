# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify the visible pilot against the seat, fitted eye and closed hood."""
import argparse
import json
import numpy as np

from check_external_stores import BAKE, Surface, combine, meshes
from model_guard import require
from shell_audit import ancestor_names
from skin import ROOT


def check(key):
    meta=json.loads((BAKE/(key+".json")).read_text("utf8"))
    nodes=meta["nodes"]
    ez,ex,ey=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key]["eye_m"]
    members=[n for n in nodes if n["name"]=="crew member"]
    require(len(members)==1 and nodes[members[0]["parent"]]["name"]=="ejection seat",
            "crew must leave with their own seat")
    require(np.linalg.norm(np.asarray(members[0]["absolute"][9:])-[ex,ey,ez])<.0001,
            "pilot eye differs from the flight camera")
    groups=[(ancestor_names(nodes,i),meta["materials"][n["mat"]],(p,f,m))
            for i,n,p,f,m in meshes(key)]
    pilot=Surface(combine(geo for labels,_,geo in groups if "crew member" in labels))
    shell=Surface(combine(geo for labels,_,geo in groups if "flight helmet" in labels))
    hood=Surface(combine(geo for labels,mat,geo in groups if "canopy hinge" in labels and mat["glass"]))
    chair=Surface(combine(geo for labels,_,geo in groups
                          if "ejection seat" in labels and "crew member" not in labels))
    require(any(mat["label"]=="visor" and "flight helmet" in labels for labels,mat,_ in groups),
            "pilot has no distinct visor")
    require(0.117<shell.high[1]-ey<.143 and .26<np.ptp(shell.pts[:,0])<.389,
            "helmet missing or misplaced")
    require(.455<np.ptp(pilot.pts[:,0])<.56,"incomplete shoulders or arms")
    # A boot reaching forward over the nose well is higher than one
    # hanging below the pan. Check both feet in the eye's frame rather
    # than requiring all body projections to have the same height.
    for side in (-1,1):
        leg=pilot.pts-[ex,ey,ez]
        boot=leg[(leg[:,0]*side>.08)&(leg[:,1]<-.61)&(leg[:,2]<-.5)]
        require(len(boot)>0 and 1.1<np.max(np.linalg.norm(boot,axis=1))<1.3,"missing boot or wrong reach")
    sites=np.array([[ex+x,ey+.5,ez+z+.012]
                    for x in np.linspace(-.112,.112,19) for z in np.linspace(-.095,.095,17)
                    if (x/.112)**2+(z/.095)**2<=1.],np.float32)
    direction=np.zeros_like(sites)
    direction[:,1]=-1.
    top=shell.scene.run(sites,direction,query="DISTANCE")
    glass=hood.scene.run(sites,direction,query="DISTANCE")
    space=top-glass
    require(np.all((top<.7)&(glass<.5)&(space>.01)),"helmet outside transparent hood")
    outside=hood.crossings(pilot.lines)+pilot.crossings(hood.lines)
    headrest=chair.crossings(shell.lines)+shell.crossings(chair.lines)
    print(key,len(space),"roof samples, least clearance",round(float(space.min()*1000),2),
          "mm, glass crossings",outside,"headrest crossings",headrest)
    require(outside==0,"pilot crosses glazing")
    require(headrest==0,"helmet crosses headrest")
    bay=Surface(combine(geo for labels,_,geo in groups if "nose wheel well" in labels))
    for name,component in (("seat",chair),("occupant",pilot)):
        contacts=component.crossings(bay.lines)+bay.crossings(component.lines)
        require(contacts==0,f"{name} crosses nose well at {contacts} edges")
        enclosed=np.all((component.pts>bay.low)&(component.pts<bay.high),axis=1)
        require(not np.any(enclosed),f"{name} enters nose wheel space")
    if key=="F-20":
        hull=Surface(combine(geo for labels,_,geo in groups if labels[1]=="keel"))
        for name,side in (("power",1),("battery",-1)):
            unit=Surface(combine(geo for labels,_,geo in groups if name in labels))
            for item in (pilot,chair):
                require(not unit.crossings(item.lines) and not item.crossings(unit.lines),
                        f"{name} occupies the seat")
            # Require an unbroken outer cheek beyond every terminal and
            # housing vertex. The open top of the tub is deliberately
            # excluded by the horizontal direction, not by hiding skins.
            outward=np.zeros_like(unit.pts)
            outward[:,0]=side
            inside=hull.scene.run(unit.pts,outward,query="DISTANCE")
            require(np.all(inside<1.),f"{name} projects through the outer shell")
    if key in ("F-20","MiG-29A","F-5A"):
        # The crown of the old fuselage and the solid false floor both
        # used to cut through the seated torso. Probe these separately
        # from the shoulder straps, pilot and seat back.
        barrel=Surface(combine(geo for labels,mat,geo in groups
            if not mat["glass"] and "crew member" not in labels and "ejection seat" not in labels
            and {"keel","centre barrel","pilot tub","exterior cockpit"}.intersection(labels)))
        test=np.array([[ex+x,ey-.544,ez+z] for z in (-.28,-.14,0.,.11)
                       for x in (-.217,-.142,0.,.142,.217)],np.float32)
        sky=np.zeros_like(test)
        sky[:,1]=1.
        distance=barrel.scene.run(test,sky,query="DISTANCE")
        require(np.all(distance>.351),"upper fuselage or false floor crosses torso")


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("models",nargs="*",default=["F-20","MiG-29A","F-5A","J-7G","J-12"])
    failed=False
    for name in cli.parse_args().models:
        try:
            check(name)
        except ValueError as error:
            print("FAIL",name,error)
            failed=True
    raise SystemExit(int(failed))
