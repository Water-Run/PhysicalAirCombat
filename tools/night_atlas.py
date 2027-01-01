# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake light density and road coverage from the same local city geometry.

The two channels are a display estimate. They are not measured luminance
or observations of individual households. Coordinates match the river atlas.
"""
from pathlib import Path
import json,struct,zlib
import numpy as np
from scipy.ndimage import gaussian_filter
import street_pages

CITY=Path(__file__).resolve().parents[1]/"data"/"city"
W,H=5120,5120
WEST,NORTH,LON_SPAN,LAT_SPAN=117.75,27.125,3.,3.

def raster(city,records,west,north,span_x,span_y,w_px,h_px,clearance):
    buildings=np.zeros((h_px,w_px),np.float32)
    network=np.zeros_like(buildings)
    for zone in records:
        key=zone["key"]
        with (city/(key+".blocks")).open("rb") as f:
            mark,n,lon,lat,east_scale,north_scale=struct.unpack("<4sI4d",f.read(40))
            if mark!=b"BL01":raise ValueError(key)
            blocks=np.fromfile(f,dtype="<f4").reshape(n,10)
        def add(grid,x,z,v):
            i=(lon-west+x/east_scale)*(w_px/span_x)
            j=(north-lat+z/north_scale)*(h_px/span_y)
            ok=(i>=0)&(i<w_px)&(j>=0)&(j<h_px)
            np.add.at(grid,(j[ok].astype(int),i[ok].astype(int)),v[ok])
        if clearance is not None:
            # A removed building or the underside of a pier emits no
            # window light. Road lighting uses the deck surface below.
            visible=blocks[:,9]<1.5
            visible[clearance.get(key,{}).get("skip",[])]=False
            blocks=blocks[visible]
        x,z,base,w,h,d,yaw,style,seed,mode=blocks.T
        facade=(w+d)*np.maximum(h,1.)*.00091
        use=np.where(style<1.5,1.,.34)
        add(buildings,x,z,np.minimum(facade,5.)*use*(.74+.42*np.mod(seed,1)))
        with street_pages.open_pages(city/(key+".roads")) as f:
            mark,count=struct.unpack("<4sI",f.read(8))
            if mark!=b"WL01":raise ValueError(key)
            for k in range(count):
                _,_,nv,ni,size,packed=struct.unpack("<iiIIII",f.read(24))
                raw=zlib.decompress(f.read(packed))
                assert len(raw)==size and nv%4==0
                xyz=np.frombuffer(raw,"<f4",nv*3).reshape(-1,4,3)
                width=np.frombuffer(raw,"<f4",nv*2,nv*32).reshape(-1,4,2)[:,0,0]
                mask=width>0
                if not np.any(mask):continue
                a=xyz[mask,:2].mean(axis=1)
                b=xyz[mask,2:].mean(axis=1)
                length=np.linalg.norm((b-a)[:,[0,2]],axis=1)
                mid=(a+b)*.5
                # Higher bits carry lane and direction tags for shading.
                add(network,mid[:,0],mid[:,2],length*np.mod(width[mask],64.)/1920.)
    # Retain individual luminous clusters close to the camera. Mipmaps
    # preserve integrated coverage when the building geometry is culled.
    glow=gaussian_filter(buildings,.92)*.48+gaussian_filter(buildings,2.9)*.24+buildings*.28
    image=np.stack((1.-np.exp(-glow),1.-np.exp(-network*1.8)),axis=2)
    return np.rint(255.*image).astype(np.uint8)

def generate(city=CITY):
    records=json.loads((city/"districts.json").read_text("utf-8"))
    pixels=raster(city,records,WEST,NORTH,LON_SPAN,LAT_SPAN,W,H,None)
    out=city/"night.atlas"
    out.write_bytes(b"NL01"+struct.pack("<II",W,H)+zlib.compress(pixels.tobytes(),8))
    print(len(pixels.nonzero()[0]),"lit samples",out.stat().st_size,"bytes")

def generate_pages(city=CITY, out=CITY):
    from strait_pages import Pages, WEST, SOUTH, WIDTH, HEIGHT
    records=json.loads((city/"districts.json").read_text("utf8"))
    clearance=json.loads((city/"rail-clearance.json").read_text("utf8"))
    # The detached station box no longer lights up the ground above it.
    from rail_building_levels import hidden
    for key,indices in hidden(city).items():
        clearance.setdefault(key,{}).setdefault("skip",[]).extend(indices)
    edge=1706
    pages=Pages(b"NL02",edge,2)
    # Halo exceeds the support of both Gaussian filters. A lamp beside
    # a degree line contributes to both images with the same kernel.
    pad=16
    size=edge+2*pad
    span=size/edge
    for j in range(HEIGHT):
        for i in range(WIDTH):
            x,y=WEST+i,SOUTH+j
            nearby=[r for r in records if abs(r["lon"]-x-.5)<.52+r["width"]/190000.
                    and abs(r["lat"]-y-.5)<.52+r["height"]/219000.]
            if not nearby:continue
            pixels=raster(city,nearby,x-pad/edge,y+1+pad/edge,span,span,size,size,clearance)
            pages.add(i,j,pixels[pad:-pad,pad:-pad])
            print(x,y,len(nearby),"districts",flush=True)
    if not any(pages.data):
        raise ValueError("No district illumination registered")
    pages.save(out/"night.atlas")

if __name__=="__main__":
    import argparse
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--legacy",action="store_true",help="write the single original bay texture")
    cli.add_argument("--output",type=Path,default=CITY)
    args=cli.parse_args()
    if args.legacy:generate()
    else:generate_pages(out=args.output)
