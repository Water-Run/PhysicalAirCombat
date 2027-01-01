# SPDX-License-Identifier: GPL-3.0-or-later
extends SubViewport
## A dedicated native stage for the flight planner and maintenance stand.
## Resources and viewpoints are isolated from the active sortie's World3D.
const RIG=preload("res://rig.gd")
const STAND_POSE=preload("res://stand_pose.gd")
const EYE=preload("res://camera.gd")
const GEO=preload("res://geo.gd")
const DECK=preload("res://shaders/bay.gdshader")
var camera:=EYE.new()
var geo:=GEO.new()
var rig:RIG
var platform:=MeshInstance3D.new()
var surroundings:=Node3D.new()
var floor_mat:=ShaderMaterial.new()
var engine:RefCounted
var subject:=""
var view:=0
var azimuth:=-1.047
var elevation:=.306
var zoom:=1.
var center:=Vector3.ZERO
var length_m:=14.
var span_m:=8.
var height_m:=1.82
var major:=14.
var stats_cover:=Vector2.ZERO
var frame:Dictionary={}
var accumulator:=0.
var awake:=false
var idle:=0.
var high_quality:=true
var mode:="plan"
var _last_values:=Vector3.ZERO
var _config:Dictionary={}
var _lights:Array[DirectionalLight3D]=[]
var _shadow_half:=Vector3.ZERO
var _sky:=Environment.new()
var data_root:=""
var studio:=WorldEnvironment.new()
const AIR=preload("res://atmosphere.gd")
var lighting:AIR
const EPHEMERIS=preload("res://ephemeris.gd")
# Hour chosen on the stage. Negative follows the flight plan.
var sky_hour:=-1.
var sea_origin:=GEO.new()
# The stand points due north, so chart bearings and stage axes agree.
var apron_origin:=GEO.new()
var apron_site:Array=[24.45,119.76,0.]

var _last_screen:=Vector2.ZERO
var _draws:=0
const BACKDROPS:=["机库","停机位","天空","蓝图"]
var backdrop:=0
var _parked:=false

func choose_backdrop(index:int)->void:
    backdrop=clampi(index,0,BACKDROPS.size()-1)
    transparent_bg=backdrop==3
    _sky.fog_enabled=backdrop!=3
    _sky.ambient_light_energy=[.646,.88,.98,.84][backdrop]
    var outside:=backdrop in [1,2]
    var sky:ProceduralSkyMaterial=_sky.sky.sky_material
    sky.sky_top_color=Color("3377bc") if outside else Color("26344a")
    sky.sky_horizon_color=Color("c7dced") if outside else Color("66798e")
    sky.ground_horizon_color=Color("9bb3c5") if outside else Color("576575")
    sky.ground_bottom_color=Color("364f67") if outside else Color("101722")
    floor_mat.set_shader_parameter("apron",backdrop==1)
    for child in surroundings.get_children():
        child.visible=backdrop<2 if child==platform else backdrop==0
    _lights[0].light_energy=2.06 if outside else 1.56
    _lights[2].light_energy=1.46 if backdrop>=2 else .39
    if outside and lighting==null and not data_root.is_empty():
        lighting=AIR.new()
        add_child(lighting)
        if not lighting.open(data_root,1 if high_quality else 0,true):
            lighting.queue_free()
            lighting=null
        sea_origin.set_origin([24.45,119.76,620.])
    var daylit:=outside and lighting!=null
    studio.environment=lighting.environment if daylit else _sky
    for key in _lights:key.visible=not daylit
    if lighting!=null:lighting.visible=daylit
    if daylit:_light(stage_hour())
    if awake:
        _position(0.)
        repaint()

func set_site(field:Dictionary)->void:
    apron_site=[float(field.lat),float(field.lon),float(field.get("alt",0.))]

func stage_hour()->float:
    return sky_hour if sky_hour>=0. else fposmod(float(_config.get("hour",16.5)),24.)

func stage_day()->int:
    return int(_config.get("day",EPHEMERIS.today()))

func sky_positions(value:float)->Dictionary:
    var at:Array=apron_site if backdrop==1 else [24.45,119.76]
    return EPHEMERIS.solve(stage_day(),value,at[0],at[1])

func set_sky_hour(value:float)->void:
    sky_hour=fposmod(value,24.)
    _light(sky_hour)

