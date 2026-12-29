# SPDX-License-Identifier: GPL-3.0-or-later
extends Camera3D
const GEO=preload("res://geo.gd")
const NAMES:=["座舱","尾随","环视","飞越","仪表","电影","翼尖","地面长焦","伴飞","俯瞰","塔台","机腹"]
const SHORTCUTS:=["F1","F3","F2","F4","F5","F7","F6","F8","F9","F10","F11","F12"]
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
var composition:=Vector2.ZERO
var preview_area:=Rect2()
var preview_corner:=Vector2.ZERO
var fitted_corner:=Vector2.ZERO
var fitted_area:=Rect2()
var runway:Dictionary={}
var view:=0
var azimuth:=0.
var elevation:=-.168
var fov_target:=64.
var distance:=17.6
var baseline_fov:=64.
var current_focus:=-1
var safe_distance:=9.15
var fit_viewport:=Vector2.ZERO
var fit_reference:=0.
var trial_lead:=Vector3.ZERO
var fit_center:=Vector3.ZERO
var fit_fov:=0.
var fit_view:=-1
var receiver_velocity:=Vector3.ZERO
var station:Array=[]
var seat_basis:=Basis.IDENTITY
var optics_origin:=Vector3.ZERO
var crew_yaw:=0.
var crew_offset:=Vector3.ZERO:
    set(value):
        crew_offset=value
        if value.is_zero_approx():crew_yaw=0.
var pilot_pitch:=-.186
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
    cull_mask&=~preload("res://mirrors.gd").REFLECTION_ONLY
    near=.029
    far=421000.
    keep_aspect=Camera3D.KEEP_HEIGHT
    current=true

func switch(index:int) -> void:
    accident=false
    composition=Vector2.ZERO
    preview_area=Rect2()
    preview_corner=Vector2.ZERO
    h_offset=0.
    v_offset=0.
    view=clampi(index,0,NAMES.size()-1)
    shot=0
    shot_clock=0.
    force_sync=true
    current_focus=-1
    recenter()

# Open a three-quarter view into the approaching side. Use only the
# recorded initial velocity, then leave normal orbit and zoom controls free.
func frame_trial(packet:Dictionary)->void:
    var own:Dictionary=packet.own
    var v:Array=own.velocity
    var initial:Vector3
    if packet.objects.size()>0:
        var axis:Array=packet.objects[0].get("axis",[])
        if axis.size()!=3:return
        initial=-Vector3(axis[0],axis[1],axis[2])
    elif packet.peers.size()>0:
        var b:Array=packet.peers[0].velocity
        initial=Vector3(v[0]-b[0],v[1]-b[1],v[2]-b[2]).normalized()
    else:return
    if not packet.objects.is_empty():
        # Fixed lead space is independent of the eventual contact or miss.
        trial_lead=initial.normalized()
    var approach:=initial.rotated(Vector3.UP,deg_to_rad(own.angles[2]))
    var lateral:=approach.cross(Vector3.UP).normalized()
    if lateral.length_squared()<.01:lateral=Vector3.RIGHT
    var eye:=(approach*.49+lateral*.84+Vector3.UP*(-.51 if approach.y<-.23 else .56)).normalized()
    azimuth=atan2(eye.x,eye.z)
    elevation=-asin(clampf(eye.y,-.999,.999))
    force_sync=true

func inside() -> bool:
    return view==0 or view==4

