# SPDX-License-Identifier: GPL-3.0-or-later
"""Integral wing, root and fixed-installation vessels, in metres.

Draw and solve the right side once. The port assembly reverses the lateral
coordinate and winding. Numbering follows the panel list in the same order
in the generated table, the native shader and a recorded fuel sample.
"""
from functools import lru_cache
import json
import math
from pathlib import Path

import fuel_surface as fs

DATA=Path(__file__).resolve().parents[1]/"data"


@lru_cache(maxsize=1)
def plans():
    return json.loads((DATA/"tank-plans.json").read_text("utf8"))["aircraft"]


def connect(rings):
    count=len(rings[0])
    faces=[]
    for j in range(1,len(rings)):
        for i in range(count):
            a=j*count+i
            b=j*count+(i+1)%count
            faces.extend(((a-count,b-count,a),(a,b-count,b)))
    last=count*(len(rings)-1)
    # Close each section about its interior. Several adjacent samples of
    # a very thin trailing edge can be collinear after quantisation.
    start=len(rings)*count
    for i in range(count):
        other=(i+1)%count
        faces.extend(((start,other,i),(start+1,last+i,last+other)))
    return faces


def close(rings,goal,record):
    """Integrate the ruled piece between ribs, then make a small height
    correction for the discrete chord samples. Keep the mean camber line."""
    centers=[tuple(sum(q)/len(q) for q in zip(*row)) for row in (rings[0],rings[-1])]
    points=[p for row in rings for p in row]+centers
    faces=connect(rings)
    try:
        volume=fs.properties(points,faces)[0]
    except ValueError:
        faces=[(i,k,j) for i,j,k in faces]
        volume=fs.properties(points,faces)[0]
    size=goal/volume
    if not .91<=size<=1.064:
        raise ValueError(f"{record['name']}: check cross section, depth scale {size:g}")
    coords=[]
    for row in rings:
        base=.5*(min(p[1] for p in row)+max(p[1] for p in row))
        coords.extend((round(x*fs.SCALE),round((base+(y-base)*size)*fs.SCALE),round(z*fs.SCALE)) for x,y,z in row)
    coords.extend(tuple(round(q*fs.SCALE) for q in p) for p in centers)
    raw=dict(record,v=coords,f=faces)
    result=fs.unpack(raw)
    if abs(result["volume"]-goal)>max(goal*.004,.000001):
        raise ValueError(f"{record['name']}: insufficient mesh resolution")
    return dict(result,**{k:v for k,v in record.items() if k not in result},raw=raw)


def loft(ribs,box,lo,hi,role,label,part,index,kind="rib"):
    from fuel_tanks import bay_volume, between, profile, fullness
    # Leave the web material between two adjacent bays. It is not fuel.
    edge=min(.0025,(hi-lo)*.003)
    inside=lo+edge
    outside=hi-edge
    stations=[inside,*(r[0] for r in ribs if inside+.003<r[0]<outside-.003),outside]
    front,back=box["front"],box["back"]
    scale=box["depth_fraction"]/fullness(front,back)
    u=[front+(back-front)*i/16. for i in range(17)]
    rings=[]
    for x in stations:
        _,a,b,y,h=between(ribs,x)[:5]
        rings.append([(x,y+side*.5*h*scale*profile(q),a+q*(b-a))
                      for side,values in ((1,u),(-1,u[::-1])) for q in values])
    goal=bay_volume(ribs,dict(box,inner_m=lo,outer_m=hi))
    return close(rings,goal,dict(name=label,part=part,style=kind,circuit=role,bay=index,
                                  inner=lo,outer=hi,front=front,back=back))


def fixed_tank(ribs,fit):
    """The non-jettisonable wing pod has an independent closed fuel cell.
    Use its nacelle coordinates rather than the thickness of the wing."""
    from fuel_tanks import between
    x=fit["station"]
    _,a,b,y,_=between(ribs,x)[:5]
    z=a+fit["chord"]*(b-a)
    y+=fit["vertical"]
    sections=fit["stations"]
    gross=sum((d-a)*(b*b+b*e+e*e)*math.pi/3. for (a,b),(d,e) in zip(sections,sections[1:]))
    scale=math.sqrt(fit["litres"]*.001/gross)
    if scale>1.:
        raise ValueError("fixed tank exceeds its case")
    rings=[]
    for station,radius in sections:
        r=radius*scale
        rings.append([(x+math.cos(a)*r,y+math.sin(a)*r,z+station)
                      for a in (i*math.tau/32 for i in range(32))])
    return close(rings,fit["litres"]*.001,dict(name="EXT",part=6,style="fixed",circuit=0,bay=-1,
                 inner=x,outer=x,front=fit["chord"],back=fit["chord"]))


def build(key,plan,wing,root):
    options=plans()[key]
    return generate(key,json.dumps([plan["ribs"],plan["division"],plan["hinge"],wing,root,options],sort_keys=True))


@lru_cache(maxsize=32)
def generate(key,encoded):
    ribs,division,hinge,wing,root,options=json.loads(encoded)
    seam=ribs[division][0]
    out=[]
    for role,boxes in ((0,wing),(2,root)):
        if not boxes:continue
        counts=options.get("ribs",[5]) if role==0 else [2]
        first=min(b["inner_m"] for b in boxes)
        last=max(b["outer_m"] for b in boxes)
        if role==0 and "divisions" in options:
            groups=[first,*options["divisions"],last]
            if len(groups)!=len(counts)+1 or any(b<=a for a,b in zip(groups,groups[1:])):
                raise ValueError(key+": check rib groups")
        else:
            groups=[first+(last-first)*sum(counts[:i])/sum(counts) for i in range(len(counts)+1)]
        labels=options.get("wing_names",[]) if role==0 else ["ROOT"]
        stations={seam}
        for i,n in enumerate(counts):
            a,b=groups[i:i+2]
            stations.update(round(a+(b-a)*j/n,6) for j in range(n+1))
        for number,box in enumerate(boxes):
            a,b=box["inner_m"],box["outer_m"]
            limits=[a]+sorted(x for x in stations if a+.012<x<b-.012 and (x==seam or abs(x-seam)>.012))+[b]
            for lo,hi in zip(limits,limits[1:]):
                mid=.5*(lo+hi)
                group=next(i for i in range(len(counts)) if groups[i]<=mid<groups[i+1])
                label=labels[group] if group<len(labels) else str(group+1)
                label=box.get("group",label)
                index=number+(len(wing) if role==2 else 0)
                out.append(loft(ribs,box,lo,hi,role,label,4 if mid<seam else 6,index))
    if "fixed_pod" in options:out.append(fixed_tank(ribs,options["fixed_pod"]))
    if "flap" in options:
        box=options["flap"]
        if box["front"]<=hinge+.005 or box["outer_m"]>=seam:
            raise ValueError(key+": flap tank must follow the moving surface")
        out.append(loft(ribs,box,box["inner_m"],box["outer_m"],0,"FLAP",4,-1,"flap"))
    return out


def serialise(layouts):
    groups=[]
    for key,layout in layouts.items():
        if not layout["panels"]:continue
        parts=['  '+json.dumps(key)+': [']
        for item in layout["panels"]:
            data=dict(item["raw"],center=[round(q,7) for q in item["center"]])
            parts.append('    '+json.dumps(data,separators=(",",":"))+',')
        parts[-1]=parts[-1][:-1]
        parts.append('  ]')
        groups.append("\n".join(parts))
    return "{\n"+",\n".join(groups)+"\n}\n"
