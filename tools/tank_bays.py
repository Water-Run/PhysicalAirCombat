# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure the room for fuel inside the baked airframes, and fit tanks to it.

The drawn mesh, the gear travel and the installed equipment say what space is
taken. Everything else inside the hull and between the spars can hold a tank.

  census  volumes and collisions of the tanks now in use
  fit     propose body cells and wing bays for data/fuel-tanks.json
  recess  propose changes only to bays entering the swept leading edge
  check   fail when a tank in use leaves the skin or meets something
  sweep   project moving slat vertices against the forward wall of the wing tanks

The check needs a bake, so it is not part of CTest. tests/test_tank_tables.py
repeats what the tables alone can show.
"""
import argparse
import contextlib
import io
import json
import math
from pathlib import Path
import re
import sys

import numpy as np

import cove
import fuel_tanks

ROOT = Path(__file__).resolve().parents[1]
# Drawn for show, or fitted around the tanks. Equipment boxes come from the table.
SOFT = re.compile(r"^(tank\d|transfer\d|weather_radar|radar|irst|battery|power|hydraulic|generator|airframe frames|station|pylon|rack|"
                  r"tank adapter|dry adapter|tank latch|store)|^B\d+.*pit$")
CABIN = re.compile(r"cabin(?! ports)|cockpit (?!sill)|crew (?!ports)|(?<!door )\bseat\b(?! release)|pressur|console|flight deck(?! glazing)|"
                   r"navigation deck|cargo deck|headrest|coaming|survival")
ENGINE = re.compile(r"duct|intake (?!strake|cone|brace|guides|shoulder)|inlet (?!guard|cowl)|\bfan\b|compressor|turbine|"
                    r"jet pipe|engine|combustor|afterburner|nozzle|flame ?holder|tailpipe|diffuser|centrebody|drive shaft")
WELL = re.compile(r"wheel well|wheel bay|brake (?:well|bay)|bay lining|well lining|well frames|main bay|bay return|bay reveal|"
                  r"gear bay|wheel recess|wheel pocket|wheel wells|forward wheel|bay sill")
GEAR = {13, 14, 15}
DOOR = re.compile(r"^(hinged door|forward leaf|inner leaf|sliding door|door plate)$")
# Share of a tank that may touch something, for the coarse grid of the fit.
LIMIT = .02
# Least structural volume over the usable fuel: 2 percent, as in 14 CFR 25.969.
LEAST_EXPANSION = 1.02


def clean_pose(folder, key):
    """Matrices of the moving parts with the gear up and its doors shut, from
    native/tests/movement.gd. The model at rest stands on its gear with the
    wells open."""
    path = folder.parents[1]/"build/pictures/motion"/(key+".jsonl")
    best = None
    if path.exists():
        with path.open(encoding="utf8") as source:
            for line in source:
                sample = json.loads(line)
                if sample.get("phase") == "clean" and max(sample.get("legs", [1.])) < .01 and sample.get("canopy", 1.) < .01:
                    best = sample["matrices"]
    return straight_wing(folder, key, {int(k): np.asarray(v, float).reshape(4, 3) for k, v in best.items()}) if best else {}


def straight_wing(folder, key, pose):
    """Take the bending of the wing back out of the parts bolted to it.

    The shader bends the wing skins, so their mesh and the tanks stay on the
    straight wing here. A fairing or a pod is moved as a whole in the sample,
    113 mm at the outer track of a parked 737. Left there it would uncover a
    slot that is shut in the game at every load."""
    nodes = json.loads((folder/(key+".json")).read_text("utf8"))["nodes"]
    out = {}
    for index, now in pose.items():
        bolted, j = None, index
        while j is not None and j >= 0 and j < len(nodes):
            if nodes[j].get("props", {}).get("followsWing") and j in pose:
                bolted = j
            j = nodes[j]["parent"]
        if bolted is not None:
            rest, bent = np.asarray(nodes[bolted]["absolute"], float).reshape(4, 3), pose[bolted]
            back = np.linalg.inv(bent[:3])@rest[:3]
            now = np.vstack((now[:3]@back, (now[3]-bent[3])@back+rest[3]))
        out[index] = now
    return out


def carrier_poses(nodes, pose):
    """Transform body coordinates to the measured clean-pose carriers.

    A stabiliser-mounted trim tank follows the complete flexible carrier.
    It does not swing with its elevator. Each root here has parent 0, as
    written by modeler/export.ts. Descendant actuators do not qualify.
    """
    out = {}
    for index, now in pose.items():
        if index >= len(nodes):
            raise ValueError("movement sample belongs to an older assembly")
        node = nodes[index]
        if node["parent"] != 0 or node["part"] < 0:
            continue
        rest = np.asarray(node["absolute"],float).reshape(4,3)
        basis = np.linalg.solve(rest[:3],now[:3])
        out[node["part"]] = (basis, now[3]-rest[3]@basis)
    return out


def carried(craft, part, points):
    pose = getattr(craft, "carriers", {}).get(part)
    return points@pose[0]+pose[1] if pose is not None else points


def panel_points(craft,panel,sign,points):
    """Use the exact clean-pose carrier for the flap and the fixed pod."""
    p=points*np.array([sign,1.,1.])
    part=panel["part"]-int(sign<0)
    if panel["style"]!="rib" and craft.scene:
        frame=craft.accessories.get((part,panel["style"]))
        if frame is None:raise ValueError(craft.key+": missing wet wing attachment")
        if frame:return p@frame[0]+frame[1]
    return carried(craft,part,p)


def load(folder, key):
    """Triangles of one type by role, gear up when the poses are at hand."""
    from skin import gather
    meta = json.loads((folder/(key+".json")).read_text("utf8"))
    nodes = meta["nodes"]
    names = {}
    for i, node in enumerate(nodes):
        chain, j = [], i
        while j is not None and j >= 0:
            if nodes[j]["name"]:
                chain.append(nodes[j]["name"])
            j = nodes[j]["parent"]
        names[id(node)] = chain
    frames, xyz, _, _ = gather(meta, (folder/(key+".bin")).read_bytes())
    groups = {k: [] for k in ("skin", "cabin", "engine", "well", "gear", "trays")}
    shells = {}
    pose, order = clean_pose(folder, key), {id(node): i for i, node in enumerate(nodes)}
    for node, vertices, _, offset in frames if pose else ():
        j = order[id(node)]
        while j >= 0 and j not in pose:
            j = nodes[j]["parent"]
        if j >= 0:
            rest, now = np.asarray(nodes[j]["absolute"], float).reshape(4, 3), pose[j]
            p = xyz[offset:offset+len(vertices)]
            xyz[offset:offset+len(vertices)] = (p-rest[3])@np.linalg.inv(rest[:3])@now[:3]+now[3]
    for node, _, faces, offset in frames:
        chain, part = names[id(node)], node.get("part")
        if any(SOFT.search(n) for n in chain[:-1] or chain) or (part is not None and part >= 24):
            continue
        if "fuel compartment structure" in chain:
            groups["trays"].append(faces+offset)
            continue
        near = [n for n in chain if n != "airframe frames"][:1]
        if pose and any(DOOR.search(n) for n in chain):
            groups["skin"].append(faces+offset)
            continue
        kind = ("well" if any(WELL.search(n) for n in near) else "gear" if part in GEAR
                else "cabin" if any(CABIN.search(n) for n in near)
                else "engine" if any(ENGINE.search(n) for n in near) else "skin")
        faces = faces+offset
        groups[kind].append(faces)
        if kind in ("cabin", "engine", "well"):
            # Two ducts side by side do not enclose the bay between them.
            x = xyz[faces][:, :, 0]
            apart = x.min() < -.1 and x.max() > .1 and np.abs(xyz[np.unique(faces)][:, 0]).min() > .05
            for part_of, side in ((x.mean(1) < 0, -1), (x.mean(1) >= 0, 1)) if apart else (
                    (slice(None), 0 if x.min() < -.05 and x.max() > .05 else int(np.sign(x.mean()))),):
                shells.setdefault((kind, near[0], side), []).append(faces[part_of])
    empty = np.zeros((0, 3), np.int32)
    return np.asarray(xyz, np.float32), {k: np.concatenate(v).astype(np.int32) if v else empty for k, v in groups.items()}, \
        {k: np.concatenate(v).astype(np.int32) for k, v in shells.items()}


def cast(xyz, faces):
    from embreex.mesh_construction import TriangleMesh
    from embreex.rtcore_scene import EmbreeScene
    if not len(faces):
        return None
    scene = EmbreeScene()
    TriangleMesh(scene, np.ascontiguousarray(xyz), np.ascontiguousarray(faces))
    return scene


def sphere(count):
    i = np.arange(count)+.5
    polar, azimuth = np.arccos(1-2*i/count), np.pi*(1+5**.5)*i
    return np.stack([np.cos(azimuth)*np.sin(polar), np.sin(azimuth)*np.sin(polar), np.cos(polar)], 1).astype(np.float32)


def enclosed(craft, kind, points):
    """Points inside a cabin, a duct, an engine or a wheel well."""
    out = np.zeros(len(points), bool)
    for (k, _, _), (scene, low, high) in craft.shells.items():
        if k != kind:
            continue
        near = np.flatnonzero(((points > low) & (points < high)).all(1) & ~out)
        if len(near):
            out[near] = surrounded(scene, points[near]) > .6
    return out


def outside(craft, points):
    """No skin around the point, or a clear line to it from one side."""
    if not craft.scene:
        return craft.beyond(points)
    return (surrounded(craft.scene["all"], points) < .72) | exposed(craft, points)


# The views of tools/shell_audit.py and their mirror images from below.
VIEWS = np.array([v for axis in np.eye(3) for v in (axis, -axis)] +
                 [[x, y, z] for x in (-.82, .82) for y in (-.32, .32) for z in (-.47, .47)], np.float32)


def exposed(craft, points, chunk=20000, slit=.003, scene=None):
    """Points that can be seen from outside in one of the views. The share of
    blocked directions misses a point under the belly between two nacelles.
    A ray that slips through the hairline between two panels does not count:
    three of four parallel rays beside it must get out as well."""
    views = VIEWS/np.linalg.norm(VIEWS, axis=1, keepdims=True)
    if scene is None:scene = craft.scene["all"]
    out = np.zeros(len(points), bool)
    for i in range(0, len(points), chunk):
        p = points[i:i+chunk].astype(np.float32)
        hit = scene.run(np.repeat(p, len(views), 0), np.tile(views, (len(p), 1)))
        at, way = np.nonzero(np.asarray(hit).reshape(-1, len(views)) < 0)
        if not len(at):
            continue
        d = views[way]
        u = np.cross(d, np.eye(3, dtype=np.float32)[np.abs(d).argmin(1)])
        u /= np.linalg.norm(u, axis=1, keepdims=True)
        beside = np.stack([u, -u, np.cross(d, u), -np.cross(d, u)], 1)*slit
        hit = scene.run((p[at][:, None]+beside).reshape(-1, 3).astype(np.float32), np.repeat(d, 4, 0).astype(np.float32))
        free = (np.asarray(hit).reshape(-1, 4) < 0).sum(1) >= 3
        out[i+at[free]] = True
    return out


def faces_of(centre, half, step=.02):
    """Points on the six faces of a box, edges and corners included."""
    centre, half = np.array(centre, float), np.array(half, float)
    out = []
    for k in range(3):
        a, b = (k+1) % 3, (k+2) % 3
        u, v = (np.linspace(-half[q], half[q], max(3, int(np.ceil(2*half[q]/step))+1)) for q in (a, b))
        u, v = (q.ravel() for q in np.meshgrid(u, v, indexing="ij"))
        for side in (-half[k], half[k]):
            p = np.empty((len(u), 3))
            p[:, k], p[:, a], p[:, b] = side, u, v
            out.append(centre+p)
    return np.concatenate(out)


def showing(craft, wing, root, cells):
    """Points on the walls of a layout that can be seen from outside, as places
    inside the tank next to them. Body cells are grown by the depth of the skin
    and its frames. A wing bay has that depth in its section."""
    if not craft.scene:
        return [], []
    depth = .012 if craft.step < .06 else .03
    outer, inner = [], []
    for c, h in cells:
        c, h = np.array(c), np.array(h)
        p = faces_of(c, h+depth, .012 if craft.step < .06 else .04)
        p = p[exposed(craft, p)]
        inner += list(np.clip(p, c-h+.4*craft.step, c+h-.4*craft.step))
    for bay in (*wing, *root):
        for side in (-1, 1):
            p = wing_skins(craft.plan, bay, side)
            for x, _, z in p[exposed(craft, p)]:
                _, lead, trail = fuel_tanks.between(craft.plan["ribs"], abs(x))[:3]
                outer.append((min(bay["outer_m"]-.005, max(bay["inner_m"]+.005, abs(x))),
                              min(bay["back"]-.002, max(bay["front"]+.002, (z-lead)/(trail-lead)))))
    return outer, inner


def stands_out(craft, layout, n):
    wing = [dict(b) for b in layout["wing"]] if n < 2 else []
    root, cells = ([dict(b) for b in layout["root"]], [(c, h) for _, c, h, _ in layout["cells"]]) if n == 2 else ([], [])
    count = sum(map(len, showing(craft, wing, root, cells)))
    if craft.scene:
        for panel in layout.get("panels",[]):
            if (n==2)!=(panel["circuit"]==2):continue
            probes=wall_samples(panel,.036 if craft.step<.06 else .118)
            for s in (-1,1) if n==2 else (2*n-1,):
                count+=int(exposed(craft,panel_points(craft,panel,s,probes)).sum())
    if n == 2 and craft.scene:
        for vessel in layout["chambers"]:
            probes = wall_samples(vessel, .014 if craft.step < .06 else .041)
            points = carried(craft,vessel["part"],probes)
            count += int(wall_exposure(craft,points).sum())
        # A liner may close a view through an open hatch, but it cannot
        # create space outside the fuselage. Independently inspect the
        # outermost brackets, returns and sheets against the bare airframe.
        if len(craft.group["trays"]):
            dry = np.unique(craft.xyz[craft.group["trays"].ravel()],axis=0)
            count += int(clear_of_hull(craft,dry).sum())
    return count


def clear_of_hull(craft,points):
    """No tank or supporting structure participates in this test."""
    return surrounded(craft.scene["all"],points,192)<.93


def wall_exposure(craft,points,record=None):
    # Keep both measurements. Retain the original 14 views, reflected
    # diagonal eyes and 3 mm aperture rays. Any escape in the installed
    # airframe fails. Check individual exposed points again without ANY
    # tray or cell, independently of the visual occlusion.
    raw=exposed(craft,points)
    which=np.flatnonzero(raw)
    if not len(which):return raw
    bare=clear_of_hull(craft,points[which])
    visible=exposed(craft,points[which],scene=craft.scene["assembled"])
    if record is not None:record.update(naked=len(which),outer=int(bare.sum()),visible=int(visible.sum()))
    raw[which]=visible|bare
    return raw


def wall_samples(vessel, step):
    points = np.asarray(vessel["points"])
    faces = np.asarray(vessel["faces"])
    return np.concatenate((points, cloud(points, faces, step)))


def chamber_samples(vessel, step):
    """Evenly spaced interior samples, not the bounding box of a concave
    chamber. On a consistently wound surface the first exit faces out."""
    vertices = np.asarray(vessel["points"], np.float32)
    faces = np.asarray(vessel["faces"], np.int32)
    lo, hi = vertices.min(0), vertices.max(0)
    points = box_grid(.5*(hi+lo), .5*(hi-lo), step).astype(np.float32)
    ray = np.array([.91287, .35137, .18433], np.float32)
    scene = cast(vertices, faces)
    first = scene.run(points, np.tile(ray, (len(points), 1)))
    a,b,c = np.moveaxis(vertices[faces], 1, 0)
    outward = np.cross(b-a,c-a)@ray > 0.
    inside = points[(first >= 0) & outward[np.maximum(first, 0)]]
    if not len(inside):
        raise ValueError(vessel["name"]+": no occupied samples")
    return inside


def in_voids(craft, points, margin=0.):
    out = np.zeros(len(points), bool)
    for radius, line in craft.voids:
        for a, b in zip(line, line[1:]):
            along = b-a
            t = np.clip((points-a)@along/(along@along), 0., 1.)
            # Flat ends, so the tank ahead of an engine can stand at its face.
            level = (points[:, 2] >= min(a[2], b[2])-margin) & (points[:, 2] <= max(a[2], b[2])+margin)
            out |= level & (np.linalg.norm(points-a-t[:, None]*along, axis=1) < radius+margin)
    return out


def surrounded(scene, points, rays=64, chunk=20000):
    """Share of directions that meet the group."""
    out = np.zeros(len(points), np.float32)
    if scene is None:
        return out
    fan = sphere(rays)
    for i in range(0, len(points), chunk):
        p = points[i:i+chunk].astype(np.float32)
        hit = scene.run(np.repeat(p, rays, 0), np.tile(fan, (len(p), 1)))
        out[i:i+chunk] = (np.asarray(hit).reshape(-1, rays) >= 0).mean(1)
    return out


def cloud(xyz, faces, step):
    """Points on the triangles no further apart than step."""
    out = []
    a, b, c = (xyz[faces[:, k]].astype(np.float64) for k in range(3))
    size = np.maximum(np.linalg.norm(b-a, axis=1), np.linalg.norm(c-a, axis=1))
    size = np.maximum(size, np.linalg.norm(c-b, axis=1))
    count = np.minimum(np.ceil(size/step).astype(int), 400)
    for n in np.unique(count):
        pick = count == n
        u, v = np.meshgrid(np.arange(n+1)/n, np.arange(n+1)/n, indexing="ij")
        keep = u+v <= 1+1e-9
        u, v = u[keep], v[keep]
        p = (a[pick][:, None]+(b-a)[pick][:, None]*u[None, :, None]+(c-a)[pick][:, None]*v[None, :, None])
        out.append(p.reshape(-1, 3))
    return np.concatenate(out) if out else np.zeros((0, 3))


class Grid:
    """Regular points. Axis order x, y, z."""
    def __init__(self, low, high, step):
        self.step = step
        self.low = np.asarray(low, float)
        self.shape = tuple(np.maximum(1, np.ceil((np.asarray(high)-low)/step-1e-6)).astype(int))
        self.axes = [self.low[k]+(np.arange(self.shape[k])+.5)*step for k in range(3)]

    def points(self):
        x, y, z = np.meshgrid(*self.axes, indexing="ij")
        return np.stack([x.ravel(), y.ravel(), z.ravel()], 1)

    def stamp(self, points, reach):
        """Cells within reach of the points, as a mask."""
        mask = np.zeros(self.shape, bool)
        at = np.floor((points-self.low)/self.step).astype(int)
        ok = ((at >= 0) & (at < self.shape)).all(1)
        at = np.unique(at[ok], axis=0)
        mask[tuple(at.T)] = True
        n = int(reach/self.step+1e-6)
        for axis in range(3):
            grown = mask.copy()
            for k in range(1, n+1):
                for way in (1, -1):
                    s = np.roll(mask, way*k, axis)
                    edge = [slice(None)]*3
                    edge[axis] = slice(0, k) if way > 0 else slice(-k, None)
                    s[tuple(edge)] = False
                    grown |= s
            mask = grown
        return mask


def smooth(t):
    t = min(1., max(0., t))
    return t*t*(3.-2.*t)


def turn(points, angle, axis):
    c, s = math.cos(angle), math.sin(angle)
    x, y, z = points[..., 0], points[..., 1], points[..., 2]
    if axis == "y":
        return np.stack([x*c+z*s, y, -x*s+z*c], -1)
    if axis == "x":
        return np.stack([x, y*c-z*s, z*c+y*s], -1)
    return np.stack([x*c-y*s, y*c+x*s, z], -1)


def gear_space(root, key, spec, step):
    """Points of wheels and struts over the whole travel, as in gear_pose()."""
    path = root/"data/gear"/(key+".json")
    if not path.exists():
        return simple_gear(spec)
    out = []
    for leg in json.loads(path.read_text("utf8"))["legs"]:
        w, r = leg["wheel"], leg["retract"]
        pivot, axle = np.array(leg["pivot"], float), np.array(leg["axle"], float)
        link = np.array(leg.get("upright_link", [0, 0, 0]), float)
        bogie = leg.get("bogie", {})
        # Tyre as rings on three planes, relative to the axle group centre.
        ring = np.linspace(0, 2*np.pi, 28, endpoint=False)
        disc = np.concatenate([np.stack([np.full(28, x), q*w["radius"]*np.cos(ring), q*w["radius"]*np.sin(ring)], 1)
                               for x in (-.5*w["width"], 0., .5*w["width"]) for q in (1., .75, .4)])
        n, gap = w["count"], w.get("spacing", 0.)
        across = ([k*(.5*w.get("centre_spacing", gap)+e*gap) for k in (-1, 1) for e in (0, 1)] if n == 4
                  else [(k-.5*(n-1))*gap for k in range(n)])
        shorten = r.get("shorten_m", 0.)-r.get("extend_m", 0.)
        t0, t1 = r.get("swivel_start", .08), r.get("swivel_end", .82)
        for travel in np.linspace(.0, .92, 47):
            fold = 1.-smooth((travel-.105)/.796)
            reach = math.sin(fold*math.pi)
            start = r.get("roll_start", 0.)
            tuck = smooth((fold-start)/(1.-start)) if start > 0. else fold
            pitch = math.radians(r["pitch_deg"]*fold+r.get("pitch_sine_deg", 0.)*reach)
            roll = math.radians(r["roll_deg"]*tuck+r.get("roll_sine_deg", 0.)*reach)
            swivel = math.radians(r.get("swivel_deg", 0.))*smooth((fold-t0)/(t1-t0))
            drawn = shorten*smooth((fold-.055)/(.82-r.get("draw_lead", 0.)))
            truck = math.radians(bogie.get("pitch_deg", 0.))*smooth(
                (fold-bogie.get("pitch_start", 0.))/(bogie.get("pitch_end", 1.)-bogie.get("pitch_start", 0.)))
            half = .5*(w.get("axles", 1)-1)*w.get("axle_spacing", 0.)
            high = bogie.get("journal_height_m", 0.)
            hung = []
            for row in range(w.get("axles", 1)):
                z = row*w.get("axle_spacing", 0.)-half
                centre = axle+[0., high*(1-math.cos(truck))-z*math.sin(truck),
                               half-high*math.sin(truck)+z*math.cos(truck)]
                for x in across:
                    hung.append(centre+turn(disc+[x, 0., 0.], swivel, "y"))
            strut = pivot+(axle-pivot)*np.linspace(0, 1, 24)[:, None]
            thick = .16*w["radius"]
            hung += [strut+[a*thick, 0., b*thick] for a, b in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1))]
            p = np.concatenate(hung)-pivot-link
            p[:, 1] += drawn
            out.append(pivot+link+turn(turn(p, roll, "z"), pitch, "x"))
    return np.concatenate(out)


def simple_gear(spec):
    """Default legs of gear_pose() for a type without its own table."""
    height, nose, main, track = spec["contact_m"]
    ring = np.linspace(0, 2*np.pi, 28, endpoint=False)
    out = []
    for side in (0, -1, 1):
        radius = .33 if side else .228
        disc = np.concatenate([np.stack([np.full(28, x*radius*.68), q*radius*np.cos(ring), q*radius*np.sin(ring)], 1)
                               for x in (-.5, 0, .5) for q in (1., .75, .4)])
        axle = np.array([side*track, radius-height, main if side else nose])
        tiger = spec["form"] == "tiger"
        pivot = np.array([side*(track-(.07 if tiger else -.015)), -.25 if side else -.395, main+.066 if side else nose-.11])
        for travel in np.linspace(0, .92, 47):
            fold = 1.-smooth((travel-.105)/.796)
            p = np.concatenate([axle+disc, pivot+(axle-pivot)*np.linspace(0, 1, 24)[:, None]])-pivot
            out.append(pivot+turn(turn(p, -side*fold*1.57, "z"), (.06 if side else 1.84)*fold, "x"))
    return np.concatenate(out)


class Airframe:
    """What fills the inside of one type."""
    def __init__(self, root, folder, key, spec, fits, step=None):
        self.key, self.spec, self.plan = key, spec, spec["plan"]
        path = root/"data/shells"/(key+".json")
        self.shell = json.loads(path.read_text("utf8")) if path.exists() else {}
        self.barrel = self.shell.get("barrel")
        big = spec["role"] in ("liner", "transport", "bomber")
        self.step = step or (.08 if big else .03)
        self.margin = .02 if not big else .08
        # Places where an earlier layout could be seen from outside.
        self.leaks, self.room, self.spars = {"wing": [], "body": []}, None, None
        self.xyz, self.group, shells = load(folder, key)
        nodes = json.loads((folder/(key+".json")).read_text("utf8"))["nodes"]
        pose=clean_pose(folder,key)
        self.carriers = carrier_poses(nodes,pose)
        self.accessories={}
        for index,node in enumerate(nodes):
            tag={"flap":"flap","fixed wing tank":"fixed"}.get(node["name"])
            if not tag:continue
            frame=()
            if index in pose:
                base=np.asarray(node["absolute"],float).reshape(4,3)
                now=pose[index]
                basis=np.linalg.solve(base[:3],now[:3])
                frame=(basis,now[3]-base[3]@basis)
            self.accessories.setdefault((node["part"],tag),frame)
        self.edges = swept_edges(root, folder, key, spec, nodes)
        self.shells = {k: (cast(self.xyz, v), self.xyz[np.unique(v)].min(0), self.xyz[np.unique(v)].max(0))
                       for k, v in shells.items()}
        self.scene = {k: cast(self.xyz, v) for k, v in self.group.items()}
        self.scene["all"] = cast(self.xyz, np.concatenate([self.group[k] for k in ("skin", "cabin", "engine", "well")]))
        self.scene["assembled"] = cast(self.xyz,np.concatenate([self.group[k] for k in
            ("skin","cabin","engine","well","trays")])) if len(self.group["trays"]) else self.scene["all"]
        self.fine = {k: cloud(self.xyz, self.group[k], .5*self.step) for k in ("cabin", "engine", "well")}
        self.gear = gear_space(root, key, spec, self.step)
        self.boxes = [r for r in fits if not r[0].startswith(("tank","transfer"))]
        # Ducts and engines that exist but are not drawn.
        path = fuel_tanks.table(root/"data").get(key, {}).get("fit", {}).get("voids", [])
        self.voids = [(r, np.array([[side*x, y, z] for x, y, z in line], float))
                      for r, *line in path for side in ((-1, 1) if any(p[0] for p in line) else (1,))]
        points = np.concatenate([self.fine["cabin"], np.zeros((0, 3))])
        self.cabin = (points.min(0), points.max(0)) if len(points) else None

    def survey(self, grid, margin=None):
        """Masks of everything that keeps fuel out, on the grid."""
        margin = self.margin if margin is None else margin
        points = grid.points()
        shape = grid.shape
        out = {}
        out["outside"] = outside(self, points).reshape(shape)
        for k in ("engine", "well", "cabin"):
            near = grid.stamp(self.fine[k], margin) if len(self.fine[k]) else np.zeros(shape, bool)
            out[k] = near | enclosed(self, k, points).reshape(shape)
        out["engine"] |= in_voids(self, points, margin).reshape(shape)
        if not self.scene:
            floor = -.25*self.radius if self.spec["role"] == "liner" else 99.
            z = points[:, 2].reshape(shape)
            y = points[:, 1].reshape(shape)
            out["cabin"] |= (z < self.cabin[1][2]) | (y > floor)
        elif self.spec["role"] == "liner":
            # No fuel over the cabin floor. The space over the ceiling panels is empty, but not for this.
            y = points[:, 1].reshape(shape)
            for k in range(shape[2]):
                if out["cabin"][:, :, k].any():
                    out["cabin"][:, :, k] |= y[:, :, k] > y[:, :, k][out["cabin"][:, :, k]].min()
        out["gear"] = grid.stamp(self.gear, margin)
        units = np.zeros(shape, bool)
        p = points.reshape(*shape, 3)
        for _, _, centre, half in self.boxes:
            units |= (np.abs(p-centre) < np.array(half)+.5*grid.step).all(-1)
        out["equipment"] = units
        return out


class Plain(Airframe):
    """A type without a mesh: a round body, a simple cabin, and engines by thrust.

    The outline is the one in tests/test_installations.py. Nothing here can be
    seen in the game, so the fit is only as good as these assumptions.
    """
    def __init__(self, root, key, spec, fits):
        self.key, self.spec, self.plan = key, spec, spec["plan"]
        self.shell, self.barrel, self.scene, self.shells = {}, None, None, {}
        self.edges = []
        self.leaks, self.room, self.spars = {"wing": [], "body": []}, None, None
        big = spec["role"] in ("liner", "transport", "bomber")
        self.step, self.margin = (.08, .08) if big else (.04, .02)
        self.fine = {k: np.zeros((0, 3)) for k in ("cabin", "engine", "well")}
        self.gear = simple_gear(spec)
        self.boxes = [r for r in fits if not r[0].startswith(("tank","transfer"))]
        self.radius, self.nose, self.length = spec["body_radius"], spec["nose_m"], spec["length_m"]
        eye = spec["eye_m"][0]
        r = self.radius
        z = np.array([self.nose, eye+(3. if big else 1.4)])
        self.cabin = (np.array([-r, -r, z[0]]), np.array([r, r, z[1]]))
        self.voids = []
        power = {row["id"]: row for row in fleet_rows(root)}
        for engine in spec["engines"]:
            x, y, aft = engine["point"][1], engine["point"][2], engine["point"][0]
            if abs(x) > self.plan["ribs"][0][0] or big and abs(x) > r:
                continue
            thrust = float(power.get(engine["id"], {}).get("dry_kn") or 50.)
            girth = .46*math.sqrt(thrust/50.)
            front = aft-4.2*(girth/.46)**.8
            self.voids.append((girth, np.array([[x, y, front], [x, y, aft+1.2]])))
            if not big:
                self.voids.append((.8*girth, np.array([[x, y, z[1]], [x, y, front]])))

    def beyond(self, points):
        """Outside the round body and outside the wing profile."""
        along = points[:, 2]-self.nose
        r = self.radius
        s, tail = np.clip(along/(4.4*r), 0, 1), np.clip((self.length-along)/(6*r), 0, 1)
        out = np.hypot(points[:, 0], points[:, 1]) > r*(1-(1-s)**2)*tail
        ribs = np.array([row[:5] for row in self.plan["ribs"]])
        x = np.abs(points[:, 0])
        lead, trail, height, thick = (np.interp(x, ribs[:, 0], ribs[:, k]) for k in range(1, 5))
        u = np.clip((points[:, 2]-lead)/(trail-lead), 0, 1)
        inside = (x >= ribs[0, 0]) & (x <= ribs[-1, 0]) & (np.abs(points[:, 1]-height) <= .5*fuel_tanks.profile(u)*thick)
        return out & ~inside

    def bounds(self):
        r = self.radius
        return np.array([-r, -r, self.nose]), np.array([r, r, self.nose+self.length])


def fleet_rows(root):
    import csv
    with (root/"data/powerplants.csv").open(encoding="utf8") as source:
        rows = list(csv.DictReader(source))
    with (root/"data/engines.json").open(encoding="utf8") as source:
        rows += [dict(id=k, dry_kn=v["mil_kn"]) for k, v in json.load(source).items()]
    return rows


def open_craft(root, folder, key, spec, fits):
    if (folder/(key+".bin")).exists():
        return Airframe(root, folder, key, spec, fits)
    return Plain(root, key, spec, fits)


def box_grid(centre, half, step):
    centre, half = np.array(centre, float), np.array(half, float)
    n = np.clip(np.ceil(2*half/step).astype(int), 3, 60)
    axes = [centre[k]-half[k]+(np.arange(n[k])+.5)*2*half[k]/n[k] for k in range(3)]
    x, y, z = np.meshgrid(*axes, indexing="ij")
    return np.stack([x.ravel(), y.ravel(), z.ravel()], 1)


def hits(craft, points, tolerance=None):
    """Share of the points of a tank that lie in each forbidden space."""
    from scipy.spatial import cKDTree
    near = .5*craft.step if tolerance is None else tolerance
    out = {"outside": float(outside(craft, points).mean())}
    for k in ("engine", "well", "cabin"):
        inside = enclosed(craft, k, points)
        if k == "engine":
            inside |= in_voids(craft, points)
        out[k] = float(inside.mean())
    def touch(cloud):
        return float((cKDTree(cloud).query(points, distance_upper_bound=near)[0] < near).mean()) if len(cloud) else 0.
    out["gear"] = touch(craft.gear)
    inside = np.zeros(len(points), bool)
    for _, _, centre, half in craft.boxes:
        inside |= (np.abs(points-centre) < half).all(1)
    out["equipment"] = float(inside.mean())
    return out


def wing_points(plan, bay, side, step=(24, 16, 5)):
    """Points inside a spar bay and the volume they stand for."""
    ribs = plan["ribs"]
    out, mean = [], fuel_tanks.fullness(bay["front"], bay["back"])
    for i in range(step[0]):
        x = bay["inner_m"]+(i+.5)/step[0]*(bay["outer_m"]-bay["inner_m"])
        _, lead, trail, height, thick = fuel_tanks.between(ribs, x)[:5]
        for j in range(step[1]):
            u = bay["front"]+(j+.5)/step[1]*(bay["back"]-bay["front"])
            for k in range(step[2]):
                v = ((k+.5)/step[2]-.5)*thick*bay["depth_fraction"]*fuel_tanks.profile(u)/mean
                out.append([side*x, height+v, lead+u*(trail-lead)])
    return np.array(out)


def wing_skins(plan, bay, side, step=(60, 30)):
    """Points on every wall of a spar bay: both skins, the end ribs and the spars."""
    ribs, mean = plan["ribs"], fuel_tanks.fullness(bay["front"], bay["back"])
    nx = max(step[0], int((bay["outer_m"]-bay["inner_m"])/.04))
    out = []
    for i in range(nx+1):
        x = bay["inner_m"]+i/nx*(bay["outer_m"]-bay["inner_m"])
        _, lead, trail, height, thick = fuel_tanks.between(ribs, x)[:5]
        for j in range(step[1]+1):
            u = bay["front"]+j/step[1]*(bay["back"]-bay["front"])
            # The drawn cell stops 1.2% of its depth short of this on each side.
            half = .488*thick*bay["depth_fraction"]*fuel_tanks.profile(u)/mean
            for v in np.linspace(-1., 1., 7) if i in (0, nx) or j in (0, step[1]) else (-1., 1.):
                out.append([side*x, height+v*half, lead+u*(trail-lead)])
    return np.array(out)


def rows_of(root):
    fleet = json.loads((root/"data/fleet.json").read_text("utf8"))
    fits = json.loads((root/"data/installations.json").read_text("utf8"))
    return fleet, fits


def slits(craft, xs, us, fine=(8, 24)):
    """Cells of the wing table under an open joint: behind a slat, beside a
    fold. A joint is a line of leaks, a single leak is a seam of the mesh."""
    ribs, nx, nu = craft.plan["ribs"], len(xs)-1, len(us)-1
    x = np.interp((np.arange(nx*fine[0])+.5)/fine[0], np.arange(nx+1), xs)
    u = np.interp((np.arange(nu*fine[1])+.5)/fine[1], np.arange(nu+1), us)
    rows = np.array([fuel_tanks.between(ribs, v)[:5] for v in x])
    points = np.stack([np.repeat(x[:, None], len(u), 1), np.repeat(rows[:, 3:4], len(u), 1),
                       rows[:, 1:2]+(rows[:, 2]-rows[:, 1])[:, None]*u[None]], 2).reshape(-1, 3)
    leak = np.zeros(len(points), bool)
    for side in (1., -1.):
        p = (points*[side, 1., 1.]).astype(np.float32)
        for up in (1., -1.):
            leak |= np.asarray(craft.scene["all"].run(p, np.tile(np.float32([0., up, 0.]), (len(p), 1)))) < 0
    leak = leak.reshape(len(x), len(u))
    from scipy.ndimage import maximum_filter1d, uniform_filter1d
    out = np.zeros((nx, nu), bool)
    for axis, run in ((0, 3*fine[0]), (1, 4*fine[1])):
        line = uniform_filter1d(maximum_filter1d(leak, 5, axis=1-axis).astype(float), run, axis=axis) > .6
        line = maximum_filter1d(line & maximum_filter1d(leak, 5, axis=1-axis), (fine[1] if axis == 0 else fine[0])//3*2+1, axis=1-axis)
        out |= line.reshape(nx, fine[0], nu, fine[1]).any((1, 3))
    return out


def spar_table(craft, xs, us):
    """Volume of each cell of the wing table, and the cells that something closes."""
    ribs, nx, nu = craft.plan["ribs"], len(xs)-1, len(us)-1
    points, walls, volume, thin = [], [], np.zeros((nx, nu)), np.zeros((nx, nu), bool)
    for i in range(nx):
        x = .5*(xs[i]+xs[i+1])
        _, lead, trail, height, thick = fuel_tanks.between(ribs, x)[:5]
        for j in range(nu):
            u = .5*(us[j]+us[j+1])
            volume[i, j] = (xs[i+1]-xs[i])*(us[j+1]-us[j])*(trail-lead)*thick
            # No tank goes into a tip thinner than a hand.
            thin[i, j] = thick < .055
            for v in (-.3, 0., .3):
                points.append([x, height+v*thick, lead+u*(trail-lead)])
            # The walls of a bay that fills the section, a little oversize.
            for v in (-.466, .466):
                walls.append([x, height+v*thick*fuel_tanks.profile(u), lead+u*(trail-lead)])
    points = np.array(points)
    from scipy.spatial import cKDTree
    bad = outside(craft, points)
    for k in ("engine", "well", "cabin"):
        bad |= enclosed(craft, k, points)
    bad |= in_voids(craft, points, craft.margin)
    for cloud in (craft.gear, craft.fine["well"], craft.fine["engine"]):
        if len(cloud):
            bad |= cKDTree(cloud).query(points, distance_upper_bound=craft.margin)[0] < craft.margin
    for _, _, centre, half in craft.boxes:
        bad |= (np.abs(points-centre) < np.array(half)+.02).all(1)
    # The right wing stands for both. Require the mirrored point as well.
    bad = (bad.reshape(nx, nu, 3).any(2) | thin).astype(int)
    if craft.scene:
        walls = np.array(walls)
        shown = exposed(craft, walls) | exposed(craft, walls*[-1., 1., 1.])
        bad[shown.reshape(nx, nu, 2).any(2) | slits(craft, xs, us)] = 10**6
        # The end rib of the wing is a wall of the airframe, not of a tank.
        bad[-1] = 10**6
    for inner, outer, hinge in craft.edges:
        span = (xs[1:] > inner) & (xs[:-1] < outer)
        bad[np.ix_(span, us[:-1] < hinge+fuel_tanks.HINGE_CLEARANCE)] = 10**6
    # A unit smaller than one cell of this table still blocks the cell.
    for _, _, centre, half in craft.boxes:
        for i in range(nx):
            if xs[i]-.02 < abs(centre[0])+half[0] and xs[i+1]+.02 > abs(centre[0])-half[0]:
                rows = [fuel_tanks.between(ribs, x) for x in (xs[i], xs[i+1])]
                if min(abs(centre[1]-r[3]) for r in rows)-half[1] < .5*max(r[4] for r in rows):
                    low = min((centre[2]-half[2]-.02-r[1])/(r[2]-r[1]) for r in rows)
                    high = max((centre[2]+half[2]+.02-r[1])/(r[2]-r[1]) for r in rows)
                    bad[i, (us[1:] > low) & (us[:-1] < high)] = 10**6
    return volume, bad


def wing_room(craft, count=6, nx=48, nu=32):
    """Free bays between the spars, the largest first: volume at full depth and limits.
    The wells and nacelles in a wing leave several."""
    ribs, hinge = craft.plan["ribs"], craft.plan["hinge"]
    xs = np.linspace(ribs[0][0], ribs[-1][0], nx+1)
    us = np.linspace(.10, min(.70, hinge-.04), nu+1)
    if craft.spars is None:
        craft.spars = spar_table(craft, xs, us)
    volume, bad = craft.spars
    bad = bad.copy()
    for x, u in craft.leaks["wing"]:
        bad[min(nx-1, max(0, int(np.searchsorted(xs, x))-1)), min(nu-1, max(0, int(np.searchsorted(us, u))-1))] = 10**6
    total = np.pad(volume.cumsum(0).cumsum(1), ((1, 0), (1, 0)))
    c, d = (q.ravel() for q in np.meshgrid(np.arange(nu), np.arange(1, nu+1), indexing="ij"))
    keep = d-c >= 4
    c, d = c[keep], d[keep]
    out = []
    for _ in range(count):
        holes = np.pad(bad.cumsum(0).cumsum(1), ((1, 0), (1, 0)))
        best = (0., None)
        for a in range(nx-1):
            for b in range(a+2, nx+1):
                v = total[b, d]-total[a, d]-total[b, c]+total[a, c]
                n = holes[b, d]-holes[a, d]-holes[b, c]+holes[a, c]
                v = np.where(n <= .004*(b-a)*(d-c), v, 0.)
                k = int(v.argmax())
                if v[k] > best[0]:
                    best = (float(v[k]), (a, b, int(c[k]), int(d[k])))
        if best[1] is None or (out and best[0] < .12*out[0][0]):
            break
        a, b, e, f = best[1]
        bad[a:b, e:f] = 10**6
        out.append((best[0], dict(inner_m=float(xs[a]), outer_m=float(xs[b]), front=float(us[e]), back=float(us[f]))))
    return out


def body_room(craft):
    """Free cross-sections between the wing roots, station by station."""
    root = craft.plan["ribs"][0][0]
    if not craft.scene:
        low, high = craft.bounds()
        root = craft.radius
        return room_in(craft, low, high, root)
    solid = craft.xyz[np.unique(np.concatenate([craft.group["skin"], craft.group["cabin"]]))]
    solid = solid[np.abs(solid[:, 0]) < root+.02]
    low, high = solid.min(0), solid.max(0)
    if craft.barrel:
        low[1], high[1] = min(r[2] for r in craft.barrel)-.6, max(r[3] for r in craft.barrel)
        low[2], high[2] = craft.barrel[0][0], craft.barrel[-1][0]
    return room_in(craft, low, high, root)


def room_in(craft, low, high, root):
    if craft.room is None:
        craft.room = free_in(craft, low, high, root)
    grid, free, hull, masks = craft.room
    free = free.copy()
    for point in craft.leaks["body"]:
        free[tuple(min(n-1, max(0, int((v-o)/grid.step))) for n, v, o in zip(grid.shape, point, grid.low))] = False
    free &= free[::-1]
    return grid, free, hull, masks


def free_in(craft, low, high, root):
    # In double precision, or the grid gets an odd column and loses its symmetry.
    low, high = np.array(low, float), np.array(high, float)
    half = max(1, int(round(root/craft.step)))
    low[0], high[0] = -half*craft.step, half*craft.step
    grid = Grid(low, high, craft.step)
    masks = craft.survey(grid)
    hull = ~masks["outside"]
    # Leave the skin and its frames their depth, in every direction.
    edge = masks["outside"].copy()
    for axis in (0, 1, 2):
        grown = edge.copy()
        for way in (1, -1):
            moved = np.roll(edge, way, axis)
            ends = [slice(None)]*3
            ends[axis] = 0 if way > 0 else -1
            moved[tuple(ends)] = True
            grown |= moved
        edge = grown
    masks["outside"] = edge
    free = np.ones(grid.shape, bool)
    for mask in masks.values():
        free &= ~mask
    return grid, free, hull, masks


def survey(root, folder, keys):
    fleet, fits = rows_of(root)
    for key in keys:
        spec = fleet[key]
        need = fuel_tanks.rated_kg(spec)/fuel_tanks.DENSITY*1000.
        craft = open_craft(root, folder, key, spec, fits.get(key, []))
        wing = wing_room(craft)
        print(f"{key}: needs {need:.0f} l, wing bays at full depth " +
              ", ".join(f"2 x {1000*v:.0f} l {[round(q, 2) for q in bay.values()]}" for v, bay in wing))
        grid, free, hull, masks = body_room(craft)
        cell = 1000*craft.step**3
        print("   cabin", None if not craft.cabin else [v.round(2).tolist() for v in craft.cabin])
        n = max(1, int(round((.5 if craft.step < .06 else 1.5)/craft.step)))
        for k in range(0, grid.shape[2], n):
            part = slice(k, k+n)
            blocked = {m: round(100*float((v[:, :, part] & hull[:, :, part]).sum()/max(1, hull[:, :, part].sum())))
                       for m, v in masks.items()}
            print(f"  {grid.axes[2][k]:6.1f} {cell*hull[:, :, part].sum():5.0f}/{cell*free[:, :, part].sum():<5.0f}"
                  + " ".join(f"{m[:3]}{v}" for m, v in blocked.items() if v > 9))
        sys.stdout.flush()


def pack(free, grid, length, picks=3, least=.012):
    """Boxes that fill the free sections, frame bay by frame bay. Pairs are mirrored."""
    nx, ny, nz = free.shape
    half = nx//2
    assert nx == 2*half
    n = max(1, int(round(length/grid.step)))
    x0, x1 = (q.ravel() for q in np.meshgrid(np.arange(half), np.arange(1, half+1), indexing="ij"))
    keep = x1-x0 >= 2
    x0, x1 = x0[keep], x1[keep]
    y0, y1 = (q.ravel() for q in np.meshgrid(np.arange(ny), np.arange(1, ny+1), indexing="ij"))
    keep = y1-y0 >= 3
    y0, y1 = y0[keep], y1[keep]
    out = []
    for k in range(0, nz-n+1, n):
        face = free[half:, :, k:k+n].all(2)
        boxes = []
        for _ in range(picks):
            holes = np.pad((~face).cumsum(0).cumsum(1), ((1, 0), (1, 0)))
            gap = (holes[x1][:, y1]-holes[x0][:, y1]-holes[x1][:, y0]+holes[x0][:, y0])
            area = np.where(gap == 0, (x1-x0)[:, None]*(y1-y0)[None], 0)
            at = np.unravel_index(int(area.argmax()), area.shape)
            if area[at]*grid.step**2 < least:
                break
            a, b, c, d = x0[at[0]], x1[at[0]], y0[at[1]], y1[at[1]]
            face[a:b, c:d] = False
            low, high = grid.low[1]+c*grid.step, grid.low[1]+d*grid.step
            z = grid.low[2]+(k+.5*n)*grid.step
            if a == 0:
                boxes.append(([0., .5*(low+high), z], [b*grid.step, .5*(high-low), .5*n*grid.step]))
            else:
                for side in (-1, 1):
                    boxes.append(([side*.5*(a+b)*grid.step, .5*(low+high), z],
                                  [.5*(b-a)*grid.step, .5*(high-low), .5*n*grid.step]))
        out.append(boxes)
    return out


def volume_of(boxes):
    return sum(8.*math.prod(h) for _, h in boxes)


def seat_wings(craft, room, need, reach):
    """Shrink the free bays to the volume of one wing tank. Outboard ends go first."""
    ribs, left, bays = craft.plan["ribs"], need, []
    for full, bay in room:
        if left <= 1e-6:
            break
        depth = reach*fuel_tanks.fullness(bay["front"], bay["back"])

        def held(outer):
            return fuel_tanks.wing_bay(ribs, bay["inner_m"], outer, bay["front"], bay["back"], depth)[0]
        outer = bay["outer_m"]
        if held(outer) > left:
            outer = fuel_tanks.solve(held, left, bay["inner_m"]+.01, outer, "wing bay")
        bays.append(dict(bay, outer_m=outer, depth_fraction=depth))
        left -= held(outer)
    return bays, left


def windows(slices, sizes, need, parts=4):
    """Every run of frame bays that holds the fuel, with its volume and first
    moment. The bulkheads at both ends may stand inside a frame bay."""
    for i in range(len(slices)):
        for cut in range(parts):
            if not sizes[i]:
                break
            total, flat = 0., []
            for k, (boxes, size) in enumerate(zip(slices[i:], sizes[i:])):
                if not size:
                    continue
                front = cut/parts if k == 0 else 0.
                part = min(1.-front, (need-total)/size)
                for c, h in boxes:
                    flat.append(([c[0], c[1], c[2]+h[2]*(2.*front+part-1.)], [h[0], h[1], part*h[2]]))
                total += part*size
                if total >= need*(1-1e-9):
                    break
            if total < need*(1-1e-6):
                if cut:
                    break
                return
            yield flat, total, sum(8*math.prod(h)*c[2] for c, h in flat)


def joined(boxes, seams):
    """Run equal boxes of neighbouring frames together, but not across a joint of the airframe."""
    cells = []
    for c, h in boxes:
        for k, (p, q) in enumerate(cells):
            if (abs(p[0]-c[0])+abs(p[1]-c[1])+abs(q[0]-h[0])+abs(q[1]-h[1]) < 1e-6 and
                    abs(p[2]+q[2]-c[2]+h[2]) < 1e-6 and not any(p[2] < seam < c[2]+h[2] for seam in seams)):
                front, back = p[2]-q[2], c[2]+h[2]
                cells[k] = ([p[0], p[1], .5*(front+back)], [q[0], q[1], .5*(back-front)])
                break
        else:
            cells.append((c, h))
    return cells


def fit(root, folder, key, entry, craft=None):
    """Lay the tanks out, look at them from outside, and give up the places that show."""
    fleet, fits = rows_of(root)
    spec = fleet[key]
    craft = craft or open_craft(root, folder, key, spec, fits.get(key, []))
    for turn in range(40):
        text = io.StringIO()
        with contextlib.redirect_stdout(text):
            made = lay_out(craft, spec, key, entry)
        wing, body = showing(craft, made.get("wing", []), made.get("root", []), [c[1:] for c in made.get("cells", [])])
        if not wing and not body:
            break
        craft.leaks["wing"] += wing
        craft.leaks["body"] += body
    print(text.getvalue(), end="")
    print(f"   {turn+1} layouts"+(f", STILL SHOWS {len(wing)} wing and {len(body)} body points" if wing or body else ""))
    return made


def lay_out(craft, spec, key, entry):
    """Body cells and wing bays that hold the rated fuel of one type."""
    ribs = craft.plan["ribs"]
    big = spec["role"] in ("liner", "transport", "bomber")
    rated = fuel_tanks.rated_kg(spec)/fuel_tanks.DENSITY*fuel_tanks.EXPANSION
    room = wing_room(craft)
    print(f"{key}: {1000*rated:.0f} l wanted; wing " +
          ", ".join(f"{1000*v:.0f} l {[round(q, 2) for q in b.values()]}" for v, b in room))
    if "outer_m" in entry:
        # The tank is known to reach this far.
        room = [(size, dict(bay, outer_m=min(bay["outer_m"], entry["outer_m"]))) for size, bay in room]
    if "inner_m" in entry:
        room = [(size, dict(bay, inner_m=max(bay["inner_m"], entry["inner_m"]))) for size, bay in room]
    # Share of the depth between the skins that a bay may fill.
    ceiling = entry.get("wing_depth", .92)

    def deep(bay):
        return ceiling*fuel_tanks.fullness(bay["front"], bay["back"])

    limit = sum(fuel_tanks.wing_bay(ribs, *b.values(), deep(b))[0] for _, b in room)
    if "litres" not in entry and big and spec["role"] != "liner" and limit >= .5*rated:
        share = .5  # room for everything between the spars
    elif "litres" in entry:
        share = entry["litres"][0]/sum(entry["litres"])
    else:
        # Unpublished split: bays in the wing filled to 0.7 of the profile depth.
        share = min(.5 if big else .2, limit*.8/rated)
    wing, body, lost = share*rated, (1.-2.*share)*rated, 0.
    cells, root_bays = [], []
    if body > 1e-6:
        grid, free, hull, masks = body_room(craft)
        low, high = entry.get("window", [None, None])
        if low is None:
            if spec["role"] == "liner":
                _, lead, trail = ribs[0][:3]
                low, high = lead+.10*(trail-lead), lead+.68*(trail-lead)
            else:
                low, high = (craft.cabin[1][2] if craft.cabin else grid.axes[2][0]), grid.axes[2][-1]
        z = grid.axes[2]
        free[:, :, (z < low) | (z > high)] = False
        for name, test in (("floor", grid.axes[1] < entry.get("low_m", -99.)), ("roof", grid.axes[1] > entry.get("high_m", 99.))):
            free[:, test, :] = False
        slices = pack(free, grid, entry.get("frame_m", 1.12 if big else .4), entry.get("picks", 3 if big else 4),
                      .1 if big else .012)
        sizes = [volume_of(b) for b in slices]
        need = body
        if sum(sizes) < need and spec["role"] == "liner":
            # The rest of the centre tank lies in the roots of the wing box.
            first = room[0][1]
            def held(x):
                return 2*fuel_tanks.wing_bay(ribs, first["inner_m"], x, first["front"], first["back"], deep(first))[0]
            x = fuel_tanks.solve(held, need-sum(sizes), first["inner_m"]+.01, first["outer_m"], key+" centre tank")
            root_bays = [dict(first, outer_m=x, depth_fraction=deep(first))]
            room[0] = (room[0][0], dict(first, inner_m=x))
            need = sum(sizes)
        print(f"   body {1000*body:.0f} l wanted, {1000*sum(sizes):.0f} l packed, {1000*free.sum()*grid.step**3:.0f} l free "
              f"in {low:.2f}..{high:.2f}")
        if sum(sizes) < need*.9999:
            print("   SHORT in the body")
            need = sum(sizes)*.9999
            if "litres" in entry and not wing:
                # Known to have no fuel in the wing.
                lost, rated = rated-need, need
            else:
                wing = .5*(rated-need)
            share = wing/rated
    # The real bays run far out with a thin layer or stop short with a deep
    # one. Take the pair of bays and body cells that keeps the fuel nearest
    # to the mass centre of the aircraft.
    best, bays, left, cells = None, [], 0., []
    limit = sum(fuel_tanks.wing_bay(ribs, *b.values(), deep(b))[0] for _, b in room)
    depths = [ceiling] if wing <= 1e-6 or limit <= wing else np.linspace(max(.2, 1.001*ceiling*wing/limit), ceiling, 1 if "outer_m" in entry else 9)
    for reach in depths:
        chosen, rest = seat_wings(craft, room, wing, float(reach)) if wing > 1e-6 else ([], 0.)
        moment = held = 0.
        for bay in chosen:
            v, c = fuel_tanks.wing_bay(ribs, *(bay[k] for k in fuel_tanks.BAY))
            moment, held = moment+2*v*c[2], held+2*v
        for flat, amount, at in windows(slices, sizes, need) if body > 1e-6 else [([], 0., 0.)]:
            centre = (moment+at)/(held+amount)
            error = round(rest, 4), abs(centre-entry.get("centre_m", 0.))
            if best is None or error < best[0]:
                best = error, centre
                bays, left, cells = chosen, rest, flat
    assert best, key+": no window"
    if left > 1e-6:
        print(f"   SHORT in the wing by {2000*left:.0f} l")
    cells = joined(cells, craft.shell.get("seams") or [])
    print(f"   {len(cells)} cells"+(f" {cells[0][0][2]-cells[0][1][2]:.2f}..{cells[-1][0][2]+cells[-1][1][2]:.2f}" if cells else "") +
          f", wing {[[round(b['outer_m'], 1), round(b['depth_fraction'], 2)] for b in bays]}, all fuel centred at {best[1]:.2f} m")
    seams = craft.shell.get("seams") or [-1e9, 1e9]
    made = dict(short=max(0, round(1000*lost+2000*left-1000*(rated+lost)*(1.-1./fuel_tanks.EXPANSION))), share=[round(share, 5), round(share, 5), round(1-2*share, 5)])
    if bays:
        made["wing"] = [{k: round(v, 4) for k, v in b.items()} for b in bays]
    if root_bays:
        made["root"] = [{k: round(v, 4) for k, v in b.items()} for b in root_bays]
    if cells:
        made["cells"] = [[fuel_tanks.NOSE if c[2] < seams[0] else fuel_tanks.TAIL if c[2] > seams[1] else fuel_tanks.KEEL,
                          [round(v, 4) for v in c], [math.floor(v*1e4-.6)/1e4 for v in h]] for c, h in cells]
    return made


def census(root, folder, keys):
    fleet, fits = rows_of(root)
    rows = []
    for key in keys:
        spec = fleet[key]
        need = fuel_tanks.rated_kg(spec)/fuel_tanks.DENSITY*1000.
        craft = open_craft(root, folder, key, spec, fits.get(key, []))
        layout = fuel_tanks.layout(key, spec, data=root/"data")
        for n in range(3):
            share, volume = layout["tanks"][n]["share"], 1000*layout["volume"][n]
            if n < 2:
                points = [wing_points(spec["plan"], bay, 2*n-1) for bay in layout["wing"]]
            else:
                points = [box_grid(c, h, craft.step) for _, c, h, _ in layout["cells"]]
                points += [carried(craft,v["part"],chamber_samples(v, craft.step)) for v in layout["chambers"]]
                points += [wing_points(spec["plan"], bay, side) for bay in layout["root"] for side in (-1, 1)]
            if n<2:
                points += [panel_points(craft,p,2*n-1,chamber_samples(p,craft.step))
                           for p in layout["panels"] if p["style"]!="rib"]
            if not points:
                continue
            points = np.concatenate(points)
            faults = {k: round(v, 3) for k, v in hits(craft, points).items() if v > .002}
            gap = fuel_tanks.hinge_gap(craft.edges, layout["wing" if n < 2 else "root"])
            if gap is not None and gap < 0.:
                faults["leading edge"] = -gap
            rows.append(dict(aircraft=key, seen=stands_out(craft, layout, n), tank=n+1, litres=volume, need=share*need,
                             at=[round(float(v), 2) for v in layout["tanks"][n]["center"]], faults=faults))
        ours = [r for r in rows if r["aircraft"] == key]
        held = sum(r["litres"] for r in ours)
        print(f"{key}: holds {held:.0f} of {need:.0f} l, {held/need:.0%}")
        for r in ours:
            print(f"   tank {r['tank']} {r['litres']:.0f} l for {r['need']:.0f} l at {r.get('at')} {r['faults']}"+(f" {r['seen']} wall points seen from outside" if r["seen"] else ""))
        sys.stdout.flush()
    return rows


def write(path, table):
    """One line for each bay and cell, so a change can be read."""
    def dump(v):
        return json.dumps(v, ensure_ascii=False)
    out = ["{", ' "about": '+dump(table["about"])+",", ' "aircraft": {']
    for i, (key, entry) in enumerate(table["aircraft"].items()):
        out.append(f"  {dump(key)}: {{")
        lines = []
        for k, v in entry.items():
            if k in ("wing", "root", "cells"):
                lines.append(f"   {dump(k)}: [\n"+",\n".join("    "+dump(r) for r in v)+"]")
            else:
                lines.append(f"   {dump(k)}: {dump(v)}")
        out.append(",\n".join(lines))
        out.append("  }"+("," if i+1 < len(table["aircraft"]) else ""))
    path.write_text("\n".join([*out, " }", "}", ""]), "utf8")


def adopt(root, folder):
    """Take the fits in a folder into data/fuel-tanks.json and move the pump bays in data/installations.json."""
    path = root/"data/fuel-tanks.json"
    table = json.loads(path.read_text("utf8"))
    fleet, _ = rows_of(root)
    done = {}
    for key, spec in fleet.items():
        if not (folder/(key+".json")).exists():
            # No new fit for this type. Keep what it has.
            done[key] = table["aircraft"][key]
            continue
        made = json.loads((folder/(key+".json")).read_text("utf8"))[key]
        old = table["aircraft"].get(key, {})
        entry = dict(kind=old.get("kind", "fitted"), source=old.get("source", "没有公开的分箱数据，按机体内的可用空间拟合"),
                     order=old.get("order") or [1, 1, 1], fit=old.get("fit"), short=made.pop("short", 0), **made)
        if "cells" not in made:
            # A new wing keeps the closed body chambers and their fittings.
            entry.update({k: old[k] for k in ("form", "pickup", "feed", "ports") if k in old})
        volume = fuel_tanks.layout(key, spec, entry)["volume"]
        rated = fuel_tanks.rated_kg(spec)/fuel_tanks.DENSITY
        if any(v < s*rated for v, s in zip(volume, entry["share"])):
            # Fill every tank to the same level.
            wing = round(volume[0]/sum(volume), 5)
            entry["share"] = [wing, wing, round(1.-2.*wing, 5)]
        entry["short"] = max(0, round(1000.*(rated-sum(volume))))
        if not old.get("order") and spec["role"] == "liner" and entry["share"][2]:
            # Usual practice: the centre tank first, so the wing keeps its relief.
            entry["order"] = [2, 2, 1]
        elif not old.get("order"):
            # The feed order is not published either. Take the one that moves the centre least.
            entry["order"] = min(([1, 1, 1], [1, 1, 2], [2, 2, 1]), key=lambda order: round(
                fuel_tanks.travel(spec, fuel_tanks.layout(key, spec, dict(entry, order=order))), 2))
        done[key] = {k: v for k, v in entry.items() if v}
    table["aircraft"] = done
    write(path, table)
    place_pumps(root, fleet, done)
    register(root, table["aircraft"])


def register(root, table):
    """Keep data/traits/fuel.csv in step with the tanks."""
    import csv
    import io
    path = root/"data/traits/fuel.csv"
    fleet, _ = rows_of(root)
    with path.open(encoding="utf8", newline="") as source:
        head, *rows = csv.reader(source)
    kept = []
    for row in rows:
        entry, item = table[row[0]], row[2]
        if item == "capacity_kg":
            spec = fleet[row[0]]
            rated = fuel_tanks.rated_kg(spec)
            allowed = fuel_tanks.usable_kg(spec, fuel_tanks.layout(row[0], spec, entry))
            field = "rated_fuel_capacity_kg" if allowed < rated else "fuel_capacity_kg"
            row[7] = "data/fleet.json#"+field
        value = {"tank_share": entry["share"], "feed_order": entry["order"], "short_litres": entry.get("short")}.get(item)
        if item == "short_litres" and not value:
            continue
        kept.append(row if value is None else [*row[:3], json.dumps(value), *row[4:]])
    known = {(r[0], r[2]) for r in kept}
    for name, entry in table.items():
        if entry.get("short") and (name, "short_litres") not in known:
            last = max(i for i, r in enumerate(kept) if r[0] == name)
            kept.insert(last+1, [name, "fuel", "short_litres", json.dumps(entry["short"]), "l", "fitted", "可用空间减去登记内油",
                                 f"data/fuel-tanks.json#aircraft.{name}.short", "翼盒和机身里装不下的容积，待核对内油或外形"])
    out = io.StringIO()
    csv.writer(out, lineterminator="\n").writerows([head, *kept])
    path.write_text(out.getvalue(), "utf8")


def place_pumps(root, fleet, table):
    path = root/"data/installations.json"
    lines = path.read_text("utf8").splitlines()
    fits = json.loads("\n".join(lines))
    # The tanks of a type without a mesh are not drawn and have no wall to open.
    drawn = {p.stem for p in (root/"data/shells").glob("*.json")} | {"F-5E"}
    for key in fleet:
        if key not in drawn:
            continue
        rows = fits.get(key, [])
        layout=fuel_tanks.layout(key, fleet[key], table[key])
        pumps = layout["pumps"]
        kept = [r for r in rows if not r[0].startswith(("tank","transfer"))]
        fits[key] = kept+[[f"tank{i+1}", *pump] for i, pump in enumerate(pumps) if pump]
        fits[key] += layout["transfers"]
    out = ["{"]
    for i, (key, rows) in enumerate(fits.items()):
        out.append(f"  {json.dumps(key)}: [")
        out += ["    "+json.dumps(r, separators=(",", ":"))+("," if j+1 < len(rows) else "") for j, r in enumerate(rows)]
        out.append("  ]"+("," if i+1 < len(fits) else ""))
    path.write_text("\n".join([*out, "}", ""]), encoding="utf8", newline="\n")
    # An adopted pickup changes the installation evidence too. Keep the
    # source and notes authored by the modeller and replace only its value.
    import csv
    register_path = root/"data/traits/equipment.csv"
    with register_path.open("r",encoding="utf8",newline="") as stream:
        traits=list(csv.reader(stream))
    traits=[row for row in traits if not (row[2].startswith("transfer") and row[0] in drawn)]
    for row in traits[1:]:
        if row[2].startswith("tank") and row[0] in drawn and row[7]:
            items=fits[row[0]]
            index=next(i for i,item in enumerate(items) if item[0]==row[2])
            row[3]=json.dumps(items[index],separators=(",",":"))
            row[7]=f"data/installations.json#{index}"
    for key,rows in sorted(fits.items()):
        for index,item in enumerate(rows):
            if not item[0].startswith("transfer"):continue
            traits.append([key,"equipment",item[0],json.dumps(item,separators=(",",":")),"m","fitted",
                           "按对应分舱的最低可安装剖面和连续液柱拟合",
                           f"data/installations.json#{index}","滤网、阀体及转输装置。导管延伸至舱顶以下"])
    with register_path.open("w",encoding="utf8",newline="") as stream:
        csv.writer(stream,lineterminator="\n").writerows(traits)


def record(root, rows, keys):
    """Keep what the meshes showed, for tests/test_tank_tables.py. Fail when a tank meets something."""
    path = root/"data/validation/tank-fit.json"
    kept = json.loads(path.read_text("utf8")) if path.exists() else {}
    table = fuel_tanks.table(root/"data")
    baked = [k for k in keys if (root/"local/bake"/(k+".bin")).exists()]
    loose = [k for k in baked if not clean_pose(root/"local/bake", k)]
    if loose:
        print("no gear-up pose, run native/tests/movement.gd:", " ".join(loose))
        return 1
    for key in baked:
        faults, seen = {}, 0
        for row in rows:
            if row["aircraft"] == key:
                seen += row["seen"]
                for what, share in row["faults"].items():
                    faults[what] = max(share, faults.get(what, 0.))
        kept[key] = dict(tanks=fuel_tanks.fingerprint(table[key]), seen=seen, faults=faults)
    out = [f"  {json.dumps(k)}: {json.dumps(kept[k])}" for k in sorted(kept)]
    path.write_text("{\n"+",\n".join(out)+"\n}\n", "utf8")
    bad = [f"{r['aircraft']} tank {r['tank']}: {k} {v:.1%}" for r in rows for k, v in r["faults"].items()
           if k == "leading edge" or v > LIMIT]
    bad += [f"{r['aircraft']} tank {r['tank']}: {r['seen']} wall points seen from outside" for r in rows if r["seen"]]
    print("\n".join(bad) or "no tank exceeds the clearance thresholds")
    return int(bool(bad))


def deflected(points, ribs, hinge, angles):
    """skin.gdshader carry() in the unstressed wing frame.

    Leading-edge motion is a shader input. The scene node remains at rest.
    The hinge tangent changes at the ribs, including its sign on the left.
    """
    x = np.clip(abs(points[:, 0]), ribs[0, 0], ribs[-1, 0])
    j = np.clip(np.searchsorted(ribs[:, 0], x), 1, len(ribs)-1)
    a, b = ribs[j-1, :4], ribs[j, :4]
    dr = (b[:, 1:]-a[:, 1:])/(b[:, :1]-a[:, :1])
    row = a[:, 1:]+dr*(x[:, None]-a[:, :1])
    pivot = np.column_stack((points[:, 0], row[:, 2], row[:, 1]*hinge+row[:, 0]*(1.-hinge)))
    side = np.sign(points[:, 0])
    axis = np.column_stack((np.ones_like(x), side*dr[:, 2], side*(dr[:, 1]*hinge+dr[:, 0]*(1.-hinge))))
    axis /= np.linalg.norm(axis, axis=1)[:, None]
    delta = points-pivot
    parallel = axis*np.sum(axis*delta, axis=1)[:, None]
    perpendicular, tangent = delta-parallel, np.cross(axis, delta)
    return pivot+parallel+np.cos(angles[:, None, None])*perpendicular+np.sin(angles[:, None, None])*tangent


def panel_mesh(blocks):
    """Weld duplicated shading vertices, retaining the baked triangle indices."""
    offsets = np.cumsum([0]+[len(v) for v, _ in blocks])
    faces = np.concatenate([indices+start for (_, indices), start in zip(blocks, offsets)])
    points, ids = np.unique(np.concatenate([v for v, _ in blocks]), axis=0, return_inverse=True)
    faces = ids.ravel()[faces]
    pairs = np.concatenate([faces[:, [i, (i+1) % 3]] for i in range(3)])
    return points, faces, np.unique(np.sort(pairs, axis=1), axis=0)


def piercings(points, pairs, target):
    from crossing import EDGE, pierce
    start, end = points[pairs[:, 0]], points[pairs[:, 1]]
    rays = end-start
    valid = np.linalg.norm(rays, axis=1) > EDGE
    return len(pierce(target, start[valid], rays[valid])[0])


def wing_meshes(mesh, nodes):
    points = {i: [] for i, n in enumerate(nodes) if n["name"] == "leading edge"}
    walls = []
    with mesh.open("rb") as stream:
        for node in nodes:
            if "mesh" not in node:
                continue
            i = node["parent"]
            while i >= 0 and i not in points and not re.match(r"^tank[123] bay( outer)?$", nodes[i]["name"]):
                i = nodes[i]["parent"]
            if i < 0 or node["part"] not in (3, 4, 5, 6):
                continue
            offset, count, start, size = node["mesh"]
            stream.seek(offset)
            v = np.frombuffer(stream.read(count*44), "<f4").reshape(count, 11)[:, :3]
            stream.seek(start)
            triangles = np.frombuffer(stream.read(size*4), "<u4").reshape(-1, 3)
            rest = np.asarray(node["absolute"]).reshape(4, 3)
            group = points[i] if i in points else walls
            group.append((v@rest[:3]+rest[3], triangles))
    return points, walls


def slat_angles(root, key):
    import csv
    with (root/"data/traits/surfaces.csv").open(encoding="utf8") as source:
        full = next(float(r["value"]) for r in csv.DictReader(source)
                    if (r["aircraft"], r["system"], r["item"]) == (key, "slat", "full_deflection"))
    return np.linspace(0., -math.radians(full), 33)


def swept_edges(root, folder, key, spec, nodes):
    """Conservative span and rearmost chord coordinate of each moving panel.
    The two wings must clear the same mirrored tank. Include the hinge itself.
    """
    panels, _ = wing_meshes(folder/(key+".bin"), nodes)
    if not panels:
        return []
    ribs = np.asarray(spec["plan"]["ribs"])
    angles = slat_angles(root, key)
    spans = set()
    for i, blocks in panels.items():
        if not blocks:
            raise ValueError(f"{key}: empty moving leading edge {i}")
        hinge = nodes[i]["props"]["hinge"]
        points = np.unique(np.concatenate([v for v, _ in blocks]), axis=0)
        moved = deflected(points, ribs, hinge, angles)
        x = abs(moved[:, :, 0])
        lead = np.interp(x, ribs[:, 0], ribs[:, 1])
        chord = np.interp(x, ribs[:, 0], ribs[:, 2])-lead
        rear = max(hinge, float(np.max((moved[:, :, 2]-lead)/chord)))
        spans.add((round(float(x.min()), 6), round(float(x.max()), 6), round(rear, 6)))
    return sorted(spans)


def leading_sweep(root, folder, key, spec, layout):
    """Check the fitted volume and the actual meshes in both directions.
    Projection alone cannot establish contact between parts at different heights.
    """
    from crossing import make_scene, sample_rows, validate_samples
    mesh = folder/(key+".bin")
    model = folder/(key+".json")
    track = root/f"build/pictures/motion/{key}-articulation.jsonl"
    scene = root/f"native/generated/{key}.scn"
    if track.stat().st_mtime_ns < max(f.stat().st_mtime_ns for f in (mesh, model, scene)):
        raise ValueError(f"{key}: repeat the articulation sweep")
    nodes = json.loads(model.read_text("utf8"))["nodes"]
    with track.open(encoding="utf8") as stream:
        samples = sample_rows(stream)
    movers = validate_samples(nodes, samples, False)
    points, walls = wing_meshes(mesh, nodes)
    if not walls:
        raise ValueError(f"{key}: no baked wing tanks")
    wall, faces, edges = panel_mesh(walls)
    target = make_scene(wall, faces)
    forward = reverse = 0
    angles = slat_angles(root, key)
    best, poses, hits = (math.inf, -1, -1, 0.), 0, 0
    ribs = np.asarray(spec["plan"]["ribs"])
    for i, blocks in points.items():
        if i not in movers or not blocks:
            raise ValueError(f"{key}: missing moving surface {i}")
        base = np.asarray(nodes[i]["absolute"]).reshape(4, 3)
        xyz, triangles, segments = panel_mesh(blocks)
        local = (xyz-base[3])@np.linalg.inv(base[:3])
        transforms = {tuple(s["matrices"][str(i)]): k for k, s in enumerate(samples)}
        poses += len(transforms)
        for values, k in transforms.items():
            mat = np.asarray(values).reshape(4, 3)
            moved = deflected(local@mat[:3]+mat[3], ribs, nodes[i]["props"]["hinge"], angles)
            for panel in moved:
                forward += piercings(panel, segments, target)
                reverse += piercings(wall, edges, make_scene(panel, triangles))
            x, y, z = np.moveaxis(moved, 2, 0)
            x = abs(x)
            lead = np.interp(x, ribs[:, 0], ribs[:, 1])
            chord = np.interp(x, ribs[:, 0], ribs[:, 2])-lead
            for bay in layout["wing"]+layout["root"]:
                span = (x >= bay["inner_m"]) & (x <= bay["outer_m"])
                if not span.any():
                    continue
                gap = np.where(span, lead+bay["front"]*chord-z, math.inf)
                j, v = np.unravel_index(gap.argmin(), gap.shape)
                best = min(best, (float(gap[j, v]), i, k, math.degrees(angles[j])))
                inside = (gap < 0.) & (z < lead+bay["back"]*chord)
                if inside.any():
                    u = (z[inside]-lead[inside])/chord[inside]
                    h = np.interp(x[inside], ribs[:, 0], ribs[:, 3])
                    depth = np.interp(x[inside], ribs[:, 0], ribs[:, 4])
                    scale = bay["depth_fraction"]/fuel_tanks.fullness(bay["front"], bay["back"])
                    hits += int(np.count_nonzero(abs(y[inside]-h) <= .5*depth*scale*fuel_tanks.profile(u)))
    if not math.isfinite(best[0]):
        raise ValueError(f"{key}: no leading-edge samples over a wing or root tank")
    print(f"{key}: {len(samples)} frames, {poses} panel transforms x {len(angles)} angles, "
          f"minimum projection {best[0]*1000:.2f} mm, node {best[1]}, sample {best[2]}, "
          f"angle {best[3]:.2f} deg, vertices inside {hits}, edge crossings {forward}/{reverse}")
    return hits+forward+reverse


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("action", choices=("census", "survey", "fit", "recess", "adopt", "check", "sweep"))
    parser.add_argument("models", nargs="*")
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args(argv)
    folder = args.root/"local/bake"
    fleet, _ = rows_of(args.root)
    keys = args.models or list(fleet)
    if args.action == "recess":
        if not args.models or not args.out:
            parser.error("recess needs baked aircraft names and --out FOLDER")
        table = fuel_tanks.table(args.root/"data")
        proposals = {}
        for key in keys:
            entry = table[key]
            nodes = json.loads((folder/(key+".json")).read_text("utf8"))["nodes"]
            edges = swept_edges(args.root, folder, key, fleet[key], nodes)
            proposal = {k: v for k, v in entry.items() if k in ("share", "wing", "root", "cells")}
            for kind in ("wing", "root"):
                if kind in entry:
                    proposal[kind] = [cove.clear_coves(fleet[key]["plan"], fuel_tanks.clear_hinges(edges, b))
                                      for b in entry[kind]]
            if "wing" in entry:
                proposal["wing"] = cove.refill(fleet[key]["plan"]["ribs"], entry["wing"], proposal["wing"],
                                                     fuel_tanks.wing_cells.plans().get(key, {}).get("divisions", ()))
            if any(v != entry[k] for k, v in proposal.items()):
                layout = fuel_tanks.layout(key, fleet[key], dict(entry, **proposal))
                if fuel_tanks.usable_kg(fleet[key], layout) < fleet[key]["fuel_capacity_kg"]:
                    raise ValueError(f"{key}: recess would reduce usable fuel; refit the wing")
                before = fuel_tanks.layout(key, fleet[key], entry)
                room, least = (min(q["volume"]*fuel_tanks.DENSITY/q["share"] for q in lay["tanks"][:2] if q["share"])
                               /fleet[key]["fuel_capacity_kg"] if entry["share"][0] else math.inf for lay in (layout, before))
                if room < min(least, LEAST_EXPANSION):
                    raise ValueError(f"{key}: {100*(room-1):.2f} % expansion space left in the wing; refit it")
                proposals[key] = proposal
        args.out.mkdir(parents=True, exist_ok=True)
        if any(args.out.glob("*.json")):
            parser.error("use a new proposal folder to avoid mixing two fits")
        for key, proposal in proposals.items():
            (args.out/(key+".json")).write_text(json.dumps({key: proposal}), "utf8")
        print("proposed changes:", ", ".join(proposals) or "none")
        return 0
    if args.action == "sweep":
        if not args.models:
            parser.error("name the aircraft with fresh articulation recordings")
        tanks = fuel_tanks.table(args.root/"data")
        hits = [leading_sweep(args.root, folder, k, fleet[k], fuel_tanks.layout(k, fleet[k], tanks[k])) for k in keys]
        return int(any(hits))
    if args.action == "survey":
        survey(args.root, folder, keys)
        return 0
    if args.action == "adopt":
        adopt(args.root, args.out)
        return 0
    if args.action == "fit":
        table = fuel_tanks.table(args.root/"data")
        made = {k: fit(args.root, folder, k, table.get(k, {}).get("fit", {})) for k in keys}
        if args.out:
            args.out.write_text(json.dumps(made), "utf8")
        return 0
    rows = census(args.root, folder, keys)
    if args.out:
        args.out.write_text(json.dumps(rows, indent=1), "utf8")
    if args.action == "check":
        return record(args.root, rows, keys)
    return 0


if __name__ == "__main__":
    sys.exit(main())
