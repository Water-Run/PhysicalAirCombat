# SPDX-License-Identifier: GPL-3.0-or-later
"""J-10A specific mechanical and silhouette checks on real exported geometry.

Supply a locally licensed 1280 x 858 Kaboldy family drawing with --drawing
for the additional scale check. No reference image is copied or embedded.
"""
import argparse
import json
from pathlib import Path
import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from model_guard import axle_check, require
from shell_audit import ancestor_names, build_posed_scene
from skin import ROOT, BAKE, gather

KEY="J-10A"
MOTION=ROOT/"build/pictures/motion"


def geometry():
    doc=json.loads((BAKE/f"{KEY}.json").read_text("utf8"))
    blob=BAKE/f"{KEY}.bin"
    sample=MOTION/f"{KEY}.jsonl"
    swept=MOTION/f"{KEY}-sweep.jsonl"
    source=max(p.stat().st_mtime_ns for p in (BAKE/f"{KEY}.json",blob))
    require((ROOT/"native/generated/J-10A.scn").stat().st_mtime_ns>=source,"stale compiled exterior")
    require(min(sample.stat().st_mtime_ns,swept.stat().st_mtime_ns)>=source,"stale motion")
    poses=[json.loads(line) for line in sample.open(encoding="utf8")]
    travel=[json.loads(line) for line in swept.open(encoding="utf8")]
    bare=next(s for s in reversed(poses) if s["phase"]=="clean" and max(s["legs"])<.01)
    require(travel[0]["gear"]<.001 and travel[-1]["gear"]<.001 and
            max(min(s["legs"]) for s in travel)>.999,"partial gear sweep")
    require(len(travel)>1000 and all(b["frame"]==a["frame"]+1 for a,b in zip(travel,travel[1:])),"missing poses")
    gear=json.loads((ROOT/"data/gear/J-10A.json").read_text("utf8"))["legs"]
    require([leg["wheel"]["count"] for leg in gear]==[2,1,1],"wheel count")
    axle_check(KEY,gear,doc["nodes"],travel)
    axle_check(KEY,gear,doc["nodes"],poses)
    scene,owners,names=closed_skin(doc,bare["matrices"])
    named={}
    named["foreplanes"]=journals(doc,blob)
    for length,tag in [(len(travel),"sweep"),(len(poses),"motion")]:named[tag]=length
    controls=MOTION/f"{KEY}-wings.jsonl"
    require(controls.stat().st_mtime_ns>=source,"stale wing displacements")
    named["loaded"]=loaded(poses,[json.loads(row) for row in controls.open(encoding="utf8")])
    return scene,owners,names,named


def journals(doc,blob):
    """A rotation about the bearing cannot change distance along its axis.
    Check the physical end faces perpendicular to it and bound the part of
    the shaft that crosses the narrow opening between these two faces.
    """
    profile=json.loads((ROOT/"data/shells/J-10A.json").read_text("utf8"))
    frames,pos,_,_=gather(doc,blob.read_bytes())
    nodes=doc["nodes"]
    names={id(o):ancestor_names(nodes,i) for i,o in enumerate(nodes)}
    result=[]
    for i,side in enumerate((-1,1)):
        fixed,blade,spindle=[],[],[]
        axis=np.array([side,profile["tailSlope"],0.])
        axis/=np.linalg.norm(axis)
        pin=np.array(profile["tailPin"])*[side,1,1]
        for n,verts,_,start in frames:
            if n["part"]!=9+i:continue
            offset=pos[start:start+len(verts)]-pin
            span=offset@axis
            radius=np.linalg.norm(offset-span[:,None]*axis,axis=1)
            if "stabilator" in names[id(n)]:
                if doc["materials"][n["mat"]]["map"]:
                    blade.extend(span)
                else:
                    spindle.extend(radius[span<.014])
            elif "foreplane journal" not in names[id(n)]:
                fixed.extend(span)
        require(len(fixed)>15 and len(blade)>15 and len(spindle)>15,"missing root face or spindle")
        clearance=min(blade)-max(fixed)
        require(.006<clearance<.011 and max(spindle)<.022,"canard root or shaft intersects fixed face")
        result.append({"side":side,"root_gap_mm":round(1000*clearance,3),
                       "shaft_radius_mm":round(1000*max(spindle),3)})
    return result


