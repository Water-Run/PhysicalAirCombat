# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare isolated, unpowered game trials and their first contact receipts.

Run after building aircombat_host. No input specifies which part must yield.
"""
from __future__ import annotations

import argparse
import math
import subprocess
from collections import Counter
import json
from pathlib import Path

from host import Simulator


CONTACTS = {"direct", "proximity", "inert_contact", "inert_exit", "ricochet"}


def cases():
    # Original slow embedding and offset controls from the interface suite.
    yield dict(aircraft="F-20", sandbox=5, testSpeed=160, testHeight=1150, testRelative=60)
    for model in ("J-7G", "B737-800", "Trident-1E"):
        yield dict(aircraft=model, sandbox=3, testWeapon=3, testHeight=1250, testSpeed=179,
                   testOffset=-.5, testVertical=.3, testRelative=265, testDirection=0)
    for model in ("F-20", "Trident-1E", "B737-800"):
        for gun in (0, 3):
            for height in (0., 45.):
                yield dict(aircraft=model, sandbox=2, testGun=gun, testHeight=1150, testSpeed=160,
                           testVertical=height, testRelative=325, testRange=60, testAzimuth=-90)


def shell_cases():
    # Reuse the material fixtures. No choice of openings or failed parts.
    for model in ("F-20", "F-15C", "B737-800"):
        for kind in (1, 2, 3):
            for height in (0., 45.):
                yield dict(aircraft=model, sandbox=2, testGun=16, testGunAir=True,
                           testRoundKind=kind, testSpeed=160., testHeight=1150.,
                           testRelative=715., testRange=60., testVertical=height, testAzimuth=-90.)


def encounters():
    # Same fixtures as impact_checks::local_response. Retain the original
    # gates in CTest. This route records all four runs even on a regression.
    for model in ("F-20", "F-15C"):
        for shot in range(4):
            case = dict(aircraft=model, sandbox=4, testWeapon=7, testHeight=1250., testSpeed=179.,
                        testPitch=1., testOffset=.2, testVertical=.45, testRelative=245.,
                        testDirection=2, testRange=78.)
            if shot:
                case.update(testRange=117., testAzimuth=-38., testElevation=14.,
                            testOffset=26. if shot == 3 else 1.6, testVertical=.85,
                            testContact=shot == 2)
            yield case


def run(sim, rate, case, rounds):
    config = dict(case, loadout=3, scenario=0, assist=False, weather=0, physicsHz=rate)
    if case["sandbox"] == 2:
        config.update(testRoundCount=rounds, testRoundDensity=2.)
    initial = sim.start(**config)
    duration = round(rate*(1. if case["sandbox"] == 4 else .55))
    events = []
    samples = []
    frame = initial
    while duration > 0:
        step = min(duration, 12)
        frame = sim.frame(step)
        events.extend(frame["events"])
        if case["sandbox"] == 4 and frame["own"]["damage"]:
            samples.append(dict(tick=frame["tick"], mass=frame["state"]["mass"],
                                 fuel=frame["state"]["fuel"], parts=frame["own"]["damage"]))
        duration -= step
    hits = [e for e in events if e["key"] in CONTACTS]
    layers = Counter()
    paths = Counter()
    for e in hits:
        assert abs(e["workJ"] - e["contactWorkJ"] - e["burstWorkJ"]) < .04, e
        if "kineticJ" in e:
            assert abs(e["kineticJ"] - e["exitJ"] - e["contactWorkJ"]
                       - e.get("shellJ", 0.) - e.get("carryJ", 0.)) < .04, e
        if "reserveJ" in e:
            assert not e["exitJ"] and "backJ" not in e
            assert 0. <= e["rimJ"] <= e["thermalJ"]
            assert abs(e["reserveJ"] - e["scatterJ"] - e["thermalJ"]) < .04, e
            assert abs(e["scatterJ"] + e["carryJ"] - e["recoilJ"] - e["airJ"]
                       - e["burstWorkJ"] - e["escapedJ"]) < .05, e
        else:
            assert e["burstWorkJ"] <= e.get("sourceJ", 0.) + .51, e
        received = e.get("received", [])
        assert abs(sum(r["workJ"] for r in received)-e["workJ"]) <= .01*(len(received)+1)
        for row in received:
            layers[row["part"]] += row["workJ"]
            paths[row["part"]] += row.get("pathM", 0.)
    return dict(config=config, hits=len(hits), events=dict(Counter(e["key"] for e in events)),
                contactJ=sum(e["contactWorkJ"] for e in hits), burstJ=sum(e["burstWorkJ"] for e in hits),
                kineticJ=sum(e.get("kineticJ", 0.) for e in hits), exitJ=sum(e.get("exitJ", 0.) for e in hits),
                shellJ=sum(e.get("shellJ", 0.) for e in hits), rimJ=sum(e.get("rimJ", 0.) for e in hits),
                ruptures=sum("reserveJ" in e for e in hits),
                paths=dict(paths), received=dict(layers), integrity=frame["state"]["integrity"],
                massDelta=round(frame["state"]["mass"]-initial["state"]["mass"], 3),
                fuelDelta=round(frame["state"]["fuel"]-initial["state"]["fuel"], 3),
                links=frame["state"]["broken"], fire=max((p["fire"] for p in frame["own"]["damage"]), default=0.),
                cut=sum(p["openingM2"] for hit in hits for p in hit.get("received", [])),
                samples=samples, first=hits[0] if hits else {})


def section_gaps(executable):
    """Compare each rendered barrel table with the actual posed sweep.
    One midspan section per interval and 48 uniformly spaced azimuths.
    Nominal profile only: no glass, inlet, seam or deflected door.
    """
    data=Path(__file__).resolve().parents[1]/"data/shells"
    batch=[]
    expected=[]
    for file in sorted(data.glob("*.json")):
        shell=json.loads(file.read_text(encoding="utf8"))
        if "barrel" not in shell:continue
        rows=shell["barrel"]
        first,last=shell["seams"]
        for a,b in zip(rows,rows[1:]):
            def sample(i,fallback=0.):
                return .5*((a[i] if i<len(a) else fallback)+(b[i] if i<len(b) else fallback))
            z,half,base,top,x,p=sample(0),sample(1),sample(2),sample(3),sample(4),sample(5,1.)
            y=.5*(base+top)
            member=1 if z<first else 2 if z>last else 0
            for k in range(48):
                t=math.tau*k/48
                def signed(v):
                    return 0. if abs(v)<1.e-12 else math.copysign(abs(v)**p,v)
                px,py=x+half*signed(math.sin(t)),y+.5*(top-base)*signed(math.cos(t))
                batch.append(f"{file.stem} {member} {x} {y} {z} {px} {py}")
                expected.append((file.stem,member,z,k))
    proc=subprocess.run([str(executable.resolve()),".","--sections"],check=True,text=True,
                        input="\n".join(batch)+"\n",stdout=subprocess.PIPE)
    out=[line.split() for line in proc.stdout.splitlines() if line.startswith("surface ")]
    if len(out)!=len(expected):raise ValueError("incomplete section samples")
    cases={}
    for (name,part,z,k),(_,actual,label,hit,delta) in zip(expected,out):
        if name!=actual or part!=int(label):raise ValueError("section labels changed")
        cases.setdefault(name,[]).append([part,z,k,None if int(hit)<0 else float(delta)])
    result=[]
    for name,samples in cases.items():
        error=sorted(abs(s[3]) for s in samples if s[3] is not None)
        missing=len(samples)-len(error)
        if not error:raise ValueError("no barrel contacts for "+name)
        if missing:raise ValueError(f"{name} missed {missing} reference barrel samples")
        def quantile(fraction):return error[round((len(error)-1)*fraction)]
        print(f"{name:15} points {len(samples):4} missing {missing:3} median {1000*quantile(.5):7.2f} mm p95 {1000*quantile(.95):7.2f} mm")
        result.append({"aircraft":name,"missing":missing,"medianM":quantile(.5),"p95M":quantile(.95),
                       "samples":samples})
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hz", nargs="+", default=[30, 120, 540, 720], type=int)
    parser.add_argument("--rounds", type=int, default=1, choices=range(1, 65))
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--encounters", action="store_true")
    mode.add_argument("--shells", action="store_true", help="Compare simulated cannon ammunition")
    mode.add_argument("--sections", type=Path, metavar="BENCH", help="Measure barrel gaps with armament_bench")
    parser.add_argument("--save", type=Path, help="Local JSON report outside the tracked tree")
    args = parser.parse_args()
    if args.sections:
        rows=section_gaps(args.sections)
        if args.save:
            args.save.parent.mkdir(exist_ok=True,parents=True)
            args.save.write_text(json.dumps(rows,ensure_ascii=False),"utf8")
        return
    rows = []
    with Simulator() as sim:
        for rate in args.hz:
            for config in (encounters() if args.encounters else shell_cases() if args.shells else cases()):
                row = run(sim, rate, config, args.rounds)
                rows.append(row)
                print(rate, config["aircraft"], config["sandbox"], config.get("testGun", "-"),
                      row["hits"], "contacts", round(row["contactJ"]), round(row["burstJ"]), "J",
                      "out", round(row["exitJ"]), "J", "rim", round(row["rimJ"]), "J",
                      "ruptures", row["ruptures"], "path", round(sum(row["paths"].values()), 3),
                      "m", row["integrity"], "delta", row["massDelta"], "kg",
                      "links", row["links"], "fire", row["fire"], "m²", round(row["cut"],4),
                      "parts", list(row["received"]))
    if args.save:
        args.save.parent.mkdir(exist_ok=True, parents=True)
        args.save.write_text(json.dumps(rows, ensure_ascii=False, indent=2), "utf8")


if __name__ == "__main__":
    main()
