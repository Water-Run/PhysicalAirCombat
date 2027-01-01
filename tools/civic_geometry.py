# SPDX-License-Identifier: GPL-3.0-or-later
"""Metric, local construction tools for authored landmarks.

X runs east, Y up, Z south. Angles in the site plan run from east toward
south. Each building's surfaces and physical envelope share this transform.
The cook needs only the game's own terrain and municipal data.
"""
from __future__ import annotations

from contextlib import contextmanager
from functools import lru_cache
from math import ceil, cos, floor, hypot, pi, radians, sin, sqrt, tau
from pathlib import Path
import struct
import zlib
from hashlib import blake2b
import numpy as np
import shapely as sp

from airfield_clearance import TAXILANE, TAXIWAY

ROOT = Path(__file__).resolve().parents[1]
CITY = ROOT / "data/city"
ATLAS = ROOT / "data/terrain/strait.acd"

# Surface codes interpreted in native/shaders/landmark.gdshader.
PLAIN, OFFICE, TILE, ROOF, WINDOW, SCREEN, LAMP, GLASS, BRICK, TREE = range(10)
COURT, LAWN, WATER, PAVING, MARK, FIELD, TRACK, LANE = range(10,18)
LOUVRE, STONE, RESIDENCE, SIGN, BEACON, CANOPY, WALL, GRID = range(18,26)


def scales(lat):
    q = 1. - .00669437999014*sin(radians(lat))**2
    a = 6378137.*radians(1.) / sqrt(q)
    return a*cos(radians(lat)), a*(1.-.00669437999014)/q


@lru_cache(maxsize=10)
def tile(lat, lon):
    """Decode a local ACD1 page, including literal jumps and ocean spans."""
    with ATLAS.open("rb") as f:
        magic, west, south, nx, ny, r, _ = struct.unpack("<4s6H", f.read(16))
        if magic != b"ACD1" or not (west <= lon < west+nx and south <= lat < south+ny):
            raise ValueError("Landmark outside terrain")
        f.seek(16 + 4*((lat-south)*nx + (lon-west)))
        start, end = struct.unpack("<II", f.read(8))
        f.seek(start)
        data = f.read(end-start)
    values = np.empty((r+1)**2, np.int16)
    i = j = v = 0
    while i < len(data):
        b = data[i]
        i += 1
        if b == 128:
            length = struct.unpack_from("<H", data, i)[0]
            i += 2
            v = -6
            values[j:j+length] = v
            j += length
            continue
        if b == 129:
            v = struct.unpack_from("<h", data, i)[0]
            i += 2
        else:
            v += b if b < 128 else b-256
        values[j] = v
        j += 1
    if j != len(values):
        raise ValueError("Incomplete elevation page")
    return values.reshape((r+1,r+1))


def surface(lat, lon):
    page = tile(floor(lat), floor(lon))
    x,z = (lon%1.) * (len(page)-1), (lat%1.) * (len(page)-1)
    i,j = floor(x),floor(z)
    a,b = x-i,z-j
    return float((1-b)*((1-a)*page[j,i]+a*page[j,i+1])+b*((1-a)*page[j+1,i]+a*page[j+1,i+1]))


@lru_cache(maxsize=512)
def rgba(rgb):
    return tuple(v/255. for v in bytes.fromhex(rgb)) + (1.,)


def loop(radius_x, radius_z, vertices=24, offset=0., power=1.):
    def shape(v):
        return (-abs(v)**power if v < 0 else v**power)
    return [(radius_x*shape(cos(tau*i/vertices+offset)),
             radius_z*shape(sin(tau*i/vertices+offset))) for i in range(vertices)]


def rect(width, depth):
    return [(-width*.5,-depth*.5),(width*.5,-depth*.5),
            (width*.5,depth*.5),(-width*.5,depth*.5)]


def band(points, y):
    return [(x,y,z) for x,z in points]


PACKED = {}


def remember(city):
    """Index the packed surfaces of the installed landmarks by content."""
    import shards
    if not (city/"landmarks.json").is_file():return
    archive,index=shards.models(city)
    for site in index["sites"]:
        data=archive["communities.lmk" if site.get("housing") else "landmarks.lmk"]
        for at,size,*_ in [*site["high"],*site["low"]]:
            packed=bytes(data[at:at+size])
            PACKED[blake2b(zlib.decompress(packed),digest_size=16).digest()]=packed


