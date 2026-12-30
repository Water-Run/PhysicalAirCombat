# SPDX-License-Identifier: GPL-3.0-or-later
"""Cross-check the rendered -5EI against the profile, pilot eye and optical apertures."""
import json
from pathlib import Path
import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

from check_external_stores import BAKE, meshes, combine
from collections import Counter
from model_guard import require
from shell_audit import ancestor_names
from skin import gather

ROOT=Path(__file__).resolve().parents[1]
KEY="Mirage-2000-5"
PIT=KEY+".pit"


def profile(path):
    return json.loads(path.read_text("utf8"))


def aperture():
    """Sample rays from the actual design eye to four screens and the HUD.

    The aperture check deliberately ignores transparent glass. An opaque
    beam, coaming, viscous seal or foreground panel remains an obstruction.
    A 6 percent margin excludes the inactive rubber bezel and optical rim.
    """
    data=profile(BAKE/(PIT+".json"))
    controls={"primary","alpha_g","rpm_pair","powerplant","combiner"}
    fixed=[]
    ids=[]
    targets={}
    for i,n,v,f,basis in meshes(PIT):
        material=data["materials"][n["mat"]]
        label=n.get("kind","")
        if label in controls:
            assert label not in targets,label
            targets[label]=(i,n,v,f,basis)
        if material["glass"] and label!="combiner":continue
        fixed.append((v,f,basis))
        ids.extend([i]*len(f))
    assert set(targets)==controls,"missing display aperture"
    pts,faces=combine(fixed)
    room=EmbreeScene()
    handle=TriangleMesh(room,pts,faces)
    assert handle is not None
    owner=np.asarray(ids)
    for key,(i,n,v,f,basis) in targets.items():
        x,y=np.meshgrid(np.linspace(.06,.94,53),np.linspace(.06,.94,53))
        uv=np.column_stack((x.ravel(),y.ravel(),np.full(x.size,.5)))
        if key=="combiner":
            # Taper corners are outside the combiner.
            uv[:,0]=.5+.842*(uv[:,0]-.5)
        planes=v.min(axis=0)+uv*np.ptp(v,axis=0)
        ray=(planes@basis[:3]+basis[3]).astype(np.float32)
        result=room.run(np.zeros_like(ray),np.ascontiguousarray(ray),query="INTERSECT")
        visible=(result>=0)&(owner[result]==i)
        obstruction=np.unique(owner[result[~visible]],return_counts=True)
        print(key,"visible",visible.sum(),"/",len(visible),*[str(x.tolist()) for x in obstruction if len(x)])
        assert visible[len(visible)//2],key+" optical centre blocked"
        assert visible.mean()>.985,key+" display obstructed"


class Probe:
    def __init__(self,doc,frames,xyz,accept):
        self.ids=[]
        self.names={}
        faces=[]
        nodes=doc["nodes"]
        index={id(v):k for k,v in enumerate(nodes)}
        for node,_,tri,off in frames:
            k=index[id(node)]
            labels=ancestor_names(nodes,k)
            if node["props"].get("inside_part") or not accept(node["part"],labels):continue
            self.names[k]=labels
            faces.append(tri+off)
            self.ids.extend([k]*len(tri))
        require(faces,"no candidate geometry")
        self.scene=EmbreeScene()
        self.mesh=TriangleMesh(self.scene,np.ascontiguousarray(xyz,np.float32),
                               np.ascontiguousarray(np.concatenate(faces),np.int32))

    def cast(self,points,direction):
        origins=np.ascontiguousarray(points,np.float32)
        rays=np.broadcast_to(np.array(direction,np.float32),origins.shape).copy()
        tri=self.scene.run(origins,rays)
        require(np.min(tri)>=0,f"open ray {origins[np.argmin(tri)]}")
        length=self.scene.run(origins,rays,query="DISTANCE")
        names=[self.names[self.ids[i]] for i in tri]
        return names,origins+rays*length[:,None]


def surfaces():
    model="Mirage-2000-5"
    doc=json.loads((BAKE/(model+".json")).read_text("utf8"))
    frames,xyz,_,_=gather(doc,(BAKE/(model+".bin")).read_bytes())
    model_data=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[model]
    skin=Probe(doc,frames,xyz,lambda part,_:0<=part<=7)
    for side in (-1,1):
        points=[[x*side,y,-4.4] for x in np.linspace(.566,.99,84) for y in np.linspace(-.6,.15,93)
                if ((x-.546)/.433)**2+((y+.226)/.367)**2<.99]
        names,_=skin.cast(points,[0,0,1])
        kinds=Counter("duct" if "intake duct" in path else "cone" if "intake cone" in path
                      else " / ".join(path) for path in names)
        print("intake",side,len(points),dict(kinds))
        require(set(kinds)=={"duct","cone"},"foreign surface in air duct")
    require(len(model_data["stations"])==6,"station count")
    for index,(x,y,z) in enumerate(model_data["stations"]):
        bracket=Probe(doc,frames,xyz,lambda part,names:part==24+index and "store" not in names)
        points=np.array([[x+dx,y+.075,z+dz] for dx in (-.014,.014) for dz in np.linspace(-.17,.21,12)])
        labels,body=skin.cast(points,[0,1,0])
        if index<2:
            require(all(("left outer delta" if index==0 else "right outer delta") in k for k in labels),
                    f"wrong wing mounting for {index}")
        points[:,1]=y+.76
        _,cap=bracket.cast(points,[0,-1,0])
        gap=1000*(body[:,1]-cap[:,1])
        require(np.min(gap)>-6. and np.max(gap)<0.,f"floating or deeply buried fairing {index}")
        print(f"station {index} / {len(points)} samples / skin minus pad {gap.min():.2f} .. {gap.max():.2f} mm")


def main():
    data=profile(BAKE/(KEY+".json"))
    cabin=profile(BAKE/(PIT+".json"))
    spec=profile(ROOT/"data/fleet.json")[KEY]
    shell=profile(ROOT/"data/shells"/(KEY+".json"))
    eye=shell["eye"]
    assert np.allclose([spec["eye_m"][k] for k in (1,2,0)],eye)
    assert np.allclose(data["eye"],eye)
    cells=[(v,f,b) for i,n,v,f,b in meshes(KEY) if n["part"]<24 and not n["props"].get("inside_part")]
    points,_=combine(cells)
    span,height,length=np.ptp(points,axis=0)
    print("uncut bounds at full leg extension",float(length),float(span),float(height))
    assert abs(span-spec["span_m"])<.003 and abs(length-spec["length_m"])<.003
    assert abs(height-17*.3048)<.085
    tags=[n["name"] for n in data["nodes"]]
    assert "stabilator" not in tags
    assert tags.count("rudder")==1 and tags.count("jet pipe")==1
    assert tags.count("flap")==2 and tags.count("aileron")==2 and tags.count("leading edge")==4
    assert tags.count("wheel")==3 and tags.count("hub")==4
    assert tags.count("dorsal brake")==4 and tags.count("intake cone")==2
    for n in data["nodes"]:
        if n["name"]=="station":
            i=n["props"]["pylon"]
            assert np.allclose(n["absolute"][-3:],spec["stations"][i],atol=.0001)
            assert n["part"]==24+i
    for item in (data,cabin):
        mirrors=[n for n in item["nodes"] if n["name"]=="mirror support"]
        anchors=[n for n in item["nodes"] if n["name"]=="mirror stem"]
        assert len(anchors)==len(mirrors)==2
        for support in mirrors:
            assert [n["name"] for n in item["nodes"] if n["parent"]==item["nodes"].index(support)].count("mirror plate")==1
            assert support["props"]["side"] in (-1,1)
            assert support["props"]["motion"]["surface_z"]>.013
            assert all(fixed["parent"]==support["parent"] for fixed in anchors)
    for k in ("mirror support","mirror plate"):
        left=[n["absolute"][-3:] for n in data["nodes"] if n["name"]==k]
        right=[n["absolute"][-3:] for n in cabin["nodes"] if n["name"]==k]
        np.testing.assert_allclose(np.asarray(left)-eye,right,atol=.00001)
    aperture()
    surfaces()


if __name__=="__main__":
    main()
