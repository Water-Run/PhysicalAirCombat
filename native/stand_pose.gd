# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Place a supported aircraft from the native contact datum. The hangar
## keeps the aircraft at zero and moves the plane beneath it. A runway
## stays fixed and receives the corresponding aircraft translation.

static func at_site(frame:Dictionary,preview_point:Array,preview_ground:float,preview_heading:float)->void:
    # Preserve a parked stand's loaded datum and stance. Never add that
    # datum back into the stored geographic point on subsequent frames.
    frame.own.position=preview_point.duplicate()
    if frame.own.get("parkedSupport",false):
        frame.own.position[2]=preview_ground+float(frame.state.agl)
        frame.own.angles[2]=preview_heading
    else:
        frame.own.angles=[0.,0.,preview_heading]
        frame.state.agl=maxf(0.,preview_point[2]-preview_ground)
    frame.state.heading=preview_heading
    frame.state.altitude=frame.own.position[2]

static func in_bay(frame:Dictionary,parked:bool,rig:Node3D,platform:Node3D,height_m:float)->void:
    # Body height and pitch are a pair. Auxiliary wheels can remain
    # clear of the floor without raising the entire aircraft.
    var loaded:bool=parked and frame.get("own",{}).get("parkedSupport",false)
    platform.position.y=-float(frame.state.agl) if loaded else -height_m
    if is_instance_valid(rig):
        rig.rotation.x=deg_to_rad(float(frame.own.angles[1])) if loaded else 0.
