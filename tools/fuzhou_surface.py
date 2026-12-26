# SPDX-License-Identifier: GPL-3.0-or-later
"""Native-detail terrain layer for downtown Fuzhou using 2021 ESA COGs."""
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from pathlib import Path
import math
import numpy as np
import tifffile
import rasterio
from rasterio.io import MemoryFile
from surface_data import segment,RGB,CACHE,OUT

SIZE=4096
WEST=2048
SOUTH=-1024
NORTH=SOUTH+SIZE


def tile(lat):
    key=f"N{lat}E119"
    path=CACHE/(key+"-city.npy")
    if path.exists():
        return np.load(path)
    url=RGB+key[:3]+"/ESA_WorldCover_10m_2021_v200_"+key+"_S2RGBNIR.tif"
    header=segment(url,0,65536)
    row=12000-NORTH if lat==26 else 0
    height=NORTH if lat==26 else -SOUTH
    rgb=np.empty((height,SIZE,4),dtype=np.uint16)
    with tifffile.TiffFile(BytesIO(header)) as t:
        p=t.pages[0]
        ts=p.tilewidth
        cols=math.ceil(p.imagewidth/ts)
        def read_cell(rc):
            r,c=rc
            i=r*cols+c
            start=p.dataoffsets[i]
            end=start+p.databytecounts[i]
            cell=CACHE/(key+"-city-"+str(i)+".bin")
            if not cell.is_file() or cell.stat().st_size!=end-start:
                block=bytearray()
                while start+len(block)<end:
                    pos=start+len(block)
                    block.extend(segment(url,pos,min(pos+2097152,end)))
                cell.write_bytes(block)
            data,_,_=p.decode(cell.read_bytes(),i)
            block=data[0]
            x=c*ts-WEST;y=r*ts-row
            a=max(0,y);b=min(height,y+ts)
            rgb[a:b,x:x+ts,:]=block[a-y:b-y,:]
            print(key,i,flush=True)
        cells=[(r,c) for r in range(row//ts,math.ceil((row+height)/ts)) for c in range(WEST//ts,(WEST+SIZE)//ts)]
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(read_cell,cells))
    np.save(path,rgb)
    return rgb


def main():
    bands=np.concatenate([tile(26),tile(25)],axis=0)
    colors=np.zeros((3,SIZE,SIZE),dtype="uint8")
    for j in range(0,SIZE,128):
        red,green,blue,nir=bands[j:j+128].transpose(2,0,1).astype("float32")*.0001
        veg=np.clip(((nir-red)/(nir+red+.0001)-.22)/.55,0.,1.)
        material=np.sqrt(np.maximum(0,np.stack((red*.89,green*.96,blue*.76))-.008)*1.49)
        material[0]*=1-.143*veg
        material[1]*=1+.052*veg
        material[2]*=1-.194*veg
        colors[:,j:j+128]=np.clip(material*255.,0.,238.).astype("uint8")
    with rasterio.Env(GDAL_PAM_ENABLED="NO"):
        with MemoryFile() as mem:
            with mem.open(driver="WEBP",count=3,dtype="uint8",width=SIZE,height=SIZE,quality=90) as f:
                f.write(colors)
            (OUT/"fuzhou.webp").write_bytes(mem.read())
    print("Fuzhou detail",119+WEST/12000,26+SOUTH/12000,SIZE/12000, (OUT/"fuzhou.webp").stat().st_size)
if __name__=="__main__":main()