func _light(value:float)->void:
    if lighting==null or backdrop not in [1,2]:return
    var apron:=backdrop==1
    var place:=apron_origin if apron else sea_origin
    if apron:apron_origin.set_origin(apron_site)
    lighting.sky.set_shader_parameter("offshore",not apron)
    lighting.setup({"weather":0,"hour":value,"day":stage_day()})
    lighting.sync(place,0.)
    # The concrete ends at the edge of the stage. Aerial haze in the colour
    # of the same sky closes the gap to the horizon at any hour.
    lighting.environment.fog_enabled=apron
    if apron:
        var haze:Vector3=lighting.parameters.haze
        lighting.environment.fog_light_color=Color(haze.x,haze.y,haze.z).linear_to_srgb()
        lighting.environment.fog_light_energy=1.
        # Clear air around the aircraft, full haze just before the rim.
        lighting.environment.fog_mode=Environment.FOG_MODE_DEPTH
        lighting.environment.fog_depth_begin=major*6.
        lighting.environment.fog_depth_end=735.
        lighting.environment.fog_depth_curve=.8
        lighting.environment.fog_density=1.
        lighting.environment.fog_sky_affect=0.
    # A photographic exposure for an observer adapted to the night sea.
    var dark:=1.-lighting.day
    lighting.environment.tonemap_exposure*=1.+2.24*dark
    lighting.environment.ambient_light_sky_contribution=lerpf(.93,.55,dark)
    lighting.environment.ambient_light_energy=lerpf(.94,1.14,dark)
    lighting.sun.directional_shadow_max_distance=major*4.2
    repaint()
    _draws=12

func look_at_light()->void:
    if lighting==null or backdrop not in [1,2] or view!=0:return
    var source:=lighting.sun_direction if lighting.sun_direction.y>-.012 else lighting.moon_direction
    if source.y<-.012:return
    azimuth=atan2(-source.x,source.z)-.226
    elevation=clampf(-asin(source.y)+.122,-1.514,1.514)
    _position(0.)
    repaint()

func _ready()->void:
    own_world_3d=true
    render_target_update_mode=SubViewport.UPDATE_DISABLED
    if _last_screen==Vector2.ZERO:size=Vector2i(1250,700)
    add_child(surroundings)
    add_child(camera)
    camera.current=true
    camera.dynamic=false
    var horizon:=ProceduralSkyMaterial.new()
    horizon.sky_top_color=Color("26344a")
    horizon.sky_horizon_color=Color("66798e")
    horizon.ground_horizon_color=Color("576575")
    horizon.ground_bottom_color=Color("101722")
    horizon.sky_curve=.363
    horizon.sun_angle_max=0.
    var skydome:=Sky.new()
    skydome.sky_material=horizon
    _sky.background_mode=Environment.BG_SKY
    _sky.sky=skydome
    _sky.ambient_light_source=Environment.AMBIENT_SOURCE_SKY
    _sky.ambient_light_energy=.646
    _sky.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
    _sky.tonemap_mode=Environment.TONE_MAPPER_ACES
    _sky.tonemap_exposure=.929
    _sky.ssao_enabled=high_quality
    _sky.ssao_radius=.794
    _sky.ssao_intensity=1.7
    _sky.glow_enabled=high_quality
    _sky.glow_intensity=.251
    _sky.glow_hdr_threshold=1.84
    _sky.fog_enabled=true
    _sky.fog_light_color=Color("576c83")
    _sky.fog_light_energy=.218
    _sky.fog_sky_affect=.86
    studio.environment=_sky
    add_child(studio)
    _source(Vector3(-.49,1.,-.63),Color("fff1df"),1.56,true)
    _source(Vector3(.46,.85,1.),Color("b9dcff"),1.16,false)
    _source(Vector3(-.66,-1.,.38),Color("9abfea"),.31,false)
    var slab:=PlaneMesh.new()
    slab.size=Vector2(1500.,1500.)
    platform.mesh=slab
    floor_mat.shader=DECK
    platform.material_override=floor_mat
    platform.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    surroundings.add_child(platform)
    _build_hall()
    msaa_3d=Viewport.MSAA_4X if high_quality else Viewport.MSAA_2X
    screen_space_aa=Viewport.SCREEN_SPACE_AA_DISABLED if high_quality else Viewport.SCREEN_SPACE_AA_FXAA
    texture_mipmap_bias=-.342 if high_quality else -.12
    mesh_lod_threshold=.43 if high_quality else .98

