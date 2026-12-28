# SPDX-License-Identifier: GPL-3.0-or-later
"""Compile data/gear/<ID>.json into the C++ landing-gear table.

Schema, in body axes (right / up / aft, metres, origin at the reference
mass centre) with angles in degrees:
  id       airframe id, equal to the file stem and listed in data/fleet.json
  reference_compression_m   optional equivalent tyre and strut compression
           at empty mass plus 75% internal fuel (used by tools/aircraft.py)
  legs     3 to 6 entries: 0 nose, 1 left main, 2 right main, then optional
           auxiliary legs that only animate
  wheel    radius, width, count (1, 2 or 4 side by side; spacing is the lateral
           distance within each pair, centre_spacing is the centre-to-centre
           separation across the strut for rows with four tyres), axles (1-3; further
           axles sit axle_spacing aft of the first)
  pivot    trunnion position
  axle     centre of the first axle at full extension; y must equal
           -contact_m[0] + radius from data/fleet.json
  bogie    optional longitudinal carrier. journal_height_m is above
           the middle axle; pitch_deg is relative to the folding leg.
  retract  pitch_deg > 0 swings the hanging wheel forward (about +X),
           roll_deg > 0 toward +x (about +Z), roll_sine_deg adds
           sin(pi * folded), swivel_deg turns a main wheel about the
           vertical axis while it retracts, shorten_m shortens the strut.
           A telescoping extension uses extend_m with zero shorten_m.
           leaf_start sets the travel at which the inboard linkage
           unlocks, after the outside door starts to clear the seal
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
LEGS = 6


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


def leg(source, name, data, height):
    fields(source, data, name, ("wheel", "pivot", "axle", "retract", "door", "leaves", "upright_link", "bogie"))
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
    if abs(axle[1] + height - radius) > 1.e-3:
        fail(source, f"{name}.axle y={axle[1]} must equal -contact_m[0] + radius "
                     f"= {radius - height:.4f}")
    # A parallel-link fork holds its axle upright as the strut folds.
    link = vector(source, data.get("upright_link", [0,0,0]), f"{name}.upright_link")
    extension = pivot[1] - axle[1] + link[1]
    if extension <= 0:
        fail(source, f"{name}.axle must sit below the pivot")
    carrier=None
    if "bogie" in data:
        b=data["bogie"]
        fields(source,b,f"{name}.bogie",("journal_height_m","pitch_deg","pitch_start","pitch_end"))
        if count!=2 or axles!=3 or axle_spacing<=2.*radius or any(link):
            fail(source,f"{name}.bogie requires three separated twin axles and a free hinge")
        carrier={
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
            "pitch_sine_deg", "roll_start", "leaf_start"))
    pitch = number(source, r.get("pitch_deg"), f"{name}.retract.pitch_deg", -180, 180)
    roll = number(source, r.get("roll_deg"), f"{name}.retract.roll_deg", -180, 180)
    roll_sine = number(source, r.get("roll_sine_deg"), f"{name}.retract.roll_sine_deg",
                       -90, 90)
    pitch_sine = number(source, r.get("pitch_sine_deg", 0.), f"{name}.retract.pitch_sine_deg", -45, 45)
    roll_start = number(source, r.get("roll_start", 0.), f"{name}.retract.roll_start", 0, .9)
    leaf_start = number(source, r.get("leaf_start", 0.), f"{name}.retract.leaf_start", 0, .09)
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
        fields(source, d, f"{name}.door", ("hinge", "width", "length", "angle_deg"))
        door = {"hinge": vector(source, d.get("hinge"), f"{name}.door.hinge"),
                "width": number(source, d.get("width"), f"{name}.door.width", .05, 8),
                "length": number(source, d.get("length"), f"{name}.door.length", .05, 12),
                "angle_deg": number(source, d.get("angle_deg"),
                                    f"{name}.door.angle_deg", -180, 180)}
        if door["angle_deg"] == 0:
            fail(source, f"{name}.door.angle_deg must not be 0")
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
    record = {"wheel": {"radius": radius, "width": width, "count": count,
                        "spacing": spacing, "axles": axles, "axle_spacing": axle_spacing,
                        "centre_spacing": centre},
              "pivot": pivot, "axle": axle, "upright_link":link,
              "retract": {"pitch_deg": pitch, "roll_deg": roll, "roll_sine_deg": roll_sine,
                          "swivel_deg": swivel, "shorten_m": shorten,
                          "pitch_sine_deg":pitch_sine, "roll_start":roll_start, "leaf_start":leaf_start},
              "door": door, "leaves": leaves, "bogie":carrier}
    row = pivot + [radians(pitch), radians(roll), radians(roll_sine), radians(swivel),
                   shorten, radians(door["angle_deg"] if door else 0.),
                   radians(leaves[0]["angle_deg"] if leaves else 0.), radius] + link
    if leaf_start and not leaves:
        fail(source, f"{name}: no inboard leaf for staggered opening")
    return record, row + [radians(pitch_sine), roll_start] + ([leaf_start] if leaf_start else [])


def mirrored(record, flip):
    """The left leg reflected into the right half, or the right leg as it stands."""
    s = -1. if flip else 1.

    def point(v):
        return [v[0] * s, v[1], v[2]]

    r, door = record["retract"], record["door"]
    return {"wheel": record["wheel"], "pivot": point(record["pivot"]),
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
    fields(path, data, "root", ("id", "legs", "reference_compression_m"))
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
    records, rows = [], []
    for index, item in enumerate(legs):
        record, row = leg(path, f"legs[{index}]", item, height)
        records.append(record)
        rows.append(row)
    if mirrored(records[1], True) != mirrored(records[2], False):
        fail(path, "legs 1 and 2 must be mirror images about the centre plane")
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
           "// Legs: 0 nose, 1 left main, 2 right main, 3-5 auxiliary (animation only).",
           "struct GearLegData {",
           "    Vec pivot;",
           "    double pitch,roll,roll_sine,swivel,shorten,door,leaves,radius;",
           "    Vec upright_link{};",
           "    double pitch_sine=0.,roll_start=0.,leaf_start=0.;",
           "    Vec axle{};",
           "    double width{},spacing{};",
           "    int transverse_count{};",
           "    double centre_spacing{};",
           "    int axles=1;",
           "    double axle_spacing{},journal_height{},bogie_pitch{},pitch_start{},pitch_end=1.;",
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
                transverse=wheel["count"]==4 or record["bogie"] or (index==0 and (record["axle"][0]!=0. or has_bogie))
                # The three-component fork offset has a fixed position
                # even when a trailing scalar is omitted on older gear.
                extra = ", {" + fmt(row[11:14]) + "}" if any(row[11:]) or transverse else ""
                if transverse:
                    controls=row[14:]+[0.]*(17-len(row))
                    extra+=", "+fmt(controls)+", {"+fmt(record["axle"])+"}, "
                    extra+=fmt([wheel["width"],wheel["spacing"],wheel["count"]])
                    if wheel["count"]==4:extra+=", "+fmt([wheel["centre_spacing"]])
                    if record["bogie"]:
                        b=record["bogie"]
                        extra+=", 0., "+fmt([wheel["axles"],wheel["axle_spacing"],b["journal_height_m"],
                            radians(b["pitch_deg"]),b["pitch_start"],b["pitch_end"]])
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
