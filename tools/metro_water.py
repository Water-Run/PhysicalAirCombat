# SPDX-License-Identifier: GPL-3.0-or-later
"""One continuous municipal water mask. No change of data on district boundaries."""
import json
import struct
import zlib
import numpy as np
from rasterio.features import rasterize
from rasterio.transform import from_bounds
from shapely.geometry import LineString
from metro_source import STAGE,admin_area
from city import OUTPUT,polygon
import shapely

WEST,SOUTH,EAST,NORTH=117.75,24.125,120.75,27.125
STEP=6144
W,H=int((EAST-WEST)*STEP),int((NORTH-SOUTH)*STEP)
def bake(extra=None):
    if extra is None:
        regions=json.loads((OUTPUT/"regions.json").read_text("utf8"))
        extended=any(r["key"]=="xiamen" for r in regions)
        extra=[STAGE.parent/name/"public.jsonl" for name in ("bay","kinmen")] if extended else []
    zone=admin_area()
    print("Registry",zone.bounds,flush=True)
    (STAGE/"boundary.geojson").write_text(shapely.to_geojson(zone),encoding="utf8")
    shapes=[]
    for path in [STAGE/"public.jsonl",*extra]:
        with path.open(encoding="utf8") as input_file:
            for line in input_file:
                if not line.startswith(('["water"', '["line_water"')):continue
                tag,pts,extra,*rest=json.loads(line)
                p=polygon(pts,extra) if tag=="water" else LineString(pts).buffer(extra/213000.,quad_segs=2)
                if not p.is_empty:shapes.append((p,1))
    transform=from_bounds(WEST,SOUTH,EAST,NORTH,W,H)
    bitmap=rasterize(shapes,out_shape=(H,W),transform=transform,dtype="uint8")
    def sample(lon,lat):
        return int(bitmap[int((NORTH-lat)*STEP),int((lon-WEST)*STEP)])
    # Store the full binary mask as a bit grid for constant-time physics
    # queries. A filtered, streamed mip is used outside the detailed towns.
    encoded=np.packbits(bitmap,axis=1,bitorder="little")
    (OUTPUT/"metro.water").write_bytes(struct.pack("<4sII3d",b"WT01",W,H,WEST,NORTH,STEP)+encoded.tobytes())
    atlas=(bitmap[0::2,0::2]+bitmap[1::2,0::2]+bitmap[0::2,1::2]+bitmap[1::2,1::2])*63
    (OUTPUT/"metro.grid").write_bytes(zlib.compress(atlas.tobytes(),7))
    print("Water",len(shapes),bitmap.sum(),"cells",W,H,"wet km2",round(bitmap.sum()*110.8*100./STEP**2,1))
    for lat in [25.91,25.93,25.946,25.952,25.96,25.97,25.985,26.0]:
        print(lat,"".join("W" if sample(lon,lat) else "." for lon in np.arange(119.125,119.275,.002)))
if __name__=="__main__":bake()