func _source(pos:Vector3,tint:Color,energy:float,shadows:bool)->void:
    var sun:=DirectionalLight3D.new()
    sun.light_color=tint
    sun.light_energy=energy
    sun.light_specular=.78 if shadows else .328
    sun.light_angular_distance=1.1
    sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
    sun.directional_shadow_max_distance=66.
    sun.shadow_enabled=shadows
    sun.shadow_bias=.014
    sun.shadow_normal_bias=.62
    add_child(sun)
    sun.look_at_from_position(pos,Vector3.ZERO)
    _lights.append(sun)

func component_lighting()->void:
    # Fine, close-up cast shadows on a small exhibit need a narrower key
    # than the area light used by the aircraft stand. Leave SSAO enabled.
    for source in _lights:
        if source.shadow_enabled:source.light_angular_distance=.28

func _build_hall()->void:
    # The trusses and lamps are batched by material, never one light per strip.
    var pieces:=[[],[],[],[]]
    for k in 24:
        var frame_:Basis=Basis(Vector3.UP,k*TAU/24.)
        for j in 7:
            var h:float=-.193+.128*j
            pieces[0].append(Transform3D(frame_.scaled_local(Vector3(.685,.1281,.042)),
                frame_*Vector3(0.,h,2.46)))
        pieces[1].append(Transform3D(frame_.scaled_local(Vector3(.032,1.53,.104)),frame_*Vector3(.321,.44,2.384)))
        pieces[1].append(Transform3D(frame_.scaled_local(Vector3(.651,.044,.12)),frame_*Vector3(0.,.25,2.388)))
        pieces[2].append(Transform3D(frame_.scaled_local(Vector3(.584,.012,.078)),frame_*Vector3(0.,.641,2.327)))
        if k%4!=2:
            for i in 5:
                pieces[3].append(Transform3D(frame_.scaled_local(Vector3(.105,.146,.041)),
                    frame_*Vector3(-.244+.122*i,.394,2.398)))
        pieces[0].append(Transform3D(frame_.scaled_local(Vector3(.693,.68,.054)),frame_*Vector3(0.,1.,2.461)))
        for z in [1.42,1.92,2.21]:
            pieces[1].append(Transform3D(frame_.scaled_local(Vector3(.016,.036,.65)),
                frame_*Vector3(0.,.984,z)))
    for i in 4:
        var inst:=MultiMeshInstance3D.new()
        var batch:=MultiMesh.new()
        var box:=BoxMesh.new()
        box.size=Vector3.ONE
        var coat:=StandardMaterial3D.new()
        coat.albedo_color=[Color("28323e"),Color("171d27"),Color("e7f3ff"),Color("849ebd")][i]
        if i>1:
            coat.emission_enabled=true
            coat.emission=coat.albedo_color
            coat.emission_energy_multiplier=2.9 if i==2 else .48
        coat.roughness=.54
        coat.metallic=.23
        box.material=coat
        batch.transform_format=MultiMesh.TRANSFORM_3D
        batch.mesh=box
        batch.instance_count=pieces[i].size()
        for j in pieces[i].size():batch.set_instance_transform(j,pieces[i][j])
        inst.multimesh=batch
        inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        surroundings.add_child(inst)

func resize_for(pixels:Vector2)->void:
    if pixels.x<16. or pixels.y<16. or _last_screen.is_equal_approx(pixels):return
    _last_screen=pixels
    var factor:=minf(1.,(3584. if high_quality else 1616.)/pixels.x)
    size=Vector2i(maxi(32,roundi(pixels.x*factor)),maxi(32,roundi(pixels.y*factor)))
    repaint()

func repaint()->void:
    if awake:
        _fit_shadow()
        _draws=4
        render_target_update_mode=SubViewport.UPDATE_ALWAYS

func _fit_shadow()->void:
    # A single key-light map used to span 4.2 aircraft lengths even with
    # the camera inside a wheel well. Project the actual bounds onto the
    # view axis and reserve room for loaded flex and the ground shadow.
    if _lights.is_empty() or not is_instance_valid(rig) or rig.in_pit or not camera.is_inside_tree():return
    var sun:=_lights[0]
    if not sun.visible:
        if backdrop!=1:return
        sun=lighting.sun
    var eye:=camera.get_camera_transform()
    var axis:=-eye.basis.z
    var depth:=(rig.global_transform*rig.framing_center-eye.origin).dot(axis)
    var half:=_shadow_half.dot((rig.global_basis.transposed()*axis).abs())
    var reach:=depth+half+maxf(.65,.073*major)
    if platform.visible:
        var ray:=-sun.global_basis.z
        var top:=(rig.global_transform*rig.framing_center).y+_shadow_half.dot((rig.global_basis.transposed()*Vector3.UP).abs())
        reach+=maxf(0.,axis.dot(ray))*maxf(0.,top-platform.global_position.y)/maxf(.1,-ray.y)
    var distance:=maxf(3.38,ceilf(reach*4.)*.25/.90)
    if not is_equal_approx(sun.directional_shadow_max_distance,distance):
        sun.directional_shadow_fade_start=.92
        sun.directional_shadow_max_distance=distance

