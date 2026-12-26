# SPDX-License-Identifier: GPL-3.0-or-later
extends Camera3D
const GEO=preload("res://geo.gd")
const NAMES:=["座舱","尾随","环视","飞越","仪表","电影","翼尖","地面长焦","伴飞"]
const SHORTCUTS:=["F1","F2","F3","F4","F5","F7","Shift+F2","Shift+F4","Shift+F3"]
var atlas:RefCounted
var shot:=0
var shot_clock:=0.
var path_basis:=Basis.IDENTITY
var previous_eye:=Vector3.ZERO
var last_mount:=Vector3.ZERO
var finish_target:=Vector3.ZERO
var received_last:=Vector3.ZERO
var accident:=false
var accident_target:=Vector3.ZERO
var home_orbit:=Vector3.ZERO
var lens_zoom:=1.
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
    accident=false
    view=clampi(index,0,NAMES.size()-1)
    shot=0
    shot_clock=0.
    force_sync=true
    current_focus=-1
    recenter()

func inside() -> bool:
    return view==0 or view==4

func recenter() -> void:
    if accident:
        azimuth=home_orbit.x
        elevation=home_orbit.y
        distance=home_orbit.z
        lens_zoom=1.
        fov_target=53.
        return
    lens_zoom=1.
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
        5: elevation=0.;fov_target=35.;distance=25.
        6: elevation=0.;fov_target=72.;distance=1.
        7: elevation=0.;fov_target=19.;distance=180.
        8: elevation=0.;fov_target=33.;distance=25.
    smooth_head=Vector2(azimuth,elevation)

func pan(v:Vector2) -> void:
    if accident:
        azimuth-=v.x*.0046
        elevation=clampf(elevation+v.y*.0046,-1.53,1.53)
        return
    if view in [3,7]:return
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
    if accident or view in [1,2,8]:
        var minimum:=2.6 if accident else 9.15
        var factor:=pow(1.164,sign_)
        var combined:=clampf(distance*lens_zoom*factor,.289,17640.)
        distance=clampf(combined,minimum,17640.)
        lens_zoom=combined/distance
    else:
        fov_target=clampf(fov_target*pow(1.104,sign_),2.,118.)

func fix_site(eye:Vector3,impact:Vector3)->void:
    accident=true
    accident_target=impact
    var offset:=eye-impact
    home_orbit=Vector3(atan2(offset.x,offset.z),asin(offset.normalized().y),offset.length())
    receiver_velocity=Vector3.ZERO
    recenter()

func inspect_site(geo:GEO,agl:float)->void:
    var arm:=Vector3(sin(azimuth)*cos(elevation),sin(elevation),cos(azimuth)*cos(elevation))
    position=accident_target+arm*distance
    position.y=maxf(position.y,_floor(geo,position,agl)+.693)
    _frame(accident_target,Vector3.UP)
    fov=rad_to_deg(2.*atan(tan(deg_to_rad(53.*.5))*lens_zoom))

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

func next_shot()->void:
    if view!=5:return
    shot=(shot+1)%5
    shot_clock=0.
    station=[]
    force_sync=true

func _floor(geo:GEO,point:Vector3,agl:float)->float:
    if not is_instance_valid(atlas):return -agl
    var location:=geo.geo(point)
    return float(atlas.elevation(location[0],location[1]))-geo.alt

func _frame(target:Vector3,up:Vector3)->void:
    var dir:=target-position
    if dir.length_squared()<.0001:return
    dir=dir.normalized()
    if absf(dir.dot(up))>.997:
        up=basis.y.slide(dir).normalized()
        if up.length_squared()<.1:up=Vector3.RIGHT if absf(dir.x)<.98 else Vector3.BACK
    basis=Basis.looking_at(dir,up)

