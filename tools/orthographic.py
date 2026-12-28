# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure clean, posed airframes directly, in metres, without a pinhole camera.

Usage after movement.gd:
  python tools/orthographic.py MiG-29A --out build/outline.json
  node tools/outline_chart.mjs build/outline.json build/overview.png
The optional baseline is a second bake root, including its original motion log.
No photographs or illustration files are read or distributed by this tool.
"""
import argparse
from pathlib import Path
import json
import numpy as np
from exterior_check import Exterior, ROOT


def project(model,axis,horizontal,vertical,bounds,pixels_per_m):
    """Cast parallel rays on a common metric grid, encode occupied scan lines."""
    x0,y0,x1,y1=bounds
    width,height=(round(pixels_per_m*n) for n in (x1-x0,y1-y0))
    x=x0+(np.arange(width)+.5)/pixels_per_m
    y=y1-(np.arange(height)+.5)/pixels_per_m
    direction=np.eye(3)[axis]
    result=[]
    # Bounded working set for large airliners.
    for i in range(0,height,32):
        yy=y[i:i+32]
        origins=np.zeros((len(yy),width,3),np.float32)
        origins[:,:,axis]=model.lo[axis]-1.
        origins[:,:,horizontal]=x
        origins[:,:,vertical]=yy[:,None]
        ids,_=model.cast(origins,direction)
        for line in ids>=0:
            changes=np.flatnonzero(np.diff(line,prepend=False,append=False))
            result.append(changes.tolist())
    return dict(bounds=bounds,width=width,height=height,lines=result)


def section(model,station,start,stop):
    # Keep the upper and lower *exterior* intercepts. Include the stowed gear
    # in both tests, even if the native renderer were to suppress it.
    probe=np.linspace(start,stop,600)
    sample=[]
    for sign in [1,-1]:
        points=np.column_stack((probe,np.full_like(probe,-sign*12.),np.full_like(probe,station)))
        ids,xyz=model.cast(points,[0,sign,0])
        sample.append([None if owner<0 else round(float(p[1]),4) for owner,p in zip(ids,xyz)])
    wheel=[]
    for k,v in model.vertices.items():
        if model.nodes[k]["part"]==15 and "wheel" in model.paths[k]:
            wheel.append(v)
    tire=np.concatenate(wheel)
    mid=(tire.min(0)+tire.max(0))*.5
    def sample_at(x):
        return int(round((x-start)/(stop-start)*(len(probe)-1)))
    return dict(station=station,left=start,right=stop,lower=sample[0],upper=sample[1],
                wheel=np.round(mid.astype(float),4).tolist(),
                tyre_extent=np.round(np.ptp(tire,axis=0).astype(float),4).tolist(),
                ordinates={str(x):sample[0][sample_at(x)] for x in [1.5,1.7,1.9,2.1,2.3]})


def overlap(grid, points, ppm):
    """Even-odd scan conversion of the reference polygon on the same grid.

    The reference is sampled by hand and may describe a related variant.
    Do not translate, rescale or remove appendages before scoring.
    """
    x0,_,_,y1=grid["bounds"]
    width=grid["width"]
    overlap=union=extra=missing=0
    edges=list(zip(points,points[1:]+points[:1]))
    for row,line in enumerate(grid["lines"]):
        y=y1-(row+.5)/ppm
        hits=sorted(ax+(y-ay)*(bx-ax)/(by-ay) for (ax,ay),(bx,by) in edges
                    if (ay>y)!=(by>y))
        mask=np.zeros(width,np.uint8)
        reference=[max(0,min(width,int(np.ceil((x-x0)*ppm-.5)))) for x in hits]
        for bit,spans in ((1,line),(2,reference)):
            for a,b in zip(spans[::2],spans[1::2]):
                mask[a:b]|=bit
        union+=np.count_nonzero(mask)
        extra+=np.count_nonzero(mask==1)
        missing+=np.count_nonzero(mask==2)
        overlap+=np.count_nonzero(mask==3)
    if not union:
        raise ValueError("empty projection")
    return {"iou":round(float(overlap)/float(union),5),"excess_m2":round(float(extra)/ppm**2,4),
            "missing_m2":round(float(missing)/ppm**2,4)}


def survey(model,entry):
    out={}
    for view,v in entry["views"].items():
        out[view]=project(model,*v["xyz"],v["bounds"],entry["ppm"])
        if v.get("reference"):
            out[view]["agreement"]=overlap(out[view],v["reference"],entry["ppm"])
    if "section" in entry:
        out["section"]=section(model,*entry["section"])
    return out


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("id")
    ap.add_argument("--root",type=Path,default=ROOT)
    ap.add_argument("--out",type=Path,required=True)
    ap.add_argument("--baseline",type=Path)
    opts=ap.parse_args()
    fixture=Path(__file__).resolve().parent/"projections"/(opts.id+".json")
    if not fixture.is_file():ap.error("No independent station survey for "+opts.id)
    entry=json.loads(fixture.read_text(encoding="utf8"))
    model=Exterior(opts.root,opts.id,phase="bare")
    result=dict(id=opts.id,frame=model.frame,reference=entry,sample=survey(model,entry))
    if opts.baseline:
        result["baseline"]=survey(Exterior(opts.baseline,opts.id,phase="bare"),entry)
    opts.out.parent.mkdir(parents=True,exist_ok=True)
    opts.out.write_text(json.dumps(result,separators=(",",":"),allow_nan=False),encoding="utf8")
    for name in ["baseline","sample"]:
        if name not in result:
            continue
        for view in entry["views"]:
            if "agreement" in result[name][view]:
                print(opts.id,name,view,result[name][view]["agreement"])
        if "section" in result[name]:
            row=result[name]["section"]
            print(opts.id,name,"axle envelope centre",row["wheel"],"lower ordinate m",row["ordinates"])


if __name__=="__main__":main()
