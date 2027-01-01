# SPDX-License-Identifier: GPL-3.0-or-later
"""Build attachment and power paths for physically installed aircraft equipment.

Only installation coordinates in data/installations.json are authored as
boxes. Bolt patterns and the reaction forces they can transmit belong to
the installation. Catalogue and renderer use the same four support points.
"""
from pathlib import Path
import json
import math
import fuel_surface
import fuel_tanks

ROOT = Path(__file__).resolve().parents[1]
DRIVES = json.loads((ROOT/"data/equipment-drives.json").read_text("utf8"))["aircraft"]
MODELS = {p.stem for p in (ROOT/"native/components/known/aircraft").glob("*.json")}
# Rigid reservoirs installed on the aft face of a main-well bulkhead.
# The measured stowed and swept wheels must clear the fittings.
WELL_MOUNTS = {("B737-800",name) for name in ("hydraulic1","hydraulic2")}
# Effective installed density and plausible lower/upper mass for an accessory.
# Includes housing and mounting pad. Mechanical equivalents, not catalog weights.
MATERIAL = {
    "battery": (1320., 8., 59.), "power": (355., 2., 48.),
    "generator": (1710., 7., 68.), "hydraulic": (1080., 2., 46.),
    "radar": (285., 11., 180.), "irst": (588., 4., 43.), "tank": (1340., 1.2, 28.),
    "transfer": (1540., .24, 7.8),
}


def drive_map(model, spec):
    special = DRIVES.get(model)
    if special:
        sources, buses = special["generators"], special["buses"]
        if len(buses) != len(sources) or not all(b in (0,1) for b in buses):
            raise ValueError(model+": invalid electrical branches")
    else:
        sources = [[i] for i in range(spec["engine_count"])]
        buses = [i%2 for i in range(len(sources))]
    return {f"generator{i+1}": (s,b) for i, (s,b) in enumerate(zip(sources,buses))}


def mount(spec, row, sources, bus, model=None):
    key, carrier, center, half = row
    kind = key.rstrip("0123456789").removeprefix("weather_")
    density, light, heavy = MATERIAL[kind]
    drives = DRIVES.get(model,{})
    # The radar backplate, tray, or engine accessory pad defines a local
    # normal. On a pod, load goes inward towards the engine, not into a wing
    # skin which may be metres above the generator.
    axis, side = (2,1) if kind == "radar" else (1,-1)
    if (model,key) in WELL_MOUNTS:
        axis,side = 2,-1
    scale = list(half)
    origin = list(center)
    if kind == "generator" and len(sources) == 1:
        z,x,y = spec["engines"][sources[0]]["point"]
        delta = (x-center[0], y-center[1])
        axis = int(abs(delta[1]) >= abs(delta[0]))
        side = 1 if delta[axis] >= 0 else -1
    if kind == "tank":
        # Only the pump and screen are dry hardware. A wing pickup zone
        # can be metres long, even though the pump is palm-sized.
        x = -.53*math.copysign(1.,center[0]) if key!="tank3" else 0.
        r = min(.115, half[0]*.39, half[2]*.51, half[1]*.70)
        origin = [center[0]+x*half[0],center[1]-.94*half[1]+r*.48,center[2]+.018*half[2]]
        scale = [r, r*.48, r]
    volume = 8.*math.prod(scale)
    if kind in ("generator","radar","hydraulic","tank","transfer"):
        volume *= math.pi/4.
    mass = round(max(light,min(heavy,density*volume)),2)
    # Double the service load on a four-foot tray. Size a steel shank
    # for a fitted shear stress of 125 MPa and allow room for its thread.
    radius = math.sqrt(2.*mass*9.80665*spec["limit_g"]/(4.*math.pi*125.e6))
    bolt = min(max(.004, round(radius*2400.)*.001), .35*min(scale))
    u,v = (axis+1)%3,(axis+2)%3
    feet = []
    for left,front in ((-1,-1),(-1,1),(1,1),(1,-1)):
        at = origin.copy()
        at[axis] += side*scale[axis]*(1. if (model,key) in WELL_MOUNTS else .93)
        pattern = .42 if kind=="irst" else .58 if kind in ("radar","tank","transfer") else .7
        at[u] += left*scale[u]*pattern
        at[v] += front*scale[v]*pattern
        feet.append([round(a,5) for a in at])
    info = dict(mass_kg=mass, bolt_m=round(bolt,6), axis=axis, side=side, feet=feet,
                engines=sources, bus=bus)
    if kind=="transfer":
        info["chamber"]=int(key[8:])-1
    if kind=="battery":
        pack = int(key[7:] or "1")
        info["ah"] = drives.get("battery_ah",[11])[pack-1]
        info["service"] = ("apu" if drives.get("apu_battery")==pack else
                           "standby" if drives.get("standby") and pack==2 else
                           "silver_zinc" if drives.get("silver_zinc") else "main")
    if kind=="generator":
        index = int(key[9:])-1
        # A separate AC machine cannot supply a DC bus directly. On
        # rectified systems limit the modelled subset to its feeder rating.
        info["dc_ampere"] = drives["dc_ampere"][index] if "dc_ampere" in drives else 148.
    return info


