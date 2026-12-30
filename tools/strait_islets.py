# SPDX-License-Identifier: GPL-3.0-or-later
"""Recover offshore relief that falls between samples of the flight DEM.

Coastlines derive from the licensed OSM extracts. Positive raw Skadi
samples inside each ring control elevation when available. Other features
use an explicitly estimated, shore-distance-limited exposed rock profile.
"""
import argparse
from collections import defaultdict, Counter
from functools import lru_cache
import gzip
import json
import math
from pathlib import Path
import struct

import numpy as np
import osmium
from scipy.spatial import cKDTree
import shapely

from bake_terrain import CACHE, grid
from strait_pages import CITY, ROOT, WEST, EAST, SOUTH, NORTH, verify_source
from map_edges import PROVINCES, WEST as CHART_WEST

STAGE = ROOT/"local/bake/strait/coast.jsonl"
LON, LAT = 119.31, 26.057
METRES = np.array([100069.349705, -110788.866478])
PITCH = 12000
HEADER = struct.Struct("<4sII4d")


def extract():
    STAGE.parent.mkdir(exist_ok=True, parents=True)
    seen = set()
    with STAGE.open("w", encoding="utf8", newline="\n") as file:
        for region in PROVINCES:
            name=region+"-261225.osm.pbf"
            source = CACHE/name
            verify_source(source)
            mask = osmium.filter.TagFilter(("natural","coastline"), ("place","island"), ("place","islet"))
            count = 0
            for way in osmium.FileProcessor(str(source)).with_locations().with_filter(mask):
                if not way.is_way() or way.id in seen or way.tags.get("military"):
                    continue
                if not all(n.location.valid() for n in way.nodes):
                    continue
                points = [(n.lon, n.lat) for n in way.nodes]
                if len(points) < 2 or not any(CHART_WEST < x < EAST and SOUTH < y < NORTH for x, y in points):
                    continue
                seen.add(way.id)
                count += 1
                file.write(json.dumps(points, separators=(",",":"))+"\n")
            print(name, count, "shoreline ways", flush=True)


def islands():
    lines = []
    with STAGE.open(encoding="utf8") as stream:
        for line in stream:
            shape = shapely.remove_repeated_points(shapely.LineString(json.loads(line)))
            if shape.is_valid and shape.length > 0:
                lines.append(shape)
    # A closed contour may coincide with a segment used by a neighbouring
    # coastline. Keep it separately and join the remaining ways only at
    # their real endpoints. Never close a line at an extract boundary.
    open_lines = shapely.MultiLineString([v for v in lines if not v.is_ring])
    merged = shapely.get_parts(shapely.line_merge(open_lines))
    shells = [v for v in lines if v.is_ring]+[v for v in merged if v.is_ring]
    by_ring = {}
    for shell in shells:
        p = shapely.normalize(shapely.Polygon(shell))
        if p.is_valid and p.area > 0:
            by_ring[p.wkb] = p
    rings = list(by_ring.values())
    return sorted(rings, key=lambda p: (math.floor(p.centroid.x), math.floor(p.centroid.y), p.bounds))


@lru_cache(maxsize=3)
def relief(x, y):
    path = CACHE/f"N{y}E{x}.hgt.gz"
    raw = np.frombuffer(gzip.decompress(path.read_bytes()), ">i2").reshape(3601, 3601)[::-1]
    return grid(path, x, y), raw


def samples(shape, fine):
    """Only sample within the polygon. Include both sides of degree lines."""
    step = 3600 if fine else 900
    left, bottom, right, top = shape.bounds
    for x in range(max(WEST, math.floor(left)), min(EAST, math.ceil(right))):
        for y in range(max(SOUTH, math.floor(bottom)), min(NORTH, math.ceil(top))):
            field = relief(x, y)[int(fine)]
            lo = max(0, math.floor((left-x)*step))
            hi = min(step, math.ceil((right-x)*step))
            a = max(0, math.floor((bottom-y)*step))
            b = min(step, math.ceil((top-y)*step))
            v, u = np.nonzero(field[a:b+1, lo:hi+1] > 0)
            u += lo
            v += a
            if not len(u):
                continue
            lon, lat = x+u/step, y+v/step
            inside = shapely.contains_xy(shape, lon, lat)
            if np.any(inside):
                yield np.column_stack((lon[inside],lat[inside],field[v[inside],u[inside]]))


def emerged(shape):
    # A contour smaller than a DEM cell can be dry even without a lattice
    # vertex inside it, particularly at reservoir elevations. Test the same
    # bilinear surface sampled by the flight solver before adding relief.
    if shape.area > .05 or next(samples(shape,False), None) is not None:
        return True
    point = shape.representative_point()
    x,y = math.floor(point.x),math.floor(point.y)
    if not WEST <= x < EAST or not SOUTH <= y < NORTH:
        return True
    field = relief(x,y)[0]
    u,v = (point.x-x)*900.,(point.y-y)*900.
    i,j = int(u),int(v)
    row = field[j:j+2,i]*(1.-u+i)+field[j:j+2,i+1]*(u-i)
    return row[0]*(1.-v+j)+row[1]*(v-j) > 0.


