# SPDX-License-Identifier: GPL-3.0-or-later
"""Cross sections and vertical alignment for the featured road bridges.

Both the solver and the scene use the same elevation targets. A navigation
clearance is measured below the soffit, not at the pavement. Reference
datums, estimated parts of the profiles and the ODbL data are documented in
docs/roads-review29.md. None of the heights are a chart for navigation.
"""
from __future__ import annotations
import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
import json
import math
from pathlib import Path
import shutil
import struct
import zlib

import numpy as np
import shards
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components, dijkstra
from scipy.spatial import cKDTree
import road_delta
import street_pages

from strait_pages import CITY


@dataclass(frozen=True)
class Crossing:
    key: str
    name: str
    lat: float
    lon: float
    bearing: float
    # Limits of the opening to leave clear of generic piers.
    opening: tuple[float, float]
    # Limits of the high part of the navigation crossing.
    crown: tuple[float, float]
    soffit: float
    depth: float
    half_width: float
    # Max horizontal distance for finding connected approach spans.
    reach: float = 2900.

    @property
    def metric(self) -> np.ndarray:
        phi = math.radians(self.lat)
        den = 1.-.00669437999014*math.sin(phi)**2
        n = 6378137.*math.radians(1.)/math.sqrt(den)
        return np.array([n*math.cos(phi), n*(1.-.00669437999014)/den])

    @property
    def frame(self) -> np.ndarray:
        heading = math.radians(self.bearing)
        s, c = math.sin(heading), math.cos(heading)
        return np.array([[s, 0., -c], [0., 1., 0.], [c, 0., s]])

    def local(self, district, xyz):
        lat, lon = district["origin"]
        factor = self.metric/district["scale"]
        shift = np.array([lon-self.lon, self.lat-lat])*self.metric
        pts = xyz.astype(np.float64)
        pts[..., ::2] = pts[..., ::2]*factor+shift
        return pts @ self.frame.T


# Coordinates and azimuths are fits to the installed OSM centre lines.
# Distances are station values on the road's local axis, not a trigger.
SITES = (
    Crossing("sanxianzhou", "三县洲大桥", 26.04742,119.29844,171.3,
             (-234.,171.), (-178., -53.), 14.13, 1.9, 21.),
    Crossing("gushan", "鼓山大桥", 26.04315,119.352136,32.1,
             (-145.,231.), (35.,195.), 28., 2.65, 17.),
    Crossing("haicang", "海沧大桥东航道桥", 24.497080,118.068553,91.6,
             (-320.,320.), (-94.,94.), 55., 3., 24.),
    Crossing("langqi", "琅岐闽江大桥", 26.099057,119.536645,125.8,
             (-334.,334.), (-310.,310.), 55.1, 3.1, 17.),
    Crossing("guandu", "關渡大橋", 25.12555,121.45725,57.7,
             (-224.,224.), (-34.,34.), 15., 1.45, 14.),
    Crossing("xinbei", "新北大橋", 25.047,121.48527,95.5,
             (-185.,185.), (-60.,60.), 19., 1.7, 24.),
    Crossing("danjiang", "淡江大橋", 25.175547,121.417837,193.7,
             (-171.,446.), (125.,325.), 20., 2.8, 36.),
    Crossing("wuyuan", "五缘大桥", 24.541460,118.172619,114.5,
             (-102.,102.), (-49.,49.), 12.7, 1.8, 20.),
    Crossing("kinmen", "金門大橋", 24.450103,118.28603,76.9,
             (-497.,497.), (-370.,370.), 43., 4., 44.),
    Crossing("changmen", "长门特大桥", 26.133694,119.592534,2.45,
             (-273.,273.), (-243.,243.), 60.04, 3.4, 23.),
    Crossing("qingzhou", "青洲闽江大桥", 25.98844,119.47061,133.2,
             (-301.,301.), (-268.,268.), 46., 2.7, 19.),
    Crossing("kuipu", "魁浦大桥", 26.026889, 119.373984, 31.05,
             (-254., 254.), (-72., 72.), 29.1, 2.52, 16.5, 2350.),
    Crossing("sanjiang", "三江口大桥", 26.0002306, 119.4297845, 55.85,
             (-242., 242.), (-78., 78.), 36.93, 3.72, 18., 2880.),
    Crossing("youxizhou", "尤溪洲大桥", 26.052673, 119.282935, 32.65,
             (-162., 162.), (-59., 59.), 14.32, 2.39, 15.4, 1450.),
    Crossing("fuzhou_jiefang", "解放大桥", 26.0526402, 119.3070865, -28.666,
             (-162., 162.), (-26., 26.), 11.2, 1.22, 10., 690.),
    Crossing("minjiang", "闽江大桥", 26.053816, 119.316145, -3.01,
             (-129., 129.), (-17., 17.), 12.13, 1.42, 11., 810.),
    Crossing("jinshan", "金山大桥", 26.0612644, 119.2669099, -136.27,
             (-164., 164.), (-33., 33.), 14.1, 1.85, 17., 1190.),
    Crossing("xiazhang_north", "厦漳大桥北汊", 24.4270407, 117.9554768, 154.86,
             (-703., 703.), (-178., 178.), 60.893, 3.31, 19., 3090.),
    Crossing("xiazhang_south", "厦漳大桥南汊", 24.4022007, 117.9681954, 164.59,
             (-282., 282.), (-92., 92.), 43.82, 2.8, 19., 1330.),
    Crossing("xinglin", "杏林大桥", 24.560251, 118.08358, 115.14,
             (-67., 67.), (-40., 40.), 14.29, 1.91, 14., 1600.),
    Crossing("jimei", "集美大桥", 24.573, 118.12549, 139.5,
             (-135., 135.), (-80., 80.), 20.67, 2.5, 21., 1810.),
    Crossing("xiamen", "厦门大桥", 24.55944, 118.097479, 134.7,
             (-67., 67.), (-38., 38.), 11., 1.72, 15., 1240.),
    Crossing("xiangan", "翔安大桥", 24.5627356, 118.1743291, 47.258,
             (-153., 153.), (-99., 99.), 38.8, 3.5, 22., 2300.),
    Crossing("xiangan_west", "翔安大桥西通航段", 24.5574424, 118.1679376, 48.09,
             (-89., 89.), (-55., 55.), 26.8, 3.5, 20., 2080.),
    Crossing("xiangan_east", "翔安大桥东通航段", 24.5689374, 118.1833739, 63.57,
             (-89., 89.), (-55., 55.), 21.3, 3.5, 20., 2100.),
    *road_delta.sites(Crossing),
)


