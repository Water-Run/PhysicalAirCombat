# SPDX-License-Identifier: GPL-3.0-or-later
"""Fit rows of flats inside mapped OSM housing parcels.

Only BL01 type 1 estimates are affected. HP01 is a sparse, optional
district overlay. The exact original fields of a displaced estimate
are retained in the overlay to reject stale instructions independently
of street chunk boundaries. See docs/strait-neighbourhoods.md.
"""
from __future__ import annotations
from collections import Counter, defaultdict
from math import atan2, cos, degrees, hypot, radians, sin
from pathlib import Path
import argparse
import json
import re
import struct
import zlib

import numpy as np
import shapely as sp
from shapely import affinity
from scipy.spatial import cKDTree
from civic_clearance import Municipal, rectangles
from civic_geometry import CITY, ROOT, scales
import housing
from river_coverage import intervals, STEP, W, NORTH, WEST
from strait_pages import EAST, SOUTH, verify_source

FAMILY=re.compile("小区|小區|大厦|大廈|公寓|社區|社区|别墅|花園|园|苑|宿舍|新村|府|里|郡|家|館|花庭|居|公馆|国际|一期|二期|三期|中心城|世紀|御景|城")
OLD=re.compile("宿舍|家属|新村|舊村|旧村|新邨|小區|小区|安居|公寓|職工|职工|集資")
TOWER=re.compile("御景|天悦|国际|國際|世紀|新城|华府|公馆|灣|金融|广场|廣場")
AVOID=re.compile("工业|工業|厂区|廠區|校区|校區|校园|大学|醫院|医院|工地|在建|機場|机场|物流|农庄|陵园|墓地|别墅|別墅|山庄|山莊|古镇|古鎮")
NAME="neighbourhoods.bin"


def load_codes(city):
    out={}
    with (city/"housing.bin").open("rb") as f:
        tag,n=struct.unpack("<4sI",f.read(8))
        if tag!=b"BH01":raise ValueError("Expected housing index")
        for _ in range(n):
            key=f.read(f.read(1)[0]).decode("ascii")
            out[key]=np.fromfile(f,"u1",struct.unpack("<I",f.read(4))[0])
        if f.read(1):raise ValueError("Unexpected lot data")
    return out


def save_overlay(path,pages):
    with path.open("wb") as f:
        f.write(struct.pack("<4sI",b"HP01",len(pages)))
        for key,(total,plans) in sorted(pages.items()):
            assert len(key)<=55 and len(plans)>0
            f.write(struct.pack("B",len(key))+key.encode("ascii"))
            f.write(struct.pack("<II",total,len(plans)))
            for i,(original,rows) in sorted(plans.items()):
                f.write(struct.pack("<II",i,len(rows)))
                f.write(np.asarray(original,"<f4").tobytes())
                f.write(np.asarray(rows,"<f4").tobytes())


def load_overlay(path):
    out={}
    with path.open("rb") as f:
        tag,n=struct.unpack("<4sI",f.read(8))
        if tag!=b"HP01":raise ValueError("Expected housing overlay")
        for _ in range(n):
            key=f.read(f.read(1)[0]).decode("ascii")
            total,count=struct.unpack("<II",f.read(8))
            plans={}
            for _ in range(count):
                i,m=struct.unpack("<II",f.read(8))
                plans[i]=(np.frombuffer(f.read(40),"<f4"),np.frombuffer(f.read(40*m),"<f4").reshape(m,10))
            out[key]=(total,plans)
        if f.read(1):raise ValueError("Unexpected overlay data")
    return out


def reseat(city):
    """Follow a change of the ground. The estates keep their plans.

    The game drops an estate when the stored copy of a displaced estimate
    differs from its block, so both take the new height together.
    """
    pages=load_overlay(city/NAME)
    codes=load_codes(city)
    count=Counter()
    for key,(total,plans) in pages.items():
        with (city/(key+".blocks")).open("rb") as f:
            _,n,lon,lat,east,north=struct.unpack("<4sI4d",f.read(40))
            rows=np.fromfile(f,"<f4").reshape(n,10)
        if n!=total:raise ValueError("Stale overlay: "+key)
        for i,(source,layout) in plans.items():
            if codes[key][i]==255:raise ValueError(f"An estate of {key} stands on a cleared strip. Run a full build")
            if np.any(np.delete(source!=rows[i],2)):raise ValueError(f"Another block at {key} {i}")
            if len(layout):
                ground=housing.sample_elevation(lon+layout[:,0].astype(float)/east,lat-layout[:,1].astype(float)/north)
                move=np.abs(ground-layout[:,2])>.002
                if move.any():
                    layout=layout.copy()
                    layout[move,2]=ground[move]
                    count["estate houses"]+=int(move.sum())
            count["estate sources"]+=int(source[2]!=rows[i,2])
            plans[i]=(rows[i],layout)
    if count:save_overlay(city/NAME,pages)
    return dict(count)


