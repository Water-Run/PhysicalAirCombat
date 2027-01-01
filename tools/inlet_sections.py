# SPDX-License-Identifier: GPL-3.0-or-later
"""Free passage of the built intakes, measured on the baked aircraft.

A plane across the aircraft is cut with every triangle in the duct. The area
which can be reached from a point inside the passage, without crossing a
wall, is the free section. Centre bodies, splitters and ramps are left out by
themselves. The section is then reduced by the slope of the passage, so an
inclined duct is measured square to the flow.

    python3 tools/inlet_sections.py report            # table of every station
    python3 tools/inlet_sections.py write             # store the measured sections
    python3 tools/inlet_sections.py compare           # stored sections against the model
    python3 tools/inlet_sections.py check             # stored sections against inlet.hpp, no meshes

All but the last need an aircraft baked with tools/bake.mjs.
"""
import json
import math
import re
import sys
from pathlib import Path

try:
    import numpy as np
except ImportError:  # the check needs no mesh
    np = None

ROOT = Path(__file__).resolve().parents[1]
BAKE = ROOT/"local/bake"
STORE = ROOT/"data/traits/inlet_sections.json"
CELL = .005
FULL_FLOW = 241.3  # choked corrected flow, kg/s per square metre, see inlet.hpp

# Seed inside the passage at the first closed station, the axial range in
# metres, the end of the mouth, and the number of equal passages. A moving centre body is measured
# where the model rests: at its rear stop. A path gives points [z, x, y] inside
# a divided duct, whose two halves are taken together.
PASSAGES = {
    "F-20": {"seed": (.83, -.18), "range": (-2.05, -1.25), "mouth": -1.2, "count": 2},
    "F-CK-1A": {"seed": (.89, -.23), "range": (-2.05, 1.55), "mouth": -1.8, "count": 2, "engines": 2},
    "J-7G": {"seed": (.33, 0.), "range": (-6.35, -1.5), "mouth": -5.9, "count": 1, "annular": True},
    "J-8I": {"seed": (.45, 0.), "range": (-9.32, 2.38), "mouth": -8.65, "count": 1, "engines": 2, "annular": True,
             "path": [(-5.204, .45, 0.)]+[(z,x,.5*(bottom+top))
                 for z,_,bottom,top,x,_ in json.loads((ROOT/"data/tank-plans.json").read_text("utf8"))
                    ["aircraft"]["J-8I"]["paired_duct"] if z> -5.204]},
    "J-10A": {"seed": (0., -.45), "range": (-4.9, 1.95), "mouth": -4.8, "count": 1},
    "Mirage-2000-5": {"seed": (.9, -.35), "range": (-3.3, -.7), "mouth": -3.25, "count": 2},
}


def triangles(key):
    """Vertices of every opaque triangle in aircraft axes, at the rest pose."""
    doc = json.loads((BAKE/f"{key}.json").read_text("utf8"))
    stream = (BAKE/f"{key}.bin").read_bytes()
    out = []
    for node in doc["nodes"]:
        if "mesh" not in node or doc["materials"][node["mat"]]["glass"]:
            continue
        vo, nv, io, ni = node["mesh"]
        data = np.frombuffer(stream, "<f4", nv*11, vo).reshape(-1, 11)[:, :3]
        m = np.array(node["absolute"], np.float64).reshape(4, 3)
        out.append((data@m[:3]+m[3])[np.frombuffer(stream, "<u4", ni, io).reshape(-1, 3)])
    return np.concatenate(out)


def walls(tri, z, low, size):
    """Cells crossed by the cut of the plane with the triangles."""
    d = tri[:, :, 2]-z
    d = np.where(np.abs(d) < 1e-9, 1e-9, d)
    hit = (d.min(1) < 0) & (d.max(1) > 0)
    t, d = tri[hit], d[hit]
    ends = []
    for a, b in ((0, 1), (1, 2), (2, 0)):
        u = d[:, a]/(d[:, a]-d[:, b]+1e-30)
        p = t[:, a, :2]+(t[:, b, :2]-t[:, a, :2])*u[:, None]
        ends.append((d[:, a]*d[:, b] < 0, p))
    p = np.stack([e[1] for e in ends], 1)
    crossed = np.stack([e[0] for e in ends], 1)
    order = np.argsort(~crossed, axis=1, kind="stable")[:, :2]
    p = np.take_along_axis(p, order[:, :, None], 1)
    grid = np.zeros(size, bool)
    length = np.linalg.norm(p[:, 1]-p[:, 0], axis=1)
    for n in np.unique(np.ceil(length/(CELL*.45)).astype(int)):
        pick = np.ceil(length/(CELL*.45)).astype(int) == n
        s = np.linspace(0., 1., n+1)[None, :, None]
        q = p[pick, None, 0]*(1-s)+p[pick, None, 1]*s
        c = np.floor((q.reshape(-1, 2)-low)/CELL).astype(int)
        c = c[((c >= 0) & (c < size)).all(1)]
        grid[c[:, 0], c[:, 1]] = True
    return grid


def flood(blocked, seed):
    if blocked[seed]:
        near = np.argwhere(~blocked)
        seed = tuple(near[np.argmin(((near-seed)**2).sum(1))])
    region = np.zeros_like(blocked)
    region[seed] = True
    count = 0
    while True:
        for _ in range(12):
            grown = region.copy()
            grown[1:] |= region[:-1]
            grown[:-1] |= region[1:]
            grown[:, 1:] |= region[:, :-1]
            grown[:, :-1] |= region[:, 1:]
            region = grown & ~blocked
        total = int(region.sum())
        if total == count:
            return region
        count = total