def load_json(path):
    return path.read_text("utf8")


def json_at(path):
    return json.loads(load_json(path))


def dump(path, value, indent=2):
    text = json.dumps(value, ensure_ascii=False, indent=indent,
                      separators=(",",":") if indent is None else None)
    path.write_text(text+"\n", encoding="utf8", newline="\n")


def spans(path: Path) -> np.ndarray:
    with path.open("rb") as f:
        tag, n = struct.unpack("<4sI", f.read(8))
        values = np.fromfile(f, "<f4")
    if tag != b"SP01" or len(values) != n*25:
        raise ValueError(f"Invalid deck record in {path.name}")
    return values.reshape(n, 25)


def nearby(city: Path, site: Crossing):
    for tile in json_at(city/"districts.json"):
        if abs(tile["lon"]-site.lon)*97000. > tile["width"]*.5+site.reach+15.:
            continue
        if abs(tile["lat"]-site.lat)*110400. > tile["height"]*.5+site.reach+15.:
            continue
        key = tile["key"]
        rows = spans(city/(key+".spans"))
        # Two endpoints, each with a pair of top and bottom edges.
        sections = site.local(json_at(city/(key+".json")), rows[:, :24].reshape(-1, 2, 4, 3))
        centre = sections[:, :, :2].mean(axis=(1, 2))
        use = np.flatnonzero((np.abs(centre[:, 0]) <= site.reach) &
                             (np.abs(centre[:, 2]) <= site.reach))
        if len(use):
            yield key, use, sections[use]


def _network(xyz):
    # Weld actual endpoints across district origins. Do not merge decks
    # crossing at different levels or roads separated by a median strip.
    p = xyz.reshape(-1, 3)
    pairs = cKDTree(p).query_pairs(.025, output_type="ndarray")
    adjacent = coo_matrix((np.ones(len(pairs)), pairs.T), shape=(len(p), len(p))).tocsr()
    n, labels = connected_components(adjacent, directed=False)
    count = np.bincount(labels)
    stations = np.column_stack([np.bincount(labels, p[:, k])/count for k in range(3)])
    ends = labels.reshape(-1, 2)
    length = np.linalg.norm(np.diff(xyz[..., ::2], axis=1), axis=2).ravel()
    graph = coo_matrix((length, ends.T), shape=(n, n)).tocsr()
    return stations, ends, count, graph


def _smooth_distance(d, r=36.):
    # Ease the change of grade over a short crest transition.
    return np.where(d >= r, d-r*.5, d*d/(2.*r))


def _positive(value, rounding=1.75):
    x = np.clip(value/rounding, 0., 1.)
    return np.maximum(0., value)*x*(2.-x)


