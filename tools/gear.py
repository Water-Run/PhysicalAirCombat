# SPDX-License-Identifier: GPL-3.0-or-later
"""Compile data/gear/<ID>.json into the C++ landing-gear table.

Schema, in body axes (right / up / aft, metres, origin at the reference
mass centre) with angles in degrees:
  id       airframe id, equal to the file stem and listed in data/fleet.json
  reference_compression_m   optional equivalent tyre and strut compression
           at empty mass plus 75% internal fuel (used by tools/aircraft.py)
  wheel_plane_slope   optional rise per metre aft for a nose-high
           tricycle. This checks the fitted axles against a common plane.
  legs     3 to 7 entries. Existing three-contact models keep their layout.
  support  optional per-leg static share, spring_share, brake, mount,
           steer_deg, crosswind_deg, clearance_m and dry mass_share.
           caster_trail_m > 0 means a trailing free caster. The steering
           angle then limits caster travel and is not driven by the pedals.
           A four-leg centreline installation can instead supply one
           center_to_main_load_ratio for all four legs.
  wheel    radius, width, count (1, 2 or 4 side by side; spacing is the lateral
           distance within each pair, centre_spacing is the centre-to-centre
           separation across the strut for rows with four tyres), axles (1-3; further
           axles sit axle_spacing aft of the first)
  pivot    trunnion position
  axle     centre of the first axle at full extension; y must equal
           -contact_m[0] + radius + z * wheel_plane_slope + clearance_m
  clearance_m  optional height of the wheel above the common plane at full
           extension, for a leg with less static travel than the main legs.
           Written by tools/strut_travel.py from the stroke under oleo or
           strut_stroke_m in data/fleet.json
  oleo     optional pressure and usable piston travel. tyre_bar is
           gauge pressure in bar. stroke_m is mechanical travel before
           contact with the end buffer, excluding radial tyre deflection.
           All legs in a fitted set need per-tyre reactions.
  bogie    optional longitudinal carrier. journal_height_m is above
           the axle group centre; pitch_deg is relative to the folding leg.
           Positive trail_deg lowers the rear axle in the unloaded position.
  retract  pitch_deg > 0 swings the hanging wheel forward (about +X),
           roll_deg > 0 toward +x (about +Z), roll_sine_deg adds
           sin(pi * folded), swivel_deg turns a main wheel about the
           vertical axis while it retracts, shorten_m shortens the strut.
           A telescoping extension uses extend_m with zero shorten_m.
           draw_lead ends the draw-up earlier, as a part of the folding.
           leaf_start sets the travel at which the inboard linkage
           unlocks, after the outside door starts to clear the seal.
           swivel_start and swivel_end bound the part of the folding in
           which the wheel turns, .08 to .82 unless given.
           swing_m sets the wheel that far outboard of an upright strut,
           so it circles the strut as it swivels. The model and its checks
           use it. The flight model leaves out the shift of the wheel mass,
           about 4 mm of centre of gravity on the F-15C.
  door     one hinged door: hinge is the hinge-line midpoint, the plate
           extends along x toward -sign(angle_deg), and angle_deg is the
           signed rotation about +Z
  leaves   extra doors labelled "inner leaf" (plate extends toward the node
           side) or "forward leaf" (toward -side); angle_deg is an unsigned
           magnitude, shared by every leaf of one leg

--check fails when src/aircraft/gear.inc is stale; --src and --out redirect
the input directory and the generated file for experiments.
"""
import argparse
import json
import math
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FLEET = ROOT / "data" / "fleet.json"
SOURCE = ROOT / "data" / "gear"
TARGET = ROOT / "src" / "aircraft" / "gear.inc"
LEAVES = ("inner leaf", "forward leaf")
LEGS = 7


def fail(source, message):
    raise SystemExit(f"{source.name}: {message}")


def fields(source, data, name, allowed):
    if not isinstance(data, dict):
        fail(source, f"{name} must be an object")
    unknown = sorted(set(data) - set(allowed))
    if unknown:
        fail(source, f"{name} has unknown keys {unknown}")


def number(source, value, name, low, high):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        fail(source, f"{name} must be a number")
    if not math.isfinite(value):
        fail(source, f"{name} must be finite")
    if not low <= value <= high:
        fail(source, f"{name}={value} is outside [{low}, {high}]")
    return float(value)


