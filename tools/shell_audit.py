# SPDX-License-Identifier: GPL-3.0-or-later
"""Automated exterior shell, hole, bay-leak, and retracted-door audit.

Casts orthographic ray grids from +/-X, +/-Y, +/-Z and 3/4 oblique views at
an aircraft in a clean-cruise pose (gear=0, flaps=0, speedbrake=0, canopy=0)
using actual matrices from tests/movement.gd (or the rest pose if unavailable).

Flags:
  1. Unexpected hits on interior/bay/cavity meshes (gear bay, nose wheel well,
     airframe frames, internals, dark recess boxes) from outside in clean cruise.
  2. Unexpected hits on landing gear moving parts (gear swing, oleo, wheel,
     runway lens) protruding past the closed skin when gear <= 0.01.
  3. Flipped/back-facing exterior shell hits (where ray intersects inside of a
     single-sided wall, indicating a missing opposing outer panel / split).
  4. Flush door gaps / detached floating slabs (doors standing proud of the
     nearest static fuselage/wing skin by more than a tolerance).

This script complements tools/clearance.py (which checks moving-edge vs static
skin intersections) and multi-angle rendered screenshots.
"""
import argparse
import json
from pathlib import Path
import sys
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh
from skin import gather, BAKE, ROOT

MOTION = ROOT / "build/pictures/motion"

# Parts/labels that are allowed to be seen from outside in clean cruise.
ALLOWED_CAVITY_LABELS = {
    "front fan", "jet pipe", "variable nozzle", "plume", "exhaust", "hot ring",
    "intake cone", "intake ramp", "louvre", "duct", "splitter",
}
INTERIOR_TOKENS = (
    "gear bay", "wheel well", "nose wheel well", "airframe frames",
    "fan case", "compressor", "combustor", "turbine", "afterburner",
    "drive shaft", "hydraulic", "battery", "generator", "tank",
)
GEAR_MOVING_LABELS = ("gear swing", "oleo", "wheel", "runway lens", "hub")
DOOR_LABELS = ("hinged door", "forward leaf", "inner leaf", "sliding door")
GLASS_LABELS = ("glass", "shine", "combiner", "objective")


def ancestor_names(nodes, idx):
    names = []
    cur = idx
    while cur >= 0:
        names.append(nodes[cur]["name"])
        cur = nodes[cur]["parent"]
    return names


def classify_node(nodes, mats, idx):
    node = nodes[idx]
    names = ancestor_names(nodes, idx)
    joined = " / ".join(n.lower() for n in names)
    mat = mats[node["mat"]] if "mat" in node else {}
    label = (mat.get("label") or "").lower()
    if label in GLASS_LABELS or mat.get("glass"):
        return "glass"
    if node["props"].get("inside_part") or any(tok in joined for tok in ("airframe frames", "gear bay", "wheel well", "nose wheel well")):
        return "interior"
    if any(tok in joined for tok in ("jet pipe", "variable nozzle", "plume", "front fan", "duct", "intake ramp", "intake cone", "louvre")):
        return "propulsion"
    if any(tok in joined for tok in ("cockpit", "ejection seat", "crew member", "pilot tub")):
        return "cockpit"
    # A cover can ride a strut or have a second hinge on a moving
    # cover. Resolve the nearest boundary so the exposed panel is
    # checked as a door and the cylinder under it is still hardware.
    for name in names:
        if name.lower() in GEAR_MOVING_LABELS:
            return "gear_moving"
        if name.lower() in (*DOOR_LABELS, "door plate", "strut door"):
            return "door"
    if any(tok in joined for tok in DOOR_LABELS):
        return "door"
    return "skin"


