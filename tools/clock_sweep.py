# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare fixed-step flights, alternating executable order by trial.

--verify-only compares fresh recordings with a serial reference, without
mixing the cost of validation into timings. Keep each matching host library
beside its clock_profile executable. Only one flight is held on disk at once.
"""
import argparse
import csv
import ctypes as c
import json
import os
from pathlib import Path
from statistics import median
import subprocess
import sys
import tempfile

from host import Simulator


ROOT = Path(__file__).resolve().parents[1]
THREADS = (1, 2, 4, 8, 12, 16)
CASES = {"single": 1, "four": 4, "eight": 8, "residual": 4, "skim7": 4}
STATE = ("actors", "steps", "supply_samples", "first_contact_s", "peak_parts",
         "peak_chips", "links_broken", "final_kg", "altitude_m")


def sample(exe, case, threads, hz):
    env = dict(os.environ, JSBSIM_DEBUG="0", PAC_FRAME_WORKERS=str(threads - 1))
    run = subprocess.run([exe, str(ROOT), case, str(hz), "1"], env=env,
                         check=True, text=True, capture_output=True)
    row, = csv.DictReader(run.stdout.splitlines())
    if row["case"] != case or int(row["hz"]) != hz or int(row["workers"]) != threads - 1:
        raise ValueError(f"{exe} did not accept {case} with {threads} threads")
    return row


def mission(case, hz):
    """Same inputs as clock_profile. Use the game's recording interface separately from timing."""
    plan = dict(aircraft="F-15C", loadout=3, assist=False, assistLevel=0, weather=0,
                physicsHz=hz, fuel=.75, seed=20, pilotTolerance=0., hour=16.5)
    if case in ("four", "eight", "mixed"):
        plan.update(scenario=4, participants=[
            dict(aircraft=plan["aircraft"], control=int(i != 0), team=0, loadout=3)
            for i in range(4 if case == "four" else 8)])
    else:
        plan.update(scenario=0, sandbox=1, testHeight=1250., testSpeed=230., testPitch=1.)
        if case in ("skim7", "residual"):
            plan.update(testPair=True, testAspect=90., testPeerPitch=1., testPeer="J-12",
                        testPeerSpeed=276., testOffset=7., testLead=1.)
        if case == "residual":
            plan.update(aircraft="B737-800", testHeight=70., testSpeed=130., testOffset=-5.,
                        testPeer="F-15C", testPeerSpeed=400., testLead=.4)
    return plan


