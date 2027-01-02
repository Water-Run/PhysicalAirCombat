# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D

const TOWN_SHADE:=preload("res://town_shade.gd")
const EPHEMERIS=preload("res://ephemeris.gd")
const LIGHT=preload("res://sky_light.gd")
const DECK=preload("res://deck_light.gd")
var date:=EPHEMERIS.today()
var moonlight:=0.
var urban_glow:=0.
var light_page:Texture2D
var light_area:=Rect2()
var light_probe:=preload("res://geo.gd").new()
## Reflectance of the ground below in linear red, green and blue. Alpha is
## the share of land. Zero leaves the open sea as the lower hemisphere.
var ground_below:=Color(0.,0.,0.,0.)
var phase:=0.
var sun_direction:=Vector3.UP
var moon_direction:=Vector3.UP
const SKY=preload("res://shaders/skydome.gdshader")
const CLOUDS=preload("res://shaders/clouds.gdshader")
const GEO=preload("res://geo.gd")
const KINDS=preload("res://weather_kinds.gd")
var sun:=DirectionalLight3D.new()
var environment:=Environment.new()
var volume:=ImageTexture3D.new()
var surface:Texture2D
const ATLAS_WIDTH:=1536000. # as in weather_span.gdshaderinc
const ATLAS_EDGE:=512
var weather_map:ImageTexture
var grid_image:Image
var cloud_scale:=1.
var local_cover:=0.
var local_base:=0.
var local_top:=0.
var local_storm:=0.
var grid_key:=[]
var physics:RefCounted
var local_rain:=0.
var sea_plan:={}
var dryness:=.3 # 1 less relative humidity at the surface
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
var last_depth:=0.
var frame_id:=0
var levels:=ShaderMaterial.new()
var level_view:SubViewport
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

func open(root:String,quality:int,offshore:=false) -> bool:
    fidelity=quality
    if not offshore and not _load_volume(root):
        return false
    grid_image=Image.create_empty(ATLAS_EDGE,ATLAS_EDGE,false,Image.FORMAT_RGBA8)
    weather_map=ImageTexture.create_from_image(grid_image)
    surface=field(root,"roughness.rgba",512,Image.FORMAT_RGBA8)
    moon_albedo=webp_texture(root,"moon_albedo.webp")
    moon_normal=webp_texture(root,"moon_normal.webp")
    sky.shader=SKY
    if offshore:
        sky.set_shader_parameter("offshore",true)
        sky.set_shader_parameter("sea_detail",surface)
    sky.set_shader_parameter("climate",weather_map)
    if not offshore:sky.set_shader_parameter("cloud_noise",volume)
    if moon_albedo!=null:
        sky.set_shader_parameter("moon_albedo",moon_albedo)
        sky.set_shader_parameter("has_moon_maps",true)
    if moon_normal!=null:
        sky.set_shader_parameter("moon_normal",moon_normal)
    environment.sky=Sky.new()
    environment.sky.sky_material=sky
    environment.sky.radiance_size=Sky.RADIANCE_SIZE_256 if fidelity>=2 else Sky.RADIANCE_SIZE_128
    environment.sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
    environment.background_mode=Environment.BG_SKY
    environment.ambient_light_source=Environment.AMBIENT_SOURCE_SKY
    environment.ambient_light_energy=.947
    environment.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
    environment.tonemap_mode=Environment.TONE_MAPPER_ACES
    environment.tonemap_exposure=.956
    environment.tonemap_white=4.2
    environment.ssao_enabled=fidelity>0
    environment.ssao_radius=.86
    environment.ssao_intensity=1.29
    environment.ssao_light_affect=.32
    environment.ssao_detail=1.54
    environment.glow_enabled=fidelity>=1
    environment.glow_intensity=.283
    environment.glow_bloom=.009
    environment.glow_hdr_threshold=1.34
    environment.volumetric_fog_enabled=fidelity>=2
    environment.volumetric_fog_density=.000017
    environment.volumetric_fog_length=1850.
    environment.volumetric_fog_detail_spread=3.4
    environment.volumetric_fog_albedo=Color("d9e6ef")
    environment.volumetric_fog_anisotropy=.568
    environment.volumetric_fog_temporal_reprojection_enabled=true
    environment.volumetric_fog_temporal_reprojection_amount=.817
    if not offshore:
        var world:=WorldEnvironment.new()
        world.environment=environment
        add_child(world)
    sun.name="Sun"
    sun.shadow_enabled=true
    sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
    sun.directional_shadow_max_distance=3350. if fidelity>0 else 980.
    sun.directional_shadow_split_1=.0105 if fidelity>=2 else .016
    sun.directional_shadow_split_2=.067
    sun.directional_shadow_split_3=.372
    sun.directional_shadow_blend_splits=true
    sun.shadow_bias=.021
    sun.shadow_normal_bias=.87
    sun.light_angular_distance=.49 if fidelity>=2 else 0.
    sun.light_cull_mask=0xfffff & ~4
    add_child(sun)
    if offshore:
        sun.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
        sun.shadow_normal_bias=.62
        sun.shadow_bias=.014
        environment.volumetric_fog_enabled=false
        clouds_enabled=false
        cloud.shader=CLOUDS
        shell.hide()
        add_child(shell)
        return true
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
    cloud.set_shader_parameter("quality",float(fidelity))
    cloud.set_shader_parameter("climate",weather_map)
    cloud.set_shader_parameter("volume",volume)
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
        solver.set_shader_parameter("ray_steps",[19,31,47,65][fidelity])
        solver.set_shader_parameter("scatter_steps",[2,3,5,6][fidelity])
        solver.set_shader_parameter("max_range",max_range)
        solver.set_shader_parameter("quality",float(fidelity))
        rect.material=solver
        maps.append(pass_view)
        integrators.append(solver)
    # Light of the sky at other places than the aircraft, sky_levels.gdshader.
    level_view=SubViewport.new()
    level_view.name="SkyLevels"
    level_view.disable_3d=true
    level_view.use_hdr_2d=true
    level_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
    level_view.size=Vector2i(64,40)
    add_child(level_view)
    var table:=ColorRect.new()
    level_view.add_child(table)
    table.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    levels.shader=preload("res://shaders/sky_levels.gdshader")
    levels.set_shader_parameter("climate",weather_map)
    levels.set_shader_parameter("cloud_noise",volume)
    table.material=levels
    cloud.render_priority=-77
    shell.material_override=cloud
    add_child(shell)
    return true

