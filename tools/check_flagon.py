# SPDX-License-Identifier: GPL-3.0-or-later
"""Su-15TM exterior, cockpit, tire plane and trial-image measurements."""
from argparse import ArgumentParser
from hashlib import sha256
import json
import math
from pathlib import Path
import numpy as np

from skin import BAKE, ROOT, gather
from airframe_planes import compare


def require(flag, reason):
    if not flag:
        raise ValueError(reason)


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


def outline():
    doc=read(BAKE/"Su-15TM.json")
    nodes=doc["nodes"]
    frames,pos,_,_=gather(doc,(BAKE/"Su-15TM.bin").read_bytes())
    plane=read(ROOT/"data/fleet.json")["Su-15TM"]
    foot=read(ROOT/"data/gear/Su-15TM.json")
    shell=read(ROOT/"data/shells/Su-15TM.json")
    require(plane["player"] and plane["engine_count"]==2 and plane["service"]["hours"]==2300,"type card")
    require(abs(plane["mass_empty_equipped_kg"]-10874.)<.05 and
            abs(plane["fuel_capacity_kg"]-5010.)<.05,"mass card")
    eye=plane["eye_m"]
    require(np.max(np.abs(np.array([eye[1],eye[2],eye[0]])-shell["eye"]))<.00001,"eye shift")
    slope=foot["wheel_plane_slope"]
    datum=plane["contact_m"][0]
    for i,leg in enumerate(foot["legs"]):
        x,y,z=leg["axle"]
        require(abs(y-leg["wheel"]["radius"]-leg.get("clearance_m",0.)+datum-z*slope)<1.e-5,"axle "+str(i))
        require(leg["support"]["share"]>0.,"unloaded support")
    width,_,length=np.ptp(pos,axis=0)
    pitch=math.atan(slope)
    y_plane=(datum-foot["reference_compression_m"])*math.cos(pitch)
    height=y_plane+np.max(pos[:,1]*math.cos(pitch)-pos[:,2]*math.sin(pitch))
    print("Outline length / span / stance height m",np.round([length,width,height],4).tolist(),
          "vertices",len(pos),"pitch deg",round(math.degrees(pitch),4))
    require(abs(width-9.34)<.03 and abs(length-22.03)<.018 and abs(height-4.843)<.079,"mesh dimensions")
    profiles=read(ROOT/"tools/flagon_planes.json")["profiles"]
    results=compare(doc,frames,pos,profiles)
    require(results and all(r[-1] for r in results),"three-view profiles")
    rows=np.array(plane["plan"]["ribs"])
    chord=rows[:,2]-rows[:,1]
    area=2*rows[0,0]*chord[0]
    moment=area*chord[0]
    for i,dx in enumerate(np.diff(rows[:,0])):
        a,b=chord[i:i+2]
        area+=dx*(a+b)
        moment+=2.*dx*(a*a+a*b+b*b)/3.
    # The outer panel begins at the end of the blown flap. The leading
    # edge changes sweep farther out, at the chordwise fence.
    split=next(i for i,x in enumerate(rows[:,0]) if abs(x-plane["plan"]["fence_m"])<.0001)
    require(2.53<rows[plane["plan"]["division"],0]<2.6 and 3.025<rows[split,0]<3.122,
            "independent flap joint / crank references")
    slopes=np.degrees(np.arctan(np.diff(rows[:,1])/np.diff(rows[:,0])))
    print("Area m² / MAC m / sweep degrees / break m",round(float(area),6),round(float(moment/area),6),
          np.round(slopes[[0,-1]],4).tolist(),rows[split,0])
    require(abs(area-36.6)<.002 and abs(moment/area-plane["chord_m"])<.0001,"section areas")
    require(max(abs(slopes[:split]-60.))<.02 and max(abs(slopes[split:]-45.))<.02,"double delta")
    # Match both sides of the actual mesh at the inner/outer wing seam,
    # including the underside of the well. The reference ribs alone agree
    # even if the fairing was only applied to one of the two pieces.
    seam=rows[plane["plan"]["division"],0]
    for side in (0,1):
        sections=[]
        for part in (3+side,5+side):
            curves=[]
            for node,vertices,_,start in frames:
                if node["part"]!=part or not doc["materials"][node["mat"]]["map"]:
                    continue
                points=pos[start:start+len(vertices)]
                border=points[np.abs(np.abs(points[:,0])-seam)<1.e-5]
                if len(border)>4:
                    curves.append(border)
            require(len(curves)==1 and len(curves[0])>=100,f"wing {part}: missing shared section")
            sections.append(curves[0])
        gap=np.linalg.norm(sections[0][:,None,:]-sections[1][None,:,:],axis=2)
        miss=max(gap.min(axis=0).max(),gap.min(axis=1).max())
        require(miss<.0001,f"wing seam {side} differs by {miss} m")
        print(f"Wing {side}: {len(sections[0])} seam samples, largest offset {miss*1000:.4f} mm")
        covers=[n for n in nodes if n["part"]==14+side and n["name"] in ("hinged door","inner leaf")]
        require(len(covers)==2 and all("door_axis" in n["props"]["motion"] for n in covers) and
                any(n["props"]["motion"].get("spans_root",False) for n in covers),
                "missing wing support on a main wheel cover")
    for name,n in {"intake ramp":6,"inlet cowl":2,"canopy hinge":1,"rudder":1,
                   "stabilator":2,"landing lamp":2,"flap":2,"aileron":2,
                   "dorsal brake":4,"brake piston":4,"brake cylinder":4,
                   "wheel":3,"hub":4,"station":6,"variable nozzle":2}.items():
        count=sum(1 for node in nodes if node["name"]==name)
        require(count==n,f"{name}: {count} / {n}")
    cabin=read(BAKE/"Su-15TM.pit.json")
    labels=[n["name"] for n in cabin["nodes"]]
    needles=[d for n in cabin["nodes"] for d in n["props"].get("pointers",[])]
    needle_count=sum(1+int(d["dual"]) for d in needles)
    print("Cockpit cells",len(cabin["nodes"]),"dials",len(needles),"hands",needle_count)
    require(needle_count==25 and len({d["key"] for d in needles})==19,"needle set")
    for name,n in {"rudder pedal":2,"throttle lever":2,"stick pivot":1,"trim hat":1,
                   "centre mirror":1,"canopy arch":1,"ejection seat":1,
                   "pitch trim":1,"roll trim":1,"yaw trim":1}.items():
        require(labels.count(name)==n,"control "+name)
    for package,joint in [(doc,"canopy hinge"),(cabin,"canopy arch")]:
        guide=next(n["props"]["motion"] for n in package["nodes"] if n["name"]==joint)
        require(np.allclose(guide["release_guide"],shell["slide_m"],atol=.00001),"rail mismatch")


