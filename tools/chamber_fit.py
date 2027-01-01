# SPDX-License-Identifier: GPL-3.0-or-later
"""Fit a set of airframe-specific fuel compartments to a measured empty space.

The component meshes, folded gear, passage clearances, installed equipment,
frame stations and fin/wing attachment planes constrain the result. A grid
is used offline only. The exported walls are closed, oriented manifolds.
"""
import argparse
from itertools import permutations
import json
import math
from pathlib import Path

import numpy as np
from scipy import ndimage as nd

import fuel_surface as fs
import fuel_tanks as ft
import tank_bays as tb

ROOT = Path(__file__).resolve().parents[1]


def direct(rows):
    return np.asarray(rows, dtype=np.float64)


def triangle_volume(v, f):
    p = v[f]-v[0]
    return (np.cross(p[:, 1], p[:, 2])*p[:, 0]).sum()/6.


def boundary(field, low, step):
    """Piecewise-linear isosurface. Adjacent cubes share their face diagonal.

    Each of the six tetrahedra has one, two or three inside corners. Number
    the crossing grid edges once globally, then orient outwards. Linear
    interpolation across a sign change avoids rectilinear terracing.
    """
    if any(a.max() >= 0 for axis in range(3) for a in (field.take(0, axis), field.take(-1, axis))):
        raise ValueError("boundary cut by allocation window")
    size = field.size
    strides = np.array([field.shape[1]*field.shape[2], field.shape[2], 1])
    values = np.ascontiguousarray(field).ravel()
    mask = field > 0.
    mixed = nd.maximum_filter(mask, 2, origin=-1) != nd.minimum_filter(mask, 2, origin=-1)
    base = np.flatnonzero(mixed)
    edges, inner = [], []
    for a, b, c in permutations(strides):
        ids = base[:, None]+np.array([0, a, a+b, a+b+c])
        code = (values[ids] > 0)@np.array([1, 2, 4, 8])
        for case in range(1, 15):
            group = ids[code == case]
            if not len(group):
                continue
            keep = [i for i in range(4) if case & (1 << i)]
            drop = [i for i in range(4) if i not in keep]
            def edge(i, j):
                return group[:, min(i, j)]*size+group[:, max(i, j)]
            segments = [edge(i, j) for i in keep for j in drop]
            for tri in ((0, 1, 2), (1, 3, 2)) if len(segments) == 4 else ((0, 1, 2),):
                edges.append(np.stack([segments[j] for j in tri], axis=1))
                inner.append(group[:, keep[0]])
    if not edges:
        raise ValueError("no fuel in bay")
    keys, ids = np.unique(np.concatenate(edges), return_inverse=True)
    faces = ids.reshape(-1, 3)
    a, b = keys//size, keys % size
    def xyz(index):
        return np.column_stack(np.unravel_index(index, field.shape))
    blend = (values[a]/(values[a]-values[b]))[:, None]
    vertices = xyz(a)*(1.-blend)+xyz(b)*blend
    p, q, r = np.moveaxis(vertices[faces], 1, 0)
    flip = (np.cross(q-p, r-p)*(xyz(np.concatenate(inner))-p)).sum(1) > 0
    faces[flip] = faces[flip, ::-1]
    return low+step*vertices, faces


def smooth(v, f, passes=3):
    """Alternating Laplacian steps to relax the grid diagonal without
    collapsing thin parts. A small tangential bias keeps outer edges fair."""
    i, j = f.ravel(), np.roll(f, -1, axis=1).ravel()
    count = np.maximum(1., np.bincount(i, minlength=len(v)))
    p = v.copy()
    for _ in range(passes):
        for gain in (.49, -.51):
            q = np.stack([np.bincount(i, p[j, k], minlength=len(p))/count for k in range(3)], 1)
            p += (q-p)*gain
    return p


def cancel_folds(faces):
    """When a thin fin collapses to a sheet, remove only coincident triangles
    of opposite winding. They enclose no volume and their fluxes cancel."""
    _, ids, count = np.unique(np.sort(faces, 1), axis=0, return_inverse=True, return_counts=True)
    ids = ids.ravel()
    a,b,c = faces.astype(np.int64).T
    winding = np.sign((b-a)*(c-a)*(c-b))
    pairs = (count == 2) & (np.bincount(ids, weights=winding) == 0)
    return faces[~pairs[ids]]


def crossings(v, f):
    """Count non-adjacent edge piercings of a closed triangular chamber.
    Use the integer drawing coordinates until computing barycentric ratios."""
    v = np.asarray(v, np.float64)
    edges = np.vstack((f[:,[0,1]], f[:,[1,2]], f[:,[2,0]]))
    edges = edges[edges[:,0]<edges[:,1]]
    triangles, spans = v[f], v[edges]
    low, high = triangles.min(1), triangles.max(1)
    low2, high2 = spans.min(1), spans.max(1)
    near, possible = [], []
    for i in range(0,len(edges),256):
        # Form the inexpensive bounding-box test one axis at a time.
        a,b = np.nonzero((low2[i:i+256,2,None]<=high[:,2]) & (high2[i:i+256,2,None]>=low[:,2]))
        a = a+i
        for axis in (1,0):
            use = (low2[a,axis]<=high[b,axis]) & (high2[a,axis]>=low[b,axis])
            a,b = a[use],b[use]
        if len(a):
            near.append(a)
            possible.append(b)
    x,y = np.concatenate(near), np.concatenate(possible)
    proper = ~(edges[x,:,None]==f[y,None,:]).any((1,2))
    x,y = x[proper], y[proper]
    p, q = np.moveaxis(spans[x],1,0)
    a, b, c = np.moveaxis(triangles[y],1,0)
    def dot(a,b):return np.einsum("ij,ij->i",a,b)
    e,h,d,t = b-a, c-a, q-p, p-a
    r = np.cross(d,h)
    u = np.cross(t,e)
    det = dot(e,r)
    polarity = np.sign(det)
    alpha, beta, length = (z*polarity for z in (dot(t,r),dot(d,u),dot(h,u)))
    mask = (abs(det)>1.e-12)&(alpha>=0)&(beta>=0)&(alpha+beta<=abs(det))&(length>0)&(length<abs(det))
    return int(mask.sum())