class Mesh:
    def __init__(self):
        self.positions = []
        self.normal = []
        self.uv = []
        self.info = []
        self.color = []
        self.indices = []
        self.ranges=[(0,0)]

    def patch(self, points, normal, uv, style, paint, random):
        begin = len(self.positions)
        n = len(points)
        # Keep a whole polygon on one surface. Large, detailed venues
        # stream in independently compressed batches without reindexing
        # arbitrary cuts through their triangles at runtime.
        if begin-self.ranges[-1][0]+n>13824:
            self.ranges.append((begin,len(self.indices)))
        self.positions.extend(points)
        if isinstance(normal[0],tuple):self.normal.extend(normal)
        else:self.normal.extend([normal]*n)
        self.uv.extend(uv)
        self.info.extend([(style, random)]*n)
        self.color.extend([rgba(paint)]*n)
        # Godot considers clockwise triangles front-facing.
        for i in range(n-2):
            self.indices.extend([begin,begin+i+2,begin+i+1])

    def encode(self, stream):
        n = len(self.positions)
        if not n or len(self.indices)%3:
            raise ValueError("Missing landmark surface")
        streams=[np.asarray(buf,dtype="<f4") for buf in
                 (self.positions,self.normal,self.uv,self.info,self.color)]
        index=np.asarray(self.indices,dtype="<u4")
        blocks=[]
        ends=[*self.ranges,(n,len(index))]
        for (lo,i),(hi,j) in zip(ends,ends[1:]):
            draw=index[i:j]-lo
            if draw.max()>=hi-lo:raise ValueError("A civic face spans two batches")
            raw=b"".join(a[lo:hi].tobytes() for a in streams)+draw.tobytes()
            # The same surface keeps the bytes it was first packed to. Another
            # build of zlib would otherwise rewrite every site.
            packed=PACKED.get(blake2b(raw,digest_size=16).digest()) or zlib.compress(raw,7)
            blocks.append([stream.tell(),len(packed),hi-lo,j-i])
            stream.write(packed)
        return blocks


