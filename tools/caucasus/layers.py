# SPDX-License-Identifier: GPL-3.0-or-later
"""Shared projection, land mask and linework for the two scenery scales."""
import gzip
import math
import struct
import zlib

import mapbox_vector_tile
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import map_coordinates
from shapely.geometry import box, shape

from sources import filename, mercator, tiles
from road_profile import classify, cross_section

# The generalized regional source does not distinguish every link or grade.
BRIDGE, TUNNEL = 1, 2


def elevation(bounds, size, z):
    """Terrarium pixels sample the centres of Web Mercator cells."""
    west, south, east, north = bounds
    pieces = list(tiles(z, *bounds, padding=0.5/256))
    _, x0, y0 = pieces[0]
    _, x1, y1 = pieces[-1]
    dem = np.empty(((y1-y0+1)*256, (x1-x0+1)*256), np.float32)
    for tile in pieces:
        _, x, y = tile
        with Image.open(filename(tile, "png")) as image:
            r, g, b = np.asarray(image.convert("RGB"), dtype=np.float32).transpose(2, 0, 1)
        i, j = (y-y0)*256, (x-x0)*256
        dem[i:i+256, j:j+256] = r*256 + g + b/256 - 32768
    u = ((np.linspace(west, east, size[0])/180+1)*(1 << (z-1))-x0)*256-.5
    lat = np.radians(np.linspace(north, south, size[1]))
    v = ((1-np.arcsinh(np.tan(lat))/np.pi)*(1 << (z-1))-y0)*256-.5
    return map_coordinates(dem, np.broadcast_arrays(v[:, None], u), order=1, mode="nearest")


def parts(geometry, simple):
    kind = geometry["type"]
    if kind == simple:
        yield geometry["coordinates"]
    elif kind == "Multi"+simple:
        yield from geometry["coordinates"]


class Tile:
    def __init__(self, key, bounds):
        z, self.x, self.y = key
        self.n = 1 << z
        decoded = mapbox_vector_tile.decode(gzip.decompress(filename(key).read_bytes()),
                                           default_options={"y_coord_down": True})
        self.layers = {k: v["features"] for k, v in decoded.items()}
        assert all(v["extent"] == 4096 for v in decoded.values())
        west, south, east, north = bounds
        left, top = mercator(west, north, z)
        right, bottom = mercator(east, south, z)
        self.clip = box(max(0, left-self.x)*4096, max(0, top-self.y)*4096,
                        min(1, right-self.x)*4096, min(1, bottom-self.y)*4096)
        a, b, c, d = self.clip.bounds
        (w, n), (e, s) = self.geo([[a, b], [c, d]])
        self.bounds = w, s, e, n

    def geo(self, points):
        uv = np.asarray(points, dtype=float)
        x = (self.x + uv[:, 0]/4096)/self.n
        y = (self.y + uv[:, 1]/4096)/self.n
        return np.column_stack((x*360-180, np.degrees(np.arctan(np.sinh(np.pi*(1-2*y))))))

    def roads(self):
        for f in self.layers.get("roads", []):
            p = f["properties"]
            if p.get("kind") not in ("highway", "major_road", "minor_road"):
                continue  # No ferry, path, airport or railway as a paved road.
            kind = p.get("kind_detail", "")
            tier = classify(kind)
            one = p.get("oneway") in (True, "yes", "1", "-1") or kind == "motorway" or kind.endswith("_link")
            width, _, _ = cross_section(kind, 0, one)
            flags = (BRIDGE if p.get("is_bridge") else 0) | (TUNNEL if p.get("is_tunnel") else 0)
            # Clip, don't discard the tile buffer wholesale. Both adjoining
            # pages then retain exactly the same endpoint at the join.
            clipped = shape(f["geometry"]).intersection(self.clip)
            for line in getattr(clipped, "geoms", [clipped]):
                if line.geom_type == "LineString" and line.length > 0:
                    yield tier, flags, round(width*100), self.geo(line.coords).astype("<f4")

    def polygons(self, layer):
        for f in self.layers.get(layer, []):
            for polygon in parts(f["geometry"], "Polygon"):
                if polygon:
                    yield f["properties"], polygon


def pixels(coords, bounds, size):
    w, s, e, n = bounds
    return (coords - (w, n)) * ((size[0]-1)/(e-w), (size[1]-1)/(s-n))


def water_mask(tile, surface, bounds):
    # Keep polygon holes (islands) and crop the margin of each vector tile.
    w, s, e, n = tile.bounds
    (a, b), (c, d) = pixels(np.array([[w, n], [e, s]]), bounds, surface.size).round().astype(int)
    local = Image.new("L", (c-a+1, d-b+1))
    draw = ImageDraw.Draw(local)
    for p, polygon in tile.polygons("water"):
        if p["kind"] in ("bay", "swimming_pool", "fountain"):
            continue
        for i, ring in enumerate(polygon):
            pts = pixels(tile.geo(ring), bounds, surface.size)-(a, b)
            draw.polygon(pts.round().astype(int).ravel().tolist(), 255 if i == 0 else 0)
    surface.paste(local, (int(a), int(b)))


def save_roads(path, pages, geographic=None):
    """Page centre in geographic units, then visible bounds in the layer CRS.
    Per stroke: road class, flags, fitted width in cm, vertex count and float32 pairs.
    """
    records = []
    for bounds, lines in pages:
        if not lines:
            continue
        west, south, east, north = bounds
        centre = (west+east)*.5, (south+north)*.5
        lon, lat = geographic(*centre, inverse=True) if geographic else centre
        raw = bytearray()
        for tier, flags, width, points in lines:
            raw.extend(struct.pack("<BBHH", tier, flags, width, len(points)))
            raw.extend(points.tobytes())
        block = zlib.compress(raw, 6)
        key = math.floor(lon*100000), math.floor(-lat*100000)
        records.append((key, struct.pack("<ii4fII", *key, *bounds, len(block), len(raw)) + block))
    with path.open("wb") as f:
        f.write(struct.pack("<4sI", b"RDS1", len(records)))
        for _, record in sorted(records):
            f.write(record)


def distance_km(points):
    v = np.radians(points.astype(float))
    delta = np.diff(v, axis=0)
    return np.hypot(delta[:, 0]*np.cos((v[:-1, 1]+v[1:, 1])*.5), delta[:, 1]).sum()*6371.0088


def save_height(path, h):
    # Signed metres, water is a separate layer (Caspian shores lie below MSL).
    path.write_bytes(zlib.compress(h.round().astype("<i2").tobytes(), 6))
