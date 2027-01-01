# SPDX-License-Identifier: GPL-3.0-or-later
"""One definition of the internal tanks for every reader.

data/fuel-tanks.json gives each type the share of the rated fuel in the left
wing, the right wing and the body, the bays of the wing box that hold it, and
the signature of its closed chambers. tools/chamber_fit.py fits them to the room that the
drawn airframe leaves. The flight model, the feed system, the drain walls, the
wing bending and the drawn tanks all take their numbers from here.
"""
import hashlib
import json
import math
from pathlib import Path
import fuel_surface
import body_feed
import wing_cells

DATA = Path(__file__).resolve().parents[1]/"data"
STEPS = 200
# Fuel fraction of the state in which moment tables and gear were fitted.
REFERENCE = .75
# Same as fuel_density_kg_m3 in include/aircombat/systems.hpp.
DENSITY = 790.
# Structural volume over the usable fuel. Room for expansion, sump and pipes.
EXPANSION = 1.03
# Fitting allowance behind the leading-edge hinge, fraction of local chord.
HINGE_CLEARANCE = .008
BAY = ("inner_m", "outer_m", "front", "back", "depth_fraction")
KEEL, NOSE, TAIL = 0, 1, 2
# Faces of a cell that are a wall of the tank, as bits.
LEFT, RIGHT, BELOW, ABOVE, FRONT, BACK = 1, 2, 4, 8, 16, 32


def table(data=DATA):
    return json.loads((data/"fuel-tanks.json").read_text("utf8"))["aircraft"]


def fingerprint(entry):
    """Changes with every number that places a tank."""
    kept = {k: entry[k] for k in ("share", "wing", "root", "cells", "form", "pickup","feed","ports") if k in entry}
    if entry.get("form"):
        for key,value in table().items():
            if value.get("form")==entry["form"]:
                plan=wing_cells.plans()[key]
                kept["partitions"]={k:plan[k] for k in ("flap","fixed_pod","wing_names","ribs","divisions","upper_panel","tray_gap_m","sequence","wing_branch","feed_priority","overload") if k in plan}
                break
    return hashlib.sha256(json.dumps(kept, sort_keys=True).encode()).hexdigest()[:16]


def hinge_gap(edges, bays):
    """Minimum chordwise gap. Negative means overlap. Include centre wing bays."""
    return min((bay["front"]-hinge for inner, outer, hinge in edges for bay in bays
                if max(inner, bay["inner_m"]) < min(outer, bay["outer_m"])), default=None)


def clear_hinges(edges, bay):
    """Refit an intersecting bay in place, preserving its span and volume.

    Shorten the chordwise extent and use the thickness left between skins.
    Never borrow volume from another circuit or exceed the fitted foil.
    """
    gap = hinge_gap(edges, [bay])
    if gap is None or gap >= 0.:
        return bay
    front = math.ceil((bay["front"]-gap+HINGE_CLEARANCE)*10000.-1.e-9)/10000.
    if front >= bay["back"]:
        raise ValueError("no room behind the leading edge")
    depth = round(bay["depth_fraction"]*(bay["back"]-bay["front"])/(bay["back"]-front), 5)
    if depth > .955*fullness(front, bay["back"]):
        raise ValueError("refit the wing box: insufficient depth behind the leading edge")
    return dict(bay, front=front, depth_fraction=depth)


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
    return 2.*(1.49*u**.5-.63*u-1.758*u**2+1.421*u**3-.5075*u**4)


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


def bay_volume(ribs, bay):
    """Cubic metres between the spars. Chord and depth vary linearly between
    ribs, so Simpson's rule on each interval integrates their product exactly.
    The number of slices used for the inertia fit must not set the fuel limit.
    """
    inner, outer, front, back, depth = (bay[k] for k in BAY)
    edges = [inner, *(r[0] for r in ribs if inner < r[0] < outer), outer]

    def area(x):
        _, lead, trail, _, thick = between(ribs, x)
        return (trail-lead)*thick*(back-front)*depth

    return sum((b-a)*(area(a)+4.*area((a+b)/2.)+area(b))/6. for a, b in zip(edges, edges[1:]))


def rated_kg(spec):
    """Fitting must still aim for the original rating after a restricted build."""
    return spec.get("rated_fuel_capacity_kg", spec["fuel_capacity_kg"])