func recenter() -> void:
    trial_lead=Vector3.ZERO
    if accident:
        azimuth=home_orbit.x
        elevation=home_orbit.y
        distance=home_orbit.z
        lens_zoom=1.
        fov_target=53.
        return
    lens_zoom=1.
    current_focus=-1
    safe_distance=9.15
    fit_reference=0.
    fit_center=Vector3.ZERO
    station=[]
    head_offset=Vector3.ZERO
    force_sync=true
    distance=20.
    azimuth=0.
    match view:
        0: elevation=pilot_pitch; fov_target=baseline_fov
        1: elevation=-.167; fov_target=49.;distance=15.9
        2: elevation=-.211;azimuth=-2.31;fov_target=37.;distance=20.4
        3: elevation=0.;fov_target=31.
        4: elevation=-.56;fov_target=48.
        5: elevation=0.;fov_target=35.;distance=25.
        6: elevation=0.;fov_target=72.;distance=1.
        7: elevation=0.;fov_target=19.;distance=180.
        8: elevation=0.;fov_target=33.;distance=25.
        9: elevation=-1.491;fov_target=38.;distance=75.
        10: elevation=0.;fov_target=16.;distance=420.
        11: elevation=0.;fov_target=76.;distance=1.
    smooth_head=Vector2(azimuth,elevation)

func pan(v:Vector2) -> void:
    trial_lead=Vector3.ZERO
    if accident:
        azimuth-=v.x*.0046
        elevation=clampf(elevation+v.y*.0046,-1.53,1.53)
        return
    if view in [3,7,10]:return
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
    trial_lead=Vector3.ZERO
    if accident or view in [1,2,8,9]:
        var minimum:=2.6 if accident else safe_distance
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
    _clearance(geo,accident_target,agl)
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
    var roll_speed:=Vector2(pose.velocity[0],pose.velocity[2]).length() if state.wow else 0.
    var high:=smoothstep(9.,23.,absf(float(state.alpha)))*smoothstep(40.,124.,speed)
    var road:=smoothstep(1.,48.,roll_speed)
    var t:=float(state.time)
    var size_:=.00018*engine+.0023*high+.00047*float(pose.surfaces[5])+.00129*road
    var wobble:=Vector3(sin(t*43.21)+.4*sin(t*103.6),cos(t*72.44)+.53*sin(t*31.556),sin(t*87.1))*.66
    var effect:=clampf(state.nz-1.,-4.,10.)
    var yaw_load:=float(state.get("indicated",{}).get("beta",state.beta))*smoothstep(50.,240.,float(state.qbar))
    var settle:=Vector3(yaw_load*-.00048,-effect*.0031,-effect*.00183)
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
    var level:=maxf(0.,float(atlas.elevation(location[0],location[1])))
    if not runway.is_empty():
        var origin:=geo.delta(runway.lat,runway.lon,runway.alt,false)
        var axis:=GEO.bearing(runway.heading)
        var rel:=point-origin
        var along:=rel.dot(axis)
        if along> -176. and along<runway.length+176. and absf(rel.dot(axis.cross(Vector3.UP)))<319.:
            level=maxf(level,float(runway.alt)+.29)
    return level-geo.alt

func _clearance(geo:GEO,target:Vector3,agl:float)->void:
    # Enforce clearance at the rendered eye after the spring and orbit,
    # including the coarser terrain triangles at long camera distances.
    var horizontal:=Vector2(position.x-target.x,position.z-target.z).length()
    var margin:=clampf(1.4+horizontal*.0026,1.4,60.)
    var pitch:=clampf(7.+horizontal*.0117,7.,196.)
    var floor_y:=_floor(geo,position,agl)
    if position.y<floor_y+margin+pitch*2.2:
        for corner in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
            floor_y=maxf(floor_y,_floor(geo,position+corner*pitch,agl))
    position.y=maxf(position.y,floor_y+margin)
    var length_:=(position-target).length()
    if length_<35.:return
    var count:=clampi(ceili(length_/71.),4,92)
    for i in range(1,count):
        var u:=i/float(count)
        var point:=target.lerp(position,u)
        var lift:=_floor(geo,point,agl)+minf(margin,1.43+u*3.7)-point.y
        if lift>0.:position.y+=minf(lift/maxf(u,.04),length_*.65)

