# SPDX-License-Identifier: GPL-3.0-or-later
"""Preserve thin surface rivers between adjacent water contact pixels.

Use the same OSM source as strait_water.py. Work in the WT02 grid, where
each row uses half-open wet intervals. WG02 is the exact 2x2 coverage of
that same grid. Leave uncharted cells, covered conduits and runways alone.

--dykes does the reverse for the banks between ponds. A cell is wet where its
centre lies in the water, so a bank thinner than a cell falls apart into dots.
"""
import argparse
import json
from pathlib import Path
import struct

import numpy as np

from strait_pages import CITY, ROOT, WEST, NORTH, WIDTH, HEIGHT, STEP, Pages, Reader, verify_source


from strait_pages import WATER_TAG, WATER_COLUMN

W,H=WIDTH*STEP,HEIGHT*STEP


def crossings(a,b):
    """Cells to either side of every vertical grid-line crossing."""
    first=np.floor(a[:,0]).astype(int)
    last=np.floor(b[:,0]).astype(int)
    n=np.abs(first-last)
    ids=np.repeat(np.arange(len(a)),n)
    offset=np.arange(len(ids))-(np.cumsum(n)-n)[ids]
    x=np.minimum(first[ids],last[ids])+1+offset
    t=(x-a[ids,0])/(b[ids,0]-a[ids,0])
    y=np.floor(a[ids,1]+t*(b[ids,1]-a[ids,1])).astype(int)
    return np.stack((np.r_[x-1,x],np.r_[y,y]),axis=1)


def supercover(a,b):
    xy=np.vstack((np.floor(a).astype(int),np.floor(b).astype(int),
                  crossings(a,b),crossings(a[:,::-1],b[:,::-1])[:,::-1]))
    x,y=xy.T
    use=(x>=0)&(x<W)&(y>=0)&(y<H)
    return np.unique(y[use]*(W+1)+x[use])


