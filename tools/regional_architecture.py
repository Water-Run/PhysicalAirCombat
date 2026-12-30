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
    s.open_ground=getattr(s,"open_ground",[])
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
            if s.key=="shenzhen_centre" and abs(x)<(116. if z<390. else 38.):continue
            if any((x-i)**2+(z-j)**2<71. for i,j in held):continue
            held.append((x,z))
            s.trees.append((x,z,rng.uniform(.93,1.69),k*3+17))
            if len(held)>=50:break


def forest(feature):
    """Retain real buildings, water and streets within a mapped public park.

    Each group is placed reproducibly in local metres. The ordinary civic
    clearance pass trims the canopy at real roads and structures. Neither
    canopy positions nor species are measurements of individual trees.
    """
    from civic_streets import clear_water
    s=Site(feature["key"],feature["title"],feature["lat"],feature["lon"],
           source=[feature["osm"]],near=2350.,far=8700.)
    s.community_mesh=True
    plot=sp.Polygon(feature["outer"])
    if not plot.is_valid:raise ValueError("Invalid park outline")
    s.open_ground=[plot]
    shape=plot.buffer(-12.)
    sp.prepare(shape)
    rng=Random(int(feature["osm"][1:]))
    xmin,zmin,xmax,zmax=shape.bounds
    used=set()
    for group in range(310):
        u=rng.uniform(xmin,xmax)
        v=rng.uniform(zmin,zmax)
        for j in range(9):
            x,z=rng.gauss(u,23.),rng.gauss(v,18.)
            cell=(round(x/11.),round(z/11.))
            if cell in used or not sp.contains_xy(shape,x,z):continue
            if s.earth(x,z)+s.base<2.:continue
            used.add(cell)
            s.trees.append((x,z,rng.uniform(1.46,2.47),group*23+j))
    clear_water(s,8.4)
    return s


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
        s.community_mesh=feature["form"] in ("arcade","villa","church","cloister","pod","temple","centre")
        result.append(s)
    for feature in catalogue.get("parks",[]):
        if selected is not None and feature["key"] not in selected:continue
        result.append(forest(feature))
    if selected is None:result.extend(civic_complexes.buildings())
    if len(set(s.key for s in result))!=len(result):raise ValueError("Duplicate public site")
    return result
