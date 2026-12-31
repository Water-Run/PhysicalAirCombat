# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Shows the component itself: the baked exterior in a small stage, or the
## map picture with the airfields from its own table. Nothing is shown for
## a component whose files are not here. An aircraft stands on a compass
## rose and turns slowly until someone takes hold of it.
const C=preload("res://carbon.gd")
const RIG=preload("res://rig.gd")
const REG=preload("res://components/registry.gd")
const MAPS=preload("res://map_packages.gd")
const WORDS=preload("res://launcher/words.gd")
const PARTS=preload("res://launcher/parts.gd")
const MOTION=preload("res://motion.gd")
const GUIDE=preload("res://airfield_guide.gd")
const START:=Vector2(-2.33,.26)
# Radians per second, and seconds of rest before the turn resumes.
const CRUISE:=.085
const REST:=2.6
var stage:SubViewport
var screen:=TextureRect.new()
var camera:=Camera3D.new()
var world:=WorldEnvironment.new()
var floor_:=MeshInstance3D.new()
var rig:RIG
var entry:Dictionary={}
var waiting:=""
var held:PackedScene
var rose:=MeshInstance3D.new()
var paint:=ShaderMaterial.new()
var glow:GradientTexture2D
var azimuth:=START.x
var elevation:=START.y
var spin:=0.
var closeness:=1.
var wanted:=1.
var untouched:=REST
var dragging:=false
# Set while the page itself moves. The aircraft holds still then.
var held_still:=false
var leaving:Node3D
var map_age:=0.
var pointed:=-1
var map_picture:Texture2D
var map_id:=""
var map_fields:Array=[]
var map_about:Dictionary={}
var decoder:Thread

# Ticks every ten degrees, longer ones every thirty, a pointer at the nose.
const ROSE:="""shader_type spatial;
render_mode unshaded,blend_mix,depth_draw_never,cull_disabled,shadows_disabled;
uniform vec4 ink:source_color;
uniform vec4 pool:source_color;
void fragment(){
    vec2 p=(UV-.5)*2.8;
    float r=length(p);
    float w=max(fwidth(r)*.62,.0005);
    float turn=atan(p.x,p.y)/6.2831853+.5;
    // The line keeps to about a pixel and a half at any size.
    float ten=abs(fract(turn*36.+.5)-.5)/36.*6.2831853*r;
    float thirty=abs(fract(turn*12.+.5)-.5)/12.*6.2831853*r;
    float line=1.-smoothstep(w*.7,w*1.7,abs(r-1.));
    float inner=(1.-smoothstep(w*.7,w*1.7,abs(r-.62)))*.45;
    float small=(1.-smoothstep(w*.7,w*1.7,ten))*step(.965,r)*step(r,1.);
    float large=(1.-smoothstep(w*.9,w*2.1,thirty))*step(.925,r)*step(r,1.);
    float marks=max(max(line,inner),max(small*.8,large));
    float light=exp(-r*r*2.6);
    vec4 tone=mix(vec4(pool.rgb,pool.a*light),ink,marks*ink.a);
    ALBEDO=tone.rgb;
    ALPHA=max(pool.a*light,marks*ink.a);
}
"""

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
    # The first plane carries the light on the floor and the rose, the
    # second only the shadow.
    var marks:=Shader.new()
    marks.code=ROSE
    paint.shader=marks
    rose.mesh=PlaneMesh.new()
    rose.material_override=paint
    stage.add_child(rose)
    var catcher:=Shader.new()
    catcher.code="shader_type spatial;\nrender_mode shadow_to_opacity,blend_mix,depth_draw_never;\nvoid fragment(){ALBEDO=vec3(0.);}\n"
    var shadow:=ShaderMaterial.new()
    shadow.shader=catcher
    shadow.render_priority=1
    floor_.mesh=PlaneMesh.new()
    floor_.material_override=shadow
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
    paint.set_shader_parameter("ink",Color(C.PALE,.55 if C.LIGHT else .5))
    # A light page needs no pool of light, the paper is bright enough.
    paint.set_shader_parameter("pool",Color("6f88a800") if C.LIGHT else Color("6f88a83a"))
    glow=GradientTexture2D.new()
    glow.width=256
    glow.height=256
    glow.fill=GradientTexture2D.FILL_RADIAL
    glow.fill_from=Vector2(.5,.44)
    glow.fill_to=Vector2(1.02,.72)
    glow.gradient=Gradient.new()
    glow.gradient.set_color(0,Color("ffffff") if C.LIGHT else C.CANVAS.lerp(C.PALE,.15))
    glow.gradient.set_color(1,C.CANVAS)
    glow.gradient.interpolation_mode=Gradient.GRADIENT_INTERPOLATE_CUBIC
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
    if is_instance_valid(leaving):leaving.queue_free()
    leaving=null
    if rig!=null:
        # Still drawn while it fades. The next one may take a moment.
        if MOTION.still():rig.queue_free()
        else:
            leaving=rig
            var from:=screen.modulate.a
            MOTION.run(screen,&"fade",func(t:float):
                screen.modulate.a=from*(1.-t)
                if t>=1.:_gone(),MOTION.QUICK)
        rig=null
    held=null

