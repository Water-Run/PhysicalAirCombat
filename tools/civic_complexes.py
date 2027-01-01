# SPDX-License-Identifier: GPL-3.0-or-later
"""Resolve large untagged footprints into terraces and separate wings.

The broad-footprint check leaves measured heights and storeys intact.
All plan coordinates are projected from the same public polygons as
their source district. Later storeys, roof fixtures and material choices
are illustrative. The stored source token prevents a block index from
silently being applied to another building after a district is rebuilt.
"""
import json
from math import ceil,cos,degrees,sin
from pathlib import Path

import numpy as np
import shapely as sp
from shapely.affinity import rotate

from civic_geometry import (
    Site,CITY,ROOT,GLASS,WINDOW,RESIDENCE,STONE,ROOF,LOUVRE,SCREEN,
    GRID,CANOPY,PLAIN,band,rect,
)
from civic_towers import CURTAIN,FRAME

BAYS=("retail","commercial","transportation","depot")
HOMES=("apartments","residential","hotel","dormitory")
MARKETS={"w890182102","w1078144867","w1058861936"}


def prism(s,poly,low,top,colour,style,slab):
    """Extrude the true outer walls, preserving open courtyards.

    Contacts are partitions of the same constrained roof triangulation.
    Concave lots no longer collide as the single enclosing rectangle.
    """
    q=sp.orient_polygons(poly,exterior_cw=False)
    for ring in (q.exterior,*q.interiors):
        vertices=list(ring.coords)[:-1]
        end=top-.83 if style in (CURTAIN,GLASS) else top
        s.join(band(vertices,low),band(vertices,end),colour,style)
        if end!=top:
            s.join(band(vertices,end),band(vertices,top),slab,FRAME)
    for patch in sp.get_parts(sp.constrained_delaunay_triangles(q)):
        if patch.area<.003:continue
        points=list(patch.exterior.coords)[:-1]
        s.face(band(points,top),slab,ROOF,up=True)
        mid=[((a[0]+b[0])*.5,(a[1]+b[1])*.5) for a,b in zip(points,points[1:]+points[:1])]
        centre=patch.centroid.coords[0]
        for i,p in enumerate(points):
            base=[p,mid[i],centre,mid[i-1]]
            s.solid(band(base,low),band(base,top))


def clipped(poly,start,end,angle,setback=0.):
    # Slice a uniformly set-back top storey, keeping independent parts.
    window=sp.box(start,-750.,end,750.)
    footprint=poly if setback==0. else poly.buffer(-setback,join_style="mitre",mitre_limit=2.)
    for piece in sp.get_parts(sp.intersection(footprint,window)):
        if piece.geom_type!="Polygon" or piece.area<98.:continue
        q=rotate(piece,angle,origin=(0.,0.),use_radians=True)
        if q.is_valid:yield q


