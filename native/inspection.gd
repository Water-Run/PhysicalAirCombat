# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Independent render-only copy. Selection and orbit never issue flight inputs.
const C=preload("res://carbon.gd")
const RIG=preload("res://rig.gd")
const PARTS:=["中央机身","座舱与前机身","后机身","左翼根","右翼根","左外翼","右外翼",
    "左发动机","右发动机","左平尾","右平尾","左垂尾","右垂尾","前起落架","左主起落架","右主起落架"]
const OK:=Color("67d3bf")
const LOST:=Color("8b909b")
const FIRE:=Color("ff646e")
const WET:=Color("42beff")
const HURT:=Color("ffb54d")
const ALERT:=Color("ffbc6a")
const ICON=preload("res://shaders/status_map.gdshader")
static var tint_shader:Shader
signal picked(index:int)
var stage:SubViewport
var cam:Camera3D
var mesh:RIG
var picture:TextureRect
var inventory:Dictionary={}
var state:Dictionary
var selected:=0
var surfaces:Array=[]
var yaw:=-.911
var elev:=.64
var zoom:=1.
var center:Vector3
var length_:float
var drag:=false
var distance:=0.
var candidates:Array=[]
var last_click:=Vector2(-200.,-200.)
var cycle:=0

static func label(idx:int,model:String)->String:
    if model=="F-20" and idx==7:return "发动机"
    if model=="F-20" and idx==11:return "垂尾"
    if idx>=24:return "挂点 %02d"%(idx-23)
    return PARTS[idx] if idx>=0 and idx<PARTS.size() else "组件 %d"%idx

static func code(status:Dictionary)->int:
    if status.get("detached",false):return 4
    if float(status.get("fire",0.))>.005:return 3
    if float(status.get("water",0.))>.05 or float(status.get("ingestion",0.))>.17:return 2
    if float(status.get("health",1.))<.977 or float(status.get("mount",1.))<.977:return 1
    return 0

static func tint(status:Dictionary)->Color:
    return [OK,HURT,WET,FIRE,LOST][code(status)]

static func status_text(status:Dictionary)->String:
    return ["正常","受损","进水","起火","脱落"][code(status)]

static func group_data(data:Dictionary,rows:Array)->Dictionary:
    var parts:Dictionary={}
    for row in rows:parts[int(row.id)]=row.duplicate()
    for row in data.own.damage:
        var i:=int(row.id)
        if not parts.has(i):parts[i]={}
        parts[i].merge(row,true)
    for i in 13:
        if data.own.id=="F-20" and i in [8,12]:continue
        if not parts.has(i):parts[i]={"id":i}
    if int(data.own.end)==6:
        for idx in parts:parts[idx].detached=true
    var intake:Array=data.state.get("ingestion",[])
    for i in mini(intake.size(),data.own.motors.size()):
        if parts.has(7+i):parts[7+i].ingestion=intake[i]
    return parts

static func warning(parts:Dictionary)->int:
    var worst:=-1
    var score:=.0
    for i in parts:
        var row:Dictionary=parts[i]
        var kind:=code(row)
        if not kind:continue
        var level:float=[0.,20.,60.,99.,71.][kind]+(1.-float(row.get("health",1.)))*8.
        if i<3:level+=5.
        if i>=24:level-=15.
        if level>score:
            score=level
            worst=int(i)
    return worst

static func icon(ui:Control,profiles:Array,parts:Dictionary,n:int,rect:Rect2)->void:
    if n>=profiles.size():return
    var tex:=TextureRect.new()
    tex.texture=profiles[n]
    tex.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    tex.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    tex.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var fill:=ShaderMaterial.new()
    fill.shader=ICON
    var colors:=PackedColorArray([Color.TRANSPARENT])
    for i in 13:
        var row:Dictionary=parts.get(i,{})
        colors.append(tint(row) if code(row)>0 else Color("729eaf"))
    fill.set_shader_parameter("parts",colors)
    tex.material=fill
    C.place(ui,tex,rect.position.x,rect.position.y,rect.size.x,rect.size.y)

func open(snapshot:Dictionary,parts:Dictionary,values:PackedFloat32Array,index:int)->void:
    state=snapshot
    inventory=parts
    mouse_filter=MOUSE_FILTER_STOP
    mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    stage=SubViewport.new()
    stage.own_world_3d=true
    stage.transparent_bg=true
    stage.msaa_3d=Viewport.MSAA_4X
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE
    add_child(stage)
    var studio:=WorldEnvironment.new()
    studio.environment=Environment.new()
    studio.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    studio.environment.ambient_light_color=Color("ddedff")
    studio.environment.ambient_light_energy=.64
    stage.add_child(studio)
    var key:=DirectionalLight3D.new()
    key.rotation_degrees=Vector3(-42,-63,12)
    key.light_energy=1.14
    stage.add_child(key)
    cam=Camera3D.new()
    cam.current=true
    cam.near=.04
    stage.add_child(cam)
    mesh=RIG.new()
    stage.add_child(mesh)
    if not mesh.open(state.own.id):return
    var bounds:Array=mesh.asset.get_meta("extent")
    center=(RIG.vec(bounds[0])+RIG.vec(bounds[1]))*.5
    center.y=.07
    length_=float(bounds[1][2])-float(bounds[0][2])
    mesh.load_field(values)
    mesh.pose(state.own,state.state.time,state.state)
    for node in mesh.internal:node.show()
    for jet in mesh.emitters:jet.frame.hide()
    for idx in inventory:
        if inventory[idx].get("detached",false) and idx<mesh.parts.size() and mesh.parts[idx]!=null:
            mesh.parts[idx].visible=true
    if tint_shader==null:
        tint_shader=Shader.new()
        var source:String=RIG.SKIN.code.replace("uniform vec3 pigment","uniform vec4 status_tint : source_color;\nuniform vec3 pigment")
        tint_shader.code=source.substr(0,source.rfind("}"))+"""
    ALBEDO=mix(ALBEDO,status_tint.rgb,.7);
    ROUGHNESS=.65; METALLIC=.13; CLEARCOAT=0.;
    EMISSION=status_tint.rgb*.234;
    float edge=pow(1.-abs(dot(NORMAL,VIEW)),2.);
    ALPHA=min(.95,status_tint.a+.29*edge);
}"""
    _surfaces(mesh.asset,0,false)
    picture=TextureRect.new()
    C.full(self,picture)
    picture.texture=stage.get_texture()
    picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
    resized.connect(_position)
    select(index)
    _position()

