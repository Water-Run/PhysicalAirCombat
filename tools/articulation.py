# SPDX-License-Identifier: GPL-3.0-or-later
"""Evidence for the fleet gear, wheel-well and canopy clearance gate.

Each mesh crossing is tested in the local frame of the relevant joint.
There are no aircraft names, per-node waivers or frame exceptions here.
"""
from collections import Counter, defaultdict

import numpy as np

POST = {"gear swing", "oleo", "upright fork", "bogie hinge"}
DOOR = {"hinged door", "inner leaf", "forward leaf", "sliding door"}
COVER = DOOR | {"canopy hinge"}
MECHANISMS = POST | COVER | {"wheel", "runway lens"}
# Review tolerances in metres, not claims about manufacturing tolerances.
HINGE = .035
SEAL = .004
HUB_FRACTION = .60


def matrix_at(part, frame):
    return part.poses[frame][1]


def local_points(part, frame, points):
    m = matrix_at(part, frame)
    return (points-m[3]) @ np.linalg.inv(m[:3])


def connected(nodes, a, b):
    for node, parent in ((a, b), (b, a)):
        while node >= 0:
            if node == parent:
                return True
            node = nodes[node]["parent"]
    return False


def classify(a, b, legs, linked, frame, points, support=None):
    """Return the most severe class in this batch and an actual witness.

    Never waive a wheel/door or wheel/body hit, even on the same leg. A
    telescoping connection only excuses points near its physical centreline.
    Brackets far from a hinge and tread against an ancestor are still tested.
    """
    first = a.node["name"]
    second = b.node["name"] if b else None
    if b and a.node["part"] == b.node["part"] and linked:
        part = a.node["part"]
        # A translating wing bearing can be the immediate parent of a
        # trunnion. Evaluate the pin in the moving frame at the sampled
        # time and keep any remote interference active.
        if "gear swing" in (first, second):
            swing, carrier=(a,b) if first=="gear swing" else (b,a)
            mount=carrier.node["props"].get("motion",{})
            if isinstance(mount,dict) and "wing_pin" in mount:
                xyz=local_points(swing,frame,points)
                leg=legs[part-13 if part<35 else part-32]
                motion=leg["retract"]
                axis=2 if abs(motion["roll_deg"])>abs(motion["pitch_deg"]) else 0
                distance=np.linalg.norm(np.delete(xyz,axis,1),axis=1)
                radius=leg["wheel"]["radius"]
                if abs(xyz[:,axis]).max()<=radius and distance.max()<=.30*radius:
                    return "joint","moving trunnion pin",int(distance.argmax())
        if "torque link" in (first,second) and {first,second} & {"oleo","gear swing"}:
            joint=a if first=="torque link" else b
            parent=b if first=="torque link" else a
            if joint.node["parent"]==parent.id:
                # Compare the scissor arm to its own transverse journal.
                # The opposite arm, wheel, outer casing and well are still
                # checked separately rather than excluding the assembly.
                local=local_points(joint,frame,points)
                distance=np.linalg.norm(local[:,1:],axis=1)
                extent=legs[part-13 if part<35 else part-32]["wheel"]["width"]
                if abs(local[:,0]).max()<=.5*extent and distance.max()<=HINGE:
                    return "joint","scissor pivot",int(distance.argmax())
        if first in POST | {"wheel"} and second in POST | {"wheel"}:
            leg = legs[part-13 if part < 35 else part-32]
            radius = leg["wheel"]["radius"]
            if (first == "wheel") != (second == "wheel"):
                wheel = a if first == "wheel" else b
                radial = np.linalg.norm(local_points(wheel, frame, points)[:, 1:], axis=1)
                at = int(radial.argmax())
                if radial[at] <= radius*HUB_FRACTION:
                    return "joint", "hub and axle", at
                return "interference", "tread or rim against support", at
            if first in POST and second in POST:
                start, end = matrix_at(a, frame)[3], matrix_at(b, frame)[3]
                axis = end-start
                t = np.clip((points-start)@axis / max(1.e-12, axis@axis), 0., 1.)
                d = np.linalg.norm(points-start-t[:, None]*axis, axis=1)
                # The collar of an offset fork slides about the local Y
                # axis, not the chord joining trunnion and axle.
                if {first, second} == {"gear swing", "oleo"}:
                    oleo = a if first == "oleo" else b
                    local = local_points(oleo, frame, points)
                    d = np.minimum(d, np.linalg.norm(local[:, [0, 2]], axis=1))
                at = int(d.argmax())
                if d[at] <= .45*radius:
                    return "joint", "nested support", at
                return "interference", "outside support centreline", at
    if not b and first in POST:
        d = np.linalg.norm(points-matrix_at(a, frame)[3], axis=1)
        at = int(d.argmax())
        if first == "gear swing":
            if d[at] <= HINGE:
                return "joint", "trunnion", at
            # A named, coaxial trunnion pin may be wider than the hinge
            # tolerance. Its own centre must agree with the moving pivot.
            if support is not None and support["part"] == a.node["part"]:
                pivot = np.asarray(support["absolute"][9:])
                leg = legs[a.node["part"]-13 if a.node["part"] < 35 else a.node["part"]-32]
                rotation = leg["retract"]
                axis = 2 if abs(rotation["roll_deg"]) > abs(rotation["pitch_deg"]) else 0
                radius = leg["wheel"]["radius"]
                offset = points-pivot
                across = np.linalg.norm(np.delete(offset, axis, 1), axis=1)
                if (np.linalg.norm(pivot-a.base[3]) <= .002 and
                        np.max(abs(offset[:, axis])) <= radius and across.max() <= .30*radius):
                    return "joint", "trunnion pin", at
        return "interference", "support through fixed structure", at
    if b and ((first in COVER) != (second in COVER)):
        cover,carrier=(a,b) if first in COVER else (b,a)
        mount=carrier.node["props"].get("motion",{})
        leg_id=cover.node["props"].get("leg")
        if isinstance(mount,dict) and "wing_pin" in mount and leg_id is not None:
            # A folding wing door and the surrounding panel can both
            # move at the same bearing. Restrict seal review to their
            # registered hinge and shared aperture perimeter. All other
            # points (including any motion across the rib) still fail.
            leg=legs[leg_id]
            door=leg.get("door")
            if door and np.allclose(mount["wing_pin"],leg["pivot"],atol=.0001,rtol=0):
                offset=matrix_at(carrier,frame)[3]-matrix_at(carrier,0)[3]
                rest=matrix_at(cover,0)
                at_rest=local_points(cover,frame,points)@rest[:3]+rest[3]+offset
                travel=np.linalg.norm(at_rest-points,axis=1)
                hinge=np.asarray(door["hinge"])
                ref=points-matrix_at(carrier,frame)[3]+carrier.base[3]
                span=np.abs(np.abs(ref[:,0]-leg["pivot"][0])-.5*door["width"])
                chord=np.abs(np.abs(ref[:,2]-hinge[2])-.5*door["length"])
                edge=np.minimum(span,chord)
                if travel.max()<=SEAL and edge.max()<=SEAL:
                    return "review","paired aperture seal",int(np.maximum(travel,edge).argmax())
    if first in COVER and (not b or second in COVER):
        displacement = np.zeros(len(points))
        for part in (a, b) if b else (a,):
            local = local_points(part, frame, points)
            if not b and first != "sliding door":
                coords = local[:, 1:] if first == "canopy hinge" else local[:, :2]
                # Sloping sills have a measured hinge axis. A point on
                # its journal can be far from the uninclined body Z axis.
                guide=a.node["props"].get("motion")
                if isinstance(guide,dict) and "door_axis" in guide:
                    axis=np.asarray(guide["door_axis"],float)
                    axis=axis/np.linalg.norm(axis)
                    coords=local-(local@axis)[:,None]*axis
                distance = np.linalg.norm(coords, axis=1)
                if distance.max() <= HINGE:
                    return "joint", "hinge line", int(distance.argmax())
            rest = matrix_at(part, 0)
            displacement += np.linalg.norm(local@rest[:3]+rest[3]-points, axis=1)
        at = int(displacement.argmax())
        if displacement[at] <= SEAL:
            return "review", "closure or seal", at
        return "interference", "moving cover across adjacent structure", at
    if "wheel" in (first, second):
        return "interference", "wheel across unrelated geometry", 0
    return "interference", "independent parts", 0