def usable_kg(spec, layout):
    """Keep the documented split. Spare room in one tank cannot cover another.

    Volume excludes the structure. Where the expansion allowance did not fit,
    the hard ceiling is the geometric volume, rounded down to the gram.
    """
    limit = min(t["volume"]*DENSITY/t["share"] for t in layout["tanks"] if t["share"] > 0.)
    return min(rated_kg(spec), math.floor(limit*1000.)/1000.)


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


def layout(name, a, entry=None, data=DATA):
    """Share, centre and feed order of the three tanks, plus the volumes that hold them."""
    entry = entry or table()[name]
    ribs, share = a["plan"]["ribs"], entry["share"]
    assert len(share) == 3 and share[0] == share[1] and min(share) >= 0. and abs(sum(share)-1.) < 1e-4, name
    assert len(entry["order"]) == 3 and set(entry["order"]) <= {1, 2, 3}, name
    wing, root, cells = (entry.get(k, []) for k in ("wing", "root", "cells"))
    cells=body_feed.partition(name,cells,rated_kg(a)*share[2]/sum(share),DENSITY)
    chambers = fuel_surface.load(name, entry["form"], data) if entry.get("form") else []
    if chambers and cells:
        raise ValueError(f"{name}: a compartment has two definitions")
    # Actual closed rib volumes and their second moments. Only parameter
    # studies without an installed airframe retain the slice approximation.
    panels=wing_cells.build(name,a["plan"],wing,root) if chambers else []
    parts = [[], [], []]
    if panels:
        for p in panels:
            v,c,h=p["volume"],p["center"],p["equivalent"]
            if p["circuit"]==0:parts[1].append((v,c,h))
            else:parts[2].extend(((v,c,h),(v,(-c[0],*c[1:]),h)))
    else:
        for bay in wing:
            parts[1] += slices(ribs, bay)
        for bay in root:
            half = slices(ribs, bay)
            parts[2] += half+[(v, (-c[0], *c[1:]), h) for v, c, h in half]
    parts[0] = [(v, (-c[0], *c[1:]), h) for v, c, h in parts[1]]
    parts[2] += [(8.*math.prod(h), c, h) for _, c, h in cells]
    parts[2] += [(c["volume"], c["center"], c["equivalent"]) for c in chambers]
    side = sum(bay_volume(ribs, b) for b in wing)
    body = sum(8.*math.prod(h) for _, _, h in cells)+2.*sum(bay_volume(ribs, b) for b in root)
    body += sum(c["volume"] for c in chambers)
    volume = [side, side, body]
    if panels:volume=[sum(v for v,_,_ in group) for group in parts]
    tanks, total = [], sum(share)
    for i, rows in enumerate(parts):
        held = sum(v for v, _, _ in rows)
        assert (held > 0.) == (share[i] > 0.), f"{name}: tank {i} has a share without a volume or the reverse"
        centre = [sum(v*c[k] for v, c, _ in rows)/held if held else 0. for k in range(3)]
        # Half size of the box with the same inertia as the full tank.
        half = [math.sqrt(3.*sum(v*((c[k]-centre[k])**2+h[k]**2/3.) for v, c, h in rows)/held) if held else 0.
                for k in range(3)]
        tanks.append(dict(share=share[i]/total, center=[round(v, 6) for v in centre],
                          half=[round(v, 5) for v in half], order=entry["order"][i], volume=volume[i]))
    profile=body_feed.loading(name,cells,usable_kg(a,{"tanks":tanks})*tanks[2]["share"])
    if profile:tanks[2]["fuselage"]=profile
    transfer=[]
    plan=wing_cells.plans().get(name,{})
    hold=body_feed.CONFIG.get(name,{}).get("hold_body")
    if hold:
        kept=sum(c["volume"] for c in chambers if c["name"]==hold)
        if not 0.<kept<volume[2] or not wing or len(set(entry["order"]))!=1:
            raise ValueError(name+": missing retained feed volume")
        tanks[2]["hold"]=kept/volume[2]
    branch=plan.get("wing_branch")
    def subset(rows,capacity,limit,threshold):
        held=sum(p["volume"] for p in rows)
        if not 0.<held<capacity or not 0.<=threshold<=limit*(1.-held/capacity):
            raise ValueError(name+": invalid transfer group")
        own=[sum(p["center"][i]*p["volume"] for p in rows)/held for i in range(3)]
        half=[math.sqrt(sum((3.*(p["center"][i]-own[i])**2+p["equivalent"][i]**2)*p["volume"]
                            for p in rows)/held) for i in range(3)]
        return dict(share=held/capacity,center=own,half=half,limit=limit,threshold=threshold)
    if branch:
        auxiliary=[p for p in panels if p["circuit"]==0 and p["name"] in branch["names"]]
        if {p["name"] for p in auxiliary}!=set(branch["names"]):
            raise ValueError(name+": missing outboard group")
        if "main_limits" in branch:
            # Safe-level switches on both mains of this wing. Use the
            # aircraft's mass rating for its actual fuel, not the density
            # of the servicing chart or the geometric expansion space.
            q=plan["quantity"]
            limits=branch["main_limits"]
            if len(limits)!=len(q["wing_per_side"])-1 or not all(0.<v<1. for v in limits):
                raise ValueError(name+": missing main tank level switch")
            threshold=rated_kg(a)*sum(v*size for v,size in zip(limits,q["wing_per_side"]))/q["us_gallons"]
        else:threshold=branch["transfer_at_kg"]
        aux=subset(auxiliary,volume[1],rated_kg(a)*tanks[1]["share"],threshold)
        x,y,z=aux["center"]
        tanks[1]["branch"]=aux
        tanks[0]["branch"]=dict(aux,center=[-x,y,z])
    sequence=plan.get("sequence")
    reserve=plan.get("overload",[])
    protected=plan.get("feed_priority") or body_feed.CONFIG.get(name,{}).get("feed_priority")
    if protected or reserve:
        if sequence or not wing or root or len(set(entry["order"]))!=1 or (reserve and protected):
            raise ValueError(name+": expected a common set of transfer tanks")
        # Prioritise either just the feed cells or the standard internal
        # load. An optional overload volume receives the last fuel.
        if reserve and not set(reserve)<{c["name"] for c in chambers}:
            raise ValueError(name+": unrecognised overload tank")
        valves=transfers(name,chambers,plan)
        priority=[c["name"] not in reserve if reserve else not exits for c,(exits,_) in zip(chambers,valves)]
        feeds=[c for c,selected in zip(chambers,priority) if selected]
        if any(not exits and not selected for (exits,_),selected in zip(valves,priority)):
            raise ValueError(name+": a feed tank cannot be an overload tank")
        group=subset(feeds,volume[2],rated_kg(a)*tanks[2]["share"],0.)
        group.update(mask=sum(1<<i for i,on in enumerate(priority) if on),overload=bool(reserve))
        tanks[2]["receiver"]=group
    if sequence:
        mask=0
        for j,c in enumerate(chambers):
            if c["name"] in sequence["leading"]:mask|=1<<j
        if mask.bit_count()!=len(sequence["leading"]) or mask.bit_count()>=len(chambers) or root:
            raise ValueError(name+": invalid staged feed")
        valves=transfers(name,chambers,wing_cells.plans()[name])
        for side in (False,True):
            if not any(not exits and bool(mask&(1<<j))==side for j,(exits,_) in enumerate(valves)):
                raise ValueError(name+": each group needs a direct outlet")
        for j,(exits,_) in enumerate(valves):
            if exits&(mask if not mask&(1<<j) else ~mask):
                raise ValueError(name+": check valve bridges independent groups")
        pounds=.45359237
        mass=rated_kg(a)*tanks[2]["share"]
        early=sum(c["volume"] for j,c in enumerate(chambers) if mask&(1<<j))
        center=[sum(c["center"][k]*c["volume"] for j,c in enumerate(chambers) if mask&(1<<j))/early
                for k in range(3)]
        tanks[2]["sequence"]=dict(mask=mask,initial=sequence["initial_lb"]*pounds,
            hold=sequence["reserve_lb"]*pounds,limit=mass,early=mass*early/tanks[2]["volume"],center=center)
    for i,c in enumerate(chambers):
        if c["name"]==entry["feed"] or "ports" not in entry:
            continue
        x,y,z,r,_=entry["ports"][c["name"]]
        transfer.append(["transfer"+str(i+1),c["part"],[x,y,z],[r,round(.97*r,5),r]])
    return dict(wing=wing, root=root, cells=[[*c, w] for c, w in zip(cells, walls(cells))], chambers=chambers,
                transfers=transfer,ports=entry.get("ports",{}),panels=panels,
                volume=[t["volume"] for t in tanks], tanks=tanks, pumps=pumps(ribs, entry, tanks, panels))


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


