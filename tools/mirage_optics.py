# SPDX-License-Identifier: GPL-3.0-or-later
"""Review the -5EI eyepoint, instruments and coaming from baked triangles.

Samples use panel coordinates. The installed seat, moving controls and inner
canopy stay in the scene. Glazing is transparent except for the HUD aperture
whose geometry is a separate optical target. Ray hits verify visibility and
do not claim a model-specific real pilot viewing envelope.
"""
import json
import argparse
import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from check_external_stores import BAKE,meshes,combine

KEY="Mirage-2000-5"
PIT=KEY+".pit"
WINDOWS={"primary","alpha_g","rpm_pair","powerplant","combiner"}
LAMPS={"delta annunciator "+label for label in
       "OIL FUEL FEED STAL BUS ELEC GEN BATT GYRO HYD AIR GEAR OVER FIRE FAN BRK".split()}
GAUGES={"ias","alt","vsi","rpm0","egt0","fuel","oil0","volts","hyd0","mach"}


def registration():
    """Check that the camera change never substitutes a second set of optics."""
    shell=json.loads((BAKE.parents[1]/"data/shells"/(KEY+".json")).read_text("utf8"))
    eye=np.asarray(shell["eye"])
    shared={"Mirage instrument coaming","collimating combiner","collimator"}
    shared.update("display "+k for k in WINDOWS-{"combiner"})
    axes=[]
    for key,offset in [(KEY,eye),(PIT,np.zeros(3))]:
        data=json.loads((BAKE/(key+".json")).read_text("utf8"))
        result={}
        for node in data["nodes"]:
            label=node["name"]
            if label not in shared:continue
            assert label not in result,(key,label)
            pose=np.array(node["absolute"],dtype=np.float64).reshape(4,3)
            pose[3]-=offset
            result[label]=pose
        assert set(result)==shared,(key,shared-set(result))
        axes.append(result)
    for label in shared:
        np.testing.assert_allclose(axes[0][label],axes[1][label],atol=1.e-5,err_msg=label)
    print("registered shared mounts",len(shared))

    # Look down through the front windscreen. Before the pressure shelf
    # the viewer could see the lower inside skin and its reversed decals.
    # Measure the highest opaque hit, not merely the existence of a hit.
    z,x=np.meshgrid(np.linspace(-5.291,-4.668,73),np.linspace(-.87,.87,67))
    w=np.interp(z,*np.asarray(shell["hood"]).T[:2])
    rays=np.column_stack(((x*w).ravel(),np.full(z.size,1.),z.ravel()))
    direction=np.zeros_like(rays,np.float32)
    direction[:,1]=-1.
    for key,offset in [(KEY,eye),(PIT,np.zeros(3))]:
        origin=np.ascontiguousarray(rays-eye+offset,np.float32)
        data=json.loads((BAKE/(key+".json")).read_text("utf8"))
        nodes=data["nodes"]
        root=next(i for i,n in enumerate(nodes) if n["name"]=="Mirage instrument coaming")
        opaque=[]
        for _,node,vertices,indices,basis in meshes(key):
            if data["materials"][node["mat"]]["glass"]:continue
            owner=node["parent"]
            while owner>=0 and owner!=root:owner=nodes[owner]["parent"]
            if owner==root:opaque.append((vertices,indices,basis))
        scene=EmbreeScene()
        handle=TriangleMesh(scene,*combine(opaque))
        assert handle is not None
        hits=scene.run(origin,direction,query="DISTANCE")
        count=np.count_nonzero((hits>0.)&(hits<1.03))
        print(key,"upper pressure shell",count,"/",z.size)
        assert count==z.size,"open gap below the fixed windscreen"


def targets():
    data=json.loads((BAKE/(PIT+".json")).read_text("utf8"))
    nodes=data["nodes"]
    fixed=[]
    owners=[]
    windows={}
    for i,n,v,f,basis in meshes(PIT):
        material=data["materials"][n["mat"]]
        name=n.get("kind","")
        if material["glass"] and name!="combiner":continue
        if name in WINDOWS:
            assert name not in windows
            x,y=np.meshgrid(np.linspace(.06,.94,53),np.linspace(.06,.94,53))
            uv=np.column_stack((x.ravel(),y.ravel(),np.full(x.size,.5)))
            if name=="combiner":uv[:,0]=.5+.842*(uv[:,0]-.5)
            points=v.min(axis=0)+uv*np.ptp(v,axis=0)
            windows[name]=(i,points@basis[:3]+basis[3])
        elif name in LAMPS:
            # Fitted support plates must not pierce a warning tile.
            assert name not in windows
            x,y=np.meshgrid(np.linspace(.1,.9,7),np.linspace(.14,.86,4))
            uv=np.column_stack((x.ravel(),y.ravel(),np.full(x.size,.5)))
            points=v.min(axis=0)+uv*np.ptp(v,axis=0)
            windows[name]=(i,points@basis[:3]+basis[3])
        elif name=="engraving":
            mount=nodes[n["parent"]]
            assert len(mount["props"]["pointers"])==1
            dial=mount["props"]["pointers"][0]
            key=dial["key"]
            assert key not in windows
            a=np.arange(80)*np.pi/40.
            # Read the sweep and engraved numerals. The centre pivot is
            # intentionally opaque; the needle is created at run time.
            rings=np.linspace(.34,.84,6)
            radii=(rings[:,None]*dial["r"])
            points=np.column_stack(((radii*np.cos(a)).ravel(),(radii*np.sin(a)).ravel(),
                                    np.zeros(a.size*rings.size)))
            windows[key]=(i,points@basis[:3]+basis[3])
        fixed.append((v,f,basis))
        owners.extend([i]*len(f))
    assert set(windows)==WINDOWS|GAUGES|LAMPS
    mesh=combine(fixed)
    scene=EmbreeScene()
    handle=TriangleMesh(scene,*mesh)
    assert handle is not None
    return nodes,windows,np.asarray(owners),scene,handle


def visibility(verbose=False):
    nodes,items,owners,scene,handle=targets()
    bad=[]
    assert handle is not None
    for name,(i,points) in items.items():
        samples=[]
        for x,y in [(0.,0.),(-.026,.014),(.026,.014),(.026,-.018),(-.026,-.018)]:
            origin=np.broadcast_to(np.array([x,y,0.],dtype=np.float32),points.shape).copy()
            direction=np.ascontiguousarray(points-origin,np.float32)
            hits=scene.run(origin,direction,query="INTERSECT")
            visible=(hits>=0)&(owners[hits]==i)
            samples.append(visible.mean())
            if verbose and not visible.all():
                failed=owners[hits[~visible]]
                unique,counts=np.unique(failed,return_counts=True)
                print("%s [%+.3f %+.3f]"%(name,x,y),
                      [(j,nodes[nodes[j]["parent"]]["name"],int(nc))
                       for j,nc in zip(unique.tolist(),counts)])
        print(f"{name:11s} centre {samples[0]*100:6.2f}%  minimum {min(samples)*100:6.2f}%  rays {len(points)*len(samples)}")
        if samples[0]<(.995 if name in WINDOWS else .98) or min(samples)<.93:
            bad.append(name)
    if bad:raise ValueError("Recheck panel sight lines: "+", ".join(bad))


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verbose",action="store_true")
    args=parser.parse_args()
    registration()
    visibility(args.verbose)
