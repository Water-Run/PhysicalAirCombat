# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare complete fixed-step flights, alternating executable order by trial."""
import argparse
import csv
import os
from pathlib import Path
from statistics import median
import subprocess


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
    if row["case"] != case or int(row["workers"]) != threads - 1:
        raise ValueError(f"{exe} did not accept {case} with {threads} threads")
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--baseline", type=Path, help="same clock_profile harness on the reference source")
    parser.add_argument("--hz", type=int, default=540)
    parser.add_argument("--repeat", type=int, default=3)
    parser.add_argument("--output", type=Path, default=ROOT / "build" / "clock-sweep.csv")
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("--repeat must be positive")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    results = {}
    reference = {}
    with args.output.open("w", newline="", encoding="utf-8") as stream:
        writer = None
        for trial in range(args.repeat):
            for case, normal in CASES.items():
                # Compare the same pool size on both revisions. Also vary
                # the candidate pool independently. Idle workers may sleep.
                counts = THREADS if case != "skim7" else (normal,)
                for threads in (counts[::-1] if trial % 2 else counts):
                    versions = [("current", args.exe)]
                    if args.baseline and threads == normal:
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
                      for k in ("ms_per_sim_s", "p50_us", "p95_us", "p99_us", "peak_MiB")))


if __name__ == "__main__":
    main()
