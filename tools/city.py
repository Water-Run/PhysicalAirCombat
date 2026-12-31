# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline scenery for central Fuzhou from a Geofabrik OpenStreetMap extract.
Output in data/city is an independent ODbL derived database, separate from
the GPL simulation and the Copernicus satellite data.
"""
from pathlib import Path
import argparse
from collections import Counter
import json
import math
import struct
import zlib
import roadways
from functools import lru_cache
import re

import numpy as np
import osmium
import shapely
from shapely.geometry import Polygon, LineString, Point
from rasterio.features import rasterize
from rasterio.transform import from_bounds

ROOT=Path(__file__).resolve().parents[1]
MAP=json.loads((ROOT/"data/strait.json").read_text("utf8"))["bounds_deg"]
SOURCE=ROOT/"local/cache/fujian-261225.osm.pbf"
STAGE=ROOT/"local/bake/fuzhou.json"
OUTPUT=ROOT/"data/city"
LON,LAT=119.31,26.057
A=6378137.*math.pi/180.
Q=1.-.00669437999014*math.sin(math.radians(LAT))**2
EAST=A*math.cos(math.radians(LAT))/Q**.5
NORTH=A*(1.-.00669437999014)/(Q**1.5)
WIDTH,HEIGHT=32000,24000
HALF_W,HALF_H=WIDTH//2,HEIGHT//2
BOUNDS=(-HALF_W,-HALF_H,HALF_W,HALF_H)
PATCH=2000
ROAD={"motorway":17.,"trunk":16.,"primary":13.2,"secondary":10.1,"tertiary":8.8,"unclassified":6.3,
      "residential":5.5,"service":3.5,"pedestrian":5.5,"living_street":5.3,"busway":7.1,
      "motorway_link":7.9,"trunk_link":7.3,"primary_link":6.6,"secondary_link":6.2,"tertiary_link":5.6}
EXCLUDE={"military","bunker","guardhouse","barracks","hangar","shelter"}
KEY="fuzhou"
REGIONS=json.loads((OUTPUT/"regions.json").read_text("utf-8"))
OVERRIDDEN=[]

def set_region(info):
    global KEY,LON,LAT,Q,EAST,NORTH,WIDTH,HEIGHT,HALF_W,HALF_H,BOUNDS,H,W,TRANSFORM,STAGE
    KEY=info["key"]
    STAGE=ROOT/("local/bake/"+KEY+".json")
    LON,LAT=info["lon"],info["lat"]
    Q=1.-.00669437999014*math.sin(math.radians(LAT))**2
    EAST=A*math.cos(math.radians(LAT))/Q**.5
    NORTH=A*(1.-.00669437999014)/(Q**1.5)
    WIDTH,HEIGHT=info["width"],info["height"]
    HALF_W,HALF_H=WIDTH//2,HEIGHT//2
    BOUNDS=(-HALF_W,-HALF_H,HALF_W,HALF_H)
    H,W=HEIGHT//CELL,WIDTH//CELL
    TRANSFORM=from_bounds(*BOUNDS,W,H)

def xy(lon,lat):
    return (round((lon-LON)*EAST,2),round((LAT-lat)*NORTH,2))

def nodes(seq):
    points=[xy(p.lon,p.lat) for p in seq if p.location.valid()]
    if not points:return []
    if not any(abs(x)<=HALF_W+80 and abs(z)<=HALF_H+80 for x,z in points):return []
    return points

def number(text):
    m=re.match(r"^ *([0-9]+(?:\.[0-9]+)?)",text or "")
    return float(m.group(1)) if m else 0.

def collect(source):
    catalog={"buildings":[],"roads":[],"water":[],"parks":[],"urban":[],"restricted":[],"line_water":[]}
    stats=Counter()
    processor=osmium.FileProcessor(str(source)).with_locations().with_areas()
    for obj in processor:
        tags=obj.tags
        if obj.is_way():
            road=tags.get("highway")
            flow=tags.get("waterway")
            if tags.get("tunnel") in ("yes","building_passage","culvert") or tags.get("access")=="private":
                continue
            if road in ROAD:
                p=nodes(obj.nodes)
                if len(p)<2:continue
                width=number(tags.get("width")) or (number(tags.get("lanes"))*3.4) or ROAD[road]
                bridge=tags.get("bridge","no")!="no" or number(tags.get("layer"))>0
                catalog["roads"].append([p,round(min(32.,max(width,2.8)),1),int(bridge),road])
                if bridge:stats["bridge ways"]+=1
            elif flow in ("river","canal","stream"):
                p=nodes(obj.nodes)
                if len(p)>1:
                    width=number(tags.get("width")) or {"river":14.,"canal":8.,"stream":3.}[flow]
                    catalog["line_water"].append([p,min(width,300.)])
        elif obj.is_area():
            house=tags.get("building")
            use=tags.get("landuse")
            if house in EXCLUDE or tags.get("military") or use=="military" or tags.get("aeroway"):
                kind="restricted"
            elif house and house not in ("no","roof","ruins","construction"):
                kind="buildings"
            elif tags.get("natural")=="water" or tags.get("waterway")=="riverbank" or use in ("reservoir","basin"):
                kind="water"
            elif tags.get("leisure") in ("park","pitch","golf_course","garden","stadium","track","recreation_ground") or use in ("forest","cemetery","grass"):
                kind="parks"
            elif use in ("residential","commercial","retail","industrial"):
                kind="urban"
            else:continue
            for outer in obj.outer_rings():
                p=nodes(outer)
                if len(p)<4:continue
                holes=[v for ring in obj.inner_rings(outer) if len(v:=nodes(ring))>=4]
                if kind=="buildings":
                    height=number(tags.get("height"))
                    floors=number(tags.get("building:levels"))
                    stats["surveyed height"]+=int(height>0)
                    stats["tagged storeys"]+=int(floors>0)
                    catalog[kind].append([p,holes,house,height,floors])
                elif kind=="restricted":
                    # Keep exclusions only in the local generation cache.
                    catalog[kind].append([p,holes])
                else:catalog[kind].append([p,holes,use])
    STAGE.parent.mkdir(parents=True,exist_ok=True)
    STAGE.write_text(json.dumps(catalog,separators=(",",":")),encoding="utf8")
    print({key:len(x) for key,x in catalog.items() if key!="restricted"},dict(stats),flush=True)
    return catalog

# Four metres per sample. This is a semantic surface mask, not photography.
CELL=4
H,W=HEIGHT//CELL,WIDTH//CELL
TRANSFORM=from_bounds(*BOUNDS,W,H)

def polygon(p,holes):
    poly=Polygon(p,holes)
    return poly if poly.is_valid else shapely.make_valid(poly)

def pieces(p):
    if p.geom_type=="Polygon":return [p]
    return [q for q in shapely.get_parts(p) if q.geom_type=="Polygon"]

def surface(catalog):
    def burn(items):
        shapes=list(items)
        if not shapes:return np.zeros((H,W),dtype=np.uint8)
        return rasterize(shapes,out_shape=(H,W),fill=0,transform=TRANSFORM,dtype=np.uint8)[::-1].copy()
    water=burn([(polygon(p,holes),255) for p,holes,_ in catalog["water"]]+
               [(LineString(line).buffer(.5*w,quad_segs=2),255) for line,w in catalog["line_water"]])
    parks=burn((polygon(p,holes),124) for p,holes,_ in catalog["parks"])
    green=np.maximum(water,parks)
    roads=burn((LineString(line).buffer(max(1.9,w*.5),quad_segs=2),min(255,int(84.+w*9.)))
               for line,w,bridge,_ in sorted(catalog["roads"],key=lambda q:q[1]) if not bridge)
    urban=burn((polygon(p,holes),{"commercial":2,"retail":2,"industrial":3}.get(kind,1))
               for p,holes,kind in catalog["urban"])
    occupied=burn((polygon(p,holes),255) for p,holes,*_ in catalog["buildings"])
    exclude=burn((polygon(p,holes),255) for p,holes in catalog["restricted"]) if catalog["restricted"] else np.zeros_like(urban)
    # A broad scenery cut-out reserves room for the original airfield layout.
    home=next(f for f in json.loads((ROOT/"data/airfields.json").read_text("utf8")) if f["id"]=="YIXU")
    x,z=xy(home["lon"],home["lat"])
    if abs(x)<HALF_W+3400 and abs(z)<HALF_H+3400:
        r=math.radians(home["heading"])
        ex,ez=np.arange(W,dtype=np.float32)*CELL-HALF_W-x,np.arange(H,dtype=np.float32)*CELL-HALF_H-z
        for start in range(0,H,128):
            v=ez[start:start+128,None]
            along=ex*math.sin(r)-v*math.cos(r)
            cross=ex*math.cos(r)+v*math.sin(r)
            exclude[start:start+128][(np.abs(cross)<372.) & (along> -451.) & (along<2901.)]=255
    for site in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
        x,z=xy(site["lon"],site["lat"])
        if abs(x)>HALF_W+6500 or abs(z)>HALF_H+6500:continue
        theta=math.radians(site["heading"])
        ex=np.arange(W,dtype=np.float32)*CELL-HALF_W-x
        for start in range(0,H,128):
            v=(np.arange(start,min(H,start+128),dtype=np.float32)*CELL-HALF_H-z)[:,None]
            dist=ex*math.sin(theta)-v*math.cos(theta)
            lateral=ex*math.cos(theta)+v*math.sin(theta)
            exclude[start:start+128][(np.abs(lateral)<312.) & (dist> -155.) & (dist<site['length']+175.)]=255
    for ll,lt,w,h in OVERRIDDEN:
        x,z=xy(ll,lt)
        if abs(x)<(WIDTH+w)*.5 and abs(z)<(HEIGHT+h)*.5:
            i,j=ij(x-w*.5,z-h*.5);k,l=ij(x+w*.5,z+h*.5)
            exclude[i:k+1,j:l+1]=255
    roads[exclude>0]=0
    green[exclude>0]=0
    urban[exclude>0]=0
    packed=np.stack([roads,green],axis=2)
    (OUTPUT/(KEY+".sfc")).write_bytes(struct.pack("<4s2i",b"SF01",W,H)+zlib.compress(packed.tobytes(),7))
    return roads,green,urban,occupied,exclude


def ij(x,z):
    return max(0,min(H-1,int((z+HALF_H)/CELL))),max(0,min(W-1,int((x+HALF_W)/CELL)))

def rectangle(poly):
    box=shapely.oriented_envelope(poly)
    if box.geom_type!="Polygon":return None
    arr=shapely.get_coordinates(box)[:4]
    x,z=arr.mean(axis=0)
    first=arr[1]-arr[0]
    other=arr[2]-arr[1]
    if first@first<other@other:first,other=other,first
    angle=-math.atan2(first[1],first[0])
    return float(x),float(z),float(np.linalg.norm(first)),float(np.linalg.norm(other)),angle


@lru_cache(maxsize=5)
def _page(i,j):
    from bake_terrain import grid,CACHE
    return grid(CACHE/f"N{j}E{i}.hgt.gz",i,j)

class Ground:
    def height(self,x,z):
        lon,lat=LON+x/EAST,LAT-z/NORTH
        if not (MAP["west"]<=lon<MAP["east"] and MAP["south"]<=lat<MAP["north"]):return 0.
        page=_page(math.floor(lon),math.floor(lat))
        a,b=(lon%1.)*900,(lat%1.)*900
        i,j=int(a),int(b)
        return max(0.,float((1-b+j)*((1-a+i)*page[j,i]+(a-i)*page[j,i+1])+
            (b-j)*((1-a+i)*page[j+1,i]+(a-i)*page[j+1,i+1])))


class District:
    def __init__(self):
        self.ground=Ground()
        self.faces={}
        self.boxes=[]
        self.spans=[]
        self.stats=Counter()
        self.rand=np.random.default_rng(350100)
        self.strips=[]
        for site in json.loads((ROOT/"data/airfields.json").read_text("utf8")):
            x,z=xy(site["lon"],site["lat"])
            if abs(x)>HALF_W+8500 or abs(z)>HALF_H+8500:continue
            t=math.radians(site["heading"])
            self.strips.append((x,z,math.sin(t),math.cos(t),site["length"],site["alt"]))

    def estimated_height(self,x,z,base,w,h,d):
        # Keep synthetic roofs out of game approach corridors. No changes
        # to measured heights, runway levels or the original DEM slope.
        for u,v,s,c,length,alt in self.strips:
            forward=(x-u)*s-(z-v)*c
            radius=math.hypot(w,d)*.5
            beyond=max(0.,-forward,forward-length)
            cross=abs((x-u)*c+(z-v)*s)-radius
            if cross>175.+.13*beyond:continue
            ceiling=alt+max(0.,beyond-radius)*.035+max(0.,cross-110.-.09*beyond)*.19
            h=min(h,ceiling-base-3.)
        return h

    def block(self,x,z,base,w,h,d,yaw,style,seed,mode):
        if mode==1:
            h=self.estimated_height(x,z,base,w,h,d)
            if h<3.:
                self.stats["approach_omitted"]+=1
                return
        self.boxes.append((x,z,base,w,h,d,yaw,style,seed,mode))
    def walls(self,poly,x,z,base,h,style,seed):
        # A real footprint, including enclosed courtyards. Walls have their
        # own panel coordinates. Roof triangles remain flat shaded.
        key=math.floor(x/PATCH),math.floor(z/PATCH)
        vertices,indices=self.faces.setdefault(key,([],[]))
        poly=shapely.orient_polygons(poly, exterior_cw=False)
        for boundary in [poly.exterior,*poly.interiors]:
            points=list(boundary.coords)
            stretch=0.
            for a,b in zip(points,points[1:]):
                dx,dz=b[0]-a[0],b[1]-a[1]
                length=math.hypot(dx,dz)
                if length<.05:continue
                nx,nz=dz/length,-dx/length
                i=len(vertices)
                for q,offset,t in ((a,stretch,-3.7),(b,stretch+length,-3.7),
                                   (b,stretch+length,h),(a,stretch,h)):
                    vertices.append((q[0],base+t,q[1],nx,0.,nz,offset,t,float(style),seed))
                indices.extend((i,i+1,i+2,i,i+2,i+3))
                stretch+=length
        roof=shapely.constrained_delaunay_triangles(poly)
        for face in shapely.get_parts(roof):
            points=list(face.exterior.coords)
            if len(points)<4:continue
            i=len(vertices)
            for a,b in points[:3]:
                vertices.append((a,base+h,b,0.,1.,0.,a*.52,b*.52,float(style),seed))
            indices.extend((i,i+1,i+2))
    def measured(self,catalog,excluded,water):
        for path,holes,typ,tag,floors in catalog["buildings"]:
            for poly in pieces(polygon(path,holes)):
                if poly.area<19. or poly.area>132000.:continue
                poly=poly.simplify(.37,preserve_topology=True)
                bounds=rectangle(poly)
                if not bounds:continue
                x,z,w,d,yaw=bounds
                if abs(x)>HALF_W or abs(z)>HALF_H or d<2.2 or w>472. or excluded[ij(x,z)]:continue
                base=self.ground.height(x,z)
                if base<=.2 or (water[ij(x,z)]>198 and base<4):continue
                style=0
                if typ in ("industrial","storage_tank","warehouse","service","train_station","sports_hall"):style=2
                if typ in ("commercial","retail","office","hotel"):style=1
                if tag>.5 or floors>.5:
                    height=tag if tag>.5 else 2.8+floors*3.08
                    self.stats["tagged"]+=1
                else:
                    if typ in ("house","detached","terrace","garage","hut","shed","temple"):
                        n=self.rand.choice([1,2,2,3,3,4])
                    elif typ in ("apartments","residential","dormitory","hotel"):
                        n=self.rand.choice([6,7,9,11,12,18,20,25])
                    elif style==2 or poly.area>8000:
                        n=self.rand.choice([2,3,4,5])
                    elif style==1:
                        n=self.rand.choice([5,7,12,14,15,19])
                    else:
                        n=self.rand.choice([2,3,3,4,5,6,6,7,9,11,14]) if poly.area>184. else self.rand.integers(1,5)
                    height=1.4+3.14*n
                height=min(360.,max(2.8,height))
                seed=self.rand.random()
                if tag<=.5 and floors<=.5:
                    reduced=self.estimated_height(x,z,base,w,height,d)
                    if reduced<height:self.stats["approach_limited"]+=1
                    height=max(2.8,reduced)
                if height>85. or (style==0 and height>65. and seed<.32):style=1
                self.block(x,z,base,w,height,d,yaw,style,seed,0)
                self.walls(poly,x,z,base,height,style,seed)
                self.stats["buildings"]+=1
    def infill(self,roads,green,urban,occupied,excluded):
        # Fill untraced urban blocks only. Orientation and storeys are
        # deterministic estimates. Never displace surveyed footprints.
        rng=self.rand
        block=np.maximum.reduce([roads,green,occupied,excluded])
        for row in range(0,H,8):
            for col in range(0,W,9):
                i=row+int(rng.integers(0,4));j=col+int(rng.integers(0,4))
                if i>=H-6 or j>=W-6 or i<6 or j<6 or block[i,j] or not urban[i,j]:continue
                kind=int(urban[i,j])
                cx,cy=j//39,i//43
                cluster=(cx*19371+cy*5123)%223
                bearing=math.radians((-26.+cluster*.242)+(90. if cluster%3==0 else 0.))
                w=rng.uniform(14.,30.)
                d=rng.uniform(9.,16.)
                if np.any(block[i-3:i+4,j-3:j+4]):continue
                x,z=(j+.5)*CELL-HALF_W,(i+.5)*CELL-HALF_H
                x+=rng.uniform(-2.1,2.1);z+=rng.uniform(-2.64,2.64)
                y=self.ground.height(x,z)
                if not 1.1<y<147.:continue
                n=2.+(cluster%6)+rng.integers(-1,3)
                if kind==2:n+=rng.integers(4,18)
                elif kind==3:n=1+rng.integers(1,4)
                elif cluster%6==0:n+=rng.integers(9,17)
                self.block(x,z,y,w,n*3.12+1.4,d,bearing,kind-1,rng.random(),1)
                self.stats["infill"]+=1
        print(self.stats,flush=True)
    def write(self, settlements=None):
        records=np.asarray(self.boxes,dtype="<f4").reshape(-1,10)
        assert records.shape[1]==10 and np.all(np.isfinite(records))
        (OUTPUT/(KEY+".blocks")).write_bytes(struct.pack("<4sI4d",b"BL01",len(records),LON,LAT,EAST,NORTH)+records.tobytes())
        with (OUTPUT/(KEY+".spans")).open("wb") as out:
            out.write(struct.pack("<4sI",b"SP01",len(self.spans)))
            for record in self.spans:
                out.write(struct.pack("<25f",*(c for point in record[:8] for c in point),record[8]))
        with (OUTPUT/(KEY+".walls")).open("wb") as out:
            out.write(struct.pack("<4sI",b"WL01",len(self.faces)))
            for key,(values,indices) in sorted(self.faces.items()):
                v=np.array(values,dtype="<f4")
                i=np.array(indices,dtype="<u4")
                body=b"".join(np.ascontiguousarray(q).tobytes() for q in (v[:,:3],v[:,3:6],v[:,6:8],v[:,8:10],i))
                z=zlib.compress(body,5)
                out.write(struct.pack("<iiIIII",*key,len(v),len(i),len(body),len(z)))
                out.write(z)
        report={"extract":SOURCE.name,"origin":[LAT,LON],"scale":[EAST,NORTH],"cell_m":CELL,
                "width_m":WIDTH,"height_m":HEIGHT,"patch_m":PATCH,"stats":dict(self.stats)}
        if settlements is not None:report["settlements"]=settlements
        (OUTPUT/(KEY+".json")).write_text(json.dumps(report,indent=2)+"\n",encoding="utf8")


def main():
    cli=argparse.ArgumentParser()
    cli.add_argument("--source",type=Path,default=SOURCE)
    cli.add_argument("--refresh",action="store_true")
    cli.add_argument("--towns",action="store_true")
    cli.add_argument("--only",type=str,default="")
    args=cli.parse_args()
    OUTPUT.mkdir(exist_ok=True,parents=True)
    locations=[{"key":"fuzhou","lon":LON,"lat":LAT,"width":WIDTH,"height":HEIGHT}]+REGIONS
    for info in locations:
        if (not args.only or args.only==info["key"]) and (args.towns==(info["key"]!="fuzhou") or args.only):
            set_region(info)
            print(KEY,flush=True)
            go(args)
        OVERRIDDEN.append((info["lon"],info["lat"],info["width"],info["height"]))

def go(args):
    if not args.refresh and STAGE.exists():catalog=json.loads(STAGE.read_text("utf8"))
    else:catalog=collect(args.source)
    roads,green,urban,occupied,excluded=surface(catalog)
    urban_model=District()
    urban_model.measured(catalog,excluded,green)
    roadways.build(urban_model,catalog,excluded,ij,BOUNDS,OUTPUT/(KEY+".roads"))
    urban_model.infill(roads,green,urban,occupied,excluded)
    urban_model.write()
if __name__=="__main__":main()
