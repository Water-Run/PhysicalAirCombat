# SPDX-License-Identifier: GPL-3.0-or-later
"""Refine guessed building heights on islands without overriding OSM data.

Read the same municipal JSONL (© OpenStreetMap contributors, ODbL 1.0)
as the original mesh cook. Match a footprint on location AND dimensions.
If there is any ambiguity, a measured height or a floor count, leave it
alone. Update the BL01 solid, WL01 roof, upper facade UV and CX01 culling
bound in one stage. Rebuild landmark exclusions and the light atlas after.
"""
from collections import Counter,defaultdict
import argparse
import csv
import hashlib
import json
import math
from pathlib import Path
import struct
import zlib

import numpy as np
from scipy.spatial import cKDTree
import street_pages

import city
from strait_pages import ROOT, CITY

# Public geographic envelopes, independent of runways. They select
# candidate islands only. Height estimates use footprint type, measured
# neighbours and settlement density. Boundaries sit over surrounding sea.
ISLANDS=(
    ("lieyu",118.202,24.383,118.267,24.464),
    ("kinmen",118.267,24.365,118.488,24.544),
    ("penghu",119.315,23.170,119.765,23.820),
    ("nangan",119.884,26.117,119.977,26.191),
    ("beigan",119.943,26.190,120.046,26.289),
    ("dongyin",120.442,26.325,120.536,26.402),
    ("juguang",119.900,25.919,120.022,26.005),
    ("green",121.447,22.619,121.545,22.705),
    ("lanyu",121.470,21.917,121.626,22.131),
    ("yaeyama",122.905,23.995,124.544,24.681),
    ("tarama",124.616,24.605,124.766,24.776),
)
SOURCES=("taiwan","kyushu")
TAG=struct.Struct("<4sI4d")
CELL=struct.Struct("<iiiIIff")


def island(x,y):
    for name,x0,y0,x1,y1 in ISLANDS:
        if x0<=x<=x1 and y0<=y<=y1:return name
    return None


def read(path):
    return json.loads(path.read_text("utf8"))


def public(bake):
    result=defaultdict(list)
    for area in SOURCES:
        with (bake/area/"public.jsonl").open("rb") as source:
            for line in source:
                if not line.startswith(b'["buildings",'):continue
                _,points,holes,typ,h,levels=json.loads(line)
                if not points:continue
                key=island(*points[0])
                if not key:continue
                result[key].append((points,holes,typ,h,levels))
    print("Public footprints",{k:len(v)for k,v in result.items()},flush=True)
    return result


def outline(points,holes,lon,lat,east,north):
    def ring(seq):
        return [(round((x-lon)*east,2),round((lat-y)*north,2)) for x,y in seq]
    for p in city.pieces(city.polygon(ring(points),[ring(h)for h in holes])):
        if not 19.<=p.area<=132000.:continue
        q=city.rectangle(p.simplify(.37,preserve_topology=True))
        if q:yield q


def select(rows,source,meta):
    lon,lat,e,n=meta
    ids=np.flatnonzero(rows[:,9]==0.)
    if not len(ids):return {},set()
    points=rows[ids,:2].astype(float)
    west,south=points.min(axis=0)
    east,north=points.max(axis=0)
    candidates={island(lon+x/e,lat-z/n)for x,z in points}-{None}
    if not candidates:return {},set()
    tree=cKDTree(points)
    tagged=set()
    ambiguous=set()
    chosen={}
    # WL01 stores the random seed as a single precision float. Two
    # neighbours can share that token after rounding (e.g. Ishigaki).
    # Never allow a shorter roof to leak into the other building.
    tokens=defaultdict(list)
    for item in ids:
        row=rows[item]
        tokens[(math.floor(float(row[0])/2000.),math.floor(float(row[1])/2000.),float(row[8]))].append(int(item))
    for items in tokens.values():
        if len(items)>1:ambiguous.update(items)
    for key in sorted(candidates):
        for path,holes,typ,h,levels in source[key]:
            dx=(path[0][0]-lon)*e
            dz=(lat-path[0][1])*n
            if dx<west-520. or dx>east+520. or dz<south-520. or dz>north+520.:continue
            for x,z,w,d,_ in outline(path,holes,lon,lat,e,n):
                found=tree.query_ball_point((x,z),.062)
                found=[int(ids[k]) for k in found if abs(rows[ids[k],3]-w)<.068 and abs(rows[ids[k],5]-d)<.068]
                if len(found)>1:ambiguous.update(found)
                elif h>.5 or levels>.5:tagged.update(found)
                elif found and island(lon+x/e,lat-z/n)==key:
                    j=found[0]
                    if j in chosen and chosen[j]!=(typ,key):ambiguous.add(j)
                    chosen[j]=(typ,key)
    reserved=tagged|ambiguous
    return {j:v for j,v in chosen.items() if j not in reserved},tagged


