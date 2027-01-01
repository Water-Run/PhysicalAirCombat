# SPDX-License-Identifier: GPL-3.0-or-later
"""Survey public coastal tunnel approaches in the existing map.

The archive stores the centre of a portal, the first segment that
runs underneath the surface and the connecting public road. Recover
the local coastline separately. Never extend a surface lane along an
underground way. OSM data © OpenStreetMap contributors, ODbL 1.0.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import zlib

import numpy as np
import shards
from scipy.spatial import cKDTree
import shapely as sp
import street_pages


def read(path):
    return json.loads(path.read_text("utf8"))


def dump(path,value):
    path.write_text(json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(",",":"))+"\n",
                    "utf8",newline="\n")


def check_source(city,path):
    tags=dict((name,digest)for digest,name in (line.split()for line in (city/"source.sha256").read_text("ascii").splitlines()))
    sha=hashlib.sha256()
    with path.open("rb")as source:
        while part:=source.read(2**20):sha.update(part)
    if tags.get(path.name)!=sha.hexdigest():raise ValueError("Unexpected source "+path.name)


def acquire(city,cache,targets,out):
    """Read public reference features around potential gaps only."""
    import osmium
    sx,sy=100120.,110790.
    points=np.array([[p[1],p[2]] for p in targets])
    locations=cKDTree(points*[sx,sy])
    wanted=set((math.floor(20*x)+i,math.floor(20*y)+j) for x,y in points
               for i in (-1,0,1)for j in (-1,0,1))
    grouped={}
    for source in ("guangdong","fujian","taiwan","zhejiang"):
        path=cache/(source+"-261225.osm.pbf")
        check_source(city,path)
        stream=osmium.FileProcessor(str(path)).with_locations()
        stream=stream.with_filter(osmium.filter.EntityFilter(osmium.osm.WAY))
        stream=stream.with_filter(osmium.filter.KeyFilter("highway","natural","railway","tunnel","location"))
        selected=0
        for way in stream:
            if len(way.nodes)<2:continue
            first,last=way.nodes[0],way.nodes[-1]
            if not first.location.valid()or not last.location.valid():continue
            coast=way.tags.get("natural")=="coastline"
            if not coast:
                if not any((math.floor(n.lon*20),math.floor(n.lat*20))in wanted for n in (first,last)):continue
                if not any(locations.query((n.lon*sx,n.lat*sy))[0]<1. for n in (first,last)):continue
            if way.id in grouped or way.tags.get("military")or way.tags.get("access")in ("no","private"):continue
            if coast:
                line=[[n.lon,n.lat]for n in way.nodes if n.location.valid()]
                if len(line)!=len(way.nodes):continue
                grouped[way.id]=[source,"coast",line]
            else:
                tag=way.tags
                kind=tag.get("highway") or tag.get("railway")
                if not kind:continue
                inside=tag.get("tunnel")in ("yes","tunnel")or tag.get("location")=="underground"
                node_ids=[0,1,-2,-1]
                if not all(way.nodes[k].location.valid()for k in node_ids):continue
                ends=[[way.nodes[k].lon,way.nodes[k].lat]for k in node_ids]
                grouped[way.id]=[source,"bore" if inside else "lane",kind,ends,tag.get("layer"),tag.get("bridge")]
            selected+=1
        print(source,selected,"reference features",flush=True)
    with out.open("w",encoding="utf8",newline="\n")as stream:
        for ident,record in sorted(grouped.items()):
            stream.write(json.dumps([ident,*record],ensure_ascii=False,separators=(",",":"))+"\n")


GRID=np.array([100120.,110790.])
CHART=np.array([119.,26.])
ORIGIN=np.array([119.31,26.057])
METRES=np.array([100069.349705,-110788.866478])
PITCH=12000
HEADER=struct.Struct("<4sII4d")
FACINGS={"east":689375209,"west":689375211}
LANDWARD=(689375208,1434549655,909074054)


def dry_streams(path):
    """Read the terrain contact mesh by its original tangent-plane pages."""
    result={}
    with path.open("rb")as f:
        tag,n,pitch,lon,lat,dx,dy=HEADER.unpack(f.read(HEADER.size))
        if tag!=b"SI01"or pitch!=PITCH or (lon,lat,dx,-dy)!=(*ORIGIN,*METRES):
            raise ValueError("Different island projection")
        for _ in range(n):
            i,j,nf=struct.unpack("<iiI",f.read(12))
            result[i,j]=np.fromfile(f,"<f4",9*nf).reshape(-1,3,3)
        if f.read(1):raise ValueError("Trailing SI01 bytes")
    return result


def nearby_rail(city,sites):
    """Only intersecting RR02 pages. Keep track centre lines and gauge."""
    lows=np.min([np.min(s["outline"],axis=0) for s in sites],axis=0)
    highs=np.max([np.max(s["outline"],axis=0) for s in sites],axis=0)
    scale=GRID*np.array([1.,-1.])
    with shards.stream(city,"railways.rls")as f:
        magic,n=struct.unpack("<4sI",f.read(8))
        if magic!=b"RR02":raise ValueError("Unexpected railway format")
        for _ in range(n):
            x,z,code,count=struct.unpack("<iiII",f.read(16))
            centre=(np.array([x,z])+.5)*4000.
            point=CHART+centre/scale
            kind=code&7
            if kind not in (0,1,2,4)or (point<lows-.025).any()or (point>highs+.025).any():
                f.seek(count*64,1)
                continue
            offset=f.tell()
            r=np.fromfile(f,"<f4",count*16).reshape(-1,16)
            first=centre+r[:,[3,11]]
            endpoints=CHART+np.stack((first,first+r[:,[2,10]]),axis=1)/scale
            yield kind,offset,endpoints,r


def rebase_rail(city,out,ledger):
    """Refit above-grade distances without relocating the public railway.

    RR02 carries absolute deck heights plus a rise above the local ground.
    Keep those absolute track ends unchanged. A pier's contact top is also
    fixed: move the buried toe and subtract that change from its length.
    """
    import shutil
    info=read(ledger)
    sites=info["sites"]+airport_shore(city,info)
    shapes=sp.union_all([sp.Polygon(s["outline"],s.get("holes",[]))for s in sites])
    limits=shapes.buffer(.0018)
    old=dry_streams(city/"islets.shore")
    now=dry_streams(out/"islets.shore")
    old_g=grades(city/"shore-grades.bin");new_g=grades(out/"shore-grades.bin")
    path=out/"railways.rls"
    temp=path.with_suffix(".rls.stage")
    temp.write_bytes(shards.read(city,"railways.rls"))
    changed=[0,0]
    with temp.open("r+b")as stream:
        for kind,start,xy,r in nearby_rail(city,sites):
            before=r.copy()
            for k in range(1 if kind==2 else 2):
                points=xy[:,k,:]
                keep=sp.contains_xy(limits,*points.T)
                if kind==2:keep&=np.hypot(r[:,0],r[:,8])>1.
                if not keep.any():continue
                p=points[keep]
                z0=np.maximum(0.,np.maximum(elevation(p,old_g),islands_at(p,old)))
                z1=np.maximum(0.,np.maximum(elevation(p,new_g),islands_at(p,now)))
                diff=z1-z0
                use=np.abs(diff)>.0001
                indexes=np.flatnonzero(keep)[use]
                if not len(indexes):continue
                if kind==2:
                    r[indexes,7]+=diff[use]
                    r[indexes,5]-=diff[use]
                    if (r[indexes,5]<.35).any():raise ValueError("Exposed rail pier too short")
                    changed[1]+=len(indexes)
                elif kind==1:
                    high=r[indexes,7].astype(float)+k*r[indexes,6].astype(float)
                    rise=high-z1[use]
                    if (rise<.13).any():raise ValueError("Reclaimed ground crosses a rail head")
                    r[indexes,12+k]=np.copysign(rise,r[indexes,12+k])
                    changed[0]+=len(indexes)
                else:raise ValueError("A surface track or station requires a separate alignment")
            if not np.array_equal(before,r):
                stream.seek(start);stream.write(r.tobytes())
    temp.replace(path)
    print("Unmoved railway ends",changed[0],"pier bases",changed[1])


def sample_triangles(points,tri):
    """Barycentric samples over the published single precision vertices."""
    height=np.full(len(points),-6.)
    if not len(tri)or not len(points):return height
    xz=tri[:,:,[0,2]]
    tree=sp.STRtree(sp.polygons(xz))
    dest,keys=tree.query(sp.points(points))
    if not len(keys):return height
    v=tri[keys].astype(float)
    a=v[:,0,[0,2]]
    b,c=v[:,1,[0,2]]-a,v[:,2,[0,2]]-a
    d=points[dest]-a
    det=b[:,0]*c[:,1]-b[:,1]*c[:,0]
    use=np.abs(det)>1.e-8
    u=np.divide(d[:,0]*c[:,1]-d[:,1]*c[:,0],det,out=np.zeros(len(det)),where=use)
    t=np.divide(b[:,0]*d[:,1]-b[:,1]*d[:,0],det,out=np.zeros(len(det)),where=use)
    ok=use&(u>=-1.e-9)&(t>=-1.e-9)&(u+t<=1.+1.e-9)
    values=v[:,0,1]*(1.-u-t)+v[:,1,1]*u+v[:,2,1]*t
    np.maximum.at(height,dest[ok],values[ok])
    return height


def islands_at(points,library):
    metric=(points-ORIGIN)*METRES
    elevated=np.full(len(points),-6.)
    for (i,j),mesh in library.items():
        local=metric-(np.array([i,j])+.5)*PITCH
        for_this=np.flatnonzero((abs(local)<PITCH*1.15).all(axis=1))
        if not len(for_this):continue
        result=sample_triangles(local[for_this],mesh)
        elevated[for_this]=np.maximum(elevated[for_this],result)
    return elevated


def grades(path):
    raw=path.read_bytes()
    tag,x,y,w,h,r,n=struct.unpack("<4s5HI",raw[:18])
    if tag!=b"SG01" or r!=900 or len(raw)!=18+6*n:raise ValueError(path)
    records={k:after-before for k,before,after in struct.iter_unpack("<IbB",raw[18:])}
    return x,y,w*r+1,records


def elevation(points,table):
    from civic_geometry import surface
    ox,oy,w,records=table
    height=np.asarray([surface(y,x)for x,y in points])
    uv=(points-[ox,oy])*900.
    i,j=np.floor(uv).astype(int).T
    a,b=uv.T-[i,j]
    first=i+j*w
    for key,weight in ((first,(1.-a)*(1.-b)),(first+1,a*(1.-b)),
                       (first+w,(1.-a)*b),(first+w+1,a*b)):
        height+=weight*np.array([records.get(int(k),0)for k in key])
    return height


def candidates(city,controls):
    """Check the measured openings actually stored, including rail entries."""
    from civic_geometry import surface
    opens=read(controls)["portals"]
    points=[]
    with (city/"portals.batches").open("rb")as stream:
        magic,n=struct.unpack("<4sI",stream.read(8))
        if magic!=b"TP01":raise ValueError("Unrecognised portal archive")
        for _ in range(n):
            x,z,count=struct.unpack("<iiI",stream.read(12))
            body=np.fromfile(stream,"<f4",16*count).reshape(-1,16)
            points.extend(body[:,[3,11]]+np.array([x+.5,z+.5])*12000.)
    tree=cKDTree(points)
    distances,_=tree.query([row[0]for row in opens])
    gaps=[]
    for idx in np.flatnonzero(distances>.5):
        (u,v),_,_,rail=opens[idx];x,y=119.+u/GRID[0],26.-v/GRID[1]
        if surface(y,x)<=0.:gaps.append([int(idx),float(x),float(y),rail])
    return gaps


def verified_ways(controls,source,items):
    """A road must have one tunnel and one uniquely matching surface end."""
    axes=read(controls)["portals"]
    points=np.array([[x,y]for _,x,y,_ in items])
    tree=cKDTree(points*GRID)
    links=[[]for _ in items]
    shores={}
    with source.open(encoding="utf8")as stream:
        for line in stream:
            record=json.loads(line)
            if record[2]=="coast":
                if record[0]in FACINGS.values() or record[0]in LANDWARD:shores[record[0]]=record[3]
                continue
            ident,district,role,kind,trace,layer,bridge=record
            for i,j in ((0,1),(-1,-2)):
                dist,k=tree.query(np.array(trace[i])*GRID)
                if dist>.08:continue
                links[k].append((ident,district,role,kind,trace[i],trace[j],layer,bridge))
    result=[]
    for q,candidates_ in zip(items,links):
        index,x,y,rail=q
        bores=[v for v in candidates_ if v[2]=="bore"]
        lanes=[v for v in candidates_ if v[2]=="lane" and v[3]!="construction"]
        if rail or len(lanes)!=1 or len(bores)!=1:continue
        bore=bores[0];lane=lanes[0]
        if bore[4]!=lane[4] or bore[3]!=lane[3]or lane[7]not in (None,"no"):continue
        u,v,width,_=axes[index]
        axis=(np.asarray(bore[5])-bore[4])*[GRID[0],-GRID[1]]
        before=(np.asarray(lane[5])-lane[4])*[GRID[0],-GRID[1]]
        if min(np.linalg.norm(axis),np.linalg.norm(before))<.01:continue
        turn=float(axis@before)/np.linalg.norm(axis)/np.linalg.norm(before)
        if turn>-.68:continue
        result.append(dict(index=index,source=bore[1],tunnel=bore[0],road=lane[0],
                           point=bore[4],direction=bore[5],width=width,kind=bore[3]))
    return result,shores


def survey(city,controls,cache,raw,ledger):
    items=candidates(city,controls)
    if not raw.is_file():acquire(city,cache,items,raw)
    links,shapes=verified_ways(controls,raw,items)
    coords=np.asarray([p["point"]for p in links])
    profile=elevation(coords,grades(city/"shore-grades.bin"))
    relief=islands_at(coords,dry_streams(city/"islets.shore"))
    qualified=[]
    for i,p in enumerate(links):
        p["bed_m"]=round(float(profile[i]),3)
        p["top_m"]=round(float(max(relief[i],profile[i])),3)
        for tag,osm in FACINGS.items():
            if sp.contains_xy(sp.Polygon(shapes[osm]),*p["point"]):
                p["site"]=tag
                qualified.append(p)
    selected=[{"site":tag,"coast":osm,"outline":shapes[osm],
               "entries":[v for v in qualified if v["site"]==tag]} for tag,osm in FACINGS.items()]
    for entry in selected:
        count=len(entry["entries"])
        if count!=(6 if entry["site"]=="east"else 2):raise ValueError("Unmatched portal")
    dump(ledger,dict(credit="© OpenStreetMap contributors · ODbL 1.0",
                     unrepresented=len(items),paired=len(links),sites=selected,
                     mainland=[dict(coast=key,outline=shapes[key])for key in LANDWARD]))
    print(len(items),"low gaps",len(links),"unique paired public roads",len(qualified),"island entries")
    return links


def write(path,content):
    # A staging area can share unchanged files with a packaged map.
    tmp=path.with_suffix(path.suffix+".stage")
    tmp.write_bytes(content)
    tmp.replace(path)


def geometry(site):
    # The east coast is the surveyed seaward boundary of a peninsula.
    # Its end-to-end chord is an *inland* limit on this local repair.
    # Never close an arbitrary open coastline from a downloaded extract.
    vertices=np.array(site["outline"],float)
    metric=(vertices-ORIGIN)*METRES
    cell=np.floor(metric.mean(axis=0)/PITCH).astype(int)
    offset=(cell+.5)*PITCH
    area=sp.Polygon(metric-offset,[(np.asarray(hole)-ORIGIN)*METRES-offset for hole in site.get("holes",[])])
    if not area.is_valid or area.is_empty:raise ValueError("Incorrect shore outline")
    if site["site"]=="west" and not np.array_equal(vertices[0],vertices[-1]):
        raise ValueError("Open western island")
    if site["site"]in FACINGS and site["coast"]!=FACINGS[site["site"]]:raise ValueError("Incorrect island source")
    if np.abs(metric-offset).max()>=PITCH:raise ValueError("Unexpectedly large shore patch")
    return area,tuple(cell),offset


def land_roads(city,site):
    area,key,offset=geometry(site)
    corners=np.asarray(site["outline"])
    extent=np.ptp(corners,axis=0)
    target=corners.min(axis=0)+extent*.5
    paths=[]
    for district in read(city/"districts.json"):
        if (abs(district["lon"]-target[0])>district["width"]/190000.+extent[0]*.5+.002 or
                abs(district["lat"]-target[1])>district["height"]/214000.+extent[1]*.5+.002):
            continue
        name=district["key"]
        info=read(city/(name+".json"))
        lat,lon=info["origin"]
        origin=([lon,lat]-ORIGIN)*METRES-offset
        factor=np.abs(METRES)/info["scale"]
        with street_pages.open_pages(city/(name+".roads")) as f:
            magic,count=struct.unpack("<4sI",f.read(8))
            if magic!=b"WL01":raise ValueError(name)
            for _ in range(count):
                _,_,nv,ni,length,n=struct.unpack("<ii4I",f.read(24))
                raw=zlib.decompress(f.read(n))
                if len(raw)!=length or length!=nv*40+ni*4:raise ValueError("Invalid road page")
                points=np.frombuffer(raw,"<f4",nv*3).reshape(-1,4,3)
                uv=np.frombuffer(raw,"<f4",nv*2,32*nv).reshape(-1,4,2)
                # Deck walls are negative tags. The highest recovered bank
                # is 1.25 m, so keep a margin above that when selecting ramps.
                low=(uv[:,0,0]>0.)&(np.min(points[:,:,1]-uv[:,:,1],axis=1)<1.85)
                if not low.any():continue
                samples=points[low][:,:,[0,2]].astype(float)*factor+origin
                polygons=sp.polygons(samples)
                selected=polygons[sp.intersects(polygons,area)]
                paths.extend(p for p in selected if p.is_valid and p.area>.001)
    if not paths and site["site"]!="mainland":raise ValueError("No matching low road")
    return area,key,offset,paths


def axis(entry):
    from civic_geometry import scales
    x,y=entry["point"]
    scale=np.asarray(scales(y))
    v=(np.asarray(entry["direction"])-entry["point"])*scale
    return v/np.linalg.norm(v)


def island_surface(city,site):
    """A worked embankment with low cuttings on the existing lane datum.

    The local stock highway has a 66 mm wearing surface in the renderer
    and the collision model. Preserve that surface and the absolute grades
    of the existing decks. The exposed roadbed occupies the lower half of
    the wearing allowance. Banks rise only outside the cut. No low ramp
    is displaced or buried by replacing an entire SRTM sample block.
    """
    area,key,offset,paths=land_roads(city,site)
    cap=1.25
    bed=.066*.5
    road=sp.union_all(paths,grid_size=.002)
    apron=[]
    for entry in site["entries"]:
        point=(entry["point"]-ORIGIN)*METRES-offset
        if not area.contains(sp.Point(point)):raise ValueError("Exposed mouth is not on land")
        if road.distance(sp.Point(point))>1.51:raise ValueError("Portal lacks connected pavement")
        u=axis(entry)*np.array([1.,-1.])
        apron.append(sp.LineString([point-u*8.,point+u*12.]).buffer(entry["width"]*.5+1.8,quad_segs=3))
    # A viaduct can land next to the highway. Retain its low bearings
    # as approach cuttings, and refit pier foot elevations separately.
    for records in nearby_rail(city,[site]):
        if records[0]!=1:continue
        _,_,points,rows=records
        low=(np.min(np.abs(rows[:,12:14]),axis=1)<4.7)
        if not low.any():continue
        local=(points[low]-ORIGIN)*METRES-offset
        curves=sp.linestrings(local)
        keep=sp.dwithin(curves,area,16.)
        if keep.any():apron.append(sp.union_all(curves[keep]).buffer(6.,quad_segs=2))
    flat=sp.union_all([road,*apron],grid_size=.002).buffer(2.2,quad_segs=2).simplify(.08)
    # Identical contour vertices on either side of every change in
    # gradient. Cut the embankment into short faces before tessellation.
    crest=flat.buffer(13.,quad_segs=3).simplify(.12)
    inner=area.buffer(-5.,quad_segs=3)
    partitions=[]
    for land in (inner,area.difference(inner)):
        for value in (land.intersection(flat),land.intersection(crest).difference(flat),land.difference(crest)):
            if value.area>.001:partitions.append(value)
    faces=[]
    spacing=50.
    for part in partitions:
        x,z,r,b=part.bounds
        u,v=np.meshgrid(np.arange(math.floor(x/spacing)*spacing,r,spacing),
                        np.arange(math.floor(z/spacing)*spacing,b,spacing))
        blocks=sp.box(u.ravel(),v.ravel(),u.ravel()+spacing,v.ravel()+spacing)
        for region in sp.get_parts(sp.intersection(blocks,part,grid_size=.001)):
            if not isinstance(region,sp.Polygon)or region.area<.001:continue
            tri=sp.get_parts(sp.constrained_delaunay_triangles(region))
            if len(tri):faces.append(sp.get_coordinates(tri).reshape(-1,4,2)[:,:3])
    points,index=np.unique(np.concatenate(faces).reshape(-1,2),axis=0,return_inverse=True)
    samples=sp.points(points)
    coast=sp.distance(samples,area.boundary)
    trench=sp.distance(samples,flat)
    level=np.minimum(np.clip(coast*.25,0.,cap),np.minimum(cap,bed+trench*(cap-bed)/13.))
    level[coast<.002]=0.
    surface=np.column_stack((points[:,0],level,points[:,1])).astype("<f4")
    triangles=surface[index.ravel()].reshape(-1,3,3)
    a,b=(triangles[:,1:]-triangles[:,:1]).transpose(1,0,2)
    signed=a[:,2]*b[:,0]-a[:,0]*b[:,2]
    reversed_=signed<0.
    triangles[reversed_]=triangles[reversed_][:,[0,2,1]]
    triangles=triangles[np.abs(signed)>.00001]
    estimate=float(np.abs(signed).astype(float).sum())*.5
    if abs(estimate-area.area)>3.:raise ValueError("Reclaimed area disagrees with the shore")
    return key,triangles,area.area


def cover(city,out,ledger):
    info=read(ledger)
    pages=dry_streams(city/"islets.shore")
    doc=read(city/"islets.json")
    if "coastal_entries"in doc:raise ValueError("Use the original pre-portal shoreline")
    for site in info["sites"]+airport_shore(city,info):
        key,mesh,extent=island_surface(city,site)
        shape=sp.Polygon(site["outline"],site.get("holes",[]))
        # Replace only the earlier inferred contour on the western
        # island, where the default exposed-rock profile covered the road.
        previous=0.
        for block,old in ([] if site["site"]=="mainland" else list(pages.items())):
            shift=(np.array(block)+.5)*PITCH
            pos=(old[:,:,[0,2]].mean(axis=1,dtype=float)+shift)/METRES+ORIGIN
            mask=sp.contains_xy(shape,*pos.T)
            if not mask.any():continue
            if site["site"]!="west":raise ValueError("Unexpected existing dry mesh")
            a,b=(old[mask,1:]-old[mask,:1]).transpose(1,0,2)
            previous+=float(np.abs(a[:,2]*b[:,0]-a[:,0]*b[:,2]).astype(float).sum())*.5
            pages[block]=old[~mask]
        if site["site"]=="west" and abs(extent-previous)>2.:
            raise ValueError("Original western landmass changed")
        pages[key]=np.concatenate([pages.get(key,np.empty((0,3,3),"<f4")),mesh])
        doc["area_m2"]+=round(extent-previous)
        print(site["site"],"reclamation",len(mesh),"faces",round(extent,1),"square metres",flush=True)
    pages={k:v for k,v in pages.items()if len(v)}
    doc["coastal_entries"]=sum(len(r["entries"])for r in info["sites"])
    doc["cells"]=len(pages)
    doc["triangles"]=sum(len(v)for v in pages.values())
    body=bytearray(HEADER.pack(b"SI01",len(pages),PITCH,*ORIGIN,METRES[0],-METRES[1]))
    for key,mesh in sorted(pages.items()):
        body.extend(struct.pack("<iiI",*key,len(mesh)))
        body.extend(mesh.tobytes())
    doc["bytes"]=len(body)
    write(out/"islets.shore",body)
    write(out/"islets.json",(json.dumps(doc,sort_keys=True,indent=2)+"\n").encode())
    return pages


def tie_overview(city,out,ledger):
    """Match shared coarse/detail samples without shifting low ramp bearings."""
    from civic_geometry import surface
    raw=(city/"shore-grades.bin").read_bytes()
    tag,ox,oy,w,h,r,n=struct.unpack("<4s5HI",raw[:18])
    if tag!=b"SG01" or r!=900 or w!=12 or h!=8 or n*6+18!=len(raw):
        raise ValueError("Expected the western SG01 archive")
    grades_={k:(a,b)for k,a,b in struct.iter_unpack("<IbB",raw[18:])}
    added=[]
    info=read(ledger)
    for site in info["sites"]+airport_shore(city,info):
        polygon=sp.Polygon(site["outline"],site.get("holes",[]))
        x,y,right,top=polygon.bounds
        for i in range(math.ceil(x*75.),math.floor(right*75.)+1):
            for j in range(math.ceil(y*75.),math.floor(top*75.)+1):
                point=sp.Point(i/75.,j/75.)
                if not polygon.contains(point):continue
                before=round(surface(point.y,point.x))
                entry=(j*12-oy*r)*(w*r+1)+(i*12-ox*r)
                if before>0 or entry in grades_:continue
                if polygon.boundary.distance(point)*99000.<45. and site["site"]!="mainland":
                    raise ValueError("Coarse point is too close to the seaward edge")
                # The shared 1/75-degree elevation post uses the lowest
                # supported SG01 grade. Other low posts, particularly
                # under approaching decks, retain their original heights.
                grades_[entry]=(before,3)
                added.append((i,j))
    body=bytearray(struct.pack("<4s5HI",tag,ox,oy,w,h,r,len(grades_)))
    for entry,(before,after) in sorted(grades_.items()):
        body+=struct.pack("<IbB",entry,before,after)
    write(out/"shore-grades.bin",body)
    print("Shared terrain posts",len(added))
    return added


def entry_site(entry,coast):
    """Open portal and splayed retaining edges in its surveyed approach frame."""
    from civic_geometry import Site,PLAIN,STONE,ROOF,LOUVRE,LAMP,CANOPY
    x,y=entry["point"]
    # The sampled grade is immutable input. Where the old DEM lay below
    # sea level, the new shore carries the lower half of the road surface.
    grade=max(.033,entry["bed_m"])
    s=Site("shore_entry_"+str(entry["tunnel"]),"深中通道出入口",y,x,base=grade,
           source=["w"+str(v)for v in (coast,entry["road"],entry["tunnel"])],
           near=2100.,far=12600.)
    ux,uy=axis(entry)
    width=entry["width"]
    half=width*.5+.37
    high=5.35
    lane=max(0.,entry["bed_m"])+.066-grade
    with s.at(angle=math.degrees(math.atan2(-uy,ux))):
        # No slab or fake wall across the opening. The public approach
        # touches the portal at X=0, then the lane descends out of sight.
        for u,v in ((-.075,1.2),(1.2,4.),(4.,8.3),(8.3,12.6)):
            floor=[(p,lane+.002-.018*max(p-2.,0.),r)for p,r in
                   ((u,-half),(v,-half),(v,half),(u,half))]
            s.face(floor,"50565b" if u<1.2 else "31373a",PLAIN,up=True)
        # The 5.35 m opening matches the stock road portal convention.
        # End supports sit beneath the roadway datum. The elevated ramp
        # that passes one inlet remains clear of the forward lintel.
        for side in (-1.,1.):
            z=side*(half+.38)
            s.box(6.4,(high-1.48)*.5,z,11.8,high+1.48,.76,"acb0a9",STONE,solid=True)
            s.box(.77,(high-.71)*.5,z,.87,high+.73,.893,"c6c9c2",STONE,solid=True)
            for j in range(3):
                x0,x1=-10.+3.5*j,-6.5+3.5*j
                def edge(t):return side*(half+.38+.47*(.5-t)/10.5)
                def level(t):return .62+1.37*((10.+t)/10.5)**2
                positions=[(t,edge(t)+v)for t,v in
                           ((x0,-.39),(x1,-.39),(x1,.39),(x0,.39))]
                s.loft([(u,-1.17,v)for u,v in positions],
                       [(u,level(u),v)for u,v in positions],
                       "a2a6a3",STONE,roof="c4c6c5",roof_style=CANOPY,solid=True)
                with s.detail():
                    s.beam((x0,level(x0)+.041,edge(x0)),(x1,level(x1)+.041,edge(x1)),
                           .103,"d9c892",PLAIN)
            with s.detail():
                for j in range(4):
                    s.box(1.72+2.42*j,high-.34,side*(half-.055),1.69,.16,.17,
                          "eee3bb",LAMP)
                for j in range(5):
                    s.box(.287,.63+j*.638,z,.095,.221,.926,"d4a64e" if j%2 else "404747",PLAIN)
        s.box(6.4,high+.342,0.,11.8,.684,2.*half+1.74,"a8afad",STONE,
              roof="8b938e",roof_style=ROOF,solid=True,floor=True)
        s.box(.525,high+.356,0.,.713,1.,2.*half+2.02,"c8c8bd",STONE,solid=True,floor=True)
        # The sloping cover rejoins the local bed behind the mouth.
        z=half+.84
        shell=[(12.19,high+.68,-z),(23.2,-.094,-z),(23.2,-.094,z),(12.19,high+.68,z)]
        bottom=[(u,v-.59,t)for u,v,t in shell]
        s.loft(bottom,shell,"8d928d",STONE,roof="777f74",roof_style=ROOF,solid=True)
        s.face(bottom,"3b4042",PLAIN)
        for side in (-1.,1.):
            cheek=[(x,t) for x,t in ((11.87,side*(z-.73)),(23.2,side*(z-.73)),
                                       (23.2,side*z),(11.87,side*z))]
            shell=[(x,high+.637 if x<12. else .041,t) for x,t in cheek]
            s.loft([(x,-1.2,t)for x,t in cheek],shell,"888e8b",STONE,solid=True)
            # Splayed backfill alongside the cut, tied to both the
            # hidden foundation and the portal's sloping roof.
            foot=[(x,-1.15,t)for x,t in ((.61,side*(z+.03)),(22.9,side*(z+.03)),
                                            (22.9,side*(z+1.34)),(.61,side*(z+1.34)))]
            shoulder=[(x,.08 if j in (1,2,3) else 2.87,t)for j,(x,_,t)in enumerate(foot)]
            s.loft(foot,shoulder,"7c8961",PLAIN,roof="778456",roof_style=PLAIN,solid=True)
            with s.detail():
                for j in range(3):
                    s.box(2.1+3.63*j,high+.187,side*(half+.893),
                          .453,.43,.224,"646e6e",STONE)
                s.box(6.1,1.24,side*(half-.033),11.96,.307,.083,"d6c696",PLAIN)
                s.box(6.,3.3,side*(half+.767),11.66,.45,.054,"567686",PLAIN)
                s.box(1.01,high+.853,side*half,.731,.45,.68,"9ba39f",STONE)
        with s.detail():
            for side in (-1.,1.):
                s.box(4.31,high+.88,side*half,4.74,.415,.54,"626e77",LOUVRE)
            for j in range(2 if width>11. else 1):
                u=(j-.5)*width*.47 if width>11. else 0.
                s.box(.041,high-.253,u,.283,.464,1.58,"454f52",PLAIN)
                s.box(-.109,high-.226,u,.051,.173,1.02,"aae8b7",LAMP)
    return s


def authored(ledger=None):
    source=ledger or Path(__file__).with_name("coastal_entries.json")
    return [entry_site(g,site["coast"])for site in read(source)["sites"]for g in site["entries"]]


def attach(city,out,ledger):
    """Append only the new groups. Preserve all prior bytes and offsets."""
    blobs,info=shards.models(city)
    if any(v["key"].startswith("shore_entry_")for v in info["sites"]):
        raise ValueError("A pre-repair map is required")
    target=out/"landmarks.lmk"
    tmp=target.with_suffix(".lmk.stage")
    tmp.write_bytes(blobs["landmarks.lmk"])
    (out/"communities.lmk").write_bytes(blobs["communities.lmk"])
    with tmp.open("ab")as data:
        for s in authored(ledger):
            entry=s.dump(data,data)
            info["sites"].append(entry)
            print(entry["key"],entry["solids"][1],"solids",flush=True)
    tmp.replace(target)
    info["bytes"]=target.stat().st_size
    info["sha256"]=hashlib.sha256(target.read_bytes()).hexdigest()
    write(out/"landmarks.json",(json.dumps(info,sort_keys=True,separators=(",",":"),ensure_ascii=False)+"\n").encode())


def airport_shore(city,info):
    """Fill sub-datum gaps on the continuously surveyed mainland shore.

    The small east site is on an open coastline, with both ends adjoining
    the mainland. Continue along those connected ways to the adjacent
    public approaches. Retain only actual elevation gaps. Clip inland
    water and restrict the repair to the published coastline's land side.
    """
    from scipy.ndimage import binary_dilation
    from civic_streets import shore_intervals
    first,second,last=info["mainland"]
    east=next(s for s in info["sites"]if s["site"]=="east")
    if ([first["coast"],second["coast"],last["coast"]]!=list(LANDWARD)
        or first["outline"][-1]!=east["outline"][0] or second["outline"][0]!=east["outline"][-1]
        or second["outline"][-1]!=last["outline"][0]):
        raise ValueError("Lost a shoreline continuation")
    coast=first["outline"]+second["outline"]+last["outline"][1:]
    right,top=np.max(coast,axis=0)+1./900.
    # Close inland only. The artificial east site shares the same seam.
    land=sp.Polygon(coast+[[right,coast[-1][1]],[right,top],[coast[0][0],top]])
    if not land.is_valid:raise ValueError("Bad mainland closure")
    index,w,h,west,north,step=shore_intervals()
    x0,y0,x1,y1=land.bounds
    x,z=np.meshgrid(np.arange(math.floor(x0*step),math.ceil(x1*step)),
                    np.arange(math.floor(y0*step),math.ceil(y1*step)))
    lon,lat=(x+.5)/step,(z+.5)/step
    inside=sp.contains_xy(land,lon,lat)
    xy=np.column_stack((lon[inside],lat[inside]))
    values=elevation(xy,grades(city/"shore-grades.bin"))
    dry=np.zeros(inside.shape,bool)
    dry[inside]=values<=0.
    dry=binary_dilation(dry,iterations=2)
    col=x-int(west*step)
    row=int(north*step)-1-z
    submerged=np.searchsorted(index,row*(w+1)+col,side="right")%2==1
    mask=dry&~submerged
    rects=[]
    for i,row in enumerate(mask):
        for left,last in np.flatnonzero(np.diff(np.r_[0,row,0])).reshape(-1,2):
            rects.append(sp.box(x[i,left]/step,z[i,left]/step,
                                (x[i,last-1]+1)/step,(z[i,left]+1)/step))
    converted=sp.intersection(land,sp.union_all(rects))
    result=[]
    for part in sorted(sp.get_parts(converted),key=lambda p:p.bounds):
        if not isinstance(part,sp.Polygon) or part.area<.0000003:continue
        # Do not add small disconnected spots without an approach road.
        piece=part.simplify(.0000002)
        site=dict(site="mainland",coast=first["coast"],outline=list(piece.exterior.coords),
                  holes=[list(h.coords)for h in piece.interiors],entries=[])
        if land_roads(city,site)[3]:result.append(site)
    return result


def write_inventory(path,items,links):
    """A geometric pre-screen. No coordinates or user state enter this file."""
    import csv
    matched={v["index"]:v for v in links}
    with path.open("w",encoding="utf8",newline="")as stream:
        out=csv.writer(stream,lineterminator="\n")
        out.writerow(["source_index","extract","kind","surface_way","tunnel_way","review"])
        for index,_,_,rail in items:
            entry=matched.get(index)
            if entry is None:
                out.writerow([index,"","railway" if rail else "road","","",
                              "separate_rail" if rail else "unresolved_connection"])
            else:
                out.writerow([index,entry["source"],entry["kind"],entry["road"],entry["tunnel"],
                              entry["site"]+"_shore" if "site" in entry else
                              "other_dry" if entry["top_m"]>0. else "other_low"])


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--city",type=Path,required=True)
    parser.add_argument("--controls",type=Path)
    parser.add_argument("--cache",type=Path)
    parser.add_argument("--reference",type=Path)
    parser.add_argument("--ledger",type=Path,default=Path(__file__).with_suffix(".json"))
    parser.add_argument("--survey",type=Path)
    parser.add_argument("--out",type=Path)
    args=parser.parse_args()
    if args.survey:
        if not args.controls or not args.reference or not args.cache:
            parser.error("--survey requires --controls, --cache and --reference")
        items=candidates(args.city,args.controls)
        links=survey(args.city,args.controls,args.cache,args.reference,args.ledger)
        write_inventory(args.survey,items,links)
    if args.out:
        if args.out.resolve()==args.city.resolve():parser.error("Use a separate staging directory")
        args.out.mkdir(exist_ok=True,parents=True)
        tie_overview(args.city,args.out,args.ledger)
        cover(args.city,args.out,args.ledger)
        rebase_rail(args.city,args.out,args.ledger)
        attach(args.city,args.out,args.ledger)
    if not(args.survey or args.out):parser.error("Specify --survey or --out")


if __name__=="__main__":
    main()
