# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that installed equipment does not reach through the drawn skin.

data/installations.json gives each unit a box. Rays are cast through the baked
mesh of each type. A sample point counts as outside when more than half of all
directions leave the aircraft unobstructed. Points in an open wheel well see
less sky than that, so a box standing in a well is not reported here.

tests/test_installations.py covers what the tables alone can show: overlap with
tanks and other units, and the section of the shell. This check needs a bake.

Known faults are listed in data/traits/equipment_skin.json. They may only
shrink: `tighten` lowers a share or drops it, and never raises one.
"""
import argparse
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
SLACK = .005
OPEN = .5
RAYS = 192
STEP = 5e-4


def exposed(rows, key, root):
    """Box name to the share of its 27 sample points that lie outside the skin."""
    import numpy as np
    from embreex.mesh_construction import TriangleMesh
    from embreex.rtcore_scene import EmbreeScene
    from skin import gather
    bake = root/"local/bake"
    meta = json.loads((bake/(key+".json")).read_text("utf8"))
    _, xyz, _, triangles = gather(meta, (bake/(key+".bin")).read_bytes())
    scene = EmbreeScene()
    TriangleMesh(scene, np.ascontiguousarray(xyz, np.float32), np.ascontiguousarray(triangles, np.int32))
    i = np.arange(RAYS)+.5
    polar, azimuth = np.arccos(1-2*i/RAYS), np.pi*(1+5**.5)*i
    rays = np.stack([np.cos(azimuth)*np.sin(polar), np.sin(azimuth)*np.sin(polar), np.cos(polar)], 1).astype(np.float32)
    grid = np.array([[a, b, c] for a in (-1, 0, 1) for b in (-1, 0, 1) for c in (-1, 0, 1)], float)
    found = {}
    for name, _, centre, half in rows:
        points = np.array(centre)+grid*np.maximum(np.array(half)-SLACK, 0.)
        hits = scene.run(np.repeat(points, RAYS, 0).astype(np.float32), np.tile(rays, (len(points), 1)))
        outside = ((np.asarray(hits).reshape(-1, RAYS) < 0).mean(1) > OPEN).mean()
        if outside > 0.:
            found[name] = float(outside)
    return found


def judge(key, found, known):
    limits = known.get(key, {})
    return [f"{key}: {name} has {share:.0%} of its sample points outside the skin, limit {limits.get(name, 0.):.0%}"
            for name, share in found.items() if share > limits.get(name, 0.)+STEP]


def tighten(key, found, known):
    kept = {name: min(limit, round(found[name], 3)) for name, limit in known.pop(key, {}).items() if name in found}
    if kept:
        known[key] = kept


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("action", choices=("check", "tighten"))
    parser.add_argument("models", nargs="*")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args(argv)
    table = json.loads((args.root/"data/installations.json").read_text("utf8"))
    path = args.root/"data/traits/equipment_skin.json"
    known = json.loads(path.read_text("utf8")) if path.exists() else {}
    faults, uncovered = [], []
    for key in args.models or table:
        if key not in table:
            uncovered.append(key+" (no equipment table)")
            continue
        if not (args.root/"local/bake"/(key+".json")).exists():
            (faults if args.models else uncovered).append(f"{key}: not baked" if args.models else key)
            continue
        found = exposed(table[key], key, args.root)
        if found:
            print(key, " ".join(f"{name} {share:.0%}" for name, share in found.items()))
        faults += judge(key, found, known)
        if args.action == "tighten":
            tighten(key, found, known)
    if uncovered:
        print("not covered:", " ".join(uncovered))
    if args.action == "tighten":
        path.write_text(json.dumps(known, indent=2, sort_keys=True)+"\n", "utf8")
    for fault in faults:
        print(fault, file=sys.stderr)
    return bool(faults)


if __name__ == "__main__":
    sys.exit(main())