def vector(source, value, name):
    if not isinstance(value, list) or len(value) != 3:
        fail(source, f"{name} must be [x, y, z]")
    return [number(source, v, name, -1.e4, 1.e4) for v in value]


def choice(source, value, name, options):
    if isinstance(value, bool) or not isinstance(value, int) or value not in options:
        fail(source, f"{name} must be one of {list(options)}")
    return value


def radians(degrees):
    return degrees * (math.pi / 180.)


BRAKES = {"NONE": -1, "LEFT": 0, "RIGHT": 1}
MOUNTS = ("keel", "nose", "tail", "wingL", "wingR")


def support(source, name, spec):
    fields(source, spec, name, ("share", "spring_share", "mass_share", "steer_deg",
                                "crosswind_deg", "brake", "mount", "clearance_m", "caster_trail_m"))
    share = number(source, spec.get("share"), name + ".share", 0., 1.)
    spring = number(source, spec.get("spring_share", share), name + ".spring_share", .00001, 1.)
    brake, mount = spec.get("brake"), spec.get("mount")
    if brake not in tuple(BRAKES) or mount not in MOUNTS:
        fail(source, f"{name} requires a brake group and a structural mount")
    mass = number(source, spec["mass_share"], name + ".mass_share", .00001, .1) if "mass_share" in spec else None
    caster = number(source, spec.get("caster_trail_m", 0.), name + ".caster_trail_m", 0., 1.0)
    if caster and (not spec.get("steer_deg") or spec.get("crosswind_deg")):
        fail(source, f"{name} requires a caster limit without powered crosswind steering")
    return dict(share=share, spring_share=spring, mass_share=mass, brake=brake, mount=mount, caster_trail_m=caster,
                steer_deg=number(source, spec.get("steer_deg", 0.), name + ".steer_deg", 0., 90.),
                crosswind_deg=number(source, spec.get("crosswind_deg", 0.), name + ".crosswind_deg", 0., 90.),
                clearance_m=number(source, spec.get("clearance_m", 0.), name + ".clearance_m", 0., 5.))


def station(record):
    w = record["wheel"]
    return record["axle"][2] + .5 * (w["axles"] - 1) * w["axle_spacing"]


def bearings(source, gear, legs):
    """Resolve static reference loads without constraining the moving CG."""
    if "center_to_main_load_ratio" in gear:
        if len(legs) != 4 or any(row["support"] for row in legs):
            fail(source, "centre/main ratio requires nose, left, right and centre without explicit shares")
        ratio = number(source, gear["center_to_main_load_ratio"], "center_to_main_load_ratio", .01, 4.)
        nose, left, right, middle = legs
        if nose["axle"][0] or middle["axle"][0] or station(nose) >= 0. or station(left) <= 0.:
            fail(source, "expected a forward nose and a symmetric rear group")
        # Only use the centre/main ratio from the same reference condition.
        # The front gear is a reaction to the moment about the design CG.
        aft = (2. * station(left) + ratio * station(middle)) / (2. + ratio)
        front = aft / (aft - station(nose))
        main = (1. - front) / (2. + ratio)
        for record, share, mount, brake in ((nose, front, "nose", "NONE"), (left, main, "wingL", "LEFT"),
                                            (right, main, "wingR", "RIGHT"), (middle, ratio * main, "keel", "NONE")):
            record["support"] = support(source, mount, dict(share=share, mount=mount, brake=brake,
                                                           steer_deg=31. if record is nose else 0.))
    if not any(row["support"] for row in legs):
        return
    if not all(row["support"] for row in legs):
        fail(source, "independent tyre reactions require support on every leg")
    if abs(sum(row["support"]["share"] for row in legs) - 1.) > 1.e-6:
        fail(source, "static leg shares must total one")
    # Approximate installed hardware by the projected area of the wheels
    # when no measured dry mass fraction is available. Preserve the prior
    # total gear allowance and take it out of the basic airframe only once.
    def weight(row):
        w = row["wheel"]
        return w["count"] * w["axles"] * w["radius"] * w["width"]
    area = sum(weight(row) for row in legs)
    for row in legs:
        fit = row["support"]
        if fit["mass_share"] is None:
            fit["mass_share"] = .047 * weight(row) / area


