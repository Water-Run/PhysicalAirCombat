# SPDX-License-Identifier: GPL-3.0-or-later
"""Resolve street-scale residential estimates into collision-safe groups.

Data in data/city is a separate ODbL database (© OpenStreetMap contributors).
All inputs are in the distribution. Only BL01 estimates get modifiers. Each
code is indexed before platform, landmark and rail omissions. Geometry is
expanded in aircombat/housing.hpp for both the stream and the solid world.
"""
from __future__ import annotations
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from functools import lru_cache
from pathlib import Path
from strait_pages import Reader, WEST, SOUTH, WIDTH, HEIGHT
import struct
import zlib

import numpy as np
import shards
from scipy.ndimage import uniform_filter
import shapely as sp

from civic_geometry import CITY, ROOT, scales, tile
from civic_clearance import rectangles


PLACES = Reader(CITY/"grounds.grid")
if PLACES.channels!=4 or PLACES.divisions!=8 or PLACES.tag!=b"FG01":
    raise ValueError("Unexpected civic ground layer")


@lru_cache(maxsize=32)
def protected(i,j):
    if not 0<=i<PLACES.columns or not 0<=j<PLACES.rows:return np.ones((1,1),bool)
    tile = PLACES.read(i,j)
    if tile is None:return np.zeros((1,1),bool)
    return (tile[:,:,3]>160)|(tile[:,:,0]>159)


