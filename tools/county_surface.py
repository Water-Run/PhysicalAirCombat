# SPDX-License-Identifier: GPL-3.0-or-later
"""Resample civil district surface reflectance into the runtime atlas."""
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from io import BytesIO
import json
import math
from pathlib import Path

import numpy as np
import tifffile
from rasterio.io import MemoryFile
from scipy.ndimage import map_coordinates
from surface_data import segment,RGB,CACHE,OUT

SIZE=1280
ROOT=Path(__file__).resolve().parents[1]
REGIONS=json.loads((ROOT/"data/city/regions.json").read_text("utf8"))

@lru_cache
def metadata(key,year=2021):
    edition={2020:"v100",2021:"v200"}[year]
    root=RGB.replace("/2021/","/%s/"%year)
    url=root+key[:3]+f"/ESA_WorldCover_10m_{year}_{edition}_"+key+"_S2RGBNIR.tif"
    record=CACHE/(key+("-2020" if year==2020 else "")+"-head.bin")
    if not record.exists():record.write_bytes(segment(url,0,65536))
    tif=tifffile.TiffFile(BytesIO(record.read_bytes()))
    return url,tif,tif.pages[0]


def image(lat,lon,a,b,c,d,*,workers=3,year=2021):
    key=f"N{lat}E{lon}"
    url,tif,page=metadata(key,year)
    tile=page.tilewidth
    cols=math.ceil(page.imagewidth/tile)
    assert page.imagewidth==12000 and tile==page.tilelength
    def block(ij):
        i,j=ij
        k=i*cols+j
        pos=page.dataoffsets[k]
        end=pos+page.databytecounts[k]
        f=CACHE/(key+("-2020" if year==2020 else "")+"-city-"+str(k)+".bin")
        if not f.is_file() or f.stat().st_size!=end-pos:
            data=bytearray()
            while pos+len(data)<end:
                at=pos+len(data)
                data.extend(segment(url,at,min(at+2097152,end)))
            f.write_bytes(data)
        return i*tile,j*tile,page.decode(f.read_bytes(),k)[0][0]
    cells=[(i,j) for i in range(a//tile,(b+tile-1)//tile) for j in range(c//tile,(d+tile-1)//tile)]
    result=np.zeros((b-a,d-c,4),np.uint16)
    with ThreadPoolExecutor(workers) as pool:
        for y,x,pixels in pool.map(block,cells):
            r=max(y,a);s=min(y+tile,b);u=max(x,c);v=min(x+tile,d)
            result[r-a:s-a,u-c:v-c,:]=pixels[r-y:s-y,u-x:v-x,:]
    return result


def district(region):
    lat,lon=region["lat"],region["lon"]
    angle=math.radians(lat)
    scale=6378137.*math.pi/180.
    q=1.-.00669437999014*math.sin(angle)**2
    east=scale*math.cos(angle)/q**.5
    north=scale*(1.-.00669437999014)/(q**1.5)
    f=(np.arange(SIZE)+.5)/SIZE-.5
    xs=lon+f*region["width"]/east
    ys=lat-f*region["height"]/north
    channels=np.zeros((4,SIZE,SIZE),np.float32)
    for y in range(math.floor(ys.min()),math.floor(ys.max())+1):
        for x in range(math.floor(xs.min()),math.floor(xs.max())+1):
            rr=np.nonzero((ys>=y)&(ys<y+1))[0];cc=np.nonzero((xs>=x)&(xs<x+1))[0]
            yy=(1.-ys[rr]+y)*12000.-.5;xx=(xs[cc]-x)*12000.-.5
            r0=max(0,int(yy.min())-1);r1=min(12000,int(yy.max())+3)
            c0=max(0,int(xx.min())-1);c1=min(12000,int(xx.max())+3)
            raw=image(y,x,r0,r1,c0,c1)
            grid=np.meshgrid(yy-r0,xx-c0,indexing='ij')
            for k in range(4):
                channels[k,rr[0]:rr[-1]+1,cc[0]:cc[-1]+1]=map_coordinates(raw[:,:,k],grid,order=1,mode="nearest")
    red,green,blue,nir=channels*.0001
    veg=np.clip(((nir-red)/(nir+red+.0001)-.22)/.55,0,1)
    v=np.sqrt(np.maximum(0,np.stack((red*.89,green*.96,blue*.76))-.008)*1.49)
    v[0]*=1-.143*veg
    v[1]*=1+.052*veg
    v[2]*=1-.194*veg
    return np.clip(v*255.,0.,238.).astype("uint8")


def main():
    rows=math.ceil(len(REGIONS)/4)
    atlas=np.zeros((3,SIZE*rows,SIZE*4),np.uint8)
    for i,region in enumerate(REGIONS):
        key=CACHE/(region['key']+f"-base-{SIZE}.npy")
        if not key.exists():np.save(key,district(region))
        atlas[:,i//4*SIZE:(i//4+1)*SIZE,i%4*SIZE:(i%4+1)*SIZE]=np.load(key)
        print(i+1,region['key'],flush=True)
    with MemoryFile() as mem:
        with mem.open(driver="WEBP",count=3,dtype="uint8",width=SIZE*4,height=SIZE*rows,quality=90) as f:
            f.write(atlas)
        (OUT/"towns.webp").write_bytes(mem.read())
    print("Wrote towns.webp",SIZE*4,"x",SIZE*rows,(OUT/"towns.webp").stat().st_size,"bytes",flush=True)
if __name__=="__main__":main()
