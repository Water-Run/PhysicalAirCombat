# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake geometric ambient visibility and mesh LODs for the native renderer.

Input is the offline modeler's local/bake folder. Output is a tightly packed
little-endian staging file for res://bake.gd, never executed by the game.
"""
from pathlib import Path
from time import perf_counter
import argparse
import json
import numpy as np
import meshoptimizer as meshopt
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh

ROOT = Path(__file__).resolve().parents[1]
BAKE = ROOT/"local/bake"


def unit(x):
    return x / np.maximum(np.linalg.norm(x, axis=1, keepdims=True), 1.e-10)


def gather(meta, stream):
    frames = []
    offsets = [0]
    triangles = []
    xyz = []
    normals = []
    for node in meta["nodes"]:
        if "mesh" not in node:
            continue
        vo, nv, io, ni = node["mesh"]
        data = np.frombuffer(stream, '<f4', nv*11, vo).reshape(-1, 11)
        # Keep distinct UV seams, normal discontinuities and paint boundaries.
        compact = np.rint(data*1.e6).astype('<i4').view('V44').ravel()
        _,keep,remap = np.unique(compact, return_index=True, return_inverse=True)
        data = np.ascontiguousarray(data[keep])
        idx = remap[np.frombuffer(stream, '<u4', ni, io)].reshape(-1, 3)
        # Remove collapsed poles of surfaces of revolution.
        valid = (idx[:, 0] != idx[:, 1]) & (idx[:, 1] != idx[:, 2]) & (idx[:, 0] != idx[:, 2])
        idx = idx[valid]
        ids = data[idx,:3]
        good = np.linalg.norm(np.cross(ids[:,1]-ids[:,0], ids[:,2]-ids[:,0]),axis=1)>1.e-12
        idx = idx[good]
        if not len(idx):
            del node["mesh"]
            continue
        mat = meta['materials'][node['mat']]
        m = np.array(node['absolute'], np.float32).reshape(4,3)
        p = data[:,:3] @ m[:3] + m[3]
        n = unit(data[:,3:6] @ np.linalg.inv(m[:3]).T)
        xyz.append(p)
        normals.append(n)
        if not mat['glass'] and mat["label"] not in ("legend","primary","powerplant","alerts"):
            triangles.append(idx+offsets[-1])
        frames.append((node,data,idx,offsets[-1]))
        offsets.append(offsets[-1]+len(data))
    return (frames, np.concatenate(xyz), np.concatenate(normals),
            np.ascontiguousarray(np.concatenate(triangles), dtype=np.int32))


def visibility(pos, normal, indices, rays, pit, chosen=None):
    """Accessibility of every vertex, or only of the chosen ones."""
    if not rays:
        return np.ones(len(pos) if chosen is None else len(chosen),dtype=np.float32)
    scene = EmbreeScene()
    geo = TriangleMesh(scene, np.ascontiguousarray(pos), indices)
    assert geo is not None
    # Small origin bias avoids self-hits. Cockpit fittings are millimetric,
    # while the same bias in the exterior would mainly pick up surface noise.
    epsilon, radius = (.00024,.062) if pit else (.0018,.38)
    if chosen is not None:
        pos, normal = pos[chosen], normal[chosen]
    origin = np.ascontiguousarray(pos+normal*np.float32(epsilon),dtype=np.float32)
    side = np.zeros_like(normal)
    side[:,2]=1
    side[np.abs(normal[:,2])>.91]=[0,1,0]
    tangent = unit(np.cross(side,normal))
    bitangent = np.cross(normal,tangent)
    result = np.zeros(len(origin),dtype=np.float32)
    # Fixed cosine-weighted quadrature keeps adjacent smooth normals coherent,
    # including on mirrored surfaces and exact duplicate vertices.
    for i in range(rays):
        r=((i+.5)/rays)**.5
        theta=(i+.5)*2.399963229728653
        direction=(tangent*np.float32(np.cos(theta)*r) + bitangent*np.float32(np.sin(theta)*r) +
                   normal*np.float32((1-r*r)**.5))
        distance=scene.run(origin,np.ascontiguousarray(direction,dtype=np.float32),query="DISTANCE")
        result += (1-np.minimum(distance/radius,1))**2
    return np.clip(1.-result/rays,.095,1.)


def accessibility(nodes, frames, pos, normal, solid, rays, pit, chosen=None):
    """Shade each part only by what is always there with it.

    A pylon leaves with its store or is never fitted, and the plain and tank
    adapters replace each other, so none of them may darken the bare skin."""
    ids={id(node):i for i,node in enumerate(nodes)}
    kind=np.zeros(len(pos),np.uint8)
    for node,verts,_,start in frames:
        i,names=ids[id(node)],set()
        while i is not None and i>=0:
            names.add(nodes[i]["name"])
            i=nodes[i].get("parent")
        if "station" in names:
            kind[start:start+len(verts)]=2 if "tank adapter" in names else 3 if "dry adapter" in names else 1
    chosen=np.arange(len(pos)) if chosen is None else np.asarray(chosen)
    result=np.ones(len(chosen),np.float32)
    owner=kind[solid[:,0]]
    for wanted,around in (((0,),(0,)),((1,3),(0,1,3)),((2,),(0,1,2))):
        here=np.isin(kind[chosen],wanted)
        if here.any():
            result[here]=visibility(pos,normal,solid[np.isin(owner,around)],rays,pit,chosen[here])
    return result


def uncover(samples, frames, pos, normal, solid):
    """Give skin vertices that lie under a fitting the shade of the open skin
    beside them.

    A strap, probe foot or joint ring can sit right on one vertex of a coarse
    panel. Its own accessibility is nil, and interpolation would carry that dark
    value across the whole triangle. Vertices with no open neighbour in the same
    smooth sheet stay as they are, so bays and gaps keep their shade."""
    scene=EmbreeScene()
    geo=TriangleMesh(scene,np.ascontiguousarray(pos),solid)
    assert geo is not None
    origin=np.ascontiguousarray(pos+normal*np.float32(.0004),dtype=np.float32)
    # Covered means pressed against another surface: straight out and on a
    # wide cone there is something within a few millimetres.
    side=np.zeros_like(normal)
    side[:,2]=1
    side[np.abs(normal[:,2])>.91]=[0,1,0]
    tangent=unit(np.cross(side,normal))
    bitangent=np.cross(normal,tangent)
    blocked=np.zeros(len(pos),np.uint8)
    for k in range(9):
        lean=.7071 if k else 0.
        angle=(k-1)*np.pi/4
        ray=(normal*np.float32((1-lean*lean)**.5)+tangent*np.float32(lean*np.cos(angle))+
             bitangent*np.float32(lean*np.sin(angle)))
        blocked+=scene.run(origin,np.ascontiguousarray(ray,dtype=np.float32),query="DISTANCE")<.03
    covered=blocked>=6
    result=samples.copy()
    changed=0
    for _,verts,idx,start in frames:
        hidden=covered[start:start+len(verts)]
        if not hidden.any() or hidden.all():
            continue
        p,n=pos[start:start+len(verts)],normal[start:start+len(verts)]
        # Paint and texture seams split a vertex. The sheet runs on across them
        # while position and normal agree.
        key=np.column_stack((np.rint(p*2.e4),np.rint(n*12.))).astype(np.int32)
        _,sheet=np.unique(key,axis=0,return_inverse=True)
        sheet=sheet.ravel()
        count=sheet.max()+1
        closed=np.zeros(count,bool)
        closed[sheet[hidden]]=True
        shade=np.zeros(count)
        shade[sheet]=result[start:start+len(verts)]
        place=np.zeros((count,3))
        place[sheet]=p
        pair=np.sort(sheet[np.concatenate((idx[:,[0,1]],idx[:,[1,2]],idx[:,[2,0]]))],axis=1)
        pair=np.unique(pair[pair[:,0]!=pair[:,1]],axis=0)
        near=1./np.maximum(np.linalg.norm(place[pair[:,0]]-place[pair[:,1]],axis=1),1.e-4)
        was=closed.copy()
        for _ in range(12):
            total,weight=np.zeros(count),np.zeros(count)
            for a,b in ((0,1),(1,0)):
                use=closed[pair[:,a]]&~closed[pair[:,b]]
                np.add.at(total,pair[use,a],shade[pair[use,b]]*near[use])
                np.add.at(weight,pair[use,a],near[use])
            ready=weight>0
            if not ready.any():
                break
            shade[ready]=np.maximum(shade[ready],total[ready]/weight[ready])
            closed[ready]=False
        fixed=was&~closed
        changed+=int(fixed.sum())
        pick=fixed[sheet]
        result[start:start+len(verts)][pick]=shade[sheet[pick]]
    return result,changed


def optimize(index, count):
    index = np.ascontiguousarray(index.reshape(-1),dtype=np.uint32)
    out = np.empty_like(index)
    meshopt.optimize_vertex_cache(out, index, vertex_count=count)
    return out


def part_map(frames,pos,engine=None):
    """Orthographic first-hit IDs in the same part space as the solver."""
    faces=[];parts=[]
    for node,verts,idx,start in frames:
        piece=node["part"]
        if engine is None:
            if not 0<=piece<13 or node["props"].get("inside_part"):continue
        elif piece!=engine or not (node["props"].get("inside_part") or node["props"].get("exhaustAssembly")):
            continue
        faces.append(idx+start)
        parts.append(np.full(len(idx),piece+1,np.uint8))
    if not faces:return None
    triangles=np.ascontiguousarray(np.concatenate(faces),dtype=np.int32)
    part=np.concatenate(parts)
    scene=EmbreeScene()
    handle=TriangleMesh(scene,np.ascontiguousarray(pos),triangles)
    assert handle is not None
    surface=pos[triangles]
    normal=unit(np.cross(surface[:,1]-surface[:,0],surface[:,2]-surface[:,0]))
    lo=surface.min(axis=(0,1));hi=surface.max(axis=(0,1))
    scale=(hi[2]-lo[2])/502.
    rows=[]
    for top in ([True,False] if engine is None else [False]):
        axis=0 if top else 1
        h=int(np.ceil((hi[axis]-lo[axis])/scale))+10
        j,i=np.mgrid[:h,:512]
        rays=np.empty((i.size,3),np.float32)
        rays[:,2]=(i.ravel()-255.5)*scale+(hi[2]+lo[2])*.5
        rays[:,axis]=(j.ravel()-(h-1)*.5)*scale*(-1 if not top else 1)+(hi[axis]+lo[axis])*.5
        rays[:,1-axis]=hi[1]+10 if top else lo[0]-10
        dirs=np.zeros_like(rays)
        dirs[:,1-axis]=-1 if top else 1
        hit=scene.run(rays,dirs,query="INTERSECT")
        assert np.all(hit<len(part))
        visible=hit>=0
        data=np.zeros((h,512,2),np.uint8)
        layer=data.reshape(-1,2)
        layer[visible,0]=part[hit[visible]]
        layer[visible,1]=np.rint(165+89*np.abs(normal[hit[visible],1-axis])).astype(np.uint8)
        edge=np.diff(data[:,:,0],axis=1,prepend=0)!=0
        edge|=np.diff(data[:,:,0],axis=0,prepend=0)!=0
        data[edge,1]=87
        rows.append(data)
    if engine is None:
        # Renderer and solver use slots 7, 8 and 16..23 for engines.
        # Orthographic cutaways come from the same airframe's internals.
        for e in (7,8,*range(16,24)):
            view=part_map(frames,pos,e)
            if not view:break
            rows.extend(view)
    return rows

def bake(key, rays):
    mark=perf_counter()
    meta = json.loads((BAKE/f"{key}.json").read_text(encoding='utf-8'))
    frames, p, n, triangles = gather(meta,(BAKE/f"{key}.bin").read_bytes())
    pit = key.endswith(".pit")
    samples=accessibility(meta["nodes"],frames,p,n,triangles,rays,pit)
    opened=0
    if not pit and rays:
        samples,opened=uncover(samples,frames,p,n,triangles)
    total=[0,0,0]
    with (BAKE/f"{key}.skin").open('wb') as out:
        def emit(values,dtype='<f4'):
            block=np.ascontiguousarray(values,dtype=dtype)
            start=out.tell()
            out.write(block.tobytes())
            return [start,block.nbytes]
        if not pit and not key.startswith("store-"):
            shapes=part_map(frames,p)
            if shapes:meta["profiles"]=[[len(block),*emit(block,"u1")] for block in shapes]
        for node,verts,idx,start in frames:
            # Godot front faces are clockwise. Three uses CCW.
            idx=optimize(idx[:,[0,2,1]], len(verts))
            base=np.ascontiguousarray(verts[:,:3])
            normal=unit(verts[:,3:6])
            # Transfer sRGB bytes through the normalized vertex colour stream.
            # The material decodes RGB and uses alpha as geometric accessibility.
            color=np.column_stack((np.clip(verts[:,8:11],0.,1.)**(1/2.2),samples[start:start+len(verts)]))
            node["mesh"]=[emit(base),emit(normal),emit(verts[:,6:8]),emit(color),emit(idx,'<u4')]
            node["lod"]=[]
            # A sheet that lies on another one may move by half the space between
            # them. The error is a fraction of the longest side of the mesh.
            room=.5*node["props"].pop("apart",np.inf)/max(1.e-6,np.ptp(base,axis=0).max())
            total[0]+=len(idx)//3
            for level,(fraction,tolerance) in enumerate(((.48,.014),(.16,.059))):
                count=len(idx)
                if not pit and count>257:
                    lod=np.empty_like(idx)
                    m=meshopt.simplify(lod,idx,base,target_index_count=int(count*fraction)//3*3,
                                        target_error=min(tolerance,room))
                    if 0<m<count*.87:
                        node["lod"].append([level,*emit(optimize(lod[:m],len(verts)),'<u4')])
                        count=m
                total[level+1]+=count//3
    meta['extent']=[p.min(axis=0).tolist(),p.max(axis=0).tolist()]
    (BAKE/f"{key}.scene.json").write_text(json.dumps(meta,ensure_ascii=False,separators=(',',':')), encoding='utf-8')
    print(key, f"{len(p):,} vertices, triangles {total}, mean visibility {samples.mean():.2f}, {opened} covered, {perf_counter()-mark:.2f} s",flush=True)


if __name__=="__main__":
    from store_geometry import stores
    cli=argparse.ArgumentParser()
    cli.add_argument("--rays",type=int,default=56)
    cli.add_argument("keys",nargs="*",default=["F-20","F-20.pit","MiG-29A","MiG-29A.pit","J-7G","J-7G.pit","F-15C","F-15C.pit","J-10A","J-10A.pit","F-CK-1A","F-CK-1A.pit","J-12","J-12.pit","J-8I","J-8I.pit","H-6N","H-6N.pit","B737-800","B737-800.pit","Trident-1E","Tu-154", "A340-313","B-52H","B-52H.pit","An-22","Lightning-F6","Mirage-2000-5","Mirage-2000-5.pit","Su-15TM","Su-15TM.pit","Lightning-F6.pit","F-5A","F-5E", *("store-"+str(i) for i in stores())])
    args=cli.parse_args()
    for k in args.keys:
        bake(k,args.rays)