func suspend(release:=false)->void:
    awake=false
    render_target_update_mode=SubViewport.UPDATE_DISABLED
    if release and is_instance_valid(rig):
        # The next display may allocate another full rig in this frame.
        # A queued deletion keeps all the instance uniforms until too late.
        rig.free()
        rig=null
        subject=""
        frame={}
        _config={}

func set_livery(index:int)->void:
    rig.set_livery(index)
    frame.own.livery=rig.livery
    repaint()

func inspect(runtime:RefCounted,selection:Dictionary,model:String,viewpoint:int,chart:Dictionary,section:String)->bool:
    engine=runtime
    var options:=selection.duplicate(true)
    options.aircraft=model
    options.scenario=0
    # Paint is local to the rig. Changing it must not restart the stand,
    # reset moving controls or disturb a camera composed for comparison.
    var paint_slot:=int(options.get("livery",0))
    options.erase("livery")
    options.erase("aiLiveries")
    var pilot:=not preload("res://components/registry.gd").cockpit(model).is_empty()
    var new_model:=subject!=model or not is_instance_valid(rig)
    var parked:=backdrop<2 and section in ["hangar","stores"]
    var reset:=new_model or _config!=options or not awake or _parked!=parked
    # Updating fuel or stores resets the support forces only. A new
    # camera setup belongs to a change of model, view or screen.
    var new_view:=new_model or view!=viewpoint or mode!=section
    if reset:
        idle=0.
        var result:Variant=JSON.parse_string(engine.exchange(JSON.stringify({"op":"stand","config":options,"steps":4,"parked":parked,"maintenance":true})))
        if result==null or not result.get("ok",false):return false
        frame=result
        _config=options
        _parked=parked
        accumulator=0.
    if new_model:
        var next:=RIG.new()
        add_child(next)
        if not next.open(model,pilot):
            next.queue_free()
            return false
        if is_instance_valid(rig):
            # Keep only the current preview alive through rapid swaps.
            rig.free()
        rig=next
        subject=model
        length_m=chart.get("length_m",14.)
        span_m=chart.get("span_m",9.)
        height_m=float(chart.get("contact_m",[1.74])[0])
        major=maxf(length_m,span_m)
        var bounds:Array=rig.asset.get_meta("extent",[])
        center=Vector3(0.,.011*length_m,float(chart.get("nose_m",-length_m*.6))+length_m*.5)
        _shadow_half=Vector3.ONE*major*.5
        if bounds.size()==2:
            center.z=(float(bounds[0][2])+float(bounds[1][2]))*.5
            _shadow_half=(RIG.vec(bounds[1])-RIG.vec(bounds[0]))*.5
        floor_mat.set_shader_parameter("length_m",length_m)
        floor_mat.set_shader_parameter("span_m",span_m)
        _sky.fog_density=.065/major
        for child in surroundings.get_children():
            if child==platform:continue
            child.scale=Vector3.ONE*major
        platform.position.y=-height_m
        _lights[0].directional_shadow_max_distance=major*4.2
    mode=section
    choose_backdrop(backdrop)
    awake=true
    set_livery(paint_slot)
    if new_view:
        view=viewpoint if pilot or viewpoint not in [1,2] else 0
        camera.switch(0 if view==1 else 4 if view==2 else 2)
        camera.projection=Camera3D.PROJECTION_PERSPECTIVE
        _lights[0].directional_shadow_max_distance=3.38 if camera.inside() else major*4.2
        rig.inside(camera.inside())
        reset_view()
    _position(0.)
    rig.load_field(engine.skin_field(0))
    rig.pose(frame.own,float(frame.tick)/120.,frame.state)
    repaint()
    return true

func reset_view()->void:
    camera.recenter()
    zoom=clampf(1.83*size.y/maxf(1.,size.x),.82,1.045) if mode=="guide" else 1.
    azimuth=-1.21 if mode=="guide" else -1.062
    elevation=.29 if mode=="guide" else .078 if backdrop==2 else .355 if mode!="stores" or backdrop<2 else -.31
    _position(.0)
    repaint()