func compose()->void:
    if composition==Vector2.ZERO or inside():return
    # Reframe with the optical axis, never by moving the physical eye down
    # after its terrain test. Keeps the subject in frame at telephoto zoom.
    var window:=get_viewport().get_visible_rect().size
    var scale_:=tan(deg_to_rad(fov*.5))
    var desired:=Vector3(composition.x*window.x*scale_/window.y,composition.y*scale_,-1.).normalized()
    basis=(basis*Basis(Quaternion(desired,Vector3.FORWARD))).orthonormalized()

func _frame(target:Vector3,up:Vector3)->void:
    var dir:=target-position
    if dir.length_squared()<.0001:return
    dir=dir.normalized()
    if absf(dir.dot(up))>.997:
        up=basis.y.slide(dir).normalized()
        if up.length_squared()<.1:up=Vector3.RIGHT if absf(dir.x)<.98 else Vector3.BACK
    basis=Basis.looking_at(dir,up)

func _fit_subject(focus:Node3D,direction:Vector3,vertical:Vector3)->void:
    # Project the actual aircraft points onto both sides of the frustum.
    # Refit on a new subject or aspect ratio only, never fight hand zoom.
    var window:=get_viewport().get_visible_rect().size
    if focus.get("asset")==null or window.y<=0.:return
    if current_focus==focus.get_instance_id() and fit_viewport==window and fitted_area==preview_area and fitted_corner==preview_corner and view==fit_view and is_equal_approx(fit_fov,fov_target):return
    var points:PackedVector3Array=focus.framing_points
    if points.is_empty():return
    var factor:=distance*lens_zoom/fit_reference if fit_reference>0. else (1.53 if trial_lead!=Vector3.ZERO else 1.)
    current_focus=focus.get_instance_id()
    fit_viewport=window
    fitted_area=preview_area
    fitted_corner=preview_corner
    fit_view=view
    fit_fov=fov_target
    fit_center=focus.framing_center
    safe_distance=maxf(1.,float(focus.framing_radius)+.35)
    var height:=tan(deg_to_rad(fov_target*.5))*.68
    var width:=height*window.x/window.y
    var up:=vertical
    if absf(direction.dot(up))>.998:up=Vector3.FORWARD if absf(direction.z)<.99 else Vector3.RIGHT
    var local:=Basis.looking_at(-direction,up).inverse()*focus.basis
    var radius:=safe_distance
    if preview_area.has_area() and composition!=Vector2.ZERO:
        # compose() shifts the optical axis to leave room for the flight
        # plan. Transform each real framing point into that same frustum
        # and solve for the distance at which all four UI margins are met.
        var half_fov:=Vector2(window.x/window.y,1.)*tan(deg_to_rad(fov_target*.5))
        var axis:=Vector3(composition.x*half_fov.x,composition.y*half_fov.y,-1.).normalized()
        var rotated:=Basis(Quaternion(axis,Vector3.FORWARD)).inverse()*local
        var low:=(Vector2(preview_area.position.x,window.y-preview_area.end.y)*2./window-Vector2.ONE)*half_fov
        var high:=(Vector2(preview_area.end.x,window.y-preview_area.position.y)*2./window-Vector2.ONE)*half_fov
        var left:=maxf(.001,axis.x+low.x*axis.z)
        var right:=maxf(.001,-axis.x-high.x*axis.z)
        var bottom:=maxf(.001,axis.y+low.y*axis.z)
        var top:=maxf(.001,-axis.y-high.y*axis.z)
        # Let the target follow the projected centre rather than assuming
        # the 3D bounding box is also the centre of the screen silhouette.
        # Balance the opposing frustum planes along each axis to use all
        # available space while keeping the real nose and wing tips inside.
        # The itinerary is a short banner in the upper left. Compare a
        # flat and a sloping supporting line through its lower-right
        # corner so a high tail can use the free sky to its right.
        var corner:=(Vector2(preview_corner.x,window.y-preview_corner.y)*2./window-Vector2.ONE)*half_fov
        const SLOPE:=.21
        var cap:=Vector2(corner.y,corner.y-SLOPE*corner.x)
        var upper:=Vector2(-INF,-INF)
        var near_side:=Vector2(-INF,-INF)
        var far_side:=Vector2(-INF,-INF)
        for point in points:
            var p:=rotated*(point-fit_center)
            var plane:=Vector2(p.x,p.y)
            near_side=near_side.max(-plane-low*p.z)
            far_side=far_side.max(plane+high*p.z)
            if preview_corner!=Vector2.ZERO:upper=upper.max(Vector2(p.y,p.y-SLOPE*p.x)+cap*p.z)
        var fit:=(near_side+far_side)/Vector2(left+right,bottom+top)
        var offset:=Vector2(left,bottom)*fit-near_side
        radius=maxf(radius,maxf(fit.x,fit.y))
        if preview_corner!=Vector2.ZERO:
            var gain:=Vector2(-axis.y,-axis.y+SLOPE*axis.x)-cap*axis.z
            upper.y+=SLOPE*offset.x
            var demand:=(upper+Vector2.ONE*near_side.y)/(gain+Vector2.ONE*bottom)
            radius=maxf(radius,minf(demand.x,demand.y))
            var lift:=upper-gain*radius
            offset.y=maxf(offset.y,minf(lift.x,lift.y))
        fit_center+=rotated.inverse()*Vector3(offset.x,offset.y,0.)
    else:
        for point in points:
            var p:=local*(point-fit_center)
            radius=maxf(radius,p.z+maxf(absf(p.x)/width,absf(p.y)/height))
    fit_reference=radius
    var desired:=clampf(fit_reference*factor,.289,17640.)
    distance=maxf(desired,safe_distance)
    lens_zoom=desired/distance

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
    else:
        width=.6
        length_=3.25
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
    elif view==9:
        var h:=clampf(elevation,-1.569,-.27)
        var line:=(Basis(Vector3.UP,azimuth)*Basis(Vector3.RIGHT,h)).z
        up=Vector3.FORWARD
        _fit_subject(focus,line,up)
        target=focus.position+focus.basis*fit_center
        receiver=target+line*distance
        wanted=fov_target*lens_zoom
    elif view==10 and not runway.is_empty():
        steady=true
        receiver=geo.local(GEO.field_location(runway,runway.length*.5,220.,31.1))
        up=Vector3.UP
        var range_:=maxf(1.,receiver.distance_to(target))
        wanted=clampf(rad_to_deg(2.*atan(size_*1.31/range_))*fov_target/16.,.403,65.)
    elif view==11:
        receiver=focus.position+focus.basis*Vector3(0.,-size_*.106,-size_*.108)
        target=receiver+focus.basis*Vector3(0.,-.467,1.)*size_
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
        var line:=path_basis*direction_
        _fit_subject(focus,line,up)
        if focus.get("asset")!=null:target=focus.position+focus.basis*fit_center
        receiver=target+line*distance
    var floor_y:=_floor(geo,receiver,terrain)+.87
    receiver.y=maxf(receiver.y,floor_y)
    var receiver_local:=receiver-focus.position
    if sync or dt<.00001:
        last_lag=receiver_local
        finish_target=target-focus.position
        received_last=velocity
    var direct:=steady or view in [6,9,11]
    last_lag=receiver_local if direct else last_lag.lerp(receiver_local,1.-exp(-dt*11.84))
    position=focus.position+last_lag
    _clearance(geo,target,terrain)
    var tracking:=target-focus.position
    finish_target=tracking if direct else finish_target.lerp(tracking,1.-exp(-dt*15.))
    _frame(focus.position+finish_target,up)
    if view in [6,11]:basis=basis*Basis.from_euler(Vector3(smooth_head.y,smooth_head.x,0.))
    fov=clampf(wanted*(lens_zoom if view==8 else 1.),.82,115.)
    if steady:receiver_velocity=Vector3.ZERO
    elif not sync and dt>.00001:
        var shift:=(last_lag-previous_eye)/dt
        received_last=received_last.lerp(velocity+shift.limit_length(198.),1.-exp(-dt*19.3))
        receiver_velocity=received_last
    previous_eye=last_lag

