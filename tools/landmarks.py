# SPDX-License-Identifier: GPL-3.0-or-later
"""Cook regional landmark geometry and its exact replacement table.

Run from a clean checkout with python tools/landmarks.py --check.
Derived geodata retain the OpenStreetMap attribution and ODbL terms used
by the municipal archive. No live query, screen image or local GIS cache
is needed to regenerate the two files.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from math import floor
from pathlib import Path
import struct
import tempfile
import zlib

import numpy as np
import shapely as sp
import street_pages

import shards
from civic_geometry import CITY, Site, remember, scales
from civic_sites import catalogue, tree
from civic_clearance import planting, rectangles


def excluded_faces(code,rows,removed,folder=CITY):
    """Resolve measured mesh triangles once offline, never per draw call.

    A seed is unique inside a wall page, not necessarily in the whole
    region. Reject an ambiguous match and a stale source archive.
    """
    by_tile={}
    for i in removed:
        a=rows[i]
        if a[9]!=0:continue
        tile=(floor(float(a[0])/2000.),floor(float(a[1])/2000.))
        by_tile.setdefault(tile,set()).add(float(a[8]))
    if not by_tile:return {}
    runs={}
    encoded=street_pages.sizes(folder/f"{code}.walls")
    with street_pages.open_pages(folder/f"{code}.walls") as file:
        magic,count=struct.unpack('<4sI',file.read(8))
        if magic!=b'WL01':raise ValueError(code+' wall header')
        for _ in range(count):
            x,z,nv,ni,raw,size=struct.unpack('<ii4I',file.read(24))
            key=(x,z)
            if key not in by_tile:
                file.seek(size,1)
                continue
            payload=zlib.decompress(file.read(size))
            if len(payload)!=raw or raw!=40*nv+4*ni:
                raise ValueError(code+' wall sizes')
            flags=np.frombuffer(payload,dtype='<f4',offset=nv*32,count=nv*2).reshape(nv,2)[:,1]
            indices=np.frombuffer(payload,dtype='<u4',offset=nv*40,count=ni)
            requested=by_tile.pop(key)
            selected=np.isin(flags,np.asarray(list(requested),dtype='<f4'))
            if set(float(v) for v in np.unique(flags[selected]))!=requested:
                raise ValueError(f"Unmatched wall at {code} {key}")
            delete=selected[indices]
            if not np.all(delete[0::3]==delete[1::3]) or not np.all(delete[1::3]==delete[2::3]):
                raise ValueError("Mixed wall face")
            ends=np.flatnonzero(np.diff(np.r_[False,delete,False].astype('i1'))).tolist()
            if any(v%3 for v in ends):raise ValueError("Misaligned wall cut")
            # The game checks the size that its directory gives for the page.
            runs[f"{x},{z}"]=[nv,ni,encoded[key],ends]
    if by_tile:raise ValueError(f"{code} missing wall page {list(by_tile)}")
    return runs


def bridge_masks():
    # Bridge geometry is authored separately. Include the bases and
    # anchorages in the same visual and contact exclusion transaction.
    source=CITY/"bridge-markers.json"
    if not source.exists():return []
    rows=json.loads(source.read_text("utf8"))["sites"]
    result=[]
    for row in rows:
        if not row.get("clearance"):continue
        s=Site("bridge_"+row["key"],"",row["lat"],row["lon"],base=0.)
        for x,z,w,d,yaw in row["clearance"]:
            with s.at(x,0.,z,yaw):s.clearance(0,0,w,d)
        result.append(s)
    return result


def exclusion(sites):
    sites=[*sites,*bridge_masks()]
    for site in sites[:]:
        if not getattr(site,"open_ground",None):continue
        open_space=Site(site.key+"_park","",site.lat,site.lon,base=site.base)
        open_space.mask=site.open_ground
        open_space.only_infill=True
        sites.append(open_space)
    from civic_terminals import runway_exclusions, strip_index
    from rail_building_levels import hidden
    underground=hidden(CITY)
    strips=strip_index()
    districts=json.loads((CITY/"districts.json").read_text('utf8'))
    out={}
    # Some airport origins are a far runway end. A fixed 2.5 km radius
    # can miss the terminal or pier across a sector boundary.
    reach={s:max([2500.]+[max(abs(a) for a in mask.bounds)+220. for mask in s.mask])
           for s in sites if s.mask}
    for row in districts:
        key=row["key"]
        e,n=scales(row["lat"])
        near=[s for s in sites if s.mask and
              abs((s.lon-row["lon"])*e)<row["width"]*.5+reach[s] and
              abs((s.lat-row["lat"])*n)<row["height"]*.5+reach[s]]
        close_strips=strips.get(key,[])
        if not near and not close_strips and key not in underground:continue
        with (CITY/(key+".blocks")).open('rb') as file:
            magic,count,lon,lat,e,n=struct.unpack("<4sI4d",file.read(40))
            if magic!=b'BL01':raise ValueError("Missing city block data")
            rows=np.frombuffer(file.read(),'<f4').reshape(count,10)
        removed=runway_exclusions(rows,lon,lat,e,n,close_strips)
        removed.update(underground.get(key,{}))
        for site in near:
            if hasattr(site,"source_block"):
                source,index=site.source_block
                if key==source:
                    if not 0<=index<count or rows[index,9]!=0:raise ValueError("Stale footprint reference")
                    removed.add(index)
                continue
            x=(site.lon-lon)*e
            z=(lat-site.lat)*n
            masks=[]
            for poly in site.mask:
                points=np.array(poly.exterior.coords)*[e/site.east,n/site.north]+[x,z]
                masks.append(sp.Polygon(points))
            area=sp.union_all(masks)
            x0,z0,x1,z1=area.bounds
            dx=(rows[:,3]+rows[:,5])*.5
            idx=np.flatnonzero((rows[:,9]<=1)&(rows[:,0]+dx>=x0)&(rows[:,0]-dx<=x1)&
                              (rows[:,1]+dx>=z0)&(rows[:,1]-dx<=z1))
            if getattr(site,"only_infill",False):idx=idx[rows[idx,9]==1]
            if not len(idx):continue
            candidates=rectangles(rows[idx])
            overlap=sp.area(sp.intersection(candidates,area))
            share=overlap/np.maximum(.1,sp.area(candidates))
            # Protect existing neighbouring buildings. Remove an estimate
            # if it encroaches, or the old surveyed proxy replaced here.
            threshold=.006 if site.key.startswith("bridge_") else np.where(rows[idx,9]==1,.024,.29)
            picked=idx[(share>threshold) | sp.contains_xy(area,rows[idx,0],rows[idx,1])]
            removed.update(int(i) for i in picked)
        if not removed:continue
        indices=sorted(removed)
        out[key]=dict(count=count,skip=indices,
                      walls=excluded_faces(key,rows,indices))
    # Suppress the original columns only after the custom bridge has
    # supplied its replacement hulls. GDScript and C++ read this very same
    # table before resolving drawing and contacts, including in replays.
    from road_hongtang import retire
    retire(CITY,out)
    return out


def combine_grounds(sites):
    # Courtyard outlines can span neighbouring model groups. Merge the
    # paving before triangulation so a shared seam cannot flicker.
    grouped={}
    for site in sites:
        if site.pavement:grouped.setdefault((site.lat,site.lon),[]).append(site)
    for group in grouped.values():
        if len(group)<2:continue
        host=min(group,key=lambda s:len(s.high.positions))
        for s in group:
            if s is host:continue
            for level,poly,tone,mat,step,layers in s.pavement:
                target=tuple(host.high if m is s.high else host.low for m in layers)
                host.pavement.append((level,poly,tone,mat,step,target))
            s.pavement.clear()


def bake(target:Path,selected=None):
    sites=catalogue(selected)
    if selected is None:
        from regional_architecture import authored
        from civic_terminals import public_terminals
        terminals=public_terminals()
        sites.extend(authored())
        if (CITY/"civic-plans.json").is_file():
            from civic_region import region_sites
            sites.extend(region_sites(sites+terminals))
    if selected is None or "fuzhou_jinshan_temple" in selected:
        from civic_jinshan import jinshan
        sites.append(jinshan())
    if selected is None or "fuzhou_zhongzhou" in selected:
        from civic_zhongzhou import zhongzhou
        sites.append(zhongzhou())
    if selected is None:
        sites.extend(terminals)
        from coastal_entries import authored as coastal_portals
        sites.extend(coastal_portals())
    from airport_ramp import ready
    for site in sites:ready(site)
    combine_grounds(sites)
    if not sites or len({s.key for s in sites})!=len(sites):
        raise ValueError("Missing or duplicate landmarks")
    manifest=dict(format=1,credit="© OpenStreetMap contributors · ODbL 1.0",
                  zones=exclusion(sites),sites=[])
    planting(sites,CITY,manifest["zones"],tree)
    target.mkdir(parents=True,exist_ok=True)
    binary=target/"landmarks.lmk"
    residences=target/"communities.lmk"
    with binary.open("wb") as stream,residences.open("wb") as housing:
        stream.write(b"LM01")
        housing.write(b"CH01")
        for site in sites:
            # The secondary CH01 stream also carries the two large
            # passenger complexes. All solids stay in the LM01 stream.
            separate=(site.key.startswith("community_") or getattr(site,"community_mesh",False) or
                      site.key in ("terminal_zgsz","terminal_vhhh"))
            row=site.dump(stream,housing if separate else stream)
            if separate:row["housing"]=True
            if getattr(site,"parked",None):row["parked"]=site.parked
            if getattr(site,"boarding",None):row["boarding"]=site.boarding
            if hasattr(site,"source_block"):row["source_block"]=site.source_block
            print(f"{site.key:24s} {len(site.high.indices)//3:7d} / {len(site.low.indices)//3:6d} triangles, "
                  f"{len(site.blocks):5d} solids, top {row['top']:4d} m")
            manifest['sites'].append(row)
    manifest["housing_bytes"]=residences.stat().st_size
    manifest["housing_sha256"]=hashlib.sha256(residences.read_bytes()).hexdigest()
    manifest['bytes']=binary.stat().st_size
    manifest['sha256']=hashlib.sha256(binary.read_bytes()).hexdigest()
    (target/"landmarks.json").write_text(json.dumps(manifest,ensure_ascii=False,
                                                   sort_keys=True,separators=(',',':'))+'\n',
                                        encoding="utf8",newline="\n")
    print(len(sites),"sites,",sum(len(v["skip"]) for v in manifest["zones"].values()),
          "superseded blocks,",manifest["bytes"]+manifest["housing_bytes"],"bytes")


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--check",action="store_true")
    p.add_argument("--out",type=Path,default=CITY)
    args=p.parse_args()
    remember(args.out)
    with tempfile.TemporaryDirectory() as root:
        dest=Path(root)
        bake(dest)
        if not args.check:args.out.mkdir(parents=True,exist_ok=True)
        if args.check:
            blobs,index=shards.models(args.out)
            installed={**blobs,"landmarks.json":shards.encode(index)}
            for name,data in installed.items():
                if data!=(dest/name).read_bytes():
                    raise SystemExit(f"{name} differs from the current cook")
        elif shards.book(args.out):
            shards.split(args.out,dest,tuple(shards.MODELS))
        else:
            for name in (*shards.MODELS,"landmarks.json"):
                (args.out/name).write_bytes((dest/name).read_bytes())


if __name__=="__main__":
    main()
