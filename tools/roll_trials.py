# SPDX-License-Identifier: GPL-3.0-or-later
"""Repeatable constant-stick roll and return-to-neutral checks on the real host."""
from pathlib import Path
import os, argparse, json, math
from host import Simulator

def roll_case(sim,model,speed,hz,loadout,assist):
    cfg=dict(aircraft=model,weather=0,sandbox=1,testHeight=2400,testSpeed=speed,
             testPitch=1.5,assist=assist>0,assistLevel=assist,physicsHz=hz,
             fuel=.5,loadout=loadout,initialHealth=1,seed=20)
    f=sim.start(**cfg)
    old=f["state"]
    trials=[]
    moments=[]
    events=[]
    for i in range(4*30):
        stick=-1. if 15<=i<90 else 0.
        f=sim.frame(hz//30,axes={"roll":stick,"pitch":0.,"yaw":0.,"throttle":.5,"source":0})
        s=f["state"]
        delta=lambda k:math.remainder(s[k]-old[k],360.)*30.
        # Euler rate converted to body p for historical hosts without rates.
        p=s.get("pDegS",delta("roll")-delta("heading")*math.sin(math.radians(.5*(s["pitch"]+old["pitch"]))))
        events.extend([int(e["tick"]),e["key"],int(e["part"])] for e in f.get("events",[])
                      if e["key"] in ("separation","mount_lost","engine_off","structural_loss"))
        if f["own"]["end"]!=0:break
        old=s
        trials.append([round((i+1)/30,4),round(p,2),s["nz"],s["alpha"],s["beta"],s["integrity"],s["qbar"]])
        if s.get("sectionLoads"):moments.append(s["sectionLoads"])
    if not trials:raise ValueError("No physical frames")
    peak=max(abs(r[1]) for r in trials)
    return dict(model=model,speed=speed,hz=hz,loadout=loadout,assist=assist,
                peak=round(peak,2),after=trials[-1][1],integrity=trials[-1][5],events=events,trace=trials,loads=moments)

def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("library",type=Path)
    cli.add_argument("--out",type=Path,required=True)
    cli.add_argument("--full",action="store_true")
    args=cli.parse_args()
    os.environ["JSBSIM_DEBUG"]="0"
    args.out.parent.mkdir(exist_ok=True,parents=True)
    with Simulator(args.library.resolve()) as sim,args.out.open("w",encoding="utf8") as out:
        for model in ["J-7G","F-20","MiG-29A"]:
            for speed in [160.,240.,310.]:
                variants=[(120,0,0),(120,3,0),(120,0,1)]
                if args.full:variants.extend([(30,0,0),(60,0,0),(240,0,0),(360,0,0),(120,0,2)])
                for hz,preset,assist in variants:
                    r=roll_case(sim,model,speed,hz,preset,assist)
                    print(json.dumps(r),file=out,flush=True)
                    print(model,speed,hz,preset,assist,r["peak"],r["after"],r["integrity"],r["events"][:2],flush=True)

if __name__=="__main__":main()