def building(s,plan,tilt,info):
    words=info["kind"]
    campus=words in ("college","school","dormitory")
    housing=words in HOMES
    market=info.get("osm") in MARKETS
    warehouse=words in BAYS or market
    seed=info["seed"]
    stone=["c6b39b","c3c8c8","af9679","d2c9b4"][int(seed*4.)%4]
    facing=["6793a0","789b95","62839a","738d95"][int(seed*4.)%4]
    material=["a6a392","879497","a29b91","9e8873"][int(seed*4.)%4]
    depth=min(-4.2,min((s.earth(x,z)-.24 for x,z in list(plan.exterior.coords)[:-1]),default=0.))
    if words=="dam":
        prism(s,plan,depth,min(info["h"],13.6),"a39481",STONE,"afa58d")
        return
    h=info["h"]
    podium=min(18.4,(8.82+seed*9.2) if warehouse else (7.9 if housing else 10.4))
    if market:podium=max(12.5,podium)
    prism(s,plan,depth,podium,facing if warehouse else stone,GLASS if warehouse else WINDOW,material)
    # Keep adjacent slabs distinct in long school and residential plans.
    # If an inset wing would not fit on the lower floor there is no tower.
    local=rotate(plan,-tilt,origin=(0.,0.),use_radians=True)
    a,b,c,d=local.bounds
    n=max(1,ceil((c-a)/(81. if warehouse else 47.)))
    length=(c-a)/n
    reserved=[]
    if not warehouse:
        for i in range(n):
            lead=a+length*i+3.4
            tail=lead+length-6.8
            phase=(seed+(i+1)*.381966)%1.
            if i%4==2 and n>4:continue
            levels=(4.+round(phase*2.)) if campus else (
                6.+round(phase*6.) if housing else 4.+round(phase*3.))
            top=min(h,1.4+levels*3.14)
            if top<podium+2.4:continue
            for segment in clipped(local,lead,tail,tilt,3.14):
                use=segment.simplify(.4)
                if use.area<155.:continue
                prism(s,use,podium-.08,top,stone if housing else facing,
                      RESIDENCE if housing else CURTAIN,"afafa5")
                reserved.append(use)
    if warehouse:
        # A recessed top floor breaks the mass below clerestories and
        # divides very long commercial halls into physically separate bays.
        for i in range(n):
            if i%3==1:continue
            for part in clipped(local,a+i*length+2.1,a+(i+1)*length-2.1,tilt,7.1):
                if part.area<650.:continue
                prism(s,part,podium-.13,podium+3.65,facing,CURTAIN,"9daaaa")
                reserved.append(part)
    # Utility rooms and glazed skylight strips fit inside the actual
    # free roof. Never leave an object suspended above a courtyard.
    occupied=sp.union_all(reserved)
    roof=rotate(plan.difference(occupied),-tilt,origin=(0.,0.),use_radians=True)
    with s.at(angle=degrees(tilt)):
        count=0
        for x in np.arange(a+12.,c-2.,26.):
            for z in np.arange(b+9.,d-2.,19.):
                if count>=24:break
                cell=sp.box(x-7.6,z-3.35,x+7.6,z+3.35)
                if not roof.contains(cell):continue
                height=1.48 if count%3 else 2.1
                s.box(x,podium+height*.48,z,13.47,height,5.68,"889190",LOUVRE,
                      roof="91b6bd" if count%3 else "bdc1b9",roof_style=GRID,solid=True)
                with s.detail():
                    for j in (-1.,1.):
                        s.tube(x+j*3.2,podium+height-.16,z,1.36,.47,"646e71",GRID,8)
                count+=1
    # Entrances follow a mapped wall. Cut through the original rectangle
    # only at this structure's own registered district and source index.
    if warehouse:
        segments=list(plan.exterior.coords)
        edges=sorted(zip(segments,segments[1:]),key=lambda pair:-np.linalg.norm(np.subtract(*pair)))
        for p,q in edges[:2]:
            dx,dz=q[0]-p[0],q[1]-p[1]
            span=min(57.,.68*float(np.hypot(dx,dz)))
            if span<12.:continue
            turn=degrees(np.arctan2(dz,dx))
            x,z=(p[0]+q[0])*.5,(p[1]+q[1])*.5
            with s.at(x,0.,z,turn):
                s.box(0.,5.4,0.,span,.67,5.64,"c5c8ba",CANOPY,solid=True,floor=True)
                s.box(0.,6.63,0.,span*.83,.52,.93,"b78a4a",SCREEN)
                for side in (-1.,1.):
                    y=s.earth(span*.42*side,0.)
                    if y<5.3:s.box(span*.42*side,(y+5.1)*.5,0.,.77,5.7-y,.83,"bcc7c4",STONE,solid=True)


def buildings():
    pieces=json.loads((ROOT/"tools/public_complexes.json").read_text("utf8"))["items"]
    sites=[]
    cache={}
    for entry in pieces:
        key=entry["zone"]
        i=entry["index"]
        if key not in cache:
            cache[key]=np.memmap(CITY/(key+".blocks"),dtype="<f4",offset=40,mode="r").reshape(-1,10)
        row=cache[key][i]
        if (entry["tag"] or entry["levels"] or row[9]!=0. or float(row[8])!=entry["seed"] or
                abs(float(row[4])-entry["h"])>.006 or abs(float(row[3])-entry["w"])>.01):
            raise ValueError("Changed source lot "+key+" "+str(i))
        plan=sp.Polygon(entry["shell"],entry.get("holes",[]))
        if not plan.is_valid:raise ValueError("Broken site ring "+key+" "+str(i))
        label=entry.get("name","") or ("住宅组团" if entry["kind"] in HOMES else
              "公共商业建筑" if entry["kind"] in BAYS else "场地建筑")
        # The ground under the lot may have moved since the entry was written.
        s=Site(f"community_mass_{key}_{i}",label,entry["lat"],entry["lon"],
               source=[entry.get("osm",f"{key}.blocks/{i}")],base=round(float(row[2]),3),
               near=1910.,far=12600.)
        s.source_block=(key,i)
        s.mask.append(plan)
        building(s,plan,-float(row[6]),entry)
        sites.append(s)
    return sites
