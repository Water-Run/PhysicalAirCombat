# SPDX-License-Identifier: GPL-3.0-or-later
"""Find the place of the wind direction indicators beside every strip.

ICAO Annex 14, 5.1.1: each aerodrome has one, in sight of the aircraft in the
air and on the movement area and out of the disturbed air of nearby objects.
At least one has a white band of 15 m around it and, for use at night, light.
Here each end of a strip gets its own, as far as the ground allows.

No public source gives the surveyed positions of this region, so these are
places that meet the standard. The distances come from airfield_clearance. An
object disturbs the air for ten times its height and more. That distance is
the least that the WMO guide to instruments (WMO-No. 8, part I, 5.9.2) allows
for an anemometer.
What stands there is read from the archives of the game. Building and road
data are © OpenStreetMap contributors, ODbL.
"""
import argparse
import json
from math import cos, floor, pi, sin, tau

import numpy as np
import shapely as sp

import airfield_clearance as clearance
import shards
from civic_clearance import rectangles
from civic_geometry import CITY, ROOT, scales, surface
from civic_streets import local_obstacles, shore_intervals

OUTPUT = ROOT/"data/airfield-guide/wind-cones.json"
POLE = 5.3       # m above the ground, native/wind_cones.gd has the same
RING = 7.5       # m, outer radius of the band
OPEN = 10.       # distance over height at which a wake no longer counts
REACH = 420.     # m, farther objects are lower than the pole or open enough
NEAR = {1: 50., 2: 50., 3: 90., 4: 90.}


def place(field, along, across):
    a = field["heading"]*pi/180.
    east, north = scales(field["lat"])
    return (field["lat"]+(along*cos(a)-across*sin(a))/north,
            field["lon"]+(along*sin(a)+across*cos(a))/east)


def plan(field, points, lat, lon):
    """Metres east and south of a datum, as (across, along) of the strip."""
    points = np.asarray(points, float)
    along, across = clearance.local(field, points[..., 0], points[..., 1], lat, lon, *scales(field["lat"]))
    return np.stack([across, along], -1)


class Around:
    """What stands and lies beside one strip, in its own frame."""
    def __init__(self, field, fields, sites, archive, zones):
        self.field, self.lanes, self.solid, paved = field, [], [], []
        self.others = [f for f in fields if f is not field and abs(f["lat"]-field["lat"]) < .09 and abs(f["lon"]-field["lon"]) < .09]
        letter = clearance.served([f for f in fields if f["id"] == field["id"]])
        for site in sites:
            if abs(site["lat"]-field["lat"]) > .09 or abs(site["lon"]-field["lon"]) > .09:
                continue
            at, count = site["solids"]
            boxes = np.frombuffer(archive, "<f4", count*24, at).reshape(count, 8, 3)
            moving = np.zeros(count, bool)
            for first, n in [*site.get("moving", []), *site.get("parked", [])]:
                moving[first:first+n] = True
            for box in boxes[~moving]:
                self.solid.append((plan(field, box[:, [0, 2]], site["lat"], site["lon"]), box[:, 1].max()+site["base"]))
            paved += [sp.Polygon(plan(field, p, site["lat"], site["lon"])) for p in site["clear"]]
            for stand, *flat in site.get("lanes", []):
                line = sp.LineString(plan(field, np.reshape(flat, (-1, 2)), site["lat"], site["lon"]))
                self.lanes.append((line, (clearance.TAXILANE if stand else clearance.TAXIWAY)[letter]))
        east, north = scales(field["lat"])
        middle = place(field, field["length"]*.5, 0.)
        span = field["length"]*.5+REACH
        for row in json.loads((CITY/"districts.json").read_text("utf8")):
            if (abs(middle[1]-row["lon"])*east > row["width"]*.5+span or
                    abs(middle[0]-row["lat"])*north > row["height"]*.5+span):
                continue
            with (CITY/(row["key"]+".blocks")).open("rb") as file:
                head = file.read(40)
                lon, lat = np.frombuffer(head, "<f8", 2, 8)
                rows = np.frombuffer(file.read(), "<f4").reshape(-1, 10)
            keep = np.ones(len(rows), bool)
            keep[zones.get(row["key"], {}).get("skip", [])] = False
            along, across = clearance.local(field, rows[:, 0], rows[:, 1], lat, lon, east, north)
            keep &= (np.abs(across) < 140.+REACH) & (along > -REACH) & (along < field["length"]+REACH)
            rows = rows[keep]
            for outline, r in zip(rectangles(rows), rows):
                self.solid.append((plan(field, sp.get_coordinates(outline), lat, lon), float(r[2]+r[4])))
        road, _ = local_obstacles(*middle, field["length"]*.5+260.)
        frame = lambda p: plan(field, p, *middle)
        self.paved = sp.union_all([*paved, sp.transform(road, frame)])
        sp.prepare(self.paved)
        self.hulls = [sp.MultiPoint(p).convex_hull for p, _ in self.solid]
        self.tops = np.array([t for _, t in self.solid])
        self.tree = sp.STRtree(self.hulls)

    def openness(self, point, ground):
        """Least distance over height of what stands around, no more than OPEN."""
        found = self.tree.query(point.buffer(REACH))
        if not len(found):
            return OPEN
        height = self.tops[found]-ground
        distance = np.array([self.hulls[i].distance(point) for i in found])
        # What stays well below the mouth of the cone does not disturb it.
        tall = height > .5*POLE
        return float(min(OPEN, (distance[tall]/height[tall]).min())) if tall.any() else OPEN

    def level(self, along, across, ring):
        """Ground heights at the pole and around the band, or None where it cannot stand."""
        field = self.field
        radius = RING if ring else 1.
        point = sp.Point(across, along)
        if self.paved.distance(point) < radius+1.:
            return None
        if any(line.distance(point) < room+4. for line, room in self.lanes):
            return None
        if field["id"] == "YIXU" and across > -90.:
            return None   # its lane and hangars are drawn by native/airfield.gd
        lat, lon = place(field, along, across)
        for other in self.others:
            u, v = clearance.local(other, 0., 0., lat, lon, *scales(other["lat"]))
            half = max(clearance.graded(other), other["width"]*.5)+radius
            if abs(v) < half and -clearance.BEYOND-radius < u < other["length"]+clearance.BEYOND+radius:
                return None
        spots = [(along, across)]+[(along+radius*cos(k*tau/8.), across+radius*sin(k*tau/8.)) for k in range(8)]
        index, w, h, west, north, step = shore_intervals()
        heights = []
        for u, v in spots:
            a, b = place(field, u, v)
            cell = floor((north-a)*step)*(w+1)+floor((b-west)*step)
            if np.searchsorted(index, cell, side="right") % 2:
                return None
            heights.append(surface(a, b)-field["alt"])
        # A band that is not nearly flat cannot be read from the air.
        if max(heights)-min(heights) > (.9 if ring else 1.5) or abs(heights[0]) > 9.:
            return None
        return [round(v, 2) for v in heights]


