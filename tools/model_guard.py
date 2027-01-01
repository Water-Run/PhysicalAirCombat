# SPDX-License-Identifier: GPL-3.0-or-later
"""Hard geometric regressions for the defects that slipped past the general survey.

Run after a fresh bake and movement.gd. Never substitute the parked pose
or an in-flight sample for the clean check. Ray hits include hidden gear.
"""
import argparse
import json
import numpy as np
from embreex.rtcore_scene import EmbreeScene
from embreex.mesh_construction import TriangleMesh
from scipy.spatial import cKDTree
from skin import BAKE, ROOT, gather
from shell_audit import ancestor_names, build_posed_scene, MOTION


def require(ok, message):
    if not ok:
        raise ValueError(message)


def rotation_matrix(axis, angle):
    a, b = (axis+1) % 3, (axis+2) % 3
    result = np.eye(3)
    result[a, a] = result[b, b] = np.cos(angle)
    result[b, a], result[a, b] = np.sin(angle), -np.sin(angle)
    return result


def swivel_angle(rotation, folded):
    start, end = rotation.get("swivel_start", .08), rotation.get("swivel_end", .82)
    u = np.clip((folded-start)/(end-start), 0., 1.)
    return np.deg2rad(rotation["swivel_deg"])*u*u*(3-2*u)


def wheel_basis(sample, k, folded, pitch, roll, rotation, link, bogie=0.):
    """Godot serializes basis columns. Positive steering is right in the
    aircraft frame (-Z forward), and forward wheel rotation is about -X. The
    rim is rigid. Radial deflection belongs to the rubber in skin.gdshader."""
    if "wheel" not in sample:
        return None  # Older motion records only support the axle check.
    individual = sample.get("legSteer") or []
    if k == 0 and not individual:
        steer = sample.get("noseSteer")
        if steer is None:
            if "steer" not in sample:
                return None
            steer = sample["steer"]*.52*(1.-folded)
        swivel = -steer
    else:
        swivel = swivel_angle(rotation, folded)
        if individual:
            require(k<len(individual),f"missing steering channel for leg {k}")
            swivel -= individual[k]
    basis = rotation_matrix(0, pitch) @ rotation_matrix(2, roll) @ rotation_matrix(1, swivel)
    if np.any(link):
        basis = basis @ rotation_matrix(2, -roll)
    if bogie:
        basis = basis @ rotation_matrix(0, bogie)
    spin = -sample["wheel"][k] if k < len(sample["wheel"]) else 0.
    return basis @ rotation_matrix(0, spin)


def gear_member(index):
    return 13+index if index<3 else 35+index-3


def wing_bearing(key, leg, k, nodes, samples):
    """Recover the carrier independently from the recorded edge displacements.

    The trunnion of a folded main leg moves with its wing. Test the actual
    pivot, axle and basis relative to that moving support, preserving the
    closure tolerances used for a fixed bay.
    """
    if k not in (1, 2) or not any(n["part"]==gear_member(k) and
            (n["name"] in ("hinged door","inner leaf","forward leaf") and
             "door_axis" in n["props"].get("motion",{}) or
             n["name"]=="gear swing" and n["props"].get("motion",{}).get("wing_bearing")) for n in nodes):
        return None
    if any(n["part"]==gear_member(k) and n["props"].get("followsWing") for n in nodes):
        return None
    plan=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key]["plan"]
    ribs=np.array(plan["ribs"],float)
    first,seam,end=ribs[[0,plan["division"],-1],0]
    x,y,z=leg["pivot"]
    span=np.clip(abs(x),first,end)
    pitch=((seam-first) if span<seam else (end-seam))/5
    u=(span-first)/pitch if span<seam else 5+(span-seam)/pitch
    i=min(int(u),9)
    j=np.clip(np.searchsorted(ribs[:,0],span),1,len(ribs)-1)
    r,t=ribs[j-1],ribs[j]
    front,back=[np.interp(span,ribs[:,0],ribs[:,n]) for n in (1,2)]
    v=np.clip((z-front)/(back-front),-.28,1.28)
    slope=((1-v)*(t[1]-r[1])+v*(t[2]-r[2]))/(t[0]-r[0])
    require(all(len(s.get("rails",[]))==2 and len(s["rails"][k-1])==66 for s in samples),
            f"{key}: record both wing edges at every gear sample")
    edges=np.array([s["rails"][k-1] for s in samples],float).reshape(-1,11,2,3)*.0001
    a,b=edges[:,i],edges[:,i+1]
    at=a+(b-a)*(u-i)
    along=(at[:,1]-at[:,0])/(back-front)
    lateral=np.sign(x)*(((1-v)*(b[:,0]-a[:,0])+v*(b[:,1]-a[:,1]))/pitch-slope*along)
    def unit(a):
        return a/np.linalg.norm(a,axis=1,keepdims=True)
    right=unit(lateral+[1,0,0])
    up=unit(np.cross(along+[0,0,1],right))
    axes=np.stack([right,up,np.cross(right,up)],axis=2)
    travel=np.array([s["legs"][k] for s in samples])
    weight=np.where(travel<.999,1-travel**2*(3-2*travel),0)
    shift=((1-v)*at[:,0]+v*at[:,1])*weight[:,None]
    # Rodrigues form of the rigid rotation from unbent to loaded basis.
    skew=(axes-axes.transpose(0,2,1))*.5
    sine=np.linalg.norm(skew,axis=(1,2))/np.sqrt(2.)
    theta=np.arctan2(sine,(np.trace(axes,axis1=1,axis2=2)-1)*.5)
    require(np.max(theta)<np.pi-1.e-6,f"{key}: overturned support")
    skew/=np.maximum(sine,1.e-14)[:,None,None]
    phi=(theta*weight)[:,None,None]
    rotation=np.eye(3)+np.sin(phi)*skew+(1-np.cos(phi))*(skew@skew)
    return shift,rotation


def door_pins(key,nodes,samples):
    """Check loaded gate shafts in the common material frame. The wing skin
    and the rotating leaf use the same two measured edges. The shift sent
    to the shader must preserve the location of a point on the hinge."""
    if not samples[0].get("doorShifts"):
        return
    plan=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key]["plan"]
    ribs=np.asarray(plan["ribs"])
    start,split,end=ribs[[0,plan["division"],-1],0]
    for key_id in samples[0]["doorShifts"]:
        node=nodes[int(key_id)]
        guide=node["props"]["motion"]
        x,_,z=node["local"][9:]
        side=0 if x<0 else 1
        span=np.clip(abs(x),start,end)
        front,aft=[np.interp(span,ribs[:,0],ribs[:,k]) for k in (1,2)]
        u=np.interp(span,[start,split,end],[0,5,10])
        v=np.clip((z-front)/(aft-front),-.28,1.28)
        i=min(int(u),9)
        rails=np.array([s["rails"][side] for s in samples]).reshape(-1,11,2,3)*.0001
        section=rails[:,i]*(1-(u-i))+rails[:,i+1]*(u-i)
        displacement=section[:,0]*(1-v)+section[:,1]*v
        shift=np.asarray([s["doorShifts"][key_id] for s in samples])
        matrices=np.array([s["matrices"][key_id] for s in samples]).reshape(-1,4,3)
        error=np.linalg.norm(np.einsum("ni,nij->nj",displacement+shift,matrices[:,:3])-displacement,axis=1)
        require(np.max(error)<.0001,f"{key} door #{key_id}: loaded pin slip at frame {np.argmax(error)}")
        if guide.get("unseat_m")==0:
            rest=[x,guide["closed_y"],z]
            require(np.max(abs(matrices[:,3]-rest))<.0001,f"{key}: fixed door shaft translated")