def compress(v, f, pitch, target):
    """Simplify before quantisation. Reject slits or collapsed facets."""
    import meshoptimizer as mo
    source = np.ascontiguousarray(f.ravel(), np.uint32)
    points = np.ascontiguousarray(v-v.mean(0), np.float32)
    radius = max(.1, np.ptp(v, 0).max())
    for count in (target, int(1.5*target), int(2.4*target), int(3.1*target)):
        dst = np.empty_like(source)
        n = mo.simplify(dst, source, points, target_index_count=count*3,
                        target_error=1.25*pitch/radius)
        used, inverse = np.unique(cancel_folds(dst[:n].reshape(-1, 3)), return_inverse=True)
        # A post-decimation Laplacian step can flip a long, narrow inlet
        # corner. Smooth on the regular grid only, before edge collapses.
        q = v[used]
        rounded = np.rint(q*fs.SCALE).astype(int)
        verts, remap = np.unique(rounded, axis=0, return_inverse=True)
        faces = remap.ravel()[inverse.reshape(-1, 3)]
        faces = cancel_folds(faces[(faces != np.roll(faces, 1, axis=1)).all(1)])
        indices, mapped = np.unique(faces, return_inverse=True)
        verts, faces = verts[indices], mapped.reshape(-1, 3)
        try:
            fs.watertight(verts.tolist(), faces.tolist())
        except ValueError:
            continue
        if triangle_volume(verts/fs.SCALE, faces) > 0. and not crossings(verts,faces):
            return verts, faces
    raise ValueError("cannot simplify the surface without introducing a leak")


def symmetric_shell(v, f):
    """Cut through the centre plane and share the cut vertices on reflection.

    A symmetric clearance field still acquires a lateral first moment from
    the voxel diagonal and the order of edge collapses. For a centre bay,
    close a half shell against its own reflection. Compute the new volume
    and moments from those triangles, including saddles around dry voids.
    """
    source = [tuple(map(int, p)) for p in v]
    original = triangle_volume(np.asarray(v)/fs.SCALE, np.asarray(f))
    candidates = []
    for side in (1, -1):
        verts, tri = {}, []
        def vertex(p):
            return verts.setdefault(p, len(verts))
        for face in f:
            corners = [source[i] for i in face]
            if max(p[0]*side for p in corners) <= 0:
                continue
            rim = []
            for a,b in zip(corners[-1:]+corners[:-1], corners):
                if a[0]*b[0]<0:
                    # Use the same integer numerator in either direction.
                    rim.append((0, *(round((b[0]*a[j]-a[0]*b[j])/(b[0]-a[0])) for j in (1,2))))
                if b[0]*side>=0:
                    rim.append(b)
            rim = list(dict.fromkeys(rim))
            for i in range(2,len(rim)):
                half = [rim[0],rim[i-1],rim[i]]
                tri.append([vertex(p) for p in half])
                tri.append([vertex((-x,y,z)) for x,y,z in reversed(half)])
        try:
            fs.watertight(list(verts),tri)
        except ValueError:
            continue
        points, faces = np.asarray(list(verts)),np.asarray(tri)
        volume = triangle_volume(points/fs.SCALE,faces)
        if volume>0. and not crossings(points,faces):
            candidates.append((abs(volume-original),points,faces))
    if not candidates:
        raise ValueError("centre plane splits the tank or pinches a corner")
    return min(candidates,key=lambda item:item[0])[1:]


def chamber_grid(craft, plan):
    spec = craft.spec
    width = plan.get("width", spec["plan"]["ribs"][0][0])
    step = craft.step
    nx = int(math.ceil(width/step))
    low = np.array([-nx*step, plan["height"][0], plan["window"][0]])-step*2
    high = np.array([nx*step, plan["height"][1], plan["window"][1]])+step*2
    return tb.Grid(low, high, step)


def annexed(plan):
    """Plan of the bags outside the body, such as those in a wheel fairing.
    They have their own frames and contour and a published or derived volume."""
    shared = {k: plan[k] for k in ("step", "pitch", "style") if k in plan}
    return dict(shared, paired=True, **plan["annex"])


