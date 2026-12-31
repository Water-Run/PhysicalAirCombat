# SPDX-License-Identifier: GPL-3.0-or-later
"""One definition of the internal tanks for every reader.

data/fuel-tanks.json gives each type the share of the rated fuel in the left
wing, the right wing and the body, the bays of the wing box that hold it, and
boxes for the body tank. tools/tank_bays.py fits them to the room that the
drawn airframe leaves. The flight model, the feed system, the drain walls, the
wing bending and the drawn tanks all take their numbers from here.
"""
import hashlib
import json
import math
from pathlib import Path

DATA = Path(__file__).resolve().parents[1]/"data"
STEPS = 200
# Fuel fraction of the state in which moment tables and gear were fitted.
REFERENCE = .75
# Same as fuel_density_kg_m3 in include/aircombat/systems.hpp.
DENSITY = 790.
# Structural volume over the usable fuel. Room for expansion, sump and pipes.
EXPANSION = 1.03
BAY = ("inner_m", "outer_m", "front", "back", "depth_fraction")
KEEL, NOSE, TAIL = 0, 1, 2
# Faces of a cell that are a wall of the tank, as bits.
LEFT, RIGHT, BELOW, ABOVE, FRONT, BACK = 1, 2, 4, 8, 16, 32


def table(data=DATA):
    return json.loads((data/"fuel-tanks.json").read_text("utf8"))["aircraft"]


def fingerprint(entry):
    """Changes with every number that places a tank."""
    kept = {k: entry[k] for k in ("share", "wing", "root", "cells") if k in entry}
    return hashlib.sha256(json.dumps(kept, sort_keys=True).encode()).hexdigest()[:16]


def between(rows, x):
    """Linear interpolation of station rows. The first and last row extend outward."""
    if x <= rows[0][0]:
        return [x, *rows[0][1:]]
    for a, b in zip(rows, rows[1:]):
        if x <= b[0]:
            t = (x-a[0])/(b[0]-a[0])
            return [p+(q-p)*t for p, q in zip(a, b)]
    return [x, *rows[-1][1:]]


def profile(u):
    """Depth of the wing section at a chord fraction, over the greatest depth. Same curve as foil() in geometry.ts."""
    return 2.*(1.49*math.sqrt(u)-.63*u-1.758*u**2+1.421*u**3-.5075*u**4)


def fullness(front, back):
    """Mean depth of the section between two spars. A bay follows the skin, so this is its largest depth fraction."""
    return sum(profile(u) for u, _ in spans(front, back))/STEPS


def spans(start, end, count=STEPS):
    d = (end-start)/count
    return [(start+(i+.5)*d, d) for i in range(count)]


def wing_bay(ribs, inner, outer, front, back, depth):
    """Volume of one side and its first moments. Ribs are span, leading, trailing, height, depth."""
    volume, moment = 0., [0., 0., 0.]
    for x, d in spans(inner, outer):
        _, lead, trail, height, thick = between(ribs, x)
        chord = trail-lead
        part = d*(back-front)*chord*thick*depth
        volume += part
        for k, at in enumerate((x, height, lead+.5*(front+back)*chord)):
            moment[k] += part*at
    return volume, [m/volume for m in moment]


def slices(ribs, bay, count=40):
    """Spanwise slices of one bay of the right wing: volume, centre, half size."""
    inner, outer, front, back, depth = (bay[k] for k in BAY)
    assert ribs[0][0]-1e-4 <= inner < outer <= ribs[-1][0]+1e-4 and 0. < front < back and 0. < depth <= .955*fullness(front, back)
    out = []
    for x, d in spans(inner, outer, count):
        _, lead, trail, height, thick = between(ribs, x)[:5]
        size = d, thick*depth, (back-front)*(trail-lead)
        out.append((math.prod(size), (x, height, lead+.5*(front+back)*(trail-lead)), [.5*v for v in size]))
    return out


def solve(function, target, low, high, what):
    """Bisection for a rising function. Refuse a bay that cannot hold its fuel."""
    if function(high) < target:
        raise ValueError(f"{what}: {function(high):.3f} m3 available, {target:.3f} m3 needed")
    for _ in range(60):
        middle = .5*(low+high)
        low, high = (middle, high) if function(middle) < target else (low, middle)
    return high


