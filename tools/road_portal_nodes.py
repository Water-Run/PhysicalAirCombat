# SPDX-License-Identifier: GPL-3.0-or-later
"""Find surface gates that lead only to a different underground segment.

A gate in the strip of a runway goes the same way. The tunnel passes below the
runway there, and its real mouth lies in a cutting narrower than one cell of
the terrain. At the level of the graded strip its header would stand 6 m high
beside the runway.

The tunnel nodes, widths and station positions come from the existing
Geofabrik snapshots. © OpenStreetMap contributors, ODbL 1.0.
"""
from pathlib import Path
from collections import defaultdict
import argparse
import json
import struct
import numpy as np
from scipy.spatial import cKDTree
from strait_pages import verify_source,CITY,ROOT


def strips():
    """A test for points, given in degrees, on the strip of any runway."""
    import airfield_clearance as clearance
    from civic_geometry import scales
    fields=json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    def inside(lon,lat):
        for f in fields:
            if abs(lon-f["lon"])>.06 or abs(lat-f["lat"])>.06:continue
            along,across=clearance.local(f,0.,0.,lat,lon,*scales(f["lat"]))
            if abs(across)<clearance.strip(f) and -clearance.BEYOND<along<f["length"]+clearance.BEYOND:return f
        return None
    return inside


def hidden_nodes(cache):
    import osmium
    from transport_source import mode,UNDERGROUND
    result={}
    beside=strips()
    from map_edges import SOURCES, contains
    for pbf in SOURCES:
        file=cache/pbf.name
        verify_source(file)
        endings=defaultdict(list)
        interior={}
        keep=osmium.filter.KeyFilter("tunnel","location")
        for obj in osmium.FileProcessor(str(file)).with_locations().with_filter(keep):
            if not obj.is_way() or len(obj.nodes)<2:continue
            tags=obj.tags
            train="railway" in tags
            if train:
                if tags.get("tunnel")!="yes" or tags.get("railway")=="subway" or tags.get("service"):continue
            else:
                attrs=mode(tags,False)
                if not attrs or attrs[1]>=0 or tags.get("tunnel") not in UNDERGROUND:continue
            nodes=[(n.ref,n.lon,n.lat) for n in obj.nodes if n.location.valid()]
            if len(nodes)<2 or not any(contains(lon,lat) for _,lon,lat in nodes):continue
            for k in (0,-1):
                ref,lon,lat=nodes[k]
                endings[train,ref].append((obj.id,lon,lat))
            for ref,_,_ in nodes[1:-1]:
                interior[train,ref]=obj.id
        for key,found in endings.items():
            line,lon,lat=found[0]
            if beside(lon,lat):result[f"{int(key[0])}.{key[1]}"]=[line,0,lon,lat]
        candidates={k for k,v in endings.items() if len(v)==1 and k in interior and interior[k]!=v[0][0]}
        if not candidates:continue
        # A portal on a genuine transition to the surface must survive.
        keep=osmium.filter.KeyFilter("railway","highway")
        share=set()
        for obj in osmium.FileProcessor(str(file),osmium.osm.WAY).with_filter(keep):
            tags=obj.tags
            if tags.get("tunnel","no")!="no" or tags.get("location")=="underground":continue
            train="railway" in tags
            if not train and not mode(tags,False):continue
            for n in obj.nodes:
                if (train,n.ref) in candidates:share.add((train,n.ref))
        for key in sorted(candidates-share):
            line,lon,lat=endings[key][0]
            result[f"{int(key[0])}.{key[1]}"]=[line,interior[key],lon,lat]
        print(pbf.name,len(candidates),"inner junctions",len(share),"public surface ties",flush=True)
    return result



def read_pages(city):
    src=city/"tunnel-junctions.json"
    if not src.exists():return {}
    doc=json.loads(src.read_text("utf8"))
    if doc.get("format")!=1:raise ValueError("Unknown tunnel junction table")
    return {tuple(entry["cell"]):entry for entry in doc["pages"]}


def daylight(pages,key,count):
    out=np.ones(count,bool)
    if key not in pages:return out
    entry=pages[key]
    if entry["count"]!=count:raise ValueError("Rebuild the tunnel junction table")
    out[entry["skip"]]=False
    return out


def gates(city):
    pages=[]
    tags=[]
    with (city/"portals.batches").open("rb") as f:
        mark,n=struct.unpack("<4sI",f.read(8))
        if mark!=b"TP01":raise ValueError("Unexpected tunnel directory")
        for page in range(n):
            i,j,k=struct.unpack("<iiI",f.read(12))
            a=np.fromfile(f,"<f4",k*16).reshape(-1,16).astype(float)
            a[:,3]+=(i+.5)*12000.
            a[:,11]+=(j+.5)*12000.
            pages.append(a)
            tags.extend((i,j,l,k) for l in range(k))
    return np.vstack(pages),tags


