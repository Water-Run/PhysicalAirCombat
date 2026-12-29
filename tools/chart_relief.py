# SPDX-License-Identifier: GPL-3.0-or-later
"""One compact chart sample per 2×2 aircraft terrain intervals, south first.

The bottom 48 codes hold coastline coverage. The other codes represent
elevation above sea level on a square-root curve for a finer lowland scale.
"""
from pathlib import Path
import struct
import zlib
import numpy as np
from civic_geometry import tile,ATLAS


def build(dest):
    with ATLAS.open("rb") as f:
        magic,west,south,nx,ny,r,_=struct.unpack("<4s6H",f.read(16))
    assert magic==b"ACD1" and r%2==0
    # Apply the same SG01 nodes to both sides of a shared page edge.
    grades=ATLAS.parent.parent/"city/shore-grades.bin"
    if grades.exists():
        data=grades.read_bytes()
        signature,*params,count=struct.unpack_from("<4s5HI",data)
        if signature!=b"SG01" or params!=[west,south,nx,ny,r] or len(data)!=18+count*6:
            raise ValueError("Incompatible SG01 grades")
        fixes=np.frombuffer(data,dtype=[("id","<u4"),("old","i1"),("new","i1")],offset=18)
        gy,gx=np.divmod(fixes["id"].astype("i8"),nx*r+1)
    side=r//2
    pixels=np.empty((ny*side,nx*side),dtype=np.uint8)
    for y in range(ny):
        for x in range(nx):
            v=tile(south+y,west+x).astype(np.float32)
            if grades.exists():
                valid=(gx>=x*r)&(gx<=(x+1)*r)&(gy>=y*r)&(gy<=(y+1)*r)
                pos=(gy[valid]-y*r,gx[valid]-x*r)
                if not np.array_equal(v[pos],fixes["old"][valid]):
                    raise ValueError("SG01 base altitude mismatch")
                v[pos]=fixes["new"][valid]
            land=(v>-5.5).astype(np.float32)
            high=np.maximum(0,v)
            def mean(values):
                # Trapezoidal rule on the common 3x3 source grid for the cell.
                row=(values[:r:2]+2*values[1::2]+values[2::2])*.25
                return (row[:,:r:2]+2*row[:,1::2]+row[:,2::2])*.25
            sample=np.clip(48.*mean(land)+207.*np.sqrt(mean(high)/4225.),0,255)
            pixels[side*y:side*(y+1),side*x:side*(x+1)]=np.rint(sample)
    assert pixels.min()==0 and pixels.max()>230
    dest.write_bytes(struct.pack("<4sHH",b"AR01",pixels.shape[1],pixels.shape[0])+zlib.compress(pixels,6))
    print(dest.name,pixels.shape,dest.stat().st_size)


if __name__=="__main__":
    build(ATLAS.parent/"chart.relief")
