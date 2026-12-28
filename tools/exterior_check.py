# SPDX-License-Identifier: GPL-3.0-or-later
"""Inspect clean-pose intakes and landing-gear fairings after movement.gd.

python tools/exterior_check.py --prepare F-15C
godot --path native --audio-driver Dummy -s res://tests/exterior_review.gd -- F-15C
python tools/exterior_check.py --verify F-15C

Pass --series before or --series after to all three commands to keep the
captures apart. Add --baseline before when verifying the after series.
Without a phase, only read and check the geometry. Preparation records
findings without rejecting a negative example before it can be photographed.

The projected first-hit survey includes retracted struts, doors and wheels.
It measures rigid rest meshes at sampled transforms. Native images also show
shading, deformation and lights. All tolerances are game regression criteria.
Geometry needs NumPy and embreex. Verification also needs Pillow to read PNGs.
"""
from pathlib import Path
import argparse
import json
import re
import time

import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

ROOT = Path(__file__).resolve().parents[1]
MODELS = ("F-20", "MiG-29A", "F-5A", "J-7G", "B737-800", "F-15C", "J-12", "A340-313")
PANELS = ("hinged door", "inner leaf", "forward leaf")
MOVING = ("gear swing", "oleo", "upright fork", "wheel", "hub")
FITTINGS = ("door clevises", "door bearings", "landing fixture", "taxi fixture", "runway lens")
SIZE = 768
PITCH = .008


def require(condition, message):
    if not condition:
        raise ValueError(message)


def load_json(path):
    return json.loads(path.read_text("utf8"))


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, allow_nan=False), encoding="utf8")


def openings(key, root=ROOT):
    """Independent sample fixtures at the inner lip in model axes (metres).

    x, y, half-width, half-height, loft exponent, carrier part, x/y shear.
    The F-15 and airliner nacelle origins follow the engine registration.
    The J-7's translating cone is intentional and has its own centre test.
    """
    engines = load_json(root / "data/fleet.json")[key]["engines"]
    if key in ("B737-800", "A340-313"):
        for i, engine in enumerate(engines):
            _, x, y = engine["point"]
            if key == "B737-800":
                yield (x, y+.038, .772, .750, .977, 7+i, 0., 0.)
            else:
                yield (x, y-.0015, .951, .9545, 1., (7, 8, 16, 17)[i], 0., 0.)
    elif key == "J-7G":
        yield (0., .015, .418, .399, .97, 1, 0., 0.)
    elif key == "J-12":
        yield (0., .033, .315, .315, 1., 1, 0., 0.)
    else:
        for i, side in enumerate((-1, 1)):
            if key == "F-15C":
                _, x, y = engines[i]["point"]
                yield (x+side*.258, y+.37285, .361*.94, .66255*.94, .157, 7+i, 0., 0.)
            elif key == "F-5A":
                yield (side*.686, -.0455, .149, .1935, .786, 7+i, 0., 0.)
            elif key == "F-20":
                yield (side*.828, -.184, .226*.946, .357*.946, .429, 0, -.06, .034)
            elif key == "MiG-29A":
                _, x, y = engines[i]["point"]
                _, w, low, high, delta, k = load_json(root / "data/shells/MiG-29A.json")["fan"][0]
                yield (x+side*delta, y+(low+high)*.5, w*.946, (high-low)*.473, k, 7+i, .117, .118)


def in_lip(profile, x, y):
    cx, cy, rx, ry, exponent, _, x_shear, y_shear = profile
    a, b = (x-cx)*(-1. if cx < 0 else 1.), y-cy
    u, v = (a-x_shear*b)/(1.-x_shear*y_shear), (b-y_shear*a)/(1.-x_shear*y_shear)
    # Exclude the bevel itself. Include all four corners of non-circular ducts.
    return (abs(u)/(.99*rx))**(2./exponent) + (abs(v)/(.99*ry))**(2./exponent) <= 1.


def input_files(root, key):
    bake = root / "local/bake"
    paths = [bake / (key+".json"), bake / (key+".bin"), root / "build/pictures/motion" / (key+".jsonl")]
    scene = root / "native/generated" / (key+".scn")
    if scene.is_file():
        paths.append(scene)
    return paths