def evidence(cache):
    import osmium
    cells=[]
    from map_edges import SOURCES, owned
    for name in (path.name for path in SOURCES):
        path=cache/name
        verify_source(path)
        keep=osmium.filter.KeyFilter("waterway")
        ends=[]
        for way in osmium.FileProcessor(str(path)).with_locations().with_filter(keep):
            if not way.is_way():continue
            t=way.tags
            if t.get("waterway")!="river":continue
            if any(t.get(k,"no") not in ("no","false","0") for k in
                   ("tunnel","covered","bridge","intermittent","seasonal","disused")):continue
            if t.get("layer","0").startswith("-"):continue
            coords=[(p.lon,p.lat) for p in way.nodes if p.location.valid()]
            if len(coords)<2:continue
            ends.extend(zip(coords[:-1],coords[1:]))
        if not ends:continue
        # Ignore segments wholly outside the flight region before splitting
        # into grid crossings. No page clipping at internal atlas boundaries.
        p=(np.asarray(ends)-[WEST,NORTH])*[STEP,-STEP]
        valid=np.all((p.min(axis=1)<[W,H])&(p.max(axis=1)>=0.),axis=1)
        cells.append(supercover(p[valid,0],p[valid,1]))
        print(name,len(ends),"edges",len(cells[-1]),"cells",flush=True)
    cells=np.unique(np.concatenate(cells))
    return cells[owned(WEST+(cells%(W+1)+.5)/STEP,NORTH-(cells//(W+1)+.5)/STEP)]


def intervals(path):
    with path.open("rb") as f:
        header=f.read(36)
        if struct.unpack("<4sII3d",header)!=(WATER_TAG,W,H,WEST,NORTH,STEP):
            raise ValueError("Unsupported water archive")
        offsets=np.fromfile(f,"<u4",H+1)
        edges=np.fromfile(f,WATER_COLUMN)
    if len(edges)!=offsets[-1] or np.any(offsets%2):raise ValueError("Broken wet interval")
    index=np.repeat(np.arange(H),np.diff(offsets).astype(int))*(W+1)+edges
    if np.any(np.diff(index)<=0):raise ValueError("Overlapping wet intervals")
    return header,index


def dry_only(cells,edges):
    return cells[np.searchsorted(edges,cells,side="right")%2==0]


def exclude_structures(cells,city):
    keep=np.ones(len(cells),bool)
    x,y=cells%(W+1),cells//(W+1)
    lon,lat=WEST+(x+.5)/STEP,NORTH-(y+.5)/STEP
    for field in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
        dx=(lon-field["lon"])*100120.
        dz=(lat-field["lat"])*110790.
        heading=np.radians(field["heading"])
        across=dx*np.cos(heading)-dz*np.sin(heading)
        along=dx*np.sin(heading)+dz*np.cos(heading)
        keep[(np.abs(across)<178.)&(along>-470.)&(along<field["length"]+470.)]=False
    # Preserve previously dry lots. Only a deck, station platform, pier
    # or other explicitly elevated structure may straddle the wet cells.
    for zone in json.loads((city/"districts.json").read_text("utf8")):
        with (city/(zone["key"]+".blocks")).open("rb") as f:
            _,n,lon0,lat0,east,north=struct.unpack("<4sI4d",f.read(40))
            v=np.fromfile(f,"<f4").reshape(n,10)
        live=v[:,9]<2.
        u=(lon0-WEST+v[live,0].astype(float)/east)*STEP
        w=(NORTH-lat0+v[live,1].astype(float)/north)*STEP
        hits=np.floor(w).astype(int)*(W+1)+np.floor(u).astype(int)
        where=np.minimum(np.searchsorted(cells,hits),len(cells)-1)
        keep[where[cells[where]==hits]]=False
    return cells[keep]


def preserve_pavement(cells,city):
    """Do not extend water onto the mapped surface of a road at grade."""
    from road_lamps import road_pages
    from road_corridors import GRID
    keep=np.ones(len(cells),bool)
    for zone in json.loads((city/"districts.json").read_text("utf8")):
        for xy,deck,grade,_,_ in road_pages(city,zone["key"]):
            flat=np.mean(deck-grade,axis=1)<.058
            if not flat.any():continue
            # Probe both shoulders and the centre of each road section.
            # Decks retain the separate channel underneath them.
            p=xy[flat]
            left=p[:,[0,3]]
            right=p[:,[1,2]]
            probes=np.concatenate((left,right,.5*(left+right)))
            probes=np.concatenate((probes.reshape(-1,2),probes.mean(axis=1)))
            x,y=np.floor((probes/GRID+[119.-WEST,NORTH-26.])*STEP).astype(int).T
            address=y*(W+1)+x
            loc=np.minimum(len(cells)-1,np.searchsorted(cells,address))
            keep[loc[cells[loc]==address]]=False
    print("Dry surface road cells retained",int((~keep).sum()),flush=True)
    return cells[keep]


def build(city,output,cells):
    header,edges=intervals(city/"metro.water")
    dry=dry_only(cells,edges)
    selected=exclude_structures(dry,city) if len(dry) else dry
    if len(selected):selected=preserve_pavement(selected,city)
    total=update_cells(city,output,header,edges,selected,1)
    print(len(cells),"surface river cells,",len(dry),"missing,",len(selected),"added,",total,"total")


def dry_strips(city,output):
    """Remove only wet cells overlapping a graded runway and its shoulder.

    Test in metres at the centre of each cell, including its half diagonal
    so oblique strips never get a wet corner. The small margin deliberately
    excludes the approach corridor and does not fill offshore water.
    """
    from civic_geometry import scales
    header,edges=intervals(city/"metro.water")
    selected=[]
    for field in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
        lat,lon=field["lat"],field["lon"]
        east,north=scales(lat)
        a=np.radians(field["heading"])
        s,c=np.sin(a),np.cos(a)
        u=field["length"]
        margin=np.hypot(east,north)*.5/STEP+4.
        x=(lon-WEST)*STEP
        y=(NORTH-lat)*STEP
        m=int(np.ceil((field["width"]*.5+margin)*STEP/min(east,north)))+2
        dx=int(round(s*u/east*STEP))
        dy=int(round(-c*u/north*STEP))
        cols=np.arange(max(0,int(x)+min(dx,0)-m),min(W,int(x)+max(dx,0)+m+1))
        rows=np.arange(max(0,int(y)+min(dy,0)-m),min(H,int(y)+max(dy,0)+m+1))
        e=(cols+.5-x)*east/STEP
        n=(y-.5-rows[:,None])*north/STEP
        along=e*s+n*c
        side=e*c-n*s
        j,i=np.nonzero((along>=-margin)&(along<=u+margin)&(np.abs(side)<=field["width"]*.5+margin))
        cells=rows[j]*(W+1)+cols[i]
        wet=cells[np.searchsorted(edges,cells,side="right")%2==1]
        if len(wet):print(field["id"],field["end"],len(wet),"overlapping water cells")
        selected.extend(wet)
    if selected:
        update_cells(city,output,header,edges,np.unique(selected),-1)
    return len(selected)


DYKE=24.    # m, between two waters. A wider bank has cell centres on it all along.
BLOCK=16    # boxes to a degree, whole cells each
FINE=6      # samples across a cell


def thin_banks(box,ponds,others):
    """Cells of a box, rows from the north, that lie in a pond but carry a thin bank on a sixth or more.

    Shapes are in degrees and may reach beyond the box. A cell in any other water stays wet."""
    import shapely as sp
    from rasterio.features import rasterize
    from rasterio.transform import from_bounds
    west,south,east,north=box
    n=STEP//BLOCK
    metres=np.array([111320.*np.cos(np.radians(.5*(south+north))),110790.])
    local=lambda g:sp.transform(g,lambda p:(p-[west,south])*metres)
    width,height=(east-west)*metres[0],(north-south)*metres[1]
    ponds,others=(sp.clip_by_rect(local(g),-60.,-60.,width+60.,height+60.) for g in (ponds,others))
    water=sp.union_all(np.concatenate((ponds,others)))
    banks=sp.difference(sp.buffer(sp.buffer(water,.5*DYKE,quad_segs=4),-.5*DYKE,quad_segs=4),water)
    def raster(shapes,size):
        shapes=[g for g in np.atleast_1d(shapes) if not sp.is_empty(g) and sp.area(g)>0.]
        if not shapes:return np.zeros((size,size),np.uint8)
        return rasterize(shapes,out_shape=(size,size),transform=from_bounds(0.,0.,width,height,size,size),dtype="uint8")
    share=raster(banks,n*FINE).reshape(n,FINE,n,FINE).sum(axis=(1,3))
    return (share*6>=FINE*FINE)&(raster(ponds,n)>0)&(raster(others,n)==0)


def _box(key):
    i,j=key
    box=(WEST+i/BLOCK,NORTH-(j+1)/BLOCK,WEST+(i+1)/BLOCK,NORTH-j/BLOCK)
    import shapely as sp
    near=sp.box(box[0]-.001,box[1]-.001,box[2]+.001,box[3]+.001)
    y,x=np.nonzero(thin_banks(box,*(t.geometries[t.query(near,predicate="intersects")] for t in _box.trees)))
    n=STEP//BLOCK
    return (y+j*n).astype(np.int64)*(W+1)+x+i*n


def dykes(city,output,cache,jobs):
    """Dry the cells under the thin banks between ponds. Rivers keep theirs."""
    import multiprocessing
    import shapely as sp
    from map_edges import PROVINCES
    from reclaimed import ponds
    header,edges=intervals(city/"metro.water")
    _box.trees=ponds(cache,PROVINCES,(WEST,NORTH-HEIGHT,WEST+WIDTH,NORTH))
    b=(sp.bounds(_box.trees[0].geometries)-[WEST,NORTH,WEST,NORTH])*[BLOCK,-BLOCK,BLOCK,-BLOCK]
    low,high=np.floor(b[:,[0,3]]).astype(int),np.floor(b[:,[2,1]]).astype(int)
    keys=sorted({(i,j) for (x,y),(u,v) in zip(low,high) for i in range(max(x,0),min(u,WIDTH*BLOCK-1)+1)
                 for j in range(max(y,0),min(v,HEIGHT*BLOCK-1)+1)})
    with multiprocessing.get_context("fork").Pool(jobs) as pool:
        cells=np.unique(np.concatenate(pool.map(_box,keys,chunksize=4)))
    wet=cells[np.searchsorted(edges,cells,side="right")%2==1]
    wet=wet[~np.isin(wet,evidence(cache))]
    total=update_cells(city,output,header,edges,wet,-1)
    recount(city,output)
    print(len(_box.trees[0]),"ponds in",len(keys),"boxes,",len(wet),"cells of thin banks dried,",total,"wet cells left")


def recount(city,output):
    """The record of the river bridges counts the chords with water under the middle."""
    from road_corridors import offsets
    from road_rivers import wet_centres
    text=(city/"bridge-profiles.json").read_text("utf8")
    rivers=json.loads(text)["rivers"]
    middle=[]
    for key,parts in rivers["routes"].items():
        rows=np.fromfile(city/(key+".spans"),"<f4",offset=8).reshape(-1,25)[:,:24].reshape(-1,2,4,3)
        points=np.concatenate([rows[a:a+n] for a,n in parts])[:,:,:2].mean(axis=(1,2),dtype=float)
        profile=json.loads((city/(key+".json")).read_text("utf8"))
        origin,scale=offsets(profile["origin"][1],profile["origin"][0],*profile["scale"])
        middle.append(points[:,::2]*scale+origin)
    count=int(wet_centres(output,np.concatenate(middle)).sum())
    entry='"wet_chords": %d'
    if text.count(entry%rivers["wet_chords"])!=1:raise ValueError("Unexpected bridge record")
    (output/"bridge-profiles.json").write_text(text.replace(entry%rivers["wet_chords"],entry%count),"utf8")
    print("river chords over water",rivers["wet_chords"],"->",count)


def update_cells(city,output,header,edges,selected,sign):
    # Symmetric difference cancels boundaries between adjacent cells.
    # All additions are dry and all removals are wet on input.
    index,multiplicity=np.unique(np.r_[edges,selected,selected+1],return_counts=True)
    index=index[multiplicity%2==1]
    counts=np.bincount(index//(W+1),minlength=H)
    if np.any(counts%2) or len(counts)!=H:raise ValueError("Open water interval")
    column=index%(W+1)
    folded=column[1::2]-column[::2]
    if folded.sum()!=sign*len(selected)+(edges[1::2]-edges[::2]).sum():
        raise ValueError("Unexpected change in water area")
    output.mkdir(parents=True,exist_ok=True)
    offsets=np.r_[0,counts.cumsum()].astype("<u4")
    atlas=Reader(city/"metro.grid")
    if (atlas.tag,atlas.channels,atlas.divisions,atlas.edge)!=(b"WG02",1,1,STEP//2):
        raise ValueError("Expected matching coverage map")
    pages=Pages(b"WG02",STEP//2,1)
    u,v=selected%(W+1),selected//(W+1)
    tiles=u//STEP+(HEIGHT-1-v//STEP)*WIDTH
    for j in range(HEIGHT):
        for i in range(WIDTH):
            hit=tiles==i+j*WIDTH
            old=atlas.read(i,j)
            if old is None and not hit.any():continue
            if old is not None:image=old.copy()
            else:image=np.zeros((STEP//2,STEP//2,1),np.uint8)
            op=np.add if sign>0 else np.subtract
            op.at(image[:,:,0],((v[hit]%STEP)//2,(u[hit]%STEP)//2),63)
            if image.max()>252:raise ValueError("Mismatched water atlas")
            pages.add(i,j,image)
    pages.save(output/"metro.grid")
    (output/"metro.water").write_bytes(header+offsets.tobytes()+column.astype(WATER_COLUMN).tobytes())
    return int(folded.sum())


if __name__=="__main__":
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--city",type=Path,default=CITY)
    ap.add_argument("--output",type=Path,required=True)
    ap.add_argument("--cache",type=Path,default=ROOT/"local/cache")
    ap.add_argument("--dry-strips",action="store_true",help="Remove wet runway cells in both simulation layers")
    ap.add_argument("--dykes",action="store_true",help="Keep the banks between ponds that are thinner than a cell")
    ap.add_argument("--jobs",type=int,default=1)
    args=ap.parse_args()
    if args.dykes:
        dykes(args.city,args.output,args.cache,args.jobs)
    elif args.dry_strips:
        dry_strips(args.city,args.output)
    else:
        build(args.city,args.output,evidence(args.cache))