def closed_skin(doc,matrices):
    """Accept either the whole motion sweep or the carrier bench's mesh transforms."""
    frames,*_=gather(doc,(BAKE/f"{KEY}.bin").read_bytes())
    v,t,meta=build_posed_scene(doc,frames,matrices,include_glass=True)
    names=[ancestor_names(doc["nodes"],i) for i in range(len(doc["nodes"]))]
    active=np.array([part<24 and kind!="interior" for _,part,kind,_ in meta])
    tris=np.ascontiguousarray(t[active],np.int32)
    owners=np.asarray([i for i,_,_,_ in meta])[active]
    scene=EmbreeScene()
    surface=TriangleMesh(scene,np.ascontiguousarray(v,np.float32),tris)
    require(surface is not None,"empty mesh")
    return scene,owners,names


def loaded(poses,rows):
    """The flap and leading-edge joints travel in the skin shader.

    Their Node3D transforms stay at rest. Verify the actual channels sent
    to the wing material and both edges of all eleven beam stations.
    """
    require(len(poses)==len(rows) and all(a["phase"]==b["phase"] and
            a["frame"]==b["frame"]==i and a["nz"]==b["nz"]
            for i,(a,b) in enumerate(zip(poses,rows),1)),"misaligned flight samples")
    servo=np.array([r["servos"] for r in rows])
    rail=np.array([r["rails"] for r in rows])*.0001
    load=np.array([r["loads"] for r in rows],float)
    require(servo.shape==(len(rows),2,5) and rail.shape==(len(rows),2,66) and
            np.isfinite(rail).all() and np.isfinite(servo).all(),"invalid wing state")
    require(np.all(np.ptp(servo,axis=0)>[.45,.65,.17,.65,.7]),"incomplete joint sweep")
    require(np.max(np.abs(servo[:,0,1]+servo[:,1,1]))<.002,"aileron sign")
    nz=np.array([p["nz"] for p in poses])
    live=np.array([p["phase"]=="flight" for p in poses])
    require(live.sum()>=64 and nz[live].min()<-1 and nz[live].max()>4,"no loaded reversal")
    for sign in (-1,1):
        index=np.argmax(np.where(live,sign*nz,-100.))
        require(np.all(sign*load[index,:,1]>0.) and np.all(sign*rail[index,:,-5]>.028),
                "wing load and deflection disagree")
    steering=np.array([p["noseSteer"] for p in poses if p["phase"]=="taxi"])
    require(len(steering)>=40 and steering.min()<-.28 and steering.max()>.28,"incomplete taxi turns")
    require(np.ptp([r["intake"][0][0] for r in rows])>.1,"fixed inlet ramp")
    require(np.ptp([r["brakes"] for r in rows])>.99,"incomplete brake sweep")
    bounds=lambda a:[round(float(a.min()),5),round(float(a.max()),5)]
    return {"flight":int(live.sum()),"nz":bounds(nz[live]),"steering_rad":bounds(steering),
            "tip_leading_displacement_m":bounds(rail[live,:,-5]),
            "servos_rad":[bounds(servo[:,:,i]) for i in range(5)]}


def hit(scene,positions,direction):
    p=np.ascontiguousarray(positions,np.float32)
    q=np.ascontiguousarray(np.broadcast_to(direction,p.shape),np.float32)
    return scene.run(p,q,query="INTERSECT")


