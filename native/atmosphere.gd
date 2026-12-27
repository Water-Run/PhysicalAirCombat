# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D

const EPHEMERIS=preload("res://ephemeris.gd")
var date:=EPHEMERIS.today()
var moonlight:=0.
var urban_glow:=0.
var phase:=0.
var sun_direction:=Vector3.UP
var moon_direction:=Vector3.UP
const SKY=preload("res://shaders/skydome.gdshader")
const CLOUDS=preload("res://shaders/clouds.gdshader")
const GEO=preload("res://geo.gd")
var sun:=DirectionalLight3D.new()
var environment:=Environment.new()
var volume:=ImageTexture3D.new()
var surface:Texture2D
var weather_map:Texture2D
var moon_albedo:Texture2D
var moon_normal:Texture2D
var sky:=ShaderMaterial.new()
var cloud:=ShaderMaterial.new()
var shell:=MeshInstance3D.new()
var parameters:Dictionary={}
var preset:=1
var hour:=16.5
var fidelity:=2
var current_hour:=-1.
var day:=1.
var dusk:=0.
var top_height:=4360.
var base_height:=2010.
var weather_cover:=.58
var last_reflection:=-99.
var frame_id:=0
var maps:Array[SubViewport]=[]
var integrators:Array[ShaderMaterial]=[]
var buf:=0
var prev:Dictionary={}
var wave:=1.
var flow:=Vector2.ZERO
var envelope:=0.
var clouds_enabled:=true
var ceiling:=1.
var adaptive:=true
var pressure_frames:=0
var frame_ms:=17.
var changed_at:=0
var budget:=0
var shift_wind:=Vector2.ZERO
var max_range:=65536.
var world_size:=Vector2i.ZERO

func _load_volume(root:String) -> bool:
    var raw:=FileAccess.get_file_as_bytes(root+"/atmosphere/cumulus.rgba")
    var layers:Array[Image]=[]
    if raw.size()!=128*128*128*4:
        return false
    for z in 128:
        layers.append(Image.create_from_data(128,128,false,Image.FORMAT_RGBA8,raw.slice(z*65536,(z+1)*65536)))
    return volume.create(Image.FORMAT_RGBA8,128,128,128,false,layers)==OK

static func field(root:String,name_:String,edge:int,format_:int) -> Texture2D:
    var data:=FileAccess.get_file_as_bytes(root+"/atmosphere/"+name_)
    var pixels:=Image.create_from_data(edge,edge,false,format_,data)
    pixels.generate_mipmaps()
    return ImageTexture.create_from_image(pixels)

static func webp_texture(root:String,name_:String) -> Texture2D:
    var path:=root+"/atmosphere/"+name_
    if not FileAccess.file_exists(path):
        return null
    var img:=Image.new()
    if img.load_webp_from_buffer(FileAccess.get_file_as_bytes(path))!=OK:
        return null
    img.generate_mipmaps()
    return ImageTexture.create_from_image(img)