def label(nodes, index):
    i = index
    while i >= 0 and not nodes[i]["name"]:
        i = nodes[i]["parent"]
    name = nodes[i]["name"] if i >= 0 else "mesh"
    return {"node": index, "part": nodes[index]["part"], "name": name}


def intervals(samples, representatives, matches):
    """Expand deduplicated poses onto all passes and both sides of reversals."""
    runs = []
    for i, first in enumerate(representatives):
        if first not in matches:
            continue
        row = samples[i]
        if not runs or runs[-1]["phase"] != row["phase"] or runs[-1]["frames"][1]+1 != i:
            runs.append({"phase": row["phase"], "frames": [i, i]})
        runs[-1]["frames"][1] = i
    for run in runs:
        start, stop = run["frames"]
        chunk = samples[start:stop+1]
        field = {"static-steer": "noseSteer", "touchdown": "compression"}.get(
            run["phase"], "canopy" if run["phase"].startswith("hood-") else "gear")
        v = np.asarray([r[field] for r in chunk])
        run[field] = np.stack((v.min(0), v.max(0))).round(6).tolist()
    return runs


class Contacts:
    """Combine reciprocal rays into one assembly pair, retaining mesh IDs."""
    def __init__(self):
        self.counts = Counter()
        self.frames = defaultdict(set)
        self.directions = set()
        self.best = {}

    def add(self, status, cause, direction, index, size, point, source, target):
        self.directions.add(direction)
        self.counts[status] += size
        self.frames[status].add(index)
        if status not in self.best or size > self.best[status][0]:
            self.best[status] = size, cause, index, point, source, target

    def report(self, nodes, samples, a, b, target):
        status = next(s for s in ("interference", "review", "joint") if s in self.best)
        count, cause, index, point, source, owner = self.best[status]
        row = samples[index]
        if b:
            known = {}
            reps = [known.setdefault((left[0], right[0]), i) for i, (left, right)
                    in enumerate(zip(a.poses, b.poses, strict=True))]
        else:
            reps = [pose[0] for pose in a.poses]
        witness = {k: row[k] for k in ("phase", "frame", "tick", "gear", "canopy", "noseSteer",
                                      "compression", "load", "legs")}
        witness.update(pointM=np.asarray(point, float).round(6).tolist(), meshA=label(nodes, source),
                       meshB=label(nodes, owner), edges=count)
        return {"status": status, "reason": cause, "a": label(nodes, a.id), "b": label(nodes, target),
                "fixed": b is None, "directions": sorted(self.directions), "edgeHits": dict(self.counts),
                "witness": witness, "intervals": intervals(samples, reps, self.frames[status])}


