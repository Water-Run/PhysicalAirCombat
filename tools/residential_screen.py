# SPDX-License-Identifier: GPL-3.0-or-later
"""Audit narrow residential height estimates against public OSM controls.

The screen is deliberately broader than the repair. A matching numerical
signature is not enough to prove that a height was generated. Before any
edit, recover the source footprint, review its original tags and require a
one-to-one match in both directions. OSM data are subject to ODbL 1.0.
"""
import argparse
import csv
import hashlib
import json
import math
from pathlib import Path

import numpy as np


def read(path):
    return json.loads(path.read_text("utf8"))


def digest(path):
    obj=hashlib.sha256()
    with path.open("rb")as file:
        while data:=file.read(2**20):obj.update(data)
    return obj.hexdigest()


def origin():
    # Use the midpoint of the two surveyed public halls as a local
    # landmark reference. Nothing here depends on a camera or heading.
    halls=read(Path(__file__).with_name("public_architecture.json"))["sites"]
    keys={"tainan_wenchang","tainan_haishen"}
    points=[(s["lon"],s["lat"])for s in halls if s["key"]in keys]
    if len(points)!=2:raise ValueError("Historic reference pair missing")
    return np.mean(points,axis=0)


def reference(city,source,out):
    import osmium
    sha=digest(source)
    manifest=dict((key,value)for value,key in (r.split()for r in (city/"source.sha256").read_text("ascii").splitlines()))
    if sha!=manifest.get(source.name):raise ValueError("Unverified source extract")
    lon,lat=origin()
    features=[]
    processor=osmium.FileProcessor(str(source)).with_locations().with_areas()
    processor=processor.with_filter(osmium.filter.EntityFilter(osmium.osm.AREA))
    processor=processor.with_filter(osmium.filter.KeyFilter("building","building:part"))
    for obj in processor:
        t=obj.tags
        if (t.get("military")
                or t.get("landuse")=="military" or t.get("access")in ("private","no")
                or t.get("aeroway")):continue
        fields=("level","floor","height","storey","stories","ele","layer")
        reserved=any(any(word in tag.k.lower()for word in fields) for tag in t)
        # Omit even an unparseable height from candidates. Controls need
        # an explicit positive, integer, above-ground floor count.
        label=t.get("building:levels","")
        floors=int(label)if label.isdecimal()else 0
        residential=t.get("building")=="residential" and not t.get("building:part")
        protected=not residential or reserved or any(t.get(k)for k in ("historic","name","heritage"))
        if not residential:floors=0
        ident=("w" if obj.from_way()else "r")+str(obj.orig_id())
        for outer in obj.outer_rings():
            if len(outer)<4:continue
            first=outer[0]
            if abs(first.lon-lon)>.021 or abs(first.lat-lat)>.021:continue
            if not residential and not reserved:continue
            def vertices(ring):return [[p.lon,p.lat]for p in ring]
            features.append([ident,protected,floors,vertices(outer),
                             [vertices(inner)for inner in obj.inner_rings(outer)]])
    out.write_text(json.dumps(dict(source=source.name,sha256=sha,rows=features),
                              separators=(",",":"))+"\n","utf8",newline="\n")
    print("Local public controls and candidates",len(features),flush=True)


def screen(city,out):
    """Inventory potential outliers, including false positives with tags."""
    result=[]
    for r in sorted(read(city/"districts.json"),key=lambda row:row["key"]):
        key=r["key"]
        rows=np.memmap(city/(key+".blocks"),"<f4",mode="r",offset=40).reshape(-1,10)
        w,h,d=rows[:,3],rows[:,4],rows[:,5]
        floors=(h-1.4)/3.14
        suspect=(rows[:,9]==0)&(np.abs(floors-np.rint(floors))<.0003)
        suspect&=(h>=35.)&(w*d<150.)&(np.minimum(w,d)<9.)&(h>4.5*np.minimum(w,d))
        if np.any(suspect):
            result.append([key,r["lon"],r["lat"],int(suspect.sum())])
    with out.open("w",encoding="utf8",newline="")as stream:
        writer=csv.writer(stream,lineterminator="\n")
        writer.writerow(["sector","longitude","latitude","unverified_candidates"])
        writer.writerows(result)
    print(len(result),"sectors",sum(row[-1]for row in result),"possible height outliers")


