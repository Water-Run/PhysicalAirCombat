# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure the generated native An-22A exterior and the recorded rotor trials."""
import argparse
from hashlib import sha256
import json
import math
import numpy as np

from skin import BAKE, ROOT, gather


def check(ok,message):
    if not ok:
        raise ValueError(message)


def read(path):
    return json.loads(path.read_text("utf8"))


def projection(triangles,sample,dim,value):
    first=triangles.reshape(-1,3,3)
    last=first[:,(1,2,0),:]
    points=[]
    for x in sample:
        a,b=first[:,:,dim],last[:,:,dim]
        use=((a<=x)&(x<b))|((b<=x)&(x<a))
        t=(x-a[use])/(b[use]-a[use])
        y=first[:,:,value][use]*(1.-t)+last[:,:,value][use]*t
        check(len(y)>0,"missing contour")
        points.append([float(min(y)),float(max(y))])
    return np.array(points)


def geometry():
    doc=read(BAKE/"An-22.json")
    nodes=doc["nodes"]
    spec=read(ROOT/"data/fleet.json")["An-22"]
    plan=spec["plan"]
    frames,pos,_,_=gather(doc,(BAKE/"An-22.bin").read_bytes())
    ext=np.ptp(pos,axis=0)
    check(np.all(abs(ext-[64.4,12.5,57.9])<[.005,.045,.005]),"exterior envelope")
    print("Baked span, uncompressed height, length (m)",ext.round(4).tolist(),"vertices",len(pos))
    def owner(node):
        return nodes[node["parent"]]["name"]
    def select(parts):
        idx=[tri+start for n,_,tri,start in frames
             if n["part"] in parts and not n["props"].get("inside_part")]
        return pos[np.concatenate(idx)]
    # Independent station picks in metres. Antonov Airlines cargo guide
    # p. 13, scaled to 64.40 m span and 57.90 m overall length. The gear
    # and engines obscure sections of the side projection, so avoid them.
    wing=np.array([[3.414,21.149,29.495],[9.485,21.956,28.926],[11.619,22.145,28.831],
                   [16.361,22.714,28.357],[19.918,23.094,28.073],[23.474,23.52,27.788],
                   [25.845,23.805,27.599],[28.216,24.089,27.409],[30.588,24.374,27.219],
                   [31.536,24.469,27.172]])
    fore_aft=projection(select((4,6)),wing[:,0],0,2)-spec["nose_m"]
    errors=np.abs(fore_aft-wing[:,1:])
    print("Top-view station errors, median / peak (m)",float(np.median(errors)),float(errors.max()))
    check(np.median(errors)<.25 and errors.max()<.38,"wing overhang")
    body=np.array([[2.517,2.928,6.18],[2.975,2.835,6.506],[4.806,2.416,7.203],
                   [9.383,1.952,7.621],[13.96,1.719,7.667],[19.636,1.348,7.481],
                   [31.856,1.208,7.017],[37.669,1.998,7.203],[41.88,3.16,7.481],
                   [46.,4.414,7.76],[53.781,6.134,7.90],[54.696,6.227,7.76],
                   [56.069,6.506,7.574],[56.893,6.738,7.481]])
    # The drawing shows the parked aircraft, its struts compressed by their own weight.
    parked=spec["contact_m"][0]-spec["reference_compression_m"]
    ordinates=projection(select((0,1,2)),body[:,0]+spec["nose_m"],2,1)+parked
    errors=np.abs(ordinates-body[:,1:])
    print("Side-view station errors, median / peak (m)",float(np.median(errors)),float(errors.max()))
    check(np.median(errors)<.25 and errors.max()<.59,"barrel overhang")
    # Integrate the actual taper, including the buried centre section.
    ribs=plan["ribs"]
    area=2.*ribs[0][0]*(ribs[0][2]-ribs[0][1])
    flap=0.
    channels=[(plan["flap_start_m"],plan["flap_gap_m"][0]),
              (plan["flap_gap_m"][1],ribs[plan["division"]][0])]
    for a,b in zip(ribs,ribs[1:]):
        ca,cb=a[2]-a[1],b[2]-b[1]
        area+=(ca+cb)*(b[0]-a[0])
        for lo,hi in channels:
            x,y=max(lo,a[0]),min(hi,b[0])
            if y>x:
                mean=ca+(cb-ca)*(.5*(x+y)-a[0])/(b[0]-a[0])
                flap+=2.*(y-x)*mean*(1.-plan["hinge"])
    print("Wing / flap area (m2)",round(area,4),round(flap,4))
    check(abs(area-spec["area_m2"])<.07 and abs(flap-72.)<.07,"area mismatch")
    for key,wanted in {"crew member":6,"oxygen station":6,"wheel":7,"hub":14,"rudder":4,
                       "stabilator":2,"blade pitch":32,"propeller":8,"flap":8,
                       "overhead hoist":4,"engine gauge":20,"yoke grip":12}.items():
        found=sum(n["name"]==key for n in nodes)
        check(found==wanted,f"{key}: expected {wanted}, got {found}")
    stations=read(ROOT/"data/shells/An-22.json")
    for index,point in enumerate([stations["eye"],*stations["crewEyes"]]):
        node=next(n for n in nodes if n["name"]=="crew station" and n["props"]["slot"]==index)
        check(np.max(np.abs(np.array(node["absolute"][9:])-point))<.0002,"crew station drift")
    plate=read(ROOT/"data/av90.json")
    log=ROOT/"build/pictures/motion/An-22.jsonl"
    check(log.stat().st_mtime_ns>(BAKE/"An-22.bin").stat().st_mtime_ns,"rerun antei_motion.gd")
    poses=[json.loads(row) for row in log.read_text("utf8").splitlines()]
    check({"flight","landing","travel","parked"}<={p["phase"] for p in poses},"missing loaded hub poses")
    # Enclose every triangle of the adjacent hull and both fairings.
    # Compare its XY bounds with the box of measured hub excursions over
    # ALL samples, using a full revolution and either direction of pitch.
    # A separating gap here is conservative, even between sampled phases.
    shell=select((0,1,2))
    low,high=np.min(shell,axis=1),np.max(shell,axis=1)
    stations={id(node):index for index,node in enumerate(nodes)}
    radial_pad=max(math.hypot(row[0]*.5*plate["diameter_m"],.5*row[1]+abs(row[4]))
                   for row in plate["stations"])
    axial_pad=max(math.hypot(.5*row[1]+abs(row[4]),.5*row[1]*(row[2]+.03))
                  for row in plate["stations"])
    margins=[]
    for i,motor in enumerate(spec["engines"]):
        hubs=[n for n in nodes if n["name"]=="propeller" and n["props"]["engine"]==i]
        check(len(hubs)==2,"two rows per shaft")
        z,x,y=motor["point"]
        for n in hubs:
            j=n["props"]["slot"]
            target=np.array([x,y,z+(j-.5)*plate["axial_gap_m"]])
            check(np.linalg.norm(target-n["absolute"][9:])<.00012,"gearbox mounting")
            index=str(stations[id(n)])
            shifts=np.array([q["matrices"][index][9:] for q in poses])
            flat=shifts.min(0)
            peak=shifts.max(0)
            bands=(high[:,2]>flat[2]-axial_pad)&(low[:,2]<peak[2]+axial_pad)
            delta=np.maximum(0.,np.maximum(low[bands,:2]-peak[:2],flat[:2]-high[bands,:2]))
            margins.append(float(np.linalg.norm(delta,axis=1).min()-radial_pad))
        swept=[]
        for node,_,tri,offset in frames:
            if owner(node)!="blade pitch":continue
            parent=nodes[node["parent"]]
            if parent["props"]["engine"]!=i:continue
            points=pos[tri.ravel()+offset]
            r=np.linalg.norm(points[:,:2]-[x,y],axis=1)
            check(abs(r.max()-motor["diameter"]*.5)<.009,"blade diameter")
            swept.append((points[:,2].min(),points[:,2].max()))
        check(len(swept)==8,"blade mesh count")
        check(max(v[1] for v in swept[:4])<min(v[0] for v in swept[4:]),"row overlap")
    axes=[s["point"][1] for s in spec["engines"]]
    gap=abs(axes[0]-axes[2])-plate["diameter_m"]
    print("Adjacent disk radial clearance (m)",round(gap,4),"lower bound to hull (m)",round(min(margins),4))
    check(min(margins)>.03,"blade sweeps hull or landing gear fairing")
    check(gap>.15 and all(abs(x)-plate["diameter_m"]*.5>3. for x in axes),"tip clearance")