def fit(city: Path, site: Crossing):
    pieces = list(nearby(city, site))
    records = np.vstack([row for _, _, row in pieces])
    midpoint = records[:, :, :2].mean(axis=2)
    direction = midpoint[:, 1]-midpoint[:, 0]
    length = np.linalg.norm(direction[:, ::2], axis=1)
    cross_section = midpoint.mean(axis=1)
    central = (np.abs(direction[:, 0]) > .89*length) & (np.abs(cross_section[:, 2]) <= site.half_width)
    if site.key=="gushan":
        # Separate the low riverside ramp under the southern approach.
        central &= cross_section[:, 1] > 6.
    if site.key=="xinbei":
        # Keep the two-wheeled loops under the central deck in place.
        central &= cross_section[:, 1] > 17.5
    seed = central & (cross_section[:, 0] >= site.crown[0]) & (cross_section[:, 0] <= site.crown[1])
    if not seed.any():
        raise ValueError(f"No navigation section for {site.key}")
    nodes, edges, degree, graph = _network(midpoint)
    starts = np.unique(edges[seed])
    dist = dijkstra(graph, directed=False, indices=starts, min_only=True)
    live = np.isfinite(dist)
    distance = _smooth_distance(dist)
    top = site.soffit+site.depth
    # Every terminal is fixed. Approach branches that meet the main deck
    # receive exactly the same height at a welded station. A high original
    # deck stays in place even if it exceeds the fitted vertical profile.
    grade = np.zeros(len(nodes))
    slopes = []
    for along in (-1, 1):
        select = live & ((nodes[:, 0]-.5*sum(site.crown))*along >= 0.)
        term = np.flatnonzero((degree == 1) & select)
        required = (top-nodes[term, 1])/np.maximum(.01, distance[term])
        value = max(.026, float(required.max(initial=0.))+.00001)
        grade[select] = value
        slopes.append(value)
    rate = grade[live]*distance[live]
    lift = np.zeros(len(nodes))
    lift[live] = _positive(top-rate-nodes[live, 1])
    # Preserve bank joins, and interpolate from stock structural depth to
    # the section used on the water crossing. The abutments do not move.
    # Blend out a steep DEM step where the approach saddle meets the
    # surveyed road. Relax only edges touching the adjusted section;
    # unrelated steep terrain and all terminal positions are fixed.
    bound = max(.047, *slopes)
    # Around a replaced river opening the old deck may already stand
    # higher than the modelled crest, especially beside a high bank.
    # Those limbs still meet the new girder and need a smooth grade.
    replaced = central & np.isfinite(dist[edges]).all(axis=1)
    replaced &= (cross_section[:,0]>site.opening[0])&(cross_section[:,0]<site.opening[1])
    for _ in range(180):
        affected = replaced | (lift[edges]>1.e-6).any(axis=1)
        left,right = edges[affected].T
        limit = length[affected]*bound
        desired = nodes[:,1]+lift
        excess = desired[left]-desired[right]
        a = np.where(excess>0,left,right)
        b = np.where(excess>0,right,left)
        adjust = (np.abs(excess)>limit+.0001) & (degree[b]>1)
        if not adjust.any():break
        np.maximum.at(lift,b[adjust],desired[a[adjust]]-limit[adjust]-nodes[b[adjust],1])
    depth_gain = (site.depth-.937)*np.clip(lift/6., 0., 1.)
    sea=None
    if site.key=="xiangan":
        from road_channels import vertical
        sea=vertical(site,nodes,cross_section,live,lift,depth_gain)
    lift = lift[edges]
    depth_gain = depth_gain[edges]
    visible = np.isfinite(dist[edges]).all(axis=1)
    free = visible & central & (cross_section[:, 0] > site.opening[0]) & (cross_section[:, 0] < site.opening[1])
    if sea is not None:free|=visible&sea
    if site.key=="haicang":
        # Leave the support volumes of both measured anchor blocks clear.
        reserve = np.abs(np.abs(cross_section[:, 0])-569.)<34.
        free |= reserve & visible & central
    changed = (np.max(lift, axis=1) > 1.e-6) | free
    result = {}
    start = 0
    for key, indices, row in pieces:
        section = slice(start, start+len(indices))
        mask = changed[section]
        if mask.any():
            result[key] = (indices[mask], lift[section][mask], depth_gain[section][mask], free[section][mask])
        start += len(row)
    new_y = midpoint[:, :, 1]+lift
    gradient = np.abs(np.diff(new_y, axis=1)).ravel()/np.maximum(.05, length)
    info = {
        "key": site.key, "sources": len(starts), "connected": int(visible.sum()),
        "changed": int(changed.sum()), "clear": int(free.sum()),
        "slopes": [round(v, 5) for v in slopes],
        "crest_m": top, "old_m": np.round(np.quantile(cross_section[seed, 1],[0.,.5,1.]),2).tolist(),
        "bank_grade": np.round(np.quantile(gradient[changed], [.5,.97,1.]),4).tolist(),
    }
    return result, info