func _cinema(geo:GEO,focus:Node3D,state:Dictionary,velocity:Vector3,dt:float,sync:bool)->void:
    var course:Vector3=-focus.basis.z if velocity.length()<15. else velocity.normalized()
    var normal:=Vector3.UP if absf(course.y)<.98 else focus.basis.y
    var direction:=Basis.looking_at(course,normal)
    path_basis=direction if sync else path_basis.slerp(direction,1.-exp(-dt*3.1)).orthonormalized()
    var forward:Vector3=-path_basis.z
    var side:Vector3=path_basis.x
    var up:Vector3=path_basis.y
    var width:=10.
    var length_:=15.
    if focus.get("asset")!=null:
        var bounds:Array=focus.asset.get_meta("extent",[])
        if bounds.size()==2:
            width=maxf(4.,float(bounds[1][0]-bounds[0][0]))
            length_=maxf(6.,float(bounds[1][2]-bounds[0][2]))
    var size_:=maxf(width,length_)
    var target:Vector3=focus.position+forward*(length_*.078)
    var receiver:=target
    var wanted:=fov_target
    var terrain:float=state.agl
    near=.053
    var steady:=false
    if view==5:
        shot_clock+=dt
        var duration:float=[7.35,6.72,7.86,6.82,6.3][shot]
        if shot_clock>=duration:
            next_shot()
            sync=true
        var u:=smoothstep(0.,1.,shot_clock/duration)
        var scale_:=clampf(fov_target/35.,.537,2.4)
        var offset:=Vector3.ZERO
        match shot:
            0:
                # Front-quarter camera car crossing into a side profile.
                offset=Vector3(-1.47+.21*u,.127+.217*u,-1.23+1.44*u)
                wanted=lerpf(27.,31.,u)
            1:
                offset=Vector3(1.37-.71*u,.08+.58*u,1.21+.34*u)
                wanted=30.
            2:
                var phase:=u*1.978-.82
                offset=Vector3(sin(phase)*.934,1.34,cos(phase)*1.1)
                wanted=34.
            3:
                offset=Vector3(1.33+.68*u,-.195+.179*u,-.47-.81*u)
                wanted=lerpf(29.,20.,u)
            4:
                offset=Vector3(-.291-.142*u,.16+.087*u,.981+1.66*u)
                wanted=lerpf(37.,19.,u)
        # Camera tracks are expressed relative to the flight path. The
        # actual aircraft roll, including a damaged spiral, stays visible.
        receiver=target+path_basis*(Basis(Vector3.UP,azimuth)*Basis(Vector3.RIGHT,elevation)*offset)*size_
        target+=forward*(.038*size_)
        wanted*=scale_
        up=up.lerp(focus.basis.y,.069).normalized()
    elif view==6:
        var wing_side:float=-1. if float(state.roll)>88. and sync else 1.
        if sync:last_mount=Vector3(wing_side*(width*.49+.26),.52,length_*.152)
        receiver=focus.position+focus.basis*last_mount
        target=focus.position+focus.basis*Vector3(0.,.38,-length_*.164)
        up=focus.basis.y
    elif view in [3,7]:
        near=.27
        steady=true
        var observer:=geo.local(station) if not station.is_empty() else Vector3.ZERO
        var passed:=(observer-target).dot(course)<0.
        if station.is_empty() or (passed and observer.distance_to(target)>maxf(1460.,terrain*1.46)):
            var lead:=clampf(velocity.length()*(4.5 if view==7 else 3.09),143.,1470.)
            observer=target+course*lead+side*(125. if view==7 else maxf(38.,width*2.73))
            var limit:=_floor(geo,observer,terrain)
            observer.y=limit+5.1 if view==7 else maxf(limit+7.3,target.y-34.)
            station=geo.geo(observer)
            sync=true
        receiver=observer
        up=Vector3.UP
        var dist:=maxf(1.,receiver.distance_to(target))
        var base:=19. if view==7 else 31.
        wanted=clampf(rad_to_deg(2.*atan(size_*.78/dist))*fov_target/base,
            .86 if view==7 else 3.64,34. if view==7 else 49.)
    else:
        var direction_:=(Basis(Vector3.UP,azimuth)*Basis(Vector3.RIGHT,elevation)*Vector3(-1.,.072,.14)).normalized()
        receiver=target+path_basis*direction_*distance*size_/15.6
    var floor_y:=_floor(geo,receiver,terrain)+.87
    receiver.y=maxf(receiver.y,floor_y)
    var receiver_local:=receiver-focus.position
    if sync or dt<.00001:
        last_lag=receiver_local
        finish_target=target-focus.position
        received_last=velocity
    var direct:=steady or view==6
    last_lag=receiver_local if direct else last_lag.lerp(receiver_local,1.-exp(-dt*11.84))
    position=focus.position+last_lag
    position.y=maxf(position.y,floor_y)
    var tracking:=target-focus.position
    finish_target=tracking if direct else finish_target.lerp(tracking,1.-exp(-dt*15.))
    _frame(focus.position+finish_target,up)
    if view==6:basis=basis*Basis.from_euler(Vector3(smooth_head.y,smooth_head.x,0.))
    fov=clampf(wanted*(lens_zoom if view==8 else 1.),.82,115.)
    if steady:receiver_velocity=Vector3.ZERO
    elif not sync and dt>.00001:
        var shift:=(last_lag-previous_eye)/dt
        received_last=received_last.lerp(velocity+shift.limit_length(198.),1.-exp(-dt*19.3))
        receiver_velocity=received_last
    previous_eye=last_lag

func place(geo:GEO,focus:Node3D,state:Dictionary,own:Dictionary,dt:float,forced:=false) -> void:
    var sync:bool=force_sync or forced
    force_sync=false
    time=state.time
    var goal:=rad_to_deg(2.*atan(tan(deg_to_rad(fov_target*.5))*lens_zoom)) if view in [1,2] else fov_target
    fov=lerpf(fov,goal,1.-exp(-dt*16.)) if not sync else goal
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
    elif view==3 or view>=5:
        _cinema(geo,focus,state,velocity,dt,sync)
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
        var lowest:float=_floor(geo,position,state.agl)+1.17
        if position.y<lowest:
            position.y=lowest
        var vertical:Vector3=(orbit*rotation_).y if view==1 else Vector3.UP
        look_at(target+Vector3.UP*(.76 if view==1 else 0.),vertical)