func setup(config:Dictionary) -> void:
    if physics==null:physics=ClassDB.instantiate("FlightRuntime")
    preset=clampi(int(config.get("weather",1)),0,KINDS.last())
    var seed:=int(config.get("weatherSeed",config.get("seed",20)))
    var runway:=int(config.get("runway",0))
    if grid_key!=[preset,seed,runway]:
        var pixels:PackedByteArray=physics.weather_grid(preset,seed,runway)
        if pixels.size()!=ATLAS_EDGE*ATLAS_EDGE*4:
            push_error("Missing weather field")
            return
        grid_image=Image.create_from_data(ATLAS_EDGE,ATLAS_EDGE,false,Image.FORMAT_RGBA8,pixels)
        weather_map.update(grid_image)
        grid_key=[preset,seed,runway]
    # Global integration bounds. Local ceilings come from the shared atlas.
    base_height=[7020.,600.,570.,190.,170.,170.][preset]
    top_height=[7830.,5700.,3750.,8850.,14900.,14900.][preset]
    var observed:=float(config.get("humidity",-1.))
    dryness=1.-(clampf(observed*.01,0.,1.) if observed>=0. else [.39,.59,.73,.84,.88,.93][preset])
    var nominal:float=[0.,.462,.935,1.,.76,.87][preset]
    weather_cover=clampf(float(config.get("cover",nominal)),0.,1.) if preset>0 else 0.
    cloud_scale=weather_cover/maxf(.01,nominal)
    for solver in integrators:
        solver.set_shader_parameter("coverage_scale",cloud_scale)
    date=int(config.get("day",EPHEMERIS.today()))
    hour=float(config.get("hour",16.5))
    cloud.set_shader_parameter("cloud_floor",base_height)
    cloud.set_shader_parameter("cloud_top",top_height)
    wave=[.4,.968,1.31,1.68,1.58,1.63][preset]
    cloud.set_shader_parameter("coverage_scale",cloud_scale)
    cloud.set_shader_parameter("dryness",dryness)
    cloud.set_shader_parameter("humidity",wave)
    var breeze:float=[0.,1.14,3.28,7.51,5.4,4.6][preset]
    shift_wind=Vector2(-.671*breeze,-.741*breeze)
    if config.has("wind_east"):
        shift_wind=Vector2(-float(config.wind_east),float(config.wind_north))
    # What the waves depend on, in the names of a flight plan.
    sea_plan={"weather":preset,"seed":seed,"weatherSeed":seed,"runway":runway}
    if config.has("wind_east"):
        sea_plan["wind_east"]=float(config.wind_east)
        sea_plan["wind_north"]=float(config.wind_north)
    shell.visible=preset!=0 and clouds_enabled
    cloud.set_shader_parameter("has_layer",preset!=0)
    prev={}
    last_reflection=-99.

