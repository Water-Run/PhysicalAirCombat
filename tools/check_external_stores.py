# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare baked external stores with airframe meshes and sampled gear travel.

Run native/tests/carried_stores.gd -- --gear-motion first. The files are
synthetic local fixtures. An edge test is a screening measure, not proof
of clearance for every enclosed solid or every deformed shader vertex.
"""
from functools import cached_property, lru_cache
from itertools import combinations
import argparse
import json
from pathlib import Path
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh

BAKE=Path(__file__).resolve().parents[1]/"local/bake"
MODELS=("F-15C","MiG-29A","F-20","F-5A","F-5E","J-7G","J-12","J-10A","J-8I","F-CK-1A","Mirage-2000-5","Su-15TM","Lightning-F6")


def meshes(name):
    nodes=json.loads((BAKE/(name+".json")).read_text("utf8"))["nodes"]
    buf=(BAKE/(name+".bin")).read_bytes()
    for i,node in enumerate(nodes):
        if "mesh" not in node:continue
        vo,nv,io,ni=node["mesh"]
        points=np.frombuffer(buf,"<f4",nv*11,vo).reshape(nv,11)[:,:3]
        faces=np.frombuffer(buf,"<u4",ni,io).reshape(-1,3)
        matrix=np.asarray(node["absolute"]).reshape(4,3)
        yield i,node,points,faces,matrix


def combine(groups):
    xyz=[]
    indices=[]
    start=0
    for pts,tri,mat in groups:
        xyz.append(pts@mat[:3]+mat[3])
        indices.append(tri+start)
        start+=len(pts)
    return np.ascontiguousarray(np.concatenate(xyz),np.float32),np.ascontiguousarray(np.concatenate(indices),np.int32)


def edges(pts,faces):
    pairs=np.concatenate([faces[:,[a,b]] for a,b in [(0,1),(1,2),(2,0)]])
    lines=pts[np.unique(np.sort(pairs,axis=1),axis=0)]
    return lines[np.linalg.norm(lines[:,1]-lines[:,0],axis=1)>.002]


class Surface:
    def __init__(self,geometry):
        pts,faces=geometry
        self.scene=EmbreeScene()
        self.mesh=TriangleMesh(self.scene,pts,faces)
        self.low=pts.min(axis=0)
        self.high=pts.max(axis=0)
        self.pts=pts
        self.faces=faces

    @cached_property
    def lines(self):
        return edges(self.pts,self.faces)

    def crossings(self,lines):
        origin=np.ascontiguousarray(lines[:,0],np.float32)
        delta=np.ascontiguousarray(lines[:,1]-lines[:,0],np.float32)
        span=np.linalg.norm(delta,axis=1)
        dist=self.scene.run(origin,delta/span[:,None],query="DISTANCE")
        return int(np.count_nonzero((dist>.0005)&(dist<span-.0005)))


@lru_cache(None)
def payload(code):
    return Surface(combine((p,f,m) for _,_,p,f,m in meshes("store-"+str(code))))


def check_skin_sampling():
    """Fasteners must not bury the ambient probes on either side of a seam."""
    from skin import gather, visibility
    tanks = json.loads((BAKE.parents[1]/"data/external-stores.json").read_text("utf8"))["tanks"]
    for tank in tanks:
        name = "store-" + str(tank["id"])
        doc = json.loads((BAKE/(name+".json")).read_text("utf8"))
        groups, points, normals, indices = gather(doc, (BAKE/(name+".bin")).read_bytes())
        skin = max((g for g in groups if doc["materials"][g[0]["mat"]].get("map")), key=lambda g: len(g[1]))
        _, vertices, _, offset = skin
        ao = visibility(points, normals, indices, 32, False)[offset:offset+len(vertices)]
        # Lower skin, away from shackle tabs, filler, plug and any tail ribs.
        # A sampling point inside a solid head once turned an entire strip
        # black. Check both sides of the joint with ordinary export settings.
        for station in (.285, .419, .598, .701):
            z = tank["length"]*(station-.5)
            band = (np.abs(vertices[:, 2]-z) < .008) & (vertices[:, 1] < -.02)
            if band.sum() < 32 or np.min(ao[band]) < .78:
                raise ValueError(f"{name} dark shell or sparse seam at {station}")


def check_faces():
    # A longitudinal pair of thin decorative bands once contributed
    # opposite, coincident cap triangles through the entire article.
    if __package__:from .store_geometry import stores
    else:from store_geometry import stores
    for code in stores():
        points,faces=combine((p,f,m) for _,_,p,f,m in meshes("store-"+str(code)))
        assert np.isfinite(points).all(),code
        _,indices=np.unique(np.rint(points*1.e6).astype(np.int64),axis=0,return_inverse=True)
        triangles=np.sort(indices.ravel()[faces],axis=1)
        valid=triangles[(triangles[:,0]!=triangles[:,1])&(triangles[:,1]!=triangles[:,2])]
        count=len(valid)-len(np.unique(valid,axis=0))
        if count:raise ValueError(f"store-{code} has {count} coincident triangles")


def overlaps(pts,faces,matrix,store):
    # Transform the local bounding box before testing its mesh edges.
    lo,hi=pts.min(axis=0),pts.max(axis=0)
    center=(lo+hi)*.5@matrix[:,:3]+matrix[:,3]
    size=(hi-lo)*.5@np.abs(matrix[:,:3])
    possible=np.flatnonzero(np.all((center+size>=store.low)&(center-size<=store.high),axis=1))
    if not len(possible):return 0,-1
    lines=edges(pts,faces)
    if not len(lines):return 0,-1
    _,unique=np.unique(matrix[possible].round(6),axis=0,return_index=True)
    most,worst=0,-1
    for index in possible[unique]:
        pose=matrix[index]
        hits=store.crossings(lines@pose[:3]+pose[3])
        if hits>most:most,worst=hits,index
    return most,worst


def check_sliders(rows,nodes,geometry,fixed):
    """Screen the revised gear doors against wheels, fixed skin and each other."""
    errors=[]
    sliders={i for i,n in enumerate(nodes) if n["name"]=="sliding door"}
    for panel in sorted(sliders):
        section=[(i,p,t) for i,n,p,t,_ in geometry if n["parent"]==panel]
        assert section,"empty sliding bay"
        door=Surface(combine((p,t,np.vstack((np.eye(3),np.zeros(3)))) for _,p,t in section))
        poses=np.asarray([row["gear"][str(section[0][0])] for row in rows]).reshape(-1,4,3)
        inv=np.linalg.inv(poses[:,:3])
        count,when=overlaps(door.pts,door.faces,poses,fixed)
        if count:errors.append((panel,"door/skin",count,rows[when]["tick"]))
        for i,node,pts,faces,local in geometry:
            if node["parent"]==panel:continue
            if node["part"]==nodes[panel]["part"]:
                visible=[j for j,r in enumerate(rows) if str(i) in r["gear"]]
                if not visible:continue
                matrix=np.asarray([rows[j]["gear"][str(i)] for j in visible]).reshape(-1,4,3)
            elif node["part"]>=24 and nodes[node["parent"]]["name"]=="tank adapter":
                visible=np.arange(len(rows))
                matrix=np.broadcast_to(local,(len(rows),4,3)).copy()
            else:continue
            matrix[:,3]-=poses[visible,3]
            count,when=overlaps(pts,faces,matrix@inv[visible],door)
            if count:errors.append((panel,"door/member",i,count,rows[visible[when]]["tick"]))
    return errors


def port_visibility(name,layout,nodes,geometry,fixed):
    """Area visible from the exposed side, on the baked triangles.
    Ignore the black cap inside the bore: it is meant to be recessed.
    """
    guards={i for i,n in enumerate(nodes) if n["name"]=="cannon fairing"}
    if layout["fairing"] not in ("shoulder","louvres","ventral"):return None
    z0=layout["center"][2]+layout["run"]*.14
    sign=-1. if layout["fairing"]=="ventral" else 1.
    exposed=total=0.
    for _,node,points,faces,pose in geometry:
        if node["parent"] not in guards:continue
        # The static batch bakes its finish into linear RGB. Treat only
        # the dark pocket floor as the mask, never its metal shoulders.
        offset,n,_,_=node["mesh"]
        with (BAKE/(name+".bin")).open("rb") as stream:
            stream.seek(offset)
            rgb=np.fromfile(stream,"<f4",count=n*11).reshape(n,11)[:,8:11]
        dark=rgb.max(axis=1)<.006
        mask=faces[dark[faces].all(axis=1)]
        if not len(mask):continue
        p=points[mask]@pose[:3]+pose[3]
        p=p[p[:,:,2].min(axis=1)>z0]
        if not len(p):continue
        area=.5*np.abs(np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0])[:,1])
        # Three interior quadrature points per triangle, avoiding seams.
        probes=(.5*p+.5*p.mean(axis=1,keepdims=True)).reshape(-1,3)
        direction=np.zeros(probes.shape,dtype=np.float32)
        direction[:,1]=-sign
        origin=np.ascontiguousarray(probes-direction*2.,np.float32)
        d=fixed.scene.run(origin,direction,query="DISTANCE").reshape(-1,3)
        exposed+=np.dot(area,(np.abs(d-2.)<.00005).mean(axis=1))
        total+=area.sum()
    return total,exposed


def check_ports(name, header, rows, nodes, geometry, fixed, members):
    """Trace from the flight origins into the baked lips and past the gear."""
    source=Path(__file__).resolve().parents[1]/"data/gun-ports.json"
    layout=json.loads(source.read_text("utf8")).get(name)
    if not layout:return []
    if not header.get("guns"):
        raise ValueError(f"{name}: resample gear motion with the installed muzzle catalogue")
    groups={i for i,n in enumerate(nodes) if n["name"]=="cannon fairing"}
    new=layout["fairing"]!="existing"
    if new:
        assert len(groups)==len(header["guns"]),(name,"visible gun group count")
        casing=Surface(combine((p,f,m) for _,n,p,f,m in geometry if n["parent"] in groups))
    angles=np.arange(12)*np.pi/6.
    z=np.zeros_like(angles)
    disc=np.vstack((np.zeros(3),np.column_stack((np.cos(angles),np.sin(angles),z))))
    inward=np.tile([0.,0.,1.],(len(disc),1)).astype(np.float32)
    errors=[]
    relief=port_visibility(name,layout,nodes,geometry,fixed)
    if relief:
        total,exposed=relief
        coverage=exposed/total if total>0. else 0.
        print(name,"recess projected exposure",f"{coverage:.3%}",flush=True)
        if coverage<.99:errors.append((name,"occluded fairing recess",coverage))
    lips=[]
    for g in header["guns"]:
        if new and not all(nodes[i]["part"]==g["support"] for i in groups):
            errors.append((name,"wrong muzzle carrier"))
        spacing=np.asarray(g["halfSpacing"])
        radius=.0005*layout["bore"]
        for direction in ([-1,1] if np.any(spacing) else [0]):
            lip=np.asarray(g["muzzle"])+spacing*direction
            lips.append(lip)
            face=np.asarray(lip+disc*radius*.81,np.float32)
            free=fixed.scene.run(face,-inward,query="DISTANCE")
            near=fixed.scene.run(face-.01*inward,inward,query="DISTANCE")-.01
            if np.min(free)<1.+lip[2]-fixed.low[2]:
                errors.append((name,"bore masked forward",lip,float(np.min(free))))
            if np.min(near)<.005 or np.max(near)>.12:
                errors.append((name,"closed or missing throat",lip,float(np.min(near)),float(np.max(near))))
            print(name,"bore",lip.round(4),"recess mm",round(float(np.min(near)*1000),2),
                  round(float(np.max(near)*1000),2),flush=True)
    if not new:return errors
    if len(lips)!=(2 if layout["fairing"] in ("paired","ventral") else 1):
        errors.append((name,"incorrect number of apertures"))
    # Every exposed edge on a moving wheel or door is tested against
    # the fixed fairing. Repeat from the fairing in the moving frame.
    for index,pts,faces,shown,poses in members:
        p0=(pts.max(0)+pts.min(0))*.5
        half=(pts.max(0)-pts.min(0))*.5
        x=p0@poses[:,:3]+poses[:,3]
        e=half@np.abs(poses[:,:3])
        keep=np.flatnonzero(np.all((x+e>=casing.low)&(x-e<=casing.high),axis=1))
        if not len(keep):continue
        pose=poses[keep]
        count,worst=overlaps(pts,faces,pose,casing)
        if count:errors.append((index,"leg/fairing",count,rows[shown[keep[worst]]]["tick"]))
        inverse=np.zeros_like(pose)
        inverse[:,:3]=np.linalg.inv(pose[:,:3])
        inverse[:,3]=-np.einsum("bi,bij->bj",pose[:,3],inverse[:,:3])
        other=Surface((np.ascontiguousarray(pts,np.float32),np.ascontiguousarray(faces,np.int32)))
        count,worst=overlaps(casing.pts,casing.faces,inverse,other)
        if count:errors.append((index,"fairing/leg",count,rows[shown[keep[worst]]]["tick"]))
    return errors


def inspect(name,variants=False):
    with (BAKE/(name+".carriers.jsonl")).open(encoding="utf8") as stream:
        header=json.loads(next(stream))
        rows=[json.loads(line) for line in stream]
    assert header["model"]==name and len(rows)>2
    assert max(min(row["legs"]) for row in rows)>.999
    assert max(rows[-1]["legs"])<.001
    geometry=list(meshes(name))
    doc=json.loads((BAKE/(name+".json")).read_text("utf8"))
    nodes=doc["nodes"]
    fixed=Surface(combine((p,f,m) for _,n,p,f,m in geometry
                          if n["part"]<13 and not n["props"].get("inside_part")))
    hooks={str(int(n["props"]["slot"])):n for n in nodes if n["name"]=="store" and "slot" in n["props"]}
    errors=check_sliders(rows,nodes,geometry,fixed)
    if name=="J-10A":
        from firebird_guard import closed_skin,probes
        for row in (rows[0],rows[-1]):
            report={}
            probes(*closed_skin(doc,row["gear"]),report)
            for tag,check in report.items():
                if check["unexpected"]:errors.append((tag,"closed",row["tick"],check))
    options={slot:[int(value)] for slot,value in header["stores"].items()}
    if variants:
        if "options" not in header:
            raise ValueError(f"{name}: resample the gear motion with the current loadout catalogue")
        for index,values in enumerate(header["options"]):
            offered=[int(value) for value in values if value]
            if offered and str(index) not in options:
                raise ValueError(f"{name}: station {index} not present in motion data")
            if offered:
                if options[str(index)][0] not in offered:
                    raise ValueError(f"{name}: sampled a retired store on station {index}")
                options[str(index)]=offered
    cases=[(slot,code) for slot,values in options.items() for code in values]
    transforms={}
    for slot in options:
        rest=np.asarray(hooks[slot]["absolute"]).reshape(1,4,3)
        motion=np.asarray([r["carriers"][slot] for r in rows]).reshape(-1,4,3)
        poses=np.concatenate((rest,motion))
        transforms[slot]=poses,np.linalg.inv(poses[:,:3])
    # A replacement on each side of the same gap can be wider than either
    # baseline item. Screen the full Cartesian product of *two* stations
    # without treating every loadout as a new motion or clearing a miss.
    pairs=0
    for left,right in combinations(options,2):
        pairs+=len(options[left])*len(options[right])
        for source,target in ((left,right),(right,left)):
            src,_=transforms[source]
            dst,inv=transforms[target]
            relative=src.copy()
            relative[:,3]-=dst[:,3]
            relative=relative@inv
            # Both directions matter for a thin fin crossing a wide face.
            for first in options[source]:
                item=payload(first)
                for second in options[target]:
                    count,worst=overlaps(item.pts,item.faces,relative,payload(second))
                    if count:
                        when="rest" if worst==0 else rows[worst-1]["tick"]
                        errors.append((source,first,"other",target,second,count,"tick",when))
    # Mesh node visibility and poses are independent of the article under
    # test. Build each transform stream once, not once per candidate round.
    members=[]
    for i,node,pts,faces,_ in geometry:
        if node["part"] not in (13,14,15):continue
        shown=np.array([j for j,r in enumerate(rows) if str(i) in r["gear"]],dtype=int)
        if not len(shown):continue
        poses=np.asarray([rows[j]["gear"][str(i)] for j in shown]).reshape(-1,4,3)
        members.append((i,pts,faces,shown,poses))
    errors.extend(check_ports(name,header,rows,nodes,geometry,fixed,members))
    for slot,code in cases:
        hook=hooks[slot]
        assert hook["part"]==24+int(slot),(name,slot,hook["part"])
        item=payload(code)
        seat=np.asarray(hook["absolute"]).reshape(4,3)
        lines=item.lines@seat[:3]+seat[3]
        hits=fixed.crossings(lines)
        if hits:errors.append((slot,code,"skin",hits))
        carrier,inv=transforms[slot]
        carrier=carrier[1:]
        inv=inv[1:]
        for i,pts,faces,shown,poses in members:
            relative=poses.copy()
            relative[:,3]-=carrier[shown,3]
            count,worst=overlaps(pts,faces,relative@inv[shown],item)
            if count:errors.append((slot,code,"gear",i,count,"tick",rows[shown[worst]]["tick"]))
    print(name,len(rows),"poses",len(cases),"station/store pairs",pairs,"simultaneous combinations","intersections",errors,flush=True)
    return len(errors)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--variants",action="store_true",help="check each selectable variant at every occupied station")
    cli.add_argument("models",nargs="*",default=MODELS)
    args=cli.parse_args()
    check_faces()
    check_skin_sampling()
    raise SystemExit(int(bool(sum(inspect(model,args.variants) for model in args.models))))