def summarize_pairs(nodes, samples, legs, tally, parts, actuator):
    pairs = defaultdict(Contacts)
    for (kind, source, owner), group in tally.items():
        other = actuator.get(owner)
        swap = other is not None and other < source
        a, b = (other, source) if swap else (source, other)
        key = (a, b, b if b is not None else owner)
        pair = pairs[key]
        linked = b is not None and connected(nodes, a, b)
        support = None
        if b is None:
            i = owner
            while i >= 0:
                if nodes[i]["name"] in {"trunnion mount", "trunnion support"}:
                    support = nodes[i]
                    break
                i = nodes[i]["parent"]
        for frame, points, edges in zip(group.samples, group.points, group.sources, strict=True):
            status, reason, i = classify(parts[a], parts.get(b), legs, linked, frame, points, support)
            left, right = int(edges[i]), owner
            if swap:
                left, right = right, left
            pair.add(status, reason, kind, frame, len(points), points[i], left, right)
    rows = [p.report(nodes, samples, parts[a], parts.get(b), target)
            for (a, b, target), p in pairs.items()]
    rows.sort(key=lambda r: (r["status"] == "joint", r["status"] == "review", r["a"]["node"], r["b"]["node"]))
    return {"counts": dict(Counter(r["status"] for r in rows)), "pairs": rows}
