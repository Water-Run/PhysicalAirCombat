# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure baked aircraft projections against independent reference picks.

Axes in the baked airframe are X right, Y up, Z aft. Points are triples
(station, low edge, high edge) in metres. For a nose-based longitudinal
datum pass the aircraft nose coordinate in the third component of origin.
A real slot between control surfaces remains a real slot in the report.
"""
from argparse import ArgumentParser
import csv
import json
from pathlib import Path

import numpy as np

from skin import BAKE, gather


def cuts(faces, stations, axis, ordinate):
    """Intersect actual triangle edges with each plane, without a hull fit."""
    vertices = np.asarray(faces).reshape(-1, 3, 3)
    x0 = vertices[:, :, axis]
    x1 = vertices[:, (1, 2, 0), axis]
    y0 = vertices[:, :, ordinate]
    y1 = vertices[:, (1, 2, 0), ordinate]
    out = []
    for station in stations:
        mask = ((x0 <= station) & (station < x1)) | ((x1 <= station) & (station < x0))
        if not mask.any():
            raise ValueError(f"Missing outline at {station:.4f} m")
        values = y0[mask] + (station - x0[mask]) / (x1[mask] - x0[mask]) * (y1[mask] - y0[mask])
        out.append((values.min(), values.max()))
    return np.asarray(out)


def exterior(doc, frames, positions, profile):
    """Select by part and ancestor group, independent of baked node numbers."""
    nodes = doc["nodes"]
    wanted = set(profile.get("include", ()))
    ignore = set(profile.get("exclude", ()))
    parts = set(profile["parts"])
    chunks = []
    for desc, _, tri, start in frames:
        if desc["part"] not in parts or desc["props"].get("inside_part"):
            continue
        current = desc
        names = {desc["name"]}
        while current["parent"] >= 0:
            current = nodes[current["parent"]]
            names.add(current["name"])
        if ignore & names or (wanted and not wanted & names):
            continue
        chunks.append(start + tri)
    if not chunks:
        raise ValueError("No matching mesh for " + profile["name"])
    return positions[np.concatenate(chunks)]


def compare(doc, frames, positions, profiles):
    results = []
    for profile in profiles:
        axis, ordinate = ("xyz".index(c) for c in profile["axes"])
        if axis == ordinate:
            raise ValueError("Distinct station and measurement axes required")
        if "points_px" in profile:
            axis0, value0 = profile["zero_px"]
            dx, dy = profile["metres_per_px"]
            ref = np.array(profile["points_px"], dtype=float)
            ref[:, 0] = (ref[:, 0] - axis0) * dx
            ref[:, 1:] = np.sort((ref[:, 1:] - value0) * dy, axis=1)
        else:
            ref = np.asarray(profile["points_m"], dtype=float)
        if not np.isfinite(ref).all() or not np.all(ref[:, 2] > ref[:, 1]):
            raise ValueError("Invalid outline in " + profile["name"])
        origin = profile.get("origin_m", [0., 0., 0.])
        faces = exterior(doc, frames, positions, profile)
        measured = cuts(faces, ref[:, 0] + origin[axis], axis, ordinate) - origin[ordinate]
        error = measured - ref[:, 1:]
        i, j = np.unravel_index(np.abs(error).argmax(), error.shape)
        med = float(np.median(np.abs(error)))
        peak = abs(float(error[i, j]))
        passed = med <= profile["median_m"] and peak <= profile["peak_m"]
        results.append((profile, ref, measured, error, passed))
        print(f"{profile['name']}: median {med:.4f} m, peak {peak:.4f} m "
              f"at {ref[i, 0]:.4f} m ({'high' if j else 'low'}), {'PASS' if passed else 'FAIL'}")
    return results


def validate(source, csv_out=None):
    reference = json.loads(Path(source).read_text(encoding="utf8"))
    filename = reference["id"]
    desc = json.loads((BAKE / (filename + ".json")).read_text(encoding="utf8"))
    frames, positions, _, _ = gather(desc, (BAKE / (filename + ".bin")).read_bytes())
    results = compare(desc, frames, positions, reference["profiles"])
    if csv_out:
        with Path(csv_out).open("w", encoding="utf8", newline="") as file:
            writer = csv.writer(file)
            writer.writerow(["aircraft", "profile", "station_m", "edge", "reference_m",
                             "model_m", "residual_m", "source"])
            for profile, ref, measured, err, _ in results:
                for i, row in enumerate(ref):
                    for edge, label in enumerate(("low", "high")):
                        writer.writerow([filename, profile["name"], row[0], label, row[edge + 1],
                                         round(float(measured[i, edge]), 6),
                                         round(float(err[i, edge]), 6), profile["source"]])
    if not results or not all(result[-1] for result in results):
        raise ValueError(f"{filename} outside measured reference")


if __name__ == "__main__":
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("profile", type=Path)
    cli.add_argument("--csv", type=Path, help="Per-station, signed discrepancies")
    args = cli.parse_args()
    validate(args.profile, args.csv)
