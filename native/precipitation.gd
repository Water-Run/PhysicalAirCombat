# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Render only the sampled rainfall and the actual discharge polylines.
## No local random clock: rewinding to a tick restores the same pattern.
const GEO=preload("res://geo.gd")
const CAMERA=preload("res://camera.gd")
const ATM=preload("res://atmosphere.gd")
## Boxes of falling drops around the eye: side in metres, number of drops.
const SHELLS:=[[5.,1700],[17.,2300]]
const SPLASHES:=2600
const SPLASH_EDGE:=22.
var falling:Array[MultiMeshInstance3D]=[]
var crowns:MultiMeshInstance3D
var legacy:=MeshInstance3D.new()
var glass:=ShaderMaterial.new()
var bolts:=MeshInstance3D.new()
var strokes:=ImmediateMesh.new()
var ionized:=ShaderMaterial.new()
var flash:=OmniLight3D.new()
var table:RefCounted
var level_key:=[]
var levels:=PackedFloat32Array()
## Set by the scene. Heights of the ground and water for the splashes.
var surface:Callable
var active:=false
var eye_rain:=0.
var eye_surface_m:=-1.
var had_rain:=false

func _batch(count:int,code:Shader)->MultiMeshInstance3D:
    var node:=MultiMeshInstance3D.new()
    node.multimesh=MultiMesh.new()
    node.multimesh.transform_format=MultiMesh.TRANSFORM_3D
    node.multimesh.mesh=QuadMesh.new()
    node.multimesh.instance_count=count
    for k in count:node.multimesh.set_instance_transform(k,Transform3D.IDENTITY)
    # The vertex stage places every drop, so the box of the mesh is no guide.
    node.custom_aabb=AABB(Vector3.ONE*-16384.,Vector3.ONE*32768.)
    node.ignore_occlusion_culling=true
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var paint:=ShaderMaterial.new()
    paint.shader=code
    paint.render_priority=89
    node.material_override=paint
    node.hide()
    add_child(node)
    return node

func _ready()->void:
    table=ClassDB.instantiate("FlightRuntime")
    for shell in SHELLS:
        falling.append(_batch(shell[1],preload("res://shaders/raindrop.gdshader")))
        falling.back().material_override.set_shader_parameter("edge",shell[0])
    crowns=_batch(SPLASHES,preload("res://shaders/rain_splash.gdshader"))
    crowns.material_override.set_shader_parameter("edge",SPLASH_EDGE)
    legacy.mesh=QuadMesh.new()
    legacy.ignore_occlusion_culling=true
    legacy.extra_cull_margin=16384.
    legacy.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    glass.shader=preload("res://shaders/precipitation.gdshader")
    glass.render_priority=89
    legacy.material_override=glass
    legacy.hide()
    add_child(legacy)
    ionized.shader=preload("res://shaders/discharge.gdshader")
    ionized.render_priority=-80
    bolts.mesh=strokes
    bolts.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    bolts.hide()
    add_child(bolts)
    flash.light_color=Color("c2d3ff")
    flash.omni_range=6200.
    flash.shadow_enabled=false
    flash.hide()
    add_child(flash)

static func _wrap(v:float,edge:float)->float:
    return fposmod(v,edge)

