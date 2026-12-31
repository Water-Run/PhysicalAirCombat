# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake a reviewed, whole-network road graph into the existing district format.

Source parcels, measured facades and the public surface rasters stay intact.
Re-index the remaining housing and all bridge/tunnel/transit fittings together.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import shutil
import struct

import numpy as np
import shards
import shapely

import filter_estates
import metro_batches
import night_atlas
import railways
from road_furniture import Owners, Reservations, fittings, rail_index, support_clearance
from road_network import ELEVATED, FORMAT, START, SUPPORT, SPOOLS
from road_surface import convert, write, heights
from strait_pages import CITY
from transport_source import STAGE, SX, SZ, BUS

OUTPUT=STAGE/"ready"
PRODUCTS=("blocks","cells","spans","json","roads")


def write_json(file, obj, indent=2):
    file.write_text(json.dumps(obj,indent=indent,ensure_ascii=False)+"\n",encoding="utf8",newline="\n")


def positions(pieces, origin):
    if not pieces:return np.empty((0,10),dtype="<f4")
    lon,lat,east,north=origin
    local=np.array(pieces,dtype=np.float64)
    local[:,0]=(local[:,0]-(lon-119.)*SX)*east/SX
    local[:,1]=(local[:,1]-(26.-lat)*SZ)*north/SZ
    return local.astype("<f4")


def rectangles(blocks):
    x,z,_,w,_,depth,yaw=blocks[:,:7].T
    dx=w[:,None]*np.array([-.5,.5,.5,-.5])
    dz=depth[:,None]*np.array([-.5,-.5,.5,.5])
    c,s=np.cos(yaw[:,None]),np.sin(yaw[:,None])
    return shapely.polygons(np.stack([x[:,None]+c*dx+s*dz,z[:,None]-s*dx+c*dz],axis=2))


def clear_housing(rows,buildings,fixtures,origin,report):
    """Only remove synthetic housing intersecting an actual traffic volume."""
    ids=np.flatnonzero(buildings[:,9]==1)
    if not len(ids):return buildings
    homes=buildings[ids]
    polygons=rectangles(homes)
    conflict=np.zeros(len(ids),bool)
    if len(rows):
        lines=shapely.linestrings(rows["xy"].reshape(-1,2,2))
        tree=shapely.STRtree(lines)
        a,b=tree.query(polygons,predicate="dwithin",distance=16.5)
        if len(a):
            overlap=shapely.distance(polygons[a],lines[b])<rows["width"][b]*.5+.32
            overlap&=homes[a,2]+homes[a,4]+2.45>rows["height"][b].min(axis=1)-1.09
            conflict[a[overlap]]=True
    if len(fixtures):
        a,b=shapely.STRtree(rectangles(fixtures)).query(polygons,predicate="intersects")
        conflict[a[homes[a,2]+homes[a,4]+2.45>fixtures[b,2]]]=True
    if not conflict.any():return buildings
    removed=homes[conflict]
    census={}
    checked=filter_estates.refine(removed.copy(),*origin,census)
    if not np.array_equal(removed,checked):raise ValueError("Housing source differs from settlement census")
    for name,n in census.items():
        report["settlements"][name]=report["settlements"].get(name,0)-n
        if report["settlements"][name]<0:raise ValueError("Invalid settlement count")
    stats=report["stats"]
    stats["infill"]-=len(removed)
    stats["transport_clearance"]=stats.get("transport_clearance",0)+len(removed)
    return np.delete(buildings,ids[conflict],axis=0)


