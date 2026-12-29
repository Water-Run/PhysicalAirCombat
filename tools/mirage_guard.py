# SPDX-License-Identifier: GPL-3.0-or-later
"""Cross-check the rendered -5EI against the profile, pilot eye and optical apertures."""
import json
from pathlib import Path
import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

from check_external_stores import BAKE, meshes, combine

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


if __name__=="__main__":
    main()
