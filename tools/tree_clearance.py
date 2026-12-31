# SPDX-License-Identifier: GPL-3.0-or-later
"""Keep generated trees out of the built footprints of the municipal archive.

This is a sparse visual exclusion mask, separate from the ground/contact
model. Building, road and rail data are © OpenStreetMap contributors, ODbL.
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
from road_corridors import GRID, PITCH, rails, roads
from strait_pages import WIDTH,HEIGHT,WEST,SOUTH,CITY,ROOT,Pages,Reader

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


def right_of_way(xz, width, margin=3.5):
    """Split chords before clipping to preserve diagonal tree lines.

    Distances are expressed in the common strait frame. Only surface
    segments from the final WL01/RR02 data may reserve a right of way.
    No buried itinerary is cleared above the tunnel.
    """
    xz = np.asarray(xz, dtype=float)
    if not len(xz):
        return np.empty((0,4))
    delta = xz[:,1]-xz[:,0]
    radius = np.broadcast_to(.5*np.asarray(width)+margin, (len(xz),))
    count = np.maximum(1, np.ceil(np.linalg.norm(delta, axis=1)/9.).astype(int))
    i = np.repeat(np.arange(len(xz)), count)
    t = np.arange(len(i)) - (np.cumsum(count)-count)[i]
    step = delta/count[:,None]
    mid = xz[i,0]+(t[:,None]+.5)*step[i]
    # The mask also receives half a texel of conservative padding from
    # bilinear filtering in woodland.gdshaderinc. Keeping each subdivision
    # shorter than a texel avoids boxing in whole diagonal bridge spans.
    half = radius[i,None]+np.abs(step[i])*.5
    centres = (mid/(GRID*[1.,-1.])+[119.-WEST,26.-SOUTH])*DIV
    span = half*DIV/GRID
    return np.column_stack((centres-span, centres+span))


def transport(registers):
    # Group short chords before vectorizing, but bound the temporary
    # arrays. Use actual street widths and railway gauges.
    lines, widths = [], []
    for record in registers:
        for coords, width, _, _ in roads(CITY,record["key"]):
            lines.append(coords)
            widths.append(width)
        if len(lines)>96:
            yield right_of_way(np.concatenate(lines),np.concatenate(widths))
            lines.clear()
            widths.clear()
    if lines:
        yield right_of_way(np.concatenate(lines),np.concatenate(widths))
    for coords, width, _ in rails(CITY):
        yield right_of_way(coords,width)
    # Cover the flared approach to every portal, including entrances
    # on minor streets which fall outside the coarse highway mask.
    with (CITY/"portals.batches").open("rb") as f:
        magic,n = struct.unpack("<4sI",f.read(8))
        if magic!=b"TP01":raise ValueError("Missing tunnel entrances")
        for _ in range(n):
            x,z,count = struct.unpack("<iiI",f.read(12))
            rows = np.fromfile(f,"<f4",count*16).reshape(count,16)
            centre = rows[:,[3,11]]+np.array([x+.5,z+.5])*PITCH
            axis = rows[:,[0,8]].astype(float)
            ends = np.stack((centre-34.*axis,centre+6.*axis),axis=1)
            yield right_of_way(ends,rows[:,12],6.)
        if f.read(1):raise ValueError("Trailing portal records")


def reserve(pieces, bounds):
    if not len(bounds):return
    for i in range(max(0,floor(bounds[:,0].min())),min(SX,floor(bounds[:,2].max())+1)):
        active = bounds[(bounds[:,0]<i+1)&(bounds[:,2]>=i)]
        if not len(active):continue
        for j in range(max(0,floor(active[:,1].min())),min(SY,floor(active[:,3].max())+1)):
            rows = active[(active[:,1]<j+1)&(active[:,3]>=j)]
            if len(rows):
                local = rows-[i,j,i,j]
                pieces[i,j].append(np.clip(np.floor(local*EDGE),0,EDGE-1).astype(np.int16))


def build(dst, only=None):
    """All pages, or the pages in only on top of the installed archive."""
    pages = Pages(b"TF01",EDGE,1,DIV)
    masks = cutouts()
    registers = json.loads((CITY/"districts.json").read_text("utf8"))
    if only:
        present = Reader(CITY/"tree-clearance.grid")
        pages.data = [present.data[a:b] for a,b in zip(present.offsets,present.offsets[1:])]
        for i,j in only:pages.data[j*pages.columns+i] = b""
        west,south = min(i for i,_ in only),min(j for _,j in only)
        east,north = max(i for i,_ in only)+1,max(j for _,j in only)+1
        # A mesh page can overhang its district by two kilometres.
        registers = [r for r in registers if
                     west-.1<(r["lon"]-WEST)*DIV+r["width"]/100000*DIV*.5 and (r["lon"]-WEST)*DIV-r["width"]/100000*DIV*.5<east+.1 and
                     south-.1<(r["lat"]-SOUTH)*DIV+r["height"]/110000*DIV*.5 and (r["lat"]-SOUTH)*DIV-r["height"]/110000*DIV*.5<north+.1]
    pieces = defaultdict(list)
    for record in registers:
        reserve(pieces,lots(record))
    for chunks in transport(registers):
        reserve(pieces,chunks)
    for i,j in sorted(set(masks)|set(pieces)):
        if only and (i,j) not in only:continue
        tile = np.zeros((EDGE,EDGE),np.uint8)
        if (i,j) in pieces:
            # Rectangle additions via the four corners of a difference
            # image. Unpopulated cells need no primitive-by-primitive rasterizer.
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
    cli.add_argument("--around",type=float,nargs=2,action="append",metavar=("LON","LAT"),help="rebuild only the pages within 0.05 degrees, may be repeated")
    args = cli.parse_args()
    if args.around:
        build(args.output,{(floor((lon+a-WEST)*DIV),floor((lat+b-SOUTH)*DIV)) for lon,lat in args.around for a in (-.05,.05) for b in (-.05,.05)})
    elif args.check:
        with tempfile.TemporaryDirectory() as folder:
            compare = Path(folder)/"tree-clearance.grid"
            build(compare)
            if compare.read_bytes()!=args.output.read_bytes():raise ValueError("Stale tree exclusions")
    else:build(args.output)


if __name__=="__main__":
    main()
