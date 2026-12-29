# SPDX-License-Identifier: GPL-3.0-or-later
"""Deterministic in-game flight measurements for comparing simulator changes.

No real performance limits are inferred. All subjects use the same
unaccelerated test rack and the same wall of air. The sampled force, not
the authored lookup table, is used in the pressure and incidence checks.
"""
import argparse,json,math
from pathlib import Path
from concurrent.futures import ProcessPoolExecutor
from host import Simulator

ROOT=Path(__file__).resolve().parents[1]
REFERENCE=ROOT/"data/fleet.json"
SUBJECTS=["F-20","MiG-29A","F-5A","J-7G","B737-800","F-15C","J-12","J-10A",
          "Tu-154","J-8I","F-CK-1A","Trident-1E","A340-313","H-6N","B-52H","Lightning-F6","Mirage-2000-5","An-22","Su-15TM"]


def inspect(args):
    dll,key=args
    profile=json.loads(REFERENCE.read_text("utf8"))[key]
    with Simulator(dll) as sim:
        def sample(*,v=163.,pitch=3.,height=2000.,fuel=.68,gear=False,flaps=0.,hz=480,travel=.125,stick=0.):
            cfg=dict(aircraft=key,runway=0,scenario=0,sandbox=1,physicsHz=hz,seed=7319,
                weather=0,wind_east=0.,wind_north=0.,temperature=15.,pressure_msl=1013.25,
                loadout=3,assist=False,assistLevel=0,fuel=fuel,testHeight=height,
                testSpeed=v,testPitch=pitch,testGear=gear,testFlaps=flaps)
            start=sim.start(**cfg)["state"]
            f=sim.frame(steps=round(travel*hz),axes={"pitch":stick} if stick else None)
            s,p=f["state"],f["own"]
            dynamic=.5*s["staticPa"]/(287.05287*(s["airC"]+273.15))*s["tas"]**2
            lift,drag=p["aero"][:2]
            item=dict(tas=s["tas"],alpha=s["alpha"],nz=s["nz"],roc=s["climb"],
                      mass=s["mass"],fuel=s["fuel"],used=start["fuel"]-s["fuel"],q=s["qbar"],
                      q_pred=dynamic,lift=lift,drag=drag,cl=lift/(s["qbar"]*profile["area_m2"]),
                      cd=drag/(s["qbar"]*profile["area_m2"]),loads=s["sectionLoads"],
                      flow=sum(e["flow"] for e in s["engines"]),
                      attached=p["end"]==0,engines=len(s["engines"]),gear=p["gear"],flap=s["flaps"],pitchRate=s["qDegS"],rollRate=s["pDegS"])
            return item
        runs={
            "initial":sample(),"matched":sample(hz=240),"slow":sample(v=134.),
            "dense":sample(height=320.),"thin":sample(height=6000.),
            "small":sample(pitch=-1.),"positive":sample(pitch=7.),
            "light":sample(fuel=.25),"full":sample(fuel=.95),
            "extended":sample(gear=True),"flaps":sample(flaps=.5),
            "coast":sample(travel=.75),"stickUp":sample(stick=.57,travel=.25),
            "stickDown":sample(stick=-.57,travel=.25)}
    b=runs["initial"];m=runs["matched"];l=runs["light"];h=runs["full"]
    a=runs["small"];p=runs["positive"];r=runs["coast"]
    pressure_error=max(abs(v["q"]-v["q_pred"])/max(v["q"],1.) for v in runs.values())
    bending=b["loads"]
    diff=abs(bending[0]-bending[1])/max(1.,sum(abs(z)for z in bending))
    checks=dict(
        boundary=all(v["attached"] and v["engines"]==profile["engine_count"] for v in runs.values()),
        pressure=pressure_error<.02 and runs["dense"]["q"]>runs["thin"]["q"]>0.,
        incidence=p["alpha"]>a["alpha"] and p["cl"]>a["cl"],
        speed=b["q"]>runs["slow"]["q"] and b["lift"]>runs["slow"]["lift"],
        drag=all(v["cd"]>0. for v in runs.values()) and runs["extended"]["cd"]>b["cd"],
        # The tailless Mirage has pitch/roll elevons instead of a
        # separate flapped high-lift surface. An inert flap command must
        # leave lift alone; opposite stick inputs must reverse pitch rate.
        control=(runs["stickUp"]["pitchRate"]>runs["stickDown"]["pitchRate"] and
                 ((abs(runs["flaps"]["cl"]-b["cl"])<1.e-6 and
                   runs["stickUp"]["pitchRate"]*runs["stickDown"]["pitchRate"]<0.)
                  if key=="Mirage-2000-5" else runs["flaps"]["flap"]>.0 and runs["flaps"]["cl"]>b["cl"])),
        load=diff<.04 and min(bending)>0.,
        mass=abs((h["mass"]-l["mass"])-.70*profile["fuel_capacity_kg"])<max(.8,.003*profile["fuel_capacity_kg"]),
        power=r["used"]>0. and r["flow"]>0. and r["used"]<profile["fuel_capacity_kg"]*.0015,
        frequency=abs(b["nz"]-m["nz"])<.065 and abs(b["tas"]-m["tas"])<.20 and abs(b["alpha"]-m["alpha"])<.145)
    def rounded(x):
        if isinstance(x,list):return [rounded(v)for v in x]
        if isinstance(x,dict):return {k:rounded(v) for k,v in x.items()}
        return round(x,6) if isinstance(x,float) else x
    meta={"peakPressureError":pressure_error,"relativeBendingDifference":diff,
          "clPerDegree":(p["cl"]-a["cl"])/(p["alpha"]-a["alpha"]),
          "gearDragIncrement":runs["extended"]["cd"]-b["cd"],
          "flapLiftIncrement":runs["flaps"]["cl"]-b["cl"]}
    return key,rounded(dict(measures=meta,checks=checks,runs=runs))


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("library",type=Path)
    p.add_argument("--output",required=True,type=Path)
    p.add_argument("--jobs",type=int,default=3)
    p.add_argument("models",nargs="*")
    args=p.parse_args()
    models=args.models or SUBJECTS
    with ProcessPoolExecutor(max_workers=max(1,min(args.jobs,6))) as jobs:
        entries={}
        for k,s in jobs.map(inspect,[(args.library.resolve(),model) for model in models]):
            print(k, [n for n,b in s["checks"].items() if not b],s["measures"],flush=True)
            entries[k]=s
    args.output.write_text(json.dumps(entries,indent=1,allow_nan=False)+"\n",encoding="utf8",newline="\n")


if __name__=="__main__":
    main()