def save_space(root, key, spec, fits, plan, work, name=None):
    """Sample the real structure once. Grid caches are local build products."""
    folder = root/"local/bake"
    if not tb.clean_pose(folder, key):
        raise ValueError(f"{key}: a current gear-up sample is required")
    if (root/f"build/pictures/motion/{key}.jsonl").stat().st_mtime_ns < (folder/(key+".json")).stat().st_mtime_ns:
        raise ValueError(f"{key}: pose predates assembly")
    large = spec["role"] in ("liner", "transport", "bomber")
    step = plan.get("step", .06 if large else .027)
    craft = tb.Airframe(root, folder, key, spec, fits, step)
    grid = chamber_grid(craft, plan)
    margin = .041 if large else .016
    # Floor protection is digitised below. Measure the cabin mesh itself,
    # without discarding an entire station for a single low service panel.
    craft.spec = dict(craft.spec, role="survey")
    masks = craft.survey(grid, margin)
    x, y, z = np.ix_(*grid.axes)
    masks["outside"] |= abs(x) > plan.get("width", craft.plan["ribs"][0][0])-.009
    if spec["role"] == "liner":
        masks["cabin"] |= y >= plan["height"][1]
    work.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(work/((name or key)+".npz"), low=grid.low, step=step, **masks)
    available = ~np.logical_or.reduce(list(masks.values()))
    print(f"{key}: {available.sum()*step**3*1000:.1f} L before frame allowances", flush=True)


def read_space(path):
    with np.load(path) as archive:
        masks = {k: archive[k] for k in archive.files if k not in ("low", "step")}
        step = float(archive["step"])
        grid = tb.Grid(archive["low"], archive["low"]+np.array(masks["outside"].shape)*step, step)
    return grid, masks


def contours(z,x,y,sections):
    # Station order and signed powers follow the loft in geometry.ts.
    # A lateral offset denotes a mirrored pair of nacelles or ducts.
    rows = direct([list(row[:4])+[row[4] if len(row)>4 else 0.,row[5] if len(row)>5 else 1.]
                   for row in sections])
    w,b,t,c,k = (np.interp(z,rows[:,0],rows[:,j]) for j in range(1,6))
    h = .5*(t-b)
    if (np.diff(rows[:,0])<=0.).any() or min(w.min(),h.min(),k.min())<=0.:
        raise ValueError("invalid compartment contour")
    if (k==1.).all():
        radial=np.hypot((abs(x)-c)/w,(y-.5*(b+t))/h)
    else:
        radial=(abs((abs(x)-c)/w)**(2./k)+abs((y-.5*(b+t))/h)**(2./k))**(.5*k)
    return np.minimum((1.-radial)*np.minimum(w,h),np.minimum(z-rows[0,0],rows[-1,0]-z))


def limit_shape(grid, plan, shape):
    x, y, z = np.ix_(*grid.axes)
    # The Lightning's detachable lower tank has its own real carrier skin.
    if plan["style"] == "ventral":
        rows = direct(shape["bellyTank"])[:, :4]
        w, bottom, top = [np.interp(z, rows[:, 0], rows[:, j]) for j in range(1, 4)]
        h = .5*(top-bottom)
        return (1.-np.hypot(x/w, (y-.5*(bottom+top))/h))*np.minimum(w, h)
    if "pods" in plan:
        return contours(z, x, y, plan["pods"])
    if "profile" in plan:
        rows = direct(plan["profile"])
        w, bottom, top = [np.interp(z, rows[:, 0], rows[:, j]) for j in range(1, 4)]
        h = .5*(top-bottom)
        n = plan.get("corner", 5.5 if plan["style"] == "caisson" else 3.4)
        radial = (abs(x/w)**n+abs((y-.5*(bottom+top))/h)**n)**(1./n)
        room = np.minimum((1.-radial)*np.minimum(w,h),
                          np.minimum(z-rows[0,0], rows[-1,0]-z))
        if "envelope" in plan or "barrel_fan" in plan:
            # At the junction of a spine and a barrel neither ellipse
            # encloses their combined bounding rectangle. Use their union.
            combined = np.full(grid.shape,-1.e6)
            envelopes=list(plan.get("envelope",[]))
            if "barrel_fan" in plan:
                z0,x0,y0=plan["barrel_fan"]
                envelopes.extend([shape["barrel"],[[z0+a,w,y0+b,y0+t,x0+c,k]
                                    for a,w,b,t,c,k in shape["fan"]]])
            for sections in envelopes:
                combined = np.maximum(combined,contours(z,x,y,sections))
            room = np.minimum(room,combined-.003)
        ducts=list(plan.get("passages",[]))
        if "paired_duct" in plan:ducts.append(plan["paired_duct"])
        for duct in ducts:
            room=np.minimum(room,-contours(z,x,y,duct)-.006)
        return room
    return np.broadcast_to(1.e6, grid.shape)


