# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Shows the component itself: the baked exterior in a small stage, or the
## map picture with the airfields from its own table. Nothing is shown for
## a component whose files are not here.
const C=preload("res://carbon.gd")
const RIG=preload("res://rig.gd")
const REG=preload("res://components/registry.gd")
const MAPS=preload("res://map_packages.gd")
const WORDS=preload("res://launcher/words.gd")
const PARTS=preload("res://launcher/parts.gd")
var stage:SubViewport
var screen:=TextureRect.new()
var camera:=Camera3D.new()
var world:=WorldEnvironment.new()
var floor_:=MeshInstance3D.new()
var rig:RIG
var entry:Dictionary={}
var waiting:=""
var held:PackedScene
var azimuth:=-2.33
var elevation:=.26
var dragging:=false
var map_picture:Texture2D
var map_id:=""
var map_fields:Array=[]
var map_about:Dictionary={}
var decoder:Thread

func _ready()->void:
    clip_contents=true
    texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    focus_mode=Control.FOCUS_CLICK
    stage=SubViewport.new()
    stage.own_world_3d=true
    stage.msaa_3d=Viewport.MSAA_4X
    stage.use_taa=false
    stage.transparent_bg=true
    stage.render_target_update_mode=SubViewport.UPDATE_DISABLED
    add_child(stage)
    var light:=DirectionalLight3D.new()
    light.rotation_degrees=Vector3(-52.,152.,0.)
    light.light_energy=1.75
    light.light_angular_distance=1.2
    light.shadow_enabled=true
    light.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
    light.name="Key"
    stage.add_child(light)
    stage.add_child(world)
    camera.fov=22.
    camera.near=.3
    stage.add_child(camera)
    # Only the shadow of this plane is visible.
    var catcher:=Shader.new()
    catcher.code="shader_type spatial;\nrender_mode shadow_to_opacity,blend_mix,depth_draw_never;\nvoid fragment(){ALBEDO=vec3(0.);}\n"
    var paint:=ShaderMaterial.new()
    paint.shader=catcher
    floor_.mesh=PlaneMesh.new()
    floor_.material_override=paint
    stage.add_child(floor_)
    screen.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    screen.stretch_mode=TextureRect.STRETCH_SCALE
    screen.texture=stage.get_texture()
    C.full(self,screen)
    restyle()
    resized.connect(_fit)

func restyle()->void:
    var air:=Environment.new()
    air.background_mode=Environment.BG_CLEAR_COLOR
    var sky:=ProceduralSkyMaterial.new()
    sky.sky_top_color=Color("8b9bad") if C.LIGHT else Color("56657a")
    sky.sky_horizon_color=Color("e6ebf0") if C.LIGHT else Color("a9b6c5")
    sky.ground_horizon_color=Color("b8c0c9") if C.LIGHT else Color("525c68")
    sky.ground_bottom_color=Color("8c949d") if C.LIGHT else Color("1f242b")
    air.sky=Sky.new()
    air.sky.sky_material=sky
    air.ambient_light_source=Environment.AMBIENT_SOURCE_SKY
    air.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
    air.tonemap_mode=Environment.TONE_MAPPER_AGX
    air.tonemap_exposure=1.12
    world.environment=air
    _render()
    queue_redraw()

func show_entry(row:Dictionary)->void:
    entry=row
    var present:bool=row.state!=REG.State.MISSING and row.problem!="unsafe"
    screen.visible=present and row.kind==REG.AIRCRAFT
    if row.kind==REG.LANDSCAPE:
        if present:_load_map()
        queue_redraw()
        return
    var path:String=row.folder+"/"+row.manifest.roles.exterior if present else ""
    if path==waiting and rig!=null:return
    _drop()
    waiting=path
    queue_redraw()
    if path.is_empty():return
    if ResourceLoader.load_threaded_request(path,"PackedScene")!=OK:waiting=""
    set_process(true)

func _drop()->void:
    if rig!=null:
        rig.queue_free()
        rig=null
    held=null

func _process(_dt:float)->void:
    if decoder!=null and not decoder.is_alive():
        var image:Image=decoder.wait_to_finish()
        decoder=null
        if image!=null:map_picture=ImageTexture.create_from_image(image)
        queue_redraw()
    if waiting.is_empty() or rig!=null:return
    match ResourceLoader.load_threaded_get_status(waiting):
        ResourceLoader.THREAD_LOAD_LOADED:
            held=ResourceLoader.load_threaded_get(waiting)
            _place()
        ResourceLoader.THREAD_LOAD_FAILED,ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
            waiting=""
            queue_redraw()

func _place()->void:
    rig=RIG.new()
    rig.source=waiting
    stage.add_child(rig)
    if not rig.open(entry.id):
        _drop()
        return
    var lowest:=INF
    for mesh:MeshInstance3D in rig.find_children("*","MeshInstance3D",true,false):
        if mesh.is_visible_in_tree() and mesh.mesh!=null:lowest=minf(lowest,(mesh.global_transform*mesh.get_aabb()).position.y)
    floor_.position=Vector3(rig.framing_center.x,lowest if is_finite(lowest) else -2.,rig.framing_center.z)
    (floor_.mesh as PlaneMesh).size=Vector2.ONE*rig.framing_radius*7.
    var key:=stage.get_node("Key") as DirectionalLight3D
    key.directional_shadow_max_distance=rig.framing_radius*9.
    _fit()