class Exterior:
    def __init__(self, root, key, *, phase="clean"):
        meta, raw, log, *scene = input_files(root, key)
        latest = max(meta.stat().st_mtime_ns, raw.stat().st_mtime_ns)
        if scene:
            require(scene[0].stat().st_mtime_ns >= latest, f"{key} stale native scene")
            latest = scene[0].stat().st_mtime_ns
        require(log.stat().st_mtime_ns >= latest, f"{key} stale motion log")
        doc = load_json(meta)
        require(doc["key"] == key, f"{key} mismatched model")
        self.root, self.key, self.nodes, self.materials = root, key, doc["nodes"], doc["materials"]
        clean = None
        with log.open(encoding="utf8") as stream:
            for line in stream:
                row = json.loads(line)
                if (row.get("phase") == phase and 0. <= row["gear"] < .01 and len(row["legs"]) == 3
                        and all(0. <= v < .01 for v in row["legs"]) and row["canopy"] < .01):
                    clean = row
        require(clean is not None, f"{key} no {phase} retracted sample")
        if phase=="bare":
            for i,node in enumerate(self.nodes):
                if node["name"] in ("stabilator","rudder"):
                    registered=np.asarray(node["absolute"])[:9]
                    observed=np.asarray(clean["matrices"][str(i)])[:9]
                    require(np.max(abs(registered-observed))<.005, f"{key}: {node['name']} not neutral")
        self.frame = clean["frame"]
        self.leg = np.full(len(self.nodes)+1, -1, int)
        poses = clean["matrices"]
        self.cowls = {}
        for j, n in enumerate(self.nodes):
            if n["name"] == "inlet cowl":
                require(str(j) in poses, "missing moving inlet registration")
                base = np.array(n["absolute"]).reshape(4, 3)
                current = np.array(poses[str(j)]).reshape(4, 3)
                self.cowls[n["part"]] = (base, current)
        data = np.memmap(raw, dtype="u1", mode="r")
        self.paths, self.vertices = {}, {}
        indices, owners, offset = [], [], 0
        for i, node in enumerate(self.nodes):
            if node["name"] in (*PANELS, *MOVING[:-1], "front fan", "intake cone", "airbrake"):
                require(str(i) in poses, f"missing actuator {i} {node['name']}")
            # The external shell is inspected with no suspended loads. The
            # separate rendered views retain all normally visible equipment.
            if "mesh" not in node or node["props"].get("inside_part") or node["part"] >= 24:
                continue
            chain, parent = [], i
            while parent >= 0:
                chain.append(parent)
                parent = self.nodes[parent]["parent"]
            self.paths[i] = [self.nodes[j]["name"] for j in chain]
            for j in chain:
                hinge = self.nodes[j]
                if hinge["name"] in PANELS:
                    self.leg[i] = hinge["props"].get("leg", hinge["part"]-13)
                    break
            vo, nv, io, ni = node["mesh"]
            v = np.frombuffer(data, "<f4", 11*nv, vo).reshape(-1, 11)[:, :3]
            tri = np.frombuffer(data, "<u4", ni, io).reshape(-1, 3)
            require(len(tri) and tri.max() < nv, f"invalid triangles at node {i}")
            rest = np.array(node["absolute"]).reshape(4, 3)
            v = v @ rest[:3] + rest[3]
            for j in chain:
                if str(j) in poses:
                    base = np.array(self.nodes[j]["absolute"]).reshape(4, 3)
                    mat = np.array(poses[str(j)]).reshape(4, 3)
                    v = (v-base[3]) @ np.linalg.inv(base[:3]) @ mat[:3] + mat[3]
                    break
            require(np.isfinite(v).all(), f"non-finite mesh {i}")
            self.vertices[i] = v.astype(np.float32)
            indices.append(tri+offset)
            owners.append(np.full(len(tri), i, np.int32))
            offset += len(v)
        self.owners = np.concatenate(owners)
        vertices = np.concatenate(list(self.vertices.values()))
        self.lo, self.hi = vertices.min(0), vertices.max(0)
        self.scene = EmbreeScene()
        self.mesh = TriangleMesh(self.scene, vertices, np.concatenate(indices).astype(np.int32))

    def lookup(self, fn):
        # Last element is the no-hit sentinel, indexed by -1.
        return np.asarray([fn(i, n, self.paths.get(i, [])) for i, n in enumerate(self.nodes)] + [False])

    def cast(self, origins, direction):
        shape = origins.shape
        eye = np.ascontiguousarray(origins.reshape(-1, 3), np.float32)
        ray = np.broadcast_to(direction, eye.shape).astype(np.float32)
        ids = self.scene.run(eye, ray, query="INTERSECT")
        distance = self.scene.run(eye, ray, query="DISTANCE")
        distance[ids < 0] = np.nan
        return (np.where(ids >= 0, self.owners[ids], -1).reshape(shape[:-1]),
                (eye + ray*distance[:, None]).reshape(shape))

    def continuation(self, leg, fittings, points, slope, axis, sign, joins=None):
        eyes, dirs, normal = tangent_probes(points, slope, axis, sign)
        hits, contacts = self.cast(eyes, dirs.reshape(-1, 3))
        distance = abs(np.sum((contacts-points[:, None, :])*normal[:, None, :], axis=2))
        near = (distance < .025) & ~fittings[hits] & (hits >= 0)
        same = ((self.leg[hits] == leg) & near).all(axis=1)
        if joins is not None:
            # A close return onto a different surface still requires an
            # assembly review. Keep this evidence separate from same-door
            # continuations and never subtract it from the strict count.
            for i in np.flatnonzero(near.all(axis=1) & ~same):
                joins.append(dict(point_m=points[i].astype(float).round(5).tolist(),
                                  nodes=hits[i].tolist(), normal_mm=(distance[i]*1000).round(3).tolist()))
        return same

    def ports(self, issues):
        fans = self.lookup(lambda i, n, p: "front fan" in p)
        cone = self.lookup(lambda i, n, p: "intake cone" in p)
        profiles = list(openings(self.key, self.root))
        expected = 0 if self.key == "J-7G" else len(profiles)
        require(sum(n["name"] == "front fan" for n in self.nodes) == expected, "fan count mismatch")
        result = []
        for i, profile in enumerate(profiles):
            cx, cy, rx, ry, _, part, _, _ = profile
            size = 2.65*max(rx, ry)
            axis = ((np.arange(SIZE//3)+.5)/(SIZE//3)-.5)*size
            x, y = np.meshgrid(cx-axis, cy-axis)
            mask = in_lip(profile, x, y)
            eye = np.column_stack([x[mask], y[mask], np.full(mask.sum(), self.lo[2]-2.)])
            # A tilted inlet projects part of the exterior hood over
            # its original aperture. Move the entire fixture rigidly,
            # preserving ray count, area and all obstruction criteria.
            direction = np.array([0., 0., 1.])
            if part in self.cowls:
                base, current = self.cowls[part]
                rotation = np.linalg.inv(base[:3]) @ current[:3]
                eye = (eye-base[3]) @ rotation + current[3]
                direction = direction @ rotation
            ids, points = self.cast(eye, direction)
            valid = self.lookup(lambda j, n, p: n["part"] == part)
            if self.key in ("F-15C", "J-12"):
                valid &= self.lookup(lambda j, n, p: "intake duct" in p)
            if self.key == "F-5A":
                valid &= self.lookup(lambda j, n, p: "duct" in p or "front fan" in p)
            # The auxiliary intake meets the main duct through a cut-out.
            # Report that hardware independently of the surrounding wing root.
            auxiliary = self.lookup(lambda j, n, p: "upper intake duct" in p)
            # A narrow strip of the F-20 nose projects over the lip from
            # several metres ahead. It cannot be inside the inlet channel.
            upstream = (self.key == "F-20") & self.lookup(lambda j, n, p: n["part"] == 1)[ids] & (points[:, 2] < -2.411)
            if self.key=="MiG-29A":
                # The real cheek falls below the upper inlet edge well
                # forward of the lip. Recast those rays at the lip to ensure
                # the passage behind it is open, not just hidden from view.
                forward = (points[:, 2] < -3.966)
                eye[forward, 2] = -3.966
                ids[forward], points[forward] = self.cast(eye[forward], direction)
            bad = ~valid[ids]
            bad &= ~auxiliary[ids] & ~upstream
            seen_fan = fans[ids]
            if expected:
                require(seen_fan.any(), f"inlet {i} fan fully obstructed")
            else:
                radius = np.hypot(eye[:, 0]-cx, eye[:, 1]-cy)
                require(np.all(cone[ids[radius < .18]]), "J-7G centre cone missing")
                bad |= cone[ids] & (radius > .28)
            blockers = []
            for hit in np.unique(ids[bad]):
                values = points[bad & (ids == hit)]
                blockers.append(dict(node=int(hit), count=len(values), path=self.paths.get(int(hit), ["MISS"]),
                                     bounds_m=None if hit < 0 else bounds(values)))
            if bad.any():
                issues.append(f"inlet {i}: {bad.sum()}/{len(ids)} obstructed rays")
            result.append(dict(profile=profile, size=size, rays=len(ids), fan_rays=int(seen_fan.sum()),
                               auxiliary_rays=int(auxiliary[ids].sum()), upstream_body_rays=int(upstream.sum()),
                               blocked=int(bad.sum()), blockers=blockers,
                               fan_bounds_m=bounds(points[seen_fan]) if expected else None))
        return result

    def bays(self, issues):
        gear = load_json(self.root / "data/gear" / (self.key+".json"))
        source = self.root / "data/shells" / (self.key+".json")
        exposed = load_json(source).get("openWells", {}) if source.exists() else {}
        hardware = self.lookup(lambda i, n, p: any(s in p for s in MOVING))
        fittings = self.lookup(lambda i, n, p: any(s in p for s in FITTINGS))
        hub = self.lookup(lambda i, n, p: "hub" in p)
        mapped = self.lookup(lambda i, n, p: "mat" in n and bool(self.materials[n["mat"]]["map"]))
        part = np.array([n["part"] for n in self.nodes] + [-1])
        result = []
        for k, _ in enumerate(gear["legs"]):
            door_meshes = [xyz for i, xyz in self.vertices.items() if self.leg[i] == k]
            require(door_meshes, f"leg {k}: missing doors")
            lo, hi = np.array(bounds(np.concatenate(door_meshes)))
            centre = (lo+hi)*.5
            pad = .10 + .4*(hi[1]-lo[1])
            x, z = np.meshgrid(np.arange(lo[0]-pad, hi[0]+pad, PITCH),
                               np.arange(lo[2]-pad, hi[2]+pad, PITCH))
            targets = np.stack([x, np.full(x.shape, centre[1]), z], axis=2)
            rays = {}
            # An unbroken door below a strut says nothing about clearance
            # above the wing. Inspect both skins, including oblique views.
            for sign, up in ((0,1),(-1,1),(1,1),(0,-1),(-1,-1),(1,-1)):
                direction = np.array([sign*.68, float(up), abs(sign)*.34])
                direction /= np.linalg.norm(direction)
                ids, points = self.cast(targets-direction*float(self.hi[1]-self.lo[1]+2.), direction)
                hit = hardware[ids]
                # The 737 has intentionally visible main hubs. Limit the
                # exception to the measured cylindrical opening and floor.
                for code, (cx, cz, radius, floor) in exposed.items():
                    inside = np.hypot(points[..., 0]-cx, points[..., 2]-cz) <= radius
                    if up < 0:
                        continue
                    hit &= ~(hub[ids] & (part[ids] == int(code)) & inside & (points[..., 1] >= floor))
                tag = {0: "vertical", 1: "from_left", -1: "from_right"}[sign]
                if up < 0:
                    tag = "top_" + tag
                fit = fittings[ids]
                rays[tag] = dict(samples=int(ids.size), hardware=int(hit.sum()),
                                 exposed_nodes=np.unique(ids[hit]).tolist(),
                                 exposed_bounds_m=bounds(points[hit]) if hit.any() else None,
                                 fitting_hits=int(fit.sum()), fitting_nodes=np.unique(ids[fit]).tolist(),
                                 fitting_bounds_m=bounds(points[fit]) if fit.any() else None)
                if hit.any():
                    issues.append(f"leg {k} {tag}: {hit.sum()} rays reach retracted hardware")
                if sign == 0 and up > 0:
                    mask = (self.leg[ids] == k) & ~fit
                    require(mask.any(), f"leg {k}: no visible closed door")
                    joins = []
                    def wraps(p, slope, axis, sign):
                        return self.continuation(k, fittings, p, slope, axis, sign, joins)
                    contour = door_contour(mask, points, mapped[ids], ids, fit, wraps)
                    contour["near_other_surfaces"] = joins
            if contour["flat_bulge_m2"] >= .10:
                issues.append(f"leg {k}: abrupt flat bulge {contour['flat_bulge_m2']:.3f} m^2")
            if contour["raised_edge_m"] >= .03:
                issues.append(f"leg {k}: {contour['raised_edge_m']:.3f} m of raised perimeter")
            if contour["flat_unmapped_m2"] >= .20 and contour["mapped_neighbours"] > .50:
                issues.append(f"leg {k}: flat untextured cover against textured skin")
            result.append(dict(leg=k, centre=centre.tolist(), size=float(np.linalg.norm(hi-lo)*1.24),
                               contour=contour, views=rays))
        return result


def bounds(points):
    return np.round(np.array([points.min(0), points.max(0)], float), 5).tolist()


def tangent_probes(points, slope, axis, sign):
    """Look back along the local surface normal past a projected edge.
    A vertical silhouette may continue around the side of the fairing. A
    real seam ends the door within one projected sample interval."""
    tangent = np.zeros_like(points)
    tangent[:, (2, 0)[axis]], tangent[:, 1] = sign, slope
    tangent /= np.linalg.norm(tangent, axis=1)[:, None]
    normal = np.zeros_like(points)
    normal[:, (2, 0)[axis]], normal[:, 1] = sign*slope, -1.
    normal /= np.linalg.norm(normal, axis=1)[:, None]
    offset = np.arange(1, 6)*PITCH
    origins = points[:, None, :] + normal[:, None, :]*.06 + tangent[:, None, :]*offset[None, :, None]
    return origins, np.broadcast_to(-normal[:, None, :], origins.shape), normal


def door_contour(mask, points, mapped, owners, fittings=None, wraps=None):
    """Compare every visible edge to its neighbour and sample the entire
    door height relative to the fore/aft shell chord. A large flat ridge
    can have a flush perimeter, which an edge-only test would miss."""
    height = points[..., 1]
    raised, neighbours, peak = [], [], 0.
    if fittings is None:
        fittings = np.zeros_like(mask)
    projected = returned = 0
    raw_peak = 0.
    where = None
    for axis in (0, 1):
        for side in (-1, 1):
            def move(a, n=1):
                return np.roll(a, -side*n, axis=axis)
            edge = mask & move(mask, -1) & ~move(mask) & (move(owners) >= 0) & ~move(fittings)
            neighbours.extend(move(mapped)[edge])
            # Extrapolate the one-sided height slopes to the seam. A smooth
            # sloping wing must not be flagged simply for having dihedral.
            gap = move(height)-height
            jump = 1.5*gap - .5*(move(height, 2)-move(height, -1))
            edge &= move(owners, 2) == move(owners)
            out = edge & (jump > .025)
            if out.any():
                projected += int(out.sum())
                raw_peak = max(raw_peak, float(gap[out].max()))
            # Re-test steep contours in a second projection. Keep the
            # original count. A smooth continuation must actually be found
            # on this door at all five offsets, up to 40 mm along the arc.
            slope = (height-move(height, -1))/PITCH
            steep = out & (abs(slope) > 1.)
            if wraps is not None and steep.any():
                same = wraps(points[steep], slope[steep], axis, side)
                returned += int(same.sum())
                out[steep] &= ~same
            raised.append(np.count_nonzero(out))
            if out.any() and gap[out].max() > peak:
                w = np.unravel_index(np.argmax(np.where(out, gap, -np.inf)), jump.shape)
                peak, where = float(gap[w]), points[w].astype(float).round(4).tolist()
    # Compare adjacent taper with a broad plateau at least 75 mm proud of
    # the skin. Thresholds are fixed across aircraft and before/after runs.
    cols = np.arange(mask.shape[1])
    first, last = mask.argmax(0)-2, len(mask)-mask[::-1].argmax(0)+1
    valid = mask.any(0) & (first >= 0) & (last < len(mask))
    first, last = np.maximum(0, first), np.minimum(len(mask)-1, last)
    a, b = height[first, cols], height[last, cols]
    t = (np.arange(len(mask))[:, None]-first)/np.maximum(1, last-first)
    excess = np.where(mask & valid, (1.-t)*a + t*b - height, np.nan)
    dz, dx = np.gradient(height, PITCH)
    flat = mask & (abs(dz) < .10) & (abs(dx) < .20)
    # Measure the ramp on a continuous panel. A door gap can reveal a
    # wall a metre behind it and is not a steep slope on the panel itself.
    interior = mask & (owners == np.roll(owners, 1, 0)) & (owners == np.roll(owners, -1, 0))
    steep = (interior & (abs(dz) > .55)).any(axis=0)
    bulge = flat & (excess > .075) & steep
    return dict(projected_m2=float(mask.sum()*PITCH**2), raised_edge_m=float(sum(raised)*PITCH),
                projected_edge_samples=projected, wrapped_edge_samples=returned, projected_peak_m=raw_peak,
                max_raised_step_m=peak, step_at_m=where, mapped_neighbours=float(np.mean(neighbours)) if neighbours else 0.,
                flat_unmapped_m2=float((flat & ~mapped).sum()*PITCH**2), flat_bulge_m2=float(bulge.sum()*PITCH**2),
                flat_bulge_bounds_m=bounds(points[bulge]) if bulge.any() else None,
                peak_bulge_m=float(excess[bulge].max()) if bulge.any() else 0.)


def prepare(root, key, dest):
    issues = []
    model = Exterior(root, key)
    ports, bays = model.ports(issues), model.bays(issues)
    plan = dict(id=key, run=str(time.time_ns()), frame=model.frame, pixels=SIZE, ports=ports, bays=bays,
                low=model.lo.tolist(), high=model.hi.tolist(), pitch_m=PITCH, issues=issues)
    if dest is not None:
        dest.mkdir(parents=True, exist_ok=True)
        write_json(dest/"plan.json", plan)
    return plan


def colour_test(off, on, repeat, mask):
    """Red/green excess in a frozen lamp-off/on/off sequence, in 8-bit levels."""
    def channels(rgb):
        r, g, b = np.moveaxis(rgb.astype(np.int16), 2, 0)
        return np.maximum(0, np.stack([r-np.maximum(g, b), g-np.maximum(r, b)]))

    before, lit, after = map(channels, (off, on, repeat))
    drift = np.max(np.abs(repeat.astype(np.int16)-off.astype(np.int16)), 2)
    require(mask.any(), "empty light check")
    signal = lit - np.maximum(before, after)
    hits = (signal >= 8) & mask
    return dict(samples=int(mask.sum()), red=int(hits[0].sum()), green=int(hits[1].sum()),
                peak_red=int(signal[0][mask].max()), peak_green=int(signal[1][mask].max()),
                unstable=int((mask & (drift >= 8)).sum()))


def measures(report):
    return dict(
        blocked=[p["blocked"] for p in report["ports"]],
        inlet_red=[p["inlet"]["red"] for p in report["lights"]],
        inlet_green=[p["inlet"]["green"] for p in report["lights"]],
        fan_red=[p["fan"]["red"] if "fan" in p else None for p in report["lights"]],
        fan_green=[p["fan"]["green"] if "fan" in p else None for p in report["lights"]],
        hardware_rays=[sum(v["hardware"] for v in bay["views"].values()) for bay in report["bays"]],
        flat_bulge_m2=[bay["contour"]["flat_bulge_m2"] for bay in report["bays"]],
        raised_edge_m=[bay["contour"]["raised_edge_m"] for bay in report["bays"]],
        flat_unmapped_m2=[bay["contour"]["flat_unmapped_m2"] for bay in report["bays"]])


def verify(root, key, dest, baseline=None):
    from PIL import Image
    plan, capture = load_json(dest/"plan.json"), load_json(dest/"capture.json")
    require(key == plan["id"] == capture["id"] and capture["run"] == plan["run"], "mismatched capture")
    require((dest/"plan.json").stat().st_mtime_ns >= max(p.stat().st_mtime_ns for p in input_files(root, key)),
            "geometry or poses changed after preparing views")
    require(capture["gear"] < .01 and capture["on"] > 0 and capture["off"] == 0, "invalid gear or lamp state")
    require(capture["pixels"] == plan["pixels"] == SIZE, "wrong capture resolution")

    def pixels(name):
        source = dest / (name+".png")
        require(source.stat().st_mtime_ns >= (dest/"plan.json").stat().st_mtime_ns, f"stale view {name}")
        with Image.open(source) as im:
            require(im.mode in ("RGB", "RGBA"), f"unexpected pixel format for {name}")
            values = np.asarray(im)[:, :, :3]
        require(values.shape == (SIZE, SIZE, 3) and np.ptp(values, axis=(0, 1)).max() > 15,
                f"blank or wrong-sized view {name}")
        return values

    for name in ("front", "top", "rear", "port", "starboard", "bottom", "oblique-left", "oblique-right", "above-left", "above-right"):
        pixels(name)
    for bay in plan["bays"]:
        for angle in ("top", "bottom", "oblique-left", "oblique-right", "above-left", "above-right"):
            pixels(f"bay-{bay['leg']}-{angle}")
    lights = []
    for i, port in enumerate(plan["ports"]):
        profile = port["profile"]
        axis = ((np.arange(SIZE)+.5)/SIZE-.5)*port["size"]
        x, y = np.meshgrid(profile[0]-axis, profile[1]-axis)
        aperture = in_lip(profile, x, y)
        images = [pixels(f"intake-{i}-{state}") for state in ("off", "on", "repeat")]
        regions = {"inlet": aperture}
        if port["fan_bounds_m"]:
            lo, hi = np.array(port["fan_bounds_m"])
            cx, cy = (lo[:2]+hi[:2])*.5
            radius = (hi[:2]-lo[:2]).min()*.5
            regions["fan"] = aperture & (np.hypot(x-cx, y-cy) <= radius)
        checks = {}
        for label, mask in regions.items():
            checks[label] = row = colour_test(*images, mask)
            if row["unstable"] >= 8:
                plan["issues"].append(f"{label} {i}: {row['unstable']} unstable lamp-off pixels")
            if row["red"]+row["green"] >= 8:
                plan["issues"].append(f"{label} {i}: {row['red']} red, {row['green']} green lamp-driven pixels")
        lights.append(checks)
    plan["lights"] = lights
    if baseline is not None:
        old = load_json(baseline/"report.json")
        require(old["id"] == key and old["run"] != plan["run"], "need a separate baseline of the same model")
        require(old["pixels"] == SIZE and old["pitch_m"] == PITCH and
                [p["profile"] for p in old["ports"]] == [p["profile"] for p in plan["ports"]],
                "baseline camera or probe registration changed")
        plan["comparison"] = dict(baseline=baseline.name, before=measures(old), after=measures(plan))
    write_json(dest/"report.json", plan)
    return plan


def series(name):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}", name):
        raise argparse.ArgumentTypeError("invalid series name")
    return name


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    phase = cli.add_mutually_exclusive_group()
    phase.add_argument("--prepare", action="store_true", help="write camera plan even for known failing examples")
    phase.add_argument("--verify", action="store_true", help="check captures and return nonzero on any finding")
    cli.add_argument("--series", type=series, help="named subdirectory for a before/after comparison")
    cli.add_argument("--baseline", type=series, help="previous verified series for the comparison")
    cli.add_argument("--root", default=ROOT, type=Path, help="project root containing data, offline models and poses")
    cli.add_argument("models", nargs="*", default=MODELS)
    args = cli.parse_args()
    if args.baseline and (not args.verify or args.series == args.baseline):
        cli.error("--baseline must name a separate series and requires --verify")
    failed = False
    for key in args.models:
        try:
            require(key in MODELS, f"no inspection fixtures for {key}")
            folder = args.root / "build/pictures/exterior" / key
            dest = folder / (args.series or "")
            if args.verify:
                report = verify(args.root, key, dest, folder/args.baseline if args.baseline else None)
            else:
                report = prepare(args.root, key, dest if args.prepare else None)
            print(key, "frame", report["frame"], "inlet obstructions", [p["blocked"] for p in report["ports"]],
                  "flat bulges m^2", [round(b["contour"]["flat_bulge_m2"], 4) for b in report["bays"]])
            for issue in report["issues"]:
                print("  FINDING", issue)
            if not args.prepare and report["issues"]:
                failed = True
        except (ValueError, KeyError, OSError, np.linalg.LinAlgError) as error:
            failed = True
            print("FAIL", key, error)
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