def ways(cache):
    import osmium
    from map_edges import PROVINCES, contains
    seen=set()
    for area in PROVINCES:
        path=cache/(area+"-261225.osm.pbf")
        verify_source(path)
        chain=osmium.FileProcessor(str(path)).with_locations().with_filter(
            osmium.filter.EntityFilter(osmium.osm.WAY)).with_filter(
            osmium.filter.TagFilter(("landuse","residential")))
        for way in chain:
            if len(way.nodes)<4 or not way.is_closed() or way.id in seen:continue
            if way.tags.get("access")=="private" or way.tags.get("military"):continue
            outline=[(n.lon,n.lat) for n in way.nodes if n.location.valid()]
            if len(outline)<4 or outline[0]!=outline[-1]:continue
            if not contains(*outline[0]):continue
            seen.add(way.id)
            name=way.tags.get("name",way.tags.get("name:zh",""))
            yield int(way.id),name,outline


def allocate(footprints,book,fields,occupied):
    areas=defaultdict(list)
    rects=[]
    for site in book:
        e,n=scales(site["lat"])
        a,b=site["width"]*.5/e,site["height"]*.5/n
        rects.append(sp.box(site["lon"]-a,site["lat"]-b,site["lon"]+a,site["lat"]+b))
    tree=sp.STRtree(rects)
    for ident,name,coords in footprints:
        if ident in occupied or AVOID.search(name):continue
        outline=sp.Polygon(coords)
        if not outline.is_valid or not (WEST<outline.centroid.x<EAST and SOUTH<outline.centroid.y<NORTH):continue
        lon=outline.centroid.x
        lat=outline.centroid.y
        hits=tree.query(outline,predicate="within")
        if not len(hits):continue
        district=book[min(hits)]
        e,n=scales(lat)
        m2=outline.area*e*n
        if m2<4100. or m2>192000.:continue
        u,v=int((lon-WEST)*300),int((lat-SOUTH)*300)
        local,town,region=(g[v,u] for g in fields)
        density=.17*local+.44*town+.39*region
        strong=bool(name and FAMILY.search(name))
        if name.endswith(("村","镇","鄉","埔","庄")) and not strong:continue
        if (not strong and not name and density<.62) or (not strong and density<.46):continue
        if local<.05 or density<.205:continue
        areas[district["key"]].append((ident,name,outline,density))
    return areas


def subdivisions(polygon,key,profile,scale,seed):
    """Rows follow the frontage, with alternating setbacks and an open court."""
    edge=np.diff(np.asarray(polygon.minimum_rotated_rectangle.exterior.coords),axis=0)[0]
    angle=(degrees(atan2(edge[1],edge[0]))+45.)%90.-45.
    a=radians(angle)
    local=affinity.rotate(polygon,-angle,origin=(0.,0.))
    sp.prepare(local)
    left,top,right,bottom=local.bounds
    width,depth,gap,step,count=profile
    width*=scale
    depth*=max(.85,scale)
    nx=max(1,int((right-left-3.6+gap)/(width+gap)))
    nz=max(1,int((bottom-top-2.)/step)+1)
    if nz>1 and (bottom-top-depth-7.)/(nz-1)<step*.73:nz-=1
    if nx*nz<2:return []
    grid=np.indices((nz,nx))
    row=grid[0].ravel()
    col=grid[1].ravel()
    x=left+(col+.5+seed*np.where((row%2)==0,-1.,1.))*(right-left)/nx
    z=top+(row+.5)*(bottom-top)/nz
    live=sp.contains(local,sp.box(x-width*.5-1.47,z-depth*.5-1.86,x+width*.5+1.47,z+depth*.5+1.86))
    if nx*nz>=13:
        live&=np.logical_or(np.abs(x-local.centroid.x)>.158*(right-left),np.abs(z-local.centroid.y)>.143*(bottom-top))
    if np.sum(live)<2:return []
    # One palette per parcel, with bounded variations in floor count.
    c,s=cos(a),sin(a)
    n=count+((key+col+row*5)%3-1).astype(int)
    if count>10:n+=(row==0)
    palette=.18+.39*((key*731)%103)/102.+.055*((3*row+col)%3)
    return np.column_stack((x*c-z*s,x*s+z*c,x*0.,x*0.+width,.94+3.104*n,x*0.+depth,
                           x*0.-a,x*0.-1.,palette,x*0.+1.))[live]