def carrier_displacement(mount, travel, compression, suspension):
    """Convert the trunnion displacement to the recorded axle datum.

    A loaded legacy leg reports the centre of the tyre relative to the
    body. The housing follows the wing, but the contact solver has already
    put the axle at its compressed height. A local piston instead reports
    travel relative to the displaced housing. Neither can extend past the
    free length.
    """
    displacement=np.array(mount,dtype=float,copy=True)
    if not suspension and travel>.995 and compression>.0001:
        displacement[1]=max(0.,displacement[1]-compression)
    return displacement


def axle_check(key, legs, nodes, samples):
    """The first axle is registered in body coordinates. Each following
    axle must have a separate spin centre aft of it, even when retracted."""
    independent=any("support" in leg for leg in legs) or any(
        n["name"]=="wheel" and 35<=n["part"]<=38 for n in nodes)
    channels=len(legs) if independent else 3
    for row in samples:
        require(len(row["legs"])==channels,f"{key}: incomplete support travel")
        for field in ("wheel","compression","legSteer","carrierPitch"):
            if field in row and (field not in ("legSteer","carrierPitch") or row[field]):
                require(len(row[field])==channels,f"{key}: incomplete {field}")
    for k, leg in enumerate(legs):
        member=gear_member(k)
        wheels = [i for i, n in enumerate(nodes) if n["name"] == "wheel" and
                  (n["part"] == member or (not independent and k>=3 and n["props"].get("leg")==k))]
        require(all(nodes[i]["props"].get("leg",k)==k for i in wheels),
                f"{key} leg {k}: wheel belongs to another support")
        tyre = leg["wheel"]
        require(len(wheels) == tyre["axles"], f"{key} leg {k}: expected {tyre['axles']} axles, found {len(wheels)}")
        if len(wheels) > 1:
            wheels.sort(key=lambda i: nodes[i]["local"][11])
        # Catch offset hubs on a nominally correct spin centre. These hubs
        # would orbit the axle as the tyres rolled.
        if len(legs) > 3 or len(wheels) > 1 or tyre["count"]==4 or (k==0 and leg["axle"][0]!=0.):
            offsets = [(j-.5*(tyre["count"]-1))*tyre["spacing"] for j in range(tyre["count"])]
            if tyre["count"]==4:
                inner=.5*tyre.get("centre_spacing",tyre["spacing"])
                outer=inner+tyre["spacing"]
                offsets=[-outer,-inner,inner,outer]
            for i in wheels:
                hubs = sorted(n["local"][9:] for n in nodes if n["parent"] == i and n["name"] == "hub")
                require(len(hubs) == len(offsets) and
                        np.allclose(hubs, [[x, 0., 0.] for x in offsets], atol=1.e-5, rtol=0),
                        f"{key} leg {k}: wheel {i} hubs off axle")
        pivot, axle = np.array(leg["pivot"]), np.array(leg["axle"])
        carriers=[i for i,n in enumerate(nodes) if n["part"]==member and
                  "wing_pin" in n["props"].get("motion",{})]
        require(len(carriers)<=1,f"{key} leg {k}: duplicate support translations")
        link = np.array(leg.get("upright_link", [0., 0., 0.]))
        rotation = leg["retract"]
        support = wing_bearing(key, leg, k, nodes, samples)
        if support is not None:
            arm=next(i for i,n in enumerate(nodes) if n["part"]==member and n["name"]=="gear swing")
        error = 0.
        for frame,sample in enumerate(samples):
            if sample["phase"] == "flight" and "compression" not in sample:
                continue
            travel = sample["legs"][k] if k < channels else sample["gear"]
            compression = sample.get("compression", [0.]*channels)[k] if k < channels else 0.
            f = np.clip((travel-.105)/.796, 0., 1.)
            folded = 1-f*f*(3-2*f)
            tuck=folded
            start=rotation.get("roll_start",0.)
            if start:
                u=np.clip((folded-start)/(1.-start),0.,1.)
                tuck=u*u*(3-2*u)
            pitch=np.deg2rad(rotation["pitch_deg"]*folded+rotation.get("pitch_sine_deg",0.)*np.sin(np.pi*folded))
            roll=np.deg2rad(rotation["roll_deg"])*tuck
            roll+=np.deg2rad(rotation["roll_sine_deg"])*np.sin(np.pi*folded)
            piston = compression
            deflection = sample.get("strutMotion", [])
            if deflection and deflection[k]:
                piston, bulge, buffer, radius = deflection[k]
                require(radius > bulge >= 0 and piston >= 0 and buffer >= 0 and
                        abs(radius-tyre["radius"]) < .0001, f"{key} leg {k}: invalid strut motion")
                piston += buffer
            carrier=leg.get("bogie")
            station=axle.copy()
            basis_shift=0.
            if carrier:
                t=np.clip((folded-carrier["pitch_start"])/(carrier["pitch_end"]-carrier["pitch_start"]),0.,1.)
                basis_shift=np.deg2rad(carrier["pitch_deg"])*t*t*(3.-2.*t)
                trail=np.deg2rad(carrier.get("trail_deg",0.))
                if trail and independent:
                    extension=.5*(tyre["axles"]-1)*tyre["axle_spacing"]*abs(np.sin(trail))
                    u=np.clip((travel-.8)/.105,0.,1.)
                    v=np.clip(compression/extension,0.,1.)
                    basis_shift+=trail*(u*u*(3.-2.*u))*(1.-v*v*(3.-2.*v))
                if sample.get("carrierPitch") and k<channels:
                    require(abs(sample["carrierPitch"][k]-basis_shift)<.0001,
                            f"{key} leg {k}: bogie sensor disagrees with linkage")
                station[1]+=carrier["journal_height_m"]
                station[2]+=.5*(tyre["axles"]-1)*tyre["axle_spacing"]
            basis = wheel_basis(sample, k, folded, pitch, roll, rotation, link, basis_shift)
            if support is not None:
                shift,turn=support[0][frame],support[1][frame]
                observed=np.reshape(sample["matrices"][str(arm)],(4,3))
                expected_pin=pivot+shift
                expected_arm=turn@rotation_matrix(0,pitch)@rotation_matrix(2,roll)
                require(np.linalg.norm(observed[3]-expected_pin)<.0001 and
                        np.max(abs(observed[:3].T-expected_arm))<.0001,
                        f"{key} leg {k}: trunnion slipped at frame {frame}")
                if basis is not None:
                    basis=turn@basis
            x, y, z = station-pivot-link
            swing=rotation.get("swing_m",0.)
            if swing:
                # The wheel circles an upright strut that stands inboard of it.
                turned=swivel_angle(rotation,folded)
                arm_x=np.sign(axle[0])*swing
                x+=arm_x*(np.cos(turned)-1.);z-=arm_x*np.sin(turned)
            u = np.clip((folded-.055)/(.82-rotation.get("draw_lead",0.)), 0., 1.)
            delta=(rotation["shorten_m"]-rotation.get("extend_m",0.))*u*u*(3-2*u)
            y += np.clip(delta+piston, min(0.,delta), -y*.54)
            x, y = x*np.cos(roll)-y*np.sin(roll), y*np.cos(roll)+x*np.sin(roll)
            for j, wheel in enumerate(wheels):
                aft=z+j*tyre["axle_spacing"]
                right,up=x,y
                if carrier:
                    offset=rotation_matrix(0,basis_shift) @ [0.,-carrier["journal_height_m"],
                            (j-.5*(tyre["axles"]-1))*tyre["axle_spacing"]]
                    dx,dy,dz=rotation_matrix(2,roll) @ offset
                    right+=dx;up+=dy;aft=z+dz
                expected = pivot + [right, up*np.cos(pitch)-aft*np.sin(pitch), up*np.sin(pitch)+aft*np.cos(pitch)] + link
                if support is not None:
                    expected=expected_pin+turn@(expected-pivot)
                if carriers:
                    carrier_id=carriers[0]
                    shift=np.asarray(sample["matrices"][str(carrier_id)][9:])-nodes[carrier_id]["absolute"][9:]
                    expected+=carrier_displacement(shift,travel,piston,deflection and sample.get("strutDatum")!="body")
                matrix = sample["matrices"][str(wheel)]
                if basis is not None:
                    actual = np.reshape(matrix[:9], (3, 3)).T
                    require(np.max(abs(actual-basis)) < .002,
                            f"{key} leg {k} axle {j}: steering or spin mismatch at frame {sample.get('frame')}")
                delta = np.linalg.norm(matrix[9:]-expected)
                require(np.isfinite(delta), f"{key} leg {k} axle {j}: non-finite position")
                error = max(error, delta)
        require(error < .002, f"{key} leg {k}: axle displaced {error:.5f} m")
    nose = next(i for i, n in enumerate(nodes) if n["name"] == "wheel" and n["part"] == 13)
    clean = next(s for s in reversed(samples) if s["phase"] == "clean" and max(s["legs"]) < .01)
    rotation=legs[0]["retract"]
    lateral=abs(rotation["roll_deg"])>abs(rotation["pitch_deg"])
    dim=0 if lateral else 2
    direction=np.sign(rotation["roll_deg"] if lateral else -rotation["pitch_deg"])
    displacement=clean["matrices"][str(nose)][9+dim]-legs[0]["axle"][dim]
    require(displacement*direction>.4, f"{key}: nose wheel retracts away from bay")