var weather_time:=0.
## Share of the direct sunlight that passes the clouds to the focus.
var sunshine:=1.

func _column(wind_uv:Vector2)->Color:
    var texel:=wind_uv*ATLAS_EDGE-Vector2(.5,.5)
    var start:=Vector2i(texel.floor())
    var t:=texel-Vector2(start)
    var last:=ATLAS_EDGE-1
    var x0:=start.x&last
    var z0:=start.y&last
    var x1:=(start.x+1)&last
    var z1:=(start.y+1)&last
    return grid_image.get_pixel(x0,z0).lerp(grid_image.get_pixel(x1,z0),t.x).lerp(
        grid_image.get_pixel(x0,z1).lerp(grid_image.get_pixel(x1,z1),t.x),t.y)

func local_column(lon:float,lat:float,height_m:=0.)->Dictionary:
    var uv:=(Vector2((lon-119.)*100120.,(26.-lat)*110790.)+shift_wind*weather_time)/ATLAS_WIDTH
    var cell:=_column(uv)
    var cover:=clampf(cell.b*cloud_scale,0.,1.)
    var base:=cell.r*5100.
    var evolution:=.87+.13*sin(weather_time*.0033+cell.a*6.2+cell.b*4.7)
    var lift:=cell.a*evolution
    var top:=base+maxf(80.,cell.g*15300.-base)*(.8+.2*evolution) if preset>0 else 0.
    # The flight model computes the rain of a column with the same function.
    # A map colour defaults to the surface sample. An airport and a camera
    # supply their own height above mean sea level.
    var rain:float=physics.column_rain(base,top,cover,lift,height_m,dryness) if preset>=3 else 0.
    return {"base":base,"top":top,"cover":cover,"convection":lift*cover,"uv":uv,"rain":rain}

func surface_wetness(lon:float,lat:float,height_m:=0.)->float:
    return 1.-exp(-.15*float(local_column(lon,lat,height_m).rain)) if preset>=3 else 0.

## The terrain holds both NL01 and streamed NL02 pages. Share its current
## texture, including the mip chain, without reading any GPU pixels back.
func city_lighting(land,geo:GEO)->void:
    var camera:=get_viewport().get_camera_3d()
    light_probe.set_origin(geo.geo(camera.get_camera_transform().origin) if camera!=null else geo.origin)
    urban_glow=land.urban_light(light_probe)
    bind_city_page(land.ground_material.get_shader_parameter("night_atlas"),land.light_bounds)

func bind_city_page(page:Texture2D,bounds:Rect2)->void:
    if page==light_page and bounds==light_area:return
    light_area=bounds
    light_page=page
    for material in [sky,cloud,levels]:
        material.set_shader_parameter("city_emitters",page)
        material.set_shader_parameter("city_steps",8 if fidelity>=2 else 4)
    last_reflection=-99.

func _city_light(geo:GEO,usage:Vector3,coefficient:float,refresh:bool)->void:
    var uv:=Vector4.ZERO
    var sigma:=0.
    if light_page!=null and light_area.size.x>0. and light_area.size.y<0. and day<1.:
        # A free camera can be kilometres from the aircraft and the origin
        # can change on a 512 m boundary. Project the eye, never the pilot.
        var camera:=get_viewport().get_camera_3d()
        var eye:=camera.get_camera_transform().origin if camera!=null else Vector3.ZERO
        var point:=geo.geo(eye)
        var centre:=(Vector2(point[1],point[0])-light_area.position)/light_area.size
        uv=Vector4(centre.x,centre.y,1./(geo.east_scale*light_area.size.x),-1./(geo.north_scale*light_area.size.y))
        sigma=coefficient
    for material in [cloud,sky,levels]:
        if material!=cloud and not refresh:continue
        material.set_shader_parameter("city_uv",uv)
        material.set_shader_parameter("city_use",usage)
        material.set_shader_parameter("city_sigma",sigma)

