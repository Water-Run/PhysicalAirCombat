# SPDX-License-Identifier: GPL-3.0-or-later
"""Filter the ODbL transport and water masks into a single paged atlas."""
from pathlib import Path
import json
import struct
import zlib
import numpy as np
from scipy.ndimage import zoom,maximum_filter,gaussian_filter

REGION=Path(__file__).resolve().parents[1]/"data/city"
TILE=1280
def build(partial=False):
    entries=json.loads((REGION/"regions.json").read_text("utf8"))
    out=np.zeros((3*TILE,4*TILE,2),np.uint8)
    for i,entry in enumerate(entries):
        path=REGION/(entry["key"]+".sfc")
        if partial and not path.exists():continue
        data=path.read_bytes()
        _,w,h=struct.unpack("<4s2i",data[:12])
        raw=np.frombuffer(zlib.decompress(data[12:]),np.uint8).reshape(h,w,2)
        section=out[(i//4)*TILE:(i//4+1)*TILE,(i%4)*TILE:(i%4+1)*TILE]
        for k in range(2):
            mask=raw[:,:,k]
            if k==0:mask=maximum_filter(mask,(2,2))
            section[:,:,k]=zoom(gaussian_filter(mask,.58),[TILE/h,TILE/w],order=1)
    (REGION/"towns.grid").write_bytes(zlib.compress(out.tobytes(),6))

if __name__=='__main__':build()
