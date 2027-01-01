# SPDX-License-Identifier: GPL-3.0-or-later
"""Solve the camera of a photograph and read where features lie along the body.

    python tools/photo_fit.py [NAME ...]

data/validation/photo-views.json holds the pixels. The camera, seven numbers
with the focal length, is fitted to points at the ends of the airframe. Wing
tips bend in flight and sag on the ground, so they share one free rise. Each
feature is then read where its line of sight meets the plane it lies in, and
compared with the model. One photograph is not enough to move a part: a camera
fitted to few points can shift the whole middle of the body by a metre. Use a
second one from another side, or a length that is published.
"""
import json
import math
import sys
from pathlib import Path
import numpy as np

VIEWS = Path(__file__).resolve().parents[1] / "data/validation/photo-views.json"


def rotation(v):
    a = np.linalg.norm(v)
    if a < 1e-12:
        return np.eye(3)
    x, y, z = v / a
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + math.sin(a)*k + (1 - math.cos(a))*k@k


def project(p, points, tip, size):
    """p: rotation vector, offset across and down, log distance, log focal length, rise of the tips."""
    q = (points + np.outer(tip, [0, p[7], 0])) @ rotation(p[:3]).T + [p[3], p[4], math.exp(p[5])]
    return np.array(size)/2 + math.exp(p[6])*q[:, :2]/q[:, 2:], q[:, 2]


def solve(view):
    size, fit = view["size"], view["fit"]
    tip = np.array(["wing tip" in n for n in fit], float)
    rows = np.array(list(fit.values()), float)
    pixel, points, stiff = rows[:, :2], rows[:, 2:], .01*size[0]
    rng, best = np.random.default_rng(1), None

    def error(p):
        seen, depth = project(p, points, tip, size)
        return np.r_[(seen - pixel).ravel(), stiff*p[7]], depth.min()

    for _ in range(300):
        far = rng.uniform(25, 400)
        p = np.r_[rng.normal(size=3)*1.8, 0, 0, math.log(far), math.log(far*size[0]/907*rng.uniform(8, 16)), 0]
        e, near = error(p)
        damping = 1e-2
        for _ in range(120):
            slope = np.stack([(error(p + 1e-5*np.eye(8)[i])[0] - e)/1e-5 for i in range(8)], 1)
            normal = slope.T @ slope
            step = np.linalg.solve(normal + damping*np.diag(np.diag(normal) + 1e-9), -slope.T @ e)
            q = p + step
            q[5:7] = np.clip(q[5:7], [math.log(15), 5], [math.log(1500), 11])
            f, ahead = error(q)
            if f @ f < e @ e and ahead > 1:
                done = e @ e - f @ f < 1e-9*(e @ e)
                p, e, near, damping = q, f, ahead, damping*.4
                if done:
                    break
            else:
                damping *= 4
                if damping > 1e9:
                    break
        if near > 0 and (best is None or e @ e < best[0]):
            best = e @ e, p, e
    _, p, e = best
    turn = rotation(p[:3])
    return dict(size=size, turn=turn, eye=-turn.T @ [p[3], p[4], math.exp(p[5])], focal=math.exp(p[6]),
                rms=math.sqrt(np.mean(e[:-1]**2)*2))


def read(camera, u, v, axis, value):
    """The point of the line of sight on the plane axis = value."""
    line = camera["turn"].T @ [(u - camera["size"][0]/2)/camera["focal"], (v - camera["size"][1]/2)/camera["focal"], 1]
    i = "xy".index(axis)
    return camera["eye"] + (value - camera["eye"][i])/line[i]*line


def heights(camera, line, stations):
    """Height of a line of the body at the stations, nan outside its ends."""
    p = np.array([read(camera, u, v, "x", line["x"]) for u, v in line["pixels"]])
    p = p[p[:, 2].argsort()]
    return np.interp(stations, p[:, 2], p[:, 1], left=np.nan, right=np.nan)


if __name__ == "__main__":
    lines = {}
    views = {k: v for k, v in json.loads(VIEWS.read_text("utf8")).items() if isinstance(v, dict)}
    for name in sys.argv[1:] or views:
        view = views[name]
        camera = solve(view)
        print(f"{name}: {len(view['fit'])} points, {camera['rms']:.1f} px, eye {camera['eye'].round(1).tolist()}")
        if "base" in view:
            z = {k: np.mean([read(camera, u, v, "x", x)[2] for u, v, x in view["base"][k]]) for k in ("fore", "aft")}
            print(f"  between the wheels {z['aft'] - z['fore']:.2f} m, published {view['base']['length_m']}")
        for feature, (u, v, axis, value, model) in view["read"].items():
            x, y, z = read(camera, u, v, axis, value)
            against = "" if model is None else f"   model {model:6.2f}   photograph {z - model:+.2f}"
            print(f"  {feature:34} x {x:5.2f} y {y:5.2f} z {z:6.2f}{against}")
        for label, line in view.get("profile", {}).items():
            lines.setdefault((name.split()[0], label), []).append((name.split()[-1], camera, line))
    for (kind, label), found in lines.items():
        print(f"{kind} {label}, height at z")
        z = np.arange(-7, 1.1, .5)
        rows = {who: heights(camera, line, z) for who, camera, line in found}
        keep = np.isfinite(list(rows.values())).any(0)
        print("  " + " "*10 + " ".join(f"{k:6.1f}" for k in z[keep]))
        for who, row in rows.items():
            print(f"  {who:10}" + " ".join("     -" if np.isnan(k) else f"{k:6.2f}" for k in row[keep]))