def rail_displacement(vertices, wing, curve):
    """Reconstruct intact material-point offsets on each side of a
    reinforced wheel well. Match the continuous native skin, including
    its transition out of the rigid bay. The recorded rail units are
    0.1 mm. Check visual clearances after applying the measured load.
    """
    ribs=np.asarray(wing["ribs"],float)
    first,split,tip=ribs[[0,wing["division"],-1],0]
    material=np.asarray(curve,float).reshape((11,2,3))*.0001
    def position(x,z):
        leading=np.interp(x,ribs[:,0],ribs[:,1])
        trailing=np.interp(x,ribs[:,0],ribs[:,2])
        u=np.clip((z-leading)/(trailing-leading),-.28,1.28)
        location=np.clip(np.where(x<split,5*(x-first)/(split-first),
                                  5+5*(x-split)/(tip-split)),0,10)
        i=np.minimum(location.astype(np.int32),9)
        t=location-i
        edges=material[i]*(1.-t[:,None,None])+material[i+1]*t[:,None,None]
        return edges[:,0]*(1.-u[:,None])+edges[:,1]*u[:,None]
    x,z=np.abs(vertices[:,0]),vertices[:,2]
    pin,aft,half,transition=wing["reinforced_bay"]
    offset=position(x,z)
    anchor=position(np.asarray([pin]),np.asarray([aft]))
    t=np.clip((np.abs(x-pin)-half)/transition,0.,1.)
    return anchor+(offset-anchor)*(t*t*(3.-2.*t))[:,None]


def build_posed_scene(doc, frames, pose_mats, *, include_glass=False, wing=None, rails=None):
    nodes = doc["nodes"]
    mats = doc["materials"]
    ids = {id(obj): i for i, obj in enumerate(nodes)}
    movers = set(map(int, pose_mats.keys())) if pose_mats else set()

    tris_list = []
    verts_list = []
    tri_meta = []
    offset = 0
    for node, verts, index, _ in frames:
        idx = ids[id(node)]
        kind = classify_node(nodes, mats, idx)
        if kind == "glass" and not include_glass:
            continue
        # Keep gear_moving in the audit even at gear=0 so we genuinely verify
        # that retracted wheels/struts fit inside their bays without poking out
        # the upper wing, flank, or belly before/after doors close.
        # Resolve effective transform from pose_mats if any ancestor moved.
        anc = idx
        mover = None
        while anc >= 0:
            if anc in movers:
                mover = anc
                break
            anc = nodes[anc]["parent"]
        if mover is not None:
            base = np.asarray(nodes[mover]["absolute"], np.float64).reshape(4, 3)
            cur = np.asarray(pose_mats[str(mover)], np.float64).reshape(4, 3)
            p_abs = verts[:, :3].astype(np.float64) @ np.asarray(node["absolute"]).reshape(4, 3)[:3] + np.asarray(node["absolute"]).reshape(4, 3)[3]
            local = (p_abs - base[3]) @ np.linalg.inv(base[:3])
            world = (local @ cur[:3] + cur[3]).astype(np.float32)
            # Hide gear_moving when gear is retracted? No! Keep it visible ONLY if we want
            # to detect protrusion; callers pass gear_hidden set for retracted checks.
        else:
            m = np.asarray(node["absolute"], np.float64).reshape(4, 3)
            world = (verts[:, :3].astype(np.float64) @ m[:3] + m[3]).astype(np.float32)
        if (wing and "reinforced_bay" in wing and node["part"] in (3,4,5,6)
                and not node["props"].get("supported")):
            if not rails or len(rails)!=2:
                raise ValueError("Regenerate the clean sample with recorded wing edges")
            world+=rail_displacement(world,wing,rails[(node["part"]-3)%2])
        verts_list.append(world)
        tris_list.append(index + offset)
        tri_meta.extend([(idx, node["part"], kind, node["name"])] * len(index))
        offset += len(world)
    all_v = np.ascontiguousarray(np.concatenate(verts_list), dtype=np.float32)
    all_t = np.ascontiguousarray(np.concatenate(tris_list), dtype=np.int32)
    return all_v, all_t, tri_meta


def make_ortho_rays(lo, hi, direction, res=160):
    d = np.asarray(direction, np.float64)
    d /= np.linalg.norm(d)
    up = np.array([0.0, 1.0, 0.0]) if abs(d[1]) < 0.9 else np.array([0.0, 0.0, 1.0])
    right = np.cross(d, up)
    right /= np.linalg.norm(right)
    up = np.cross(right, d)
    corners = np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])])
    u = corners @ right
    v = corners @ up
    w = corners @ d
    pad = 0.25
    us = np.linspace(u.min() - pad, u.max() + pad, res)
    vs = np.linspace(v.min() - pad, v.max() + pad, res)
    uu, vv = np.meshgrid(us, vs)
    origins = uu.ravel()[:, None] * right + vv.ravel()[:, None] * up + (w.min() - 2.0) * d
    dirs = np.broadcast_to(d, origins.shape).copy()
    return np.ascontiguousarray(origins, np.float32), np.ascontiguousarray(dirs, np.float32)