def pumps(ribs, entry, tanks, panels=()):
    """The box around each pickup, which the feed system lets slosh: carrier, centre, half size."""
    out = [None]*3
    if entry.get("wing"):
        bays=entry["wing"]
        if panels:
            # The boost unit belongs to an inner rib interval. An outer
            # wing must never leave its pump suspended on the root.
            options=[p for p in panels if p["style"]=="rib" and p["circuit"]==0 and p["part"]==4]
            if not options:raise ValueError("no inboard pump bay")
            best=max(options,key=lambda p:p["volume"]/(1.+p["inner"]-ribs[0][0]))
            bays=[dict(bays[best["bay"]],inner_m=best["inner"]+.003,outer_m=best["outer"]-.003)]
        (x, y, z), half = wing_pump(ribs, bays)
        if panels:half=[.955*h for h in half]
        out[:2] = [3, [-x, y, z], half], [4, [x, y, z], half]
    if entry.get("form"):
        out[2] = entry["pickup"]
    elif entry.get("cells"):
        # The collector is the largest cell near the centre of the tank.
        at = tanks[2]["center"][2]
        # Tanks on both sides feed the one on the right. The pump draws from it.
        out[2] = list(max(entry["cells"], key=lambda c: (8*math.prod(c[2])/(1.+(c[1][2]-at)**2), c[1][0])))
    elif entry.get("root"):
        (x, y, z), half = wing_pump(ribs, entry["root"])
        out[2] = [4, [x, y, z], half]
    placed = [r and [r[0], [round(v, 4) for v in r[1]], [math.floor(v*1e4)/1e4 for v in r[2]]] for r in out]
    if entry.get("form"):
        placed[2] = entry["pickup"]
    return placed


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
    return sum(share*load_position(t,share*fill/t["share"],axis)
               for share,t in zip(partial(tanks["tanks"],fill),tanks["tanks"]) if share>0.)


