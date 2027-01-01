# SPDX-License-Identifier: GPL-3.0-or-later
"""Stage roads for the outer municipal sectors without replacing the inner cities.

Recompute cross-province paths using the complete network. Preserve the
fitted bridge, rail and tunnel edits in older sectors. A changed number
of panels or fittings in a retained sector aborts staging for review.
"""
import argparse
import json
import shutil
import struct
import zlib
import street_pages
from collections import Counter

import outer_municipal as towns
import metro_batches
import transport_bake as transport
from road_furniture import Reservations,fittings,rail_index
from road_network import Owners,STAGE,SPOOLS,FORMAT
from strait_pages import CITY
from map_edges import AREA

OUT=transport.OUTPUT


def catalog():
    rows={row["key"]:row for row in towns.registry()}
    for spec in towns.stage():
        key=spec["key"]
        rows[key]=json.loads((towns.OUT/(key+".done")).read_text("utf8"))["region"]
    return list(rows.values())


def cook(shard=0,count=1):
    if not 0<=shard<count:raise ValueError("Invalid shard")
    OUT.mkdir(parents=True,exist_ok=True)
    metro_batches.ROOT=OUT
    owners=Owners(catalog())
    source=towns.REGIONS
    reservations=Reservations([towns.public(s) for s in source])
    rails=rail_index()
    pieces,stats=fittings(owners,reservations)
    print("Transit",dict(stats),flush=True)
    selected={row["key"] for row in towns.stage()}
    for i,row in enumerate(owners.records):
        key=row["key"]
        if key not in selected or i%count!=shard:continue
        item=transport.district(row,reservations,rails,pieces[i],source=towns.OUT)
        print(i,key,item["stats"]["total_segments"],"panels",flush=True)


def report():
    """Count both retained and regenerated scene volumes from their files.

    The set of collapsed tunnel entrances is tracked separately. Each
    removed portal in tunnel-junctions.json keeps its seven retired blocks
    indexed for compatibility; map figures here count the raw package.
    """
    import numpy as np
    selected={row["key"] for row in towns.stage()}
    registry=[]
    section_count=0
    profile=json.loads((STAGE/"controls.json").read_text("utf8"))
    counters=Counter(profile["stats"])
    seams=json.loads((STAGE/"seams.json").read_text("utf8"))
    if seams.get("outside_segments",0) and not AREA:
        raise ValueError("Unowned road panels")
    counters.update(seams)
    expected=seams["bridge_segments"]+seams["flat_segments"]
    road_portals=rail_portals=platforms=0
    for row in catalog():
        key=row["key"]
        source=CITY
        if key in selected:
            item=json.loads((OUT/(key+".done")).read_text("utf8"))
            row=item["record"]
            source=OUT
        registry.append(row)
        size=(SPOOLS/(key+".bin")).stat().st_size
        if size%FORMAT.itemsize:raise ValueError("Misaligned road spool")
        section_count+=size//FORMAT.itemsize
        with (source/(key+".blocks")).open("rb") as stream:
            stream.seek(40)
            blocks=np.fromfile(stream,"<f4").reshape((-1,10))
            if len(blocks)!=row["boxes"]:raise ValueError("Stale block index "+key)
        fittings=blocks[blocks[:,9]==3]
        n=int((fittings[:,7]==6.).sum())
        if n%7:raise ValueError("Incomplete tunnel portal "+key)
        piers=fittings[(fittings[:,7]==6.) & (np.abs(fittings[:,3]-4.2)<.001)]
        rails=int((piers[:,4]>7.5).sum())//2
        rail_portals+=rails
        road_portals+=n//7-rails
        platforms+=int((fittings[:,7]==7.).sum())
        stats=json.loads((source/(key+".json")).read_text("utf8"))["stats"]
        counters["transport_fittings"]+=stats.get("transport_fittings",0)
        counters["deck_sections"]+=row["spans"]
        counters["piers"]+=stats.get("piers",0)
        counters["piers_omitted"]+=stats.get("piers_omitted",0)
        counters["housing_removed"]+=stats.get("transport_clearance",0)
        with street_pages.open_pages(source/(key+".roads")) as stream:
            magic,tiles=struct.unpack("<4sI",stream.read(8))
            if magic!=b"WL01":raise ValueError("Invalid roads "+key)
            for _ in range(tiles):
                _,_,nv,ni,raw,nbytes=struct.unpack("<ii4I",stream.read(24))
                payload=zlib.decompress(stream.read(nbytes))
                if len(payload)!=raw:raise ValueError("Bad road archive "+key)
                tags=np.frombuffer(payload,"<f4",nv*2,nv*32).reshape(-1,4,2)
                counters["total_segments"]+=int((tags[:,0,0]>0.).sum())
    if section_count!=expected:raise ValueError("Incomplete route spools")
    counters["excluded_segments"]=expected-counters["total_segments"]
    if counters["excluded_segments"]<0:raise ValueError("Duplicate road segments")
    counts=Owners(catalog())
    _,source_counts=fittings_at_ports(counts)
    counters["bus_platforms"]=platforms
    counters["raised_bus_platforms"]=source_counts["raised_bus_platforms"]
    counters["rail_portals"]=rail_portals
    counters["road_portals"]=road_portals
    transport.write_json(OUT/"districts.json",registry,1)
    transport.write_json(OUT/"transport.json",dict(sorted(counters.items())))
    print("Panels",section_count,"districts",len(registry),dict(counters),flush=True)


def fittings_at_ports(owners):
    return fittings(owners,Reservations([towns.public(s) for s in towns.REGIONS]))


def install():
    """Commit the verified generation of each sector, never its raw spool."""
    chosen=[s["key"] for s in towns.stage()]
    final=json.loads((OUT/"districts.json").read_text("utf8"))
    ids={r["key"] for r in final}
    if len(ids)!=len(final) or not set(chosen).issubset(ids):
        raise ValueError("Missing or duplicate sector")
    paths=[]
    for k in chosen:
        paths.extend(towns.OUT/(k+"."+ext) for ext in ("sfc","walls"))
        paths.extend(OUT/(k+"."+ext) for ext in transport.PRODUCTS)
    paths.extend([OUT/"districts.json",OUT/"transport.json"])
    for file in paths:
        if not 0<file.stat().st_size<100_000_000:
            raise ValueError("Empty or oversized layer "+file.name)
    for file in paths:
        target=CITY/file.name
        if not target.is_file() or file.read_bytes()!=target.read_bytes():
            shutil.copyfile(file,target)
    metro_batches.ROOT=CITY
    metro_batches.rebuild_far()
    print("Installed",len(chosen),"of",len(final),"sectors",flush=True)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--shard",type=int,nargs=2,default=(0,1))
    cli.add_argument("--report",action="store_true")
    cli.add_argument("--install",action="store_true")
    opts=cli.parse_args()
    if opts.report:report()
    elif opts.install:install()
    else:cook(*opts.shard)