def open_land(items,meta):
    lon,lat,e,n = meta
    x = (lon-WEST+items[:,0].astype(float)/e)*8.
    y = (lat-SOUTH-items[:,1].astype(float)/n)*8.
    page = np.floor(x).astype(int)+128*np.floor(y).astype(int)
    omit = np.zeros(len(items),bool)
    for key in np.unique(page):
        i,j = int(key%128),int(key//128)
        group = page==key
        tile = protected(i,j)
        ix = np.clip(((x[group]-i)*len(tile)).astype(int),0,len(tile)-1)
        iz = np.clip(((1.-y[group]+j)*len(tile)).astype(int),0,len(tile)-1)
        omit[group] = tile[iz,ix]
    return omit


def sample_elevation(x, y):
    # ACD1 has a common edge and the same datum as our contact queries.
    code = np.floor(x).astype(int)+256*np.floor(y).astype(int)
    result = np.empty_like(x)
    for page in np.unique(code):
        select = code == page
        grid = tile(int(page//256), int(page%256))
        u = (x[select] % 1.) * (len(grid)-1)
        v = (y[select] % 1.) * (len(grid)-1)
        a,b = u.astype(int),v.astype(int)
        s,t = u-a,v-b
        result[select] = ((1-t)*((1-s)*grid[b,a]+s*grid[b,a+1]) +
                          t*((1-s)*grid[b+1,a]+s*grid[b+1,a+1]))
    return result


def density():
    raw = np.fromfile(ROOT/"data/surface/classes.bin", np.uint8).reshape(HEIGHT,WIDTH,300,300)
    area = (raw.transpose(0,2,1,3).reshape(HEIGHT*300,WIDTH*300)&31).astype(np.float32)/25.
    # A small cluster with one intensively built cell in a mountain
    # valley is different from the same cell in the middle of a city.
    return area, uniform_filter(area,5), uniform_filter(area,17)


def rail_index():
    segments = []
    with shards.stream(CITY,"railways.rls") as stream:
        magic,n = struct.unpack("<4sI",stream.read(8))
        if magic!=b"RR02":raise ValueError("Missing rail geometry")
        for _ in range(n):
            i,j,kind,count = struct.unpack("<iiII",stream.read(16))
            data = np.fromfile(stream,"<f4",count*16).reshape(-1,16)
            if kind&7 not in (0,1,4):continue
            a = data[:,[3,11]]+[(i+.5)*4000,(j+.5)*4000]
            segments.append(np.stack((a,a+data[:,[2,10]]),axis=1))
        if stream.read(1):raise ValueError("Trailing rail data")
    return sp.STRtree(sp.linestrings(np.concatenate(segments)))


def additions(items,side):
    # Keep these four local footprints identical to housing::emit. Low
    # outbuildings flank a lane or form a shallow rear court. Leave a
    # narrow alley on the sides and a deeper yard in front or behind.
    wing = items.copy()
    sign = 1 if side%2 else -1
    w = np.full(len(items),7.5) if side<2 else np.minimum(9.5,.8*items[:,3])
    d = np.minimum(10.5,.92*items[:,5]) if side<2 else np.full(len(items),6.8)
    x = sign*(.5*(items[:,3]+w)+.85) if side<2 else sign*.37*(items[:,3]-w)
    z = sign*.27*(items[:,5]-d) if side<2 else sign*(.5*(items[:,5]+d)+2.2)
    c,s = np.cos(items[:,6]),np.sin(items[:,6])
    wing[:,0] += x*c+z*s
    wing[:,1] += z*c-x*s
    wing[:,3], wing[:,5] = w,d
    return wing


def limits(data,fields,lon,lat,e,n):
    u = ((lon+data[:,0].astype('f8')/e-WEST)*300.).astype(int)
    v = ((lat-data[:,1].astype('f8')/n-SOUTH)*300.).astype(int)
    u=np.clip(u,0,WIDTH*300-1)
    v=np.clip(v,0,HEIGHT*300-1)
    local,town,region = [a[v,u] for a in fields]
    # The unit is one neighbourhood. Adjacent plots share a storey
    # distribution, without drawing administrative borders on terrain.
    edge = .17*local+.44*town+.39*region
    small = (region<.095)|(edge<.19)
    medium = (region<.265)|(edge<.385)
    rank = data[:,8]
    levels = np.select([small,medium,edge<.58],
        [1+np.floor(3.4*rank),2+np.floor(4.9*rank),3+np.floor(8.7*rank)],default=0)
    # Avoid isolated towers over a thin strip of otherwise low buildings.
    levels = np.where((data[:,3]<14.)&(levels==0)&(edge<.72),6+np.floor(rank*6.),levels)
    code = levels.astype(np.uint8)
    capped = (levels>0)&(data[:,4]>.9+3.16*levels+.001)
    code[~capped] = 0
    height = np.where(capped,.9+3.16*levels,data[:,4])
    return code,height,small,medium,edge


def landing_clearance(items, meta, airports):
    """Keep procedural housing out of the paved strip and approach-light bars.

    Entries are unfitted BL01 estimates only. Existing mapped structures
    are retained and must be checked separately when siting lights.
    """
    lon, lat, e, n = meta
    x, z = items[:, 0].astype(float), items[:, 1].astype(float)
    radius = np.hypot(items[:, 3], items[:, 5]) * .5
    reserved = np.zeros(len(items), dtype=bool)
    for site in airports:
        origin_x, origin_z = (site["lon"] - lon) * e, (lat - site["lat"]) * n
        if (origin_x < x.min(initial=0.) - 5400. or origin_x > x.max(initial=0.) + 5400.
                or origin_z < z.min(initial=0.) - 5400. or origin_z > z.max(initial=0.) + 5400.):
            continue
        angle = np.radians(site["heading"])
        east, north = x-origin_x, origin_z-z
        along = east*np.sin(angle) + north*np.cos(angle)
        across = np.abs(east*np.cos(angle) - north*np.sin(angle))
        outside = np.maximum(-along, along - site["length"])
        # Infield and the crossbar envelope, including attached yards.
        pavement = (outside < radius + 70.) & (across < radius + site["width"]*.5 + 28.)
        light_lane = (outside < radius + 920.) & (across < radius + 31.)
        reserved |= pavement | light_lane
    return reserved


def approved_bounds(item,meta,plane,rails,places,fields):
    lon,lat,e,n = meta
    x,z,w,d,turn = (item[:,i].astype(float) for i in (0,1,3,5,6))
    c,s = np.abs(np.cos(turn)),np.abs(np.sin(turn))
    dx,dz = (w*c+d*s)*.5+.65,(w*s+d*c)*.5+.65
    h,b = plane.shape
    a0,a1 = np.floor((x-dx)/4+b/2).astype(int),np.floor((x+dx)/4+b/2).astype(int)
    b0,b1 = np.floor((z-dz)/4+h/2).astype(int),np.floor((z+dz)/4+h/2).astype(int)
    ok = (a0>=3)&(a1<b-3)&(b0>=3)&(b1<h-3)
    # The .sfc mask includes water, parks and road reservations. Do not
    # use the UV of the centre alone when the lot straddles a road.
    for i in range(int((a1-a0).max(initial=0))+1):
        for j in range(int((b1-b0).max(initial=0))+1):
            ix = np.flatnonzero(ok&(a0+i<=a1)&(b0+j<=b1))
            ok[ix] &= plane[b0[ix]+j,a0[ix]+i]==0
    ll,lt = lon+x/e,lat-z/n
    ok &= (ll>=WEST+.001)&(ll<WEST+WIDTH-.001)&(lt>=SOUTH+.001)&(lt<SOUTH+HEIGHT-.001)
    row=np.clip(((lt-SOUTH)*300).astype(int),0,HEIGHT*300-1)
    col=np.clip(((ll-WEST)*300).astype(int),0,WIDTH*300-1)
    ok &= fields[0][row,col] > .035
    for sx,sz in [(-1,-1),(1,-1),(-1,1),(1,1)]:
        ix = np.flatnonzero(ok)
        ground = sample_elevation(ll[ix]+sx*dx[ix]/e,lt[ix]-sz*dz[ix]/n)
        ok[ix] &= (ground>.4)&(np.abs(ground-item[ix,2])<1.96)
    for field in places:
        da,db = (ll-field["lon"])*e,(field["lat"]-lt)*n
        angle = np.radians(field["heading"])
        along = da*np.sin(angle)-db*np.cos(angle)
        across = da*np.cos(angle)+db*np.sin(angle)
        ok &= (np.abs(across)>378.)|(along< -420.)|(along>field["length"]+420.)
    ix = np.flatnonzero(ok)
    near = rails.query(sp.points((ll[ix]-119.)*100120.,(26.-lt[ix])*110790.),
                       predicate="dwithin",distance=19.)[0]
    ok[ix[near]] = False
    return ok



def clearance(meta,box,sites):
    lon,lat,e,n = meta
    masks = []
    for site in sites:
        x,z = (site["lon"]-lon)*e,(lat-site["lat"])*n
        if abs(x)>box["width"]*.5+2500. or abs(z)>box["height"]*.5+2500.:continue
        a,b = scales(site["lat"])
        for contour in site.get("clear",[]):
            masks.append(sp.Polygon(np.asarray(contour)*[e/a,n/b]+[x,z]))
        for u,v,w,d,angle in site.get("clearance",[]):
            # Bridge anchors use a site-local plane. Reserve the full
            # diagonal, including any rotation of the authored foundation.
            r = np.hypot(w,d)*.5+3.
            masks.append(sp.box(x+u-r,z+v-r,x+u+r,z+v+r))
    return masks


def district(box,fields,rails,sites,airfields):
    key = box["key"]
    path = CITY/key
    stats = Counter()
    with path.with_suffix(".blocks").open("rb") as stream:
        magic,total,*meta = struct.unpack("<4sI4d",stream.read(40))
        if magic!=b"BL01" or total!=box["boxes"]:raise ValueError("Stale block count "+key)
        rows = np.fromfile(stream,"<f4").reshape(total,10)
    src = np.flatnonzero((rows[:,9]==1)&(rows[:,7]<1.5))
    if not len(src):return key,b"",stats
    base = rows[src]
    lon,lat,e,n = meta
    code,height,small,medium,edge = limits(base,fields,*meta)
    green = open_land(base,meta) | landing_clearance(base,meta,airfields)
    stats["open parcels"] = int(green.sum())
    stats["lowered"] = int(np.count_nonzero(code))
    stats["rural"] = int(small.sum())
    stats["town"] = int((medium&~small).sum())
    stats["urban"] = int((~medium).sum())
    rank = base[:,8]
    candidates = ~green&(height<19.)&(base[:,3]<26.)&(base[:,5]<16.)&(base[:,2]>.5)
    # Orientation follows the local street. Change length and side of
    # each row, alternating rear courts with narrow frontages.
    shape = (np.floor(rank*83)+np.floor(base[:,3])).astype(int)
    selected = []
    for side in range(4):
        chance = np.where(small,.88,np.where(medium,.78,.585))
        if side>=2:chance *= np.where(small,.71,.48)
        side_seed = ((shape*37+side*31+side*shape*13)%101)*.01
        idx = np.flatnonzero(candidates&(side_seed<chance))
        if len(idx):selected.append((idx,side))
    if selected:
        original = np.concatenate([k for k,_ in selected])
        side = np.concatenate([np.full(len(k),j) for k,j in selected])
        wing = np.concatenate([additions(base[k],j) for k,j in selected])
        with path.with_suffix(".sfc").open("rb") as f:
            tag,w,h = struct.unpack("<4sII",f.read(12))
            if tag!=b"SF01" or w*4!=box["width"] or h*4!=box["height"]:
                raise ValueError("Surface projection "+key)
            plane = np.frombuffer(zlib.decompress(f.read()),"<u2").reshape(h,w)
        fields_near = [a for a in airfields if abs(a["lon"]-lon)*e<box["width"]*.5+5400.
                      and abs(a["lat"]-lat)*n<box["height"]*.5+5400.]
        ok = approved_bounds(wing,meta,plane,rails,fields_near,fields)
        ok &= ~open_land(wing,meta) & ~landing_clearance(wing,meta,fields_near)
        del plane
        ix = np.flatnonzero(ok)
        blocks = rectangles(rows)
        clear = clearance(meta,box,sites)
        if clear:blocks = np.concatenate((blocks,np.asarray(clear)))
        tests = rectangles(wing[ix])
        tree = sp.STRtree(blocks)
        hit = tree.query(tests,predicate="dwithin",distance=.53)[0]
        ok[ix[hit]] = False
        # Resolve neighbours competing for the same space in a stable
        # order, independent of tree iteration order or worker count.
        survivors = np.flatnonzero(ok[ix])
        boxes = tests[survivors]
        a,b = sp.STRtree(boxes).query(boxes,predicate="dwithin",distance=.56)
        keep = a>b
        ok[ix[survivors[a[keep]]]] = False
        np.bitwise_or.at(code,original[ok],(16<<side[ok]).astype(np.uint8))
        stats["added"] = int(ok.sum())
        stats["groups"] = int(np.count_nonzero(code>=16))
        if sum(int(v).bit_count() for v in code>>4)!=stats["added"]:
            raise ValueError("Repeated attached house "+key)
    codes = np.zeros(total,np.uint8)
    code[green]=255  # reserved FG01 exclusion, never a storey count
    codes[src] = code
    return key,codes.tobytes() if np.any(codes) else b"",stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output",type=Path,default=CITY/"housing.bin")
    parser.add_argument("--extra",type=Path,action="append",default=[])
    parser.add_argument("--jobs",type=int,default=3)
    parser.add_argument("--check",action="store_true")
    parser.add_argument("--only",nargs="+")
    args = parser.parse_args()
    if (args.only or args.extra) and args.output.resolve()==(CITY/"housing.bin").resolve():
        parser.error("Use a separate --output for a subset or additional exclusion masks")
    zones = json.loads((CITY/"districts.json").read_text("utf8"))
    airports = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    sites = []
    for doc in [CITY/"landmarks.json",CITY/"bridge-markers.json",*args.extra]:
        if doc.exists():sites += json.loads(doc.read_text("utf8"))["sites"]
    fields,rails = density(),rail_index()
    if args.only:zones = [v for v in zones if v["key"] in args.only]
    stats = Counter()
    content = bytearray()
    n = 0
    def cook(box):
        return district(box,fields,rails,sites,airports)
    with ThreadPoolExecutor(max_workers=min(6,max(1,args.jobs))) as pool:
        for i,(key,codes,counts) in enumerate(pool.map(cook,zones)):
            if i%100==0:print(i,key,counts,flush=True)
            stats.update(counts)
            if not codes:continue
            n += 1
            content.extend(bytes([len(key)])+key.encode("ascii")+struct.pack("<I",len(codes))+codes)
    payload = struct.pack("<4sI",b"BH01",n)+bytes(content)
    if args.check:
        if payload!=args.output.read_bytes():raise ValueError("Stale residential archive")
    else:args.output.write_bytes(payload)
    print(n,len(payload),stats,hashlib.sha256(payload).hexdigest())


if __name__=="__main__":
    main()
