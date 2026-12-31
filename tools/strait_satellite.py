# SPDX-License-Identifier: GPL-3.0-or-later
"""Build the complete north-up offline navigation raster of the whole atlas.

Use the flight tiles for matching terrestrial colours. Their original black
mask denotes pixels omitted from the albedo calculation, including ocean.
A single co-registered NASA GIBS level covers all unmeasured pixels. See
data/surface/NOTICE.txt. The game never makes requests to a WMS server.
"""
from hashlib import sha256
from pathlib import Path
from urllib.request import urlopen
import warnings

import numpy as np
import rasterio as rio
from rasterio.enums import Resampling
from rasterio.windows import Window
from strait_pages import EAST, NORTH, SOUTH, WEST

ROOT=Path(__file__).resolve().parents[1]
COLUMNS,ROWS=EAST-WEST,NORTH-SOUTH
CACHE=ROOT/f"local/cache/strait-nasa-{WEST}.png"
SURFACE=ROOT/"data/surface"
WMS=("https://gibs.earthdata.nasa.gov/wms/epsg4326/best/wms.cgi?SERVICE=WMS&REQUEST=GetMap"
     "&VERSION=1.3.0&LAYERS=BlueMarble_ShadedRelief_Bathymetry&STYLES=&CRS=EPSG:4326"
     f"&BBOX={SOUTH},{WEST},{NORTH},{EAST}&WIDTH={240*COLUMNS}&HEIGHT={240*ROWS}&FORMAT=image/png")
EDGE=500

def compose():
    if not CACHE.exists():
        with urlopen(WMS,timeout=90) as stream:source=stream.read()
        if not source.startswith(b"\x89PNG"):raise ValueError("GIBS did not return the geographic raster")
        CACHE.parent.mkdir(parents=True,exist_ok=True)
        CACHE.write_bytes(source)
    print("GIBS source",sha256(CACHE.read_bytes()).hexdigest())
    backdrop=np.empty((3,EDGE*ROWS,EDGE*COLUMNS),dtype=np.uint8)
    tile_count=0
    no_data=set()
    with rio.open(CACHE) as world:
        if (world.width,world.height)!=(240*COLUMNS,240*ROWS):raise ValueError("unexpected GIBS grid")
        for j in range(ROWS):
            # Resample complete scanlines including oceans across 1° edges.
            rgb=world.read((1,2,3),window=Window(0,j*240,240*COLUMNS,240),
                           out_shape=(3,EDGE,COLUMNS*EDGE),resampling=Resampling.bilinear)
            rgb=(rgb.astype(np.float32)*.79+np.array([7,12,16])[:,None,None]).astype(np.uint8)
            for i in range(COLUMNS):
                name=SURFACE/f"N{NORTH-1-j:02d}E{WEST+i:03d}.webp"
                if not name.is_file():continue
                with rio.open(name) as tile:data=tile.read()
                if data.shape!=(3,1500,1500):raise ValueError(str(name))
                # Exclude compressed mask pixels *before* averaging. A
                # partially covered coastal sample blends by area fraction.
                weight=np.clip((data.max(axis=0).astype(np.float32)-19.)/29.,0.,1.)
                # Turbid coastal water can reflect more NIR than the
                # reflectance threshold. Use WorldCover's independent
                # shore, not the block boundary of the optical mosaic.
                x,y=WEST+i,NORTH-1-j
                mask=CACHE.parent/f"N{y-y%3}E{x-x%3}-map.npy"
                if not mask.exists():
                    no_data.add(name.name)
                    continue
                dx=x%3*1500
                dy=(2-y%3)*1500
                land_cover=np.load(mask,mmap_mode="r")[0,dy:dy+1500,dx:dx+1500]
                weight[(land_cover==0)|(land_cover==80)]=0.
                frac=weight.reshape(EDGE,3,EDGE,3).mean(axis=(1,3))
                dest=rgb[:,:,i*EDGE:(i+1)*EDGE]
                for channel in range(3):
                    land=(data[channel]*weight).reshape(EDGE,3,EDGE,3).mean(axis=(1,3))
                    dest[channel]=np.clip(land+dest[channel]*(1.-frac),0,255).astype(np.uint8)
                tile_count+=1
            backdrop[:,j*EDGE:(j+1)*EDGE]=rgb
    if no_data:raise ValueError(f"missing WorldCover {no_data}")
    if tile_count<52 or backdrop.max(axis=0).min()<8:raise ValueError("incomplete strait composite")
    print(tile_count,"land tiles over",COLUMNS*ROWS,"cells")
    return backdrop

def bake():
    warnings.filterwarnings("ignore",category=rio.errors.NotGeoreferencedWarning)
    with rio.Env(GDAL_PAM_ENABLED="NO",GDAL_CACHEMAX=32000000):
        rgb=compose()
        temp=CACHE.parent/f"strait-atlas-{WEST}.webp"
        with rio.open(temp,"w",driver="WEBP",width=rgb.shape[2],height=rgb.shape[1],
                      count=3,dtype="uint8",quality=90) as f:f.write(rgb)
        with rio.open(temp) as test:
            sample=test.read(out_shape=(3,100*ROWS,100*COLUMNS),resampling=Resampling.average)
            if sample.max(axis=0).min()<8:raise ValueError("black region in compressed atlas")
        dest=SURFACE/"strait.webp"
        dest.write_bytes(temp.read_bytes())
        manifest=SURFACE/"materials.sha256"
        rows=[s for s in manifest.read_text("utf8").splitlines() if not s.endswith("  "+dest.name)]
        rows.append(sha256(dest.read_bytes()).hexdigest()+"  "+dest.name)
        manifest.write_text("\n".join(sorted(rows,key=lambda s:s[66:]))+"\n","utf8",newline="\n")
        print(dest.name,dest.stat().st_size)

if __name__=="__main__":bake()