def tyre_contacts(legs):
    """Leg, axle and tyre order matches the native gear table."""
    for i, leg in enumerate(legs):
        w, fit = leg["wheel"], leg["support"]
        x, y, z = leg["axle"]
        n = w["count"]
        for row in range(w["axles"]):
            for k in range(n):
                lateral = (k - .5 * (n - 1)) * w["spacing"]
                if n == 4:
                    lateral = (-1 if k < 2 else 1) * (.5*w["centre_spacing"] + (w["spacing"] if k in (0, 3) else 0.))
                point = (z + row*w["axle_spacing"], x + lateral, y - w["radius"])
                yield (f"Leg{i+1}-Axle{row+1}-Tyre{k+1}", point, fit["spring_share"] / (n*w["axles"]),
                       fit["steer_deg"] + fit["crosswind_deg"], fit["brake"])


def leg(source, name, data, height):
    fields(source, data, name, ("wheel", "pivot", "axle", "retract", "door", "leaves", "upright_link", "bogie", "support", "oleo", "clearance_m"))
    support_data = support(source, name + ".support", data["support"]) if "support" in data else None
    raised = number(source, data.get("clearance_m", 0.), name + ".clearance_m", -.3, 1.)
    clearance = raised + (support_data["clearance_m"] if support_data else 0.)
    w = data.get("wheel")
    fields(source, w, f"{name}.wheel",
           ("radius", "width", "count", "spacing", "centre_spacing", "axles", "axle_spacing"))
    radius = number(source, w.get("radius"), f"{name}.wheel.radius", .05, 1.5)
    width = number(source, w.get("width"), f"{name}.wheel.width", .05, 1.5)
    count = choice(source, w.get("count"), f"{name}.wheel.count", (1, 2, 4))
    spacing = number(source, w.get("spacing"), f"{name}.wheel.spacing", 0, 3)
    centre = number(source, w.get("centre_spacing",spacing), f"{name}.wheel.centre_spacing", 0, 3)
    if ("centre_spacing" in w and count!=4) or (count==4 and centre<=width):
        fail(source, f"{name}.wheel.centre_spacing must clear the two middle tyres of a four-wheel row")
    axles = choice(source, w.get("axles"), f"{name}.wheel.axles", (1, 2, 3))
    axle_spacing = number(source, w.get("axle_spacing"), f"{name}.wheel.axle_spacing", 0, 3)
    if count > 1 and spacing <= width:
        fail(source, f"{name}.wheel.spacing must exceed the tyre width")
    if count == 4 and axles != 1:
        fail(source, f"{name}.wheel.count 4 describes one transverse axle")
    if (count == 1) != (spacing == 0):
        fail(source, f"{name}.wheel.spacing must be 0 for a single wheel")
    if (axles == 1) != (axle_spacing == 0):
        fail(source, f"{name}.wheel.axle_spacing must be 0 for a single axle")
    pivot = vector(source, data.get("pivot"), f"{name}.pivot")
    axle = vector(source, data.get("axle"), f"{name}.axle")
    if abs(axle[1] + height - radius - clearance) > 1.e-3:
        fail(source, f"{name}.axle y={axle[1]} must equal wheel plane + radius + clearance "
                     f"= {radius + clearance - height:.4f}")
    # A parallel-link fork holds its axle upright as the strut folds.
    link = vector(source, data.get("upright_link", [0,0,0]), f"{name}.upright_link")
    extension = pivot[1] - axle[1] + link[1]
    if extension <= 0:
        fail(source, f"{name}.axle must sit below the pivot")
    carrier=None
    if "bogie" in data:
        b=data["bogie"]
        fields(source,b,f"{name}.bogie",("journal_height_m","pitch_deg","pitch_start","pitch_end","trail_deg"))
        if count!=2 or axles not in (2,3) or axle_spacing<=2.*radius or any(link):
            fail(source,f"{name}.bogie requires two or three separated twin axles and a free hinge")
        carrier={
            "trail_deg": number(source,b.get("trail_deg",0.),f"{name}.bogie.trail_deg",-45.,45.),
            "journal_height_m": number(source,b.get("journal_height_m"),f"{name}.bogie.journal_height_m",0.,extension*.4),
            "pitch_deg": number(source,b.get("pitch_deg"),f"{name}.bogie.pitch_deg",-180.,180.),
            "pitch_start": number(source,b.get("pitch_start"),f"{name}.bogie.pitch_start",0.,.9),
            "pitch_end": number(source,b.get("pitch_end"),f"{name}.bogie.pitch_end",.1,1.)}
        if carrier["pitch_start"]>=carrier["pitch_end"]:
            fail(source,f"{name}.bogie hinge needs positive travel")
        extension-=carrier["journal_height_m"]
    r = data.get("retract")
    fields(source, r, f"{name}.retract",
           ("pitch_deg", "roll_deg", "roll_sine_deg", "swivel_deg", "shorten_m", "extend_m",
            "pitch_sine_deg", "roll_start", "leaf_start", "draw_lead", "swing_m",
            "swivel_start", "swivel_end"))
    turn = [number(source, r.get(k, v), f"{name}.retract.{k}", 0, 1) for k, v in (("swivel_start", .08), ("swivel_end", .82))]
    if turn[1] - turn[0] < .2:
        fail(source, f"{name}.retract turns the wheel too quickly")
    number(source, r.get("swing_m", 0.), f"{name}.retract.swing_m", 0, .6)
    pitch = number(source, r.get("pitch_deg"), f"{name}.retract.pitch_deg", -180, 180)
    roll = number(source, r.get("roll_deg"), f"{name}.retract.roll_deg", -180, 180)
    roll_sine = number(source, r.get("roll_sine_deg"), f"{name}.retract.roll_sine_deg",
                       -90, 90)
    pitch_sine = number(source, r.get("pitch_sine_deg", 0.), f"{name}.retract.pitch_sine_deg", -45, 45)
    roll_start = number(source, r.get("roll_start", 0.), f"{name}.retract.roll_start", 0, .9)
    leaf_start = number(source, r.get("leaf_start", 0.), f"{name}.retract.leaf_start", 0, .09)
    draw_lead = number(source, r.get("draw_lead", 0.), f"{name}.retract.draw_lead", 0, .6)
    swivel = number(source, r.get("swivel_deg"), f"{name}.retract.swivel_deg", -180, 180)
    if carrier and swivel:
        fail(source,f"{name}.bogie pitch and swivel cannot share an axis")
    shorten = number(source, r.get("shorten_m"), f"{name}.retract.shorten_m",
                     0, extension * .54)
    extend = number(source, r.get("extend_m",0.), f"{name}.retract.extend_m", 0, extension * .54)
    if extend and shorten:
        fail(source, f"{name}.retract cannot shorten and extend at the same time")
    shorten -= extend
    door = None
    if "door" in data:
        d = data["door"]
        fields(source, d, f"{name}.door", ("hinge", "width", "length", "angle_deg", "slides_m"))
        door = {"hinge": vector(source, d.get("hinge"), f"{name}.door.hinge"),
                "width": number(source, d.get("width"), f"{name}.door.width", .05, 8),
                "length": number(source, d.get("length"), f"{name}.door.length", .05, 12),
                "angle_deg": number(source, d.get("angle_deg"),
                                    f"{name}.door.angle_deg", -180, 180)}
        if door["angle_deg"] == 0:
            fail(source, f"{name}.door.angle_deg must not be 0")
        if "slides_m" in d:
            moves=d["slides_m"]
            if not isinstance(moves,list) or not 1<=len(moves)<=2:
                fail(source, f"{name}.door.slides_m needs one or two guide strokes")
            door["slides_m"]=[number(source,v,f"{name}.door.slides_m",-12.,12.) for v in moves]
            if any(abs(v)<door["length"]/len(moves) for v in moves):
                fail(source, f"{name}.door.slides_m does not clear the opening")
    items = data.get("leaves", [])
    if not isinstance(items, list):
        fail(source, f"{name}.leaves must be a list")
    leaves = []
    for k, leaf in enumerate(items):
        tag = f"{name}.leaves[{k}]"
        fields(source, leaf, tag, ("label", "hinge", "width", "length", "angle_deg"))
        if leaf.get("label") not in LEAVES:
            fail(source, f"{tag}.label must be one of {list(LEAVES)}")
        angle = number(source, leaf.get("angle_deg"), f"{tag}.angle_deg", 0, 180)
        if angle == 0 or (leaves and angle != leaves[0]["angle_deg"]):
            fail(source, f"{tag}.angle_deg must be non-zero and shared by the leg's leaves")
        leaves.append({"label": leaf["label"],
                       "hinge": vector(source, leaf.get("hinge"), f"{tag}.hinge"),
                       "width": number(source, leaf.get("width"), f"{tag}.width", .05, 8),
                       "length": number(source, leaf.get("length"), f"{tag}.length", .05, 12),
                       "angle_deg": angle})
    oleo = None
    if "oleo" in data:
        damping=data["oleo"]
        length=extension-(carrier or {}).get("journal_height_m",0.)
        fields(source,damping,f"{name}.oleo",("stroke_m","tyre_bar"))
        oleo={"stroke_m":number(source,damping.get("stroke_m"),f"{name}.oleo.stroke_m",.02,length*.45),
              "tyre_bar":number(source,damping.get("tyre_bar"),f"{name}.oleo.tyre_bar",1.,30.)}
    record = {"wheel": {"radius": radius, "width": width, "count": count,
                        "spacing": spacing, "axles": axles, "axle_spacing": axle_spacing,
                        "centre_spacing": centre},
              "pivot": pivot, "axle": axle, "upright_link":link,
              "retract": {"pitch_deg": pitch, "roll_deg": roll, "roll_sine_deg": roll_sine,
                          "swivel_deg": swivel, "shorten_m": shorten,
                          "pitch_sine_deg":pitch_sine, "roll_start":roll_start, "leaf_start":leaf_start, "draw_lead":draw_lead, "turn":turn},
              "door": door, "leaves": leaves, "bogie":carrier, "support":support_data, "oleo":oleo, "clearance_m":raised}
    row = pivot + [radians(pitch), radians(roll), radians(roll_sine), radians(swivel),
                   shorten, radians(door["angle_deg"] if door else 0.),
                   radians(leaves[0]["angle_deg"] if leaves else 0.), radius] + link
    if leaf_start and not leaves:
        fail(source, f"{name}: no inboard leaf for staggered opening")
    return record, row + [radians(pitch_sine), roll_start] + ([leaf_start, draw_lead] if draw_lead else [leaf_start] if leaf_start else [])


