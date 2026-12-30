# SPDX-License-Identifier: GPL-3.0-or-later
"""Plot north-up passenger-airport surroundings from annual reflectance.

Not a survey of airport facilities. The 2021 annual median predates some
construction. Never add runway vectors, labels or artificial detail to
this image. Credit ESA WorldCover and Copernicus under CC BY 4.0.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
from math import cos, radians, sin
import json
from pathlib import Path

import numpy as np
from rasterio.io import MemoryFile
from scipy.ndimage import map_coordinates

from civic_geometry import ROOT, scales
from county_surface import image
from surface_data import CACHE

OUT = ROOT/"data/airfield-guide"
W,H = 896,504


def extent(fields):
    points=[]
    for f in fields:
        east,north=scales(f["lat"])
        a=radians(f["heading"])
        points += [(f["lon"],f["lat"]),
                   (f["lon"]+f["length"]*sin(a)/east,f["lat"]+f["length"]*cos(a)/north)]
    lon,lat=np.mean(points,axis=0)
    east,north=scales(lat)
    span=max(3150.,np.ptp(np.asarray(points)[:,0])*east*1.64,
             np.ptp(np.asarray(points)[:,1])*north*2.34)
    code=fields[0]["id"]
    # Shift the geographic window away from blank ocean margins in the
    # source mosaic. The strip endpoints must remain visible throughout.
    span={"ZGSZ":7890.,"RCYU":5450.}.get(code,span)
    shift={"ZGSZ":-1030.,"ZSFZ":-1260.,"RCGI":184.,"TZGA":276.,"RCYU":-1625.}
    lon+=shift.get(code,0.)/east
    for f in fields:
        theta=radians(f["heading"])
        for along in (0.,f["length"]):
            dx=(f["lon"]-lon)*east+sin(theta)*along
            dy=(f["lat"]-lat)*north+cos(theta)*along
            if max(abs(dx),abs(dy)*W/H)>=.493*span:
                raise ValueError("Runway outside airport frame "+code)
    return float(lon),float(lat),float(span)


def plot(fields,out,overview=False,*,fill_gaps=False):
    code=fields[0]["id"]
    lon,lat,span=extent(fields)
    east,north=scales(lat)
    x=lon+((np.arange(W)+.5)-.5*W)*span/W/east
    y=lat+(.5*H-(np.arange(H)+.5))*span/W/north
    data=np.zeros((3,H,W),np.float32)
    sources=[]
    replaced=missing=0
    # Existing historical training scenery uses the installed overview.
    # The remaining images show the public passenger sites in the annual
    # median composite. The visible area is in metres, not angular units.
    scale=1500 if overview or code=="YIXU" else 12000
    for a in np.unique(np.floor(x).astype(int)):
        for b in np.unique(np.floor(y).astype(int)):
            key=f"N{b:02}E{a:03}"
            cols=np.flatnonzero((x>=a)&(x<a+1))
            rows=np.flatnonzero((y>=b)&(y<b+1))
            c=(x[cols]-a)*scale-.5
            r=(1.-y[rows]+b)*scale-.5
            if scale==1500:
                samples=np.load(CACHE/(key+".npy"),allow_pickle=False).transpose(1,2,0)
                i=j=0
            else:
                i,j=max(0,int(r.min())-1),max(0,int(c.min())-1)
                end_y,end_x=min(scale,int(r.max())+3),min(scale,int(c.max())+3)
                samples=image(b,a,i,end_y,j,end_x,workers=1)
                # The annual median can mask bright roofs, clouds or
                # glint. Where all four bands are zero, take data from
                # the identical 2020 grid cell if it has an observation.
                empty=np.max(samples,axis=2)==0
                missing+=int(empty.sum())
                if fill_gaps and empty.any():
                    prior=image(b,a,i,end_y,j,end_x,workers=1,year=2020)
                    valid=empty&(np.max(prior,axis=2)>0)
                    samples[valid]=prior[valid]
                    replaced+=int(valid.sum())
            grid=np.meshgrid(r-i,c-j,indexing="ij")
            for k in range(3):
                data[k,rows[0]:rows[-1]+1,cols[0]:cols[-1]+1]=map_coordinates(
                    samples[:,:,k],grid,order=1,mode="nearest")
            sources.append(key)
    # Standard RGB rendering of unsigned reflectance in units of .0001.
    # No generative reconstruction and no inference from the scene model.
    rgb=np.clip(np.sqrt(np.maximum(0.,data*.0001-.008)*2.27)*255.,0.,255.).astype("u1")
    if (data==0).all(axis=0).mean()>.36 or np.std(rgb)<3.:
        raise ValueError("Incomplete optical coverage "+code)
    with MemoryFile() as dst:
        with dst.open(driver="JPEG",width=W,height=H,count=3,dtype="uint8",quality=95) as writer:
            writer.write(rgb)
        (out/(code+"-satellite.jpg")).write_bytes(dst.read())
    print(code,sources,scale,round(span),"empty",missing,"2020",replaced,flush=True)


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out",type=Path,default=OUT)
    parser.add_argument("--missing",action="store_true")
    parser.add_argument("--overview",action="store_true")
    parser.add_argument("--fill-gaps",action="store_true",help="Use 2020 only in cells blank across all bands")
    parser.add_argument("sites",nargs="*")
    args=parser.parse_args()
    args.out.mkdir(exist_ok=True,parents=True)
    groups=defaultdict(list)
    for runway in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
        groups[runway["id"]].append(runway)
    failed=[]
    for name in args.sites or groups.keys():
        if args.missing and (args.out/(name+"-satellite.jpg")).exists():continue
        try:
            plot(groups[name],args.out,args.overview,fill_gaps=args.fill_gaps)
        except (OSError,ValueError) as error:
            print(name,error,flush=True)
            failed.append(name)
    if failed:raise SystemExit("No image for "+", ".join(failed))