def audit(key, res=180, strict=False):
    doc = json.loads((BAKE / f"{key}.json").read_text("utf8"))
    frames, _, _, _ = gather(doc, (BAKE / f"{key}.bin").read_bytes())
    motion_path = MOTION / f"{key}.jsonl"
    pose_mats = {}
    gear_val = 0.0
    sample_frame = None
    if motion_path.exists():
        samples = [json.loads(line) for line in motion_path.read_text("utf8").splitlines() if line.strip()]
        # Pick the retracted clean-cruise sample with minimum gear travel.
        clean = [s for s in samples if s.get("phase") == "clean" and
                 max(s.get("legs", [1.])) < .01 and s.get("canopy", 1.) < .01]
        if not clean:
            raise ValueError(f"{key}: regenerate clean, gear-up poses with tests/movement.gd")
        best = clean[-1]
        pose_mats = best["matrices"]
        gear_val = best.get("gear", 0.0)
        sample_frame = best["frame"]

    if sample_frame is None:
        raise ValueError(f"{key}: motion log missing, parked rest pose is not a gear-up check")
    # Glass closes the pressure shell too. A beam *in front of* it
    # must fail, seeing a beam through an intact window is expected.
    wing=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key].get("plan")
    verts, tris, meta = build_posed_scene(doc, frames, pose_mats, include_glass=True,
                                         wing=wing,rails=best.get("rails"))
    nodes = doc["nodes"]
    lo = verts.min(axis=0)
    hi = verts.max(axis=0)

    scene = EmbreeScene()
    handle = TriangleMesh(scene, verts, tris)
    assert handle is not None

    # Precompute geometric face normals (Three/bake CCW outward winding).
    v0 = verts[tris[:, 0]]
    v1 = verts[tris[:, 1]]
    v2 = verts[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-10)

    # Check 6 cardinal directions + 4 side-oblique directions (catches nacelle flank splits!)
    views = [
        ("+X_side", [-1, 0, 0]),
        ("-X_side", [1, 0, 0]),
        ("-Y_top", [0, -1, 0]),
        ("+Y_belly", [0, 1, 0]),
        ("-Z_aft", [0, 0, -1]),
        ("+Z_nose", [0, 0, 1]),
        ("oblique_R_aft", [-0.82, 0.32, -0.47]),
        ("oblique_L_aft", [0.82, 0.32, -0.47]),
        ("oblique_R_fwd", [-0.82, 0.32, 0.47]),
        ("oblique_L_fwd", [0.82, 0.32, 0.47]),
    ]

    interior_hits = {}
    where = {}  # bounds of the hit points, printed beside each count
    gear_hits = {}
    backface_hits = {}
    door_gaps = []
    source = ROOT/"data"/"shells"/(key+".json")
    openings = json.loads(source.read_text("utf8")).get("openWells",{}) if source.exists() else {}

    for vname, direction in views:
        # Ignore direct axial views for interior intake/exhaust rays on propulsion.
        origins, dirs = make_ortho_rays(lo, hi, direction, res=res)
        hit = scene.run(origins, dirs, query="INTERSECT")
        valid = hit >= 0
        if not np.any(valid):
            continue
        h_idx = hit[valid]
        h_dir = dirs[valid]
        h_org = origins[valid]
        # Compute distance only for hits that need door-gap check later.
        distances = scene.run(origins, dirs, query="DISTANCE")[valid]
        for ti, dvec, eye, distance in zip(h_idx, h_dir, h_org, distances):
            idx, part, kind, nname = meta[ti]
            # 1) Interior/bay wall visible from outside in clean cruise
            if kind == "interior":
                tag = f"{vname}:p{part}:{nname}(n{idx})"
                interior_hits[tag] = interior_hits.get(tag, 0) + 1
                p = eye+dvec*distance
                a, b = where.get(tag, (p, p))
                where[tag] = (np.minimum(a, p), np.maximum(b, p))
            # 2) Landing gear moving parts exposed when gear should be retracted
            elif kind == "gear_moving" and gear_val <= 0.02:
                # Only an outboard hub viewed through the measured opening
                # may be exposed. Flanks, doors and struts still count.
                opening = openings.get(str(part))
                if opening and "hub" in ancestor_names(nodes, idx) and dvec[1]>.15:
                    x0, z0, radius, floor = opening
                    p = eye+dvec*distance
                    if p[1]>=floor and np.hypot(p[0]-x0,p[2]-z0)<=radius:
                        continue
                tag = f"{vname}:p{part}:{nname}(n{idx})"
                gear_hits[tag] = gear_hits.get(tag, 0) + 1
            # 3) Backface hit on skin from side/top/belly views (indicates missing outer wall!)
            elif kind == "skin" and vname not in ("-Z_aft", "+Z_nose"):
                dot = float(np.dot(fn[ti], dvec))
                # Only count clearly flipped walls where ray enters the wrong side.
                if dot > 0.25 and not nodes[idx]["props"].get("flip", False):
                    # Skip thin open double-sided plates like antennas/fins/canopy sills.
                    tag = f"{vname}:p{part}:{nname}(n{idx})"
                    backface_hits[tag] = backface_hits.get(tag, 0) + 1

    # 4) Retracted door flushness check: measure distance from closed door center
    # to nearest static skin along +/-Y and +/-X. Only check when gear is nearly up.
    if gear_val <= 0.02:
        skin_mask = np.array([m[2] == "skin" for m in meta], dtype=bool)
        if np.any(skin_mask):
            skin_tris = tris[skin_mask]
            skin_scene = EmbreeScene()
            TriangleMesh(skin_scene, verts, np.ascontiguousarray(skin_tris, np.int32))
            # Guided panels meet another leaf at the ends and the outer
            # seal along the side. Rays outside the panel bounds cannot
            # hit that panel itself. Keep a separate static skin check so
            # that two leaves floating together never validate each other.
            leaves = None
            def mating_leaf(node):
                motion=node["props"].get("motion", {})
                return node["name"] == "sliding door" or (
                    node["name"] in DOOR_LABELS and isinstance(motion,dict) and motion.get("curved",False))
            if any(mating_leaf(node) for node in nodes):
                leaves = EmbreeScene()
                mask = np.array([m[2] == "door" for m in meta], dtype=bool)
                TriangleMesh(leaves, verts, np.ascontiguousarray(tris[mask], np.int32))
            for i, node in enumerate(nodes):
                if node["name"] not in DOOR_LABELS:
                    continue
                # Find any mesh child center in posed coordinates
                children_v = []
                for ti, (nidx, _, kind, _) in enumerate(meta):
                    cur = nidx
                    while cur >= 0:
                        if cur == i:
                            children_v.append(verts[tris[ti]].reshape(-1, 3))
                            break
                        cur = nodes[cur]["parent"]
                if not children_v:
                    continue
                pts = np.concatenate(children_v)
                center = pts.mean(axis=0).astype(np.float32)
                lo_d = pts.min(axis=0)
                hi_d = pts.max(axis=0)
                # Perimeter points slightly outside the door's horizontal footprint:
                # a flush closed door sits next to static fuselage/wing skin around
                # its edges, whereas shooting straight up through the door center
                # enters the hollow gear bay and false-positives on every model.
                span_x = float(hi_d[0] - lo_d[0])
                span_y = float(hi_d[1] - lo_d[1])
                span_z = float(hi_d[2] - lo_d[2])
                if span_z >= 0.05 and span_x >= 0.05:
                    pad = 0.045
                    ys = lo_d[1] - max(0.03, span_y * 0.6)
                    # Horizontal door (belly/wing underside)
                    samples_xz = [
                        (lo_d[0] - pad, center[2]), (hi_d[0] + pad, center[2]),
                        (lo_d[0] - pad, lo_d[2] + span_z * 0.25), (hi_d[0] + pad, lo_d[2] + span_z * 0.25),
                        (lo_d[0] - pad, lo_d[2] + span_z * 0.75), (hi_d[0] + pad, lo_d[2] + span_z * 0.75),
                        (center[0], lo_d[2] - pad), (center[0], hi_d[2] + pad),
                    ]
                    org = np.array([[sx, ys, sz] for sx, sz in samples_xz], dtype=np.float32)
                    rays = np.broadcast_to(np.array([0.0, 1.0, 0.0], dtype=np.float32), org.shape).copy()
                    dists = skin_scene.run(org, rays, query="DISTANCE")
                    # Compare where surrounding skin sits relative to the door face.
                    hit_y = ys + dists
                    valid_e = np.isfinite(dists) & (dists < 10.0)
                    # Curved gear covers can span both the fairing and
                    # the much higher wing. Compare each sample with the
                    # adjacent outer edge at that point, not the centroid.
                    edge_y = []
                    for sx, sz in samples_xz:
                        delta = (pts[:,0]-sx)**2 + (pts[:,2]-sz)**2
                        edge_y.append(pts[delta<=delta.min()+1.e-6,1].min())
                    gap = np.abs(hit_y-np.asarray(edge_y))
                    near = valid_e & (gap <= 0.09)
                    if mating_leaf(node) and np.any(near):
                        # A split door can share three edges with other
                        # leaves and have only the last one on fixed skin.
                        # Require a fixed neighbour first. For compound
                        # curvature, sample 4 mm across the actual hinge
                        # instead of extrapolating a flat tangent 45 mm.
                        other=org.copy()
                        if node["name"] != "sliding door":
                            for axis in (0,2):
                                other[:,axis]=np.where(org[:,axis]<lo_d[axis],lo_d[axis]-.004,
                                    np.where(org[:,axis]>hi_d[axis],hi_d[axis]+.004,org[:,axis]))
                        adjacent = leaves.run(other, rays, query="DISTANCE")
                        # Rays remain outside the current panel's bounds.
                        near |= np.abs(ys + adjacent - np.asarray(edge_y)) <= .009
                    if np.count_nonzero(near) < 3:
                        gaps = gap[valid_e] if np.any(valid_e) else np.array([9.99])
                        door_gaps.append({
                            "node": i, "part": node["part"], "name": node["name"],
                            "center": np.round(center, 3).tolist(),
                            "edge_near_skin_count": int(np.count_nonzero(near)),
                            "min_edge_gap_m": round(float(gaps.min()), 3),
                        })

    # Filter tiny grazing slivers (< 6 pixels) on backface report, keep interior hits >= 3 px.
    interior_sig = {k: v for k, v in sorted(interior_hits.items(), key=lambda x: -x[1]) if v >= 3}
    gear_sig = {k: v for k, v in sorted(gear_hits.items(), key=lambda x: -x[1]) if v >= 4}
    backface_sig = {k: v for k, v in sorted(backface_hits.items(), key=lambda x: -x[1]) if v >= 25}

    report = {
        "aircraft": key,
        "sample_frame": sample_frame,
        "gear": round(gear_val, 4),
        "resolution": res,
        "interior_exposed": interior_sig,
        "gear_exposed_when_up": gear_sig,
        "door_gaps": door_gaps,
        "backface_candidates": backface_sig,
    }
    dest = MOTION / f"{key}-shell-audit.json"
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(json.dumps(report, indent=2), encoding="utf8")

    issues = len(interior_sig) + len(gear_sig) + len(door_gaps)
    status = "FAIL" if issues else "PASS"
    print(f"[{status}] {key:8s} gear={gear_val:.3f} (frame {sample_frame}) | interior={sum(interior_sig.values()):4d}px ({len(interior_sig)}) | gear_up={sum(gear_sig.values()):4d}px ({len(gear_sig)}) | door_gaps={len(door_gaps)} | backfaces={sum(backface_sig.values()):4d}px")
    for k, v in list(interior_sig.items())[:8]:
        print(f"    INTERIOR {v:4d}px  {k}  {np.round(where[k][0], 2).tolist()} {np.round(where[k][1], 2).tolist()}")
    for k, v in list(gear_sig.items())[:6]:
        print(f"    GEAR_UP  {v:4d}px  {k}")
    for g in door_gaps:
        print(f"    DOOR_GAP {g['name']} p{g['part']} @ {g['center']} edge_near={g['edge_near_skin_count']}/8 min_gap={g['min_edge_gap_m']}m")
    if strict and issues:
        return 1
    return 0


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("aircraft", nargs="*", default=["MiG-29A", "F-20", "F-5A", "J-7G", "F-15C", "J-12", "B737-800"])
    p.add_argument("--res", type=int, default=180)
    p.add_argument("--strict", action="store_true")
    args = p.parse_args()
    code = 0
    for ac in args.aircraft:
        code |= audit(ac, res=args.res, strict=args.strict)
    sys.exit(code)