def patch_roads(path, old, new, *, lanes=None, openings=None):
    """Replace exact bridge quads and keep UVs, material tags and indices.

    A footpath, its railing and the underside of the opposite carriageway
    can all occupy the same pixel. Match all four SP01 corners to the WL01
    pavement and soffit, then follow the web faces within this page. Never
    infer the parent bridge from a single close vertex on another span.
    """
    def key(points):
        points=np.ascontiguousarray(points,dtype="<f4")
        size=int(np.prod(points.shape[1:]))*4
        return points.reshape(len(points),-1).view(f"V{size}").ravel()

    def matcher(reference):
        labels=key(reference)
        order=np.argsort(labels,kind="stable")
        indexed=labels[order]
        def match(ids,sample):
            if not len(ids):return ids,ids
            labels=key(sample)
            at=np.minimum(np.searchsorted(indexed,labels),len(order)-1)
            ok=indexed[at]==labels
            return ids[ok],order[at[ok]]
        return match

    # SurfaceTool stores A-left, A-right, B-right, B-left on each face.
    def quad(points,start):
        return points[:,:,start:start+2].reshape(-1,4,3)[:,[0,1,3,2]]
    top=matcher(quad(old,0))
    bottom=matcher(quad(old,2))
    next_top=quad(new,0)
    next_bottom=quad(new,2)
    walls=[matcher(old[:,:,i]) for i in (2,3)]
    delta=new-old
    if lanes is not None and not 1<=lanes<=15:
        raise ValueError("Lane count outside the road shader encoding")
    low=old[:,:,:2,::2].min(axis=(0,1,2))-1.
    high=old[:,:,:2,::2].max(axis=(0,1,2))+1.
    count=0
    area=0
    surfaces=0
    result=bytearray()
    with street_pages.open_pages(path) as file:
        header=file.read(8)
        tag,pages=struct.unpack("<4sI",header)
        if tag!=b"WL01":raise ValueError(path)
        result.extend(header)
        for _ in range(pages):
            entry=file.read(24)
            x,z,nv,ni,size,packed=struct.unpack("<iiIIII",entry)
            data=file.read(packed)
            origin=2000.*np.array([x,z])
            if ((origin>high+80.)|(origin+2000.<low-80.)).any():
                result.extend(entry)
                result.extend(data)
                continue
            buf=bytearray(zlib.decompress(data))
            if len(buf)!=size or nv*40+ni*4!=size or nv%4:
                raise ValueError(f"Unexpected road layout, {path}")
            v=np.frombuffer(buf,"<f4",nv*3).reshape(-1,4,3)
            style=np.frombuffer(buf,"<f4",nv*2,nv*32).reshape(-1,4,2)[:,0,0]
            soffits=np.flatnonzero(style==-1.)
            a1,b1=bottom(soffits,v[soffits])
            if not len(a1):
                result.extend(entry)
                result.extend(data)
                continue
            deck=np.flatnonzero(style>0.)
            a0,b0=top(deck,v[deck])
            if len(a0)!=len(a1) or not np.array_equal(np.sort(b0),np.sort(b1)):
                raise ValueError(f"Pavement and soffit mismatch {path.name} {x} {z}")
            if lanes is not None:
                # A paired carriageway can be widened without stretching
                # the markings. Keep distances in real metres on each edge.
                uv=np.frombuffer(buf,"<f4",nv*2,nv*24).reshape(-1,4,2)
                codes=np.frombuffer(buf,"<f4",nv*2,nv*32).reshape(-1,4,2)
                flags=np.floor(codes[a0,0,0]/64.).astype(np.int32)
                flags=(flags&~60)|(lanes*4)
                widths=np.linalg.norm(new[:, :, 1, ::2]-new[:, :, 0, ::2],axis=2)
                width=widths[b0][:,[0,0,1,1]]
                codes[a0,:,0]=64.*flags[:,None]+width
                uv[a0,:,0]=width*[-.5,.5,.5,-.5]
                uv[a1,:,0]=widths[b1][:,[0,0,1,1]]*[0.,1.,1.,0.]
            v[a0]=next_top[b0]
            v[a1]=next_bottom[b1]
            count+=len(a0)
            area+=len(a1)
            # On each side, road_batch puts open webs before the webs
            # with a kerb. Only the latter have a cap and an inner face.
            webs=np.flatnonzero(style==-2.).reshape(2,-1)
            caps=np.flatnonzero(style==-3.).reshape(2,-1)
            inner=np.flatnonzero(style==-4.).reshape(2,-1)
            if caps.shape!=inner.shape or webs.shape[1]!=len(soffits):
                raise ValueError("Invalid guard rail sequence")
            for side in (0,1):
                ids=webs[side]
                pos,source=walls[side](np.arange(len(ids)),v[ids][:,[0,3]])
                at=ids[pos]
                v[at,0]=new[source,0,side+2]
                v[at,3]=new[source,1,side+2]
                t0=v[at,1,1]-old[source,0,side,1]
                t1=v[at,2,1]-old[source,1,side,1]
                v[at,1]+=delta[source,0,side]
                v[at,2]+=delta[source,1,side]
                surfaces+=len(at)
                first=len(ids)-caps.shape[1]
                guard=pos>=first
                for series in (caps[side],inner[side]):
                    face=series[pos[guard]-first]
                    v[face]+=delta[source[guard],:,side][:,[0,0,1,1]]
                if openings is not None:
                    ids=guard&openings[source]
                    if not np.any(ids):continue
                    # A merging slip road cannot meet a solid railing.
                    # Keep face/record indices stable for future overlays.
                    gap=pos[ids]-first
                    v[at[ids],1,1]-=t0[ids]
                    v[at[ids],2,1]-=t1[ids]
                    for series in (caps[side],inner[side]):
                        faces=series[gap]
                        v[faces]=v[faces,0:1,:]
            data=zlib.compress(buf,5)
            result.extend(struct.pack("<iiIIII",x,z,nv,ni,size,len(data)))
            result.extend(data)
        if file.read(1):raise ValueError("Trailing bytes in WL01")
    if count!=len(old) or area!=len(old) or surfaces!=2*len(old):
        raise ValueError(f"Missing bridge faces at {path.name}: {count}/{area}/{surfaces} expected {len(old)}")
    street_pages.save(path,bytes(result))