def load_position(tank, fraction, axis=2):
    """Full charge, first donor, simultaneous draw and last collector.
    The initial loading assumption is the automatic sequence from full."""
    mean=tank["center"][axis]
    if "fuselage" in tank and 0.<fraction<1.:
        active=tank["fuselage"]
        weights=body_feed.contents(active,fraction*active["limit"])
        return sum(v*r["center"][axis] for v,r in zip(weights,active["rows"]))/sum(weights)
    s=tank.get("branch") or tank.get("receiver")
    if s and 0.<fraction<1.:
        kg=fraction*s["limit"]
        capacity=s["share"]*s["limit"]
        outside=min(capacity,max(0.,kg-s["threshold"]))
        return mean+(s["center"][axis]-mean)*(outside/kg-s["share"])/(1.-s["share"])
    if "sequence" not in tank or fraction<=0. or fraction>=1.:return mean
    s=tank["sequence"]
    limit=s["limit"]
    fuel=limit*fraction
    first=s["early"]
    used=limit-fuel
    solo=min(first-s["hold"],s["initial"],used)
    early=min(fuel,max(s["hold"],first-solo-.5*(used-solo),fuel-(limit-first)))
    late=(mean*limit-s["center"][axis]*first)/(limit-first)
    return (s["center"][axis]*early+late*(fuel-early))/fuel


def reference_centre(a, tanks, fill=REFERENCE):
    """Centre of the aircraft with its reference fuel, where the gear springs are sized."""
    fuel = fill*a["fuel_capacity_kg"]
    moment = fuel*arm(tanks, fill)
    dry = a["mass_empty_equipped_kg"]
    centre = a["mass_x_m"] if "mass_x_m" in a else empty_centre(a, tanks)[0]
    return (dry*centre+moment)/(dry+fuel)