## Rain at the eye itself, which an outside or a free camera may have taken
## away from the aircraft. It reads the column that the flight model reads.
func _shower(frame:Dictionary,geo:GEO,eye:CAMERA,air:ATM)->void:
    var here:=geo.geo(eye.global_position)
    var column:=air.local_column(here[1],here[0],here[2])
    var rate:=float(column.rain)
    active=rate>.03
    eye_rain=rate if active else 0.
    eye_surface_m=-1.
    for node in falling:node.visible=active
    if not active:
        crowns.hide()
        return
    var density:=1.225*pow(maxf(.1,1.-2.2558e-5*float(here[2])),4.2559)
    var drops:Dictionary=table.drops(rate,density)
    # Air mass coordinates, as used by the weather grid. The mean wind
    # carries the drops, and local gusts only turn their trails.
    var t:float=air.weather_time
    var drift:=-air.shift_wind
    var x:=geo.world_x+eye.global_position.x-drift.x*t
    var z:=geo.world_z+eye.global_position.z-drift.y*t
    var y:=geo.alt+eye.global_position.y
    var wind:Array=frame.state.get("wind",[-drift.y,drift.x,0.])
    var passing:=Vector3(wind[1],wind[2],-wind[0])-eye.receiver_velocity
    # Brightness of the sky that a drop gathers.
    var haze:Vector3=air.parameters.get("haze",Vector3.ONE*.5)
    var glow:=haze*1.12+Vector3.ONE*.02
    # Wrapping time here made all drop sizes jump together every 256 s.
    # The vertex shader wraps the distance for each fall speed separately.
    var clock:=t
    for i in falling.size():
        var edge:float=SHELLS[i][0]
        var total:float=float(drops.number)*edge*edge*edge
        var count:int=SHELLS[i][1]
        var least:=maxf(.0005,log(maxf(1.,total/count))/float(drops.slope))
        falling[i].multimesh.visible_instance_count=mini(count,int(total*exp(-float(drops.slope)*least)))
        var m:ShaderMaterial=falling[i].material_override
        m.set_shader_parameter("least",least)
        m.set_shader_parameter("slope",drops.slope)
        m.set_shader_parameter("buoyant",pow(1.225/density,.4))
        m.set_shader_parameter("eye",Vector3(_wrap(x,edge),_wrap(y,edge),_wrap(z,edge)))
        m.set_shader_parameter("eye_local",eye.global_position)
        m.set_shader_parameter("air_drift",passing)
        m.set_shader_parameter("clock_s",clock)
        m.set_shader_parameter("glow",glow)
        m.set_shader_parameter("cabin",1.5 if eye.inside() else 0.)
    _splash(geo,eye,drops,clock,glow)

func _splash(geo:GEO,eye:CAMERA,drops:Dictionary,clock:float,glow:Vector3)->void:
    crowns.hide()
    if not surface.is_valid():return
    var here:=geo.geo(eye.global_position)
    eye_surface_m=maxf(0.,float(here[2])-maxf(0.,float(surface.call(here[0],here[1]))))
    if eye_surface_m>30.:return
    var cell:=SPLASH_EDGE*.25
    var x:=geo.world_x+eye.global_position.x
    var z:=geo.world_z+eye.global_position.z
    var key:=[snappedf(x,cell),snappedf(z,cell),geo.origin]
    if key!=level_key:
        level_key=key
        levels.resize(25)
        for j in 5:for i in 5:
            var p:=geo.geo(Vector3(key[0]-geo.world_x+(i-2)*cell,eye.global_position.y,key[1]-geo.world_z+(j-2)*cell))
            levels[j*5+i]=geo.local([p[0],p[1],maxf(0.,surface.call(p[0],p[1]))]).y
    # Drops above 2 mm on this square within the life of one crown.
    var struck:=float(drops.number)*exp(-float(drops.slope)*.002)*float(drops.fall)*SPLASH_EDGE*SPLASH_EDGE*.24
    var m:ShaderMaterial=crowns.material_override
    crowns.multimesh.visible_instance_count=mini(SPLASHES,int(struck))
    m.set_shader_parameter("heights",levels)
    m.set_shader_parameter("grid_shift",Vector2(x-key[0],z-key[1]))
    m.set_shader_parameter("eye",Vector2(_wrap(x,SPLASH_EDGE),_wrap(z,SPLASH_EDGE)))
    m.set_shader_parameter("eye_local",eye.global_position)
    m.set_shader_parameter("slope",drops.slope)
    m.set_shader_parameter("clock_s",clock)
    m.set_shader_parameter("glow",glow)
    crowns.show()

## Incoming liquid flux, kg/(m² s), in the same world basis as the mesh
## normals. A level, stationary plate intercepts exactly rate/3600.
static func incident(drops:Dictionary,velocity:Vector3,wind:Vector3)->Vector3:
    return (velocity-wind+Vector3.UP*float(drops.fall))*float(drops.water)