def compartments(grid, masks, shape, plan):
    """Construct the walls between bays before looking for a liquid volume."""
    step = grid.step
    # A line of sight through a panel joint can cross a cell well inside
    # the skin. It must not excavate a separate, sealed bubble in a tank.
    # Keep all exterior-connected space, then cut away the measured voids
    # and the swept gear. A separate visibility check uses the actual skin.
    blocked = ~nd.binary_fill_holes(~masks["outside"])
    for k,mask in masks.items():
        if k != "outside":
            blocked |= mask
    blocked |= nd.maximum_filter(masks["gear"], size=3)
    if plan.get("well_clearance_m"):
        width=math.ceil(plan["well_clearance_m"]/step)
        blocked |= nd.maximum_filter(masks["well"],size=2*width+1)
    if plan.get("duct_clearance"):
        z = grid.axes[2][None,None,:]
        duct=nd.maximum_filter(masks["engine"],size=3)
        for a,b in plan["duct_clearance"]:
            blocked |= duct&(z>=a)&(z<=b)
    if plan["style"] == "caisson":
        # Underfloor service panels must be accessible from the belly. A
        # closed bubble around a hydraulic package is not an installation.
        pocket = nd.maximum_filter(masks["equipment"], size=3)
        blocked |= np.logical_or.accumulate(pocket[:, ::-1], axis=1)[:, ::-1]
    # Do not duplicate a clear path on the opposite side of a pump or door.
    free = ~blocked & ~blocked[::-1]
    rough = nd.distance_transform_edt(free)-nd.distance_transform_edt(~free)
    # Continuous clearance field. Preserve accommodation for narrow ducts
    # and the equipment even where the main contours are highly rounded.
    sigma = (1.71, 1.71, 2.42) if plan["style"] == "bladder" else (1.32, 1.32, 1.95)
    signed = np.minimum(nd.gaussian_filter(rough, sigma), rough+.22)*step
    signed = np.minimum(signed, limit_shape(grid, plan, shape))
    x, y, z = np.ix_(*grid.axes)
    signed = np.minimum(signed, np.minimum(y-plan["height"][0], plan["height"][1]-y))
    if "deck" in plan:
        # The barrel can be high in the middle and low at the shoulders.
        # Retain the duct sill, dorsal brake trough or heat shield even at
        # stations where the central section alone would allow more fuel.
        deck=direct(plan["deck"])
        level=np.interp(z,deck[:,0],deck[:,1])
        signed=np.minimum(signed,level-y)
    cuts = [plan["window"][0], *plan["stations"], plan["window"][1]]
    if len(cuts) != len(plan["names"])+1 or any(b <= a for a, b in zip(cuts, cuts[1:])):
        raise ValueError(f"invalid stations {cuts}")
    seams = shape.get("seams", [-1.e6, 1.e6])
    pitch = plan["pitch"]
    gap = max(.007, step*.38)
    groups = []
    for name, a, b in zip(plan["names"], cuts, cuts[1:]):
        first,last=plan.get("frame_limits",{}).get(name,(a,b))
        if not a<=first<last<=b:
            raise ValueError(f"{name}: outside its frame interval")
        a,b=first,last
        low, high = a+gap, b-gap
        if "profile" in plan:
            low, high = max(low, plan["profile"][0][0]), min(high, plan["profile"][-1][0])
        carrier = 1 if high <= seams[0] else 2 if low >= seams[1] else 0
        if any(low < seam < high for seam in seams):
            raise ValueError(f"{name}: crosses a structural seam")
        paired = plan.get("paired", False) or name in plan.get("split", [])
        sel = slice(max(0, np.searchsorted(grid.axes[2], low)-2),
                    min(grid.shape[2], np.searchsorted(grid.axes[2], high)+2))
        coords = z[:, :, sel]
        ends = np.minimum(coords-low, high-coords)
        field = signed[:, :, sel]
        if paired:
            inner = plan.get("inboard", {}).get(name, gap)
            if isinstance(inner,list):
                rows=direct(inner)
                inner=np.interp(coords,rows[:,0],rows[:,1])
            field = np.minimum(field, x-inner)
            field = np.minimum(field, plan.get("outboard",{}).get(name,1.e6)-x)
        # Smooth minimum for a radiused bladder end. The cap stays inside
        # both the available airframe and the permitted frame stations.
        radius = min((high-low)*.23, pitch*.22 if plan["style"] in ("bladder","saddle") else pitch*.125)
        origin = grid.low+step*(.5+np.array([0, 0, sel.start]))
        style = plan.get("materials",{}).get(name,plan["style"])
        zone = dict(name=name, part=int(carrier), style=style, field=field, paired=paired,
                    allowance=plan.get("allowance",{}).get(name,1.e6),
                    ends=ends, radius=radius, step=step, origin=origin)
        if name in plan.get("dorsal",{}):
            # Separate bags above a tapered structural shelf. Preserve
            # the shelf clearance even where a dorsal bag overhangs a duct.
            rows=direct(plan["shelf"])
            shelf=np.interp(coords,rows[:,0],rows[:,1])
            web=.005
            zone["field"]=np.minimum(field,shelf-y-web)
            groups.append(dict(zone,name=plan["dorsal"][name],field=np.minimum(field,y-shelf-web)))
        groups.append(zone)
    return groups


def field_at(c, clearance):
    # The end frames are fixed structure, not an extra allowance of empty
    # space. Loft right up to them even on slender vessels.
    # A broad main cell should not drive a slender balance cell to zero.
    # Cap the allowance at a third of the locally available half thickness.
    a, b, r = c["field"]-min(clearance, .32*c["field"].max(),c["allowance"]), c["ends"], c["radius"]
    return np.minimum(a,b)-np.maximum(0.,r-abs(a-b))**2/(4.*r)