def mirrored(record, flip):
    """The left leg reflected into the right half, or the right leg as it stands."""
    s = -1. if flip else 1.

    def point(v):
        return [v[0] * s, v[1], v[2]]

    r, door = record["retract"], record["door"]
    return {"wheel": record["wheel"], "bogie":record["bogie"], "oleo":record["oleo"], "clearance_m":record["clearance_m"], "pivot": point(record["pivot"]),
            "axle": point(record["axle"]), "upright_link":point(record["upright_link"]),
            "retract": {**r, "roll_deg": r["roll_deg"] * s,
                        "roll_sine_deg": r["roll_sine_deg"] * s,
                        "swivel_deg": r["swivel_deg"] * s},
            "door": None if door is None else {**door, "hinge": point(door["hinge"]),
                                               "angle_deg": door["angle_deg"] * s},
            "leaves": [{**leaf, "hinge": point(leaf["hinge"])} for leaf in record["leaves"]]}


def load(path, fleet, *, with_records=False):
    try:
        data = json.loads(path.read_text("utf-8"))
    except (OSError, ValueError) as error:
        fail(path, str(error))
    fields(path, data, "root", ("id", "legs", "reference_compression_m", "center_to_main_load_ratio", "wheel_plane_slope"))
    name = data.get("id")
    if name != path.stem or not re.fullmatch(r"[A-Za-z0-9._-]+", str(name)):
        fail(path, f"id {name!r} does not match the file name")
    if name not in fleet:
        fail(path, "id is not listed in data/fleet.json")
    contact = fleet[name].get("contact_m")
    if not isinstance(contact, list) or not contact:
        fail(path, "data/fleet.json has no contact_m for this airframe")
    height = number(path, contact[0], "contact_m[0]", 0, 20)
    if "reference_compression_m" in data:
        number(path, data["reference_compression_m"], "reference_compression_m", .001, height*.5)
    legs = data.get("legs")
    if not isinstance(legs, list) or not 3 <= len(legs) <= LEGS:
        fail(path, f"legs must hold 3 to {LEGS} entries")
    slope=number(path,data.get("wheel_plane_slope",0.),"wheel_plane_slope",-.3,.3)
    if slope and (len(legs)!=3 or any(not isinstance(item,dict) or not item.get("support") for item in legs)):
        fail(path,"a non-level footprint requires a detailed tricycle")
    records, rows = [], []
    for index, item in enumerate(legs):
        z=vector(path,item.get("axle"),f"legs[{index}].axle")[2] if slope else 0.
        record, row = leg(path, f"legs[{index}]", item, height-slope*z)
        records.append(record)
        rows.append(row)
    tandem = len(records)>=4 and all(r["support"] and r["support"]["crosswind_deg"]>0. for r in records[:4])
    if tandem:
        # The two sides can fold in opposite longitudinal directions.
        # Only their deployed footprints have to reflect across the datum.
        pairs=[(0,3),(1,2)] + ([(4,5)] if len(records)==6 else [])
        for a,b in pairs:
            left,right=mirrored(records[a],True),mirrored(records[b],False)
            if any(left[k]!=right[k] for k in ("wheel","axle")):
                fail(path, f"tyre footprints of legs {a} and {b} are not mirrored")
    else:
        for a,b in ([(1,2),(3,4),(5,6)] if len(records)==7 else [(1,2)]):
            if mirrored(records[a], True) != mirrored(records[b], False):
                fail(path, f"legs {a} and {b} must be mirror images about the centre plane")
    bearings(path, data, records)
    if any(row["oleo"] for row in records):
        if not all(row["oleo"] for row in records):
            fail(path, "every tyre needs a registered pressure and strut when oleos are present")
        if not records[0]["support"] and (len(records)!=3 or
                any(r["bogie"] or r["wheel"]["axles"]!=1 for r in records)):
            fail(path, "aggregate struts require an ordinary three-leg layout")
        reference=data.get("reference_compression_m",.112)
        for row in records:
            if not (row["support"] and row["support"]["clearance_m"]) and row["oleo"]["stroke_m"]<=.9*(reference-row["clearance_m"]):
                fail(path, "static compression leaves no oleo stroke")
    return list(zip(rows,records)) if with_records else rows