def canopy_path(track,fraction,guide,point=None):
    """Compare both the opening carrier and its hinged leaf. Coordinates
    follow the column order exported by Godot. A short unseating stroke
    can be followed by a much larger rotation of the actual front bow.
    """
    offset=np.asarray(guide["release_guide"])
    hinge=track[:,9:]-track[0,9:]
    error=np.max(np.abs(hinge-fraction[:,None]*offset))
    require(np.linalg.norm(offset)>.0002 and error<.0002,
            f"release rail position error {error*1000:.4f} mm")
    u=np.clip((fraction-.18)/.82,0.,1.)
    angle=u*u*(3.-2.*u)*float(guide["tilt"])
    rotation=track[:,:9].reshape(-1,3,3)
    expected=np.array([rotation_matrix(0,a).T for a in angle])
    require(np.max(np.abs(rotation-expected))<.0002,"hinge tilt does not follow the guide")
    travel=hinge
    if point is not None:
        travel=hinge+np.asarray(point)@(rotation-rotation[0])
    require(np.linalg.norm(travel,axis=1).max()>.15,"front bow did not clear the sill")


def canopy_bow(key,nodes,index):
    """Locate the foremost point on the moving assembly from the export,
    independently of any declared angle or cylinder travel."""
    blob=(BAKE/f"{key}.bin").read_bytes()
    candidate=[]
    for i,n in enumerate(nodes):
        if "mesh" not in n:continue
        parent=n["parent"]
        while parent>=0 and parent!=index:parent=nodes[parent]["parent"]
        if parent!=index:continue
        start,count,_,_=n["mesh"]
        local=np.frombuffer(blob,"<f4",count*11,start).reshape(-1,11)[:,:3]
        rest=np.asarray(n["absolute"]).reshape(4,3)
        world=local@rest[:3]+rest[3]
        candidate.append(world[np.argmin(world[:,2])])
    require(candidate,"empty movable canopy")
    return min(candidate,key=lambda p:p[2])-np.asarray(nodes[index]["absolute"][9:])


