# SPDX-License-Identifier: GPL-3.0-or-later
"""Reject synthetic volumes without local settlement evidence. Never remove mapped walls."""
from pathlib import Path
from functools import lru_cache
import json,struct
import numpy as np
import metro_batches as batches
from scipy.ndimage import uniform_filter, maximum_filter, minimum_filter
from bake_terrain import foundation_grid

ROOT=Path(__file__).resolve().parents[1]
CACHE=ROOT/"local/cache"
CITY=ROOT/"data/city"
DISTRICTS=CITY/"districts.json"
MODEL="settlement-2"

@lru_cache(4)
def tiles(west,south):
    raw=np.load(CACHE/f"N{south}E{west}-map.npy",allow_pickle=False)[0]
    shape=raw==50
    return raw,uniform_filter(shape.astype(np.float32),size=3),uniform_filter(shape.astype(np.float32),size=11)

@lru_cache(6)
def image(lon,lat):
    path=CACHE/f"N{lat}E{lon}.npy"
    if not path.exists():return None
    raw=np.load(path,allow_pickle=False).astype(np.float32)
    red,green,blue,nir=raw
    return (nir-red)/(nir+red+1.)

@lru_cache(6)
def hills(x,y):
    # Measure relief on the foundation datum. A neighbouring ocean
    # sentinel must not turn a level coastal street into a steep slope.
    # Actual water and vegetation still fail the land-use checks below.
    terrain=foundation_grid(CACHE/f"N{y}E{x}.hgt.gz",x,y).astype(np.float32)
    dy,dx=np.gradient(terrain,123.,111.)
    return maximum_filter(terrain,5)-minimum_filter(terrain,5),np.hypot(dx,dy)

def refine(rows,lon0,lat0,east,north,stats):
    estimated=rows[:,9]==1
    items=rows[estimated]
    if not len(items):return rows
    lon,lat=lon0+items[:,0].astype(np.float64)/east,lat0-items[:,1].astype(np.float64)/north
    ix,iy=np.floor(lon).astype(int),np.floor(lat).astype(int)
    land=np.zeros(len(lon),int)
    local=np.zeros(len(lon))
    region=np.zeros(len(lon))
    vegetation=np.zeros(len(lon))
    relief=np.zeros(len(lon))
    grade=np.zeros(len(lon))
    for x,y in np.unique(np.column_stack((ix,iy)),axis=0):
        sample=(ix==x)&(iy==y)
        west=x-x%3;south=y-y%3
        raw,small,large=tiles(west,south)
        a=np.clip(((south+3.-lat[sample])*1500).astype(int),0,4499)
        b=np.clip(((lon[sample]-west)*1500).astype(int),0,4499)
        local[sample]=small[a,b]
        region[sample]=large[a,b]
        land[sample]=raw[a,b]
        green=image(x,y)
        if green is not None:
            a=np.clip(((y+1.-lat[sample])*1500).astype(int),0,1499)
            b=np.clip(((lon[sample]-x)*1500).astype(int),0,1499)
            vegetation[sample]=green[a,b]
        height_range,slope=hills(x,y)
        a=np.rint((lat[sample]-y)*900).astype(int)
        b=np.rint((lon[sample]-x)*900).astype(int)
        relief[sample],grade[sample]=height_range[a,b],slope[a,b]
    # WorldCover overview samples are about 70 m apart. Retain uncertain
    # edge cells only adjacent to mapped settlements, never in water/canopy.
    # Classify the actual neighborhood, never the administrative tile.
    # Hills within the inner city get identical treatment to rural hills.
    hill=(relief>68.)|(grade>.105)
    urban=(region>=.56)&(local>=.44)&~hill
    town=(region>=.19)&~urban&~hill
    zone=np.select([urban,town,hill],[0,1,3],default=2)
    probability=np.where(land==50,.58+.28*local+.10*region,.16*local**1.38)
    probability*=np.choose(zone,[1.,.56,.28,.22])
    probability*=np.where(vegetation>.47,.13,np.where(vegetation>.365,.62,1.))
    # Undeveloped rock, woods, grass, crop fields, marsh, coast and water
    # must not acquire random buildings. Limit infill on the urban fringe.
    evidence=(land==50)|((land==60)&urban&(local>.66))
    evidence&=(vegetation<.54)&(grade<.16)
    evidence&=~hill|((land==50)&(local>=.33)&(region>.06)&(grade<.095))
    probability[~evidence]=0.
    # Independent stable sampling, preserving the material/tint distribution.
    noise=np.mod(np.sin(lon*372617.135+lat*281930.623)*4834.587,1.)
    include=np.ones(len(rows),bool)
    include[estimated]=noise<probability
    # The original low-rise proxies on suburban blocks occasionally grew
    # tower-size purely from a random floor count. Constrain their height.
    upper=np.choose(zone,[94.,np.where(region<.35,17.,30.),13.7,10.4])
    rows[estimated,4]=np.minimum(items[:,4],upper)
    for k,label in enumerate(("urban","suburbs","rural","hills")):
        stats[label]=int(np.sum((zone==k)&include[estimated]))
    return rows[include]

def rebuild(source_folder=CITY):
    regions=json.loads(DISTRICTS.read_text("utf8"))
    updated=[]
    for record in regions:
        key=record["key"]
        source=CITY/(key+".blocks")
        report=CITY/(key+".json")
        info=json.loads(report.read_text("utf8"))
        if source_folder==CITY and info.get("settlements",{}).get("model")==MODEL:
            record.update(boxes=(source.stat().st_size-40)//40,infill=info["stats"]["infill"])
            updated.append(record)
            continue
        with (source_folder/source.name).open("rb") as file:
            magic,n,lon,lat,sx,sz=struct.unpack("<4sI4d",file.read(40))
            rows=np.fromfile(file,dtype="<f4").reshape(-1,10)
        assert n==len(rows)
        info["settlements"]={"model":MODEL}
        trimmed=refine(rows,lon,lat,sx,sz,info["settlements"])
        assert np.all(trimmed[trimmed[:,9]!=1]==rows[rows[:,9]!=1])
        if not len(trimmed) and not record["spans"]:print("No structures",key)
        with source.open("wb") as file:
            file.write(struct.pack("<4sI4d",magic,len(trimmed),lon,lat,sx,sz))
            file.write(trimmed.tobytes())
        record["infill"]=int((trimmed[:,9]==1).sum())
        record["boxes"]=len(trimmed)
        info["stats"]["infill"]=record["infill"]
        report.write_text(json.dumps(info,indent=2)+"\n",encoding="utf8",newline="\n")
        print(key,n,"->",len(trimmed),flush=True)
        updated.append(record)
    DISTRICTS.write_text(json.dumps(updated,indent=1,ensure_ascii=False)+"\n",encoding="utf8",newline="\n")
    batches.bake()
    print("TOTAL",sum(k["infill"] for k in updated),"estimates",sum(k["buildings"] for k in updated),"mapped")

if __name__=="__main__":rebuild()