def components(field):
    # An annular compartment may wrap round an inlet. Do not count isolated
    # slivers in adjacent fairings without a feed or an attachment.
    labels, count = nd.label(field > 0.)
    sizes = np.bincount(labels.ravel())[1:]
    if not count:
        return labels, []
    return labels, [(int(sizes.max()), int(sizes.argmax()+1))] if sizes.max() >= 45 else []


def estimate(c, gap):
    """Midpoint estimate only for finding a starting clearance. The final
    capacity always comes from integrating the fitted surface."""
    _, sizes = components(field_at(c,gap))
    return sum(n for n, _ in sizes)*c["step"]**3*(2 if c["paired"] else 1)


def rounded_component(c, gap, name, labels, index):
    """Fit inside one connected component. Do not close a hole around a duct."""
    at = np.nonzero(labels == index)
    crop = tuple(slice(max(0, v.min()-1), v.max()+2) for v in at)
    selected = labels[crop] == index
    a = field_at(c,gap)[crop]
    # Resolve near-coincident corners before extracting triangles.
    a = np.where(selected, np.maximum(a, c["step"]*.003), np.minimum(a, -c["step"]*.003))
    a = np.pad(a, 1, constant_values=-c["step"])
    offset = c["origin"]+c["step"]*np.array([sl.start-1 for sl in crop])
    # Give any internal dry island a channel to its nearest bulkhead.
    # This removes fuel, never a measured obstruction. Narrow, unconnected
    # pockets otherwise survive simplification as closed internal shells.
    holes = nd.binary_fill_holes(a>0.) & (a<=0.)
    if holes.any():
        external = (a<=0.) & ~holes
        target = nd.distance_transform_edt(~external, return_distances=False, return_indices=True)
        channel = holes.copy()
        for p in np.argwhere(holes):
            end = target[(slice(None),*p)]
            path = np.rint(np.linspace(p,end,int(np.max(abs(end-p)))+1)).astype(int)
            channel[tuple(path.T)] = True
        a = np.minimum(a,(nd.distance_transform_edt(~channel)-1.6)*c["step"])
    for sigma in (.83, 1.1, 1.45, 1.8, 2.2):
        # A void narrower than a service seam cannot be a usable bladder
        # neck. Retreat such capillaries before triangulating the volume.
        fair = np.minimum(nd.gaussian_filter(a, sigma), a+.12*c["step"])
        labels, sizes = components(fair)
        if not sizes:
            break
        fair = np.where(labels == sizes[0][1], fair, np.minimum(fair, -.003*c["step"]))
        verts, triangles = boundary(fair, offset, c["step"])
        verts = smooth(verts, triangles, 5)
        target = max(420, min(1320, int(len(verts)**.60*2.7)))
        try:
            v, f = compress(verts, triangles, c["step"], target)
            if not c["paired"]:
                v, f = symmetric_shell(v, f)
            break
        except ValueError:
            continue
    else:
        raise ValueError(f"{name}: resolve the narrow frame before fitting")
    if not sizes:
        raise ValueError(f"{name}: vanished after rounding")
    # Set the reference for attitude-dependent liquid slope at the chamber
    # centroid; it is recomputed by the native builder from these vertices.
    return dict(name=name, part=c["part"], style=c["style"], v=v.tolist(), f=f.tolist())


def mirrored(value, name, part=None):
    return dict(value, name=name, part=value["part"] if part is None else part,
                v=[[-x,y,z] for x,y,z in value["v"]], f=[[a,c,b] for a,b,c in value["f"]])


def fit_bodies(groups, gap):
    made = []
    for c in groups:
        labels, sizes = components(field_at(c,gap))
        if not sizes:
            raise ValueError(f'{c["name"]}: no continuous volume between frames')
        name = c["name"]
        chamber = rounded_component(c, gap, name, labels, sizes[0][1])
        if c["paired"]:
            made.append(mirrored(chamber, name+"-L"))
            chamber["name"] += "-R"
        made.append(chamber)
    return made


def total_volume(chambers):
    return sum(triangle_volume(direct(c["v"])/fs.SCALE, np.asarray(c["f"])) for c in chambers)


def fit_groups(groups, need):
    # Prefer expansion space, but never manufacture it by growing through a wall.
    step = groups[0]["step"]
    target = need*ft.EXPANSION
    def room(gap):
        return sum(estimate(c, gap) for c in groups)
    lo, hi = .4*step, max(np.max(c["field"]) for c in groups)*.32
    minimum = lo
    for _ in range(12):
        mid = (lo+hi)*.5
        if room(mid) < target:
            hi = mid
        else:
            lo = mid
    gap = lo
    for _ in range(4):
        result = fit_bodies(groups, gap)
        volume = total_volume(result)
        if volume >= target*.99 or gap <= minimum+1.e-5:
            break
        # Solve against measured rather than voxel volume on the last step.
        slope = (room(gap-.3*step)-room(gap+.3*step))/(.6*step)
        gap = max(minimum, gap-max(.03*step, (target-volume)/max(.01, slope)))
    return result, gap