def patch_supports(city, key, old, new, free, rail):
    """Align support seats with the solved soffit and clear the main span."""
    path = city/(key+".blocks")
    order = city/(key+".cells")
    rows = np.fromfile(path, dtype="<f4", offset=40).reshape(-1, 10)
    header = path.read_bytes()[:40]
    q = old[:, :, :2].mean(axis=(1,2))
    candidate = np.flatnonzero((rows[:, 7] == 5.) & (rows[:, 9] >= 2.))
    graph = cKDTree(q[:, ::2])
    distance, index = graph.query(rows[candidate, :2], distance_upper_bound=.019)
    mask = np.isfinite(distance)
    use, idx = candidate[mask], index[mask]
    deck = np.isclose(rows[use,8], .29, atol=.001)
    pier = np.isclose(rows[use,8], .57, atol=.001)
    cap = np.isclose(rows[use,8], .63, atol=.001)
    if not (pier | cap | deck).all():
        raise ValueError("Unrecognized support part")
    if int(deck.sum()) != len(old):
        raise ValueError(f"Unexpected deck records in {key}: {int(deck.sum())}/{len(old)}")
    top = new[:, :, :2, 1].mean(axis=(1,2))
    bottom = new[:, :, 2:4, 1].mean(axis=(1,2))
    rows[use[deck],2] = bottom[idx[deck]]
    rows[use[deck],4] = top[idx[deck]]-bottom[idx[deck]]
    # Long piers meet the top of the bridge seat. Existing footings stay
    # registered to the terrain. The centre of the navigation span has
    # only the real tower foundations defined in bridge-markers.json.
    rows[use[pier],4] = bottom[idx[pier]]-rows[use[pier],2]
    rows[use[cap],2] = bottom[idx[cap]]-rows[use[cap],4]
    remove = np.zeros(len(rows), dtype=bool)
    remove[use[(pier | cap) & free[idx]]] = True
    if int(remove.sum()) % 2:
        raise ValueError("Half a support would remain")
    remaining = np.r_[0,np.cumsum(~remove)]
    data = rows[~remove]
    cell_bytes = order.read_bytes()
    mark, stride, n = struct.unpack_from("<4sII", cell_bytes)
    if mark!=b"CX01" or n*28+12!=len(cell_bytes):
        raise ValueError(order)
    cells = []
    for i in range(n):
        x,z,kind,first,count,ceiling,radius = struct.unpack_from("<iiiIIff",cell_bytes,12+28*i)
        begin,end = remaining[first],remaining[first+count]
        if begin==end:
            continue
        block = data[begin:end]
        ceiling = float(np.max(block[:,2]+block[:,4])+2.45)
        radius = float(.5*np.max(np.hypot(block[:,3],block[:,5])))
        cells.append(struct.pack("<iiiIIff",x,z,kind,begin,end-begin,ceiling,radius))
    order.write_bytes(struct.pack("<4sII",mark,stride,len(cells))+b"".join(cells))
    if key in rail:
        entry = rail[key]
        if len(rows) != entry["count"]:
            raise ValueError("Stale clearance table")
        for j in entry["skip"]:
            if remove[j] or rows[j,9]!=1.:
                raise ValueError("Support is not infill")
        entry["skip"] = [int(remaining[j]) for j in entry["skip"]]
        for item in entry.get("covers",[]):
            if remove[item[0]]:
                raise ValueError("Roof affected by pier adjustment")
            item[0] = int(remaining[item[0]])
        entry["count"] = len(data)
    path.write_bytes(header[:4]+struct.pack("<I",len(data))+header[8:]+data.tobytes())
    return int(remove.sum())//2