def district(record, reserves, rails, pieces, *, source=CITY):
    key=record["key"]
    base=OUTPUT/key
    raw=(SPOOLS/(key+".bin")).read_bytes()
    fingerprint=hashlib.sha256(raw+json.dumps(pieces).encode("utf8")).hexdigest()
    done=base.with_suffix(".done")
    if done.is_file():
        saved=json.loads(done.read_text("utf8"))
        if saved["source"]==fingerprint and all(base.with_suffix("."+suffix).is_file() for suffix in PRODUCTS):
            return saved
    incoming=np.frombuffer(raw,FORMAT)
    selection=reserves.available(incoming["xy"])
    rows=incoming[selection]
    with (source/(key+".blocks")).open("rb") as stream:
        tag,count,*origin=struct.unpack("<4sI4d",stream.read(40))
        if tag!=b"BL01" or count!=record["boxes"]:raise ValueError(key)
        blocks=np.fromfile(stream,"<f4",10*count).reshape(count,10)
    buildings=blocks[blocks[:,9]<2.]
    report=json.loads((source/(key+".json")).read_text("utf8"))
    stats=report["stats"]
    # Ground and raised rows already have a single physical owner. Check
    # pier candidates in the common frame before converting to district axes.
    elevated=(rows["code"]&ELEVATED)!=0
    rows["height"][~elevated]=rows["ground"][~elevated]=heights(rows["xy"][~elevated].reshape(-1,2,2))
    original=(rows["code"]&SUPPORT)!=0
    clear=support_clearance(rows,original,rails)
    rows["code"][original & ~clear]&=np.uint32(0xffffffff^SUPPORT)
    convert(rows,origin)
    extra=positions(pieces,origin)
    buildings=clear_housing(rows,buildings,extra,origin,report)
    bridge=write(rows,base)
    combined=np.concatenate([buildings,bridge,extra])
    if len(combined)>2_000_000 or not np.isfinite(combined).all():raise ValueError(key)
    with base.with_suffix(".blocks").open("wb") as stream:
        stream.write(struct.pack("<4sI4d",tag,len(combined),*origin))
        stream.write(combined.tobytes())
    spans=metro_batches.compile_tile(key)
    length=np.diff(rows["arc"].astype(float),axis=1).ravel()
    lanes=(rows["code"]&3)==BUS
    stats.update({"road_m":round(float(length[~elevated].sum()),2),
                  "bridge_m":round(float(length[elevated].sum()),2),
                  "decks":len(spans),"piers":int(clear.sum()),
                  "bridge_runs":int(np.count_nonzero(elevated & ((rows["code"]&START)!=0))),
                  "piers_omitted":int(original.sum()-clear.sum()),
                  "transport_fittings":len(extra),
                  "busway_m":round(float(length[lanes].sum()),2)})
    stats.pop("max_joint_error_mm",None)
    stats.pop("max_open_error_mm",None)
    write_json(base.with_suffix(".json"),report)
    entry=dict(record,boxes=len(combined),spans=len(spans),infill=stats["infill"])
    if len(spans)!=int((bridge[:,9]==2).sum()):raise ValueError(key)
    counters={"total_segments":len(rows),"excluded_segments":int((~selection).sum()),
              "deck_sections":len(spans),"piers":stats["piers"],"piers_omitted":stats["piers_omitted"],
              "housing_removed":stats.get("transport_clearance",0),"transport_fittings":len(extra)}
    saved={"source":fingerprint,"record":entry,"stats":counters}
    write_json(done,saved)
    return saved


def geometry(selected):
    OUTPUT.mkdir(parents=True,exist_ok=True)
    metro_batches.ROOT=OUTPUT
    owners=Owners()
    reserves=Reservations()
    rails=rail_index()
    pieces,stats=fittings(owners,reserves)
    print("Protection and transit",dict(stats),flush=True)
    registry=[]
    for i,row in enumerate(owners.records):
        if selected and row["key"] not in selected:continue
        result=district(row,reserves,rails,pieces[i])
        registry.append(result["record"])
        stats.update(result["stats"])
        if selected or i%15==0:print(i+1,row["key"],result["stats"],flush=True)
    if selected:return
    write_json(OUTPUT/"districts.json",registry,1)
    seams=json.loads((STAGE/"seams.json").read_text("utf8"))
    if seams.get("outside_segments",0):
        raise ValueError("Network extends beyond the installed municipal ownership")
    stats.update(seams)
    if stats["total_segments"]+stats["excluded_segments"]!=stats["flat_segments"]+stats["bridge_segments"]:
        raise ValueError("Lost road segments")
    write_json(OUTPUT/"transport.json",dict(sorted(stats.items())))
    shutil.copyfile(STAGE/"roads-map.rlm",OUTPUT/"roads-map.rlm")
    metro_batches.rebuild_far()
    print("Network",dict(stats),flush=True)


def indexes():
    # Restoring sorted block IDs after a geometry update is mandatory.
    # Clearances, station roofs and the light field use those record IDs.
    railways.generate([railways.SOURCE,railways.ISLAND],OUTPUT/"railways.rls",city=OUTPUT)
    night_atlas.generate_pages(OUTPUT,OUTPUT)


def install():
    registry=json.loads((OUTPUT/"districts.json").read_text("utf8"))
    files=["roads-map.rlm","transport.json","bridges.batches","railways.rls","railways.json",
           "railway-map.rlm","rail-clearance.json","night.atlas","districts.json"]
    for row in registry:
        files.extend(f"{row['key']}.{suffix}" for suffix in PRODUCTS)
    for name in files:
        if not 0<(OUTPUT/name).stat().st_size<100_000_000:raise ValueError(name)
    for name in files:
        src,dst=OUTPUT/name,CITY/name
        if name in shards.LAYERS and shards.book(CITY):
            # Compare with the installed shards rather than a missing file.
            if shards.digest(src.read_bytes())==shards.book(CITY)["layers"][name]["sha256"]:continue
        if not dst.is_file() or dst.read_bytes()!=src.read_bytes():
            shutil.copyfile(src,dst)
    shards.settle(CITY)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--geometry",action="store_true")
    cli.add_argument("--only",nargs="+",help="test named districts without changing the merged registry")
    cli.add_argument("--indexes",action="store_true")
    cli.add_argument("--install",action="store_true")
    args=cli.parse_args()
    if args.geometry:geometry(args.only)
    if args.indexes:indexes()
    if args.install:install()
