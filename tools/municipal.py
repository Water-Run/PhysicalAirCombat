# SPDX-License-Identifier: GPL-3.0-or-later
"""Stream public footprints, roads, and urban estimates across the Fuzhou relation."""
from collections import defaultdict
from pathlib import Path
import argparse,json,math,struct,zlib
import numpy as np
from rasterio.features import rasterize
from shapely.geometry import box,Point
import shapely
import shapely.affinity
import city,roadways
from metro_source import STAGE,admin_area

BASE=city.ROOT
OUTPUT=city.OUTPUT
CENTRAL=[dict(key="fuzhou",lon=119.31,lat=26.057,width=32000,height=24000)]+city.REGIONS
from strait_pages import WEST,SOUTH,WIDTH,HEIGHT
FIELDS=np.fromfile(BASE/"data/surface/classes.bin",np.uint8).reshape(HEIGHT,WIDTH,300,300)
def extent(region):
    x,y=region["lon"],region["lat"]
    q=1.-.00669437999014*math.sin(math.radians(y))**2
    east=city.A*math.cos(math.radians(y))/math.sqrt(q)
    north=city.A*(1.-.00669437999014)/q**1.5
    dx=region["width"]/(2*east);dy=region["height"]/(2*north)
    return box(x-dx,y-dy,x+dx,y+dy)
def sectors(zone):
    patch=shapely.union_all([extent(item) for item in CENTRAL])
    # The angular tiles meet at a shared geographic address. A small
    # overlap allows roads to be clipped beyond their proper endpoints.
    for iy in range(10):
        for ix in range(13):
            x=118.25+(ix+.5)*.2
            y=25.0+(iy+.5)*.17
            tile=box(x-.1,y-.085,x+.1,y+.085)
            if zone.intersection(tile).difference(patch).area<.000002:continue
            q=1.-.00669437999014*math.sin(math.radians(y))**2
            w=city.A*math.cos(math.radians(y))/math.sqrt(q)*.2
            h=city.A*(1.-.00669437999014)/q**1.5*.17
            yield dict(key=f"fz{ix:02}{iy:02}",lon=round(x,6),lat=round(y,6),
                       width=int(math.ceil(w/8.)*8),height=int(math.ceil(h/8.)*8))

def partition(sections, source=None):
    bounds=[extent(s).buffer(.0004) for s in sections]
    tree=shapely.STRtree(bounds)
    files=[(STAGE/(i["key"]+".data")).open("w",encoding="utf8") for i in sections]
    with (source or STAGE/"public.jsonl").open(encoding="utf8") as records:
        for line in records:
            values=json.loads(line)
            array=np.asarray(values[1],np.float64)
            if not len(array):continue
            rect=box(*array.min(axis=0),*array.max(axis=0))
            for i in tree.query(rect):files[i].write(line)
    for file in files:file.close()
def read_tile(key):
    data={k:[] for k in ["buildings","roads","water","line_water","parks","urban","restricted"]}
    with (STAGE/(key+".data")).open(encoding="utf8") as source:
        for line in source:
            kind,points,*args=json.loads(line)
            if kind not in ("roads","line_water"):
                args[0]=[[city.xy(*v) for v in ring] for ring in args[0]]
            data[kind].append([[city.xy(*v) for v in points],*args])
    return data