def trim_pair(shape, litres):
    """Integral tail tank lofted along the stabiliser, in front of its elevator shaft."""
    ribs = shape["tailplane"]
    x0, _, z0 = shape["tailPin"]
    sections = np.linspace(.53, 8.50, 23)
    u = np.linspace(.136, .572, 13)
    def build(depth):
        vertices, faces = [], []
        for j, x in enumerate(sections):
            _, lead, trail, height, thick = ft.between(ribs, x)
            chord = trail-lead
            hinge = z0+(x-x0)*shape["elevatorSweep"]
            if lead+u[-1]*chord > hinge-.08:
                raise ValueError("trim tank at elevator shaft")
            ring = [(x, height+s*.5*thick*depth*ft.profile(q), lead+q*chord)
                    for s, values in ((-1, u), (1, u[::-1])) for q in values]
            n, at = len(ring), len(vertices)
            if j:
                for i in range(n):
                    a, b = at+i, at+(i+1)%n
                    faces.extend(((a-n, b-n, a), (a, b-n, b)))
            vertices.extend(ring)
        at = len(vertices)-n
        for i in range(1, n-1):
            faces.extend(((0, i+1, i), (at, at+i, at+i+1)))
        v, f = np.asarray(vertices), np.asarray(faces)
        if triangle_volume(v, f) < 0:
            f = f[:, ::-1]
        return v, f
    full = triangle_volume(*build(1.))
    scale = litres*.0005*ft.EXPANSION/full
    if scale > .94:
        raise ValueError(f"insufficient stabiliser depth: {scale}")
    verts, faces = build(scale)
    c = dict(name="TRIM-R", part=10, style="trim", v=np.rint(verts*fs.SCALE).astype(int).tolist(), f=faces.tolist())
    return [mirrored(c, "TRIM-L", 9), c]


def ray_heights(points, triangles, x, z):
    """Intersections in y, in ascending order, for a vertical pickup line."""
    a, b, c = np.moveaxis(points[triangles], 1, 0)
    ab, ac = b-a, c-a
    d = ab[:, 0]*ac[:, 2]-ac[:, 0]*ab[:, 2]
    dx, dz = x-a[:, 0], z-a[:, 2]
    ok = abs(d)>1.e-12
    d = np.where(ok, d, 1.)
    u = (dx*ac[:, 2]-dz*ac[:, 0])/d
    v = (dz*ab[:, 0]-dx*ab[:, 2])/d
    ok &= (u >= 0.) & (v >= 0.) & (u+v < 1.)
    heights = (a[:, 1]+u*ab[:, 1]+v*ac[:, 1])[ok]
    return np.unique(np.round(heights, 7))


def collector(chambers, plan):
    """A low sump with room for the actual pickup and riser. Check nine
    vertical lines across the installation, not a centroid in an air duct."""
    choices = [c for c in chambers if c["name"].split("-")[0].split(".")[0] == plan["feed"]]
    if not choices:
        choices = [c for c in chambers if c["name"].startswith(plan["feed"])]
    chamber = max(choices, key=lambda c: (total_volume([c]), c["name"]))
    v, f = direct(chamber["v"])/fs.SCALE, np.asarray(chamber["f"])
    low, high = v.min(0), v.max(0)
    span = high-low
    big = plan["step"] >= .04 if "step" in plan else False
    for radius in ([.155, .115, .085] if big else [.079, .064, .047, .034, .024]):
        if np.min(span)<2.*radius:
            continue
        best = None
        for x in np.linspace(low[0]+radius,high[0]-radius,13):
            for z in np.linspace(low[2]+radius,high[2]-radius,15):
                depths = [ray_heights(v, f, x+radius*s, z+radius*t)
                          for s in (-1,0,1) for t in (-1,0,1)]
                if any(len(d)<2 or len(d)%2 for d in depths):
                    continue
                bottom, top = max(d[0] for d in depths), min(d[1] for d in depths)
                height = min((top-bottom)*.39, radius*1.41)
                if height<.57*radius or bottom-min(d[0] for d in depths)>.035:
                    continue
                score = bottom+.075*abs(x)+.047*abs(z-(high[2]+low[2])*.5)-.1*height
                if best is None or score<best[0]:
                    best = score,[chamber["part"],[x,bottom+height+.005,z],[radius,height,radius]]
        if best:
            return [best[1][0], *[[round(float(v), 4) for v in r] for r in best[1][1:]]], chamber["name"]
    raise ValueError(f'{chamber["name"]}: no location for a pickup')


def transfer_port(vessel):
    """Fit a pickup screen, valve and a vertical quantity probe to a bay.

    The full mounting footprint has to fit the same connected liquid
    interval. A shaft through a hole in a saddle or across two arms of a
    single bladder is not a legal installation.
    """
    v=direct(vessel["v"])/fs.SCALE
    ids=np.asarray(vessel["f"])
    a,b,c=np.moveaxis(v[ids],1,0)
    normals=np.cross(b-a,c-a)
    area=np.linalg.norm(normals,axis=1)
    low,high=v.min(0),v.max(0)
    size=high-low
    centers=(a+b+c)/3.
    mid=(high+low)*.5
    score=(centers[:,1]-low[1])+.07*np.linalg.norm(centers[:,[0,2]]-mid[[0,2]],axis=1)
    score+=.035*(1.+normals[:,1]/np.maximum(1.e-10,area))
    ranked=np.argsort(score)
    targets=centers[ranked[normals[ranked,1]<-.38*area[ranked]]]
    r=min(.075,max(.019,triangle_volume(v,ids)**(1./3.)*.043),min(size)*.15)
    for scale in (1.,.77,.55,.38,.26):
        radius=round(r*scale,4)
        if radius<.005:continue
        options=[]
        # A centre-plane split can add many slim triangles along the
        # bottom seam. Do not let those exhaust a fixed candidate count.
        for x,_,z in targets:
            bands=[ray_heights(v,ids,x+sx*radius,z+sz*radius)
                   for sx,sz in [(0,0),(-1,-1),(-1,1),(1,1),(1,-1),(0,-1),(0,1),(-1,0),(1,0)]]
            if any(len(h)<2 or len(h)%2 for h in bands):continue
            floor=max(h[0] for h in bands)
            roof=min(h[1] for h in bands)
            if roof-floor<2.42*radius+.006 or floor-min(h[0] for h in bands)>radius*.6:continue
            # The base and fasteners sit below the pump motor; the pickup
            # is just above the actual bottom skin.
            y=floor+.97*radius+.0025
            value=floor+.11*abs(x-mid[0])+.035*abs(z-mid[2])-.021*(roof-floor)
            options.append((value,[round(float(n),4) for n in (x,y,z,radius,roof-.0025)]))
            if len(options)>=5:break
        if options:return min(options)[1]
    raise ValueError(vessel["name"]+": no supported transfer-valve footprint")