def articulation_check(key, legs, nodes, samples):
    """Guard against a partial sweep, skipped ticks, frozen doors, or a
    steering input that never changed the loaded wheel's real transform."""
    from itertools import groupby
    from xml.etree import ElementTree

    hood = any(n["name"] == "canopy hinge" for n in nodes)
    role = json.loads((ROOT / "data/fleet.json").read_text("utf8"))[key]["role"]
    require(hood or role != "fighter", f"{key}: missing movable canopy")
    for k, leg in enumerate(legs):
        names = [n["name"] for n in nodes if n["part"] == gear_member(k)]
        slides=leg.get("door",{}).get("slides_m",[])
        door="sliding door" if slides else "hinged door"
        require({"gear swing", "oleo", "wheel", door}.issubset(names) and
                (not slides or names.count(door)==len(slides)),
                f"{key} leg {k}: missing leg, piston, wheel or door")
        if slides:
            guides=[n["props"]["motion"][2] for n in nodes if n["part"]==gear_member(k) and n["name"]==door]
            require(np.allclose(guides,slides,atol=1.e-5),f"{key} leg {k}: incorrect guide strokes")
        for leaf in leg.get("leaves", []):
            label = leaf["label"]
            require(label in names or (label == "inner leaf" and names.count("sliding door") >= 2),
                    f"{key} leg {k}: missing {label}")
    targets = {"clean": 0., "extend": 1., "retract": 0., "partial": .67,
               "reverse": .31, "resume": 1., "stow": 0.}
    if hood:
        targets.update({"hood-partial": .62, "hood-reverse": .23, "hood-open": 1., "hood-close": 0.})
    phases = [(phase, list(group)) for phase, group in groupby(samples, key=lambda s: s["phase"])]
    require([p for p, _ in phases] == [*targets, "static-steer", "touchdown"],
            f"{key}: incomplete or reordered strokes")
    require(len(phases[0][1]) == 1, f"{key}: missing clean baseline")
    for i, s in enumerate(samples):
        require(s["frame"] == i and len(s["legs"]) == len(legs) and
                all(0 <= v <= 1 for v in [s["canopy"], *s["legs"]]),
                f"{key}: invalid frame/position at {i}")
        require(all(len(s[field]) == len(legs) and np.isfinite(s[field]).all()
                    for field in ("compression", "load", "wheel", "legSteer", "carrierPitch")),
                f"{key}: missing support measurements at {i}")
        require(not s.get("strutMotion") or len(s["strutMotion"]) == len(legs),
                f"{key}: incomplete strut motion at {i}")
        if s["phase"] != "static-steer":
            require(s["hz"] == (240 if s["phase"] == "touchdown" else 120),
                    f"{key}: incorrect sample rate at {i}")
            if i and samples[i-1]["phase"] != "static-steer":
                require(s["tick"] == samples[i-1]["tick"]+1, f"{key}: skipped tick at frame {i}")
    start = samples[0]
    for p, rows in phases[:-2]:
        values = [start, *rows]
        trace = np.array([[r["canopy"]] if p.startswith("hood-") else [r["gear"], *r["legs"]]
                          for r in values])
        direction = np.sign(targets[p]-trace[0, 0])
        step = np.diff(trace, axis=0)
        require(np.max(abs(trace[-1]-targets[p])) < .003 and np.max(abs(step)) < .005
                and np.min(direction*step) >= -.00001, f"{key}: incorrect or sparse {p} stroke")
        start = rows[-1]
    static = phases[-2][1]
    fdm = ROOT / f"data/fdm/aircraft/{key}/{key}.xml"
    front = ElementTree.parse(fdm).find(".//max_steer")
    require(front is not None and front.get("unit") == "DEG", f"{key}: no front steering limit")
    limit = np.deg2rad(float(front.text))
    angles = np.array([s["legSteer"][0] for s in static])
    # An extended aircraft can sit nose-high on a level runway. Track
    # the actual carrying supports, excluding only unloaded outriggers.
    load_bearing=[k for k,leg in enumerate(legs) if leg.get("support",{}).get("share",1.)>0.]
    sequence=1.-abs(np.arange(241)-120.)/60.
    require(len(static)==241 and load_bearing and
            min(s["compression"][k] for s in static for k in load_bearing)>0. and
            np.allclose(angles,limit*sequence,atol=1.e-5),
            f"{key}: incomplete loaded steering envelope")
    for k,leg in enumerate(legs):
        fit=leg.get("support",{})
        if fit.get("crosswind_deg",0.)<=0.:continue
        steer=np.array([s["legSteer"][k] for s in static])
        extent=np.deg2rad(fit["crosswind_deg"]+fit.get("steer_deg",0.))
        require(np.allclose(steer,extent*sequence,atol=1.e-5),
                f"{key}: incomplete tandem steering at support {k}")
    drop = phases[-1][1]
    loads = np.array([r["load"] for r in drop])
    travel = np.array([r["compression"] for r in drop])
    require(drop[0]["tick"] == 0 and np.all(loads.max(0) > 0)
            and np.all(travel.max(0) > .001) and np.all(np.ptp(travel, axis=0) > .001) and
            len(drop)-np.argmax(loads.max(1)>0) > 240, f"{key}: no complete loaded touchdown")
    channels = {"gear swing", "hinged door", "sliding door", "inner leaf", "forward leaf", "canopy hinge"}
    # Only compare a wing-mounted actuator against its own bearing.
    # Verification of the bearing is separate: the fairing, door stops
    # and axle carrier must agree at every loaded and unloaded sample.
    bearings, pin_tracks = {}, {}
    for i, node in enumerate(nodes):
        motion = node["props"].get("motion", {})
        if not isinstance(motion, dict) or "wing_pin" not in motion:
            continue
        pin = tuple(motion["wing_pin"])
        track = np.array([s["matrices"][str(i)] for s in samples])
        require(np.allclose(track[:, :9], track[0, :9], atol=1.e-5, rtol=0),
                f"{key}: bearing #{i} unexpectedly rotated")
        delta=track[:, 9:]-np.asarray(node["absolute"][9:])
        if pin in pin_tracks:
            require(np.allclose(delta, pin_tracks[pin], atol=.0001, rtol=0),
                    f"{key}: separated fixture at {pin}")
        pin_tracks[pin]=delta
        bearings[i]=delta[:sum(len(rows) for phase, rows in phases if phase in targets)]
    for i, node in enumerate(nodes):
        if node["name"] not in channels:
            continue
        name = node["name"]
        track = np.array([s["matrices"][str(i)] for s in samples if s["phase"] in targets])
        parent=node["parent"]
        while parent>=0:
            if parent in bearings:
                track[:, 9:]-=bearings[parent]
                break
            parent=nodes[parent]["parent"]
        if name=="gear swing" and node["part"] in (14,15):
            k=node["part"]-13
            sweep=[s for s in samples if s["phase"] in targets]
            support=wing_bearing(key,legs[k],k,nodes,[sweep[0],sweep[-1]])
            if support is not None:
                for n in (0,-1):
                    track[n,9:]-=support[0][n]
                    track[n,:9]=(track[n,:9].reshape(3,3)@support[1][n]).ravel()
        require(np.allclose(track[-1], track[0], atol=.0001, rtol=0),
                f"{key}: {name} #{i} closure drift")
        guide=node["props"].get("motion")
        if name=="canopy hinge" and isinstance(guide,dict) and "release_guide" in guide:
            fraction=np.array([r["canopy"] for r in samples if r["phase"] in targets])
            bow=canopy_bow(key,nodes,i) if guide["tilt"] else None
            try:
                canopy_path(track,fraction,guide,bow)
            except ValueError as exc:
                raise ValueError(f"{key}: canopy #{i}: {exc}") from exc
        elif name == "sliding door":
            # First unseat vertically. Only then withdraw along the guide.
            _, drop_m, stroke_m = node["props"]["motion"]
            y, z = (track[:, 10:12]-track[0, 10:12]).T
            require(abs(y[np.argmax(abs(y))]+drop_m)<.001 and abs(z[np.argmax(abs(z))]-stroke_m)<.002 and
                    np.all(abs(y[abs(z)>.001]+drop_m)<.001),
                    f"{key}: sliding door #{i} skipped its guide or seal release")
        else:
            require(np.max(np.ptp(track[:, :9], axis=0)) > .05, f"{key}: frozen {name} #{i}")
    axle_check(key, legs, nodes, samples)
    door_pins(key,nodes,samples)
    return {"phases": {p: len(rows) for p, rows in phases},
            "conditions": {p: rows[0]["conditions"] for p, rows in phases if "conditions" in rows[0]},
            "peakLoadN": loads.max(0).round(2).tolist(), "peakCompressionM": travel.max(0).round(5).tolist()}


def rack_clearance(doc, frames, poses):
    """Require a lateral gap between each folded leg/door and the inboard rack."""
    visited = set()
    nodes = doc["nodes"]
    limit = float("inf")
    for row in poses:
        matrices = row["matrices"]
        key = tuple(tuple(m) for i, m in matrices.items() if nodes[int(i)]["part"] in (14, 15, 24, 25))
        if key in visited:
            continue
        visited.add(key)
        v, triangles, meta = build_posed_scene(doc, frames, matrices)
        if len(visited) == 1:
            parts = np.array([p for _, p, _, _ in meta])
            indices = {p: np.unique(triangles[parts == p]) for p in (14, 15, 24, 25)}
            require(all(len(i) for i in indices.values()), "missing bay or pylon group")
        for k, sign in enumerate((-1, 1)):
            inner = (v[indices[24+k], 0] * sign).min()
            outer = (v[indices[14+k], 0] * sign).max()
            limit = min(limit, inner - outer)
    require(len(visited) > 24, "insufficient moving gear samples")
    print(f"  minimum lateral bay / rack separation {limit:.4f} m")
    require(limit > .01, "rack in gear sweep")