def is_water(edges,polygon,meta):
    lon,lat,e,n=meta
    corners=sp.get_coordinates(polygon).reshape(len(polygon),5,2)[:,:4]
    points=np.concatenate((corners,corners.mean(axis=1)[:,None,:]),axis=1)
    x=np.floor((lon-WEST+points[:,:,0]/e)*STEP).astype(int)
    y=np.floor((NORTH-lat+points[:,:,1]/n)*STEP).astype(int)
    return ((np.searchsorted(edges,y*(W+1)+x,side="right")&1)>0).any(axis=1)


def profile(name,density,heights):
    typical=np.percentile(heights,70)
    if OLD.search(name) or density<.39:
        return (35.6,11.42,9.7,27.,6)
    if density>.67 and (TOWER.search(name) or typical>47.):
        return (26.9,15.08,13.9,43.5,19)
    if density>.43 and name:
        return (32.7,13.25,12.67,38.9,13)
    return (27.4,11.3,9.,27.5,7)


def district(record,items,codes,omit,sites,fields,airfields,rails,water):
    name=record["key"]
    muni=Municipal(CITY/name,{})
    rows=muni.blocks
    if len(rows)!=len(codes):raise ValueError("Stale housing: "+name)
    lon,lat,e,n=meta=(muni.lon,muni.lat,muni.east,muni.north)
    keep=(rows[:,9]==1)&(rows[:,7]<1.5)&(codes!=255)
    if omit:keep[list(omit)]=False
    if not keep.any():return {},[]
    centres=cKDTree(rows[:,:2])
    groups=[]
    for key,label,boundary,density in items:
        area=sp.Polygon((np.asarray(boundary.exterior.coords)-[lon,lat])*[e,-n])
        u,v=area.centroid.x,area.centroid.y
        idx=np.asarray(centres.query_ball_point([u,v],max(250.,area.length*.5)),dtype=np.int32)
        active=idx[keep[idx]]
        original=np.sort(active[sp.contains_xy(area,rows[active,0],rows[active,1])])
        if len(original)<(1 if label else 4):continue
        if not label and (np.mean(rows[original,4])<17. or area.area/len(original)>2800.):continue
        kind=profile(label,density,rows[original,4])
        best=[]
        count=max(3,min(78,round(area.area/(1410. if kind[-1]<=7 else 1780.))))
        for scale in (1.,.862,.74):
            for shift in (0.,-.137,.153):
                sub=subdivisions(area,key,kind,scale,shift)
                if len(sub)>len(best):best=sub
                if len(best)>=count:break
            if len(best)>=count:break
        if len(best)>=2:groups.append((key,label,area,original,best))
    if not groups:return {},[]
    entries=np.concatenate([q[4] for q in groups])
    entries[:,2]=housing.sample_elevation(lon+entries[:,0]/e,lat-entries[:,1]/n)
    with (CITY/(name+".sfc")).open("rb") as fp:
        tag,w,h=struct.unpack("<4sII",fp.read(12))
        if tag!=b"SF01":raise ValueError(name+" semantic mask")
        plane=np.frombuffer(zlib.decompress(fp.read()),"<u2").reshape(h,w)
    near=[f for f in airfields if abs(f["lon"]-lon)*e<record["width"]*.5+6700. and abs(f["lat"]-lat)*n<record["height"]*.5+6700.]
    valid=housing.approved_bounds(entries,meta,plane,rails,near,fields)
    valid&=~housing.open_land(entries,meta)&~housing.landing_clearance(entries,meta,near)
    del plane
    # Airport sight lines protect the entire roof, not just the base.
    for field in near:
        a=radians(field["heading"])
        x=entries[:,0]-(field["lon"]-lon)*e
        z=(lat-field["lat"])*n-entries[:,1]
        radius=.5*np.hypot(entries[:,3],entries[:,5])+2.
        along=x*sin(a)+z*cos(a);cross=np.abs(x*cos(a)-z*sin(a))-radius
        ahead=np.maximum(-along,along-field["length"])-radius
        ceiling=field["alt"]+np.maximum(0.,ahead)*.035+np.maximum(0.,cross-110.-.09*ahead)*.19
        valid&=(cross>175.+.13*np.maximum(0.,ahead)) | (entries[:,2]+entries[:,4]+5.2<ceiling)
    shapes=rectangles(entries)
    valid&=~is_water(water,shapes,meta)
    # Retain measured geometry, all fixed fittings and the old attached
    # wings of any estimates outside the current site.
    used=[rows]
    owners=[np.arange(len(rows))]
    for side in range(4):
        ix=np.flatnonzero(keep&((codes&(16<<side))!=0))
        used.append(housing.additions(rows[ix],side));owners.append(ix)
    fixed=rectangles(np.concatenate(used))
    reserve=housing.clearance(meta,record,sites)
    blockers=sp.STRtree(np.concatenate((fixed,np.asarray(reserve,dtype=object))))
    owner=np.concatenate(owners+[np.full(len(reserve),-1)])
    offset=0
    plans={};additions=[]
    for key,label,area,original,layout in groups:
        ids=np.arange(offset,offset+len(layout));offset+=len(layout)
        ids=ids[valid[ids]]
        if len(ids)<2 or any(int(i) in plans for i in original):continue
        if any(sp.intersects(area,other[0]) for other in additions):continue
        hits=blockers.query(shapes[ids],predicate="dwithin",distance=.92)
        blocked=np.unique(hits[0,~np.isin(owner[hits[1]],original)])
        ids=np.delete(ids,blocked)
        if len(ids)<2:continue
        # Test WL01 triangles only for shortlisted lots. This keeps depot
        # highways, ramps and narrow local access lanes open.
        x0,z0,x1,z1=area.bounds
        for ix in range(int((x0-180.)//2000),int((x1+180.)//2000)+1):
            for iz in range(int((z0-180.)//2000),int((z1+180.)//2000)+1):
                if not len(ids):break
                street=muni.road_edges((ix,iz))
                if street:
                    blocked=np.unique(street.query(shapes[ids],predicate="dwithin",distance=1.15)[0])
                    ids=np.delete(ids,blocked)
        if len(ids)<2 or len(ids)<len(original)*.301:continue
        proposal=entries[ids]
        if np.sum(proposal[:,3]*proposal[:,5])<.48*np.sum(rows[original,3]*rows[original,5]):continue
        distance=np.linalg.norm(proposal[:,None,:2]-rows[original][None,:,:2],axis=2)
        match=distance.argmin(axis=1)
        # Spatial broad phase still uses the parent cell. Never move an
        # allocated replacement outside that conservative neighbourhood.
        if np.max(distance.min(axis=1)+.5*np.hypot(proposal[:,3],proposal[:,5]))>229.:continue
        if np.max(np.bincount(match))>64:continue
        for k,i in enumerate(original):plans[int(i)]=(rows[i],proposal[match==k])
        additions.append((area,key,label,len(original),len(ids)))
    return plans,[q[1:] for q in additions]


def cook(footprints,target,only=()):
    registry=json.loads((CITY/"districts.json").read_text("utf8"))
    landmarks=json.loads((CITY/"landmarks.json").read_text("utf8"))
    bridges=json.loads((CITY/"bridge-markers.json").read_text("utf8"))
    tracks=json.loads((CITY/"rail-clearance.json").read_text("utf8"))
    airfields=json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    existing={v for p in landmarks["sites"] if p.get("housing") for v in p.get("source",())}
    fields=housing.density()
    codes=load_codes(CITY)
    groups=allocate(footprints,registry,fields,existing)
    print("Source districts",len(groups),"eligible parcels",sum(map(len,groups.values())),flush=True)
    rails=housing.rail_index()
    _,water=intervals(CITY/"metro.water")
    pages={}
    description={}
    for r in sorted(registry,key=lambda r:r["key"]):
        k=r["key"]
        if (only and k not in only) or k not in codes or k not in groups:continue
        excluded=set(landmarks["zones"].get(k,{}).get("skip",[]))
        excluded.update(tracks.get(k,{}).get("skip",[]))
        plans,changes=district(r,groups[k],codes[k],excluded,landmarks["sites"]+bridges["sites"],
                               fields,airfields,rails,water)
        if not plans:continue
        description[k]=changes
        pages[k]=(len(codes[k]),plans)
        print(k,len(changes),"lots",len(plans),"old",sum(len(v[1]) for v in plans.values()),"fitted",flush=True)
    target.mkdir(parents=True,exist_ok=True)
    save_overlay(target/NAME,pages)
    report={"format":"HP01","credit":"© OpenStreetMap contributors · ODbL 1.0",
            "districts":len(pages),"estates":sum(map(len,description.values())),
            "fitted":sum(c[3] for changes in description.values() for c in changes),
            "original":sum(c[2] for changes in description.values() for c in changes)}
    print(report,flush=True)
    report["records"]=description
    (target/"neighbourhoods.json").write_text(json.dumps(report,ensure_ascii=False,sort_keys=True,
        separators=(",",":"))+"\n",encoding="utf8",newline="\n")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only",action="append")
    parser.add_argument("--cache",type=Path,default=ROOT/"local/cache")
    parser.add_argument("--out",type=Path)
    parser.add_argument("--reseat",action="store_true",help="after city_regrade.py and housing.py: follow the new ground, no map cache needed")
    args=parser.parse_args()
    if args.reseat:
        print(json.dumps(reseat(args.out or CITY)))
        raise SystemExit
    if not args.out:parser.error("--out is needed for a build")
    cook(ways(args.cache),args.out,args.only)