def cover(xs,zs):
    lon=city.LON+(xs+.5-city.W*.5)*city.CELL/city.EAST
    lat=city.LAT-(zs+.5-city.H*.5)*city.CELL/city.NORTH
    # Edge districts are rounded outward to a whole number of 4 m
    # samples. Never wrap an outside column to the opposite map coast.
    u=np.clip(np.floor((lon-WEST)*300.).astype(int),0,WIDTH*300-1)
    v=np.clip(np.floor((lat-SOUTH)*300.).astype(int),0,HEIGHT*300-1)
    return FIELDS[v//300,u//300,v%300,u%300]

def streets(catalog):
    # Tangents from street segments orient access roads and adjacent housing.
    angle=np.zeros((city.H//28+2,city.W//28+2),np.float32)
    priority=np.zeros_like(angle)
    for pts,width,bridge,_ in catalog["roads"]:
        if len(pts)<2 or bridge:continue
        for (x,z),(u,v) in zip(pts,pts[1:]):
            line=math.hypot(x-u,z-v)
            if line<1.:continue
            heading=-math.atan2(v-z,u-x)
            n=max(1,math.ceil(line/85.))
            if n>1500:continue
            for k in range(n):
                i,j=city.ij(x+(u-x)*(k+.5)/n,z+(v-z)*(k+.5)/n)
                if width>priority[i//28,j//28]:
                    angle[i//28,j//28]=heading
                    priority[i//28,j//28]=width
    return angle,priority

def add_blocks(scene,catalog,masks,core):
    roads,green,urban,occupied,excluded=masks
    source=scene.rand
    # Build a conservative mask at 4m. Bridges and grade-separated road
    # reservations must also exclude the infill, including the approach.
    from shapely.geometry import LineString
    spans=[(LineString(pts).buffer(1.8+width*.53,quad_segs=1),255)
           for pts,width,bridge,_ in catalog["roads"] if bridge]
    if spans:
        reserved=rasterize(spans,out_shape=roads.shape,transform=city.TRANSFORM,dtype="uint8")[::-1]
        np.maximum(occupied,reserved,out=occupied)
    available=np.maximum.reduce([roads,green,occupied,excluded])
    angles,priority=streets(catalog)
    # Test sample points in blocks, culling water, forest and unoccupied
    # areas before doing any geometry work. The low five cover bits count
    # WorldCover built-up samples in the corresponding 1/300 degree cell.
    for top in range(0,city.H,288):
        yy,xx=np.mgrid[top:min(top+288,city.H):4,0:city.W:4]
        xs=xx.ravel()+source.integers(0,3,xx.size)
        zs=yy.ravel()+source.integers(0,3,yy.size)
        valid=(xs>=6)&(zs>=6)&(xs<city.W-6)&(zs<city.H-6)
        xs=xs[valid];zs=zs[valid]
        # Signed arithmetic is essential: 0 - 1 in uint8 wraps to 255.
        density=(cover(xs,zs)&31).astype(np.int16)
        use=urban[zs,xs]
        built=np.where(use>0,.83,np.clip((density-1)*.036,0.,1.))
        near=priority[zs//28,xs//28]
        built*=np.where((use>0)|(near>0)|(density>=9),1.,.57)
        keep=(source.random(len(xs))<built)&(available[zs,xs]==0)
        order=source.permutation(np.flatnonzero(keep))
        for k in order:
            i,j=int(zs[k]),int(xs[k])
            if available[i,j]:continue
            kind=int(use[k]); urban_count=int(density[k])
            col,row=j//28,i//28
            block=(col*117+row*712)%151
            turn=angles[row,col] if near[k] else math.radians((block%34)-16)
            if block%4==1:turn+=math.pi*.5
            x=(j+.5)*city.CELL-city.HALF_W
            z=(i+.5)*city.CELL-city.HALF_H
            size=source.random()
            # Low-rise townhouses, walk-ups and apartment groups share
            # coherent orientation, setbacks and make-up within a street.
            w=source.uniform(8.8,13.2) if size<.54 else source.uniform(15.1,25.4)
            d=source.uniform(7.6,11.6) if size<.54 else source.uniform(9.6,14.8)
            if kind==3:w*=1.51;d*=1.47
            c,s=abs(math.cos(turn)),abs(math.sin(turn))
            dw=int(math.ceil((w*c+d*s+.8)/8.));dh=int(math.ceil((w*s+d*c+.8)/8.))
            if min(i-dh,j-dw)<0:continue
            sub=available[i-dh:i+dh+1,j-dw:j+dw+1]
            if sub.any():continue
            base=scene.ground.height(x,z)
            if base<.71 or (base>289 and not kind and urban_count<12):continue
            slope=max(abs(scene.ground.height(x+dx,z+dz)-base) for dx,dz in ((dw*4,dh*4),(-dw*4,-dh*4)))
            if slope>3.7:continue
            hot=urban_count>=13 and (base<51 or kind>0)
            high=size>.58 and (hot or kind==2)
            levels=(4+block%5+int(source.integers(0,4))) if high else int(source.integers(1,5))
            if high and block%6==2 and core:levels+=7+block%12
            if kind==2:levels+=4+block%7
            if kind==3:levels=2+block%3
            height=min(110.,levels*3.16+.9)
            style=2 if kind==3 else 1 if kind==2 or height>=57 else 0
            shade=float(source.random())
            scene.block(x,z,base,w,height,d,float(turn),style,shade,1)
            scene.stats["infill"]+=1
            sub[:]=242

def build_one(region,zone,core,override):
    city.set_region(region)
    city.OVERRIDDEN[:]=[(d["lon"],d["lat"],d["width"],d["height"]) for d in override]
    key=region["key"]
    if core and city.STAGE.exists():data=json.loads(city.STAGE.read_text("utf8"))
    else:data=read_tile(key)
    if not core and not any(data.values()):
        xx,yy=np.meshgrid(np.arange(0,city.W,30),np.arange(0,city.H,30))
        if (cover(xx,yy)&31).max()<4:return None
    masks=city.surface(data)
    if not core:
        outer=shapely.affinity.affine_transform(zone,[city.EAST,0.,0.,-city.NORTH,
                                              -city.LON*city.EAST,city.LAT*city.NORTH])
        valid=rasterize([(outer,1)],out_shape=(city.H,city.W),transform=city.TRANSFORM,dtype="uint8")[::-1]
        masks[4][valid==0]=255
    scene=city.District()
    scene.rand=np.random.default_rng(350100+sum((i+1)*ord(c) for i,c in enumerate(key)))
    scene.measured(data,masks[4],masks[1])
    roadways.build(scene,data,masks[4],city.ij,city.BOUNDS,OUTPUT/(key+".roads"))
    add_blocks(scene,data,masks,core)
    if not scene.boxes and not scene.stats.get("road_m") and not core:return None
    from filter_estates import refine,MODEL
    census={"model":MODEL}
    scene.boxes=refine(np.asarray(scene.boxes,dtype="<f4").reshape(-1,10),
                       city.LON,city.LAT,city.EAST,city.NORTH,census)
    scene.stats["infill"]=int(np.count_nonzero(scene.boxes[:,9]==1))
    scene.write(census)
    print(key,len(scene.boxes),"volumes",len(scene.spans),"deck spans",flush=True)
    return dict(region,boxes=len(scene.boxes),spans=len(scene.spans),buildings=scene.stats["buildings"],infill=scene.stats["infill"])

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--only")
    parser.add_argument("--partition",action="store_true")
    parser.add_argument("--core",action="store_true")
    parser.add_argument("--outer",action="store_true")
    args=parser.parse_args()
    zone=admin_area()
    outer=list(sectors(zone))
    if not args.core and (not all((STAGE/(item["key"]+".data")).exists() for item in outer) or args.partition):partition(outer)
    registry=[];already=[]
    for r in CENTRAL+outer:
        main_area=r in CENTRAL
        selected=not args.only or args.only==r["key"]
        if args.core and not main_area:selected=False
        if args.outer and main_area:selected=False
        if selected:
            print("Loading",r["key"],flush=True)
            report=build_one(r,zone,main_area,already)
            if report is not None:registry.append(report)
        if main_area:already.append(r)
    label="wards" if args.core else "outer" if args.outer else "all"
    if not args.only:
        (STAGE/(label+".json")).write_text(json.dumps(registry,indent=1,ensure_ascii=False),encoding="utf8")
        if (STAGE/"wards.json").exists() and (STAGE/"outer.json").exists() and label!="all":
            registry=sum([json.loads((STAGE/(k+".json")).read_text("utf8")) for k in ("wards","outer")],[])
        elif label!="all":return
        (OUTPUT/"districts.json").write_text(json.dumps(registry,indent=1,ensure_ascii=False)+"\n",encoding="utf8")
        print("Total",len(registry),"sectors",sum(r["boxes"] for r in registry),"objects",flush=True)
if __name__=="__main__":main()