def recording(series):
    path=ROOT/"build/captures"/series
    for name,scenario in read(ROOT/"tools/antei_trials.json").items():
        rows=[json.loads(s) for s in (path/name/"shots.jsonl").read_text("utf8").splitlines()]
        check([r["tick"] for r in rows]==scenario["ticks"],"missing frame "+name)
        check(all(r["hz"]==480 and r["id"]=="An-22" and len(r["propellers"])==4 for r in rows),"wrong subject")
        hashes=set()
        for r in rows:
            image=path/name/(r["label"]+".png")
            hashes.add(sha256(image.read_bytes()).hexdigest())
        check(len(hashes)==len(rows),"duplicate native images")
        first=next((r for r in rows if r["propellers"][3]["tipRadii"]),None)
        if name=="antei-strike":
            check(first and all(not p["tipRadii"] for p in first["propellers"][:3]),"lost rotor isolation")
            check(sum(r<3.09 for r in first["propellers"][3]["tipRadii"])==1,"first chip")
            print("First separated tip at",first["tick"],"remaining radii",first["propellers"][3]["tipRadii"])
        else:
            check(first is None,"undamaged flight lost blade")
            for a,b in zip(rows,rows[1:]):
                for prior,now in zip(a["propellers"],b["propellers"]):
                    advance=math.remainder(now["phase"]-prior["phase"],math.tau)
                    check(abs(advance+math.pi*now["rpm"]/30/480)<.0002,"phase differs from shaft")
        print(name,len(hashes),"distinct frames")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--series",help="Optional native trial capture directory name")
    args=parser.parse_args()
    geometry()
    if args.series:recording(args.series)