func _coatings(frame:Dictionary,air:ATM,aircraft:Dictionary)->void:
    var rainy:=air.preset>=3 or float(frame.state.get("atmosphere",{}).get("rain",0.))>0.
    if not rainy:
        # Hidden peers can reappear on a replay seek after the weather
        # changes. Flush them too, once on leaving the wet field.
        if had_rain:
            for rig in aircraft.values():rig.set_rain_flux(Vector3.ZERO,0.)
        had_rain=false
        return
    had_rain=true
    var breeze:=-air.shift_wind
    var wind:Array=frame.state.get("wind",[-breeze.y,breeze.x,0.])
    for rig in aircraft.values():
        if not rig.visible or rig.last_pose.is_empty():continue
        var p:Dictionary=rig.last_pose
        var at:Array=p.position
        var rate:=0.
        var wind_mps:=Vector3(breeze.x,0.,breeze.y)
        if int(p.slot)==int(frame.own.slot) and frame.state.get("atmosphere",{}).has("rain"):
            rate=float(frame.state.atmosphere.rain)
            wind_mps=Vector3(wind[1],wind[2],-wind[0])
        else:rate=float(air.local_column(at[1],at[0],at[2]).rain)
        if rate<=0.:
            rig.set_rain_flux(Vector3.ZERO,0.)
            continue
        var velocity:=Vector3(p.velocity[0],p.velocity[1],p.velocity[2])
        var density:=1.225*pow(maxf(.1,1.-2.2558e-5*float(at[2])),4.2559)
        var drops:Dictionary=table.drops(rate,density)
        rig.set_rain_flux(incident(drops,velocity,wind_mps),velocity.distance_to(wind_mps))

func update_weather(frame:Dictionary,geo:GEO,eye:CAMERA,air:ATM,aircraft:Dictionary={})->void:
    var clock_s:=float(frame.tick)/maxf(1.,float(frame.get("hz",120.)))
    _coatings(frame,air,aircraft)
    _shower(frame,geo,eye,air)
    var amount:=float(frame.state.get("atmosphere",{}).get("rain",0.))
    legacy.visible=amount>.045 and not frame.state.has("windscreen") and eye.inside() and float(frame.own.get("canopy",0.))<.1
    if legacy.visible:
        var wind:Array=frame.state.wind
        legacy.global_position=eye.global_position
        glass.set_shader_parameter("flow",eye.global_basis.transposed()*(Vector3(wind[1],wind[2]-7.,-wind[0])-eye.receiver_velocity))
        glass.set_shader_parameter("intensity",1.-exp(-.096*amount))
        glass.set_shader_parameter("light",.15+.85*air.day)
        glass.set_shader_parameter("clock_s",clock_s)
    if bolts.visible:strokes.clear_surfaces()
    bolts.hide()
    flash.hide()
    var strongest:=0.
    var source:=Vector4.ZERO
    for event in frame.get("lightning",[]):
        var age:=float(event.age)
        if age<0. or age>=.24 or event.channel.size()<2:continue
        var glow:=exp(-age*21.)
        var points:=PackedVector3Array()
        for p in event.channel:points.append(geo.local(p))
        # Pick a real point on the strongest visible channel for the local
        # light. Other discharges retain their own glowing filaments.
        var centre:=eye.global_position
        var distance2:=INF
        var nearest:=Vector3.ZERO
        var impact:=Vector3.ZERO
        for i in range(1,points.size()):
            var closest:=Geometry3D.get_closest_point_to_segment(centre,points[i-1],points[i])
            var q:=closest.distance_squared_to(centre)
            if q<distance2:
                nearest=closest
                distance2=q
                impact=points[maxi(0,i-3)]
        var gain:=glow/(1.+distance2/27040000.)
        if gain>strongest:
            strongest=gain
            source=Vector4(impact.x,impact.y,impact.z,gain)
            flash.position=nearest
            flash.light_energy=glow*3.2
            flash.visible=distance2<flash.omni_range*flash.omni_range
        # Adjacent spans share the same two edge vertices so the bright
        # core does not split into separate dashes at a kink.
        strokes.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,ionized)
        var previous:=eye.global_basis.x
        for i in points.size():
            var axis:=points[mini(i+1,points.size()-1)]-points[maxi(0,i-1)]
            var ray:=centre-points[i]
            var side:=axis.cross(ray).normalized()
            if side.length_squared()<.5:side=previous
            if side.dot(previous)<0.:side=-side
            previous=side
            var width:=maxf(1.35,ray.length()*.0083)
            strokes.surface_set_color(Color(1.,1.,1.,glow))
            for edge in 2:
                strokes.surface_set_uv(Vector2(float(edge),0.))
                strokes.surface_add_vertex(points[i]+side*(width*(2.*edge-1.)))
        strokes.surface_end()
        bolts.show()
    # Always clear this on the first packet after the last flash, including
    # reverse seeks to a tick with no active discharge.
    air.cloud.set_shader_parameter("discharge",source)
    # The near rain scatters the same pulse as the cloud deck.
    if active:
        for node in falling:
            node.material_override.set_shader_parameter("flash",strongest)
