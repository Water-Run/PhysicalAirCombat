# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare baked external stores with airframe meshes and sampled gear travel.

Run native/tests/carried_stores.gd -- --gear-motion first. The files are
synthetic local fixtures. An edge test is a screening measure, not proof
of clearance for every enclosed solid or every deformed shader vertex.
"""
from functools import cached_property, lru_cache
import argparse
import json
from pathlib import Path
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh

BAKE=Path(__file__).resolve().parents[1]/"local/bake"
MODELS=("F-15C","MiG-29A","F-20","F-5A","J-7G","J-12","J-10A","J-8I","F-CK-1A","Mirage-2000-5","Su-15TM")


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
    for code in [*range(2,32),35]:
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


def inspect(name):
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
    for slot,code in header["stores"].items():
        hook=hooks[slot]
        assert hook["part"]==24+int(slot),(name,slot,hook["part"])
        item=payload(code)
        seat=np.asarray(hook["absolute"]).reshape(4,3)
        lines=item.lines@seat[:3]+seat[3]
        hits=fixed.crossings(lines)
        if hits:errors.append((slot,code,"skin",hits))
        for other,value in header["stores"].items():
            if int(other)<=int(slot):continue
            peer=np.asarray(hooks[other]["absolute"]).reshape(4,3)
            hits=payload(value).crossings((lines-peer[3])@np.linalg.inv(peer[:3]))
            if hits:errors.append((slot,code,"other",other,value,hits))
        carrier=np.asarray([r["carriers"][slot] for r in rows]).reshape(-1,4,3)
        inv=np.linalg.inv(carrier[:,:3])
        for i,node,pts,faces,_ in geometry:
            if node["part"] not in (13,14,15):continue
            shown=[j for j,r in enumerate(rows) if str(i) in r["gear"]]
            if not shown:continue
            poses=np.asarray([rows[j]["gear"][str(i)] for j in shown]).reshape(-1,4,3)
            poses[:,3]-=carrier[shown,3]
            count,worst=overlaps(pts,faces,poses@inv[shown],item)
            if count:errors.append((slot,code,"gear",i,count,"tick",rows[shown[worst]]["tick"]))
    print(name,len(rows),"poses",len(header["stores"]),"payloads","intersections",errors,flush=True)
    return len(errors)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("models",nargs="*",default=MODELS)
    args=cli.parse_args()
    check_faces()
    check_skin_sampling()
    raise SystemExit(int(bool(sum(inspect(model) for model in args.models))))