func place(geo:GEO,focus:Node3D,state:Dictionary,own:Dictionary,dt:float,forced:=false,wall:float=-1.) -> void:
    # User-controlled orbit, zoom and head tracking follow display time.
    # Body attitude, vibration and cinema shots still use simulation time.
    var elapsed:=dt if wall<0. else clampf(wall,0.,.1)
    var sync:bool=force_sync or forced
    force_sync=false
    time=state.time
    var goal:=rad_to_deg(2.*atan(tan(deg_to_rad(fov_target*.5))*lens_zoom)) if view in [1,2] else fov_target
    fov=lerpf(fov,goal,1.-exp(-elapsed*16.)) if not sync else goal
    var a:=Vector2(azimuth,elevation)
    smooth_head=smooth_head.lerp(a,1.-exp(-elapsed*24.)) if not sync else a
    var rotation_:=Basis.from_euler(Vector3(smooth_head.y,smooth_head.x,0.))
    var velocity:=Vector3(own.velocity[0],own.velocity[1],own.velocity[2])
    receiver_velocity=velocity
    var forward:Vector3=-focus.basis.z
    var target:=focus.position+forward*1.08
    seat_basis=focus.basis
    focus.inside(inside())
    if inside():
        var eye:Vector3=focus.eye+crew_offset
        optics_origin=focus.position+focus.basis*eye
        var offset:=Vector3(.124*sin(-smooth_head.x),.0,.071-absf(smooth_head.x)*.019)
        if view==4:
            offset=Vector3(0.,-.062,-.038)
        # Turning over a shoulder moves the eyes outboard and forward.
        # Confine the eye to the seat envelope, including manual pan,
        # head tracking and vibration. Keep the headrest behind the eye.
        var shoulder:=smoothstep(1.04,2.48,absf(smooth_head.x)) if view==0 else 0.
        offset+=Vector3(-signf(smooth_head.x)*.118, .037, -.105)*shoulder
        var local:=offset+head_offset+Vector3.UP*seat_adjust+_vibration(state,own,dt)
        local.y=clampf(local.y,-.168,.102)
        local.x=clampf(local.x,-.212,.212)*(1.-.17*smoothstep(.018,.102,local.y))
        local.z=clampf(local.z,-.145,.098)
        # Rotate the eye box as well as the viewing direction. The head
        # still turns around the local seat when the chair faces aft.
        seat_basis=focus.basis*Basis(Vector3.UP,crew_yaw)
        position=optics_origin+seat_basis*local
        position.y=maxf(position.y,_floor(geo,position,state.agl)+.095)
        basis=seat_basis*rotation_
        near=.019
    elif view==3 or view>=5:
        _cinema(geo,focus,state,velocity,dt,sync)
    else:
        near=.107
        if sync:
            orbit_heading=-deg_to_rad(float(own.angles[2]))
        var orbit:=Basis(Vector3.UP,orbit_heading) if view==2 else transport(focus.basis,dt,sync)
        var heading:=(orbit*rotation_).z
        var vertical:Vector3=(orbit*rotation_).y if view==1 else Vector3.UP
        _fit_subject(focus,heading,vertical)
        if focus.get("asset")!=null:
            target=focus.position+focus.basis*fit_center
            if view==2:target+=trial_lead*float(focus.framing_radius)*.42
        var behind:=heading*distance
        if sync:
            last_lag=behind
        else:
            last_lag=last_lag.lerp(behind,1.-exp(-elapsed*(10.84 if view==1 else 21.)))
        var relative:=last_lag.normalized()*distance
        position=target+relative
        _clearance(geo,target,state.agl)
        _frame(target,vertical)
        compose()