def probes(scene,owners,names,report):
    def trace(tag,starts,axis,allowed):
        indices=hit(scene,starts,axis)
        wrong=[int(owners[k]) if k>=0 else -1 for k in indices if k<0 or not any(
            key in names[owners[k]] for key in allowed)]
        report[tag]={"rays":len(indices),"unexpected":len(wrong),"nodes":sorted(set(wrong))}
    a=np.arange(96)*np.pi/48
    points=[[r*np.sin(t),.086+r*np.cos(t),7.55] for r in np.linspace(.02,.32,17) for t in a]
    trace("nozzle",points,[0,0,-1],["jet pipe"])
    points=[[x,y,-5.891] for x in np.linspace(-.48,.48,61) for y in np.linspace(-.614,-.331,23)]
    trace("inlet",points,[0,0,1],["intake duct","front fan"])
    for side in (-1,1):
        trace("ventral"+str(side),[[side*2.02,-.862,z] for z in np.linspace(4.355,5.114,48)],
              [-side,0,0],["ventral fin"])
    points=[[0.,2.,z] for z in np.linspace(-6.262,-3.777,80)]
    trace("hood",points,[0,-1,0],["fixed windshield","bubble shell","pressure rail"])
    trace("nose_door",[[x,-2.,z] for x in np.linspace(-.19,.19,23)
                      for z in np.linspace(-4.093,-2.539,51)],[0,1,0],["hinged door"])
    for side in (-1,1):
        traces=[[side*x,-2.,z] for x in np.linspace(.08,1.621,79)
                for z in np.linspace(max(-.601,(x-1.059)*1.084-.712),.946,31)]
        trace("main_door"+str(side),traces,[0,1,0],["inner leaf","sliding door","hinged door","bay door seat"])
    trace("keel",[[0.,-2.,z] for z in np.linspace(-.611,.979,127)],[0,1,0],["centre barrel"])


def compare(scene,drawing,profile=None):
    """Compare silhouettes at equal scale; distance is not per-vertex accuracy."""
    from PIL import Image
    with Image.open(drawing) as image:
        require(image.size==(1280,858),"unexpected reference size")
        line=np.asarray(image.convert("L"))<168
    # The published side view and plan use the same length in pixels.
    # Do not stretch the width independently to force tip agreement.
    scale=16.43/931.
    u=np.arange(19,936)
    law=-9.24188+(u-10)*scale
    result={}
    envelopes={}
    def report(tag,ref,model,valid):
        d=(model-ref)[valid]
        result[tag]={"samples":len(d),"median_abs_m":round(float(np.median(np.abs(d))),4),
                     "p95_abs_m":round(float(np.quantile(np.abs(d),.95)),4),
                     "peak_abs_m":round(float(np.max(np.abs(d))),4),
                     "peak_at_z_m":round(float(law[valid][np.argmax(np.abs(d))]),4)}
    for side in (True,False):
        q=np.arange(-225,247,1)*scale if side else np.arange(-293,294,1)*scale
        z,b=np.meshgrid(law,q)
        start=np.stack((np.full_like(b,-12.) if side else b,
                        b if side else np.full_like(b,12.),z),axis=2)
        rays=hit(scene,start.reshape(-1,3),[1,0,0] if side else [0,-1,0]).reshape(b.shape)>=0
        # A few guide lines trace the wheel positions between the views.
        # They are not part of the clean-airframe contour.
        if side:
            ink=line[:278,u]
            ref=(209.-np.arange(len(ink)))*scale
        else:
            ink=line[315:851,u].copy()
            ink[:16,u<676]=False
            ref=(582.-np.arange(315,851))*scale
        valid=ink.any(axis=0)&rays.any(axis=0)
        upper=np.max(np.where(ink,ref[:,None],-20.),axis=0)
        lower=np.min(np.where(ink,ref[:,None],20.),axis=0)
        high=np.max(np.where(rays,b,-20.),axis=0)
        low=np.min(np.where(rays,b,20.),axis=0)
        tag="side" if side else "plan"
        overlap=np.maximum(0.,np.minimum(high,upper)-np.maximum(low,lower))
        union=np.maximum(high,upper)-np.minimum(low,lower)
        result[tag+"_envelope_iou"]=round(float(np.sum(overlap[valid])/np.sum(union[valid])),5)
        envelopes[tag]=[curve[valid] for curve in (law,upper,lower,high,low)]
        if side:
            report("upper",upper,high,valid)
            report("lower",lower,low,valid)
        else:
            report("half_span",.5*(upper-lower),.5*(high-low),valid)
        result["side_missed" if side else "plan_missed"]=int(np.sum(ink.any(axis=0)&~rays.any(axis=0)))
    if profile:plot(scene,envelopes,profile)
    return result