def estimates(rows,chosen,tagged):
    points=rows[:,:2].astype(float)
    ids=np.flatnonzero(rows[:,9]<=1)
    residential=cKDTree(points[ids])
    known=np.asarray(sorted(tagged),int)
    measured=cKDTree(points[known]) if known.size else None
    for index,(typ,zone) in sorted(chosen.items()):
        x,z,_,w,h,d,_,style,seed,_=map(float,rows[index])
        # In the input archive, 3.14n + 1.4 is the signature of the
        # guessed storeys. Keep the approach-grade and tagged exceptions.
        levels=(h-1.4)/3.14
        if abs(levels-round(levels))>.0003 or h<10.:continue
        count=len(residential.query_ball_point((x,z),180.))
        floors=2+int(count>42)+int(count>105)
        if typ in ("house","detached","hut","shed","garage","temple"):floors=min(floors,2)
        elif typ in ("hotel","dormitory","apartments","commercial","office") or style==1:
            floors+=1+int(w*d>660.)
        elif typ in ("school","hospital","university") or w*d>1640.:floors+=1
        if zone in ("kinmen","penghu","yaeyama") and count>155:floors+=1
        # Nearby tagged houses carry more information than bare plan area.
        # Ignore industrial halls, spires and unusually high outliers.
        if measured is not None:
            near=known[measured.query_ball_point((x,z),315.)]
            sampled=rows[near,4]
            sampled=sampled[(sampled>3.)&(sampled<33.)&(rows[near,7]<1.5)]
            if len(sampled)>=5:
                bar=(float(np.median(sampled))-1.4)/3.14
                floors=max(2,round(.61*floors+.39*bar))
        floors=max(1,min(8,floors-int(seed<=.31)))
        limit=round(1.4+3.14*floors,2)
        if limit<h-.05:yield index,zone,limit


def reface(path,rows,changes):
    by_page=defaultdict(dict)
    for idx,_,height in changes:
        x,z,base,_,h,_,_,_,seed,_=map(float,rows[idx])
        tile=(math.floor(x/2000.),math.floor(z/2000.))
        if seed in by_page[tile]:raise ValueError("Ambiguous wall token")
        by_page[tile][seed]=(base,h,height)
    with street_pages.open_pages(path) as source:
        mark,count=struct.unpack("<4sI",source.read(8))
        if mark!=b"WL01":raise ValueError(path)
        dest=bytearray(struct.pack("<4sI",mark,count))
        for _ in range(count):
            i,j,nv,ni,size,stored=struct.unpack("<ii4I",source.read(24))
            payload=source.read(stored)
            if (i,j) in by_page:
                raw=bytearray(zlib.decompress(payload))
                if len(raw)!=size or size!=40*nv+4*ni:raise ValueError("Invalid facade payload")
                xyz=np.frombuffer(raw,"<f4",count=nv*3).reshape(-1,3)
                normal=np.frombuffer(raw,"<f4",count=nv*3,offset=12*nv).reshape(-1,3)
                uv=np.frombuffer(raw,"<f4",count=nv*2,offset=24*nv).reshape(-1,2)
                seeds=np.frombuffer(raw,"<f4",count=nv*2,offset=32*nv).reshape(-1,2)[:,1]
                for seed,(ground,old,new) in by_page.pop((i,j)).items():
                    keep=seeds==seed
                    top=keep&(xyz[:,1]>ground)
                    if not top.any() or not np.allclose(xyz[top,1],ground+old,atol=.002,rtol=0):
                        raise ValueError(("Stale roof",path.name,i,j,seed))
                    wall=top&(normal[:,1]<.5)
                    if not wall.any() or not np.allclose(uv[wall,1],old,atol=.002,rtol=0):
                        raise ValueError(("Stale UV",path.name,i,j,seed))
                    xyz[top,1]=ground+new
                    uv[wall,1]=new
                payload=zlib.compress(raw,6)
            dest.extend(struct.pack("<ii4I",i,j,nv,ni,size,len(payload)))
            dest.extend(payload)
        if source.read(1) or by_page:raise ValueError("Missing facade pages")
    with path.open("rb") as source:
        return street_pages.compact(bytes(dest)) if source.read(4)==b"WL02" else dest