def triangulate(shape, heights):
    centre = np.array(shape.centroid.coords[0])
    projected = (centre-[LON,LAT])*METRES
    address = np.floor(projected/PITCH).astype(int)
    offset = (address+.5)*PITCH
    patch = shapely.transform(shape, lambda pts: (pts-[LON,LAT])*METRES-offset)
    # Split each constrained triangle at its centroid and edge midpoints.
    # Both sides of an internal edge use the same height at its midpoint.
    parts = shapely.get_parts(shapely.constrained_delaunay_triangles(patch))
    if not len(parts):
        return None
    base = shapely.get_coordinates(parts).reshape(-1,4,2)[:,:3]
    edges = np.empty((len(base),6,2))
    edges[:,::2] = base
    edges[:,1::2] = (base+np.roll(base,-1,axis=1))*.5
    middle = np.repeat(base.mean(axis=1)[:,None,:],6,axis=1)
    corners = np.stack((edges,np.roll(edges,-1,axis=1),middle),axis=2).reshape(-1,3,2)
    unique, which = np.unique(corners.reshape(-1,2), axis=0, return_inverse=True)
    depth = shapely.distance(shapely.points(unique), patch.boundary)
    if heights:
        raw = np.concatenate(heights)
        stations = (raw[:,:2]-[LON,LAT])*METRES-offset
        dist, index = cKDTree(stations).query(unique, k=list(range(1, min(4,len(raw))+1)))
        weights = 1./np.maximum(.25,dist)**2
        peak = np.sum(raw[index,2]*weights,axis=1)/weights.sum(axis=1)
        z = peak*np.minimum(1., depth/np.maximum(1., np.minimum(15., peak*.43)))
    else:
        # A silhouette is known but the source grid has no positive return.
        # This is an estimate, never a sounding or a recorded island height.
        z = np.minimum(6., .39*depth+.22*(1.-np.exp(-depth)))
    z[depth<.002] = 0.
    verts = np.column_stack((unique[:,0],z,unique[:,1])).astype("<f4")
    triangles = verts[which.ravel()].reshape(-1,3,3)
    a,b = (triangles[:,1:]-triangles[:,:1]).transpose(1,0,2)
    cross = a[:,2]*b[:,0]-a[:,0]*b[:,2]
    flip = cross < 0
    triangles[flip] = triangles[flip][:,[0,2,1]]
    triangles = triangles[np.abs(cross) > .00001]
    if not len(triangles) or not np.isfinite(triangles).all():
        return None
    area = float(np.abs(cross).sum())*.5
    if abs(area-patch.area) > max(.15,patch.area*.002):
        raise ValueError("Coastline area changed while triangulating")
    return tuple(address), triangles, patch.area


def bake(out):
    groups = defaultdict(list)
    counts = Counter()
    area = 0.
    for shape in islands():
        # A large landmass is already part of the coarse grid. Avoid a
        # full-resolution scan of the main island or individual city blocks.
        if emerged(shape):
            counts["base"] += 1
            continue
        heights = list(samples(shape,True))
        result = triangulate(shape, heights)
        if result is None:
            counts["degenerate"] += 1
            continue
        key, mesh, extent = result
        groups[key].append(mesh)
        area += extent
        counts["sampled" if heights else "estimated"] += 1
        counts["triangles"] += len(mesh)
    path = out/"islets.shore"
    with path.open("wb") as file:
        file.write(HEADER.pack(b"SI01", len(groups), PITCH, LON, LAT, METRES[0], -METRES[1]))
        for (x,z), members in sorted(groups.items()):
            triangles = np.concatenate(members)
            file.write(struct.pack("<iiI", x, z, len(triangles)))
            file.write(triangles.tobytes())
    if not 44 < path.stat().st_size < 100_000_000:
        raise ValueError("Unexpected shoreline file size")
    summary = dict(counts, area_m2=round(area), cells=len(groups), bytes=path.stat().st_size)
    (out/"islets.json").write_text(json.dumps(summary, sort_keys=True, indent=2)+"\n",
                                   encoding="utf8", newline="\n")
    print(summary, flush=True)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--extract", action="store_true")
    cli.add_argument("--output", type=Path, default=CITY)
    cli.add_argument("--stage", type=Path, default=STAGE)
    args = cli.parse_args()
    STAGE=args.stage
    args.output.mkdir(exist_ok=True,parents=True)
    if args.extract:
        extract()
    bake(args.output)