def aft_rack_clearance(doc, frames, poses):
    """Cross the loaded aft racks with the gear and its doors at every pose.

    The station stands beside the main wheel well, so the two overlap along
    the fuselage. Only the surfaces themselves can tell whether they touch.
    """
    key = "store-7"
    shape = json.loads((BAKE / (key+".json")).read_text("utf8"))
    _, xyz, _, faces = gather(shape, (BAKE / (key+".bin")).read_bytes())
    ids = {n["part"]: str(i) for i,n in enumerate(doc["nodes"]) if n["name"]=="store"}
    groups = None
    nearest = float("inf")
    for row in poses:
        matrices = row["matrices"]
        v, triangles, meta = build_posed_scene(doc,frames,matrices)
        if groups is None:
            parts = np.array([p for _,p,_,_ in meta])
            groups = {p:np.flatnonzero(parts==p) for p in (14,15,28,29)}
            require(all(len(g) for g in groups.values()), "no aft rack or main gear")
        for side in (0,1):
            transform = np.array(matrices[ids[28+side]]).reshape(4,3)
            load = xyz @ transform[:3]+transform[3]
            loaded = np.concatenate((v[triangles[groups[28+side]]],load[faces]))
            gear = v[triangles[groups[14+side]]]
            # Only triangles near the other body can meet it.
            low,high = loaded.min(axis=(0,1))-.05,loaded.max(axis=(0,1))+.05
            gear = gear[((gear.max(axis=1)>=low)&(gear.min(axis=1)<=high)).all(axis=1)]
            if not len(gear):continue
            for left,right in ((gear,loaded),(loaded,gear)):
                scene = EmbreeScene()
                keep = TriangleMesh(scene,np.ascontiguousarray(right.reshape(-1,3),np.float32),
                                    np.arange(3*len(right),dtype=np.int32).reshape(-1,3))
                origin = left.reshape(-1,3).astype(np.float32)
                delta = (np.roll(left,-1,axis=1)-left).reshape(-1,3)
                length = np.linalg.norm(delta,axis=1)
                rays = (delta/np.maximum(length[:,None],1.e-10)).astype(np.float32)
                dist = scene.run(origin,rays,query="DISTANCE")
                bad = np.flatnonzero((dist>.0001)&(dist<length-.0001))
                if len(bad):
                    point = origin[bad[0]]+dist[bad[0]]*rays[bad[0]]
                    raise ValueError(f'loaded aft rack meets the main gear at frame {row["frame"]} '
                                     f'travel {row["gear"]:.4f}, {point.round(4)}')
            nearest = min(nearest,cKDTree(loaded.reshape(-1,3)).query(gear.reshape(-1,3))[0].min())
    print(f"  loaded aft rack clear of the main gear, nearest vertices {nearest:.4f} m")