def walls(cells):
    """Faces of each box that are a wall of the tank. A face against the next box is open."""
    out = []
    for i, (_, c, h) in enumerate(cells):
        bits = 0
        for axis in range(3):
            j, k = (axis+1) % 3, (axis+2) % 3
            for way in (0, 1):
                face, open_area = c[axis]+(1 if way else -1)*h[axis], 0.
                for n, (_, q, g) in enumerate(cells):
                    if n != i and abs(q[axis]-(1 if way else -1)*g[axis]-face) < .003:
                        side = [min(c[m]+h[m], q[m]+g[m])-max(c[m]-h[m], q[m]-g[m]) for m in (j, k)]
                        open_area += max(0., side[0])*max(0., side[1])
                if open_area < 2.*h[j]*h[k]:
                    bits |= 1 << (2*axis+way)
        out.append(bits)
    return out


def layout(name, a, entry=None):
    """Share, centre and feed order of the three tanks, plus the volumes that hold them."""
    entry = entry or table()[name]
    ribs, share = a["plan"]["ribs"], entry["share"]
    assert len(share) == 3 and share[0] == share[1] and min(share) >= 0. and abs(sum(share)-1.) < 1e-4, name
    assert len(entry["order"]) == 3 and set(entry["order"]) <= {1, 2, 3}, name
    wing, root, cells = (entry.get(k, []) for k in ("wing", "root", "cells"))
    # Slices of volume for the first and second moments of each tank.
    parts = [[], [], []]
    for bay in wing:
        parts[1] += slices(ribs, bay)
    parts[0] = [(v, (-c[0], *c[1:]), h) for v, c, h in parts[1]]
    for bay in root:
        half = slices(ribs, bay)
        parts[2] += half+[(v, (-c[0], *c[1:]), h) for v, c, h in half]
    parts[2] += [(8.*math.prod(h), c, h) for _, c, h in cells]
    tanks, total = [], sum(share)
    for i, rows in enumerate(parts):
        held = sum(v for v, _, _ in rows)
        assert (held > 0.) == (share[i] > 0.), f"{name}: tank {i} has a share without a volume or the reverse"
        centre = [sum(v*c[k] for v, c, _ in rows)/held if held else 0. for k in range(3)]
        # Half size of the box with the same inertia as the full tank.
        half = [math.sqrt(3.*sum(v*((c[k]-centre[k])**2+h[k]**2/3.) for v, c, h in rows)/held) if held else 0.
                for k in range(3)]
        tanks.append(dict(share=share[i]/total, center=[round(v, 6) for v in centre],
                          half=[round(v, 5) for v in half], order=entry["order"][i], volume=held))
    return dict(wing=wing, root=root, cells=[[*c, w] for c, w in zip(cells, walls(cells))],
                volume=[t["volume"] for t in tanks], tanks=tanks, pumps=pumps(ribs, entry, tanks))


def wing_pump(ribs, bays):
    """Box between the spars with the most room, near the inner end where the fuel runs to."""
    bay = max(bays, key=lambda b: wing_bay(ribs, *(b[k] for k in BAY))[0])
    inner, outer, front, back, depth = (bay[k] for k in BAY)
    # The bay is thinnest at one of its spars.
    depth *= min(profile(front), profile(back))/fullness(front, back)
    best = None
    for half in (.04, .06, .1, .16):
        for at in (.05, .15, .25, .4):
            h = half*(outer-inner)
            x = inner+at*(outer-inner)+h
            if x+h > outer:
                continue
            # The box is square to the axes. A swept or tapered bay is not.
            rows = [between(ribs, x+h*k/4) for k in range(-4, 5)]
            z0 = max(r[1]+front*(r[2]-r[1]) for r in rows)
            z1 = min(r[1]+back*(r[2]-r[1]) for r in rows)
            y0 = max(r[3]-.5*r[4]*depth for r in rows)
            y1 = min(r[3]+.5*r[4]*depth for r in rows)
            if z1-z0 < .06 or y1-y0 < .02:
                continue
            size = h*(z1-z0)*(y1-y0)/(1.+at)
            if best is None or size > best[0]:
                best = size, [x, .5*(y0+y1), .5*(z0+z1)], [h, .499*(y1-y0), .499*(z1-z0)]
    assert best, "no room for a pump bay in the wing"
    return best[1], best[2]


