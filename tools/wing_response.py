# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare the same initial-value bench in two binaries or saved CSV directories."""
import argparse
import csv
import io
import math
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
RATES = (360, 480, 540, 720)
TRIALS = ("intact", "port", "starboard", "hold", "roll", "coordinated",
          "skin", "spar", "pierced", "inboard")
SECONDS = (1, 3, 5, 10, 20, 53)
COLUMNS = ("trial hz step s status bank_deg p_dps pitch_deg q_dps heading_deg r_dps "
           "alpha_deg beta_deg nz tas_mps altitude_m climb_mps qbar_Pa kg fuel_kg "
           "cg_x cg_y cg_z Ixx net_roll_Nm net_pitch_Nm net_yaw_Nm input_roll input_pitch "
           "input_yaw level control_roll control_pitch control_yaw lost_links first_release_s "
           "part release_kg free_body_s").split()
for side in ("L", "R"):
    COLUMNS += [f"{side}_{field}" for field in
                ("remaining_m2 effective_m2 holes lift_N aileron_deg aileron_jammed "
                 "aileron_authority pressure thrust_N N2 running separation_s").split()]


def curve(source, hz, trial):
    if source.is_dir():
        data = (source / f"{hz}-{trial}.csv").read_text(encoding="utf-8-sig")
    else:
        data = subprocess.run(
            [str(source.resolve()), str(ROOT), "response", str(hz), trial, "53"],
            env=dict(os.environ, JSBSIM_DEBUG="0"), text=True, check=True,
            stdout=subprocess.PIPE).stdout
    reader = csv.DictReader(io.StringIO(data))
    if not reader.fieldnames or not set(COLUMNS).issubset(reader.fieldnames):
        raise ValueError(f"Missing diagnostic columns in {trial} {hz} Hz")
    rows = {}
    for row in reader:
        if None in row or None in row.values():
            raise ValueError(f"Truncated or malformed row in {trial} {hz} Hz")
        step = int(row["step"])
        if (step in rows or int(row["hz"]) != hz or row["trial"] != trial or
                not math.isclose(float(row["s"]), step / hz, abs_tol=1e-8)):
            raise ValueError(f"Wrong or duplicate sample at {trial} {hz} Hz, step {step}")
        for key in COLUMNS[1:]:
            if (not row[key] and (not step or int(row["status"]) != 0) and
                    key.endswith(("_effective_m2", "_lift_N", "_aileron_authority"))):
                continue
            if not row[key] or not math.isfinite(float(row[key])):
                raise ValueError(f"Nonfinite {key} at {trial} {hz} Hz, step {step}")
        rows[step] = row
    for step in (0, 1, 2, *(s * hz for s in SECONDS)):
        if step not in rows:
            raise ValueError(f"Missing {trial} {hz} Hz step {step}. No extrapolation.")
    return rows


def collect(before, after):
    # Fields at step 0 describe the material after preparation and the
    # reference motion before the first aerodynamic solve or mass transfer.
    initial = ("bank_deg", "p_dps", "pitch_deg", "q_dps", "heading_deg", "r_dps",
               "altitude_m", "tas_mps", "kg", "fuel_kg", "cg_x", "cg_y", "cg_z",
               "Ixx", "level", "qbar_Pa", "lost_links", "L_holes", "R_holes",
               "L_remaining_m2", "R_remaining_m2")
    output = []
    for hz in RATES:
        for trial in TRIALS:
            old, new = (curve(path, hz, trial) for path in (before, after))
            for field in initial:
                if old[0][field] != new[0][field]:
                    raise ValueError(f"Changed {field} at {trial} {hz} Hz before flight")
            for version, rows in (("before", old), ("after", new)):
                for step in (1, 2, *(s * hz for s in SECONDS)):
                    row = rows[step]
                    # Host timing is extrinsic to the solution. Keep it
                    # in the raw log, independent of these flight samples.
                    output.append([version, row["trial"]] +
                                  [format(float(row[key]), ".9g") if row[key] else ""
                                   for key in COLUMNS[1:]])
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("--before", "--after", "--out"):
        parser.add_argument(option, type=Path, required=True)
    args = parser.parse_args()
    samples = collect(args.before, args.after)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(["version"] + COLUMNS)
        writer.writerows(samples)
    print(f"{len(samples)} samples, {len(TRIALS)} cases, {len(RATES)} integration rates")


if __name__ == "__main__":
    main()