func open(root:String,quality:int) -> bool:
    fidelity=quality
    if not _load_volume(root):
        return false
    weather_map=field(root,"weather.rg",1024,Image.FORMAT_RG8)
    surface=field(root,"roughness.rgba",512,Image.FORMAT_RGBA8)
    moon_albedo=webp_texture(root,"moon_albedo.webp")
    moon_normal=webp_texture(root,"moon_normal.webp")
    var world:=WorldEnvironment.new()
    sky.shader=SKY
    sky.set_shader_parameter("climate",weather_map)
    if moon_albedo!=null:
        sky.set_shader_parameter("moon_albedo",moon_albedo)
        sky.set_shader_parameter("has_moon_maps",true)
    if moon_normal!=null:
        sky.set_shader_parameter("moon_normal",moon_normal)
    environment.sky=Sky.new()
    environment.sky.sky_material=sky
    environment.sky.radiance_size=Sky.RADIANCE_SIZE_128
    environment.sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
    environment.background_mode=Environment.BG_SKY
    environment.ambient_light_source=Environment.AMBIENT_SOURCE_SKY
    environment.ambient_light_energy=.947
    environment.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
    environment.tonemap_mode=Environment.TONE_MAPPER_ACES
    environment.tonemap_exposure=.956
    environment.tonemap_white=4.2
    environment.ssao_enabled=fidelity>0
    environment.ssao_radius=1.17
    environment.ssao_intensity=1.48
    environment.ssao_light_affect=.32
    environment.ssao_detail=1.3
    environment.glow_enabled=fidelity>=1
    environment.glow_intensity=.387
    environment.glow_bloom=.024
    environment.glow_hdr_threshold=1.34
    environment.volumetric_fog_enabled=fidelity>=2
    environment.volumetric_fog_density=.000017
    environment.volumetric_fog_length=1850.
    environment.volumetric_fog_detail_spread=3.4
    environment.volumetric_fog_albedo=Color("d9e6ef")
    environment.volumetric_fog_anisotropy=.568
    environment.volumetric_fog_temporal_reprojection_enabled=true
    environment.volumetric_fog_temporal_reprojection_amount=.817
    world.environment=environment
    add_child(world)
    sun.name="Sun"
    sun.shadow_enabled=true
    sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
    sun.directional_shadow_max_distance=3350. if fidelity>0 else 980.
    sun.directional_shadow_split_1=.014
    sun.directional_shadow_split_2=.087
    sun.directional_shadow_split_3=.372
    sun.directional_shadow_blend_splits=true
    sun.shadow_bias=.021
    sun.shadow_normal_bias=1.18
    sun.light_angular_distance=.328 if fidelity>=2 else 0.
    sun.light_cull_mask=0xfffff & ~4
    add_child(sun)
    var quad:=QuadMesh.new()
    quad.size=Vector2(2.,2.)
    quad.flip_faces=true
    shell.mesh=quad
    shell.name="Cumulus"
    shell.layers=8
    shell.extra_cull_margin=16384.
    shell.ignore_occlusion_culling=true
    shell.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    cloud.shader=CLOUDS
    max_range=[36800.,53900.,67700.,83900.][fidelity]
    cloud.set_shader_parameter("max_range",max_range)
    for i in 2:
        var pass_view:=SubViewport.new()
        pass_view.name="CloudPass%d"%i
        pass_view.disable_3d=true
        pass_view.use_hdr_2d=true
        pass_view.transparent_bg=true
        pass_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
        pass_view.size=Vector2i(416,240)
        add_child(pass_view)
        var rect:=ColorRect.new()
        pass_view.add_child(rect)
        rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        var solver:=ShaderMaterial.new()
        solver.shader=preload("res://shaders/cloud_march.gdshader")
        solver.set_shader_parameter("volume",volume)
        solver.set_shader_parameter("jitter_map",surface)
        solver.set_shader_parameter("climate",weather_map)
        solver.set_shader_parameter("ray_steps",[19,29,41,57][fidelity])
        solver.set_shader_parameter("scatter_steps",[2,3,4,5][fidelity])
        solver.set_shader_parameter("max_range",max_range)
        solver.set_shader_parameter("quality",float(fidelity))
        rect.material=solver
        maps.append(pass_view)
        integrators.append(solver)
    cloud.render_priority=-77
    shell.material_override=cloud
    add_child(shell)
    return true

func setup(config:Dictionary) -> void:
    preset=clampi(int(config.get("weather",1)),0,3)
    base_height=[7020.,3280.,1150.,626.][preset]
    top_height=[7830.,4860.,2600.,3350.][preset]
    weather_cover=[0.,.462,.935,1.][preset]
    if config.has("cover") and preset>0:
        weather_cover=clampf(config.cover,[0.,.17,.77,.85][preset],1.)
    date=int(config.get("day",EPHEMERIS.today()))
    hour=float(config.get("hour",16.5))
    cloud.set_shader_parameter("cloud_floor",base_height)
    cloud.set_shader_parameter("cloud_top",top_height)
    wave=[.4,.968,1.31,1.68][preset]
    var breeze:float=[0.,1.14,3.28,7.51][preset]
    shift_wind=Vector2(-.671*breeze,-.741*breeze)
    if config.has("wind_east"):
        shift_wind=Vector2(-float(config.wind_east),float(config.wind_north))
    shell.visible=preset!=0 and clouds_enabled
    prev={}
    last_reflection=-99.