def gear_clearance(doc, frames, poses):
    """Cross the baked triangle edges in both directions at each measured pose.

    Duplicate matrices on the downlock are cheap to skip. Visibility never
    enters the test: a gear leg that was hidden in the game still has to fit.
    """
    nodes=doc["nodes"]
    visited=set()
    mask=None
    tolerance=.0001
    for row in poses:
        matrices=row["matrices"]
        key=tuple(tuple(m) for i,m in matrices.items() if nodes[int(i)]["part"] in (13,14,15))
        if key in visited:continue
        visited.add(key)
        v,t,meta=build_posed_scene(doc,frames,matrices)
        if mask is None:
            moving=np.array([k=="gear_moving" for _,_,k,_ in meta])
            shell=np.array([k=="door" or (k=="skin" and p in (0,1,3,4)) for _,p,k,_ in meta])
            require(moving.any() and shell.any(), "no moving gear or bay wall")
            mask=np.flatnonzero(moving),np.flatnonzero(shell)
        a,b=mask
        # Broad phase in the current moving part's bounds. Edges with both
        # ends outside a tyre can still cross the rim, hence the reverse pass.
        bounds=v[t[a]].reshape(-1,3)
        wall=v[t[b]]
        b=b[((wall.max(axis=1)>=bounds.min(axis=0)) & (wall.min(axis=1)<=bounds.max(axis=0))).all(axis=1)]
        for left,right in ((a,b),(b,a)):
            if not len(left) or not len(right):continue
            scene=EmbreeScene()
            keep=TriangleMesh(scene,v,np.ascontiguousarray(t[right]))
            vertices=v[t[left]]
            origin=vertices.reshape(-1,3)
            delta=(np.roll(vertices,-1,axis=1)-vertices).reshape(-1,3)
            length=np.linalg.norm(delta,axis=1)
            rays=delta/np.maximum(length[:,None],1.e-10)
            dist=scene.run(origin,rays,query="DISTANCE")
            bad=np.flatnonzero((dist>tolerance)&(dist<length-tolerance))
            if not len(bad):continue
            edge=bad[0]
            hit=scene.run(origin[edge:edge+1],rays[edge:edge+1],query="INTERSECT")[0]
            first,second=meta[left[edge//3]],meta[right[hit]]
            point=origin[edge]+dist[edge]*rays[edge]
            raise ValueError(f'gear crossing frame {row["frame"]} travel {row["gear"]:.4f}, '
                             f'{first[:3]} vs {second[:3]} at {point.round(4)}')
    require(len(visited)>24,"insufficient gear travel poses")


def pressure_seal(key,doc,frames,xyz,names):
    """Match both sides at the same height on a raked windscreen."""
    # Centre station, half-width, sill height, crown and arch exponent.
    bow,w,base,top,power={
        "J-7G":(-3.671,.364,.650,1.076,.90),
        "F-20":(-3.748,.454,.362,.772,.927),
        "MiG-29A":(-5.797,.393,.801,1.187,.927),
        "F-5A":(-3.196,.419,.468,.916,.927)
    }[key]
    if key=="J-7G":
        groups={"windscreen","bubble canopy"}
        forward,aft=bow-.023,bow+.023
    else:
        groups={"windscreen surround","moving bow"}
        forward,aft=bow-.016,bow+.021
    ids={id(node):i for i,node in enumerate(doc["nodes"])}
    faces=[tri+off for node,_,tri,off in frames
           if groups.intersection(names[ids[id(node)]])
           and not doc["materials"][node["mat"]]["glass"]]
    require(faces,"missing metal arches")
    scene=EmbreeScene()
    trim=TriangleMesh(scene,np.ascontiguousarray(xyz,np.float32),
                      np.ascontiguousarray(np.concatenate(faces),np.int32))
    require(trim is not None,"missing opaque trim")
    # Probe only the arches and seals. Neither the clear glass, an opaque
    # cockpit insert nor a different part of the airframe may hide daylight.
    half=1.52 if key=="J-7G" else 1.49
    a,z=np.meshgrid(np.linspace(-half,half,73),np.linspace(forward,aft,21))
    sn,cs=np.sin(a.ravel()),np.cos(a.ravel())
    y=base+(top-base)*cs**power
    rake=.402*np.maximum(0.,1.048-y) if key=="J-7G" else .326*(top-y)-.028
    p=np.column_stack((w*np.sign(sn)*abs(sn)**power,y,z.ravel()+rake))
    normal=np.column_stack((sn,cs,np.zeros_like(sn))).astype(np.float32)
    distance=scene.run((p-.085*normal).astype(np.float32),normal,query="DISTANCE")
    misses=int(np.count_nonzero(~np.isfinite(distance)|(distance>.155)))
    require(not misses,f"open {key} windscreen seal at {misses}/{len(p)} points")
    print(" ",key,"windscreen",len(p),"covered points")


def wing_join(plan,frames,xyz):
    """Probe both wing skins, not the hardware behind the working rib."""
    start=plan["flap_start_m"]
    row=next(r for r in plan["ribs"] if abs(r[0]-start)<1.e-6)
    _,front,rear,height,_=row
    faces=[tri+off for node,_,tri,off in frames
           if node["part"] in (3,4) and not node["props"].get("inside_part")]
    scene=EmbreeScene()
    skin=TriangleMesh(scene,np.ascontiguousarray(xyz,np.float32),
                      np.ascontiguousarray(np.concatenate(faces),np.int32))
    require(skin is not None,"missing fixed wing")
    chord=np.linspace(.164,plan["hinge"]-.036,48)
    span=np.linspace(start-.018,start+.018,19)
    for direction in (-1.,1.):
        p=np.array([[s*x,height-direction*.41,front+(rear-front)*u]
                    for s in (-1.,1.) for x in span for u in chord],np.float32)
        d=np.zeros_like(p)
        d[:,1]=direction
        dist=scene.run(p,d,query="DISTANCE")
        bad=int((~np.isfinite(dist)|(dist>=.405)).sum())
        require(not bad,f"open fixed panel at first working rib: {bad}/{len(p)}")
    print("  first working rib",2*len(p),"profile samples")


def trim_joint(frames, xyz, names, nodes, plane, forward, aft):
    """Verify support ownership and both copies of a clipped trim edge."""
    chains = {id(n): chain for n, chain in zip(nodes, names)}
    sides = (forward, aft)
    edges = [set(), set()]
    seen = set()
    for node, data, _, start in frames:
        labels = chains[id(node)]
        if not any(label in labels for label, _ in sides):
            continue
        part = node["part"]
        owners = [j for j, (label, parts) in enumerate(sides) if label in labels and part in parts]
        require(len(owners) == 1, f"unsupported trim on part {part}: {labels}")
        j = owners[0]
        p = xyz[start:start+len(data)]
        dz = p[:, 2] - plane
        require(np.max(dz if j == 0 else -dz) < 1.e-5, f"trim on {part} crosses z={plane}")
        hits = np.abs(dz) < 1.e-5
        if np.any(hits):
            seen.add(part)
            # These fixed lofts use body axes. Check the paint and normals
            # too, so a gap-free section cannot conceal a fresh UV seam.
            edge = np.column_stack((p[hits, :2], data[hits, 3:8]))
            edges[j].update(map(tuple, np.rint(edge*1.e6).astype(np.int64)))
    require(seen == set(forward[1]) | set(aft[1]), f"missing trim support at z={plane}: {seen}")
    require(len(edges[0]) >= 12 and edges[0] == edges[1], f"trim joint mismatch at z={plane}")
    print(f"  z={plane:g} matched trim samples {len(edges[0])}")


def check(key):
    model = BAKE / (key+".json")
    blob = BAKE / (key+".bin")
    path = MOTION / (key+".jsonl")
    require(path.stat().st_mtime_ns >= max(model.stat().st_mtime_ns,blob.stat().st_mtime_ns), f"{key} stale poses")
    doc = json.loads(model.read_text("utf8"))
    nodes = doc["nodes"]
    poses = [json.loads(s) for s in path.read_text("utf8").splitlines()]
    ready = [s for s in poses if s.get("phase") == "clean" and max(s["legs"]) < .01 and s["canopy"] < .01]
    require(ready and max(min(s["legs"]) for s in poses) > .99, f"{key}: incomplete physical travel")
    clean = ready[-1]
    ids = set(clean["matrices"])
    require(all(set(row["matrices"]) == ids for row in poses), f"{key}: disappearing actuator")
    for i in ids:
        require(int(i) < len(nodes) and (nodes[int(i)].get("binding") or nodes[int(i)]["name"]), f"{key} unknown actuator {i}")
    if key in ("J-7G","B737-800","MiG-29A","F-20","F-5A","F-15C","J-12","A340-313","J-10A","Trident-1E","An-22","Lightning-F6","Mirage-2000-5","Su-15TM"):
        legs = json.loads((ROOT/"data/gear"/(key+".json")).read_text("utf8"))["legs"]
        axle_check(key, legs, nodes, poses)

    frames, xyz, _, _ = gather(doc, blob.read_bytes())
    names = [ancestor_names(nodes, i) for i in range(len(nodes))]
    def vertices(group, transparent=None):
        pieces=[]
        ids={id(n):i for i,n in enumerate(nodes)}
        for node,v,_,off in frames:
            if group not in names[ids[id(node)]]: continue
            if transparent is not None and doc["materials"][node["mat"]]["glass"] != transparent: continue
            pieces.append(xyz[off:off+len(v)])
        require(pieces, f"{key}: missing {group}")
        return np.concatenate(pieces)

    if key=="F-CK-1A":
        wing_join(json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key]["plan"],frames,xyz)
        shell=json.loads((ROOT/"data/shells"/(key+".json")).read_text("utf8"))
        trim_joint(frames,xyz,names,nodes,shell["seams"][0],
                   ("forward strake",(1,)),("leading edge extension",(3,4)))
    if key=="F-20":
        # Hull station 19 in sections.ts, shared by keel and tailcone.
        trim_joint(frames,xyz,names,nodes,2.24,("dorsal fairing",(0,)),("dorsal fairing",(2,)))
    if key=="J-12":
        plan=json.loads((ROOT/"data/planforms.json").read_text("utf8"))[key]
        fence=vertices("wing fence")
        flap=vertices("flap")
        for side in [-1,1]:
            panel=fence[side*fence[:,0]>0]
            require(len(panel)>110 and np.ptp(panel[:,0])<.034 and np.ptp(panel[:,1])>.09 and
                    abs(float(np.median(abs(panel[:,0])))-plan["fence_m"])<.006,
                    "J-12 missing thin outboard fence")
        require(abs(np.min(abs(flap[:,0]))-plan["flap_start_m"])<.002,"flap extends into gear bay")
        cone=vertices("centrebody")
        require(np.ptp(cone[:,0])>.42 and cone[:,2].min()<-5.83,"wrong J-12 intake variant")
        tube=vertices("pitot head")
        require(tube[:,1].max()<0. and tube[:,2].min()<-7.,"probe switched to earlier dorsal installation")
        # The forward leg swings ahead of the seat pan. Both main doors
        # must leave the tyre path before either upright begins to fold.
        for i,door in enumerate(legs[1:]):
            release=door["retract"]["leaf_start"]
            require(0.<release<.104,"main doors open together at the curved seal")
        require(len(vertices("sill skirt"))>50,"exposed rectangular canopy opening")

    if key in ("F-5A", "F-20", "F-15C"):
        rack_clearance(doc, frames, poses)
    if key=="F-15C":aft_rack_clearance(doc,frames,poses)
    if key in ("J-7G","F-20","MiG-29A","F-5A"):
        pressure_seal(key,doc,frames,xyz,names)
    if key=="J-7G":
        gear_clearance(doc,frames,poses)
        wind=vertices("windscreen",True)
        bubble=vertices("bubble canopy",True)
        # Check the actual baked blade, including its orientation. The low
        # point is near the rounded forward end, never at the tailpipe.
        keel=vertices("ventral keel")
        bottom=keel[keel[:,1]<keel[:,1].min()+.008]
        require(-.90<keel[:,1].min()<-.84 and np.max(abs(keel[:,0]))<.075,
                "incorrect ventral blade depth or offset")
        require(2.7<bottom[:,2].mean()<3.2 and 2.22<keel[:,2].min()<2.42 and 5.25<keel[:,2].max()<5.5,
                "ventral blade reversed or misplaced")
        # Comparing global Z extrema mixes the lower ends of the front
        # arch with the top of the moving one. Check each pane against
        # its own seating line to the original 1 mm tolerance.
        def station(points):
            return points[:,2]-.402*np.maximum(0.,1.048-points[:,1])
        require(abs(np.max(station(wind))+3.694)<.001 and
                abs(np.min(station(bubble))+3.648)<.001,"glass outside windscreen bow")
        require(abs(vertices("rear pressure frame")[:,2].min()-bubble[:,2].max())<.035,"open rear frame")
    if key=="MiG-29A":
        tips=vertices("tip")
        require(abs(np.ptp(tips[:,0])-11.36)<.025,"wrong wingtip station including lenses")
        # Polish 105 in side view: 1.22 m between the two cuts, with fixed
        # skin above. The earlier 1.60 m ran almost to the tip cap.
        require(abs(np.ptp(vertices("rudder")[:,1])-1.22)<.036,"9.12 rudder height mismatch")
        sockets=vertices("tail socket")
        for side in [-1,1]:
            tail=vertices("stabilator")
            blade=abs(tail[tail[:,0]*side>0,0]).min()
            shaft=abs(sockets[sockets[:,0]*side>0,0]).max()
            require(shaft >= blade+.015,f"tail bearing is not seated on side {side}")
        sleeve=vertices("exhaust collar")
        exit_z,exit_x,exit_y=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key]["engine_offsets_m"]
        collar=exit_z+json.loads((ROOT/"data/shells/MiG-29A.json").read_text("utf8"))["fan"][-1][0]
        require(sleeve[:,2].min()<collar<sleeve[:,2].max(),"collar does not bridge nacelle")
        for side in (-1,1):
            ring=sleeve[sleeve[:,0]*side>0.]
            # The front of the sleeve rises with the casing. The petals hang
            # on the seat at its rear end, and that ring must be concentric.
            low=ring[ring[:,1]<ring[:,1].min()+.02]
            ring=ring[abs(ring[:,2]-low[:,2].max())<.001]
            require(len(ring)>=72 and np.ptp(ring[:,1])>.9,"open exhaust seat")
            require(np.max(abs((ring.min(0)+ring.max(0))[:2]*.5-[exit_x*side,exit_y]))<.002,
                    "exhaust axis displaced from engine")
    if key=="B737-800":
        require(sum(n["part"]==13 and n["name"]=="hinged door" for n in nodes)==2,
                "both nose doors must be present")
        # The exposed crescent is carried by the fixed cylinder, not by
        # the upper wing hinge or the sliding piston. Check the loaded
        # side elevation, then recover its local pivot through the cycle.
        nominal=json.loads((ROOT/"data/gear"/(key+".json")).read_text("utf8"))["reference_compression_m"]
        trim=vertices("outer axle return")
        for k,side in enumerate((-1,1),1):
            leg=legs[k]
            _,y,z=leg["axle"]
            radius=leg["wheel"]["radius"]
            rim=trim[side*trim[:,0]>0.]
            centre=rim[np.abs(rim[:,2]-z)<.04]
            clearance=rim[:,1].min()-(y+nominal-radius)
            gap=centre[:,1].min()-(y+nominal+radius)
            require(clearance>radius and .025<gap<.20,"main door hides the loaded tyre or leaves an oversized arch")
            def track(label):
                i,=[i for i,n in enumerate(nodes) if n["part"]==13+k and n["name"]==label]
                return np.asarray([row["matrices"][str(i)] for row in poses]).reshape(-1,4,3)
            arm,leaf=track("gear swing"),track("inner leaf")
            inverse=arm[:,:3].transpose(0,2,1)
            pin=np.einsum("ij,ijk->ik",leaf[:,3]-arm[:,3],inverse)
            turn=leaf[:,:3]@inverse
            require(np.max(np.ptp(pin,axis=0))<.0001 and np.max(np.ptp(turn,axis=0))>.04,
                    "crescent hinge drifted on the strut or failed to articulate")
            print(f"  main door {k} reference clearance {clearance:.4f} m, tyre crown gap {gap:.4f} m")
        winglet=vertices("tip")
        reveal=vertices("nose door reveal")
        require(np.ptp(reveal[:,0])>.84 and np.ptp(reveal[:,2])>2. and
                all(nodes[i]["part"]==1 for i,chain in enumerate(names) if "nose door reveal" in chain),
                "painted nose-door return must stay with the forward fuselage")
        outboard=json.loads((ROOT/"data/planforms.json").read_text("utf8"))[key]["ribs"][-1]
        for sign in (-1,1):
            joint=winglet[np.abs(winglet[:,0]*sign-outboard[0])<.001]
            require(len(joint)>8 and np.ptp(joint[:,1])>.95*outboard[4],
                    "winglet thickness collapses at the bend")
            require(abs(np.mean([joint[:,1].min(),joint[:,1].max()])-outboard[3])<.002,
                    "winglet base displaced from wing")
        cabin_windows=vertices("window frames",True)
        cockpit=vertices("flight deck glazing",True)
        glass=np.concatenate([cabin_windows,cockpit])
        require(np.ptp(glass[:,2])>28 and np.ptp(cabin_windows[:,0])>3.68,"missing glazing")
        require(sum(n["name"]=="crew member" for n in nodes)==2,"cockpit crew count")
        for side in "LR":
            # Each windshield is planar and has its own cutout. Reject a
            # return to curved hull glass even if the cockpit still exists.
            for n in range(1,4):
                pane=vertices(f"flat pane {side}{n}",True)
                singular=np.linalg.svd(pane-pane.mean(0),compute_uv=False)
                require(singular[1]>.18 and singular[2]<.001,"warped or collapsed flight deck pane")
        door=vertices("entry door surround")
        require(np.ptp(door[:,1])>1.79 and np.ptp(door[:,2])>27.,"small or missing entry doors")
        fan=vertices("front fan")
        aperture=vertices("fan cowl")
        require(np.ptp(fan[:,1])>1.44 and len(fan)>5000,"fan blades absent")
        require(aperture[:,1].min()>-2.66 and aperture[:,1].min()< -2.44,"incorrect nacelle clearance")
        deck=vertices("passenger cabin")
        # The first overhead bin previously protruded through the roof.
        require(np.max(abs(deck[(deck[:,2]<-13.) & (deck[:,1]>1.),0])) < .97,"forward stowage outside fuselage")

    if key not in ("F-5A","J-7G","B737-800","MiG-29A","F-15C","J-12"):
        return len(poses)
    v,t,meta=build_posed_scene(doc,frames,clean["matrices"])
    select=np.array([kind!="interior" and not nodes[i]["props"].get("inside_part") for i,_,kind,_ in meta])
    scene=EmbreeScene()
    triangles=TriangleMesh(scene,v,np.ascontiguousarray(t[select]))
    require(triangles is not None,"no ray scene")
    index=np.flatnonzero(select)
    def cast(points,axis):
        o=np.ascontiguousarray(points,np.float32)
        d=np.broadcast_to(axis,o.shape).astype(np.float32).copy()
        hits=scene.run(o,d,query="INTERSECT")
        return [meta[index[h]][0] if h>=0 else -1 for h in hits]

    if key=="J-12":
        rays=np.arange(80)*np.pi/40
        for z,y,direction,groups in [(-5.98,.032,1,("intake duct",)),(5.28,.062,-1,("jet pipe",))]:
            samples=[[r*np.cos(t),y+r*np.sin(t),z] for r in np.linspace(.14,.228,11) for t in rays]
            hits=cast(samples,[0,0,direction])
            require(all(i>=0 and any(group in names[i] for group in groups) for i in hits),
                    f"J-12 axial view obstruction at {z}")
    if key=="F-15C":
        for side in [-1,1]:
            # Keep both aft openings clear of sponsons and tail bearings.
            samples=[[side*.709+r*np.cos(t),-.004+r*np.sin(t),7.15]
                     for r in np.linspace(.026,.393,15) for t in np.arange(72)*np.pi/36]
            hits=cast(samples,[0,0,-1])
            require(all(i>=0 and "jet pipe" in names[i] for i in hits),"occluded Eagle exhaust")
            inlets=[[side*(1.083+x),y,-6.08] for x in np.linspace(-.207,.207,24) for y in np.linspace(-.26,.205,20)]
            hits=cast(inlets,[0,0,1])
            require(all(i>=0 and "intake duct" in names[i] for i in hits),"occluded Eagle inlet")
        sockets=vertices("tail socket")
        tail=vertices("stabilator")
        for s in (-1,1):
            require(np.max(s*sockets[:,0])>np.min(s*tail[tail[:,0]*s>0.,0]),"disconnected Eagle tailplane")
    if key=="MiG-29A":
        # Reject a shoulder, beam or cavity panel crossing a clear nozzle.
        # All these rays start aft of the petals and point into the duct.
        z,x,y=json.loads((ROOT/"data/fleet.json").read_text("utf8"))[key]["engine_offsets_m"]
        for side in [-1,1]:
            rings=np.linspace(.024,.336,18)
            a=np.arange(96)*(np.pi/48)
            points=[[side*x+r*np.cos(t),y+r*np.sin(t),z+1.0] for r in rings for t in a]
            hits=cast(points,[0,0,-1])
            bad=[i for i in hits if i<0 or "jet pipe" not in names[i]]
            require(not bad,f"{side} blocked exhaust section, {len(bad)} rays")
            saddle=vertices("fin saddle")
            contact=saddle[(saddle[:,0]*side>0)&(saddle[:,2]>4.85)&(saddle[:,2]<5.09)]
            require(len(contact)>0 and np.min(contact[:,1])<0.<np.max(contact[:,1]),"fin root not enclosed")
    if key=="F-5A":
        for side in [-1,1]:
            points=[[side*(.686+x),y-.05,-2.44] for x in np.arange(-.118,.119,.004)
                    for y in np.arange(-.161,.166,.004) if (x/.12)**2+(y/.16)**2<1]
            hits=cast(points,[0,0,1])
            bad=[i for i in hits if i<0 or not ("duct" in names[i] or "front fan" in names[i])]
            require(not bad,f"intake side {side}: {len(bad)} rays cross unexpected geometry {set(bad)}")
    if key=="J-7G":
        a=np.arange(192)*(np.pi/96)
        hits=cast(np.column_stack([np.cos(a)*.378,.087+np.sin(a)*.378,np.full_like(a,6.8)]),[0,0,-1])
        require(all(i>=0 and "tailpipe socket" in names[i] for i in hits),"holes in exhaust attachment ring")
        for sign in [-1.,1.]:
            sites=[[sign*.75,y,z] for z,y in [(2.66,-.70),(2.95,-.83),(3.74,-.72),(5.03,-.515)]]
            hits=cast(sites,[-sign,0,0])
            require(all(i>=0 and "ventral keel" in names[i] for i in hits),"missing ventral panel")
            hits=cast([[sign*.75,-.839,z] for z in [2.21,4.4,5.12]],[-sign,0,0])
            require(all(i<0 or "ventral keel" not in names[i] for i in hits),"fin fills trailing clearance")
    if key=="B737-800":
        for side in [-1,1]:
            # The NG leaves the wheels exposed on the underside, but a
            # side view should meet the outboard return before the tyre.
            angles=np.arange(36)*np.pi/18
            wheels=cast([[side*(1.10+.34*np.cos(a)),-3.2,1.872+.34*np.sin(a)]
                         for a in angles],[0,1,0])
            require(all(i>=0 and "hub" in names[i] for i in wheels),"main wheel hidden by a false belly cover")
            lateral=cast([[side*3.36,y,z] for z in np.linspace(1.45,2.29,23)
                          for y in np.linspace(-2.071,-1.97,6)],[-side,0,0])
            require(all(i>=0 and "wheel" not in names[i] for i in lateral),"main tyre projects beyond the side return")
            hits=cast([[side*x,-3.3,z] for x in np.arange(2.1,2.81,.013)
                       for z in np.arange(1.3,2.43,.013)],[0,1,0])
            require(all(i>=0 and ("hinged door" in names[i] or "door plate" in names[i])
                        for i in hits),"missing wing door or exposed strut through closed door")
    return len(poses)


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    from verify_fleet import FLEET
    cli.add_argument("models",nargs="*",default=FLEET)
    failures=[]
    for key in cli.parse_args().models:
        try:
            print(key,check(key),"samples checked")
        except (ValueError,KeyError,OSError) as err:
            print("FAIL",key,err)
            failures.append(key)
    raise SystemExit(int(bool(failures)))