def archive(sim, case, hz):
    """Yield raw buffers in publication order. No hashes or rounded CSV comparisons."""
    lib, handle = sim.lib, sim.handle
    frame = lib.ac_recorded_frame
    frame.argtypes = (c.c_void_p, c.c_char_p, c.POINTER(c.c_char_p))
    frame.restype = c.c_char_p
    readers = ((lib.ac_recorded_slots, c.c_int, False), (lib.ac_skin_field, c.c_float, True),
               (lib.ac_fragments, c.c_float, True), (lib.ac_burn_sites, c.c_double, False))
    for read, item, per_slot in readers:
        read.argtypes = [c.c_void_p] + [c.c_int]*per_slot + [c.POINTER(item), c.c_int]
        read.restype = c.c_int

    def buffer(read, item, *slot, stride=1):
        count = read(handle, *slot, None, 0)
        if count < 0:
            raise ValueError(f"Invalid length for {read.__name__}")
        data = (item * (stride * count))()
        if count and read(handle, *slot, data, count) != count:
            raise ValueError(f"Incomplete {read.__name__}")
        return data

    plan = mission(case, hz)
    request = json.dumps(dict(op="start", config=plan, archive=True)).encode()
    first = lib.ac_request(handle, request)
    started = json.loads(first)
    actors = len(plan["participants"]) if "participants" in plan else 1 + int(plan.get("testPair", False))
    if not started["ok"] or started["hz"] != hz or 1 + len(started["peers"]) != actors:
        raise ValueError(f"Wrong start for {case}: {started.get('error', 'clock or participants')}")
    yield 0, "start", first
    request = b'{"op":"frame","steps":1,"archive":true,"packedDebris":true}'
    members = c.c_char_p()
    for tick in range(1, (hz * 3 + 1) // 2 + 1):
        if case == "mixed" and tick == hz // 4 + 1:
            # Stress the end of the queue in a formation. The simulator
            # decides whether this load causes separation.
            fault = b'{"op":"fault","slot":7,"part":1,"severity":2.0}'
            reply = lib.ac_request(handle, fault)
            if not json.loads(reply)["ok"]:
                raise ValueError("Formation fault was rejected")
            yield tick, "fault", reply
        packet = frame(handle, request, c.byref(members))
        if not packet or not members.value or json.loads(packet).get("tick") != tick:
            raise ValueError(f"Incomplete {case} recording at tick {tick}")
        yield tick, "packet", packet
        yield tick, "members", members.value
        ids = buffer(lib.ac_recorded_slots, c.c_int)
        if not ids:
            raise ValueError(f"No observer at tick {tick}")
        yield tick, "slots", bytes(ids)
        for slot in ids:
            field = buffer(lib.ac_skin_field, c.c_float, slot)
            if not field:
                raise ValueError(f"No material field for slot {slot} at tick {tick}")
            yield tick, f"material[{slot}]", bytes(field)
        yield tick, "fragments", bytes(buffer(lib.ac_fragments, c.c_float, 0, stride=16))
        yield tick, "burn_sites", bytes(buffer(lib.ac_burn_sites, c.c_double))


def first_change(field, before, after):
    """Name a changed member even when the serialized length differs."""
    if isinstance(before, dict) and isinstance(after, dict):
        for key in before:
            if key not in after:
                return f"{field}.{key}"
            if before[key] != after[key]:
                return first_change(f"{field}.{key}", before[key], after[key])
        for key in after.keys() - before.keys():
            return f"{field}.{key}"
    elif isinstance(before, list) and isinstance(after, list):
        for i, (a, b) in enumerate(zip(before, after)):
            if a != b:
                return first_change(f"{field}[{i}]", a, b)
    return field


def check_archive(exe, case, hz, filename, write):
    path, = exe.parent.glob("*aircombat_host." + {"win32": "dll", "darwin": "dylib"}.get(sys.platform, "so"))
    with Simulator(path) as sim, Path(filename).open("xb" if write else "rb") as stream:
        for tick, field, data in archive(sim, case, hz):
            if write:
                stream.write(len(data).to_bytes(4, "little"))
                stream.write(data)
            else:
                length = stream.read(4)
                if len(length) != 4:
                    raise ValueError(f"{case} tick {tick}: missing reference for {field}")
                expected = stream.read(int.from_bytes(length, "little"))
                if data != expected:
                    pos = next((i for i, (a, b) in enumerate(zip(data, expected)) if a != b),
                               min(len(data), len(expected)))
                    key = first_change(field, json.loads(expected), json.loads(data)) if field in (
                        "start", "fault", "packet", "members") else field
                    raise ValueError(f"{case} tick {tick}: {key} differs at byte {pos} of {field}")
        if not write and stream.read(1):
            raise ValueError(f"{case}: missing final buffers")


def verify(args):
    # The host selects its pool at session creation. Start a fresh process
    # for each comparison so both Windows CRTs and POSIX see the same limit.
    with tempfile.TemporaryDirectory(dir=args.output.parent) as folder:
        for case in args.cases:
            ref = Path(folder) / case
            for write, exe, count in [(True, args.baseline or args.exe, 1)] + [
                    (False, args.exe, t) for t in args.threads]:
                env = dict(os.environ, JSBSIM_DEBUG="0", PAC_FRAME_WORKERS=str(count - 1))
                subprocess.run([sys.executable, __file__, exe.resolve(), "--hz", str(args.hz),
                                "--archive", case, ref, "save" if write else "check"], env=env, check=True)
            ref.unlink()
            print(case, args.hz, "Hz: all recorded fields identical at", *args.threads, "threads", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--baseline", type=Path, help="same clock_profile harness on the reference source")
    parser.add_argument("--hz", type=int, default=540)
    parser.add_argument("--repeat", type=int, default=3)
    parser.add_argument("--cases", nargs="+", choices=[*CASES, "mixed"])
    parser.add_argument("--threads", nargs="+", type=int, choices=range(1, 17), default=THREADS)
    parser.add_argument("--all-pairs", action="store_true", help="time both revisions at every thread count")
    parser.add_argument("--verify-only", action="store_true",
                        help="compare every recorded tick with a serial host beside the reference executable")
    parser.add_argument("--archive", nargs=3, help=argparse.SUPPRESS)
    parser.add_argument("--output", type=Path, default=ROOT / "build" / "clock-sweep.csv")
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("--repeat must be positive")
    if args.archive:
        case, path, action = args.archive
        return check_archive(args.exe, case, args.hz, path, action == "save")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    if args.verify_only:
        args.cases = args.cases or [*CASES, "mixed"]
        return verify(args)
    args.cases = args.cases or list(CASES)
    if "mixed" in args.cases:
        parser.error("mixed requires --verify-only")
    results = {}
    reference = {}
    with args.output.open("w", newline="", encoding="utf-8") as stream:
        writer = None
        for trial in range(args.repeat):
            for case in args.cases:
                normal = CASES[case]
                # Compare the same pool size on both revisions. Also vary
                # the candidate pool independently. Idle workers may sleep.
                counts = args.threads if case != "skim7" or args.all_pairs or args.threads != THREADS else (normal,)
                for threads in (counts[::-1] if trial % 2 else counts):
                    versions = [("current", args.exe)]
                    if args.baseline and (args.all_pairs or threads == normal):
                        versions.append(("base", args.baseline))
                    if trial % 2:
                        versions.reverse()
                    for version, exe in versions:
                        row = sample(exe.resolve(), case, threads, args.hz)
                        row.update(version=version, trial=trial+1, threads=threads)
                        if writer is None:
                            writer = csv.DictWriter(stream, fieldnames=list(row))
                            writer.writeheader()
                        writer.writerow(row)
                        stream.flush()
                        expected = reference.setdefault(case, row)
                        for field in STATE:
                            if row[field] != expected[field]:
                                raise ValueError(f"{case} {version} {threads}: {field} changed")
                        results.setdefault((case, threads, version), []).append(row)
    for key, rows in sorted(results.items()):
        print(*key, *(f"{k}={median(float(r[k]) for r in rows):.2f}"
                      for k in ("ms_per_sim_s", "p50_us", "p95_us", "p99_us", "max_us", "over_budget",
                                "cpu_ms_per_sim_s", "peak_MiB")))


if __name__ == "__main__":
    main()
