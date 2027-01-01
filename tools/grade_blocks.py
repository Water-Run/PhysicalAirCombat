# SPDX-License-Identifier: GPL-3.0-or-later
"""Re-evaluate lots whose local terrain changed when a runway was graded.

Run before the derived contact/transport indices are built. The floor of a
mapped building moves with its visible WL01 wall mesh. Height, plan, seed
and floor count stay intact. Estimated houses are re-tested against the
same terrain, slope and urban evidence as the original settlement cook.
"""
from collections import defaultdict, Counter
import json
import math
import struct
import zlib

import numpy as np
import street_pages

from civic_geometry import CITY, ROOT, surface
from civic_terminals import strip_index
import filter_estates
import metro_batches


def walls(path,offsets):
    pending=defaultdict(dict)
    for x,z,seed,dy in offsets:
        address=(math.floor(x/2000.),math.floor(z/2000.))
        layer=pending[address]
        if seed in layer:raise ValueError("Ambiguous building tag")
        layer[seed]=dy
    with street_pages.open_pages(path) as source:
        header=source.read(8)
        magic,count=struct.unpack("<4sI",header)
        if magic!=b"WL01":raise ValueError("Invalid facade archive")
        output=bytearray(header)
        for _ in range(count):
            i,j,nv,ni,size,packed=struct.unpack("<ii4I",source.read(24))
            block=source.read(packed)
            if (i,j) in pending:
                payload=bytearray(zlib.decompress(block))
                if len(payload)!=size or size!=40*nv+4*ni:
                    raise ValueError("Incomplete facade geometry")
                vertices=np.frombuffer(payload,"<f4",count=3*nv).reshape(-1,3)
                seeds=np.frombuffer(payload,"<f4",count=2*nv,offset=32*nv).reshape(-1,2)[:,1]
                for seed,dy in pending.pop((i,j)).items():
                    selection=seeds==seed
                    if not selection.any():raise ValueError("Missing facade in "+path.name)
                    vertices[selection,1]+=dy
                block=zlib.compress(payload,6)
            output.extend(struct.pack("<ii4I",i,j,nv,ni,size,len(block)))
            output.extend(block)
    if pending:raise ValueError("Missing wall page in "+path.name)
    street_pages.save(path,bytes(output))


def update(zone,near,counters):
    key=zone["key"]
    data=CITY/(key+".blocks")
    report=CITY/(key+".json")
    with data.open("rb") as source:
        tag,n,lon,lat,east,north=struct.unpack("<4sI4d",source.read(40))
        rows=np.fromfile(source,"<f4").reshape(n,10)
    if tag!=b"BL01" or n!=zone["boxes"]:raise ValueError("Mismatched blocks "+key)
    old=rows.copy()
    x,z,base,*_=rows.T
    footprint=np.zeros(n,dtype=bool)
    for field in near:
        a=math.radians(field["heading"])
        dx=x+(lon-field["lon"])*east
        dz=z+(field["lat"]-lat)*north
        u=dx*math.sin(a)-dz*math.cos(a)
        v=dx*math.cos(a)+dz*math.sin(a)
        footprint|=(np.abs(v)<1900.)&(u>-1200.)&(u<field["length"]+1200.)
    measured=[]
    for k in np.flatnonzero(footprint&(rows[:,9]<=1.)):
        level=surface(lat-float(z[k])/north,lon+float(x[k])/east)
        # Only re-seat a building on positive terrain. Marine and
        # tidal supports have their own shoreline review pass.
        if level<.2 or abs(level-base[k])<.11:continue
        dy=level-float(base[k])
        if rows[k,9]==0.:
            measured.append((float(x[k]),float(z[k]),float(rows[k,8]),dy))
            counters["walls"]+=1
        else:counters["lots"]+=1
        counters["largest_mm"]=max(counters["largest_mm"],round(abs(dy)*1000))
        rows[k,2]=level
    census={"model":filter_estates.MODEL}
    # The same deterministic acceptance predicate also removes houses
    # newly placed on a steep excavation or the edge of a filled channel.
    trimmed=filter_estates.refine(rows,lon,lat,east,north,census)
    if np.array_equal(trimmed,old):return
    meta=json.loads(report.read_text("utf8"))
    if measured:walls(CITY/(key+".walls"),measured)
    meta["settlements"]=census
    zone["boxes"]=len(trimmed)
    zone["infill"]=int(np.count_nonzero(trimmed[:,9]==1.))
    meta["stats"]["infill"]=zone["infill"]
    report.write_text(json.dumps(meta,indent=2)+"\n","utf8",newline="\n")
    data.write_bytes(struct.pack("<4sI4d",tag,len(trimmed),lon,lat,east,north)+trimmed.tobytes())
    if len(metro_batches.compile_tile(key))!=zone["spans"]:
        raise ValueError("Changed the number of road spans")
    counters["districts"]+=1
    counters["retired"]+=n-len(trimmed)
    print(key,len(measured),"facades",n-len(trimmed),"infill removed",flush=True)


def main():
    registry=CITY/"districts.json"
    zones=json.loads(registry.read_text("utf8"))
    nearby=strip_index()
    counts=Counter()
    for record in zones:
        if record["key"] in nearby:update(record,nearby[record["key"]],counts)
    registry.write_text(json.dumps(zones,ensure_ascii=False,indent=1)+"\n","utf8",newline="\n")
    print("Airport grades",dict(counts),flush=True)


if __name__=="__main__":
    main()