def rebuild_far(city, old_rows, new_rows, *, lateral=False):
    # Each BR01 page is already sorted by the unchanged map coordinates.
    # Updating Y in place preserves ordering, directory and recipient IDs.
    path = city/"bridges.batches"
    source = bytearray(path.read_bytes())
    reference = np.vstack(old_rows).reshape(-1, 3)
    target = np.vstack(new_rows).reshape(-1, 3)
    tree = cKDTree(reference)
    tag, count = struct.unpack_from("<4sI",source)
    if tag != b"BR01":
        raise ValueError(path)
    lower = reference[:,::2].min(axis=0)
    upper = reference[:,::2].max(axis=0)
    adjusted = 0
    pos = 8
    for _ in range(count):
        x,z,n = struct.unpack_from("<iiI",source,pos)
        pos += 12
        corner = np.array([x,z])*12000.
        if np.all((corner <= upper+120.) & (corner+12000. >= lower-120.)):
            v = np.frombuffer(source, "<f4", n*12, pos).reshape(-1,3)
            distance, index = tree.query(v, distance_upper_bound=.019)
            use = np.isfinite(distance)
            adjusted += int(use.sum())
            if lateral:v[use]=target[index[use]]
            else:v[use,1]=target[index[use],1]
        pos += n*48
    if pos != len(source) or adjusted < len(reference):
        raise ValueError(f"Missing regional deck corners {adjusted}/{len(reference)}")
    path.write_bytes(source)


def far_points(points, meta):
    corners = points[:, :, :2].reshape(-1, 3).astype(np.float64)
    lat,lon = meta["origin"]
    sx,sz = meta["scale"]
    corners[:,0] = ((lon-119.31)+corners[:,0]/sx)*100069.349705
    corners[:,2] = ((26.057-lat)+corners[:,2]/sz)*110788.866478
    return corners.astype("<f4")



def fix_footings(city, dest, registry, updated):
    """Extend an unsupported road pier to the installed heightfield.

    The shore changed after the first road bake. The original support
    top is paired with its bearing; never move that end or change the
    block order. A 1 m seat follows the original foundation convention.
    """
    from civic_geometry import tile
    report={"inspected":0,"districts":{},"largest_gap_m":0.,"max_top_change_m":0.}
    ordered=sorted(registry,key=lambda record:(math.floor(record["lon"]),math.floor(record["lat"])))
    for district in ordered:
        key=district["key"]
        target=dest/(key+".blocks")
        src=target if key in updated else city/(key+".blocks")
        with src.open("rb") as f:
            header=f.read(40)
            tag,n,lon,lat,sx,sz=struct.unpack("<4sI4d",header)
            rows=np.fromfile(f,"<f4").reshape(-1,10)
        if tag!=b"BL01" or n!=len(rows) or district["boxes"]!=n:
            raise ValueError(f"Stale building table in {key}")
        shafts=np.flatnonzero((rows[:,7]==5.)&(rows[:,9]==3.)&np.isclose(rows[:,8],.57,atol=.0001))
        report["inspected"]+=len(shafts)
        if not len(shafts):continue
        x=lon+rows[shafts,0].astype(float)/sx
        y=lat-rows[shafts,1].astype(float)/sz
        address=np.floor(x).astype(int)*100+np.floor(y).astype(int)
        ground=np.zeros(len(shafts))
        for region in np.unique(address):
            col,row=divmod(int(region),100)
            dem=tile(row,col)
            use=address==region
            u=(x[use]-col)*(len(dem)-1)
            v=(y[use]-row)*(len(dem)-1)
            a,b=u.astype(int),v.astype(int)
            u-=a
            v-=b
            low=dem[b,a]*(1.-u)+dem[b,a+1]*u
            high=dem[b+1,a]*(1.-u)+dem[b+1,a+1]*u
            ground[use]=np.maximum(0.,low*(1.-v)+high*v)
        gap=rows[shafts,2]-ground
        use=gap>.001
        ids=shafts[use]
        if not len(ids):continue
        top=rows[ids,2].astype(float)+rows[ids,4].astype(float)
        rows[ids,2]=ground[use]-1.
        rows[ids,4]=top-rows[ids,2]
        error=np.abs(rows[ids,2].astype(float)+rows[ids,4].astype(float)-top)
        if error.max()>.001 or (rows[ids,4]<=0).any():
            raise ValueError(f"Pier above its bearing in {key}")
        report["districts"][key]=len(ids)
        report["largest_gap_m"]=max(report["largest_gap_m"],float(gap.max()))
        report["max_top_change_m"]=max(report["max_top_change_m"],float(error.max()))
        # CX01 contains horizontal extents and the highest point. Neither
        # changes when extending just the foot of an existing upright.
        target.write_bytes(header+rows.tobytes())
    report["fixed"]=sum(report["districts"].values())
    return report

