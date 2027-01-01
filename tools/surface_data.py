# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake game material layers from public ESA WorldCover COG overview bands.

The input units are 0.0001 surface reflectance. Preserve the licence notice in
data/surface/NOTICE.txt when redistributing these derived layers. Map and flight
data do not share a licence. The simulation never contacts AWS during play.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import gzip
from pathlib import Path
from hashlib import sha256
import time
from io import BytesIO
from urllib.request import Request, urlopen
from urllib.error import HTTPError
import tifffile
import numpy as np
import rasterio as rio
from rasterio.enums import Resampling
from rasterio.io import MemoryFile
from strait_pages import EAST, NORTH, SOUTH, WEST

ROOT=Path(__file__).resolve().parents[1]
CACHE=ROOT/"local/cache"
OUT=ROOT/"data/surface"
RGB="https://esa-worldcover-s2.s3.eu-central-1.amazonaws.com/rgbnir/2021/"
COVER="https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/"
SIZE=1500
KEEP=False  # leave installed colour tiles as they are


def segment(url,start,end):
    """Read an exact COG range. Do not pass partial tiles to the decoder."""
    for attempt in range(6):
        try:
            request=Request(url,headers={"Range":f"bytes={start}-{end-1}"})
            with urlopen(request,timeout=52) as response:
                header=response.headers.get("Content-Range","")
                if not header.startswith(f"bytes {start}-{end-1}/"):
                    raise OSError("Unverified COG range "+header)
                b=response.read(end-start+1)
                if len(b)!=end-start:
                    raise OSError("Partial raster response")
                return b
        except HTTPError as e:
            if e.code==404:return None
            if attempt==5:raise
        except (OSError,TimeoutError):
            if attempt==5:raise
        time.sleep(.6*2**attempt)


def sample(url,path,layers,resolution):
    if path.exists():return np.load(path,allow_pickle=False)
    header=segment(url,0,65536)
    if header is None:return None
    with tifffile.TiffFile(BytesIO(header)) as t:
        page=next(page for page in t.pages if page.imagewidth==resolution)
        limit=max(o+n for o,n in zip(page.dataoffsets,page.databytecounts))
    if limit>40000000:raise ValueError("Unexpected overview size")
    partial=bytearray(header)
    while len(partial)<limit+4:
        block=segment(url,len(partial),min(limit+4,len(partial)+2*1024**2))
        partial.extend(block)
    with MemoryFile(bytes(partial)) as mem, mem.open() as src:
        if src.crs.to_epsg()!=4326 or src.count!=layers:
            raise ValueError("Unexpected coordinate system or layer count")
        array=src.read(out_shape=(layers,resolution,resolution),resampling=Resampling.nearest)
    np.save(path,array)
    return array


def geotiff_layer(start):
    lat,lon=start
    key=f"N{lat:02d}E{lon:03d}"
    url=COVER+"ESA_WorldCover_10m_2021_v200_"+key+"_Map.tif"
    return sample(url,CACHE/(key+"-map.npy"),1,4500)


def has_land(k):
    path=CACHE/(k+".hgt.gz")
    if not path.exists():return True
    h=np.frombuffer(gzip.decompress(path.read_bytes()),">i2").reshape(3601,3601)
    return h[::3,::3].max()>0


def build_tile(pair):
    lat,lon=pair
    key=f"N{lat:02d}E{lon:03d}"
    if not has_land(key):
        print(key,"ocean",flush=True)
        return
    dst=OUT/(key+".webp")
    if KEEP and dst.exists():return
    url=RGB+key[:3]+"/ESA_WorldCover_10m_2021_v200_"+key+"_S2RGBNIR.tif"
    rgb=sample(url,CACHE/(key+".npy"),4,SIZE)
    if rgb is None:
        print("unavailable",key,flush=True)
        return
    red,green,blue,nir=rgb.astype("float32")*.0001
    index=(nir-red)/(nir+red+.0001)
    # Vegetation and bare-soil responses influence the albedo. Discard
    # the marine radiances, which are handled by the ocean shader.
    veg=np.clip((index-.22)/.55,0,1)
    cols=np.stack((red*.89,green*.96,blue*.76))
    cols=np.maximum(cols-.008,0)
    cols=np.sqrt(cols*1.49)
    cols[0]*=(1-.143*veg)
    cols[1]*=(1+.052*veg)
    cols[2]*=(1-.194*veg)
    albedo=np.clip(cols*255.,2.,234.).astype("uint8")
    albedo[:,(nir<.021)|(rgb[0]==0)]=0
    with rio.Env(GDAL_PAM_ENABLED="NO"):
        with MemoryFile() as mem:
            with mem.open(driver="WEBP",count=3,dtype="uint8",width=SIZE,height=SIZE,
                          quality=82) as dstfile:
                dstfile.write(albedo)
            dst.write_bytes(mem.read())
    print(key,dst.stat().st_size,flush=True)


def build_cover(pair):
    lat,lon=pair
    data=geotiff_layer(pair)
    if data is None:return
    for y in range(max(SOUTH,lat),min(NORTH,lat+3)):
        for x in range(max(WEST,lon),min(EAST,lon+3)):
            row=(lat+2-y)*1500;col=(x-lon)*1500
            block=data[0,row:row+1500,col:col+1500]
            key=f"N{y:02}E{x:03}"
            # One classification per 1/300 degree. Urban density in low 5
            # bits, high bits separate trees, crop, water and other terrain.
            def count(cls):
                return (block==cls).reshape(300,5,300,5).sum(axis=(1,3))
            kinds=np.stack([count(cls) for cls in [10,40,50,80,30,20,60,90]])
            info=((kinds.argmax(axis=0)<<5)+kinds[2]).astype("uint8")
            (CACHE/(key+"-cover.bin")).write_bytes(info[::-1].tobytes())
    print("surface classes",lat,lon,flush=True)


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--jobs",type=int,default=4)
    cli.add_argument("--missing",action="store_true",help="only add colour tiles that are not installed")
    args=cli.parse_args()
    global KEEP
    KEEP=args.missing
    OUT.mkdir(parents=True,exist_ok=True)
    CACHE.mkdir(parents=True,exist_ok=True)
    sequence=[(n,e)for n in range(SOUTH,NORTH)for e in range(WEST,EAST)]
    important=[(24,118),(24,119),(23,118),(23,119),(24,121),(24,120),(23,121),(23,120)]
    with ThreadPoolExecutor(max_workers=min(6,args.jobs)) as workers:
        list(workers.map(build_tile,important))
        list(workers.map(build_cover,[(n,e)for n in range(SOUTH-SOUTH%3,NORTH,3)for e in range(WEST-WEST%3,EAST,3)]))
        list(workers.map(build_tile,[p for p in sequence if p not in important]))
    with (OUT/"classes.bin").open("wb") as stream:
        for lat,lon in sequence:
            file=CACHE/(f"N{lat:02d}E{lon:03d}-cover.bin")
            stream.write(file.read_bytes() if file.exists() else bytes([96])*90000)
    manifest=OUT/"materials.sha256"
    manifest.write_text("".join(sha256(f.read_bytes()).hexdigest()+"  "+f.name+"\n"
                        for f in sorted(OUT.iterdir()) if f.suffix in (".webp",".bin")),"utf8")
if __name__=="__main__":
    main()
