# SPDX-License-Identifier: GPL-3.0-or-later
"""Index public OSM geometry once per extract, then compare by stable feature id.

The two databases are never edited during a comparison. Run "index" on each
complete region separately. The region name defines the comparison boundary.
"""
from pathlib import Path
import argparse
from collections import Counter
from contextlib import closing
import hashlib
import json
import math
import os
import sqlite3
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
BOUNDS = json.loads((ROOT/"data/strait.json").read_text("utf8"))["bounds_deg"]
SCOPE = "2026.12.29-r1"
KINDS = ("building", "building:part", "highway", "railway", "public_transport",
         "bridge", "tunnel", "aeroway", "waterway", "natural", "water", "landuse",
         "leisure", "amenity", "historic", "tourism", "place", "man_made")
ATTRS = frozenset(KINDS + tuple("""height min_height building:levels building:min_level
    building:material building:colour roof:shape roof:levels roof:colour roof:material
    roof:height roof:orientation roof:direction direction name name:zh name:en ref
    lanes lanes:forward lanes:backward layer service one-way oneway surface width
    lit location covered junction maxspeed tracktype station highspeed sport
    tower:type bridge:structure bridge:movable intermittent construction
    building:architecture building:use type area""".split()))
DDL = """
CREATE TABLE meta(k TEXT PRIMARY KEY,v TEXT);
CREATE TABLE features(fid INTEGER PRIMARY KEY,kind TEXT NOT NULL,geom BLOB NOT NULL,
                      tags TEXT NOT NULL,west REAL,south REAL,east REAL,north REAL);
"""
INSERT = "INSERT INTO features VALUES(?,?,?,?,?,?,?,?)"
OSM = "© OpenStreetMap contributors · ODbL 1.0 · https://www.openstreetmap.org/copyright"


def pack(obj):
    return json.dumps(obj, separators=(",", ":"), ensure_ascii=False, sort_keys=True)


def fid(key):
    if not key or key[0] not in "nwr" or not key[1:].isdigit():
        raise ValueError("Expected n123, w123 or r123 (stable OSM id)")
    return int(key[1:])*4 + "nwr".index(key[0])


