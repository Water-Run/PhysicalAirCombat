# SPDX-License-Identifier: GPL-3.0-or-later
"""Benchmark the game's native per-tick recorder and compare raw outputs.

Use --against for an alternating A/B run. Timings exclude hashing, Godot,
rendering and disk I/O. Set PAC_FRAME_WORKERS before starting this process.
"""
import argparse
import ctypes as c
import hashlib
import json
from pathlib import Path
import statistics
import time

from host import Simulator

HZ = 480
CASES = {
    "formation": dict(scenario=4, wingman="F-5A", opponent="MiG-29A"),
    "storm": dict(scenario=4, weather=4, aircraft="MiG-29A", wingman="F-5A", opponent="F-15C"),
    "single": dict(scenario=0, weather=0),
    "six": dict(scenario=0, players=6),
}


def measure(library, case, ticks, warmup, data):
    config = dict(aircraft="F-15C", runway=0, physicsHz=HZ, weather=1, hour=15., seed=7218,
                  weatherSeed=1208, loadout=3, fuel=.75, assist=True, assistLevel=1)
    config.update(CASES[case])
    with Simulator(library, data) as sim:
        sim.start(**config)
        frame = sim.lib.ac_recorded_frame
        frame.argtypes = (c.c_void_p, c.c_char_p, c.POINTER(c.c_void_p))
        frame.restype = c.c_void_p
        slots = sim.lib.ac_recorded_slots
        slots.argtypes = (c.c_void_p, c.POINTER(c.c_int), c.c_int)
        slots.restype = c.c_int
        field = sim.lib.ac_skin_field
        field.argtypes = (c.c_void_p, c.c_int, c.POINTER(c.c_float), c.c_int)
        field.restype = c.c_int
        size = field(sim.handle, 0, None, 0)
        skin = (c.c_float * size)()
        ids = (c.c_int * 16)()
        payload = b'{"op":"frame","steps":1,"archive":true,"packedDebris":true}'
        members = c.c_void_p()
        digest = hashlib.sha256()
        timings = []
        for step in range(warmup + ticks):
            start = time.perf_counter_ns()
            view = frame(sim.handle, payload, c.byref(members))
            elapsed = time.perf_counter_ns() - start
            if not view or not members.value:
                raise ValueError("Incomplete frame at tick " + str(step + 1))
            if step >= warmup:
                timings.append(elapsed * .001)
            count = slots(sim.handle, ids, len(ids))
            if not 0 < count <= len(ids):
                raise ValueError("Invalid recorded slot count")
            for i in range(count):
                if field(sim.handle, ids[i], skin, size) != size:
                    raise ValueError("Incomplete skin field")
                digest.update(skin)
            digest.update(c.string_at(view))
            digest.update(c.string_at(members))
        if json.loads(c.string_at(view))["tick"] != warmup + ticks:
            raise ValueError("Unexpected final tick")
    timings.sort()
    return statistics.median(timings), timings[int(.95 * (ticks - 1))], digest.hexdigest()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("library", type=Path)
    p.add_argument("--against", type=Path)
    p.add_argument("--data", type=Path)
    p.add_argument("--ticks", type=int, default=720)
    p.add_argument("--warmup", type=int, default=120)
    p.add_argument("--repeat", type=int, default=3)
    p.add_argument("--cases", nargs="+", choices=CASES, default=["formation", "single"])
    args = p.parse_args()
    if args.ticks < 1 or args.warmup < 0 or args.repeat < 1:
        p.error("Positive ticks and repetitions, non-negative warm-up required")
    pair = [("candidate", args.library)]
    if args.against:
        pair.insert(0, ("baseline", args.against))
    for name in args.cases:
        reference = None
        for run in range(args.repeat):
            for tag, lib in pair[::1 if run % 2 == 0 else -1]:
                p50, p95, digest = measure(lib, name, args.ticks, args.warmup, args.data)
                print(name, run + 1, tag, "us P50 / P95", round(p50, 1), round(p95, 1), digest, flush=True)
                if reference is not None and digest != reference:
                    raise ValueError("Frame, member or skin mismatch: " + name)
                reference = digest


if __name__ == "__main__":
    main()