func sync(geo:GEO,time:float) -> void:
    frame_id+=1
    current_hour=fposmod(hour+time/3600.,24.)
    var positions:=EPHEMERIS.solve(date,hour+time/3600.,geo.lat,geo.lon)
    var sun_dir:Vector3=positions.sun
    var sy:=sun_dir.y
    sun_direction=sun_dir
    phase=positions.lit
    moon_direction=positions.moon
    moonlight=positions.glow
    day=smoothstep(-.136,.066,sy)
    dusk=day*(1.-smoothstep(.01,.358,sy))
    var overhead:=1.-smoothstep(base_height,top_height,geo.alt)
    var muted:=smoothstep(.56,1.,weather_cover)*overhead
    var sun_ink:=Vector3(1.,.948,.883).lerp(Vector3(1.,.392,.143),dusk)
    var horizon:=Vector3(.567,.704,.831).lerp(Vector3(.56,.31,.195),dusk*.804)
    horizon=horizon.lerp(Vector3(.326,.391,.461),muted*.73)
    horizon=(Vector3(.003,.005,.012)+Vector3(.013,.021,.037)*moonlight*(1.-.62*muted)).lerp(horizon,day)
    var blue:=Vector3(.054,.183,.41).lerp(Vector3(.083,.125,.21),dusk).lerp(Vector3(.18,.269,.367),muted)
    blue=(Vector3(.0008,.0018,.005)+Vector3(.003,.006,.017)*moonlight).lerp(blue,day)
    var sunlight:=sun_dir if sy>0. else moon_direction
    var direction:=sunlight if sunlight.y>0. else Vector3(sunlight.x,.01,sunlight.z).normalized()
    sun.basis=Basis.looking_at(-direction,Vector3.UP if absf(direction.y)<.99999 else Vector3.RIGHT)
    sun.light_color=Color(sun_ink.x,sun_ink.y,sun_ink.z).linear_to_srgb() if sy>0. else Color("90b7ff")
    sun.light_energy=1.582*smoothstep(0.,.152,sy)*(1.-.81*muted)+.074*moonlight*(1.-.96*muted)*(1.-day)
    # Reflected urban skyglow depends on the local footprint density and
    # cloud deck, independent of the direction of the external camera.
    var bounce:=urban_glow*(.68+.32*muted)
    environment.ambient_light_color=Color("404e69").lerp(Color("887965"),bounce)
    environment.ambient_light_sky_contribution=lerpf(.69-.27*bounce,1.,day)
    environment.ambient_light_energy=lerpf(.69+.25*moonlight,.947,day)
    environment.tonemap_exposure=lerpf(1.48,.956,day)
    var wind_uv:=geo.phase(65536.)/65536.+time/65536.*shift_wind
    # Sky lighting updates at a lower rate. Do not invalidate the environment
    # radiance map for every metre travelled by the aircraft.
    if absf(time-last_reflection)>1.61:
        last_reflection=time
        sky.set_shader_parameter("sun_dir",sun_dir)
        sky.set_shader_parameter("moon_dir",moon_direction)
        sky.set_shader_parameter("moon_north",positions.moon_north)
        sky.set_shader_parameter("moon_radius",positions.moon_radius)
        sky.set_shader_parameter("moonlight",moonlight)
        sky.set_shader_parameter("sun_color",sun_ink)
        sky.set_shader_parameter("zenith",blue)
        sky.set_shader_parameter("horizon",horizon)
        sky.set_shader_parameter("altitude",geo.alt)
        sky.set_shader_parameter("daylight",day)
        sky.set_shader_parameter("dusk",dusk)
        sky.set_shader_parameter("origin_uv",wind_uv)
        sky.set_shader_parameter("overcast",muted)
    var attenuation:float=[.0000178,.000025,.000054,.000095][preset]
    environment.volumetric_fog_density=attenuation*.59*exp(-maxf(0.,geo.alt)/5400.)
    cloud.set_shader_parameter("altitude",geo.alt)
    cloud.set_shader_parameter("sunlight",direction)
    cloud.set_shader_parameter("moonlight",moonlight)
    cloud.set_shader_parameter("sun_color",sun_ink)
    cloud.set_shader_parameter("daylight",day)
    cloud.set_shader_parameter("extinction",attenuation)
    cloud.set_shader_parameter("haze",horizon)
    if shell.visible and is_visible_in_tree():_integrate(geo,time,direction,wind_uv)
    parameters={"sunlight":sun_dir,"haze":horizon,"cloud_cover":weather_cover,
        "cloud_floor":base_height,"cloud_top":top_height,"weather_uv":wind_uv,"night":1.-day,"extinction":attenuation}

