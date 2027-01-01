# SPDX-License-Identifier: GPL-3.0-or-later
"""Verify the visible pilot against the seat, fitted eye and closed hood.

Every crew figure of every baked type is also tested against all other solid
parts: floors, side walls, consoles, frames, the nose wheel bay. Resting on the
seat is allowed, and so is a hand closed on its own control. Shoulder straps
and lap belts must lie on the body."""
import argparse
import json
import numpy as np

from check_external_stores import BAKE, Surface, combine, meshes
from crossing import pierce
from model_guard import require
from shell_audit import ancestor_names
from skin import ROOT


CREW={"crew member","seated crew"}
SEAT={"ejection seat","crew station","crew seat","seat frame"}
HANDS={"pilot hand","yoke grip"}
CONTROLS={"control grip","central grip","linked yoke"}
REACH=.11
BELTS={"harness","shoulder webbing"}
# A strap is at most this wide, and this far from the body underneath.
LOOP=.045
LOOSE=.012
FIGHTERS=("F-20","MiG-29A","F-5A","F-5E","J-7G","J-12")


def piercings(surface,lines):
    """Points where edges pass through a surface."""
    return pierce(surface.scene,lines[:,0],lines[:,1]-lines[:,0])[1]


def nearest(points,tri,cell=.05):
    """Distance of each point to a triangle soup, in metres, up to `cell`."""
    out=np.full(len(points),cell)
    low,high=tri.min(1)-cell,tri.max(1)+cell
    home=np.floor(points/cell).astype(int)
    for c in np.unique(home,axis=0):
        mine=np.flatnonzero((home==c).all(1));p=points[mine][:,None]
        box=c*cell
        t=tri[((low<box+cell)&(high>box)).all(1)]
        if not len(t):continue
        a=t[:,0];ab=t[:,1]-a;ac=t[:,2]-a;n=np.cross(ab,ac);area=np.maximum((n**2).sum(1),1e-18)
        ap=p-a
        v=(np.cross(ap,ac)*n).sum(-1)/area;w=(np.cross(ab,ap)*n).sum(-1)/area
        best=np.where((v>=0)&(w>=0)&(v+w<=1),np.abs((ap*n).sum(-1))/np.sqrt(area),np.inf).min(1)
        for start,along in ((a,ab),(a,ac),(t[:,1],ac-ab)):
            s=np.clip(((p-start)*along).sum(-1)/np.maximum((along**2).sum(1),1e-18),0,1)
            best=np.minimum(best,np.linalg.norm(p-start-along*s[...,None],axis=-1).min(1))
        out[mine]=np.minimum(best,cell)
    return out


def belts(key,rows,chain):
    """Webbing lies on its wearer or on the seat over its whole length."""
    straps,base=[],[]
    for i,_,p,f,m in rows:
        names=chain[i]
        tri=(p@m[:3]+m[3])[f]
        if BELTS&set(names):straps.append(tri)
        elif (CREW|SEAT)&set(names):base.append(tri)
    if not straps:return
    points=np.unique(np.concatenate(straps).reshape(-1,3).round(4),axis=0)
    gap=nearest(points,np.concatenate(base))
    # The side of the strap that faces the body decides.
    worst=max(gap[np.linalg.norm(points-p,axis=1)<LOOP].min() for p in points)
    print(f"{key} webbing stands off {worst*1000:.0f} mm at most")
    require(worst<LOOSE,"a strap hangs clear of its wearer")


def surroundings(key):
    """Crossings of each crew figure with everything but its seat and grips."""
    nodes=json.loads((BAKE/(key+".json")).read_text("utf8"))["nodes"]
    chain={}
    for i in range(len(nodes)):
        names,j=[],i
        while j>=0:
            names.append(nodes[j]["name"]);j=nodes[j]["parent"]
        chain[i]=names
    figures,others,hands={},[],{}
    rows=list(meshes(key))
    belts(key,rows,chain)
    for i,_,*geo in rows:
        names=chain[i]
        if CREW&set(names):
            j=i
            while nodes[j]["name"] not in CREW:j=nodes[j]["parent"]
            figures.setdefault(j,[]).append(geo)
        elif not SEAT&set(names):others.append((i,combine([geo])))
    for i,node in enumerate(nodes):
        if node["name"] in HANDS:
            j=i
            while nodes[j]["name"] not in CREW:j=nodes[j]["parent"]
            hands.setdefault(j,[]).append(node["absolute"][9:])
    found=[]
    for j,parts in figures.items():
        body=Surface(combine(parts))
        origin=np.asarray(nodes[j]["absolute"][9:])
        for i,item in others:
            if np.any(item[0].min(0)>body.high) or np.any(item[0].max(0)<body.low):continue
            item=Surface(item)
            points=np.concatenate([piercings(item,body.lines),piercings(body,item.lines)])
            if CONTROLS&set(chain[i]) and len(points) and j in hands:
                away=np.linalg.norm(points[:,None]-np.asarray(hands[j])[None],axis=2).min(axis=1)
                points=points[away>REACH]
            if len(points):
                label=" < ".join(n for n in chain[i] if n and n!=key)
                found.append((len(points),label,(points-origin).min(0).round(3),(points-origin).max(0).round(3)))
    for count,label,low,high in sorted(found,key=lambda v:-v[0]):
        print(f"  {key} {label}: {count} crossings, from the figure {low} to {high}")
    print(key,len(figures),"crew figures,",sum(v[0] for v in found),"crossings with the airframe")
    require(not found,"crew figure passes through the airframe")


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
        # A stepped roof leaves room above its low deck. Only a point with
        # the roof of the bay over it is inside.
        within=component.pts[np.all((component.pts>bay.low)&(component.pts<bay.high),axis=1)]
        up=np.tile(np.array([[0,1,0]],np.float32),(len(within),1))
        over=bay.scene.run(np.ascontiguousarray(within,np.float32),up,query="DISTANCE") if len(within) else np.empty(0)
        require(not np.any(over<bay.high[1]-bay.low[1]),f"{name} enters nose wheel space")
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
    cli.add_argument("models",nargs="*",help="default: every baked type")
    fleet=json.loads((ROOT/"data/fleet.json").read_text("utf8"))
    models=cli.parse_args().models or [k for k in fleet if (BAKE/(k+".json")).is_file()]
    failed=False
    for name in models:
        for test in (surroundings,check):
            if test is check and name not in FIGHTERS:continue
            try:
                test(name)
            except ValueError as error:
                print("FAIL",name,error)
                failed=True
    raise SystemExit(int(failed))
