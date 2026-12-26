# SPDX-License-Identifier: GPL-3.0-or-later
extends Camera3D
const GEO=preload("res://geo.gd")
const NAMES:=["座舱","尾随","环视","飞越","仪表"]
var view:=0
var azimuth:=0.
var elevation:=-.168
var fov_target:=64.
var distance:=17.6
var baseline_fov:=64.
var current_focus:=-1
var receiver_velocity:=Vector3.ZERO
var station:Array=[]
var seat_basis:=Basis.IDENTITY
var optics_origin:=Vector3.ZERO
var dynamic:=true
var vignetting:=0.
var last_lag:=Vector3.ZERO
var force_sync:=true
var smooth_head:=Vector2.ZERO
var mount_displacement:=Vector3.ZERO
var time:=0.
var transported:=Basis.IDENTITY
var chase_bank:=0.
var locked_to_airframe:=false
var orbit_heading:=0.
var head_offset:=Vector3.ZERO
var seat_adjust:=0.
var pan_head:=false

func _ready() -> void:
    near=.029
    far=421000.
    keep_aspect=Camera3D.KEEP_HEIGHT
    current=true

func switch(index:int) -> void:
    view=clampi(index,0,4)
    force_sync=true
    current_focus=-1
    recenter()

func inside() -> bool:
    return view==0 or view==4

func recenter() -> void:
    station=[]
    head_offset=Vector3.ZERO
    force_sync=true
    distance=20.
    azimuth=0.
    match view:
        0: elevation=-.186; fov_target=baseline_fov
        1: elevation=-.167; fov_target=49.;distance=15.9
        2: elevation=-.211;azimuth=-2.31;fov_target=37.;distance=20.4
        3: elevation=0.;fov_target=31.
        4: elevation=-.56;fov_target=48.
    smooth_head=Vector2(azimuth,elevation)

func pan(v:Vector2) -> void:
    if view==3:return
    if pan_head and inside():
        head_offset.x=clampf(head_offset.x+v.x*.00056,-.186,.186)
        head_offset.y=clampf(head_offset.y-v.y*.00056,-.129,.117)
        return
    var k:=fov_target*.000047
    azimuth-=v.x*k
    elevation=clampf(elevation-v.y*k,-1.474,1.422)
    if inside():
        azimuth=clampf(azimuth,-2.599,2.599)

func zoom(sign_:float) -> void:
    if view in [1,2]:
        distance=clampf(distance*pow(1.123,sign_),6.58,248.)
    else:
        fov_target=clampf(fov_target*pow(1.074,sign_),17.,99.)

func transport(body:Basis,dt:float,sync:bool)->Basis:
    var forward:=-body.z
    if sync:
        var hint:=Vector3.UP if absf(forward.y)<.989 else body.y
        transported=Basis.looking_at(forward,hint)
    else:
        # Parallel transport the previous up vector. Never interpolate
        # directly between world level and an antipodal inverted attitude.
        var rotation_:Quaternion=Quaternion(-transported.z,forward)
        transported=(Basis(rotation_)*transported).orthonormalized()
        var horizon:=Vector3.UP.slide(forward)
        if horizon.length_squared()>.0001:
            var angle:=transported.y.signed_angle_to(horizon.normalized(),forward)
            var settle:=smoothstep(.067,.574,horizon.length())
            var speed:=1.13*dt*settle
            var turn:=clampf(angle*(1.-exp(-dt*4.2)),-speed,speed)
            transported=Basis(forward,turn)*transported
    # A smooth periodic coupling returns to level through inverted flight,
    # continuously across +/-pi and any number of complete rolls.
    var bank:=forward.dot(transported.y.cross(body.y))*.417
    chase_bank=bank if sync else lerpf(chase_bank,bank,1.-exp(-dt*6.14))
    return body if locked_to_airframe else Basis(forward,chase_bank)*transported