def passage(key, step=.05):
    plan = PASSAGES[key]
    tri = triangles(key)
    first, last = plan["range"]
    tri = tri[(tri[:, :, 2].max(1) > first-.01) & (tri[:, :, 2].min(1) < last+.01)]
    low, size = np.array([-1.7, -1.5]), (int(3.4/CELL), int(3./CELL))
    point, rows = np.array(plan["seed"]), []
    for z in np.arange(first, last+1e-6, step):
        if "path" in plan:  # the middle of a duct that swerves round the wheel bay
            at = np.array(plan["path"])
            point = np.array([np.interp(z, at[:, 0], at[:, i]) for i in (1, 2)])
        blocked = walls(tri, z, low, size)
        region = flood(blocked, tuple(np.floor((point-low)/CELL).astype(int)))
        if plan.get("annular"):  # braces may part the ring, take both halves
            region |= flood(blocked, tuple(np.floor((point*(-1, 1)-low)/CELL).astype(int)))
        if region[0].any() or region[-1].any() or region[:, 0].any() or region[:, -1].any():
            rows.append((float(z), None, None))
            continue
        # Half of the wall cells belong to the passage.
        edge = np.zeros_like(region)
        edge[1:] |= region[:-1]
        edge[:-1] |= region[1:]
        edge[:, 1:] |= region[:, :-1]
        edge[:, :-1] |= region[:, 1:]
        cells = region.sum()+.5*(edge & blocked).sum()
        centre = low+(np.argwhere(region).mean(0)+.5)*CELL
        rows.append((float(z), float(cells*CELL*CELL), centre))
        # Follow the passage. A ring keeps its seed clear of the centre body.
        if not plan.get("annular"):
            inside = np.argwhere(region)
            cell = inside[np.argmin((((inside+.5)*CELL+low-centre)**2).sum(1))]
            point = low+(cell+.5)*CELL
    out = []
    good = [r for r in rows if r[1]]
    for i, (z, area, centre) in enumerate(good):
        a, b = good[max(0, i-1)], good[min(len(good)-1, i+1)]
        slope = np.linalg.norm(b[2]-a[2])/max(1e-9, b[0]-a[0]) if b is not a else 0.
        out.append((z, area/math.sqrt(1.+slope*slope), centre))
    return out


def measure(key):
    """Sections of all passages of one engine, in square metres."""
    plan, rows = PASSAGES[key], passage(key)
    scale = plan["count"]/plan.get("engines", 1)
    # A brace or a frame ring closes one station and not the duct.
    smooth = [(z, max(a for _, a, _ in rows[max(0, i-1):i+2])) for i, (z, a, _) in enumerate(rows)]
    mouth = min((a, z) for z, a in smooth if z <= plan["mouth"])
    least = min((a, z) for z, a in smooth)
    return {"entry": round(scale*rows[0][1], 4), "mouth": round(scale*mouth[0], 4), "mouth_z": round(mouth[1], 3),
            "least": round(scale*least[0], 4), "least_z": round(least[1], 3)}


def fits(root=ROOT):
    """Rated flow and widest throat of each type in inlet.hpp."""
    text = (root/"include/aircombat/inlet.hpp").read_text("utf8")
    out = {}
    for name, flow, rest in re.findall(r'^    Fit\{"([^"]+)",([\d.]+),(.*)\},$', text, re.M):
        fixed = re.search(r"fixed_throat\(([\d.]+)\)", rest)
        first = re.search(r"\{\{\{[\d.]+,([\d.]+)\}", rest)
        out[name] = (float(flow), float((fixed or first)[1]))
    return out


def judge(stored, solved):
    """The throat in use has to pass the engine and to agree with the model.

    A built duct which is too narrow stays listed under "short" until the
    model is corrected. The list may only shrink.
    """
    faults, notes = [], []
    for key, row in stored["sections"].items():
        flow, used = solved[key]
        need = flow/FULL_FLOW
        if used < need:
            faults.append(f"{key}: throat {used} m2 cannot pass {flow} kg/s, needs {need:.3f}")
        short = min(row["mouth"], row["least"]) < need
        if short:
            notes.append(f"{key}: built duct {row['least']} m2 at z {row['least_z']}, mouth {row['mouth']} m2, needs {need:.3f}")
        if short and key not in stored["short"]:
            faults.append(f"{key}: the built duct chokes below the rated flow and is not listed")
        if not short and key in stored["short"]:
            faults.append(f"{key}: the built duct is wide enough now, take it off the list")
        if row["mouth"] >= need/.9 and abs(used/row["mouth"]-1.) > .03:
            faults.append(f"{key}: throat {used} m2 in inlet.hpp, {row['mouth']} m2 on the model")
    return faults, notes


def main(argv):
    action = argv[0] if argv else "report"
    keys = argv[1:] or [k for k in PASSAGES if (BAKE/f"{k}.json").exists()]
    stored = json.loads(STORE.read_text("utf8")) if STORE.exists() else {"sections": {}, "short": []}
    if action == "report":
        for key in keys:
            print(key, "passages", PASSAGES[key]["count"])
            for z, area, centre in passage(key):
                print(f"  z {z:7.3f}  area {area:.4f} m2  centre {centre[0]:.3f} {centre[1]:.3f}")
        return 0
    if action == "write":
        for key in keys:
            stored["sections"][key] = measure(key)
        STORE.write_text(json.dumps(stored, indent=2)+"\n", "utf8")
    elif action == "compare":
        for key in keys:
            now, before = measure(key), stored["sections"][key]
            for item in ("entry", "mouth", "least"):
                if abs(now[item]/before[item]-1.) > .03:
                    print(f"{key} {item}: stored {before[item]}, model {now[item]}")
    faults, notes = judge(stored, fits())
    print("\n".join(notes+["FAILED "+f for f in faults]))
    return int(bool(faults))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