def pumps(ribs, entry, tanks):
    """The box around each pickup, which the feed system lets slosh: carrier, centre, half size."""
    out = [None]*3
    if entry.get("wing"):
        (x, y, z), half = wing_pump(ribs, entry["wing"])
        out[:2] = [3, [-x, y, z], half], [4, [x, y, z], half]
    if entry.get("cells"):
        # The collector is the largest cell near the centre of the tank.
        at = tanks[2]["center"][2]
        # Tanks on both sides feed the one on the right. The pump draws from it.
        out[2] = list(max(entry["cells"], key=lambda c: (8*math.prod(c[2])/(1.+(c[1][2]-at)**2), c[1][0])))
    elif entry.get("root"):
        (x, y, z), half = wing_pump(ribs, entry["root"])
        out[2] = [4, [x, y, z], half]
    return [r and [r[0], [round(v, 4) for v in r[1]], [math.floor(v*1e4)/1e4 for v in r[2]]] for r in out]


def empty_centre(a, tanks):
    """Empty mass centre, metres aft of and above the model origin.

    No empty centre is published for these aircraft. The moment tables and
    the gear were fitted with the reference fuel and the mass centre on the
    origin. Keep that state, so only the travel with fuel is new.
    """
    ratio = REFERENCE*a["fuel_capacity_kg"]/a["mass_empty_equipped_kg"]
    return -ratio*arm(tanks, REFERENCE), -ratio*arm(tanks, REFERENCE, 1)


def arm(tanks, fill, axis=2):
    """Centre of a part load, fore and aft or in height."""
    return sum(share*t["center"][axis] for share, t in zip(partial(tanks["tanks"], fill), tanks["tanks"]))


def reference_centre(a, tanks, fill=REFERENCE):
    """Centre of the aircraft with its reference fuel, where the gear springs are sized."""
    fuel = fill*a["fuel_capacity_kg"]
    moment = fuel*arm(tanks, fill)
    dry = a["mass_empty_equipped_kg"]
    centre = a["mass_x_m"] if "mass_x_m" in a else empty_centre(a, tanks)[0]
    return (dry*centre+moment)/(dry+fuel)


def partial(tanks, fill):
    """Shares of a part load. Tanks that feed last are filled first."""
    left, out = fill, [0.]*3
    for order in (3, 2, 1):
        group = [i for i in range(3) if tanks[i]["order"] == order]
        room = sum(tanks[i]["share"] for i in group)
        used = min(left, room)
        for i in group:
            out[i] = tanks[i]["share"]*used/room if room else 0.
        left -= used
    return [v/fill for v in out] if fill else [t["share"] for t in tanks]


def travel(a, tanks):
    """Largest shift of the aircraft centre between full and empty, metres."""
    a = {k: v for k, v in a.items() if k != "mass_x_m"}
    reference = reference_centre(a, tanks)
    return max(abs(reference_centre(a, tanks, k*.05)-reference) for k in range(21))


def source(layouts, val):
    """Generated table for src/installations.cpp."""
    row = lambda v: "{"+", ".join(map(val, v))+"}"
    out = ["// SPDX-License-Identifier: GPL-3.0-or-later",
           "// Generated by tools/aircraft.py from data/fuel-tanks.json.",
           "constexpr FuelCell cells[] = {"]
    where, count = {}, 0
    for name, entry in layouts.items():
        where[name] = [count, len(entry["cells"])]
        for carrier, centre, half, sides in entry["cells"]:
            out.append(f"    {{{carrier}, {row(centre)}, {row(half)}, {sides}}},")
        count += len(entry["cells"])
    out += ["};", "// Wing bays: 0 for the tank of each wing, 2 for the part that belongs to the body tank.",
            "constexpr FuelBay bays[] = {"]
    count = 0
    for name, entry in layouts.items():
        ours = [(0, b) for b in entry["wing"]]+[(2, b) for b in entry["root"]]
        where[name] += [count, len(ours)]
        for tank, bay in ours:
            out.append(f"    {{{tank}, {', '.join(val(bay[k]) for k in BAY)}}},")
        count += len(ours)
    out += ["};", "constexpr FuelTanks layouts[] = {"]
    for name, entry in layouts.items():
        tanks = []
        for t, pump in zip(entry["tanks"], entry["pumps"]):
            _, at, size = pump or [0, [0., 0., 0.], [0., 0., 0.]]
            tanks.append(f"{{{val(t['share'])}, {row(t['center'])}, {row(t['half'])}, {t['order']}, {row(at)}, {row(size)}}}")
        out.append(f'    {{"{name}", {{{{')
        out += [f"        {t}," for t in tanks]
        out.append(f'    }}}}, {", ".join(map(str, where[name]))}}},')
    return "\n".join([*out, "};", ""])