func _gone()->void:
    if is_instance_valid(leaving):leaving.queue_free()
    leaving=null

func _process(dt:float)->void:
    if decoder!=null and not decoder.is_alive():
        var image:Image=decoder.wait_to_finish()
        decoder=null
        if image!=null:map_picture=ImageTexture.create_from_image(image)
        map_age=1e3 if MOTION.still() else 0.
        queue_redraw()
    if entry.get("kind","")==REG.LANDSCAPE and map_picture!=null and map_age<MOTION.SLOW+1.:
        map_age+=minf(dt,.05)
        queue_redraw()
    if not waiting.is_empty() and rig==null:
        match ResourceLoader.load_threaded_get_status(waiting):
            ResourceLoader.THREAD_LOAD_LOADED:
                if is_instance_valid(leaving):return
                held=ResourceLoader.load_threaded_get(waiting)
                _place()
            ResourceLoader.THREAD_LOAD_FAILED,ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
                waiting=""
                queue_redraw()
    _turn(minf(dt,.05))

# Hands lead, momentum follows, the slow turn returns by itself.
func _turn(dt:float)->void:
    if rig==null or not screen.visible or held_still or MOTION.still():return
    var before:=Vector3(azimuth,elevation,closeness)
    if not dragging:
        untouched+=dt
        var aim:=CRUISE if untouched>=REST and get_window().has_focus() else 0.
        spin=lerpf(spin,aim,1.-exp(-dt*(1.2 if aim>0. else 3.4)))
        if absf(spin)<.0004:spin=0.
        azimuth=wrapf(azimuth+spin*dt,-PI,PI)
        if untouched>=REST:elevation=lerpf(elevation,clampf(elevation,.12,.55),1.-exp(-dt*.8))
    closeness=lerpf(closeness,wanted,1.-exp(-dt*11.))
    if absf(closeness-wanted)<.0005:closeness=wanted
    if before!=Vector3(azimuth,elevation,closeness):_render()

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
    rose.position=floor_.position-Vector3.UP*.004*rig.framing_radius
    # The rose spans 2.8 of its own radii.
    (rose.mesh as PlaneMesh).size=Vector2.ONE*rig.framing_radius*1.12*2.8
    azimuth=START.x
    elevation=START.y
    closeness=1.
    wanted=1.
    spin=0.
    untouched=REST-.9
    if not MOTION.still():
        MOTION.run(screen,&"fade",func(t:float):screen.modulate.a=t,MOTION.MEDIUM,MOTION.ENTRANCE)
        MOTION.run(self,&"approach",func(t:float):
            if dragging:return
            azimuth=START.x-.32*(1.-t)
            closeness=1.+.07*(1.-t)
            _render(),MOTION.SLOW,MOTION.ENTRANCE)
    else:screen.modulate.a=1.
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
    var distance:=rig.framing_radius/sin(minf(half*1.5,across))*.97*closeness
    var direction:=Vector3(sin(azimuth)*cos(elevation),sin(elevation),cos(azimuth)*cos(elevation))
    # Room for the title below the aircraft.
    var target:=rig.framing_center-Vector3.UP*rig.framing_radius*.10
    camera.far=distance+rig.framing_radius*8.
    camera.look_at_from_position(target+direction*distance,target)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseMotion and entry.get("kind","")==REG.LANDSCAPE:_point(event.position)
    if rig==null:return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        dragging=event.pressed
        untouched=0.
        if dragging:
            MOTION.stop(self,&"approach")
            spin=0.
        mouse_default_cursor_shape=Control.CURSOR_DRAG if dragging else Control.CURSOR_ARROW
        accept_event()
    elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
        wanted=clampf(wanted*(.92 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./.92),.42,1.25)
        untouched=0.
        if MOTION.still():
            closeness=wanted
            _render()
        accept_event()
    elif event is InputEventMouseMotion and dragging:
        azimuth=wrapf(azimuth-event.relative.x*.0072,-PI,PI)
        spin=clampf(-event.velocity.x*.0072*.45,-2.4,2.4)
        untouched=0.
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
    for item in map_fields:item.merge({"lat":rows[item.runway].lat,"lon":rows[item.runway].lon,"name":rows[item.runway].name})
    pointed=-1
    # Names in the player's language. The simulator reads the same tables.
    if GUIDE.places.is_empty() and FileAccess.file_exists(folder+"/airfield-guide/places.json"):GUIDE.install(folder)
    if not entry.manifest.roles.has("preview"):return
    if decoder!=null:decoder.wait_to_finish()
    decoder=Thread.new()
    decoder.start(_decode.bind(folder+"/"+entry.manifest.roles.preview))
    set_process(true)

