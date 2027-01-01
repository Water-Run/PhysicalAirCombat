# SPDX-License-Identifier: GPL-3.0-or-later
"""Build a random-access elevation atlas for the simulator. Requires NumPy."""
import argparse
from functools import lru_cache
from concurrent.futures import ThreadPoolExecutor
import gzip
from hashlib import sha256
import json
import math
from pathlib import Path
import struct
from urllib.request import urlopen
import zlib

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT/"data"
CACHE = ROOT/"local/cache"
DEST = DATA/"terrain"
RECLAIMED = DEST/"reclaimed.json"
KINDS = ("filled","roads","ponds")
R, L = 900, 75
SEA = -6
LOWLAND = 1  # estimate for land that the source puts at or below the sea
BOUNDS = json.loads((DATA/"strait.json").read_text("utf-8"))["bounds_deg"]
WEST, SOUTH, EAST, NORTH = (BOUNDS[n] for n in ["west","south","east","north"])
AIRFIELDS = json.loads((DATA/"airfields.json").read_text("utf-8"))
PLANS = json.loads((ROOT/"tools/airfield_plans.json").read_text("utf-8"))["strips"]


def fetch(block):
    lon, lat = block
    key = f"N{lat:02}E{lon:03}.hgt.gz"
    path = CACHE/key
    if not path.is_file():
        with urlopen(f"https://s3.amazonaws.com/elevation-tiles-prod/skadi/{key[:3]}/{key}", timeout=60) as r:
            zipped = r.read()
        if len(gzip.decompress(zipped)) != 3601**2 * 2:
            raise ValueError("Bad height grid " + key)
        path.write_bytes(zipped)
    return path, sha256(path.read_bytes()).hexdigest()


def flatten(h, lon, lat):
    # Make the narrow wheel-contact strip coplanar with the rendered tarmac.
    # The transition is outside the runway, taxiway and graded shoulder.
    for r in AIRFIELDS:
        if not (lon-.07<r["lon"]<lon+1.07 and lat-.07<r["lat"]<lat+1.07):
            continue
        theta = math.radians(r["heading"])
        x0, x1 = max(0,int((r["lon"]-lon-.06)*R)), min(R+1,int((r["lon"]-lon+.06)*R)+1)
        y0, y1 = max(0,int((r["lat"]-lat-.06)*R)), min(R+1,int((r["lat"]-lat+.06)*R)+1)
        if x1<=x0 or y1<=y0:
            continue
        east = (lon + np.arange(x0,x1)/R-r["lon"])*111320*math.cos(math.radians(r["lat"]))
        north = (lat + np.arange(y0,y1)[:,None]/R-r["lat"])*110780
        forward = east*math.sin(theta)+north*math.cos(theta)
        right = east*math.cos(theta)-north*math.sin(theta)
        distance = np.hypot(np.maximum(0,np.maximum(-forward,forward-r["length"])), right)
        # Cover the bilinear interpolation footprint of the wheels. The
        # smallest strips have no parallel taxiway, and their shoulders
        # must end before grading turns a nearby channel into dry land.
        margin, blend = (195., 165.) if r["length"] < 1800 else (320., 440.)
        plan = PLANS.get(r["id"]+"-"+r["end"], {})
        margin, blend = plan.get("margin",margin), plan.get("blend",blend)
        t = np.clip((distance-margin)/blend,0,1)
        # Older elevation and water surveys predate some mountain cuttings
        # and reclaimed aprons. Grade the whole fitted footprint. Inside
        # both intervals the signed distances must be clamped to zero
        # before taking their norm or a trough forms beneath the apron.
        for start,end,left,side,apron_blend in plan.get("platforms",[]):
            along = np.maximum(0,np.maximum(start-forward,forward-end))
            across = np.maximum(0,np.maximum(left-right,right-side))
            t = np.minimum(t,np.hypot(along,across)/apron_blend)
        # A lane that crosses the sea between an island strip and its terminal.
        for start,near,end,far,half,slope in plan.get("banks",[]):
            u, v = end-start, far-near
            part = np.clip(((forward-start)*u+(right-near)*v)/(u*u+v*v),0,1)
            away = np.hypot(forward-start-part*u,right-near-part*v)
            t = np.minimum(t,np.maximum(0,away-half)/slope)
        window = h[y0:y1,x0:x1]
        # Outside its own shoulder a strip never pushes the shore out.
        if r["length"] < 1800 or "fitted" in plan:
            t[(window == SEA) & (distance > margin)] = 1.
        t = t*t*(3.-2.*t)
        window[:] = np.rint(r["alt"]*(1-t)+window*t)