def ports(chambers,feed):
    return {c["name"]:transfer_port(c) for c in chambers if c["name"]!=feed}


def fit_ports(keys):
    path=ROOT/"data/fuel-tanks.json"
    tables=json.loads(path.read_text("utf8"))
    for key in keys:
        entry=tables["aircraft"][key]
        raw=json.loads((ROOT/"data/tank-forms"/(key+".json")).read_text("utf8"))
        entry["ports"]=ports(raw["chambers"],entry["feed"])
        print(key,len(entry["ports"]),"transfer fittings",flush=True)
    tb.write(path,tables)
    tb.place_pumps(ROOT,tb.rows_of(ROOT)[0],tables["aircraft"])


def rating(key, spec):
    # Read the generator input, not an earlier build's restricted capacity.
    import csv
    with (ROOT/"data/fleet.csv").open(encoding="utf8") as stream:
        row = next((r for r in csv.DictReader(stream) if r["id"] == key), None)
    return float(row["fuel"]) if row else ft.rated_kg(spec)


def propose(key, spec, plan, entry, grid, masks, shape, folder, dry=False):
    groups = compartments(grid, masks, shape, plan)
    required = rating(key, spec)/ft.DENSITY
    share = entry["share"][2]/sum(entry["share"])
    roots = 2.*sum(ft.bay_volume(spec["plan"]["ribs"], bay) for bay in entry.get("root", []))
    trim = plan.get("quantity", {}).get("trim", 0.)
    need = share*required-roots/ft.EXPANSION-trim*.001
    if "annex" in plan:
        need -= plan["annex"]["litres"]*.001/ft.EXPANSION
    if dry:
        survey(key, groups, need)
        return
    chambers, gap = fit_groups(groups, need)
    if "annex" in plan:
        own = {n+s for n in plan["annex"]["names"] for s in ("-L", "-R")}
        kept = json.loads((ROOT/"data/tank-forms"/(key+".json")).read_text("utf8"))["chambers"]
        chambers += [c for c in kept if c["name"] in own]
    pickup, feed = collector(chambers, plan)
    if trim:
        # The trim and central box volumes have the same ullage ratio.
        # The usable amounts then retain their TCDS split at full charge.
        ratio = (total_volume(chambers)+roots)/(required*share-trim*.001)
        chambers += trim_pair(shape, trim*ratio/ft.EXPANSION)
    volume = total_volume(chambers)
    print(f'{key}: fitted {(volume+roots)*1000:.2f} L, need {share*required*1000:.2f}, '
          f'clearance {gap:.4f} m, feed {feed}, {len(chambers)} chambers', flush=True)
    signature = fs.write(folder/"tank-forms"/(key+".json"), key, chambers)
    record = dict(form=signature, pickup=pickup, feed=feed, ports=ports(chambers,feed))
    (folder/(key+".json")).write_text(json.dumps(record)+"\n", "utf8")


def propose_annex(key, entry, sub, grid, masks, shape, folder, dry=False):
    """Fit only the bags outside the body and keep every other chamber."""
    groups = compartments(grid, masks, shape, sub)
    need = sub["litres"]*.001/ft.EXPANSION
    if dry:
        survey(key, groups, need)
        return
    raw = json.loads((ROOT/"data/tank-forms"/(key+".json")).read_text("utf8"))["chambers"]
    own = {n+s for n in sub["names"] for s in ("-L", "-R")}
    added, gap = fit_groups(groups, need)
    volume = total_volume(added)
    print(f"{key}: fairing bags {volume*1000:.1f} L, wanted {sub['litres']:.1f}, clearance {gap:.4f} m", flush=True)
    chambers = [c for c in raw if c["name"] not in own]+added
    signature = fs.write(folder/"tank-forms"/(key+".json"), key, chambers)
    record = dict(form=signature, pickup=entry["pickup"], feed=entry["feed"], ports=ports(chambers, entry["feed"]))
    (folder/(key+".json")).write_text(json.dumps(record)+"\n", "utf8")