func sync(geo:GEO,time:float,focus:GEO=null) -> void:
    var rewinding:=time<weather_time
    weather_time=time
    frame_id+=1
    if focus==null:focus=geo
    var column:=local_column(focus.lon,focus.lat,focus.alt)
    var wind_uv:=(Vector2(geo.world_x,geo.world_z)+shift_wind*time)/ATLAS_WIDTH
    local_cover=column.cover
    local_base=column.base
    local_top=column.top
    local_storm=column.convection
    local_rain=column.rain
    current_hour=fposmod(hour+time/3600.,24.)
    var positions:=EPHEMERIS.solve(date,hour+time/3600.,focus.lat,focus.lon)
    var sun_dir:Vector3=positions.sun
    var sy:=sun_dir.y
    sun_direction=sun_dir
    phase=positions.lit
    moon_direction=positions.moon
    moonlight=positions.glow
    day=smoothstep(-.136,.066,sy)
    dusk=day*(1.-smoothstep(.01,.358,sy))
    var overhead:=1.-smoothstep(local_base,local_top,focus.alt) if local_top>local_base else 0.
    var muted:=smoothstep(.4,1.,local_cover)*overhead
    # Use the same slant through the advected field as the active light.
    # Even a clear local column can be shaded by a remote cloud at moonrise.
    var sun_up:=sy>-LIGHT.DISC
    var sunlight:=sun_dir if sun_up else moon_direction
    var direction:=sunlight if sunlight.y>0. else Vector3(sunlight.x,.01,sunlight.z).normalized()
    var path:=clampf((local_base-focus.alt)/maxf(.12,direction.y),0.,34000.)
    var upwind:=_column(Vector2(column.uv)+Vector2(direction.x,direction.z)*path/ATLAS_WIDTH)
    var scatter:=smoothstep(.37,.995,upwind.b*cloud_scale)*overhead
    # What is left of the beam below a cloud is its light from around the sun. It goes
    # with the thickness of the layer, and so does the light of the sky.
    var beneath:=DECK.passed(upwind,clampf(upwind.b*cloud_scale,0.,1.),overhead,wave)
    sunshine=lerpf(1.,.163*beneath,scatter)
    var moonshine:=lerpf(1.,.033*beneath,scatter)
    var through:=lerpf(.25*moonlight/(.69+.25*moonlight),1.,day)
    var deck_gain:=lerpf(1.,DECK.passed(_column(Vector2(column.uv)),local_cover,overhead,wave),through*muted)
    var high:=smoothstep(1300.,12500.,focus.alt)
    var sun_ink:=Vector3(1.,.948,.883)*LIGHT.transmission(sy,focus.alt)
    var lunar_filter:=LIGHT.transmission(moon_direction.y,focus.alt)
    var horizon:=_dome_edge(muted)
    var blue:=_dome_top(muted)
    sun.basis=Basis.looking_at(-direction,Vector3.UP if absf(direction.y)<.99999 else Vector3.RIGHT)
    # The single shadow map follows one body. The sun gives its light in
    # proportion to the disc above the horizon, and hands over when it has set.
    var ink:=sun_ink if sun_up else Vector3(.279,.474,1.)*lunar_filter
    sun.light_color=Color(ink.x,ink.y,ink.z).linear_to_srgb()
    var solar_gate:=LIGHT.disc(sy)*LIGHT.exposure(sy,focus.alt)
    var lunar_gate:=smoothstep(0.,.045,-sy-LIGHT.DISC)
    sun.light_energy=(1.956+.346*high)*solar_gate*sunshine+.074*moonlight*moonshine*(1.-day)*lunar_gate
    # Reflected urban skyglow depends on the local footprint density and
    # cloud deck, independent of the direction of the external camera.
    var room_use:=occupancy(current_hour)
    var street_light:=clampf(room_use.x*.58+room_use.z*.42,0.,1.)
    var bounce:=urban_glow*(.68+.32*muted)*street_light
    var attenuation:float=[.0000178,.000025,.000054,.000095,.000058,.000072][preset]
    environment.ambient_light_color=Color("404e69").lerp(Color("887965"),bounce)
    environment.ambient_light_sky_contribution=lerpf(.69-.27*bounce,1.,day)
    environment.ambient_light_energy=lerpf(.69+.25*moonlight,.886+.092*muted-.08*high,day)*deck_gain
    environment.tonemap_exposure=lerpf(1.48,.917+.058*dusk-.032*high,day)
    # Sky lighting updates at a lower rate. Do not invalidate the environment
    # radiance map for every metre travelled by the aircraft.
    # Inside a layer the light depends on how much of it is left above and below,
    # so there it follows the height, or it would change in leaps.
    var depth:=clampf((focus.alt-local_base)/maxf(1.,local_top-local_base),0.,1.)
    var refresh:=absf(time-last_reflection)>1.61 or rewinding or absf(depth-last_depth)>.012
    _city_light(geo,room_use,attenuation,refresh)
    if refresh:
        last_reflection=time
        last_depth=depth
        var dome:={"sun_dir":sun_dir,"moon_dir":moon_direction,"moonlight":moonlight,
            "sun_mass":LIGHT.extra_mass(sy),"moon_mass":LIGHT.extra_mass(moon_direction.y),
            "altitude":focus.alt,"daylight":day,"dusk":dusk,"haze_depth":attenuation*2100.,
            "ground_tone":Vector3(ground_below.r,ground_below.g,ground_below.b),"land_share":ground_below.a*day,
            # The clouds around the aircraft itself. The scene origin lies up to half
            # a kilometre from it and would jump with it.
            "origin_uv":column.uv,
            "reflected_cover":cloud_scale if clouds_enabled and weather_cover>.0 else 0.,
            "reflection_floor":local_base,"reflection_top":local_top}
        for key in dome:
            sky.set_shader_parameter(key,dome[key])
            levels.set_shader_parameter(key,dome[key])
        levels.set_shader_parameter("clear_horizon",_dome_edge(0.))
        levels.set_shader_parameter("clear_zenith",_dome_top(0.))
        levels.set_shader_parameter("grey_horizon",_dome_edge(1.))
        levels.set_shader_parameter("grey_zenith",_dome_top(1.))
        sky.set_shader_parameter("deck_gain",deck_gain)
        levels.set_shader_parameter("sun_gain",LIGHT.disc(sy)*LIGHT.exposure(sy,0.))
        levels.set_shader_parameter("urban",urban_glow*street_light)
        if level_view!=null:level_view.render_target_update_mode=SubViewport.UPDATE_ONCE
        sky.set_shader_parameter("lunar_filter",lunar_filter)
        sky.set_shader_parameter("sun_color",sun_ink*LIGHT.exposure(sy,focus.alt))
        sky.set_shader_parameter("moon_north",positions.moon_north)
        sky.set_shader_parameter("moon_radius",positions.moon_radius)
        sky.set_shader_parameter("zenith",blue)
        sky.set_shader_parameter("horizon",horizon)
        # Sunlight and skylight falling on level ground, in the units of the
        # sky. The dome is close to horizon+(zenith-horizon)*y^0.411, whose
        # cosine-weighted mean is 0.83 of the way to the zenith.
        var falling:=sun_ink*sun.light_energy*maxf(0.,sy)+horizon.lerp(blue,.83)
        var lit:=Vector3(ground_below.r,ground_below.g,ground_below.b)*falling
        sky.set_shader_parameter("ground_light",lit)
    # Cloud extinction is integrated by the volume solver. Additional
    # rain haze peaks below the local base, not in dry air above it.
    var showers:=smoothstep(.08,.68,local_storm)*local_cover
    var veil:=showers*(1.-smoothstep(local_base,local_base+.42*maxf(60.,local_top-local_base),focus.alt))
    # Aircraft and effects are dimmed by the fog volume alone, which ends
    # after 1.8 km. The ground shaders add their own share of the rain.
    var curtain:=rain_extinction(local_rain)
    var clean:=attenuation
    attenuation+=.6*curtain
    # What received_light.gdshaderinc needs to find the light at other places.
    if level_view!=null:
        var height_of:=sy if sun_up else moon_direction.y
        var beam:=LIGHT.transmission(height_of,focus.alt)*(sunshine if sun_up else moonshine)
        if sun_up:beam*=(1.+.346/1.956*high)*LIGHT.exposure(sy,focus.alt)
        var mass:=LIGHT.extra_mass(height_of)
        var share:=RenderingServer.global_shader_parameter_set
        share.call("air_climate",weather_map.get_rid())
        share.call("air_levels",level_view.get_texture().get_rid())
        share.call("air_origin",Vector4(wind_uv.x,wind_uv.y,geo.alt,cloud_scale))
        share.call("air_lamp",Vector4(direction.x,direction.y,direction.z,LIGHT.low_exposure(sy) if sun_up else -1.))
        share.call("air_beam",Vector4(beam.x,beam.y,beam.z,through))
        share.call("air_deck",Vector2(DECK.per_metre(wave),DECK.DRAWN))
        share.call("air_path",Vector4(mass.x,mass.y,fposmod(time*.0033,TAU),1.))
        var edge:=_dome_edge(0.)
        share.call("air_clear",Vector4(edge.x,edge.y,edge.z,local_cover))
        edge=_dome_edge(1.)
        share.call("air_grey",Vector4(edge.x,edge.y,edge.z,_level(maxf(0.,focus.alt))))
        TOWN_SHADE.sync(geo,sun)
    environment.volumetric_fog_albedo=Color("ceddee").lerp(Color("96acbe"),veil)
    cloud.set_shader_parameter("storm",showers)
    environment.volumetric_fog_density=clean*.59*exp(-maxf(0.,focus.alt)/5400.)+.4*curtain
    # Light scattered many times in rain is as bright as the haze over the
    # ground, whatever shadow the fog volume lies in.
    var soaked:=curtain/(curtain+.00006)
    environment.volumetric_fog_albedo=environment.volumetric_fog_albedo.lerp(Color.BLACK,soaked)
    var haze:=horizon*deck_gain
    environment.volumetric_fog_emission=Color(haze.x,haze.y,haze.z).linear_to_srgb()
    environment.volumetric_fog_emission_energy=soaked
    cloud.set_shader_parameter("altitude",geo.alt)
    cloud.set_shader_parameter("weather_uv",wind_uv)
    cloud.set_shader_parameter("clock_s",time)
    cloud.set_shader_parameter("sunlight",direction)
    cloud.set_shader_parameter("solar_gate",solar_gate)
    cloud.set_shader_parameter("lunar_filter",lunar_filter*lunar_gate)
    cloud.set_shader_parameter("moonlight",moonlight)
    cloud.set_shader_parameter("sun_color",sun_ink)
    cloud.set_shader_parameter("daylight",day)
    cloud.set_shader_parameter("extinction",attenuation)
    cloud.set_shader_parameter("showers",preset>=3)
    cloud.set_shader_parameter("rain_haze",rain_extinction(local_rain))
    cloud.set_shader_parameter("rain_base",local_base)
    for solver in integrators:
        solver.set_shader_parameter("showers",preset>=3)
        solver.set_shader_parameter("dryness",dryness)
        # Inverse of the diffuse colour ramp in clouds.gdshader.
        solver.set_shader_parameter("rain_tone",clampf((haze.y-.069)/.549,0.,1.))
        solver.set_shader_parameter("near_rain",rain_extinction(local_rain))
    cloud.set_shader_parameter("haze",haze)
    # Clear nights need the depth buffer for city light but no 3D cloud
    # march, reprojection or history allocation.
    if preset==0:shell.visible=clouds_enabled and day<1. and light_page!=null
    elif shell.visible and is_visible_in_tree():_integrate(geo,time,direction,wind_uv)
    parameters={"clock_s":time,"sunshine":sunshine,"surface_wetness":surface_wetness,"breeze":-shift_wind,"sunlight":direction,"haze":haze,"cloud_cover":weather_cover,
        "cloud_floor":local_base,"cloud_top":local_top,"weather_uv":wind_uv,"coverage_scale":cloud_scale,"night":1.-day,"extinction":attenuation,
        "room_use":room_use,"sea_plan":sea_plan,"rain_rate":local_rain}

