# SPDX-License-Identifier: GPL-3.0-or-later
"""Northern approach terrain for airfields close to the 29 N chart edge.

The survey is independent of the selectable chart. Each NB01 page starts
with the exact boundary of the ordinary grid. No new departures, roads or
navigation waypoints are inferred from this low-detail apron.
"""
import argparse
from hashlib import sha256
import struct
from pathlib import Path
import numpy as np
import bake_terrain as bt
import coast_water as coast
from civic_geometry import tile

ROWS=456  # 38 overview intervals (about 56 km)
STRIDE=bt.R//bt.L


def build(update):
    if bt.NORTH!=29 or bt.SOUTH!=21 or bt.WEST!=113 or bt.EAST!=125:
        raise ValueError("Expected the Heyuan/Strait chart")
    sources=[bt.fetch((lon,bt.NORTH)) for lon in range(bt.WEST,bt.EAST)]
    record="".join(f"{digest}  {path.name}\n" for path,digest in sources)
    manifest=bt.DEST/"approach.sha256"
    if update:
        manifest.write_text(record,"ascii",newline="\n")
    if manifest.read_text("ascii")!=record:
        raise ValueError("Unexpected source revision")
    # Use the existing, verified WorldCover components up to the
    # northern edge of the same three-degree source sheets.
    south,north=coast.SOUTH,coast.NORTH
    try:
        coast.SOUTH,coast.NORTH=north,north+1
        water=coast.sample(bt.CACHE)
    finally:
        coast.SOUTH,coast.NORTH=south,north
    num=len(sources)
    width=num*bt.L+1
    low=np.empty((ROWS//STRIDE,width),dtype="<i2")
    header=struct.pack("<4s6H",b"NB01",bt.WEST,bt.NORTH,num,ROWS,bt.R,bt.L)
    ends=[len(header)+4*(num+1)+low.nbytes]
    pages=[]
    previous=None
    for i,(file,digest) in enumerate(sources):
        lon=bt.WEST+i
        h=bt.grid(file,lon,bt.NORTH,ocean=water[:,i*bt.R:(i+1)*bt.R+1])
        h[0,:]=tile(bt.NORTH-1,lon)[-1,:]
        if previous is not None:
            h[:,0]=previous
        previous=h[:,-1].copy()
        h[ROWS+1:,:]=bt.SEA
        low[:,i*bt.L:(i+1)*bt.L+1]=h[STRIDE:ROWS+1:STRIDE,::STRIDE]
        pages.append(bt.encode(h))
        ends.append(ends[-1]+len(pages[-1]))
    blob=header+np.array(ends,dtype="<u4").tobytes()+low.tobytes()+b"".join(pages)
    return blob


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--update-hashes",action="store_true")
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    path=bt.DEST/"approach.band"
    blob=build(args.update_hashes)
    if args.check:
        if path.read_bytes()!=blob:raise SystemExit("Northern terrain is out of date")
    else:path.write_bytes(blob)
    print("NB01",len(blob),"bytes",sha256(blob).hexdigest())
