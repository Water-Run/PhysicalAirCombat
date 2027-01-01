# SPDX-License-Identifier: GPL-3.0-or-later
"""Distances from both simulated runway ends to the first map boundary.

Extend the game's own local runway axes without considering obstacles,
navigation or aircraft capabilities. Every distance is a map design metric.
"""
import argparse
import csv
import json
import math
from pathlib import Path

from civic_geometry import ROOT, scales


def point(field,along):
    theta=math.radians(field["heading"])
    north=math.cos(theta)*along
    east=math.sin(theta)*along
    m=field["lat"]+.5*north/scales(field["lat"])[1]
    sx,sy=scales(m)
    return field["lon"]+east/sx,field["lat"]+north/sy


def first_exit(field,forward,bounds):
    def outside(distance):
        x,y=point(field,field["length"]+distance if forward else -distance)
        if y<bounds["south"]:return "south"
        if y>=bounds["north"]:return "north"
        if x>=bounds["east"]:return "east"
        western=bounds["west"]
        if y<bounds.get("southwest_north",-90.):western=bounds.get("southwest_west",western)
        if x<western:return "west"
        return None
    if outside(0.):return 0.,outside(0.)
    low=0.
    high=500.
    while high<=2_000_000. and not outside(high):
        low,high=high,high+500.
    for _ in range(28):
        d=(low+high)*.5
        if outside(d):high=d
        else:low=d
    return high*.001,outside(high)


def table(fields,rectangle):
    result=[]
    for f in fields:
        for forward in (True,False):
            d,edge=first_exit(f,forward,rectangle)
            result.append((f["name"],f["id"],f["end"] if forward else f["opposite"],round(d,3),edge))
    return sorted(result,key=lambda q:q[3])


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fields",type=Path,default=ROOT/"data/airfields.json")
    parser.add_argument("--bounds",type=float,nargs=4,metavar=("WEST","SOUTH","EAST","NORTH"))
    parser.add_argument("--southwest",type=float,nargs=2,metavar=("WEST","NORTH"))
    parser.add_argument("--out",type=Path)
    p=parser.parse_args()
    area=json.loads((ROOT/"data/strait.json").read_text("utf8"))
    bounds=area.get("chart_bounds_deg",area["bounds_deg"])
    if p.bounds:bounds=dict(zip(("west","south","east","north"),p.bounds))
    if p.southwest:bounds.update(southwest_west=p.southwest[0],southwest_north=p.southwest[1])
    rows=table(json.loads(p.fields.read_text("utf8")),bounds)
    if p.out:
        ground={tuple(r[:3]):r[3:] for r in table(json.loads(p.fields.read_text("utf8")),area["bounds_deg"])}
        with p.out.open("w",encoding="utf8",newline="") as f:
            writer=csv.writer(f,lineterminator="\n")
            writer.writerow(["airport","id","direction","chart_km","chart_edge","terrain_km","terrain_edge"])
            writer.writerows([*r,*ground[tuple(r[:3])]] for r in rows)
    print(len(rows),"directions",sum(r[3]<40 for r in rows),"shorter than 40 km")
    for row in rows[:12]:print(*row)
