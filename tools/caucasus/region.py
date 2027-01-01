# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake one metric chart, line network and terrain grid for the entire theatre."""
import json

import numpy as np
from PIL import Image, ImageDraw
from pyproj import Proj
from scipy.ndimage import distance_transform_edt, gaussian_filter, label, map_coordinates
from shapely.geometry import LineString, box

from layers import Tile, TUNNEL, distance_km, elevation, pixels, save_height, save_roads, water_mask
from sources import DATA, MAP, W, S, E, N, ZOOM, HEIGHT, tiles
import shards

# Only input acquisition uses the geographic envelope. Every delivered layer
# uses the same rectangular metre grid, with north at row zero.
BOUNDS = (W, S, E, N)
FRAME = tuple(MAP["frame_m"][key] for key in ("west", "south", "east", "north"))
LEFT, BOTTOM, RIGHT, TOP = FRAME
LIMITS = box(*FRAME)
PROJ = Proj(**MAP["projection"])
SIZE = ((RIGHT-LEFT)//MAP["sample_m"]+1, (TOP-BOTTOM)//MAP["sample_m"]+1)
OUT = DATA / "region"


def chart_xy(lon, lat):
    x, y = PROJ(lon, lat)
    if LEFT <= x <= RIGHT and BOTTOM <= y <= TOP:
        return [round(x, 2), round(y, 2)]
    return None


def to_chart(ways):
    # Project the original polyline vertices before clipping. Retain the
    # intersection of a crossing segment even when both endpoints lie outside.
    for tier, flags, width, points in ways:
        path = np.column_stack(PROJ(*points.T))
        if (path.min(axis=0) >= (LEFT, BOTTOM)).all() and (path.max(axis=0) <= (RIGHT, TOP)).all():
            yield tier, flags, width, path.astype("<f4")
        else:
            line = LineString(path).intersection(LIMITS)
            for piece in getattr(line, "geoms", [line]):
                if piece.geom_type == "LineString" and piece.length:
                    yield tier, flags, width, np.asarray(piece.coords, dtype="<f4")


def sample_grid(source, order):
    grid = np.empty(SIZE[::-1], dtype=source.dtype)
    for y in range(0, SIZE[1], 96):
        rows = np.arange(y, min(y+96, SIZE[1]))
        x_m, y_m = np.meshgrid(np.linspace(LEFT, RIGHT, SIZE[0]), TOP-rows*MAP["sample_m"])
        lon, lat = PROJ(x_m, y_m, inverse=True)
        if lon.min()<W or lon.max()>E or lat.min()<S or lat.max()>N:
            raise ValueError("geographic source does not cover projected map")
        src = [(N-lat)*(source.shape[0]-1)/(N-S), (lon-W)*(source.shape[1]-1)/(E-W)]
        grid[y:y+len(rows)] = map_coordinates(source, src, order=order)
    return grid


def navigation():
    """A small inverse lookup keeps general-purpose renderers projection independent."""
    nx, ny = (RIGHT-LEFT)//5000+1, (TOP-BOTTOM)//5000+1
    xy = np.meshgrid(np.linspace(LEFT, RIGHT, nx), np.linspace(TOP, BOTTOM, ny))
    lon, lat = PROJ(*xy, inverse=True)
    np.stack([lon, lat], axis=-1).astype("<f4").tofile(OUT/"coordinates.bin")
    markers = {s["id"]: chart_xy(s["lon"], s["lat"])
               for s in json.loads((DATA/"sites.json").read_text("utf8"))}
    if not all(markers.values()):
        raise ValueError("site outside map")
    seas = [[name, *chart_xy(x, y)] for name, x, y in MAP["water_labels"]]
    # Sample all four inverse-projected edges, not just the enclosing degree box.
    def perimeter(grid):
        return np.concatenate([grid[0, :-1], grid[:-1, -1], grid[-1, :0:-1], grid[:0:-1, 0]])

    area, _ = PROJ.crs.get_geod().polygon_area_perimeter(perimeter(lon), perimeter(lat))
    envelope = dict(west=round(float(lon.min()), 6), south=round(float(lat.min()), 6),
                    east=round(float(lon.max()), 6), north=round(float(lat.max()), 6))
    return {"coords": [nx, ny], "markers": markers, "seas": seas, "area_km2": round(abs(area)/1e6, 2),
            "chart_bounds_deg": envelope}


def relief(h, water):
    # Shaded hypsometry, not a photograph. Keep water separate from negative land elevations.
    colours = np.array([[-50, 99, 135, 103], [160, 133, 159, 109], [500, 104, 135, 95],
                        [1000, 156, 148, 98], [1800, 174, 144, 106], [2900, 146, 134, 122],
                        [3900, 219, 220, 209], [4700, 248, 251, 249]])
    dy, dx = np.gradient(gaussian_filter(h, .7))
    light = 1 + .42*np.tanh((dx+dy)/116)
    green = np.array([28, 72, 96])
    # Bathymetry coverage changes at tile edges. Use distance to shore for a
    # continuous chart tint, independent of missing underwater measurements.
    shallows = 33*np.exp(-distance_transform_edt(water)/15)
    rgb = np.empty((*h.shape, 3), dtype=np.uint8)
    for i in range(3):
        land = np.interp(h, colours[:, 0], colours[:, i+1])*light
        sea = green[i]+shallows
        rgb[:, :, i] = np.clip(np.where(water, sea, land), 0, 255)
    Image.fromarray(rgb).save(OUT/"relief.webp", quality=91)


def surface_height(wet):
    h = sample_grid(elevation(BOUNDS, ((E-W)*225+1, (N-S)*225+1), HEIGHT), 1)
    # Find connected basins from the water mask. A bare longitude cut would
    # turn depressed inland ground into water and leave positive coastal spikes.
    components, _ = label(wet)
    for seed in MAP["sea_levels"]:
        x, y = PROJ(seed["lon"], seed["lat"])
        k = components[round((TOP-y)/MAP["sample_m"]), round((x-LEFT)/MAP["sample_m"])]
        if not k:
            raise ValueError("sea reference is not in a water polygon")
        h[components == k] = seed["metres"]
    # Isolated Terrarium voids and bathymetry left on the dry side of the
    # generalized shoreline. Use only neighbours above the lower sea level.
    floor = min(s["metres"] for s in MAP["sea_levels"])
    invalid = h < floor-12
    padded = np.pad(np.where(invalid, np.nan, h), 4, mode="edge")
    for y, x in zip(*np.nonzero(invalid)):
        h[y, x] = np.nanmedian(padded[y:y+9, x:x+9])
    if not np.isfinite(h).all():
        raise ValueError("missing relief after shoreline reconciliation")
    return h, int(invalid.sum())


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    nav = navigation()
    mask = Image.new("L", ((E-W)*300+1, (N-S)*300+1))
    pages, places, survey = [], {}, []
    km = np.zeros(6)
    counts = [0]*6
    for i, key in enumerate(tiles(ZOOM)):
        tile = Tile(key, BOUNDS)
        water_mask(tile, mask, BOUNDS)
        roads = list(to_chart(tile.roads()))
        local = np.zeros(6)
        for tier, flags, width, points in roads:
            local[tier] += distance_km(np.column_stack(PROJ(*points.T, inverse=True)))
            counts[tier] += len(points)-1
        km += local
        survey.append([key[1], key[2], len(roads), round(sum(local), 2)])
        if roads:
            all_points = np.concatenate([line[-1] for line in roads])
            pages.append(((*all_points.min(axis=0), *all_points.max(axis=0)), roads))
        for f in tile.layers.get("places", []):
            p = f["properties"]
            if p.get("kind") != "locality" or p.get("population", 0) < 35000:
                continue
            lon, lat = tile.geo([f["geometry"]["coordinates"]])[0]
            name = p.get("name:en", p.get("name", ""))
            at = chart_xy(lon, lat)
            if name and at:
                places[name, round(lon, 3), round(lat, 3)] = [int(p["population"]), name, *at]
        if i % 200 == 0:
            print("chart tiles", i, flush=True)
    save_roads(OUT/"roads.bin", pages, PROJ)
    shards.split(OUT, layers=["roads.bin"])
    (OUT/"roads.bin").unlink()
    shards.check(OUT)
    overview = Image.new("L", SIZE)
    draw = ImageDraw.Draw(overview)
    for level in (0, 5, 4, 3, 2, 1):
        for _, roads in pages:
            for tier, flags, width, points in roads:
                if tier == level and not flags & TUNNEL:
                    line = pixels(points, FRAME, SIZE).round().astype(int).ravel().tolist()
                    draw.line(line, (55, 255, 235, 130, 93, 65)[tier], 2 if tier in (1, 2) else 1)
    Image.merge("LA", (Image.new("L", SIZE, 255), overview)).save(OUT/"roads.png")
    wet = sample_grid(np.asarray(mask), 0)
    Image.fromarray(wet).save(OUT/"water.png")
    h, repaired = surface_height(wet)
    relief(h, wet > 0)
    save_height(OUT/"height.bin", h)
    write("places", sorted(places.values(), reverse=True))
    write("coverage", survey)
    stats = {"tiles": len(survey), "road_pages": len(pages), "segments": counts, "repaired": repaired,
             "km": [round(float(k), 1) for k in km], "places": len(places), "grid": SIZE}
    write("summary", stats | nav)
    print(stats)


def write(name, obj):
    (OUT/(name+".json")).write_text(json.dumps(obj, ensure_ascii=False)+"\n", encoding="utf8", newline="\n")


if __name__ == "__main__":
    main()