def plot(scene,envelopes,path):
    """Optional local diagnostic. Never embed a source image in an asset."""
    if path.suffix.lower()!=".svg":raise ValueError("profile output must use .svg")
    output=['<svg xmlns="http://www.w3.org/2000/svg" width="1440" height="1480" viewBox="0 0 1440 1480">',
            '<rect width="1440" height="1480" fill="#101b2b"/>',
            '<g font-family="Arial,sans-serif" fill="#e1eef6" font-size="19">']
    def text(x,y,label,color="#e1eef6"):
        output.append(f'<text x="{x}" y="{y}" fill="{color}">{label}</text>')
    def line(x,y,color,width=1.6):
        points=" ".join(f"{u:.1f},{v:.1f}" for u,v in zip(x,y))
        output.append(f'<polyline points="{points}" fill="none" stroke="{color}" stroke-width="{width}"/>')
    text(63,37,"J-10A   /   Gear retracted   /   Shared station and length scale")
    text(846,37,"J-10 family drawing","#ffa641")
    text(1114,37,"Exported mesh","#43d2d7")
    for tag,y in (("side",338),("plan",826)):
        z,upper,lower,high,low=envelopes[tag]
        x=65+(z+9.24188)*79
        line([62,1367],[y,y],"#627286",1)
        for i in range(-9,8):
            p=65+(i+9.24188)*79
            line([p,p],[y-7,y+7],"#627286",1)
        for a,b,color in ((upper,lower,"#ffa641"),(high,low,"#43d2d7")):
            line(x,y-79*a,color)
            line(x,y-79*b,color)
    text(61,1250,"Ventral section at z = +0.178 m   /   Main door centre   /   Coordinates in metres")
    x=np.linspace(-2.05,2.05,921)
    q=np.stack((x,np.full_like(x,-2.),np.full_like(x,.178)),axis=1).astype(np.float32)
    dy=np.tile(np.array([0,1,0],np.float32),(len(x),1))
    distance=scene.run(q,dy,query="DISTANCE")-2.
    require(np.isfinite(distance).all() and np.max(np.abs(distance))<1.,"open ventral section")
    line(720+306*x,1160-306*distance,"#43d2d7",2)
    text(61,1437,"Reference envelope measured from Kaboldy, Chengdu J-10.svg, Wikimedia Commons. Chart CC BY-SA 3.0.")
    text(61,1465,"https://commons.wikimedia.org/wiki/File:Chengdu_J-10.svg      https://creativecommons.org/licenses/by-sa/3.0/")
    path.write_text("\n".join([*output,"</g></svg>"])+"\n",encoding="utf8")


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--drawing",type=Path)
    cli.add_argument("--output",type=Path)
    cli.add_argument("--profile-svg",type=Path)
    args=cli.parse_args()
    if args.profile_svg and not args.drawing:cli.error("--profile-svg requires --drawing")
    scene,owners,names,report=geometry()
    probes(scene,owners,names,report)
    if args.drawing:report["orthographic"]=compare(scene,args.drawing,args.profile_svg)
    text=json.dumps(report,indent=2)
    if args.output:args.output.write_text(text+"\n",encoding="utf8",newline="\n")
    print(text)
    if any(v.get("unexpected",0) for v in report.values() if isinstance(v,dict)):
        raise SystemExit("Unexpected occlusion or detached panel")


if __name__=="__main__":main()