def reindex(path,rows):
    raw=bytearray(path.read_bytes())
    tag,_,n=struct.unpack_from("<4sII",raw)
    if tag!=b"CX01" or len(raw)!=12+CELL.size*n:raise ValueError(path)
    for i in range(n):
        start=12+i*CELL.size
        x,z,kind,first,count,_,_=CELL.unpack_from(raw,start)
        if kind!=4:continue
        values=rows[first:first+count]
        if len(values)!=count:raise ValueError("Cell span")
        top=float(np.max(values[:,2]+values[:,4])+2.45)
        struct.pack_into("<f",raw,start+20,top)
    return raw


def align_facades(dest,changed):
    from landmarks import excluded_faces
    # Replacement ranges are pointer tables over WL01. Recompute their
    # byte counts after compression, checking that no face ID changed.
    meta=dest/"landmarks.json"
    if not meta.exists():return
    obj=read(meta)
    for key in sorted(changed.intersection(obj["zones"])):
        record=obj["zones"][key]
        rows=np.fromfile(dest/(key+".blocks"),dtype="<f4",offset=40).reshape(-1,10)
        refreshed=excluded_faces(key,rows,record["skip"],dest)
        def ids(d):
            return {k:(v[:2],v[3]) for k,v in d.items()}
        if ids(record["walls"])!=ids(refreshed):
            raise ValueError("Replacement face mismatch "+key)
        record["walls"]=refreshed
    tmp=meta.with_suffix(".json.stage")
    tmp.write_text(json.dumps(obj,ensure_ascii=False,sort_keys=True,separators=(",",":"))+"\n",
                   "utf8",newline="\n")
    tmp.replace(meta)


def bake(source,dest,raw,manifest):
    if source.resolve()==dest.resolve():raise ValueError("Use separate source and output directories")
    dest.mkdir(exist_ok=True,parents=True)
    outlines=public(raw)
    records=[]
    changed=[]
    total=Counter()
    for r in read(source/"districts.json"):
        x,y=r["lon"],r["lat"]
        if not any(x0-.26<=x<=x1+.26 and y0-.22<=y<=y1+.22 for _,x0,y0,x1,y1 in ISLANDS):continue
        key=r["key"]
        buf=(source/(key+".blocks")).read_bytes()
        mark,n,*meta=TAG.unpack_from(buf)
        if mark!=b"BL01" or len(buf)!=TAG.size+n*40:raise ValueError("Bad city geometry")
        rows=np.frombuffer(buf,"<f4",offset=TAG.size).reshape(n,10).copy()
        chosen,known=select(rows,outlines,meta)
        if not chosen:continue
        changes=list(estimates(rows,chosen,known))
        total["matched"]+=len(chosen)
        total["reserved"]+=len(known)
        if not changes:continue
        outputs={"walls":reface(source/(key+".walls"),rows,changes)}
        for i,zone,new in changes:
            records.append((key,i,zone,round(float(rows[i,4]),3),new))
            rows[i,4]=new
            total[zone]+=1
        outputs["blocks"]=buf[:TAG.size]+rows.tobytes()
        outputs["cells"]=reindex(source/(key+".cells"),rows)
        for ext,data in outputs.items():
            dst=dest/(key+"."+ext)
            old=(source/dst.name).read_bytes()
            if old==data:continue
            # A staged copy can use hard links. Replace the directory entry,
            # never the file object belonging to the baseline archive.
            tmp=dst.with_suffix("."+ext+".stage")
            tmp.write_bytes(data)
            tmp.replace(dst)
            changed.append((dst.name,hashlib.sha256(old).hexdigest(),hashlib.sha256(data).hexdigest()))
        print(key,len(changes),"roofs",len(known),"tagged left intact",flush=True)
    align_facades(dest,{Path(name).stem for name,_,_ in changed})
    with manifest.open("w",encoding="ascii",newline="") as out:
        writer=csv.writer(out,lineterminator="\n")
        writer.writerow(["name","previous_sha256","updated_sha256"])
        writer.writerows(changed)
    with manifest.with_name("roof-samples.csv").open("w",encoding="ascii",newline="") as out:
        writer=csv.writer(out,lineterminator="\n")
        writer.writerow(["key","block","island","before_m","after_m"])
        writer.writerows(records)
    print(len(records),"matched height changes",len(changed),"outputs",dict(total))


if __name__=="__main__":
    args=argparse.ArgumentParser(description=__doc__)
    args.add_argument("--city",type=Path,default=CITY)
    args.add_argument("--public",type=Path,default=ROOT/"local/bake")
    args.add_argument("--out",type=Path,required=True)
    args.add_argument("--manifest",type=Path,required=True)
    v=args.parse_args()
    bake(v.city,v.out,v.public,v.manifest)