def adopt(keys, folder):
    """Only copy explicitly selected, inspected results."""
    path = ROOT/"data/fuel-tanks.json"
    tables = json.loads(path.read_text("utf8"))
    specs, _ = tb.rows_of(ROOT)
    for key in keys:
        info = json.loads((folder/(key+".json")).read_text("utf8"))
        entry = tables["aircraft"][key]
        entry.pop("cells", None)
        entry.update(info)
        spec = specs[key]
        layout = ft.layout(key, spec, entry, folder)
        short = max(0, round(1000.*(rating(key,spec)/ft.DENSITY-sum(layout["volume"]))))
        if short:
            raise ValueError(f"{key}: {short} L missing")
        if any(t["volume"]*ft.DENSITY < rating(key,spec)*t["share"] for t in layout["tanks"]):
            raise ValueError(f"{key}: one group cannot hold its assigned fuel")
        entry.pop("short", None)
    for key in keys:
        dest = ROOT/"data/tank-forms"/(key+".json")
        dest.parent.mkdir(exist_ok=True)
        dest.write_bytes((folder/"tank-forms"/dest.name).read_bytes())
    tb.write(path,tables)
    tb.place_pumps(ROOT,specs,tables["aircraft"])


def survey(key, groups, target):
    for bias in (.2, .6, 1.):
        parts = []
        for c in groups:
            labels, sizes = components(field_at(c, bias*c["step"]))
            mult = 2 if c["paired"] else 1
            volumes = [round(n*mult*1000.*c["step"]**3) for n,_ in sizes]
            parts.append((c["name"], volumes))
        print(f"{key} need {target*1000:.0f} L, clearance {bias:.1f} steps, "
              f"available {sum(sum(v) for _, v in parts)} L: {parts}", flush=True)


def inspect_shells(root, key, spec, fits, entry, work):
    """Local coordinates of outer wall, intrusion and clearance candidates."""
    folder = root/"local/bake"
    craft = tb.Airframe(root,folder,key,spec,fits)
    layout = ft.layout(key,spec,entry)
    clouds = {}
    for c in layout["chambers"]:
        points = tb.carried(craft,c["part"],tb.wall_samples(c, .014 if craft.step < .06 else .041))
        view={}
        bad = {"visible":tb.wall_exposure(craft,points,view)}
        if view:
            print(f"{key} {c['name']} tray removed {view['naked']}, beyond hull {view['outer']}, installed {view['visible']}",flush=True)
        if c["part"] < 3:
            for kind in ("cabin","well","engine"):
                bad[kind] = tb.enclosed(craft,kind,points)
            bad["engine"] |= tb.in_voids(craft,points)
        for tag, mask in bad.items():
            if not mask.any():
                continue
            p = points[mask]
            print(f"{key} {c['name']} {tag} {len(p)}/{len(points)}: {p.min(0).round(3)} .. {p.max(0).round(3)}",flush=True)
            clouds[c["name"]+"-"+tag]=p.astype(np.float32)
    if len(craft.group["trays"]):
        dry=np.unique(craft.xyz[craft.group["trays"].ravel()],axis=0)
        missing=dry[tb.clear_of_hull(craft,dry)]
        if len(missing):
            print(f"{key} structure beyond hull {len(missing)}: {missing.min(0).round(3)} .. {missing.max(0).round(3)}",flush=True)
            clouds["structure"]=missing
    for j,bay in enumerate((*layout["wing"],*layout["root"])):
        p = tb.wing_skins(spec["plan"],bay,1)
        shown = p[tb.exposed(craft,p)]
        if len(shown):
            print(f"{key} wing {j} visible {len(shown)}: {shown.min(0).round(3)} .. {shown.max(0).round(3)}",flush=True)
            clouds["wing-"+str(j)] = shown.astype(np.float32)
    work.mkdir(exist_ok=True, parents=True)
    np.savez_compressed(work/(key+".npz"), **clouds)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("action", choices=("space", "survey", "fit", "adopt","inspect","ports"))
    p.add_argument("keys", nargs="+")
    p.add_argument("--work", type=Path, default=ROOT/"build/cavity")
    p.add_argument("--out", type=Path, default=ROOT/"build/fitted")
    p.add_argument("--annex", action="store_true", help="the bags outside the body only")
    args = p.parse_args()
    if args.action=="ports":
        fit_ports(args.keys)
        return
    specs, installed = tb.rows_of(ROOT)
    plans = json.loads((ROOT/"data/tank-plans.json").read_text("utf8"))["aircraft"]
    tanks = ft.table()
    if args.action == "adopt":
        adopt(args.keys, args.out)
        return
    for k in args.keys:
        spec, plan, entry = specs[k], plans[k], tanks[k]
        sub = annexed(plan) if args.annex else plan
        name = k+".annex" if args.annex else k
        if args.action == "space":
            save_space(ROOT, k, spec, installed.get(k, []), sub, args.work, name)
            continue
        if args.action == "inspect":
            inspect_shells(ROOT,k,spec,installed.get(k,[]),entry,args.out)
            continue
        grid, masks = read_space(args.work/(name+".npz"))
        shape = json.loads((ROOT/f"data/shells/{k}.json").read_text("utf8"))
        if args.annex:
            propose_annex(k, entry, sub, grid, masks, shape, args.out, args.action == "survey")
            continue
        propose(k, spec, plan, entry, grid, masks, shape, args.out, args.action == "survey")


if __name__ == "__main__":
    main()