class Site:
    def __init__(self, key, title, lat, lon, *, source=(), base=None, near=2300., far=19000.):
        self.key = key
        self.title = title
        self.lat, self.lon = float(lat), float(lon)
        self.east,self.north = scales(lat)
        self.base = round(max(.35,surface(lat,lon)) if base is None else base,3)
        self.offset = (0.,0.,0.)
        self.angle = 0.
        self.cs,self.sn = 1.,0.
        self.high = Mesh()
        self.low = Mesh()
        self.layers = (self.high,self.low)
        self.blocks = []
        self.mask = []
        self.labels=[]
        self.pavement=[]
        self.trees=[]
        self.lanes=[]
        self.letter="F"
        self.moving=[]
        self.sources=list(source)
        self.near, self.far = near,far
        self.seed = (zlib.crc32(key.encode("utf8"))%11387)/11387.

    @contextmanager
    def detail(self, high=True):
        save = self.layers
        self.layers = (self.high,) if high else (self.low,)
        try:
            yield self
        finally:
            self.layers = save

    @contextmanager
    def at(self,x=0.,y=0.,z=0.,angle=0.):
        saved = self.offset,self.angle,self.cs,self.sn
        self.offset = self.point((x,y,z))
        self.angle += radians(angle)
        self.cs,self.sn = cos(self.angle),sin(self.angle)
        try:
            yield self
        finally:
            self.offset,self.angle,self.cs,self.sn = saved

    def point(self,p):
        x,y,z=p
        return (x*self.cs-z*self.sn+self.offset[0],y+self.offset[1],x*self.sn+z*self.cs+self.offset[2])

    def earth(self,x,z):
        a,y,b=self.point((x,0,z))
        return surface(self.lat-b/self.north,self.lon+a/self.east)-self.base-y

    def local(self,lat,lon):
        return ((lon-self.lon)*self.east,(self.lat-lat)*self.north)

    def sign(self,text,x,y,z,height,angle=0.,paint="ce2421"):
        self.labels.append(dict(text=text,p=self.point((x,y,z)),h=float(height),
                                yaw=round(self.angle+radians(angle),7),ink=paint))

    def distance(self,a,b):
        return sqrt(sum((a[i]-b[i])**2 for i in range(3)))

    def face(self,points,color,style=PLAIN,*,uv=None,up=False,seed=None,smooth=None):
        if len(points)<3:
            return
        p=[self.point(a) for a in points]
        ax,ay,az=[p[1][i]-p[0][i] for i in range(3)]
        bx,by,bz=[p[2][i]-p[0][i] for i in range(3)]
        nx,ny,nz=ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx
        length=sqrt(nx*nx+ny*ny+nz*nz)
        if length<1.e-7:
            if len(points)==4:
                self.face([points[0],points[2],points[3]],color,style,up=up)
            return
        if uv is None:
            if abs(ny)>.47*length or up:
                uv=[(a[0],a[2]) for a in points]
            else:
                # Vertical faces keep their floor registration through tapers.
                h=hypot(p[-1][0]-p[0][0],p[-1][2]-p[0][2])
                if h<.001:h=1.
                tx,tz=(p[-1][0]-p[0][0])/h,(p[-1][2]-p[0][2])/h
                uv=[((v[0]-p[0][0])*tx+(v[2]-p[0][2])*tz,v[1]) for v in p]
        if up and ny<0:
            p.reverse()
            uv=list(reversed(uv))
            length=-length
        normal=(nx/length,ny/length,nz/length)
        if smooth is not None:
            cx,cy,cz=self.point(smooth)
            normal=[]
            for x,y,z in p:
                vx,vy,vz=x-cx,y-cy,z-cz
                r=max(1.e-9,sqrt(vx*vx+vy*vy+vz*vz))
                normal.append((vx/r,vy/r,vz/r))
        for m in self.layers:
            m.patch(p,normal,uv,style,color,self.seed if seed is None else seed)

    def solid(self,bottom,top):
        # The simulator's eight point order is X,Y,Z, with Y on bit 1.
        q=[self.point(v) for v in (bottom[0],bottom[1],top[0],top[1],
                                    bottom[3],bottom[2],top[3],top[2])]
        self.blocks.append(q)

    def volume(self,x,y,z,w,h,d):
        self.solid([(x+a,y-h*.5,z+b) for a,b in rect(w,d)],
                   [(x+a,y+h*.5,z+b) for a,b in rect(w,d)])

    @contextmanager
    def rolling(self):
        """Solids added here stand on wheels: vehicles and ground equipment."""
        first=len(self.blocks)
        try:
            yield self
        finally:
            if len(self.blocks)>first:self.moving.append([first,len(self.blocks)-first])

    def crowded(self,x,z,half=0.,*,stands=True):
        """Whether an object here would stand beside one of the lanes laid so far.

        Without stands, only taxiways count: what serves the parked aircraft
        does stand beside the lane between them."""
        u,_,v=self.point((x,0.,z))
        for stand,*flat in self.lanes:
            if stand and not stands:continue
            room=(TAXILANE if stand else TAXIWAY)[self.letter]+half
            ends=list(zip(flat[::2],flat[1::2]))
            for (a,b),(c,d) in zip(ends,ends[1:]):
                e,f=c-a,d-b
                n=hypot(e,f)
                if n>0. and 0.<=((u-a)*e+(v-b)*f)/n<=n and abs((u-a)*f-(v-b)*e)/n<room:return True
        return False

    def lane(self,points,*,stand=False):
        """Centre line of a taxiway, or of a lane between the stands of an apron.

        Kept with the site, so that the checks know what has to stay clear."""
        self.lanes.append([int(stand),*(round(v,1) for x,z in points for v in self.point((x,0.,z))[::2])])

    def clearance(self,x,z,w,d):
        coordinates=[self.point((x+a,0.,z+b)) for a,b in rect(w,d)]
        self.mask.append(sp.Polygon([(a,b) for a,_,b in coordinates]))

    def join(self,lower,upper,color,style=PLAIN,*,flip=False,top=False,closed=True):
        length=0.
        n=len(lower)
        if len(upper)!=n:raise ValueError("Unequal sections")
        for i in range(n if closed else n-1):
            j=(i+1)%n
            v=[lower[i],upper[i],upper[j],lower[j]]
            if flip:v.reverse()
            width=.5*(self.distance(lower[i],lower[j])+self.distance(upper[i],upper[j]))
            uv=None if top else [(length,v[0][1]+self.offset[1]),
                                  (length,v[1][1]+self.offset[1]),
                                  (length+width,v[2][1]+self.offset[1]),
                                  (length+width,v[3][1]+self.offset[1])]
            self.face(v,color,style,up=top,uv=uv)
            length+=width

    def loft(self,bottom,top,color,style=PLAIN,*,roof=None,roof_style=PLAIN,cap=True,solid=False):
        self.join(bottom,top,color,style)
        if cap:self.face(top,roof or color,roof_style,up=True)
        if solid:
            if len(bottom)==4:
                self.solid(bottom,top)
            elif len(bottom)%2==0:
                # Convex rings split into quadrilateral sectors. All sector
                # boundaries coincide, so the closed interior has no holes.
                def middle(poly):
                    return tuple(sum(v[k] for v in poly)/len(poly) for k in range(3))
                a,b=middle(bottom),middle(top)
                for j in range(0,len(bottom),2):
                    self.solid([a,bottom[j],bottom[j+1],bottom[(j+2)%len(bottom)]],
                               [b,top[j],top[j+1],top[(j+2)%len(top)]])
            else:raise ValueError("Unsupported collision polygon")

    def box(self,x,y,z,w,h,d,color,style=PLAIN,*,roof=None,roof_style=PLAIN,solid=False,floor=False):
        if min(w,h,d)<=0.:raise ValueError(f"Non-positive box {self.key}")
        a=[(x+s,y-h*.5,z+t) for s,t in rect(w,d)]
        b=[(s,y+h*.5,t) for s,_,t in a]
        self.loft(a,b,color,style,roof=roof,roof_style=roof_style,solid=solid)
        if floor:self.face(a,color,PLAIN)

    def disk(self,x,y,z,rx,rz,color,style=PLAIN,n=24):
        self.face([(x+a,y,z+b) for a,b in loop(rx,rz,n)],color,style,up=True)

    def tube(self,x,y,z,r,h,color,style=PLAIN,n=10,r2=None,solid=False):
        self.loft([(x+a,y,z+b) for a,b in loop(r,r,n)],
                  [(x+a,y+h,z+b) for a,b in loop(r if r2 is None else r2,r if r2 is None else r2,n)],
                  color,style,solid=solid)

    def beam(self,a,b,r,color,style=PLAIN,n=4):
        dx,dy,dz=(b[i]-a[i] for i in range(3))
        length=sqrt(dx*dx+dy*dy+dz*dz)
        if length<.0001:return
        x,y,z=dx/length,dy/length,dz/length
        q=hypot(x,z)
        ux,uz=(z/q,-x/q) if q>.0001 else (1.,0.)
        v=(y*uz,z*ux-x*uz,-y*ux)
        pts=[(ux*aa+v[0]*bb,v[1]*bb,uz*aa+v[2]*bb) for aa,bb in loop(r,r,n,pi/n)]
        ends=[[(p[0]+x1,p[1]+y1,p[2]+z1) for x1,y1,z1 in pts] for p in [a,b]]
        self.join(ends[0],ends[1],color,style)

    def paving(self,x,z,w,d,offset,color,style=PAVING,step=15.):
        self.paint([(x+a,z+b) for a,b in rect(w,d)],offset,color,style,step)

    def paint(self,points,priority,color,style=PAVING,step=15.):
        v=[self.point((x,0,z)) for x,z in points]
        polygon=sp.Polygon([(x,z) for x,y,z in v])
        if not polygon.is_valid:polygon=sp.make_valid(polygon)
        self.pavement.append((priority,sp.set_precision(polygon,.01),color,style,step,self.layers))

    def path(self,points,width,priority,color,style=PAVING):
        shape=sp.LineString(points).buffer(width*.5,quad_segs=3)
        for part in sp.get_parts(sp.constrained_delaunay_triangles(shape)) if shape.interiors else [shape]:
            self.paint(list(part.exterior.coords)[:-1],priority,color,style,8.)

    def terrain_mesh(self):
        """Boolean overlay before tessellation prevents two differently
        sampled ground layers cutting through each other on slopes."""
        if not self.pavement:return
        current=self.layers
        for lod in current:
            self.layers=(lod,)
            layers=sorted((p for p in self.pavement if lod in p[-1]),key=lambda p:p[0])
            polygons=np.array([p[1] for p in layers])
            if len(polygons)==0:continue
            index=sp.STRtree(polygons)
            # Interpolate distance to a shared shoreline in vertex alpha.
            # The road cuts are applied after water assembly in the model,
            # so use the original shoreline where one has been provided.
            wet=[p[1] for p in layers if p[3]==WATER]
            shore=None
            if wet:
                shore=getattr(self,"channel",None)
                if shore is None:shore=sp.union_all(wet,grid_size=.01)
                shore=shore.boundary
            for i,(_,shape,color,style,step,_) in enumerate(layers):
                above=index.query(shape,predicate="intersects")
                above=above[above>i]
                if len(above):
                    union=sp.union_all(polygons[above],grid_size=.01)
                    shape=sp.difference(shape,union,grid_size=.01)
                if shape.is_empty or shape.area<.001:continue
                start=len(lod.positions)
                spacing=max(2.5,min(16.,step)) if lod is self.high else max(15.,step)
                if style==WATER:spacing=min(spacing,6. if lod is self.high else 13.)
                # The lane shader works in metres along and across a
                # carriageway. Keep UVs in that original frame through
                # clipping and both LOD tessellations. A global XY frame
                # painted diagonal zebra stripes on every rotated street.
                lane=None
                if style==LANE:
                    outline=np.asarray(polygons[i].minimum_rotated_rectangle.exterior.coords)
                    sides=np.diff(outline,axis=0)
                    lengths=np.linalg.norm(sides,axis=1)
                    width=float(lengths.min())
                    if width>1.:
                        axis=sides[np.argmax(lengths)]/lengths.max()
                        origin=outline[:4].mean(axis=0)
                        n=max(1,round(width/3.62))
                        lane=(*origin,*axis,2.79*n/width,n)
                for piece in sp.get_parts(shape):
                    if piece.area<.001:continue
                    x0,z0,x1,z1=piece.bounds
                    if max(x1-x0,z1-z0)<=spacing:
                        bits=[piece]
                    else:
                        x,z=np.meshgrid(np.arange(x0,x1,spacing),np.arange(z0,z1,spacing))
                        boxes=sp.box(x.ravel(),z.ravel(),x.ravel()+spacing,z.ravel()+spacing)
                        bits=sp.get_parts(sp.intersection(boxes,piece,grid_size=.01))
                    for poly in bits:
                        if not isinstance(poly,sp.Polygon) or poly.area<.001:continue
                        triangles=[poly] if not poly.interiors and (len(poly.exterior.coords)<5 or
                          (len(poly.exterior.coords)==5 and poly.area>=poly.convex_hull.area-.00001)) else sp.get_parts(sp.constrained_delaunay_triangles(poly))
                        for patch in triangles:
                            p=[(x,.087,z) for x,z in list(patch.exterior.coords)[:-1]]
                            uv=None
                            if lane:
                                ox,oz,c,s,k,n=lane
                                phase=1.395 if n%2==0 else 0.
                                uv=[((x-ox)*c+(z-oz)*s,((z-oz)*c-(x-ox)*s)*k+phase)
                                    for x,_,z in p]
                            self.face(p,color,style,up=True,uv=uv)
                if style==WATER and start<len(lod.positions):
                    xy=np.asarray(lod.positions[start:])[:,[0,2]]
                    dist=np.minimum(1.,sp.distance(sp.points(xy),shore)/6.5)
                    for j,value in enumerate(dist,start):
                        lod.color[j]=(*lod.color[j][:3],float(value))
        self.layers=current
        self.pavement.clear()

    def dump(self,stream,visual):
        self.terrain_mesh()
        if not self.high.positions or not self.low.positions:
            raise ValueError("Empty landmark "+self.key)
        corners=np.asarray(self.blocks,"<f4")
        if not corners.size:corners=corners.reshape((0,8,3))
        if not np.isfinite(corners).all() or corners.shape[1:]!=(8,3):
            raise ValueError("Invalid landmark hulls")
        top=max(v[1] for v in self.high.positions)
        size=max(hypot(v[0],v[2]) for v in self.high.positions)
        at=stream.tell()
        stream.write(corners.tobytes())
        # Publish the same site-local exclusion to other terrain layers.
        # Polygon points are east/south metre pairs from this WGS84 datum.
        clearance=[]
        for polygon in [*self.mask,*getattr(self,"open_ground",[])]:
            for piece in sp.get_parts(polygon):
                if isinstance(piece,sp.Polygon) and piece.area>.05:
                    clearance.append([[round(x,2),round(z,2)] for x,z in list(piece.exterior.coords)[:-1]])
        return dict(key=self.key,title=self.title,source=self.sources,clear=clearance,
                    lat=self.lat,lon=self.lon,base=self.base,
                    radius=ceil(size)+2,top=ceil(top+self.base)+2,
                    near=self.near,far=self.far,labels=self.labels,
                    solids=[at,len(self.blocks)],**({"lanes":self.lanes,"moving":self.moving} if self.lanes else {}),high=self.high.encode(visual),low=self.low.encode(visual))


def ring(s,y,r,depth,height,paint,mode,segments=8,offset=pi/8):
    outside=loop(r,r,segments,offset)
    inside=loop(r-depth,r-depth,segments,offset)
    s.join(band(outside,y),band(outside,y+height),paint,mode)
    s.join(band(inside,y),band(inside,y+height),paint,mode,flip=True)
    s.join(band(inside,y+height),band(outside,y+height),paint,mode,top=True)