def choose(around):
    field = around.field
    length, near = field["length"], NEAR[clearance.number(field)]
    def best(stations, ring):
        found = None
        for along in stations:
            for side in (-1., 1.):
                for step in range(6):
                    across = side*(near+10.*step)
                    heights = around.level(along, across, ring)
                    if heights is None:
                        continue
                    wide = around.openness(sp.Point(across, along), field["alt"]+heights[0])
                    past = min(along, length-along)
                    cost = (OPEN-wide)+.05*step+abs(past-300.)*.0006
                    if found is None or cost < found[0]-1.e-9:
                        found = (cost, along, across, wide, heights, ring)
        return found
    far = min(.42*length, 1050.)
    first = np.arange(150., far+1., 30.)
    ends = [best(first, True), best(length-first, True)]
    if not any(ends):
        every = np.arange(30., length-29., 15.)
        ends = [best(every, True) or best(every, False)]
    return [dict(at=[round(float(u), 1), round(float(v), 1)], ground=h[:1] if not ring else h, open=round(w, 1))
            for _, u, v, w, h, ring in filter(None, ends)]


def build():
    fields = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    blobs, index = shards.models(CITY)
    out, served, close = {}, {}, []
    for field in fields:
        key = field["id"]+"-"+field["end"]
        cones = choose(Around(field, fields, index["sites"], blobs["landmarks.lmk"], index["zones"]))
        out[key] = cones
        served[field["id"]] = served.get(field["id"], 0)+len(cones)
        close += [(key, c["at"], c["open"]) for c in cones if c["open"] < OPEN]
        print(key, *(f"{c['at'][0]:.0f},{c['at'][1]:.0f} open {c['open']} ring {len(c['ground']) > 1}" for c in cones), sep="  ", flush=True)
    missing = [k for k, n in served.items() if not n]
    if missing:
        raise ValueError("No place for a wind cone at "+", ".join(missing))
    print(len(served), "aerodromes,", sum(served.values()), "wind cones,", len(close), "nearer than ten heights to something")
    return "{\n"+",\n".join(f'  "{k}": '+json.dumps(v, separators=(",", ":")) for k, v in out.items())+"\n}\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    result = build()
    if args.check:
        if OUTPUT.read_text("utf8") != result:
            raise SystemExit("Stale wind cones")
    else:
        OUTPUT.write_text(result, "utf8", newline="\n")