func adapt(delta:float)->void:
    if not adaptive or not shell.visible or delta<.001 or delta>.12:return
    # Change size only after sustained pressure. Resize both history targets
    # at a stable resolution, with a long hysteresis on recovery.
    frame_ms=lerpf(frame_ms,delta*1000.,.048)
    if frame_id-changed_at<96:return
    if frame_ms>23.5 and budget<3:
        pressure_frames=maxi(0,pressure_frames)+1
    elif frame_ms<15.1 and budget>0:
        pressure_frames=mini(0,pressure_frames)-1
    else:pressure_frames=0
    if pressure_frames>=52 or pressure_frames<=-223:
        budget+=1 if pressure_frames>0 else -1
        pressure_frames=0
        changed_at=frame_id

func _integrate(geo:GEO,t:float,sun_dir:Vector3,uv:Vector2)->void:
    var viewport:=get_viewport()
    var view:=viewport.get_camera_3d()
    if view==null:return
    var pixels:=Vector2(viewport.get_texture().get_size())
    if minf(pixels.x,pixels.y)<8.:return
    var aspect:=pixels.x/pixels.y
    var detail:float=[.307,.353,.461,.534][fidelity]
    var max_width:float=[456.,640.,896.,1224.][fidelity]
    var factor:float=[1.,.854,.729,.61][budget]
    var width:=maxi(256,roundi(minf(pixels.x*detail,max_width)*ceiling*factor/8.)*8)
    var dims:=Vector2i(width,roundi(width/aspect))
    if dims!=world_size:
        world_size=dims
        for target in maps:target.size=dims
        prev={}
    var camera:=view.get_camera_transform()
    var forward:=-camera.basis.z
    var tan_half:=tan(deg_to_rad(view.fov*.5))
    var slope:=Vector2(tan_half*aspect,tan_half)
    var eye:=camera.origin+Vector3.UP*geo.alt
    var solver:=integrators[buf]
    var reuse:bool=not prev.is_empty() and absf(prev.time-t)<.21 and forward.dot(prev.forward)>.887 and slope.distance_to(prev.slope)<.182
    if reuse:
        var delta:=uv-Vector2(prev.uv)
        var shifted:=Vector3(wrapf(delta.x,-.5,.5)*65536.,0.,wrapf(delta.y,-.5,.5)*65536.)+eye-Vector3(prev.eye)
        reuse=shifted.length()<284.
        if reuse:
            solver.set_shader_parameter("prior",maps[1-buf].get_texture())
            solver.set_shader_parameter("old_forward",prev.forward)
            solver.set_shader_parameter("old_up",prev.up)
            solver.set_shader_parameter("old_right",prev.right)
            solver.set_shader_parameter("old_slope",prev.slope)
            solver.set_shader_parameter("shift",shifted)
    solver.set_shader_parameter("reproject",reuse)
    solver.set_shader_parameter("interleave",adaptive and reuse and forward.dot(prev.forward)>.996 and slope.distance_to(prev.slope)<.028)
    solver.set_shader_parameter("parity",float(buf))
    solver.set_shader_parameter("ray_steps",maxi(17,[19,29,41,57][fidelity]-budget*4))
    solver.set_shader_parameter("scatter_steps",maxi(2,[2,3,4,5][fidelity]-int(budget>=2)))
    solver.set_shader_parameter("cloud_floor",base_height)
    solver.set_shader_parameter("cloud_top",top_height)
    solver.set_shader_parameter("cloud_cover",weather_cover)
    solver.set_shader_parameter("humidity",wave)
    solver.set_shader_parameter("sunlight",sun_dir)
    solver.set_shader_parameter("weather_uv",uv)
    solver.set_shader_parameter("clock_s",t)
    solver.set_shader_parameter("eye",eye)
    solver.set_shader_parameter("forward",forward)
    solver.set_shader_parameter("up",camera.basis.y)
    solver.set_shader_parameter("right",camera.basis.x)
    solver.set_shader_parameter("slope",slope)
    solver.set_shader_parameter("jitter_frame",fmod(frame_id*.618034,1.))
    maps[buf].render_target_update_mode=SubViewport.UPDATE_ONCE
    cloud.set_shader_parameter("optical",maps[buf].get_texture())
    prev={"eye":eye,"forward":forward,"right":camera.basis.x,"up":camera.basis.y,"uv":uv,"time":t,"slope":slope}
    buf=1-buf