def wet_mount(layout, tag, info, center):
    """Carry each stand-off through one wet interval to the real wall.

    In a tapered wing the inboard foot need not have the same length as
    the outboard one. A paired bladder can have dry space above its sump.
    A fuel connection is never taken through the next interval.
    """
    wing=tag in ("tank1","tank2")
    options=(p for p in layout["panels"] if not p["circuit"] and p["part"]==4) if wing else layout["chambers"]
    feet=info["feet"]
    x,_,z=(sum(coords)/len(coords) for coords in zip(*feet))
    probe=[x,center[1],z]
    def project(p):
        return [abs(p[0]),p[1],p[2]] if wing else p
    for cell in options:
        band=fuel_surface.column(cell,project(probe))
        if not band:continue
        sides=[fuel_surface.column(cell,project(p)) for p in feet]
        if not all(sides):continue
        info["sockets"]=[[p[0],round(s[0],6),p[2]] for p,s in zip(feet,sides)]
        info["union"]=[round(x,6),round(band[1],6),round(z,6)]
        info["sump"]=[round(x,6),round(band[0],6),round(z,6)]
        info["wet_cell"]=cell["name"]
        if tag.startswith("transfer") and layout["chambers"][info["chamber"]]["name"]!=cell["name"]:
            raise ValueError(tag+": mounted in a neighbouring cell")
        return
    raise ValueError(tag+": the bearing plate does not span a continuous wet section")


def build(fleet, installations):
    table = {}
    tanks=json.loads((ROOT/"data/fuel-tanks.json").read_text("utf8"))["aircraft"]
    for key in sorted(MODELS):
        spec, rows = fleet[key], installations[key]
        drives = drive_map(key,spec)
        units = {row[0] for row in rows}
        if {k for k in units if k.startswith("generator")} != drives.keys():
            raise ValueError(key+": generator and shaft counts disagree")
        if not {"battery","power","hydraulic1","hydraulic2"} <= units:
            raise ValueError(key+": missing supply branch")
        packs = DRIVES.get(key,{}).get("battery_ah",[11])
        if not 1<=len(packs)<=3 or min(packs)<=0. or (
                {name for name in units if name.startswith("battery")} !=
                {"battery"+(str(i+1) if i else "") for i in range(len(packs))}):
            raise ValueError(key+": check the installed battery branches")
        for name,(sources,_) in drives.items():
            row = next(r for r in rows if r[0] == name)
            if not sources or not all(0 <= s < spec["engine_count"] for s in sources):
                raise ValueError(key+" "+name+": no source")
            if len(sources) == 1:
                s = sources[0]
                if row[1] != (s+7 if s < 2 else s+14):
                    raise ValueError(key+" "+name+": generator detached from its source")
        table[key] = {r[0]:mount(spec,r,*drives.get(r[0],([], -1)),model=key) for r in rows}
        layout=fuel_tanks.layout(key,spec,tanks[key])
        bodies=layout["chambers"]
        for tag,_,at,_ in rows:
            if tag.startswith(("transfer","tank")):
                wet_mount(layout,tag,table[key][tag],at)
            if tag.startswith("transfer"):
                info=table[key][tag]
                vessel=bodies[info["chamber"]]["name"]
                port=tanks[key]["ports"][vessel]
                if at!=port[:3] or not port[4]>at[1]+port[3]:
                    raise ValueError(key+" "+vessel+": broken pickup or quantity probe")
                info["probe_m"]=round(port[4]-at[1],6)
    return table


def text(table):
    rows = []
    for key, units in table.items():
        records = [f'    "{name}": '+json.dumps(data, separators=(",", ":")) for name,data in units.items()]
        rows.append(f'  "{key}": {{\n'+",\n".join(records)+"\n  }")
    return "{\n"+",\n".join(rows)+"\n}\n"


def cpp(unit, val):
    feet = ", ".join("{"+", ".join(map(val,p))+"}" for p in unit["feet"])
    mask = sum(1 << i for i in unit["engines"])
    row=[val(unit["mass_kg"]),val(unit["bolt_m"]),"{{"+feet+"}}",str(mask),str(unit["bus"]),
                            val(unit.get("dc_ampere",0.)),val(unit.get("ah",0.)),
                            "BatteryService::"+unit.get("service","main"),str(unit.get("chamber",-1))]
    if "sockets" in unit:
        point=lambda p:"{"+", ".join(map(val,p))+"}"
        row.extend(["{{"+", ".join(point(p) for p in unit["sockets"])+"}}",
                    point(unit["union"]),point(unit["sump"])])
    return ", "+", ".join(row)