@lru_cache(maxsize=1)
def bay_sea():
    n = (R+1)*(2*R+1)
    data = np.fromfile(DEST/"bay.sea", dtype=np.uint8)
    if data.size != (n+7)//8:
        raise ValueError("Invalid coastal elevation mask")
    return np.unpackbits(data, count=n, bitorder="little").reshape(R+1, 2*R+1).astype(bool)


@lru_cache(maxsize=2)
def coast_bits(name="strait.sea", magic=b"OC01"):
    # Leave the survey bit-packed. Decode one degree at a time so city
    # and rail bakes do not have to hold the whole expanded grid.
    raw = (DEST/name).read_bytes()
    size = struct.calcsize("<4s5H")
    header = struct.unpack("<4s5H", raw[:size])
    width, height = (EAST-WEST)*R+1, (NORTH-SOUTH)*R+1
    if header != (magic, WEST, SOUTH, R, width, height):
        raise ValueError("Unexpected ocean elevation lattice")
    data = np.frombuffer(zlib.decompress(raw[size:]), dtype=np.uint8)
    if data.size != (width*height+7)//8:
        raise ValueError("Truncated ocean elevation lattice")
    return data


@lru_cache(maxsize=1)
def shore_support():
    path = DATA/"city/shore-foundations.json"
    record = json.loads(path.read_text("utf8"))
    if record["survey_sha256"] != sha256((DEST/"strait.sea").read_bytes()).hexdigest():
        raise ValueError("Rebuild the shore supports after changing strait.sea")
    ids = np.asarray(record["cells"],dtype=np.int64)
    width, height = (EAST-WEST)*R+1, (NORTH-SOUTH)*R+1
    if ids.ndim!=1 or np.any(ids<0) or np.any(ids>=width*height) or np.any(np.diff(ids)<=0):
        raise ValueError("Invalid shore support nodes")
    return np.divmod(ids, width)