func _fit()->void:
    if size.x<2. or size.y<2.:return
    var density:=clampf(get_viewport().get_final_transform().get_scale().x,.5,3.) if is_inside_tree() else 1.
    stage.size=Vector2i(size*density)
    _render()
    queue_redraw()

func _render()->void:
    if rig==null or stage.size.y<2:return
    # Fit the sphere around the airframe to the narrower side.
    var half:=deg_to_rad(camera.fov*.5)
    var across:=atan(tan(half)*stage.size.x/stage.size.y)
    var distance:=rig.framing_radius/sin(minf(half*1.5,across))*.97
    var direction:=Vector3(sin(azimuth)*cos(elevation),sin(elevation),cos(azimuth)*cos(elevation))
    # Room for the title below the aircraft.
    var target:=rig.framing_center-Vector3.UP*rig.framing_radius*.10
    camera.far=distance+rig.framing_radius*8.
    camera.look_at_from_position(target+direction*distance,target)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _gui_input(event:InputEvent)->void:
    if rig==null:return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        dragging=event.pressed
        accept_event()
    elif event is InputEventMouseMotion and dragging:
        azimuth=wrapf(azimuth-event.relative.x*.0072,-PI,PI)
        elevation=clampf(elevation+event.relative.y*.0056,-.35,1.35)
        _render()
        accept_event()

func _load_map()->void:
    if map_id==entry.key+entry.version:return
    map_id=entry.key+entry.version
    map_picture=null
    var folder:String=entry.folder
    var maps:=MAPS.installed(folder).filter(func(m):return m.id==entry.id)
    map_about=maps[0] if not maps.is_empty() else {}
    var rows:Variant=JSON.parse_string(FileAccess.get_file_as_string(folder+"/"+entry.manifest.roles.airfields))
    map_fields=MAPS.airports(map_about,rows) if rows is Array and not map_about.is_empty() else []
    for item in map_fields:item.merge({"lat":rows[item.runway].lat,"lon":rows[item.runway].lon})
    if not entry.manifest.roles.has("preview"):return
    if decoder!=null:decoder.wait_to_finish()
    decoder=Thread.new()
    decoder.start(_decode.bind(folder+"/"+entry.manifest.roles.preview))
    set_process(true)

static func _decode(path:String)->Image:
    var image:=Image.load_from_file(path)
    if image!=null and image.get_width()>2400:image.resize(2400,roundi(2400.*image.get_height()/image.get_width()),Image.INTERPOLATE_TRILINEAR if image.has_mipmaps() else Image.INTERPOLATE_BILINEAR)
    return image

func _draw()->void:
    draw_rect(Rect2(Vector2.ZERO,size),C.CANVAS)
    if entry.is_empty():return
    if entry.kind!=REG.LANDSCAPE:
        if rig==null and waiting.is_empty():_without()
        return
    if map_picture==null or map_about.is_empty() or entry.state==REG.State.MISSING:
        if decoder==null:_without()
        return
    # The picture covers bounds_deg. Fit the charted part to the panel.
    var whole:Dictionary=map_about.bounds_deg
    var chart:Dictionary=map_about.chart
    var pixels:=Vector2(map_picture.get_size())
    var degree:=Vector2(pixels.x/(whole.east-whole.west),pixels.y/(whole.north-whole.south))
    var area:=Rect2(Vector2(chart.west-whole.west,whole.north-chart.north)*degree,Vector2(chart.east-chart.west,chart.north-chart.south)*degree)
    # One degree of longitude is shorter than one of latitude.
    var narrow:=cos(deg_to_rad((chart.north+chart.south)*.5))
    var ratio:=size.x/size.y*degree.x/(degree.y*narrow)
    var crop:=area
    if area.size.x/area.size.y>ratio:crop.size.x=area.size.y*ratio
    else:crop.size.y=area.size.x/ratio
    crop.position=area.position+(area.size-crop.size)*.5
    draw_texture_rect_region(map_picture,Rect2(Vector2.ZERO,size),crop)
    for item in map_fields:
        var at:Vector2=(Vector2(item.lon-whole.west,whole.north-item.lat)*degree-crop.position)/crop.size*size
        if not Rect2(Vector2.ZERO,size).grow(-6.).has_point(at):continue
        draw_rect(Rect2(at-Vector2(4.,4.),Vector2(8.,8.)),Color("0f1419c0"))
        draw_rect(Rect2(at-Vector2(2.5,2.5),Vector2(5.,5.)),Color.WHITE)

# The details below say why. The outline is a separate file and may be
# here when the model is not.
func _without()->void:
    var room:=Rect2(0.,0.,size.x,size.y-112.)
    var line:=room.get_center().y
    var plan:=PARTS.outline(entry,1000)
    if plan!=null:
        var extent:=plan.get_size()
        var fit:=extent*minf(room.size.x*.56/extent.x,room.size.y*.5/extent.y)
        draw_texture_rect(plan,Rect2(room.get_center()-Vector2(fit.x*.5,fit.y*.5+18.),fit),false,C.RULE)
        line+=fit.y*.5+22.
    draw_multiline_string(C.font(),Vector2(32.,line),WORDS.say("no_preview"),HORIZONTAL_ALIGNMENT_CENTER,size.x-64.,17,2,C.MUTED)

func _exit_tree()->void:
    if decoder!=null:
        decoder.wait_to_finish()
        decoder=null