def claimed(city,source):
    from road_corridors import GRID
    ports,pages=gates(city)
    index=cKDTree(ports[:,[3,11]])
    hits={}
    beside=strips()
    for code,data in source.items():
        key,ref=code.split(".")
        projected=(np.asarray(data[2:])-[119.,26.])*[GRID[0],-GRID[1]]
        pick=[i for i in index.query_ball_point(projected,.06) if bool(ports[i,14])==bool(int(key))]
        if len(pick)>1:raise ValueError("Ambiguous underground junction")
        if not pick:continue
        i=pick[0]
        # Nothing stands up where the whole gate is below the strip.
        if not data[1]:
            field=beside(*data[2:])
            if ports[i,7]+ports[i,13]+.72<field["alt"]+.3:continue
        hits[i]=[int(ref),*data]
    return ports,pages,hits

def block_ids(city,rows,hits):
    # Match all seven components from the stored gate basis. A single
    # underground branch may have another portal close by in plan view.
    from road_corridors import offsets
    desired=[]
    for i in sorted(hits):
        row=rows[i]
        centre=row[[3,11]]
        axis=row[[0,8]]
        lateral=row[[2,10]]
        radius=row[12]*.5
        height=row[13]
        floor=row[7]
        def add(along,across,base,w,h,d):
            xy=centre+axis*along+lateral*across
            desired.append([xy[0],xy[1],base+floor,w,h,d])
        for sign in (-1.,1.):
            add(1.,(radius+.36)*sign,-1.5,4.2,height+1.5,.72)
            add(-2.5,(radius+.6)*sign,-1.15,3.1,2.9,1.13)
            add(1.,(radius-.17)*sign,height-.57,4.22,.57,.34)
        add(1.,0.,height,4.32,.72,2.*radius+1.48)
    if not desired:return {}
    owner=[]
    actual=[]
    for district in json.loads((city/"districts.json").read_text("utf8")):
        key=district["key"]
        with (city/(key+".blocks")).open("rb") as f:
            mark,n,lon,lat,east,north=struct.unpack("<4sI4d",f.read(40))
            data=np.fromfile(f,"<f4",10*n).reshape(n,10)
        if mark!=b"BL01" or n!=district["boxes"]:raise ValueError("Old obstacle count")
        use=np.flatnonzero((data[:,7]==6.)&(data[:,9]==3.))
        if not len(use):continue
        shift,scale=offsets(lon,lat,east,north)
        records=data[use,:6].astype(float)
        records[:,:2]=records[:,:2]*scale+shift
        actual.append(records)
        owner.extend((key,n,int(index)) for index in use)
    error,indices=cKDTree(np.vstack(actual)).query(np.array(desired))
    if error.max()>.08 or len(np.unique(indices))!=len(desired):
        raise ValueError(f"Gate no longer matches its seven solids ({error.max():.3f} m)")
    result={}
    for group in indices.reshape(-1,7):
        if len({owner[i][0] for i in group})!=1:raise ValueError("Split gate")
        for index in group:
            key,n,item=owner[index]
            result.setdefault(key,{"count":n,"skip":[]})["skip"].append(item)
    for zone in result.values():zone["skip"].sort()
    return result


def build(city,source):
    gates_,pages,hits=claimed(city,source)
    zones=block_ids(city,gates_,hits)
    patches={}
    evidence_=[]
    for i in sorted(hits):
        x,z,offset,count=pages[i]
        evidence_.append(hits[i][:3])
        patches.setdefault((x,z),{"cell":[x,z],"count":count,"skip":[]})["skip"].append(offset)
    rail=sum(int(gates_[k,14]) for k in hits)
    print(len(hits)-rail,"road",rail,"rail",len(zones),"districts",len(patches),"batches")
    return dict(format=1,zones=zones,pages=list(patches.values()),nodes=evidence_)


def pack(result):
    return json.dumps(result,separators=(",",":"),sort_keys=True)+"\n"


if __name__=="__main__":
    args=argparse.ArgumentParser(description=__doc__)
    args.add_argument("--cache",type=Path,default=ROOT/"local/cache")
    args.add_argument("--city",type=Path,default=CITY)
    args.add_argument("--check",action="store_true")
    cfg=args.parse_args()
    path=cfg.city/"tunnel-junctions.json"
    contents=pack(build(cfg.city,hidden_nodes(cfg.cache)))
    if cfg.check:
        if path.read_text("utf8")!=contents:raise ValueError("Stale underground gate table")
    else:path.write_text(contents,encoding="utf8",newline="\n")
