# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare the planning result and the real first frame for every runway."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator, Rejected


def starts():
    # All variants live alongside the menu labels. Use the same numbers for
    # this cross-product so a new site is not missed by the regional run.
    profile = (ROOT/"native/start_profile.gd").read_text("utf8")
    raw = profile.split("const STARTS:=",1)[1].split("static func",1)[0].strip()
    raw = re.sub(r"(?m)^[ \t]*#.*$", "", raw)
    raw = re.sub(r"(\d)\.(?=\s*[,}])",r"\1.0",raw)
    return json.loads(raw)


def sweep(lib):
    fields = json.loads((ROOT/"data/airfields.json").read_text("utf8"))
    table = starts()
    counts = Counter()
    greatest = 0.
    with Simulator(lib) as sim:
        def check(cfg,kind,along=None):
            nonlocal greatest
            p = sim.request("departure",config=cfg)
            if not p["allowed"]:
                assert kind=="grid" and p["hazardDistance"]>=0. and p["minimumMSL"]>p["requestedMSL"]
                try:sim.start(**cfg)
                except Rejected:pass
                else:raise AssertionError("Unsafe point was launched")
                counts["blocked"]+=1
                site=dict(cfg["airStart"],height=math.ceil(p["minimumMSL"]-p["ground"]))
                cfg=dict(cfg,airStart=site)
                p=sim.request("departure",config=cfg)
                assert p["allowed"],(site,p)
            f = sim.start(**cfg)
            pos, q = f["own"]["position"],p["position"]
            horizontal = math.hypot((pos[0]-q[0])*110790,(pos[1]-q[1])*100120)
            greatest = max(greatest,horizontal)
            assert horizontal < 3., (cfg,p,pos)
            assert abs((f["state"]["heading"]-p["heading"]+180)%360-180)<1.,(cfg,p,f["state"]["heading"])
            if along is not None:
                assert abs(p["along"]-along)<.8,(cfg,p,along)
            if cfg["scenario"] in (1,2):
                assert f["own"]["gear"] > .98 and abs(pos[2]-q[2])<10., (cfg,p,pos)
            else:
                assert abs(pos[2]-q[2])<3.,(cfg,p,pos)
                if cfg["scenario"]==3:
                    assert f["own"]["gear"]>.98 and f["state"]["climb"]<0.,(cfg,p)
                    assert p["along"]<0. and f["state"]["agl"]>35.,(cfg,p)
                else:
                    assert p["position"][2]-p["ground"]>=319.99,(cfg,p)
                    if "latitude" in cfg.get("airStart",{}):
                        a=cfg["airStart"]
                        assert abs(a["latitude"]-q[0])+abs(a["longitude"]-q[1])<1.e-6
                        assert q[2]-p["ground"]>=a["height"]-.002
                        if q[2]-p["ground"]>a["height"]+.5:counts["raised"]+=1
            counts[kind]+=1

        for i,field in enumerate(fields):
            common=dict(runway=i,physicsHz=480,aircraft="F-15C",weather=0,seed=7319)
            for scen in (1,2):check(dict(common,scenario=scen),"ground",150.)
            for distance in (3400,6800,12000):
                cfg=dict(common,scenario=3)
                if distance!=6800:cfg["finalDistanceM"]=distance
                check(cfg,"final",-distance)
            for scene,keys in ((0,("low","medium","high")),(4,("close","wide","stepped")),
                               (8,("pair_low","pair_high","pair_wide"))):
                check(dict(common,scenario=scene),"default",4600.)
                for key in keys:check(dict(common,scenario=scene,airStart=table[key]),"variants",4600.)
            for k in (5,6,7,9,10,11):
                check(dict(common,scenario=k),"other",4600.)
        for site in table.values():
            if "latitude" in site:
                check(dict(common,scenario=0,airStart=site),"named")
        # Quzhou used to be lost to a fixed five-kilometre latitude inset.
        # Reverse only the heading to distinguish a short exit from a safe start.
        limits=json.loads((ROOT/"data/strait.json").read_text("utf8"))
        limits=limits.get("chart_bounds_deg",limits["bounds_deg"])
        west,south,east,north=(limits[k] for k in ("west","south","east","north"))
        for lat,lon,course in [(28.973887,118.86,180.),(south+.02,119.,0.),
                               (24.,west+.02,90.),(25.,east-.02,270.)]:
            border=dict(latitude=lat,longitude=lon,heading=course,height=3500.,speed=235.)
            check(dict(common,scenario=0,airStart=border),"inward")
            bad=dict(common,scenario=0,airStart=dict(border,heading=(course+180.)%360))
            for op in ("departure","start"):
                try:sim.request(op,config=bad)
                except Rejected as e:
                    assert "Initial flight path leaves map" in str(e),str(e)
                    counts["outward"]+=1
                    continue
                raise AssertionError((op,bad))
        for y in range(int(north-south)):
            for x in range(int(east)-int(west)):
                site=dict(latitude=south+.5+y,longitude=max(west+.1,int(west)+.5+x),heading=(91*x+y*17)%360,height=480.,speed=215.)
                check(dict(common,scenario=0,airStart=site),"grid")
        site=dict(latitude=23.412,longitude=120.943,heading=27.,height=600.,speed=170.)
        p=sim.request("departure",config=dict(common,scenario=0,airStart=site))
        assert not p["allowed"] and abs(p["position"][2]-p["ground"]-600.)<.01,p
        reverse=sim.request("departure",config=dict(common,scenario=0,airStart=dict(site,heading=230.)))
        assert reverse["allowed"] and abs(reverse["position"][2]-p["position"][2])<.01
        original=sim.request("departure",config=dict(common,scenario=0,airStart=dict(site,fixedAltitude=False)))
        assert original["allowed"] and original["position"][2]>3800.
        city=dict(latitude=26.1327,longitude=119.16438,height=650.,speed=153.,heading=80.)
        valley=sim.request("departure",config=dict(common,scenario=0,airStart=city))
        assert valley["allowed"] and abs(valley["position"][2]-valley["ground"]-650.)<.01
        for altitude in [10973.,10668.,8000.]:
            high=dict(site,height=altitude,seaLevel=True)
            cruise=dict(common,scenario=0,airStart=high)
            requested=sim.request("departure",config=cruise)
            entry=sim.start(**cruise)
            assert abs(requested["position"][2]-altitude)<.01
            assert abs(entry["own"]["position"][2]-altitude)<1.
            counts["msl"]+=1
        mountain=sim.request("departure",config=dict(common,scenario=0,airStart=dict(site,seaLevel=True)))
        assert not mountain["allowed"] and mountain["hazardDistance"]==0. and mountain["position"][2]==600.,mountain
        for bad in (dict(site,latitude=19.),dict(site,longitude=124.9499,heading=90.,speed=405.)):
            try:sim.request("departure",config=dict(common,scenario=0,airStart=bad))
            except Rejected:continue
            raise AssertionError(bad)
        print(f"{len(fields)} runway entries, {sum(counts.values())-counts['raised']-counts['blocked']-counts['outward']} starts, "
              f"greatest preview to first-frame delta {greatest:.3f} m. {dict(counts)}")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lib",type=Path)
    sweep(parser.parse_args().lib)
