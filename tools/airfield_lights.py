# SPDX-License-Identifier: GPL-3.0-or-later
"""Rebuild the two ground-mounted approach light profiles per scene strip.

The footprint and terrain are shared with the game. The spacing and optical
layout are scenery estimates. Do not continue over water or through a street
where no surveyed pier is known. Map inputs © OpenStreetMap contributors.
"""
import argparse
import json
from math import cos, sin, radians
from pathlib import Path

import numpy as np
import shapely as sp

from civic_geometry import ROOT, scales, surface
from civic_streets import local_obstacles, shore_intervals

PLANS = Path(__file__).with_name("airfield_plans.json")
OUTPUT = ROOT / "data/airfield-guide/approach.json"


def profile(field, plan, opposite):
    end = field["opposite" if opposite else "end"]
    length, altitude = field["length"], field["alt"]
    angle = radians(field["heading"])
    c, s = cos(angle), sin(angle)
    sign = 1. if opposite else -1.
    lat, lon = field["lat"], field["lon"]
    east, north = scales(lat)
    if opposite:
        # Use the same mid-latitude offset as the simulation.
        east, north = scales(lat+length*c*.5/north)
        lat, lon = lat+length*c/north, lon+length*s/east
        east, north = scales(lat)
    limit = 420 if length >= 1800 else 210 if length >= 1350 else 0
    if field["id"] in {"ZSYH", "RCKW"}:
        limit = 0
    known = plan.get("approach", {}).get(end)
    if known:
        limit = known[0]-known[1]
    station = {"end": end, "limit": limit, "rows": []}
    if not limit:
        return station

    index, width, _, west, top, rate = shore_intervals()
    road, _ = local_obstacles(lat,lon,limit+35.)
    blocked = plan.get("roadSetbacks",{}).get(end,[])
    gaps = []
    for distance in range(30,limit+1,30):
        count = 8 if distance in (300,600) else 1
        half = 2.17*count
        x, y = sign*distance*s, sign*distance*c
        beam = sp.LineString([(x+d*c,-y+d*s) for d in (-half,half)])
        along = np.array([-half,0.,half])
        longitude = lon+(x+along*c)/east
        latitude = lat+(y-along*s)/north
        cells = np.floor((top-latitude)*rate)*(width+1)+np.floor((longitude-west)*rate)
        wet = np.searchsorted(index,cells,side="right") % 2
        terrain = np.asarray([surface(a,b) for a,b in zip(latitude,longitude)])
        heights = terrain-altitude
        # Every crossbar rests on three posts. Stop when the vertical
        # envelope no longer fits the terrain, including coastal bluffs.
        if wet.any() or terrain.min() <= 0.:
            station["stop"] = ["shore"]
            break
        if heights.max() > .016*distance+1.7:
            station["stop"] = ["slope"]
            break
        if heights.min() < -min(18.,.028*distance+3.):
            station["stop"] = ["drop"]
            break
        if distance in blocked or road.distance(beam)<3.5:
            gaps.append(distance)
            continue
        seat = round(max(.68,float(heights.max())+.64),2)
        station["rows"].append([distance,count,seat,*np.round(heights,2).tolist()])
    if gaps:
        station["gaps"] = gaps
    roads = plan.get("roads",{}).get(end)
    if roads:
        station["roads"] = roads
    if known:
        station["documented"],station["setback"] = known
    return station


def grounds(field,plan):
    """Ground cover for graded areas, in the runway's local metre basis."""
    length=field["length"]
    edge=78 if length<1800 else 205
    parts=[[-105,length+105,-edge,edge]]
    if plan.get("platforms"):
        parts.extend(row[:4] for row in plan["platforms"])
    elif plan.get("halls"):
        footprint=np.concatenate([np.asarray(a["footprint"]).reshape(-1,2) for a in plan["halls"]])
        low,high=footprint.min(axis=0),footprint.max(axis=0)
        if abs(float(footprint[:,1].mean()))<1300.:
            parts.append([round(low[0])-35,round(high[0])+35,
                          min(0,round(low[1])-32),max(0,round(high[1])+32)])
    return parts


def build():
    plans = json.loads(PLANS.read_text("utf8"))["strips"]
    fields = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    records = {}
    for field in fields:
        key = field["id"]+"-"+field["end"]
        if key in records:
            raise ValueError("Duplicate airfield strip "+key)
        records[key] = [profile(field,plans[key],far) for far in [False,True]]
        records[key][0]["grounds"] = grounds(field,plans[key])
    if records.keys()!=plans.keys():
        raise ValueError("Stale runway plan")
    bars = sum(len(p["rows"]) for pair in records.values() for p in pair)
    print(len(fields),"runways,",bars,"ground-supported crossbars")
    return "{\n"+",\n".join(
        '  "'+k+'": '+json.dumps(v,separators=(',',':')) for k,v in records.items())+"\n}\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true")
    args = parser.parse_args()
    result = build()
    if args.check:
        if OUTPUT.read_text("utf8")!=result:
            raise ValueError("Stale approach profiles")
    else:
        OUTPUT.write_text(result,"utf8",newline="\n")