# Colour of the clear dome at the horizon and overhead, and how a closed deck above
# the eye greys it.
func _dome_edge(muted:float)->Vector3:
    var tone:=Vector3(.504,.658,.825).lerp(Vector3(.56,.31,.195),dusk*.804).lerp(Vector3(.326,.391,.461),muted*.73)
    return (Vector3(.003,.005,.012)+Vector3(.013,.021,.037)*moonlight*(1.-.62*muted)).lerp(tone,day)

func _dome_top(muted:float)->Vector3:
    var tone:=Vector3(.038,.145,.372).lerp(Vector3(.083,.125,.21),dusk).lerp(Vector3(.18,.269,.367),muted)
    return (Vector3(.0008,.0018,.005)+Vector3(.003,.006,.017)*moonlight).lerp(tone,day)

# Height against the layer of cloud, as in sky_level.gdshaderinc.
func _level(height_m:float)->float:
    if height_m<local_base:return .25*height_m/maxf(1.,local_base)
    if height_m<local_top:return .25+.5*(height_m-local_base)/maxf(1.,local_top-local_base)
    return .75+.25*minf(1.,(height_m-local_top)/9000.)

# Previews of roads and buildings have no atmosphere of their own.
func _exit_tree()->void:
    if level_view==null:return
    RenderingServer.global_shader_parameter_set("air_origin",Vector4.ZERO)
    RenderingServer.global_shader_parameter_set("air_lamp",Vector4(0.,1.,0.,0.))
    RenderingServer.global_shader_parameter_set("air_beam",Vector4.ONE)
    RenderingServer.global_shader_parameter_set("air_path",Vector4.ZERO)
    RenderingServer.global_shader_parameter_set("air_deck",Vector2(0.,1.))
    for key in ["air_clear","air_grey"]:
        RenderingServer.global_shader_parameter_set(key,Vector4(.523,.674,.79,0.))
    RenderingServer.global_shader_parameter_set("air_climate",RID())
    TOWN_SHADE.clear()
    RenderingServer.global_shader_parameter_set("air_levels",RID())