def fmt(values):
    return ", ".join(repr(v) for v in values)


def generate(source):
    if not source.is_dir():
        raise SystemExit(f"{source}: no such directory")
    fleet = json.loads(FLEET.read_text("utf-8"))
    out = ["// SPDX-License-Identifier: GPL-3.0-or-later",
           "// Generated by tools/gear.py from data/gear/*.json. Do not edit.",
           "// Landing gear per airframe: trunnion position, wheel radius and signed",
           "// retraction angles in radians. Body axes are right / up / aft; positive",
           "// pitch swings the hanging wheel forward, positive roll toward +x.",
           "// Detailed installations map one ground reaction per physical tyre.",
           "enum class GearMount {keel,nose,tail,wingL,wingR};",
           "struct GearSupport {",
           "    double share{},spring_share{},mass_share{},steer{},crosswind{},clearance{};",
           "    int brake=-1; // 0 left, 1 right, -1 unbraked",
           "    GearMount mount=GearMount::keel;",
           "    double caster_trail{};",
           "    bool active() const {return spring_share>0.;}",
           "};",
           "struct GearLegData {",
           "    Vec pivot;",
           "    double pitch,roll,roll_sine,swivel,shorten,door,leaves,radius;",
           "    Vec upright_link{};",
           "    double pitch_sine=0.,roll_start=0.,leaf_start=0.,draw_lead=0.;",
           "    Vec axle{};",
           "    double width{},spacing{};",
           "    int transverse_count{};",
           "    double centre_spacing{};",
           "    int axles=1;",
           "    double axle_spacing{},journal_height{},bogie_pitch{},pitch_start{},pitch_end=1.;",
           "    double trail_pitch{};",
           "    GearSupport support{};",
           "    double stroke{},tyre_pa{},raised{};",
           "    double turn_start=.08,turn_end=.82;",
           "};",
           "struct GearSetData {",
           "    std::string_view id;",
           "    int count;",
           f"    GearLegData legs[{LEGS}];",
           "};"]
    sets = [(path.stem, load(path, fleet, with_records=True)) for path in sorted(source.glob("*.json"))]
    if sets:
        out.append("inline constexpr GearSetData gear_sets[] = {")
        for name, rows in sets:
            out.append(f"    // {name}")
            out.append(f'    {{"{name}", {len(rows)}, {{')
            has_bogie=any(record["bogie"] for row,record in rows)
            for index,(row,record) in enumerate(rows):
                wheel=record["wheel"]
                fit=record["support"]
                transverse=fit or wheel["count"]==4 or record["bogie"] or (index==0 and (record["axle"][0]!=0. or has_bogie))
                # The three-component fork offset has a fixed position
                # even when a trailing scalar is omitted on older gear.
                extra = ", {" + fmt(row[11:14]) + "}" if any(row[11:]) or transverse else ""
                if transverse and record["retract"]["turn"]!=[.08,.82]:
                    raise SystemExit(f"{name}: a separate swivel range needs a single aggregate wheel")
                if transverse:
                    controls=row[14:]+[0.]*(18-len(row))
                    extra+=", "+fmt(controls)+", {"+fmt(record["axle"])+"}, "
                    extra+=fmt([wheel["width"],wheel["spacing"],wheel["count"]])
                    b=record["bogie"] or {}
                    if wheel["count"]==4:extra+=", "+fmt([wheel["centre_spacing"]])
                    if fit or b:
                        if wheel["count"]!=4:extra+=", 0."
                        extra+=", "+fmt([wheel["axles"],wheel["axle_spacing"],b.get("journal_height_m",0.),
                            radians(b.get("pitch_deg",0.)),b.get("pitch_start",0.),b.get("pitch_end",1.)])
                    if fit or b.get("trail_deg"):
                        extra+=", "+fmt([radians(b.get("trail_deg",0.))])
                    if fit:
                        extra+=", {"+fmt([fit["share"],fit["spring_share"],fit["mass_share"],radians(fit["steer_deg"]),
                            radians(fit["crosswind_deg"]),fit["clearance_m"],BRAKES[fit["brake"]]])
                        extra+=", GearMount::"+fit["mount"]
                        if fit["caster_trail_m"]:
                            extra+=", "+fmt([fit["caster_trail_m"]])
                        extra+="}"
                        if (oleo:=record["oleo"]):
                            extra+=", "+fmt([oleo["stroke_m"],oleo["tyre_bar"]*1.e5]+[record["clearance_m"]]*bool(record["clearance_m"]))
                elif record["oleo"] or record["clearance_m"] or record["retract"]["turn"]!=[.08,.82]:
                    # An aggregate contact represents all tyres on the
                    # same axle. Their load is spread over their summed
                    # tread width and each wheel has the same sagitta.
                    oleo=record["oleo"] or {"stroke_m":0.,"tyre_bar":0.}
                    controls=row[14:]+[0.]*(18-len(row))
                    extra=", {"+fmt(row[11:14])+"}, "+fmt(controls)+", {}, "
                    extra+=fmt([wheel["width"]*wheel["count"] if record["oleo"] else 0.])+", 0., 0, 0., 1, 0., 0., 0., 0., 1., 0., {}, "
                    turn=record["retract"]["turn"]
                    turned=turn!=[.08,.82]
                    extra+=fmt([oleo["stroke_m"],oleo["tyre_bar"]*1.e5]+[record["clearance_m"]]*bool(record["clearance_m"] or turned)+turn*turned)
                elif any(row[14:]):
                    extra+=", "+fmt(row[14:])
                out.append("        {{" + fmt(row[:3]) + "}, " + fmt(row[3:11]) + extra + "},")
            out.append("    }},")
        out.append("};")
        out += ["inline const GearLegData* gear_leg(std::string_view id,int i) noexcept {",
                f"    if(i<0 || i>{LEGS - 1})return nullptr;",
                "    for(const auto& set:gear_sets)",
                "        if(set.id==id && i<set.count)return set.legs+i;",
                "    return nullptr;",
                "}"]
    else:
        out.append("inline const GearLegData* gear_leg(std::string_view,int) noexcept "
                   "{return nullptr;}")
    return "\n".join(out) + "\n"


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check", action="store_true")
    cli.add_argument("--src", type=Path, default=SOURCE)
    cli.add_argument("--out", type=Path, default=TARGET)
    args = cli.parse_args()
    text = generate(args.src)
    if args.check:
        if not args.out.is_file() or text != args.out.read_text("utf-8"):
            raise SystemExit(f"Run python tools/gear.py to update {args.out}")
        return
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(text, encoding="utf-8", newline="\n")
    print(args.out)


if __name__ == "__main__":
    main()
