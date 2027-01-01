# SPDX-License-Identifier: GPL-3.0-or-later
"""Closed fuel compartments in body axes, shared by the native and offline builders.

The walls are the source. No capacity or mass centre is taken from a bounding box.
Coordinates in data/tank-forms are in tenths of a millimetre. Unpacked coordinates
and moments use SI units. This module deliberately needs only the standard library.
"""
from collections import Counter
from functools import lru_cache
import hashlib
import json
import math
from pathlib import Path

DATA = Path(__file__).resolve().parents[1]/"data"
SCALE = 10000


def digest(value):
    encoded = json.dumps(value, sort_keys=True, ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha256(encoded.encode()).hexdigest()[:16]


def properties(points, faces):
    """Signed tetrahedra about a nearby origin. Return V, centroid, variances.

    For a linear coordinate over a tetrahedron, the mean square is the sum
    of the squared corner coordinates plus their squared sum, divided by 20.
    """
    origin = points[0]
    relative = [tuple(v-o for v, o in zip(p, origin)) for p in points]
    first, second, v6 = [0.]*3, [0.]*3, 0.
    for i, j, k in faces:
        a, b, c = relative[i], relative[j], relative[k]
        dv = (a[0]*(b[1]*c[2]-b[2]*c[1])+a[1]*(b[2]*c[0]-b[0]*c[2])+a[2]*(b[0]*c[1]-b[1]*c[0]))
        v6 += dv
        for axis in range(3):
            x, y, z = a[axis], b[axis], c[axis]
            first[axis] += dv*(x+y+z)
            second[axis] += dv*(x*x+y*y+z*z+(x+y+z)**2)
    if not v6 > 1.e-9:
        raise ValueError(f"no enclosed volume or inward wall ({v6/6.:.6g} m3)")
    mean = [v/(4.*v6) for v in first]
    centre = [o+m for o, m in zip(origin, mean)]
    variance = [v/(20.*v6)-m*m for v, m in zip(second, mean)]
    if min(variance) <= 0.:
        raise ValueError("degenerate chamber")
    return v6/6., centre, variance


def watertight(points, faces):
    """One connected skin with one oriented fan around each vertex.

    Two bubbles meeting at a point have matching half-edges too. They cannot
    share a pickup. The link at each vertex must be exactly one cycle.
    """
    if not faces or not points:
        raise ValueError("empty compartment")
    edges = Counter()
    links = [{} for _ in points]
    for face in faces:
        if len(face) != 3 or len(set(face)) != 3 or min(face) < 0 or max(face) >= len(points):
            raise ValueError(f"bad indices {face}")
        a,b,c = (points[i] for i in face)
        u,v = (tuple(x-y for x,y in zip(p,a)) for p in (b,c))
        if all(u[j-1]*v[j-2] == u[j-2]*v[j-1] for j in range(3)):
            raise ValueError("zero area tank face")
        for i in range(3):
            edges[face[i-1], face[i]] += 1
            links[face[i]][face[i-1]] = face[i-2]
    if len(edges) != len(faces)*3 or not all((v, u) in edges for u, v in edges):
        raise ValueError("compartment has a gap, duplicate face or non-manifold edge")
    if {a for a, _ in edges} != set(range(len(points))) or len({tuple(p) for p in points}) != len(points):
        raise ValueError("duplicate or unused tank vertex")
    reached, pending = {0}, [0]
    while pending:
        fan = links[pending.pop()]
        first = at = next(iter(fan))
        for j in range(len(fan)):
            if at not in reached:
                reached.add(at)
                pending.append(at)
            at = fan[at]
            if at == first and j+1 != len(fan):
                raise ValueError("two chamber walls pinch at one vertex")
    if len(reached) != len(points):
        raise ValueError("isolated fuel pocket or sealed bubble")


def unpack(chamber):
    points = [tuple(v/SCALE for v in p) for p in chamber["v"]]
    faces = chamber["f"]
    watertight(chamber["v"], faces)
    volume, centre, variance = properties(points, faces)
    half = [max(abs(p[i]-centre[i]) for p in points) for i in range(3)]
    return dict(name=chamber["name"], part=chamber["part"], style=chamber["style"],
                points=points, faces=faces, center=centre, half=half, volume=volume,
                equivalent=[math.sqrt(3.*v) for v in variance])


def column(cell, point):
    """Find the uninterrupted vertical interval around an installed part.

    A saddle can cross a vertical ray four or more times. Match only the
    interval containing the part, never the min/max of the whole shell.
    """
    x,y,z=point
    vertices=cell["points"]
    hits=[]
    for i,j,k in cell["faces"]:
        a,b,c=vertices[i],vertices[j],vertices[k]
        bx,bz=b[0]-a[0],b[2]-a[2]
        cx,cz=c[0]-a[0],c[2]-a[2]
        det=bx*cz-bz*cx
        if abs(det)<1.e-13:continue
        u=((x-a[0])*cz-(z-a[2])*cx)/det
        v=((z-a[2])*bx-(x-a[0])*bz)/det
        if min(u,v,1.-u-v)<-1.e-8:continue
        h=a[1]+u*(b[1]-a[1])+v*(c[1]-a[1])
        if all(abs(q-h)>1.e-7 for q in hits):hits.append(h)
    hits.sort()
    if len(hits)%2:return None
    return next(((low,high) for low,high in zip(hits[::2],hits[1::2]) if low<=y<=high),None)


@lru_cache(maxsize=32)
def load(key, signature, data=DATA):
    raw = json.loads((data/"tank-forms"/(key+".json")).read_text("utf8"))
    if raw.get("id") != key or raw.get("scale") != SCALE or digest(raw) != signature:
        raise ValueError(f"{key}: stale or mismatched tank forms")
    chambers = [unpack(c) for c in raw["chambers"]]
    if not chambers or len({c["name"] for c in chambers}) != len(chambers):
        raise ValueError(f"{key}: missing or duplicate tank identity")
    return chambers


def write(path, key, chambers):
    """Use small records to keep generated diffs readable and parsable."""
    raw = dict(id=key, scale=SCALE, chambers=chambers)
    def dump(value):
        return json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    lines = ['{', f' "id": {dump(key)}, "scale": {SCALE}, "chambers": [']
    for j, c in enumerate(chambers):
        unpack(c)
        header = {k: v for k, v in c.items() if k not in ("v", "f")}
        lines.append("  "+dump(header)[:-1]+",")
        for k in ("v", "f"):
            lines.append(f'   "{k}": [')
            lines.append(",\n".join("    "+",".join(map(dump, c[k][i:i+8])) for i in range(0, len(c[k]), 8)))
            lines.append("   ]"+("," if k == "v" else ""))
        lines.append("  }"+("," if j+1 < len(chambers) else ""))
    lines.extend([" ]", "}", ""])
    path.parent.mkdir(exist_ok=True, parents=True)
    path.write_text("\n".join(lines), encoding="utf8", newline="\n")
    if json.loads(path.read_text("utf8")) != raw:
        raise ValueError(f"{key}: shape round trip")
    return digest(raw)