def housing(city,key,source):
    """Compare local unlabelled plots with a separate set of labelled plots.

    Reject ambiguous placements in both OSM and the archive. Preserve every
    protected polygon even if a neighbouring plot shares its rendering token.
    """
    from collections import defaultdict
    from scipy.spatial import cKDTree
    from island_roofs import TAG,outline
    geo=read(source)
    manifest=dict((k,v) for v,k in (line.split() for line in (city/"source.sha256").read_text("ascii").splitlines()))
    if manifest[geo["source"]]!=geo["sha256"]:raise ValueError("Wrong OSM source")
    blob=(city/(key+".blocks")).read_bytes()
    mark,n,lon,lat,east,north=TAG.unpack_from(blob)
    rows=np.frombuffer(blob,"<f4",offset=TAG.size).reshape(-1,10)
    if mark!=b"BL01" or len(rows)!=n:raise ValueError(key)
    ids=np.flatnonzero(rows[:,9]==0.)
    tree=cKDTree(rows[ids,:2])
    mx,my=origin()
    x0,z0=(mx-lon)*east,(lat-my)*north
    skip=set()
    for name in ("rail-clearance.json","landmarks.json"):
        archive=read(city/name)
        skip.update(archive.get("zones",archive).get(key,{}).get("skip",[]))
    tokens=defaultdict(list)
    for i in ids:
        row=rows[i]
        tokens[(math.floor(float(row[0])/2000.),math.floor(float(row[1])/2000.),float(row[8]))].append(int(i))
    for group in tokens.values():
        if len(group)>1:skip.update(group)
    found=defaultdict(list)
    for osm,protected,count,path,holes in geo["rows"]:
        for x,z,w,d,_ in outline(path,holes,lon,lat,east,north):
            distance=math.hypot(x-x0,z-z0)
            if distance>1650.:continue
            matches=[int(ids[i]) for i in tree.query_ball_point((x,z),.06)
                     if abs(w-rows[ids[i],3])<.065 and abs(d-rows[ids[i],5])<.065]
            if len(matches)!=1:
                skip.update(matches)
                continue
            found[matches[0]].append((osm,protected,count,x-x0,z-z0,distance))
    controls=[]
    candidates=[]
    protected_ids=set()
    for i,values in found.items():
        if len(values)!=1 or i in skip:continue
        osm,protected,count,x,z,distance=values[0]
        w,h,d=map(float,rows[i,3:6])
        if protected:protected_ids.add(i)
        width,depth=sorted((w,d))
        if width>=9. or width*depth>=150.:continue
        if 300.<=distance<=1650. and count>0 and abs(h-2.8-3.08*count)<.002:
            controls.append((i,osm,count,width,depth,(math.floor(x/80.),math.floor(z/80.))))
            continue
        if protected or distance>230. or h<35. or h<=4.5*width:continue
        estimated=(h-1.4)/3.14
        if abs(estimated-round(estimated))>.0003:continue
        candidates.append((i,osm,width,depth,round(estimated)))
    if len(controls)<30 or len(set(v[-1]for v in controls))<6:
        raise ValueError("Too few independent labelled controls")
    changes=[]
    audit=[]
    for i,osm,width,depth,old in sorted(candidates):
        # Compare dimensions in log space. One vote per spatial cell
        # stops a large subdivision dominating its surroundings.
        score=lambda ref:(math.log(width/ref[3])**2+math.log(depth/ref[4])**2,ref[0])
        best={}
        for item in sorted(controls,key=score):
            best.setdefault(item[-1],item)
            if len(best)>=9:break
        levels=[item[2] for item in best.values()]
        median=float(np.median(levels))
        if old<=max(max(levels),2.*median):continue
        # A ten percent dimension change is the finite smoothing scale.
        # This avoids an exact size match monopolising the fit while
        # allowing narrow and deep plots to receive different estimates.
        weights=[1./(.01+score(item)[0])for item in best.values()]
        floors=round(float(np.average(levels,weights=weights)))
        height=round(2.8+floors*3.08,2)
        if height>=float(rows[i,4]):continue
        if i in protected_ids:raise ValueError("Protected height selected")
        changes.append((i,osm,height))
        audit.append([i,osm,old,floors,[v[0] for v in best.values()]])
    summary=dict(credit="© OpenStreetMap contributors · ODbL 1.0",sector=key,source=geo["source"],
                 sha256=geo["sha256"],protected=len(protected_ids),controls=[[v[0],v[1],v[2]]for v in sorted(controls)],
                 blocks=len(set(v[-1] for v in controls)),estimates=audit)
    return rows,changes,summary


def repair(city,out,source,manifest):
    from island_roofs import TAG,reface,reindex,align_facades
    if city.resolve()==out.resolve():raise ValueError("An independent staged map is required")
    key="tw020700"
    rows,changes,summary=housing(city,key,source)
    if not changes:raise ValueError("No matching estimates")
    outputs={"walls":reface(city/(key+".walls"),rows,changes)}
    corrected=rows.copy()
    for i,_,height in changes:corrected[i,4]=height
    header=(city/(key+".blocks")).read_bytes()[:TAG.size]
    outputs["blocks"]=header+corrected.tobytes()
    outputs["cells"]=reindex(city/(key+".cells"),corrected)
    for ext,data in outputs.items():
        target=out/(key+"."+ext)
        draft=target.with_suffix("."+ext+".stage")
        draft.write_bytes(data)
        draft.replace(target)
    align_facades(out,{key})
    manifest.write_text(json.dumps(summary,separators=(",",":"),ensure_ascii=False)+"\n","utf8",newline="\n")
    print(len(changes),"height changes from",len(summary["controls"]),"controls in",summary["blocks"],"cells")


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--city",required=True,type=Path)
    cli.add_argument("--screen",type=Path)
    cli.add_argument("--extract",type=Path)
    cli.add_argument("--reference",type=Path)
    cli.add_argument("--out",type=Path)
    cli.add_argument("--manifest",type=Path)
    a=cli.parse_args()
    if a.screen:screen(a.city,a.screen)
    if a.extract:reference(a.city,a.extract,a.reference)
    if a.out:repair(a.city,a.out,a.reference,a.manifest)


if __name__=="__main__":
    main()
