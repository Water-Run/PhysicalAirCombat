# SPDX-License-Identifier: GPL-3.0-or-later
"""Local airborne map starts. Inspect initial snapshots only, without advancing time."""
import argparse
import math
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from host import Simulator,Rejected


def offsets(a,b,course):
    lat=math.radians((a[0]+b[0])*.5)
    scale=1.-.00669437999014*math.sin(lat)**2
    east=6378137./math.sqrt(scale)
    north=east*(1.-.00669437999014)/scale
    x=math.radians(b[1]-a[1])*east*math.cos(lat)
    z=math.radians(b[0]-a[0])*north
    h=math.radians(course)
    return x*math.sin(h)+z*math.cos(h),x*math.cos(h)-z*math.sin(h)


def check(library,data):
    site=dict(latitude=25.65,longitude=119.15,heading=37.,height=4850.,speed=175.,seaLevel=True)
    common=dict(aircraft="F-15C",opponent="F-5E",wingman="F-5A",opposingWingman="F-20",
                players=1,runway=0,airStart=site)
    roles={0:1,4:3,5:4,6:1,7:1,8:2,9:2,10:4,11:2}
    gaps={5:22500.,8:5750.,9:32000.,10:32000.,11:1725.}
    checked=0
    with Simulator(library,data)as sim:
        def reject(config,op="departure"):
            try:
                plan=sim.request(op,config=config,includeParticipants=True)
            except Rejected:return
            assert not plan.get("allowed",True),(op,config,plan.get("position"))
        def exercise(config,count):
            nonlocal checked
            start=config["airStart"]
            p=sim.request("departure",config=config,includeParticipants=True)
            assert p["allowed"],p
            assert abs(p["position"][0]-start["latitude"])<1.e-6
            assert abs(p["position"][1]-start["longitude"])<1.e-6
            assert abs(p["position"][2]-start["height"]-(0. if start.get("seaLevel") else p["ground"]))<.1
            poses=p.get("participantStarts",[p])
            assert len(poses)==count,(config["scenario"],len(poses),count)
            sim.start(**config)
            for j,item in enumerate(poses):
                snapshot=sim.request("observe",slot=j)
                own=snapshot["own"]
                assert snapshot["tick"]==0 and own["slot"]==j
                actual=own["position"]
                assert math.hypot(*offsets(item["position"],actual,0.))<.35,(item["position"],actual)
                assert abs(actual[2]-item["position"][2])<.35
                assert abs((own["angles"][2]-item["heading"]+180.)%360.-180.)<.2
                checked+=1
            return poses
        for mode,n in roles.items():
            cfg=dict(common,scenario=mode)
            poses=exercise(cfg,n)
            if mode in gaps:
                k=2 if mode in (5,10)else 1
                along,across=offsets(poses[0]["position"],poses[k]["position"],site["heading"])
                assert abs(along-gaps[mode])<2. and abs(across-475.)<2.,(mode,along,across)
                assert poses[k]["heading"]==217.
            if mode in (4,5,10):
                a,b=offsets(poses[0]["position"],poses[1]["position"],site["heading"])
                assert abs(a+150.)<1. and abs(b-147.)<1.
            print("preset",mode,n,"starts OK",flush=True)
        for mode in (4,5,8,9,10,11):
            rows=[dict(aircraft="F-15C",team=0,control=0),
                  dict(aircraft="F-5A",team=0,control=1,rightM=240.,trailM=200.,upM=72.)]
            if mode!=4:rows.append(dict(aircraft="F-5E",team=1,control=1))
            cfg=dict(common,scenario=mode,participants=rows,airStart=dict(site,heading=127.,seaLevel=False))
            poses=exercise(cfg,len(rows))
            a,b=offsets(poses[0]["position"],poses[1]["position"],127.)
            assert abs(a+200.)<1. and abs(b-240.)<1.
            assert abs(poses[1]["position"][2]-poses[0]["position"][2]-72.)<.1
        for mode in (1,2,3):reject(dict(common,scenario=mode))
        reject(dict(common,scenario=8,players=2))
        reject(dict(common,scenario=8,airStart=dict(height=2000.,longitude=119.)))
        # Local trials now inherit the position and heading. Even if a full
        # flight plan is supplied, height and speed come from the trial.
        trial=dict(common,scenario=0,sandbox=1,testHeight=6.25,testSpeed=81.)
        preview=sim.request("departure",config=trial)
        live=sim.start(**trial)
        assert preview["allowed"] and not preview["water"] and preview["speed"]==81.
        assert abs(preview["position"][2]-preview["ground"]-6.25)<.002
        assert abs(live["state"]["agl"]-6.25)<.1
        assert abs(live["own"]["angles"][2]-site["heading"])<.02
        for op in ("departure","start"):
            reject(dict(trial,testSea=True),op)
            reject(dict(trial,testTouchdown=True),op)
            reject(dict(trial,testFinalDistanceM=4200.),op)
            reject(dict(trial,airStart=dict(height=1300.)),op)
        sea=dict(trial,testSea=True,airStart=dict(latitude=24.1,longitude=120.,heading=92.))
        assert sim.request("departure",config=sea)["water"]
        assert abs(sim.start(**sea)["own"]["position"][0]-24.1)<1.e-5
        # An inward-facing member can still place its partner outside.
        edge=dict(site,latitude=25.20,longitude=124.86,heading=90.)
        assert sim.request("departure",config=dict(common,scenario=0,airStart=edge))["allowed"]
        for op in ("departure","start"):reject(dict(common,scenario=9,airStart=edge),op)
        for scenario in (4,8):
            p=sim.request("departure",config=dict(common,scenario=scenario,airStart=dict(height=4200.,speed=192.)))
            assert p["allowed"] and abs(p["along"]-4600.)<1.
    print(checked,"live initial poses, map guards and legacy profiles OK")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library",type=Path)
    parser.add_argument("--data",type=Path,default=ROOT/"data")
    options=parser.parse_args()
    check(options.library,options.data)