func _surfaces(node:Node3D,parent_part:int,inside:bool)->void:
    var part:=int(node.get_meta("part",parent_part))
    if part<0:part=parent_part
    var inner:bool=inside or bool(node.get_meta("internals",false))
    if node is Light3D:
        node.hide()
    if node is MeshInstance3D and node.mesh!=null:
        var coat:Material=node.get_active_material(0)
        if coat is ShaderMaterial and coat.shader==RIG.SKIN:
            var shade:=ShaderMaterial.new()
            shade.shader=tint_shader
            for uniform_ in RIG.SKIN.get_shader_uniform_list():
                var value=coat.get_shader_parameter(uniform_.name)
                if value!=null:shade.set_shader_parameter(uniform_.name,value)
            node.material_override=shade
            surfaces.append({"node":node,"shade":shade,"part":part,"internal":inner,"tri":null})
        else:
            node.hide()
    for child in node.get_children():
        if child is Node3D:_surfaces(child,part,inner)

func select(index:int)->void:
    selected=index
    for item in surfaces:
        var part:int=item.part
        var status:Dictionary=inventory.get(part,{})
        var color:=tint(status)
        var severity:=code(status)
        if severity==0:color=Color("91b8d2") if not item.internal else OK
        if part==index and severity==0:color=Color("39c6ff")
        color.a=.77 if part==index else .095 if severity==4 else .576 if item.internal or severity>0 else .21
        item.shade.set_shader_parameter("status_tint",color)
    if stage:stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _position()->void:
    if not is_instance_valid(cam) or size.y<=0:return
    var scale:=clampf(get_window().size.x/maxf(1.,get_viewport_rect().size.x),1.,1.6)
    stage.size=Vector2i((size*scale).max(Vector2(4.,4.)))
    var direction:=Vector3(sin(yaw)*cos(elev),sin(elev),-cos(yaw)*cos(elev))
    cam.set_orthogonal(length_*maxf(.885,1.21*size.y/size.x)*zoom,.01,length_*10.)
    cam.look_at_from_position(center+direction*length_*2.,center,Vector3.UP)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func pick(pos:Vector2)->void:
    var uv:=pos/size*Vector2(stage.size)
    var origin:=cam.project_ray_origin(uv)
    var dir:=cam.project_ray_normal(uv)
    var hits:Dictionary={}
    for item in surfaces:
        var node:MeshInstance3D=item.node
        if not node.is_visible_in_tree():continue
        var inverse:=node.global_transform.affine_inverse()
        var start:=inverse*origin
        var ray:=(inverse.basis*dir).normalized()
        if node.get_aabb().grow(.005).intersects_ray(start,ray)==null:continue
        if item.tri==null:item.tri=node.mesh.generate_triangle_mesh()
        if item.tri==null:continue
        var hit:Dictionary=item.tri.intersect_ray(start,ray)
        if hit.is_empty():continue
        var dist:=origin.distance_squared_to(node.global_transform*Vector3(hit.position))
        hits[item.part]=minf(dist,hits.get(item.part,INF))
    if hits.is_empty():return
    var sequence:=hits.keys()
    sequence.sort_custom(func(a,b):return hits[a]<hits[b])
    cycle=(cycle+1)%sequence.size() if last_click.distance_to(pos)<6. and candidates==sequence else 0
    candidates=sequence
    last_click=pos
    var idx:=int(sequence[cycle])
    select(idx)
    picked.emit(idx)

func _gui_input(e:InputEvent)->void:
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_LEFT:
            if not e.pressed and drag and distance<4.:pick(e.position)
            drag=e.pressed
            distance=0.
        if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            zoom=clampf(zoom*(.867 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.154),.37,2.)
            _position()
    if e is InputEventMouseMotion and drag:
        distance+=e.relative.length()
        yaw+=e.relative.x*.008
        elev=clampf(elev+e.relative.y*.008,-1.507,1.507)
        _position()
    if e is InputEventScreenDrag:
        yaw+=e.relative.x*.008
        elev=clampf(elev+e.relative.y*.008,-1.507,1.507)
        _position()
