# SPDX-License-Identifier: GPL-3.0-or-later
"""Inspect the cut windows, tip closure and swept fin foot on the native 737."""
import json
import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene
from model_guard import require
from shell_audit import ancestor_names
from skin import BAKE, ROOT, gather


def load(key):
    meta=json.loads((BAKE/f"{key}.json").read_text("utf8"))
    frames,xyz,_,_=gather(meta,(BAKE/f"{key}.bin").read_bytes())
    labels={id(node):ancestor_names(meta["nodes"],i) for i,node in enumerate(meta["nodes"])}
    groups={}
    panes={}
    for node,verts,faces,off in frames:
        names=labels[id(node)]
        if node["props"].get("inside_part"):continue
        for group in names:
            groups.setdefault(group,[]).append(faces+off)
            if group.startswith("flat pane "):
                panes[group]=xyz[off:off+len(verts)]
    return xyz,groups,panes


def rays(xyz,faces,origins,vector):
    scene=EmbreeScene()
    mesh=TriangleMesh(scene,np.ascontiguousarray(xyz,np.float32),
                      np.ascontiguousarray(np.concatenate(faces),np.int32))
    require(mesh is not None,"empty target")
    source=np.ascontiguousarray(origins,np.float32)
    direction=np.empty_like(source)
    direction[:]=vector
    length=scene.run(source,direction,query="DISTANCE")
    require(np.isfinite(length).all() and max(length)<5.,"hole in reference region")
    return length


def main():
    model="B737-800"
    table=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[model]
    xyz,parts,panes=load(model)
    _,_,deck=load(model+".pit")
    require(len(panes)==6 and panes.keys()==deck.keys(),"missing side or front pane")
    offset=np.asarray(table["eye_m"])[[1,2,0]]
    errors=[]
    for tag,vertices in panes.items():
        centre=vertices.mean(axis=0)
        _,_,axes=np.linalg.svd(vertices-centre,full_matrices=False)
        require(np.abs((vertices-centre)@axes[2]).max()<1.e-5,f"warped glass {tag}")
        gap=np.linalg.norm(vertices[:,None]-deck[tag][None,:]-offset,axis=2)
        errors.append(max(np.max(gap.min(axis=0)),np.max(gap.min(axis=1))))
    require(max(errors)<1.e-5,"deck and exterior disagree")
    # Every aperture must stop on the real surface, including the pole
    # at the centre of the smallest ring. Exclude pitot tubes and trim.
    points=[[0.,-.640,-20.]]
    for radius in np.linspace(.0005,.595,96):
        for a in np.arange(64)*np.pi/32.:
            points.append([radius*np.sin(a),-.640+1.23*radius*np.cos(a),-20.])
    along=rays(xyz,parts["radome shell"],points,[0,0,1])-20.
    station=float(table["contact_m"][1])-4.09
    require(abs(along[0]-station)<.0001,"axle to nose dimension")
    require(max(along)<station+.90 and min(along)>station-.0001,"radome extremities")
    # At each station cast from inside the fuselage, separating the
    # lower fin face and the aft skin. A positive gap exposes sky.
    start=np.array([[x,.95,z] for x in (-.025,0.,.025) for z in np.linspace(12.88,18.79,97)])
    above=rays(xyz,parts["rear deck"],start,[0,1,0])
    below=rays(xyz,parts["vertical tail"],start,[0,1,0])
    capture=above-below
    require(min(capture)>.025,"open fin root")
    fillet=xyz[np.concatenate(parts["dorsal fillet"]).ravel()]
    shell=json.loads((ROOT/"data/shells/B737-800.json").read_text("utf8"))
    root=shell["tailplane"][0][0]
    clearance=root-np.abs(fillet[:,0]).max()
    require(clearance>.06,"fillet reaches the stabilizer")
    # Interpolate the contact sections independently of the smoothed
    # render loft. Include the lower corners of the passenger floor.
    sections=np.asarray([r if len(r)==6 else [*r,0,1] for r in shell["barrel"]])
    cabin=xyz[np.unique(np.concatenate(parts["passenger cabin"]+parts["flight deck"]))]
    x,y,z=cabin.T
    width,base,top,centre,power=[np.interp(z,sections[:,0],sections[:,i]) for i in (1,2,3,4,5)]
    radius=width*np.maximum(0.,1.-np.abs((2*y-top-base)/(top-base))**(2/power))**(power*.5)
    require(np.min(radius-np.abs(x-centre))>.002,"interior protrudes through pressure shell")
    print("737-800",len(points),"radome rays,",len(start),"fin seats,",
          f"minimum capture {min(capture)*1000:.2f} mm, lateral clearance {clearance*1000:.2f} mm,",
          f"pane registration {max(errors)*1000:.5f} mm, cabin points {len(cabin)}")


if __name__=="__main__":
    main()