# Visibility of 11.6 R^-0.63 km, as in rain.hpp.
static func rain_extinction(rate:float)->float:
    return .000337*pow(rate,.63) if rate>0. else 0.

# Fitted daily occupancy, independent of the solar switch in the facade
# shader. Wrapped civil time keeps the midnight boundary continuous.
static func occupancy(civil_hour:float)->Vector3:
    var evening:=wrapf(civil_hour-20.25,-12.,12.)
    var morning:=wrapf(civil_hour-6.8,-12.,12.)
    var work:=wrapf(civil_hour-14.1,-12.,12.)
    var residents:=.26+.74*exp(-.5*evening*evening/6.8)+.43*exp(-.5*morning*morning/2.1)
    var workplaces:=.24+.77*exp(-.5*work*work/28.)
    var public_space:=.7+.3*exp(-.5*work*work/37.)
    return Vector3(residents,workplaces,public_space)

func adapt(delta:float)->void:
    if not adaptive or preset==0 or not shell.visible or delta<.001 or delta>.12:return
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
    var detail:float=[.313,.393,.563,.707][fidelity]
    var max_width:float=[480.,736.,1184.,1680.][fidelity]
    var factor:float=[1.,.872,.764,.678][budget]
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
    var reuse:bool=not prev.is_empty() and t>=prev.time and t-prev.time<.21 and sun_dir.dot(prev.light)>.9999 and forward.dot(prev.forward)>.887 and camera.basis.y.dot(prev.up)>.887 and slope.distance_to(prev.slope)<.182
    if reuse:
        var delta:=uv-Vector2(prev.uv)
        var shifted:=Vector3(wrapf(delta.x,-.5,.5)*ATLAS_WIDTH,0.,wrapf(delta.y,-.5,.5)*ATLAS_WIDTH)+eye-Vector3(prev.eye)
        reuse=shifted.length()<284.
        if reuse:
            solver.set_shader_parameter("prior",maps[1-buf].get_texture())
            solver.set_shader_parameter("old_forward",prev.forward)
            solver.set_shader_parameter("old_up",prev.up)
            solver.set_shader_parameter("old_right",prev.right)
            solver.set_shader_parameter("old_slope",prev.slope)
            solver.set_shader_parameter("shift",shifted)
    solver.set_shader_parameter("reproject",reuse)
    var drift:=0.
    if reuse:
        drift=acos(clampf(minf(forward.dot(prev.forward),camera.basis.y.dot(prev.up)),-1.,1.))*dims.y/maxf(.12,2.*tan_half)
    solver.set_shader_parameter("pixel_motion",drift)
    solver.set_shader_parameter("interleave",adaptive and reuse and drift<3.3 and slope.distance_to(prev.slope)<.007)
    solver.set_shader_parameter("parity",float(buf))
    solver.set_shader_parameter("ray_steps",maxi(17,[19,31,47,65][fidelity]-budget*4))
    solver.set_shader_parameter("scatter_steps",maxi(2,[2,3,5,6][fidelity]-int(budget>=2)))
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
    prev={"eye":eye,"forward":forward,"right":camera.basis.x,"up":camera.basis.y,"uv":uv,"time":t,"slope":slope,"light":sun_dir}
    buf=1-buf