static func _decode(path:String)->Image:
    var image:=Image.load_from_file(path)
    if image!=null and image.get_width()>2400:image.resize(2400,roundi(2400.*image.get_height()/image.get_width()),Image.INTERPOLATE_TRILINEAR if image.has_mipmaps() else Image.INTERPOLATE_BILINEAR)
    return image

# Names the airfield under the pointer.
func _point(at:Vector2)->void:
    var best:=-1
    var near:=16.
    for i in map_fields.size():
        var place:Vector2=map_fields[i].get("shown",Vector2.INF)
        if place.distance_to(at)<near:
            near=place.distance_to(at)
            best=i
    if best!=pointed:
        pointed=best
        queue_redraw()

func _draw()->void:
    draw_texture_rect(glow,Rect2(Vector2.ZERO,size),false)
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
    # Settles onto the map from a little closer, then the airfields appear.
    var settle:=MOTION.curve(map_age/MOTION.SLOW,MOTION.ENTRANCE)
    crop=crop.grow_individual(-.035*crop.size.x*(1.-settle),-.035*crop.size.y*(1.-settle),-.035*crop.size.x*(1.-settle),-.035*crop.size.y*(1.-settle))
    draw_texture_rect_region(map_picture,Rect2(Vector2.ZERO,size),crop,Color(1.,1.,1.,MOTION.curve(map_age/MOTION.MEDIUM,MOTION.ENTRANCE)))
    for i in map_fields.size():
        var item:Dictionary=map_fields[i]
        var at:Vector2=(Vector2(item.lon-whole.west,whole.north-item.lat)*degree-crop.position)/crop.size*size
        if not Rect2(Vector2.ZERO,size).grow(-6.).has_point(at):
            item.erase("shown")
            continue
        item["shown"]=at
        var due:=MOTION.SHORT+.6*i/maxf(1.,map_fields.size())
        var grown:=MOTION.curve((map_age-due)/MOTION.MEDIUM,MOTION.ENTRANCE)
        if grown<=0.:continue
        var half:=4.*grown
        draw_rect(Rect2(at-Vector2.ONE*half,Vector2.ONE*half*2.),Color("0f1419c0"))
        draw_rect(Rect2(at-Vector2.ONE*half*.62,Vector2.ONE*half*1.24),Color.WHITE)
        if grown<1.:draw_arc(at,4.+16.*grown,0.,TAU,28,Color(1.,1.,1.,.55*(1.-grown)),1.5,true)
    if pointed>=0 and pointed<map_fields.size() and map_fields[pointed].has("shown"):_tag(map_fields[pointed])

func _tag(item:Dictionary)->void:
    var at:Vector2=item.shown
    var text:=GUIDE.field_name(item,true)
    var wide:=C.font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+20.
    var box:=Rect2(at+Vector2(12.,-15.),Vector2(wide,30.))
    if box.end.x>size.x-8.:box.position.x=at.x-12.-wide
    draw_arc(at,9.,0.,TAU,32,Color.WHITE,2.,true)
    draw_rect(box,Color("161616e6"))
    draw_rect(Rect2(box.position,Vector2(2.,box.size.y)),C.MEDIA_ACCENT)
    draw_string(C.font(),box.position+Vector2(11.,21.),text,HORIZONTAL_ALIGNMENT_LEFT,-1,16,C.ON_MEDIA)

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
