# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake light density and road coverage from the same local city geometry.

The two channels are a display estimate. They are not measured luminance
or observations of individual households. Coordinates match the river atlas.
"""
from pathlib import Path
import json,struct,zlib
import numpy as np
from scipy.ndimage import gaussian_filter

CITY=Path(__file__).resolve().parents[1]/"data"/"city"
W,H=4096,3840
WEST,NORTH,LON_SPAN,LAT_SPAN=118.25,27.125,2.5,2.25

def generate(city=CITY):
    buildings=np.zeros((H,W),np.float32)
    network=np.zeros_like(buildings)
    for zone in json.loads((city/"districts.json").read_text("utf-8")):
        key=zone["key"]
        with (city/(key+".blocks")).open("rb") as f:
            mark,n,lon,lat,east,north=struct.unpack("<4sI4d",f.read(40))
            if mark!=b"BL01":raise ValueError(key)
            blocks=np.fromfile(f,dtype="<f4").reshape(n,10)
        def add(grid,x,z,v):
            i=(lon-WEST+x/east)*(W/LON_SPAN)
            j=(NORTH-lat+z/north)*(H/LAT_SPAN)
            ok=(i>=0)&(i<W)&(j>=0)&(j<H)
            np.add.at(grid,(j[ok].astype(int),i[ok].astype(int)),v[ok])
        x,z,base,w,h,d,yaw,style,seed,mode=blocks.T
        facade=(w+d)*np.maximum(h,1.)*.00091
        use=np.where(style<1.5,1.,.34)
        add(buildings,x,z,np.minimum(facade,5.)*use*(.74+.42*np.mod(seed,1)))
        with (city/(key+".roads")).open("rb") as f:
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
                add(network,mid[:,0],mid[:,2],length*np.minimum(width[mask],36.)/1920.)
    # Retain individual luminous clusters close to the camera. Mipmaps
    # preserve integrated coverage when the building geometry is culled.
    glow=gaussian_filter(buildings,.92)*.48+gaussian_filter(buildings,2.9)*.24+buildings*.28
    image=np.stack((1.-np.exp(-glow),1.-np.exp(-network*1.8)),axis=2)
    pixels=np.rint(255.*image).astype(np.uint8)
    out=city/"night.atlas"
    out.write_bytes(b"NL01"+struct.pack("<II",W,H)+zlib.compress(pixels.tobytes(),8))
    print(len(pixels.nonzero()[0]),"lit samples",out.stat().st_size,"bytes")
if __name__=="__main__":generate()