func _position(dt:float)->void:
    platform.visible=backdrop<2
    STAND_POSE.in_bay(frame,_parked,rig,platform,height_m)
    if camera.inside():
        camera.place(geo,rig,frame.state,frame.own,dt)
        return
    var ratio:=float(size.x)/float(size.y)
    if view>=3:
        var up:=Vector3.FORWARD if view==3 else Vector3.UP
        var dir:=Vector3.UP if view==3 else Vector3.LEFT if view==4 else Vector3.FORWARD
        var fit:=maxf(length_m,span_m/ratio) if view==3 else maxf((length_m if view==4 else span_m)/ratio,height_m*2.63)
        camera.set_orthogonal(fit*1.237*zoom,.058,1200.)
        camera.look_at_from_position(center+dir*major*1.81,center,up)
        return
    var horizontal:=Vector3(sin(azimuth),0.,-cos(azimuth))
    var perspective:=28.
    var tan_half:=tan(deg_to_rad(perspective*.5))
    var distance:=maxf(major*(.437+.412*absf(sin(elevation))),major*.643*1.63/ratio)
    var base:=distance/tan_half*.577
    var target:=center
    if mode=="plan":target.y-=major*.007
    target-=Vector3(-horizontal.z,0.,horizontal.x)*(.061*major*sin(azimuth*2.))
    var dolly:=clampf(zoom,.632,1.19)
    # Keep the near plane inside the hall at maximum zoom-out. Moving
    # the eye inwards also widens the lens to preserve framing.
    if backdrop>=2:base*=1.+.16*absf(sin(elevation))
    var travel:=base*dolly
    if backdrop<2:
        var minimum:=asin(clampf((platform.position.y+.17-target.y)/travel,-.996,0.))
        elevation=maxf(elevation,minimum)
    if backdrop==0:
        var radial:=Vector2(target.x,target.z).length()
        travel=minf(travel,(major*2.27-radial)/maxf(.01,cos(elevation)))
        travel=minf(travel,(major*.915-target.y)/maxf(.01,sin(elevation)))
    var direction:=horizontal*cos(elevation)+Vector3.UP*sin(elevation)
    var lens:=rad_to_deg(2.*atan(tan_half*zoom*base/travel))
    if mode=="stores" and stats_cover.x>0.:
        # The expanded performance panel fills almost the entire right
        # side. The eye stays in the hall while the lens covers both panes.
        lens=rad_to_deg(2.*atan(tan_half*zoom*base/travel/(1.-stats_cover.x)))
    camera.set_perspective(lens,.043,1250.)
    camera.look_at_from_position(target+direction*travel,target)
    if mode=="stores":
        camera.composition=Vector2(-stats_cover.x,stats_cover.y)
        camera.compose()

func tick(dt:float,axes:Dictionary,commands:Array,drag:Vector2,wheel:float)->void:
    if not awake or not is_instance_valid(rig):return
    var changed:=false
    if drag.length_squared()>.0001:
        if camera.inside():camera.pan(drag)
        elif view==0:
            azimuth=wrapf(azimuth+drag.x*.0057,-PI,PI)
            elevation=clampf(elevation+drag.y*.0052,-1.514,1.514)
        changed=true
    if wheel!=0.:
        if camera.inside():camera.zoom(wheel)
        else:zoom=clampf(zoom*pow(1.148,wheel),.046,5.)
        changed=true
    var values:=Vector3(float(axes.get("roll",0.)),float(axes.get("pitch",0.)),float(axes.get("yaw",0.)))
    if (_last_values-values).length_squared()>.0000001 or not commands.is_empty() or axes.has("pose"):
        idle=0.
        _last_values=values
    else:idle+=dt
    accumulator+=minf(dt,.08)*120.
    var steps:=mini(int(accumulator),12)
    if steps>0:
        accumulator-=steps
        var req:={"op":"stand","axes":axes,"buttons":commands,"steps":steps}
        var answer:Variant=JSON.parse_string(engine.exchange(JSON.stringify(req)))
        if answer!=null and answer.get("ok",false):
            frame=answer
            rig.load_field(engine.skin_field(0))
            rig.pose(frame.own,float(frame.tick)/120.,frame.state)
    elif not commands.is_empty():
        var immediate:Variant=JSON.parse_string(engine.exchange(JSON.stringify({"op":"stand","buttons":commands,"steps":0})))
        if immediate!=null and immediate.get("ok",false):frame=immediate
    _position(dt)
    if changed or idle<6.5 or camera.inside():repaint()
    elif _draws>0:
        _draws-=1
        if _draws==0:render_target_update_mode=SubViewport.UPDATE_DISABLED