def footage(tag):
    for name,scenario in read(ROOT/"tools/flagon_trials.json").items():
        frames=ROOT/"build/captures"/tag/name
        records=[json.loads(s) for s in (frames/"shots.jsonl").read_text("utf8").splitlines()]
        require([r["tick"] for r in records]==scenario["ticks"],"missing trial steps "+name)
        require(all(r["id"]=="Su-15TM" and r["hz"]==480 for r in records),"wrong flight")
        images=[frames/(r["label"]+".png") for r in records]
        require(len({sha256(p.read_bytes()).digest() for p in images})==len(records),"duplicate frames")
        require(all(len(r["legs"])==3 and len(r["flapJets"])==2 for r in records),"missing mechanisms")
        if name=="flagon-hood":
            hood=[r["canopy"] for r in records]
            require(hood[0]>.99 and hood[-1]<.001 and max(np.diff(hood))<.0001,"canopy closure")
        elif name=="flagon-brakes":
            brake=[r["brake"] for r in records]
            require(brake[0]<.002 and brake[-1]<.002 and max(brake)>.98,"brake stroke")
        elif name=="flagon-wheel":
            legs=np.array([r["legs"] for r in records])
            require(min(legs[0])>.99 and max(legs[-1])<.005,"wheel travel")
            require(np.max(np.diff(legs,axis=0))<.001,"uncommanded reversal")
        print(name,len(images),"frames",records[0]["tick"],"through",records[-1]["tick"])


if __name__=="__main__":
    cli=ArgumentParser(description=__doc__)
    cli.add_argument("--series",type=Path,help="Optional native flight sequence directory name")
    args=cli.parse_args()
    outline()
    if args.series:footage(args.series)