def intervals(ids):
    if not len(ids):return []
    groups=np.split(ids,np.flatnonzero(np.diff(ids)!=1)+1)
    return [[int(g[0]),int(len(g))] for g in groups]


def contact_windows(city,dest,changed):
    """Encode contiguous changed SP01 and RR02 ranges for the runtime audit."""
    roads={}
    for key in changed:
        before=spans(city/(key+".spans"))
        after=spans(dest/(key+".spans"))
        ids=np.flatnonzero((before!=after).any(axis=1))
        roads[key]=intervals(ids)
    rails={}
    with shards.stream(city,"railways.rls") as a,shards.stream(dest,"railways.rls") as b:
        header=a.read(8)
        if b.read(8)!=header:raise ValueError("Changed railway directory")
        mark,n=struct.unpack("<4sI",header)
        for slot in range(n):
            tile=a.read(16)
            x,z,flags,count=struct.unpack("<iiII",tile)
            if b.read(16)!=tile:raise ValueError("Reordered railway pages")
            left=a.read(count*64)
            right=b.read(count*64)
            if flags&7!=1:continue
            different=np.frombuffer(left,"V64")!=np.frombuffer(right,"V64")
            if different.any():rails[str(slot)]=intervals(np.flatnonzero(different))
    return {"roads":roads,"rails":rails}



def shared_channels(changes):
    """Crossings that follow each other on one road use one approach.

    Per station, the higher of their grade-limited road profiles supplies
    the deck. Applying displacements incrementally would double a rise
    and could leave a step where two independently fitted ramps meet.
    """
    all_ids,lift,depth,clear=[np.concatenate(q) for q in zip(*changes)]
    ids,slot=np.unique(all_ids,return_inverse=True)
    slot=slot.ravel()
    top=np.zeros((len(ids),2))
    more=np.zeros_like(top)
    opening=np.zeros(len(ids),bool)
    np.maximum.at(top,slot,lift)
    np.maximum.at(more,slot,depth)
    np.logical_or.at(opening,slot,clear)
    return ids,top,more,opening