def partial(tanks, fill):
    """Shares of a part load. Tanks that feed last are filled first."""
    if fill and "hold" in tanks[2]:
        minimum=tanks[2]["share"]*tanks[2]["hold"]
        side=min(tanks[0]["share"],max(0.,fill-minimum)*.5)/fill
        return [side,side,1.-2.*side]
    if fill and "receiver" in tanks[2]:
        # Feed cells stay full as long as the three transfer pumps can
        # supply them. The remaining inventory shares the donor capacity.
        group=tanks[2]["receiver"]
        feed=tanks[2]["share"]*group["share"]
        if group["overload"]:
            donor=min(1.,fill/(1.-tanks[2]["share"]+feed))
        else:donor=max(0.,fill-feed)/(1.-feed)
        side=tanks[1]["share"]*donor/fill
        return [side,side,1.-2.*side]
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
    """Largest excursion from the reference centre, metres. Between feed
    transitions both moment and mass are affine in fill, so their ratio is
    monotone or constant. Sample the transitions, including narrow groups.
    """
    a = {k: v for k, v in a.items() if k != "mass_x_m"}
    reference = reference_centre(a, tanks)
    levels = [0., 1.]
    for order in (3, 2):
        levels.append(sum(t["share"] for t in tanks["tanks"] if t["order"] >= order))
    if "sequence" in tanks["tanks"][2]:
        s=tanks["tanks"][2]["sequence"]
        levels.extend([1.-s["initial"]/s["limit"],s["hold"]/s["limit"],
                       1.-(2.*(s["early"]-s["hold"])-s["initial"])/s["limit"]])
    if "branch" in tanks["tanks"][1]:
        wing=tanks["tanks"][1]
        b=wing["branch"]
        levels.extend(2.*wing["share"]*v for v in
                      (b["threshold"]/b["limit"],b["threshold"]/b["limit"]+b["share"]))
    body=tanks["tanks"][2]
    if "hold" in body:
        minimum=body["share"]*body["hold"]
        levels.extend((minimum,minimum+2.*tanks["tanks"][0]["share"]))
    if "receiver" in body:
        group=body["receiver"]
        levels.append(body["share"]*group["share"]+(1.-body["share"] if group["overload"] else 0.))
    return max(abs(reference_centre(a, tanks, fill)-reference) for fill in levels)


def transfers(name, bodies, plan):
    """Downstream valves per chamber. Paired feeds stay on their own side.
    A common source splits its flow over the receiving check valves. Empty
    outlets identify the chambers that supply the engine collector."""
    if not bodies:
        return []
    if len(bodies)>31:
        raise ValueError(name+": too many fuel transfer nodes")
    def tag(c):
        return c["name"].removesuffix("-L").removesuffix("-R")
    def side(c):
        return c["name"][-1] if c["name"].endswith(("-L","-R")) else ""
    links = []
    for item in bodies:
        if tag(item) in plan.get("feeds",[plan["feed"]]):
            links.append((0,0.))
            continue
        dest, threshold = plan.get("transfer",{}).get(tag(item),(plan["feed"],0.))
        outlets = [j for j,c in enumerate(bodies) if tag(c)==dest and
                   (not side(item) or not side(c) or side(item)==side(c))]
        if not outlets or threshold<0.:
            raise ValueError(f"{name}: missing downstream cell {dest}")
        links.append((sum(1<<i for i in outlets),threshold*.001))
    def visit(i, seen):
        if i in seen:
            raise ValueError(f"{name}: cyclic fuel transfer")
        for j in range(len(bodies)):
            if links[i][0]&(1<<j):
                visit(j,seen|{i})
    for i in range(len(bodies)):
        visit(i,set())
    return links


