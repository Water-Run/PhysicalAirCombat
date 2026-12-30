# SPDX-License-Identifier: GPL-3.0-or-later
"""Public architectural studies for the strait.

Origins, bearings and plan lengths are derived from the dated, public
OSM extract listed in data/city/source.sha256. Heights and plan fitting
are distinguished in public_architecture.json and docs/scenery30.md.
"""
from pathlib import Path
import json
from random import Random

import shapely as sp

from civic_geometry import Site
import civic_towers
import civic_halls
import civic_temples
import civic_arcades
import civic_complexes


def public_gardens(s,feature):
    # An urban zoning estimate must not repopulate a mapped public square
    # or a scenic garden. Exclude synthetic rows only. Actual buildings,
    # circulation paths and independently modelled monuments survive.
    s.open_ground=[]
    for part in feature.get("grounds",[]):
        ground=sp.Polygon(part["outer"],part["inner"])
        if not ground.is_valid:raise ValueError("Invalid public garden")
        s.open_ground.append(ground)
        s.sources.append(part["source"])
        rng=Random(int(part["source"][1:]))
        x0,z0,x1,z1=ground.bounds
        held=[]
        for k in range(450):
            x=rng.uniform(x0,x1)
            z=rng.uniform(z0,z1)
            if not sp.contains_xy(ground,x,z) or s.earth(x,z)+s.base<2.:continue
            if s.key=="shenzhen_centre" and abs(x)<38.:continue
            if any((x-i)**2+(z-j)**2<71. for i,j in held):continue
            held.append((x,z))
            s.trees.append((x,z,rng.uniform(.93,1.69),k*3+17))
            if len(held)>=50:break


def authored(selected=None):
    catalogue=json.loads(Path(__file__).with_name("public_architecture.json").read_text("utf8"))
    factories={**civic_towers.BUILDERS,**civic_halls.BUILDERS,**civic_temples.BUILDERS,
               **civic_arcades.BUILDERS}
    result=[]
    for feature in catalogue["sites"]:
        if selected is not None and feature["key"] not in selected:continue
        height=feature["height"]
        near=3650. if height>145. else 2100. if height>50. else 1450.
        far=30800. if height>145. else 20200. if height>50. else 10200.
        s=Site(feature["key"],feature["title"],feature["lat"],feature["lon"],
               source=[feature["osm"]],near=near,far=far)
        if s.key.startswith("jiangxin_"):s.base=max(1.25,s.base)
        if feature["form"] not in factories:raise ValueError("Unknown public form")
        with s.at(angle=feature["yaw"]):
            factories[feature["form"]](s,feature)
        public_gardens(s,feature)
        s.community_mesh=feature["form"] in ("arcade","villa","church","cloister","pod","temple")
        result.append(s)
    if selected is None:result.extend(civic_complexes.buildings())
    if len(set(s.key for s in result))!=len(result):raise ValueError("Duplicate public site")
    return result