def rebuild(city: Path, dest: Path, sites=None, report_only=False):
    from map_edges import owned
    if sites is None:
        sites=[site for site in SITES if owned(site.lon,site.lat)]
    # Operate on a separate staged directory. The original is the reference
    # for checking precise corner equality across every representation.
    if city.resolve()==dest.resolve():
        raise ValueError("Use a separate output directory")
    if (city/"bridge-profiles.json").exists():
        raise ValueError("Start with the unmodified transport bake, before fitting bridge levels")
    from road_pairs import PAIR_AXES, paired_network, rail_alignment
    doubled=any(owned(lon,lat) for _,lat,lon,*_ in PAIR_AXES)
    adjustments = defaultdict(list)
    cases = []
    observations={}
    paired_channels=defaultdict(list)
    for site in sites:
        changes, summary = fit(city, site)
        observations[site.key]={key:indices[0] for key,indices in changes.items()}
        for key, patch in changes.items():
            if site.key in ("xiangan","xiangan_west","xiangan_east") or road_delta.shares(site.key):
                paired_channels[key].append(patch)
            else:adjustments[key].append(patch)
        print(json.dumps(summary, ensure_ascii=False),flush=True)
        cases.append(summary)
    for key,stations in paired_channels.items():
        adjustments[key].append(shared_channels(stations))
    if report_only:
        return
    dest.mkdir(exist_ok=True, parents=True)
    if doubled:
        rail_report=rail_alignment(city,dest/"railways.rls",Crossing,_network)
    else:
        rail_report=[]
        (dest/"railways.rls").write_bytes(shards.read(city,"railways.rls"))
    pairs=[]
    for changes,summary in paired_network(city,Crossing,nearby,_network,dest) if doubled else ():
        print(json.dumps(summary,ensure_ascii=False),flush=True)
        if summary["short"]:
            raise ValueError("Double deck clearance is not feasible on a branch")
        pairs.append(summary)
        for key,change in changes.items():
            adjustments[key].append(change)
    if any(max(row["slopes"]) > .115 for row in cases):
        raise ValueError("Approach would be too steep, review fitted datum")
    registry = json_at(city/"districts.json")
    from road_rivers import fit_rivers
    import road_approach
    from road_county import CROSSINGS
    approach,ends,section=road_approach.fit(city,Crossing,nearby) if owned(CROSSINGS[0][3],CROSSINGS[0][2]) else (None,{},None)
    basins,rivers=fit_rivers(city,registry,adjustments,spans,_network,intervals,ends)
    for name,patch in ends.items():adjustments[name].append(patch)
    print(json.dumps({k:v for k,v in rivers.items() if k not in ("districts","routes")}),flush=True)
    for key,change in basins.items():adjustments[key].append(change)
    by_name = {record["key"]:record for record in registry}
    transport = json_at(city/"transport.json")
    clearance = json_at(city/"rail-clearance.json")
    dest.mkdir(exist_ok=True, parents=True)
    replaced = []
    old_rows, new_rows = [], []
    removed = 0
    for key in sorted(adjustments):
        for suffix in (".spans",".cells",".blocks",".json",".roads"):
            shutil.copyfile(city/(key+suffix),dest/(key+suffix))
        index, rise, more, free = [np.concatenate(column) for column in zip(*adjustments[key])]
        if len(np.unique(index)) != len(index):
            raise ValueError(f"A span would be adjusted twice in {key}")
        rows = spans(city/(key+".spans"))
        old = rows[index,:24].reshape(-1,2,4,3).copy()
        new = old.copy()
        new[:, :, :, 1] += rise[:, :, None]
        new[:, :, 2:, 1] -= more[:, :, None]
        rows[index, :24] = new.reshape(-1,24)
        (dest/(key+".spans")).write_bytes(struct.pack("<4sI",b"SP01",len(rows))+rows.tobytes())
        patch_roads(dest/(key+".roads"), old, new)
        piers = patch_supports(dest,key,old,new,free,clearance)
        metadata = json_at(city/(key+".json"))
        if key in ends:
            road_approach.tie_in(dest/(key+".roads"),metadata,approach,section["peak_m"])
        metadata["stats"]["piers"] -= piers
        metadata["stats"]["piers_omitted"] += piers
        dump(dest/(key+".json"),metadata)
        old_rows.append(far_points(old,metadata))
        new_rows.append(far_points(new,metadata))
        by_name[key]["boxes"] -= 2*piers
        removed += piers
        replaced.append(key)
    # A channel can share one or both approach ramps. Measure the
    # grade of the finished junction, after merging its constraints.
    for summary in cases:
        chosen=observations[summary["key"]]
        sets=[spans(dest/(key+".spans"))[ids,:24] for key,ids in chosen.items()]
        if not sets:continue
        points=np.vstack(sets).reshape(-1,2,4,3)[:,:,:2].mean(axis=2,dtype=float)
        delta=points[:,1]-points[:,0]
        grade=np.abs(delta[:,1])/np.maximum(.05,np.linalg.norm(delta[:,::2],axis=1))
        summary["bank_grade"]=np.round(np.quantile(grade,[.5,.97,1.]),4).tolist()
    transport["piers"] -= removed
    transport["piers_omitted"] += removed
    (dest/"bridges.batches").write_bytes(shards.read(city,"bridges.batches"))
    rebuild_far(dest, old_rows, new_rows)
    dump(dest/"rail-clearance.json",clearance,indent=None)
    dump(dest/"transport.json",transport)
    dump(dest/"districts.json",registry,indent=1)
    foundations=fix_footings(city,dest,registry,set(replaced))
    windows=contact_windows(city,dest,replaced)
    dump(dest/"bridge-profiles.json",{"format":1,"districts":replaced,
        "removed_supports":removed,"cases":cases,"paired":pairs,"rail":rail_report,
        "footings":foundations,"rivers":rivers,"underpass":section,"contact_checks":windows})


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--city",type=Path,default=CITY)
    parser.add_argument("--output",type=Path,required=True)
    parser.add_argument("--report",action="store_true")
    args=parser.parse_args()
    rebuild(args.city,args.output,report_only=args.report)
