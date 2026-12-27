# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare local full and packed recordings from identical simulator inputs."""
import argparse
import ctypes as ct
import hashlib
import json
import os
import statistics
import time

from host import Simulator


CASES = {
    "J-7G": (26,142,23,46,-13),
    "F-20": (9,119,6,-3,-2),
    "MiG-29A": (42,178,68,0,-25),
    "B737-800": (42,178,68,0,-25),
}


def trace(app, aircraft, steps, packed):
    cfg = dict(zip(("testHeight","testSpeed","testSink","testBank","testPitch"), CASES[aircraft]))
    app.start(**cfg,aircraft=aircraft,scenario=0,loadout=3,weather=0,hour=11,assist=False,
              assistLevel=0,physicsHz=360,sandbox=1,fuel=.75)
    message = json.dumps(dict(op="frame",steps=1,archive=True,packedDebris=packed)).encode()
    pieces = app.lib.ac_fragments
    pieces.argtypes = [ct.c_void_p,ct.c_int,ct.POINTER(ct.c_float),ct.c_int]
    pieces.restype = ct.c_int
    surface = app.lib.ac_burn_sites
    surface.argtypes = [ct.c_void_p,ct.POINTER(ct.c_double),ct.c_int]
    surface.restype = ct.c_int
    shard = (ct.c_float*(24576*16))()
    times, sizes, fingerprints = [], [], []
    probes = 0
    for step in range(1,steps+1):
        start = time.perf_counter_ns()
        raw = app.lib.ac_request(app.handle,message)
        count = pieces(app.handle,0,None,0)
        if pieces(app.handle,0,shard,24576)!=count:
            raise RuntimeError(f"changed shard count at {step}")
        n = surface(app.handle,None,0)
        marks = (ct.c_double*n)()
        if surface(app.handle,marks,n)!=n:
            raise RuntimeError(f"changed site count at {step}")
        times.append((time.perf_counter_ns()-start)*1e-6)
        sizes.append(len(raw))
        packet = json.loads(raw)
        if not packet.get("ok") or packet["tick"]!=step:
            raise RuntimeError(f"invalid frame {step}")
        groups = packet.pop("wreckage")
        owner_runs, sites, plumes = [], [], []
        for item in groups:
            owner = item["owner"]
            if item["count"]>0:
                if not owner_runs or owner_runs[-1][0]!=owner:
                    owner_runs.append([owner,0])
                owner_runs[-1][1] += item["count"]
            if item.get("rangeOnly"):continue
            for site in item.pop("marks"):
                sites.extend([item["id"]*64+site[0],*item["at"],*site[1:],item["age"]])
            if item["work"]>=110000 and item["age"]<=14.75:
                plumes.append(item)
        if sum(row[1] for row in owner_runs)!=count:
            raise RuntimeError(f"metadata and transforms differ at {step}")
        if n!=packet.pop("siteCount",0)*10:
            raise RuntimeError(f"site payload length at {step}")
        if packed:sites=list(marks)
        if sites and count:probes+=1
        encoded=json.dumps([packet,owner_runs,plumes,list(map(float,sites))],sort_keys=True)
        digest=hashlib.sha256(encoded.encode())
        digest.update(memoryview(shard)[:count*16])
        fingerprints.append(digest.digest())
    if not probes:
        raise RuntimeError("no frames with both sites and fragments")
    window=min(250,steps)
    ordered=sorted(times[-window:])
    print(aircraft, "packed" if packed else "full", "steps", steps, "marked frames",probes,
          "last pieces",count,"last sites",len(sites)//10,"last JSON bytes",sizes[-1],
          f"last {window} native ms mean {statistics.fmean(ordered):.3f} p95 {ordered[int(.95*(window-1))]:.3f}",flush=True)
    return fingerprints


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("library")
    cli.add_argument("--steps",type=int,default=1250)
    cli.add_argument("--model",choices=list(CASES),action="append")
    args=cli.parse_args()
    os.environ["JSBSIM_DEBUG"]="0"
    with Simulator(args.library) as sim:
        for aircraft in args.model or CASES:
            full=trace(sim,aircraft,args.steps,False)
            compact=trace(sim,aircraft,args.steps,True)
            for i,(a,b) in enumerate(zip(full,compact,strict=True)):
                if a!=b:raise RuntimeError(f"{aircraft} first disagreement at step {i+1}")


if __name__=="__main__":
    main()
