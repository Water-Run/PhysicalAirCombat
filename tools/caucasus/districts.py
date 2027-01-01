# SPDX-License-Identifier: GPL-3.0-or-later
"""Fit surveyed city footprints and drape local street classification on the detailed DEM."""
import json
import math

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter
import shapely
from shapely.geometry import Polygon, box
from shapely.affinity import rotate

from landmarks import build
from layers import Tile, distance_km, elevation, pixels, save_height, save_roads, water_mask
from mesh import Mesh
from sources import DATA, tiles, window

OUT = DATA / "districts"
GRID = 193
SIZE = (1537, 1537)
COVER = {"residential": "#aeab97", "industrial": "#a49c92", "commercial": "#b7ac98",
         "wood": "#496842", "forest": "#55704a", "garden": "#82955b", "grass": "#96aa72",
         "park": "#7b995d", "cemetery": "#7d925e", "sand": "#d2c090", "pitch": "#7ba377",
         "parking": "#91918b", "scrub": "#829764", "farmland": "#adad79"}


def surroundings(pages, bounds, site, ground, span):
    m = Mesh()
    count = estimated = 0
    # Guard against duplicating the authored mass, including rotated podiums.
    w, d = site["width"]*.53, site["depth"]*.53
    keep_out = rotate(box(-w, -d, w, d), site["yaw"], origin=(0, 0))
    shapely.prepare(keep_out)
    for tile in pages:
        for p, rings in tile.polygons("buildings"):
            if p["kind"] != "building":
                continue
            # Reject the repeated part of a buffered tile. Keep one complete outline.
            poly = Polygon(rings[0], rings[1:])
            if poly.area < 120 or not tile.clip.covers(poly.centroid):
                continue
            ring = (pixels(tile.geo(rings[0]), bounds, (2, 2))-.5)*span
            if np.max(np.abs(ring.mean(axis=0))) > 1230:
                continue
            inner = [(pixels(tile.geo(r), bounds, (2, 2))-.5)*span for r in rings[1:]]
            poly = Polygon(ring, inner)
            if not poly.is_valid or poly.area < 48 or keep_out.intersects(poly):
                continue
            poly = shapely.orient_polygons(poly.simplify(1.3))
            if poly.is_empty:
                continue
            height = p.get("height")
            if not height:
                estimated += 1
                height = 7 if poly.area < 190 else 13
            footprint = np.array(poly.exterior.coords)
            ij = np.clip(np.rint((footprint/span+.5)*(GRID-1)).astype(int), 0, GRID-1)
            sample = ground[ij[:, 1], ij[:, 0]]
            base = float(sample.min())-2
            top = float(sample.max())+max(3, min(height, 280))
            tint = ("c4b7a6", "d2cbbb", "b6ada0", "b5b4b1")[int(poly.area)%4]
            roof = "907369" if poly.area < 250 else "85888a"
            for r in (poly.exterior, *poly.interiors):
                a = list(r.coords)[:-1]
                m.wall([(x, base, z) for x, z in a], [(x, top, z) for x, z in a], tint)
            for tri in shapely.constrained_delaunay_triangles(poly).geoms:
                a = list(tri.exterior.coords)[:3]
                if tri.exterior.is_ccw:
                    a.reverse()
                m.face(roof, *((x, top, z) for x, z in a))
            count += 1
    return m, count, estimated


def district(site):
    folder = OUT / site["id"]
    folder.mkdir(parents=True, exist_ok=True)
    bounds = window(site)
    # Metric scales of the local WGS84 frame used in native/geo.gd.
    q = 1-.00669437999014*math.sin(math.radians(site["lat"]))**2
    r = 6378137*math.pi/180/math.sqrt(q)
    span = np.array([r*.028, r*(1-.00669437999014)/q*.028])
    pages = [Tile(key, bounds) for key in tiles(14, *bounds)]
    roads = [(t.bounds, list(t.roads())) for t in pages]
    save_roads(folder/"roads.bin", roads)
    surface = Image.new("RGB", SIZE, "#a1a382")
    mask = Image.new("L", SIZE)
    draw = ImageDraw.Draw(surface)
    for tile in pages:
        for p, polygon in tile.polygons("landuse"):
            colour = COVER.get(p.get("kind"))
            if colour:
                draw.polygon(pixels(tile.geo(polygon[0]), bounds, SIZE).round().astype(int).ravel().tolist(), colour)
        water_mask(tile, mask, bounds)
    surface.paste("#396e80", (0, 0, *SIZE), mask)
    lines = [line for _, page in roads for line in page]
    # Streets stay vector data so the same material can render them at any resolution.
    surface.save(folder/"surface.webp", quality=92)
    wet = np.asarray(mask)[::8, ::8] != 0
    h = gaussian_filter(elevation(bounds, (GRID, GRID), 12), 1.25)
    if wet.any():
        # Only level connected coastal water. River grades retain their sampled height.
        h[wet & (h < 6)] = site.get("sea_level", 0)
    mid = GRID//2
    if wet[mid, mid]:
        raise ValueError("water at site centre: "+site["id"])
    base = round(float(h[mid, mid]))
    # Grade the estimated foundation and ease it back into the sampled hillside.
    z, x = np.mgrid[-1:1:complex(GRID), -1:1:complex(GRID)]*span[0]/2
    a = math.radians(site["yaw"])
    dx = np.abs(x*math.cos(a)+z*math.sin(a))-site["width"]/2
    dz = np.abs(z*math.cos(a)-x*math.sin(a))-site["depth"]/2
    blend = np.clip((np.maximum(dx, dz)-12)/44, 0, 1)
    h = np.where(wet, h, base+(h-base)*blend).round()
    # A coarse posting can interpolate a submerged corner into a foundation.
    # Check all the footprint pixels, including the ones between DEM postings.
    angle = site["yaw"]
    xx, zz = np.array(rotate(box(-site["width"]/2, -site["depth"]/2,
                                 site["width"]/2, site["depth"]/2), angle).exterior.xy)
    corners = (np.stack([xx, zz], axis=-1)/span+.5)*(SIZE[0]-1)
    footprint = Image.new("L", SIZE)
    ImageDraw.Draw(footprint).polygon(corners.round().astype(int).ravel().tolist(), 255)
    flooded = float((np.asarray(mask)[np.asarray(footprint)>0]>0).mean())
    if flooded > .01:
        raise ValueError(f"{site['id']} wet foundation: {flooded:.3%}")
    h[np.maximum(dx, dz)<=12] = base
    save_height(folder/"height.bin", h)
    blocks, count, estimated = surroundings(pages, bounds, site, h, span)
    block_faces = blocks.write(folder/"blocks.bin")
    main = build(site)
    faces = main.write(folder/"landmark.bin", site["yaw"], base)
    return {"id": site["id"], "bounds": bounds, "span": span.round(3).tolist(), "grid": GRID,
            "base": base, "blocks": count, "estimated": estimated, "triangles": faces,
            "block_triangles": block_faces, "strokes": len(lines), "wet_fraction": round(flooded, 5),
            "street_km": round(float(sum(distance_km(line[-1]) for line in lines)), 2)}


if __name__ == "__main__":
    results = []
    for item in json.loads((DATA/"sites.json").read_text("utf8")):
        row = district(item)
        results.append(row)
        print(row["id"], row["base"], row["blocks"], row["strokes"], flush=True)
    (OUT/"index.json").write_text(json.dumps(results, indent=2)+"\n", encoding="utf8", newline="\n")