func _vibration(state:Dictionary,pose:Dictionary,dt:float) -> Vector3:
    if not dynamic:return Vector3.ZERO
    var speed:=float(state.cas)
    var engine:=float(state.engines[0].n2)*.01
    var roll_speed:=float(state.tas) if state.wow else 0.
    var high:=smoothstep(9.,23.,absf(float(state.alpha)))*smoothstep(40.,124.,speed)
    var road:=smoothstep(1.,48.,roll_speed)
    var t:=float(state.time)
    var size_:=.00018*engine+.0023*high+.00047*float(pose.surfaces[5])+.00129*road
    var wobble:=Vector3(sin(t*43.21)+.4*sin(t*103.6),cos(t*72.44)+.53*sin(t*31.556),sin(t*87.1))*.66
    var effect:=clampf(state.nz-1.,-4.,10.)
    var settle:=Vector3(float(state.beta)*-.00048,-effect*.0031,-effect*.00183)
    mount_displacement=mount_displacement.lerp(settle,1.-exp(-dt*8.6))
    return mount_displacement+wobble*size_

func place(geo:GEO,focus:Node3D,state:Dictionary,own:Dictionary,dt:float,forced:=false) -> void:
    var sync:bool=force_sync or forced
    force_sync=false
    time=state.time
    fov=lerpf(fov,fov_target,1.-exp(-dt*16.)) if not sync else fov_target
    var a:=Vector2(azimuth,elevation)
    smooth_head=smooth_head.lerp(a,1.-exp(-dt*24.)) if not sync else a
    var rotation_:=Basis.from_euler(Vector3(smooth_head.y,smooth_head.x,0.))
    var velocity:=Vector3(own.velocity[0],own.velocity[1],own.velocity[2])
    receiver_velocity=velocity
    var forward:Vector3=-focus.basis.z
    var target:=focus.position+forward*1.08
    seat_basis=focus.basis
    focus.inside(inside())
    if inside():
        var eye:Vector3=focus.eye
        optics_origin=focus.position+focus.basis*eye
        var offset:=Vector3(.124*sin(-smooth_head.x),.0,.071-absf(smooth_head.x)*.019)
        if view==4:
            offset=Vector3(0.,-.062,-.038)
        position=optics_origin+focus.basis*(offset+head_offset+Vector3.UP*seat_adjust+_vibration(state,own,dt))
        basis=focus.basis*rotation_
        near=.019
    elif view==3:
        var aim:=velocity.normalized() if velocity.length()>10. else forward
        var observer:=geo.local(station) if not station.is_empty() else Vector3.ZERO
        if station.is_empty() or (observer.dot(aim)<0. and observer.length()>1230.):
            var lead:=clampf(velocity.length()*3.37,240.,1490.)
            var right:=aim.cross(Vector3.UP).normalized()
            observer=aim*lead+right*58.
            observer.y=clampf(observer.y-32.,-maxf(0.,float(state.agl)-5.),620.)
            station=geo.geo(observer)
        position=observer
        look_at(target,Vector3.UP if absf(aim.y)<.97 else Vector3.FORWARD)
        receiver_velocity=Vector3.ZERO
        near=.23
    else:
        near=.107
        if sync:
            orbit_heading=-deg_to_rad(float(own.angles[2]))
        var orbit:=Basis(Vector3.UP,orbit_heading) if view==2 else transport(focus.basis,dt,sync)
        var behind:=(orbit*rotation_).z*distance
        if sync:
            last_lag=behind
        else:
            last_lag=last_lag.lerp(behind,1.-exp(-dt*(10.84 if view==1 else 21.)))
        var relative:=last_lag.normalized()*distance
        position=target+relative
        var lowest:float=-state.agl+1.36
        if position.y<lowest:
            position.y=lowest
        var vertical:Vector3=(orbit*rotation_).y if view==1 else Vector3.UP
        look_at(target+Vector3.UP*(.76 if view==1 else 0.),vertical)
