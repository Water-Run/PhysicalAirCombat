# SPDX-License-Identifier: GPL-3.0-or-later
"""Keep generated trees out of the built footprints of the municipal archive.

This is a sparse visual exclusion mask, separate from the ground/contact
model. Building and rail data are © OpenStreetMap contributors, ODbL.
"""
import argparse
from collections import defaultdict
import json
from math import floor
from pathlib import Path
import struct
import tempfile

import numpy as np
import shapely as sp
from rasterio.features import rasterize
from rasterio.transform import from_bounds

from civic_geometry import scales
from strait_pages import WIDTH,HEIGHT,WEST,SOUTH,CITY,ROOT,Pages

DIV,EDGE = 8,1024
SX,SY = WIDTH*DIV,HEIGHT*DIV


def lots(record):
    with (CITY/(record["key"]+".blocks")).open("rb") as stream:
        magic,n,lon,lat,e,north = struct.unpack("<4sI4d",stream.read(40))
        if magic!=b"BL01" or n!=record["boxes"]:raise ValueError("Missing urban records")
        rows = np.fromfile(stream,"<f4").reshape(n,10)
    x,z,w,d,yaw = (rows[:,i].astype(float) for i in (0,1,3,5,6))
    c,s = np.abs(np.cos(yaw)),np.abs(np.sin(yaw))
    # Use a conservative radius around the estimated homes for side
    # wings, a courtyard and crown width, independent of housing.bin.
    margin = np.where(rows[:,9]==1.,14.,5.)
    dx,dz = (w*c+d*s)*.5+margin,(w*s+d*c)*.5+margin
    px,py = (lon-WEST)*DIV,(lat-SOUTH)*DIV
    return np.stack((px+(x-dx)*DIV/e,py-(z+dz)*DIV/north,
                     px+(x+dx)*DIV/e,py-(z-dz)*DIV/north),axis=1)


def cutouts():
    masks=defaultdict(list)
    def add(poly):
        a,b,c,d = poly.bounds
        for x in range(max(0,floor(a)),min(SX,floor(c)+1)):
            for y in range(max(0,floor(b)),min(SY,floor(d)+1)):
                masks[x,y].append((poly,255))
    for place in json.loads((CITY/"landmarks.json").read_text("utf8"))["sites"]:
        e,n = scales(place["lat"])
        for ring in place["clear"]:
            xy = np.asarray(ring)*[1./e,-1./n]+[place["lon"]-WEST,place["lat"]-SOUTH]
            add(sp.Polygon(xy*DIV).buffer(.000075*DIV,quad_segs=2))
    for field in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
        e,n = scales(field["lat"])
        angle = np.radians(field["heading"])
        dx = np.sin(angle)/e
        dy = np.cos(angle)/n
        origin = np.array([field["lon"]-WEST,field["lat"]-SOUTH])
        ends = np.asarray([-315.,field["length"]+315.])[:,None]*[dx,dy]+origin
        add(sp.LineString(ends*DIV).buffer(.0021*DIV,cap_style="square"))
    return masks


def build(dst):
    pages = Pages(b"TC01",EDGE,1,DIV)
    masks = cutouts()
    registers = json.loads((CITY/"districts.json").read_text("utf8"))
    pieces = defaultdict(list)
    for record in registers:
        bounds = lots(record)
        if not len(bounds):continue
        for i in range(max(0,floor(bounds[:,0].min())),min(SX,floor(bounds[:,2].max())+1)):
            for j in range(max(0,floor(bounds[:,1].min())),min(SY,floor(bounds[:,3].max())+1)):
                rows = bounds[(bounds[:,0]<i+1)&(bounds[:,2]>=i)&(bounds[:,1]<j+1)&(bounds[:,3]>=j)]
                if len(rows):
                    local = rows-[i,j,i,j]
                    pieces[i,j].append(np.clip(np.floor(local*EDGE),0,EDGE-1).astype(np.int16))
    for i,j in sorted(set(masks)|set(pieces)):
        tile = np.zeros((EDGE,EDGE),np.uint8)
        if (i,j) in pieces:
            # Rectangle additions via the four corners of a difference
            # image. The resulting atlas grows only where there are lots.
            x0,y0,x1,y1 = np.concatenate(pieces[i,j]).T
            sums = np.zeros((EDGE+1,EDGE+1),np.int32)
            for x,y,v in ((x0,y0,1),(x0,y1+1,-1),(x1+1,y0,-1),(x1+1,y1+1,1)):
                np.add.at(sums,(y,x),v)
            for axis in [1,0]:np.cumsum(sums,axis=axis,out=sums)
            tile[:] = (sums[:-1,:-1][::-1]>0)*255
        if (i,j) in masks:
            frame = from_bounds(i,j,i+1,j+1,EDGE,EDGE)
            rasterize(masks[i,j],out=tile,transform=frame,all_touched=True)
        pages.add(i,j,tile[:,:,None])
    pages.save(dst)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--output",type=Path,default=CITY/"tree-clearance.grid")
    cli.add_argument("--check",action="store_true")
    args = cli.parse_args()
    if args.check:
        with tempfile.TemporaryDirectory() as folder:
            compare = Path(folder)/"tree-clearance.grid"
            build(compare)
            if compare.read_bytes()!=args.output.read_bytes():raise ValueError("Stale tree exclusions")
    else:build(args.output)


if __name__=="__main__":
    main()