def ref(ident):
    return "nwr"[ident % 4] + str(ident//4)


def records(source, stats):
    import shapely as sp
    if source.suffix in (".json", ".geojson"):
        for feature in json.loads(source.read_text("utf8"))["features"]:
            yield fid(feature["id"]), feature["properties"], sp.geometry.shape(feature["geometry"])
        return
    import osmium
    factory = osmium.geom.WKBFactory()
    stream = osmium.FileProcessor(str(source)).with_locations().with_areas()
    for obj in stream.with_filter(osmium.filter.KeyFilter(*KINDS)):
        if obj.is_relation() or (obj.is_area() and obj.from_way()):
            continue
        tags = {tag.k:tag.v for tag in obj.tags if tag.k in ATTRS or tag.k=="military"}
        try:
            if obj.is_node():
                if not any(k in tags for k in ("place","railway","man_made","amenity",
                                               "historic","tourism","public_transport","aeroway")):
                    continue
                key, blob = obj.id*4, factory.create_point(obj)
            elif obj.is_way():
                key, blob = obj.id*4+1, factory.create_linestring(obj)
            else:
                key, blob = obj.orig_id()*4+2, factory.create_multipolygon(obj)
            shape = sp.from_wkb(blob)
        except (RuntimeError, ValueError, osmium.InvalidLocationError, sp.errors.GEOSException):
            stats["unresolved"] += 1
            continue
        if (shape.geom_type=="LineString" and shape.is_closed and len(shape.coords)>=4
                and (tags.get("area")=="yes" or "building" in tags or "building:part" in tags
                     or not ("highway" in tags or "railway" in tags or "waterway" in tags))):
            shape = sp.Polygon(shape.coords)
        yield key, tags, shape


def index(source, target, region):
    import shapely as sp
    begin = time.monotonic()
    if not region.strip():
        raise ValueError("Declare a region shared by both snapshots")
    target.parent.mkdir(exist_ok=True, parents=True)
    tmp = target.with_suffix(target.suffix+".part")
    if target.exists() or tmp.exists():
        raise FileExistsError("Preserve earlier snapshots. Use a fresh index name.")
    stats = Counter()
    with source.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    db = sqlite3.connect(tmp)
    db.executescript("PRAGMA journal_mode=OFF;PRAGMA synchronous=OFF;PRAGMA cache_size=-65536;"+DDL)
    batch = []
    try:
        for key, t, geom in records(source, stats):
            cat = next((k for k in KINDS if t.get(k)), None)
            if cat is None or t.get("military") or "military" in [t.get("landuse"),t.get("building")]:
                continue
            if geom is None or geom.is_empty:
                stats["empty"] += 1
                continue
            w,s,e,n = geom.bounds
            if e < BOUNDS["west"] or n < BOUNDS["south"] or w > BOUNDS["east"] or s > BOUNDS["north"]:
                continue
            # Rotating a ring's start node changes neither the building nor
            # its holes. Keep the order of linear ways for traffic direction.
            if geom.geom_type in ("MultiPolygon","Polygon"):
                geom = sp.normalize(geom)
            tags = pack({k:v for k,v in t.items() if k in ATTRS})
            batch.append((key,cat,sp.to_wkb(geom,byte_order=1),tags,w,s,e,n))
            stats[cat]+=1
            if len(batch)>=10000:
                db.executemany(INSERT,batch)
                batch.clear()
        db.executemany(INSERT,batch)
        count = db.execute("SELECT count(*) FROM features").fetchone()[0]
        if not count:
            raise ValueError("No indexed features in this extract")
        meta = dict(scope=SCOPE, region=region, bounds=BOUNDS, count=count, source=source.name,
                    sha256=digest, stats=dict(stats), attribution=OSM)
        db.executemany("INSERT INTO meta VALUES(?,?)", ((k,pack(v)) for k,v in meta.items()))
        db.commit()
    finally:
        db.close()
    tmp.replace(target)
    print(pack(meta), "%.2f s"%(time.monotonic()-begin), flush=True)


def bounds_arm(bounds,pad):
    w,s,e,n=bounds
    return w-pad/95000.,s-pad/110000.,e+pad/95000.,n+pad/110000.


def intersects(a,b):
    return a[0]<=b[2] and a[2]>=b[0] and a[1]<=b[3] and a[3]>=b[1]


class Coverage:
    """Map source footprints to overlapping, nonuniform city and regional assets."""
    def __init__(self):
        self.districts = {}
        self.pages = {}
        for row in json.loads((ROOT/"data/city/districts.json").read_text("utf8")):
            lon,lat=row["lon"],row["lat"]
            q=1.-.00669437999014*math.sin(math.radians(lat))**2
            a=6378137.*math.radians(1.)/math.sqrt(q)
            dx=row["width"]/(2*a*math.cos(math.radians(lat)))
            dy=row["height"]/(2*a*(1.-.00669437999014)/q)
            key=row["key"]
            self.districts[key]=(lon-dx,lat-dy,lon+dx,lat+dy)
            for page in self.tiles(self.districts[key]):
                self.pages.setdefault(page,set()).add(key)

    @staticmethod
    def tiles(b):
        x0,y0,x1,y1=(math.floor((v-BOUNDS[k])*8) for v,k in zip(b,("west","south","west","south")))
        for x in range(max(0,x0),min(x1+1,8*(BOUNDS["east"]-BOUNDS["west"]))):
            for y in range(max(0,y0),min(y1+1,8*(BOUNDS["north"]-BOUNDS["south"]))):
                yield x,y

    def affected(self,b):
        padded=bounds_arm(b,160.)
        tiles=list(self.tiles(padded))
        candidates={key for tile in tiles for key in self.pages.get(tile,())}
        return [k for k in candidates if intersects(self.districts[k],padded)],tiles


# Compare BLOBs in SQLite. Unchanged geometries never cross into Python.
DIFF = """
SELECT a.fid,a.kind,a.geom,a.tags,a.west,a.south,a.east,a.north,
             b.kind,b.geom,b.tags,b.west,b.south,b.east,b.north
FROM main.features a LEFT JOIN newer.features b USING(fid)
WHERE b.fid IS NULL OR a.kind<>b.kind OR a.tags<>b.tags OR a.geom<>b.geom
UNION ALL
SELECT b.fid,NULL,NULL,NULL,NULL,NULL,NULL,NULL,b.kind,b.geom,b.tags,b.west,b.south,b.east,b.north
FROM newer.features b WHERE NOT EXISTS (SELECT 1 FROM main.features a WHERE a.fid=b.fid)
"""


def metadata(db,schema="main"):
    return {k:json.loads(v) for k,v in db.execute(f"SELECT k,v FROM {schema}.meta")}


def watch(db,area=None):
    import shapely as sp
    for row in db.execute(DIFF):
        a,b=row[1:8],row[8:]
        if area and not any(t[0] and intersects(t[3:],area) for t in (a,b)):continue
        mode = "new" if not a[0] else "removed" if not b[0] else (
            "both" if a[1]!=b[1] and a[2]!=b[2] else "geometry" if a[1]!=b[1] else "tags")
        old,new= (json.loads(t[2]) if t[0] else {} for t in (a,b))
        keys=sorted(k for k in set(old)|set(new) if old.get(k)!=new.get(k))
        def feature(t,side):
            if not t[0]:return None
            return dict(type="Feature",id=ref(row[0]),bbox=t[3:],
                        geometry=json.loads(sp.to_geojson(sp.from_wkb(t[1]))),
                        properties=dict(layer=t[0],change=mode,side=side,changed=keys,
                                        tags=json.loads(t[2])))
        yield mode,feature(a,"before"),feature(b,"after")


def compare(before,after,out,area=None):
    start=time.monotonic()
    stats,by_kind=Counter(),Counter()
    coverage=Coverage()
    impacts={}
    pages=set()
    if area and (len(area)!=4 or not all(map(math.isfinite,area)) or area[2]<=area[0] or area[3]<=area[1]):
        raise ValueError("Expected west south east north")
    with closing(sqlite3.connect(before.resolve().as_uri()+"?mode=ro",uri=True)) as db:
        db.execute("ATTACH DATABASE ? AS newer",(after.resolve().as_uri()+"?mode=ro",))
        db.execute("PRAGMA cache_size=-65536")
        db.execute("PRAGMA newer.cache_size=-65536")
        a,b=metadata(db),metadata(db,"newer")
        if a["scope"]!=SCOPE or any(a[k]!=b[k] for k in ("scope","bounds","region")):
            raise ValueError("Incompatible region or layer schema. Re-index both full extracts.")
        out.mkdir(exist_ok=False,parents=True)
        html=(Path(__file__).with_name("osm_overlay.html")).read_text("utf8")
        top,bot=html.split("/*DATA*/")
        with (out/"before.geojson").open("w",encoding="utf8") as fa, \
             (out/"after.geojson").open("w",encoding="utf8") as fb, \
             (out/"index.html").open("w",encoding="utf8") as ui:
            for f in (fa,fb):f.write('{"type":"FeatureCollection","attribution":'+pack(OSM)+',"features":[')
            ui.write(top+"[")
            total=0
            sep=["",""]
            for change,prior,current in watch(db,area):
                stats[change]+=1
                by_kind[(current or prior)["properties"]["layer"]]+=1
                active=set()
                for i,(f,item) in enumerate(((fa,prior),(fb,current))):
                    if not item:continue
                    keys,tiles=coverage.affected(item["bbox"])
                    active.update(keys)
                    pages.update(tiles)
                    f.write(sep[i]+pack(item))
                    sep[i]=",\n"
                for k in active:
                    impacts.setdefault(k,Counter())[change]+=1
                ui.write(("," if total else "")+pack([prior,current,sorted(active)]).replace("<","\\u003c"))
                total+=1
            for f in (fa,fb):f.write("]}\n")
            ui.write("]"+bot)
        partial = any(x["stats"].get("unresolved",0) or x["stats"].get("empty",0) for x in (a,b))
        report=dict(before=a,after=b,filter=area,changes=stats,total=total,
                    by_layer=by_kind,review_missing_geometry=partial,
                    counts_are_observations=True,districts=impacts,
                    pages_1_8_degree=sorted(pages),halo_m=160,
                    atlas_districts=len(coverage.districts),attribution=OSM)
        (out/"affected.json").write_text(json.dumps(report,ensure_ascii=False,indent=2,sort_keys=True)+"\n","utf8")
    print(f"{a['region']} · {dict(stats)} · {len(impacts)}/{len(coverage.districts)} districts · "
          f"{len(pages)} pages · {time.monotonic()-start:.2f} s")
    if partial:print("Incomplete geometries in source. Review additions and removals before rebaking.")
    return report


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    commands=parser.add_subparsers(dest="op",required=True)
    make=commands.add_parser("index")
    make.add_argument("source",type=Path)
    make.add_argument("snapshot",type=Path)
    make.add_argument("--region",required=True)
    diff=commands.add_parser("compare")
    diff.add_argument("before",type=Path)
    diff.add_argument("after",type=Path)
    diff.add_argument("out",type=Path)
    diff.add_argument("--bbox",type=float,nargs=4,metavar=("W","S","E","N"))
    opts=parser.parse_args()
    if opts.op=="index":index(opts.source,opts.snapshot,opts.region)
    else:compare(opts.before,opts.after,opts.out,opts.bbox)