def source(layouts, val):
    """Generated table for src/installations.cpp."""
    row = lambda v: "{"+", ".join(map(val, v))+"}"
    out = ["// SPDX-License-Identifier: GPL-3.0-or-later",
           "// Generated by tools/aircraft.py from data/fuel-tanks.json.",
           "constexpr FuelCell cells[] = {"]
    where, count, points, faces = {}, 0, 0, 0
    plans=json.loads((DATA/"tank-plans.json").read_text("utf8"))["aircraft"]
    for name, entry in layouts.items():
        where[name] = [count, len(entry["cells"])+len(entry["chambers"])]
        for carrier, centre, half, sides in entry["cells"]:
            out.append(f"    {{{carrier}, {row(centre)}, {row(half)}, {sides}}},")
        count += len(entry["cells"])
        valves=transfers(name,entry["chambers"],plans.get(name,{}))
        for c,(mask,threshold) in zip(entry["chambers"],valves):
            if c["name"] in entry["ports"]:
                x,y,z,r,_=entry["ports"][c["name"]]
                screen=[x,y-.90*r,z]
                radius=.29*r
            else:
                _,(x,y,z),(w,h,d)=entry["pumps"][2]
                screen=[x,y-.991*h,z+.018*d]
                radius=.29*min(.115,w*.39,d*.51,h*.70)
            out.append(f'    {{{c["part"]}, {row(c["center"])}, {row(c["half"])}, 0, {val(c["volume"])}, '
                       f'{points}, {len(c["points"])}, {faces}, {len(c["faces"])}, {json.dumps(c["name"])}, '
                       f'{mask}, {val(threshold)}, {row(screen)}, {val(radius)}}},')
            points += len(c["points"])
            faces += len(c["faces"])
            count += 1
    out += ["};", "// Wing bays: 0 for the tank of each wing, 2 for the part that belongs to the body tank.",
            "constexpr FuelBay bays[] = {"]
    count = 0
    for name, entry in layouts.items():
        ours = [(0, b) for b in entry["wing"]]+[(2, b) for b in entry["root"]]
        where[name] += [count, len(ours)]
        for tank, bay in ours:
            out.append(f"    {{{tank}, {', '.join(val(bay[k]) for k in BAY)}}},")
        count += len(ours)
    out+=["};","constexpr WetPanel wet_panels[] = {"]
    count=0
    for name,entry in layouts.items():
        where[name]+=[count,len(entry["panels"])]
        for p in entry["panels"]:
            fields=", ".join(val(p[k]) for k in ("inner","outer","front","back"))
            group=plans.get(name,{}).get("wing_branch",{}).get("names",[])
            extra=", true" if p["circuit"]==0 and p["name"] in group else ""
            out.append(f'    {{{p["bay"]}, {p["circuit"]}, {fields}, WetPanel::{p["style"]}, '
                       f'{{{p["part"]}, {row(p["center"])}, {row(p["half"])}, 0, {val(p["volume"])}, '
                       f'{points}, {len(p["points"])}, {faces}, {len(p["faces"])}, {json.dumps(p["name"])}}}{extra}}},')
            points+=len(p["points"])
            faces+=len(p["faces"])
            count+=1
    out += ["};", "constexpr FuelTanks layouts[] = {"]
    for name, entry in layouts.items():
        tanks = []
        for t, pump in zip(entry["tanks"], entry["pumps"]):
            _, at, size = pump or [0, [0., 0., 0.], [0., 0., 0.]]
            held=f", {t['hold']:.16g}" if "hold" in t else ""
            tanks.append(f"{{{t['share']:.16g}, {row(t['center'])}, {row(t['half'])}, {t['order']}, {row(at)}, {row(size)}, {val(t['volume'])}{held}}}")
        out.append(f'    {{"{name}", {{{{')
        out += [f"        {t}," for t in tanks]
        schedule=""
        if "sequence" in entry["tanks"][2]:
            seq=entry["tanks"][2]["sequence"]
            schedule=', {'+', '.join((str(seq["mask"]),val(seq["initial"]),val(seq["hold"])))+'}'
        wing=entry["tanks"][1].get("branch")
        body=entry["tanks"][2].get("receiver")
        if wing or body:
            if not schedule:schedule=", {}"
            for aux in (wing,body):
                if aux:
                    fields=[val(aux["share"]),val(aux["threshold"]),row(aux["center"]),row(aux["half"])]
                    if "mask" in aux:fields+=[str(aux["mask"]),str(aux["overload"]).lower()]
                    schedule+=', {'+', '.join(fields)+'}'
                elif body:schedule+=", {}"
        out.append(f'    }}}}, {", ".join(map(str, where[name]))}{schedule}}},')
    return "\n".join([*out, "};", ""])


def wall_source(layouts):
    """Fixed point geometry is local to the simulation translation unit."""
    out = ["// SPDX-License-Identifier: GPL-3.0-or-later",
           "// Generated by tools/aircraft.py from data/tank-forms. Local triangle indices."]
    for kind, decl in (("points", "FuelVertex wet_points"), ("faces", "FuelTriangle wet_faces")):
        out.append(f"constexpr {decl}[] = {{")
        for members in ("chambers","panels"):
          for key, entry in layouts.items():
            for chamber in entry[members]:
                out.append(f'    // {key} {chamber["name"]}')
                values = chamber[kind]
                for i in range(0, len(values), 8):
                    rows = values[i:i+8]
                    if kind == "points":
                        rows = [[round(v*fuel_surface.SCALE) for v in p] for p in rows]
                    out.append("    "+"".join("{%d,%d,%d}," % tuple(r) for r in rows))
        out.append("};")
    return "\n".join([*out, ""])