def lattice(packed, lon, lat):
    """One degree of a packed survey."""
    if not (WEST <= lon < EAST and SOUTH <= lat < NORTH):
        return np.zeros((R+1, R+1), bool)
    width = (EAST-WEST)*R+1
    start = ((lat-SOUTH)*R+np.arange(R+1))[:,None]*width+(lon-WEST)*R
    offsets = start%8
    nbytes = (R+15)//8
    block = packed[np.minimum(start//8+np.arange(nbytes), len(packed)-1)]
    samples = np.unpackbits(block, axis=1, bitorder="little")
    return np.take_along_axis(samples, offsets+np.arange(R+1), axis=1).astype(bool)


def strait_sea(lon, lat, *, supports=True):
    ocean = lattice(coast_bits(), lon, lat)
    if supports and WEST <= lon < EAST and SOUTH <= lat < NORTH:
        rows, cols = shore_support()
        y, x = rows-(lat-SOUTH)*R, cols-(lon-WEST)*R
        on_page = (y>=0) & (y<=R) & (x>=0) & (x<=R)
        ocean[y[on_page],x[on_page]] = False
    return ocean


@lru_cache(maxsize=1)
def reclaimed_nodes():
    """Land newer than the land cover, from tools/reclaimed.py: rows, columns, heights."""
    if not RECLAIMED.is_file():
        return np.zeros((3,0),np.int64)
    record = json.loads(RECLAIMED.read_text("utf8"))
    if (record["step"],record["west"],record["south"]) != (R,WEST,SOUTH):
        raise ValueError("Reclaimed land of another lattice")
    ids,level = (np.concatenate([np.asarray(record[k][i],np.int64) for k in KINDS]) for i in (0,1))
    return np.stack((*np.divmod(ids,(EAST-WEST)*R+1),level))


def grid(path, lon, lat, *, ocean=None, low=True, reclaimed=True):
    h = np.frombuffer(gzip.decompress(path.read_bytes()),">i2").reshape(3601,3601)[::-1,:]
    if np.any(h==-32768):
        raise ValueError("Void samples in "+path.name)
    # A light low-pass kernel before decimation, with shared original edges.
    core = h[4:-4:4,4:-4:4].astype(np.int32)*4
    for dx,dy in [(1,0),(-1,0),(0,1),(0,-1)]:
        core += h[4+dy:3600+dy:4,4+dx:3600+dx:4]
    height = h[::4,::4].astype("<i2")
    height[1:-1,1:-1] = np.rint(core*.125)
    np.maximum(height,SEA,out=height)
    # Coastal DEM returns can be above mean sea level. Correct the shared
    # terrain lattice before grading airfields, roads or the physics atlas.
    if ocean is None:
        ocean = strait_sea(lon,lat)
    height[ocean] = SEA
    if lat == 24 and lon in (117,118):
        start = (lon-117)*R
        ocean = bay_sea()[:, start:start+R+1]
        height[ocean] = SEA
    # Embanked land near sea level has no positive sample in the source. The
    # land cover shows that it is dry. Its real height is not known.
    if low and (DEST/"strait.low").is_file():
        height[lattice(coast_bits("strait.low",b"LL01"),lon,lat) & (height<LOWLAND)] = LOWLAND
    if reclaimed:
        y,x,level = reclaimed_nodes()
        y,x = y-(lat-SOUTH)*R,x-(lon-WEST)*R
        here = (y>=0) & (y<=R) & (x>=0) & (x<=R)
        height[y[here],x[here]] = level[here]
    flatten(height,lon,lat)
    return height


def foundation_grid(path, lon, lat):
    """The datum on which the existing estates and rail decks were fitted.

    Preserve runway grading and the original Xiamen survey. The later
    strait-wide sea mask encodes water at SEA, not a land slope or the
    elevation of a bridge. A bare support grid must not itself depend on
    the shore foundations built from it.
    """
    return grid(path, lon, lat, ocean=np.zeros((R+1, R+1), dtype=bool), reclaimed=False)


def encode(h):
    # Delta from the preceding sample. -128 is an ocean run followed by
    # uint16 length. -127 is a signed 16-bit absolute height escape.
    raw = h.ravel()
    delta = np.diff(raw,prepend=np.int16(0))
    run = raw==SEA
    start = np.flatnonzero(run & ~np.roll(run,1))
    if run[0] and run[-1]:
        start = np.r_[0,start]
    end = np.flatnonzero(run & ~np.roll(run,-1))+1
    if run[0] and run[-1]:
        end = np.r_[end,len(raw)]
    lengths = end-start
    idx = np.flatnonzero(lengths>4)
    start = start[idx]
    lengths = lengths[idx]
    while len(lengths) and max(lengths)>65535:
        long = np.flatnonzero(lengths>65535)
        start = np.r_[start,start[long]+65535]
        lengths = np.r_[lengths,lengths[long]-65535]
        lengths[long] = 65535
    boundary = np.zeros(len(raw)+1,np.int32)
    np.add.at(boundary,start,1)
    np.add.at(boundary,start+lengths,-1)
    sizes = np.where((delta < -126)|(delta > 127),3,1)
    sizes[np.cumsum(boundary[:-1])>0] = 0
    sizes[start] = 3
    pos = sizes.cumsum()-sizes
    payload = np.empty(sizes.sum(),np.uint8)
    normal = sizes==1
    payload[pos[normal]] = delta[normal].astype(np.uint8)
    escape = sizes==3
    payload[pos[escape]] = 129
    payload[pos[escape]+1] = raw[escape] & 255
    payload[pos[escape]+2] = (raw[escape] >> 8) & 255
    payload[pos[start]] = 128
    payload[pos[start]+1] = lengths & 255
    payload[pos[start]+2] = lengths >> 8
    return payload.tobytes()


def patch(keys):
    """Rebuild the named tiles of the installed atlas and keep every other page.

    A moved runway only changes the grading of the tiles around it. Pages
    share their edges, and the tile to the west or south owns them.
    """
    from civic_geometry import tile
    target = DEST/"strait.acd"
    data = target.read_bytes()
    nx,ny = EAST-WEST,NORTH-SOUTH
    head = struct.pack("<4s6H",b"ACD1",WEST,SOUTH,nx,ny,R,L)
    if not data.startswith(head):
        raise ValueError("The installed atlas has another extent")
    start = len(head)+4*(nx*ny+1)
    offsets = np.frombuffer(data,"<u4",nx*ny+1,len(head))
    overview = np.frombuffer(data,"<i2",(L*ny+1)*(L*nx+1),start).reshape(L*ny+1,L*nx+1).copy()
    pages = [data[a:b] for a,b in zip(offsets,offsets[1:])]
    known = {line.split()[1]:line.split()[0] for line in (DEST/"source.sha256").read_text("ascii").splitlines()}
    rebuilt = {}
    for lat,lon in sorted((int(k[1:3]),int(k[4:7])) for k in keys):
        path,digest = fetch((lon,lat))
        if known[path.name]!=digest:
            raise ValueError("Upstream elevations changed "+path.name)
        h = grid(path,lon,lat)
        if lon>WEST: h[:,0] = rebuilt.get((lat,lon-1),tile(lat,lon-1))[:,-1]
        if lat>SOUTH: h[0,:] = rebuilt.get((lat-1,lon),tile(lat-1,lon))[-1,:]
        rebuilt[lat,lon] = h
        x,y = L*(lon-WEST),L*(lat-SOUTH)
        overview[y:y+L+1,x:x+L+1] = h[::R//L,::R//L]
        i = (lat-SOUTH)*nx+lon-WEST
        before = tile(lat,lon)
        pages[i] = encode(h)
        print(path.name,"samples changed",int((h!=before).sum()),"by",int((h.astype(int)-before).min()),"to",int((h.astype(int)-before).max()),"m")
    # A neighbour to the east or north copies these edges. Refuse to leave a step.
    for (lat,lon),h in rebuilt.items():
        for key,mine,theirs in (((lat,lon+1),h[:,-1],0),((lat+1,lon),h[-1,:],1)):
            if key in rebuilt or not (SOUTH<=key[0]<NORTH and WEST<=key[1]<EAST): continue
            other = tile(*key)
            if not np.array_equal(mine,other[:,0] if theirs==0 else other[0,:]):
                raise ValueError(f"Also rebuild N{key[0]:02}E{key[1]:03}")
    size = start+overview.nbytes+np.cumsum([0,*map(len,pages)])
    target.write_bytes(head+np.asarray(size,dtype="<u4").tobytes()+overview.tobytes()+b"".join(pages))
    print(target.stat().st_size,"bytes",sha256(target.read_bytes()).hexdigest())


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--update-hashes",action="store_true",help="record a new upstream revision")
    p.add_argument("--tiles",nargs="+",metavar="N26E119",help="rebuild only these tiles of the installed atlas")
    args = p.parse_args()
    if args.tiles:
        patch(args.tiles)
        return
    CACHE.mkdir(parents=True, exist_ok=True)
    DEST.mkdir(parents=True, exist_ok=True)
    pending = [(lon,lat) for lat in range(SOUTH,NORTH) for lon in range(WEST,EAST)]
    with ThreadPoolExecutor(3) as pool:
        files = list(pool.map(fetch,pending))
    manifest = DEST/"source.sha256"
    hashes = "".join(f"{digest}  {path.name}\n" for path,digest in files)
    if args.update_hashes:
        manifest.write_text(hashes,"ascii",newline="\n")
    if hashes!=manifest.read_text("ascii"):
        raise ValueError("Upstream elevations changed. Inspect before --update-hashes.")
    nx,ny = EAST-WEST,NORTH-SOUTH
    overview = np.empty((L*ny+1,L*nx+1),dtype="<i2")
    head = struct.pack("<4s6H",b"ACD1",WEST,SOUTH,nx,ny,R,L)
    offsets = [len(head)+4*(len(pending)+1)+overview.nbytes]
    pages = []
    north_edges = {}
    for (lon,lat),(path,_) in zip(pending,files):
        h = grid(path,lon,lat)
        # Some source tile boundaries disagree by one sample. Assign every
        # boundary a single owner, including the four-way corner.
        if lon>WEST: h[:,0]=east_edge
        if lat>SOUTH: h[0,:]=north_edges[lon]
        east_edge = h[:,-1].copy()
        north_edges[lon] = h[-1,:].copy()
        x,y = L*(lon-WEST),L*(lat-SOUTH)
        overview[y:y+L+1,x:x+L+1]=h[::R//L,::R//L]
        pages.append(encode(h))
        offsets.append(offsets[-1]+len(pages[-1]))
    target = DEST/"strait.acd"
    with target.open("wb") as output:
        output.write(head)
        output.write(np.array(offsets,dtype="<u4").tobytes())
        output.write(overview.tobytes())
        output.writelines(pages)
    print(len(pages), "tiles",target.stat().st_size,"bytes",sha256(target.read_bytes()).hexdigest())


if __name__=="__main__":
    main()
