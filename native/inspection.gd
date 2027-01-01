# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Independent render-only copy. Selection and orbit never issue flight inputs.
const C=preload("res://carbon.gd")
const RIG=preload("res://rig.gd")
const SECTION=preload("res://fuel_section.gd")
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
var selected:=-1
var reference_stage:SubViewport
var reference_camera:Camera3D
var diagram:TextureRect
var outlines:Array=[]
var outline_members:Dictionary={}
var projections:Dictionary={}
var selected_component:=-1
var surfaces:Array=[]
var yaw:=-.911
var elev:=.64
var zoom:=1.
var center:Vector3
var rest_center:Vector3
var focused:=false
var section_open:=false
var section_fraction:=.59
var section_axis:=Vector3.LEFT
var cut_faces:Array=[]
var wall_parts:Dictionary={}
var primary_pump:=-1
var length_:float
var drag:=false
var distance:=0.
var candidates:Array=[]
var last_click:=Vector2(-200.,-200.)
var cycle:=0

const PALETTE:=[OK,Color("b8e56a"),Color("f9cc49"),Color("ff8a41"),Color("e654a3"),WET,FIRE,LOST,Color("da664d")]
const CAPTIONS:=["正常","轻损","受损","重损","失效","进水","起火","脱落","解体"]
const CREW:=1000
const CHILD:=2000
const EQUIPMENT:={"radar":"机首雷达","irst":"红外搜索与跟踪","power":"配电母线","battery":"蓄电池",
    "battery2":"二号蓄电池","battery3":"APU 蓄电池",
    "generator1":"一号发电机","generator2":"二号发电机","generator3":"三号发电机","generator4":"四号发电机",
    "weather_radar":"气象雷达","tank1":"左翼油箱","tank2":"右翼油箱",
    "tank3":"中央油箱","hydraulic1":"一号液压管路","hydraulic2":"二号液压管路"}
const NODES:={"roll spoiler":"横滚扰流板","flap":"后缘襟翼","aileron":"副翼","leading edge":"前缘缝翼","tip":"翼尖端板与灯具",
    "flap actuator":"襟翼作动器","rudder":"方向舵","stabilator":"全动平尾","canard":"鸭翼","foreplane":"前翼","intake ramp":"进气调节板",
    "louvre":"辅助进气门","front fan":"进气风扇","variable nozzle":"可调喷管","hinged door":"支柱舱门",
    "forward leaf":"前舱门","inner leaf":"内舱门","gear swing":"收放支柱","oleo":"油气减震支柱",
    "wheel":"轮轴与轮胎","airframe frames":"内部承力骨架","canopy hinge":"活动座舱盖","cockpit sill":"座舱围框",
    "fuel compartment structure":"油箱托架与隔框",
    "internal intake duct":"机内进气管","centre keel web":"中央龙骨腹板",
    "exterior cockpit":"座舱设备","ejection seat":"弹射座椅","landing fixture":"着陆灯组件",
    "intake cone":"进气锥","taxi fixture":"滑行灯组件","airbrake":"减速板","dorsal brake":"机背减速板","inlet cowl":"活动进气口","brake piston":"减速板活塞杆","brake cylinder":"减速板作动筒","fan case":"风扇机匣",
    "compressor":"压气机","combustor":"燃烧室","turbine":"涡轮","afterburner":"加力筒",
    "drive shaft":"传动轴","store":"挂载与释放机构","jet pipe":"尾喷管","hub":"轮毂"}
var components:Dictionary={}
var tank_sections:Dictionary={}
var piece_counts:Dictionary={}
var wreck:MultiMeshInstance3D

const SINGLE_FIN:=["F-20","F-5A","J-7G","J-10A","J-12","B737-800","A340-313","Trident-1E","F-CK-1A","J-8I","B-52H","H-6N","Lightning-F6","Mirage-2000-5","Su-15TM"]
static func label(idx:int,model:String)->String:
    if idx==-1:return "整机概览"
    if idx>=CREW:return "飞行员" if idx==CREW else "机组成员 %d"%(idx-CREW+1)
    if model=="J-10A" and idx in [9,10]:return "左鸭翼" if idx==9 else "右鸭翼"
    if model in SINGLE_FIN and idx==11:return "垂尾"
    if idx in [7,8] or (idx>=16 and idx<24):
        return preload("res://aircraft_inventory.gd").engine_name(model,idx-7 if idx<16 else idx-14)
    if idx==35 and model=="A340-313":return "中央起落架"
    if model=="An-22":
        const ANTEI:={14:"左前主轮架",15:"右前主轮架",35:"左中主轮架",36:"右中主轮架",37:"左后主轮架",38:"右后主轮架"}
        if ANTEI.has(idx):return ANTEI[idx]
    if model=="B-52H":
        const SUPPORTS:={13:"左前主轮架",35:"右前主轮架",14:"左后主轮架",15:"右后主轮架",36:"左外翼辅助轮",37:"右外翼辅助轮"}
        if SUPPORTS.has(idx):return SUPPORTS[idx]
    if idx>=24:return preload("res://aircraft_inventory.gd").role_name(model,idx-24)
    return PARTS[idx] if idx>=0 and idx<PARTS.size() else "组件 %d"%idx

static func control_loss(p:Dictionary,_s:Dictionary)->String:
    if int(p.end)==6 or p.get("escape",{}).get("launched",false):return ""
    var lost_left:=false
    var lost_right:=false
    for part in p.get("damage",[]):
        if not part.detached:continue
        if int(part.id)==3:lost_left=true
        if int(part.id)==4:lost_right=true
    if lost_left and lost_right:return "双侧主翼脱落"
    if lost_left or lost_right:return "左主翼脱落" if lost_left else "右主翼脱落"
    if int(p.end)==1:
        for piece in p.get("damage",[]):
            if piece.detached and int(piece.id) in [1,2]:return label(int(piece.id),p.id)+"脱离"
        return "机体已失去飞行能力"
    return ""

static func overall(packet:Dictionary,parts:Dictionary)->Dictionary:
    var p:Dictionary=packet.own
    var s:Dictionary=packet.state
    var report:={"health":s.get("integrity",p.get("integrity",1.)),"destroyed":int(p.end)==6}
    if report.destroyed:
        report.verdict="全损"
        report.level=8
        report.issue="机体解体"
        report.reason=report.issue
        return report
    # Structural integrity is mass weighted. A light control surface
    # carries authority out of proportion to its share of empty mass.
    var critical:=[]
    for idx in [3,4,5,6,9,10,11,12,2,1,0,7,8]:
        var piece:Dictionary=parts.get(idx,{})
        var removed:bool=piece.get("detached",false)
        var remaining:=minf(piece.get("health",1.),piece.get("mount",1.))
        var area_left:=1.-float(piece.get("lostSkin",0.))
        if not removed and minf(remaining,area_left)>=.54:continue
        var effect:="升力与滚转" if idx in [3,4,5,6] else "俯仰操纵" if idx in [9,10] else "方向稳定与舵效" if idx in [11,12] else "动力" if idx in [7,8] else "主承力结构"
        var problem:="脱落" if removed else "失效" if remaining<.18 else "重损"
        critical.append([label(idx,p.id)+problem,effect])
    if not critical.is_empty():
        report.issue=critical[0][0]
        report.function_loss=critical[0][1]
        if critical.size()>1:report.issue+=" 等%d处"%critical.size()
    var cause:=control_loss(p,s)
    if cause.contains("主翼"):
        report.issue=cause
        report.function_loss="升力与滚转"
        report.primary=3 if parts.get(3,{}).get("detached",false) else 4
    # An operational assessment only. A control failure, a dead pilot or a
    # single detached wing alone says nothing about the remaining structure.
    var separated:=0
    for index in [0,1,2,3,4]:
        var member:Dictionary=parts.get(index,{})
        if member.get("detached",false) or float(member.get("health",1.))<=.05:separated+=1
    if separated>=2 and float(report.health)<.30 or separated>=4:
        report.verdict="全损"
        report.level=8
        report.reason=report.get("issue","主承力结构解体")
    elif not cause.is_empty():
        report.reason=cause
        report.verdict="失控"
        report.level=4
    elif p.get("escape",{}).get("launched",false):
        report.verdict="离机"
        report.level=7
    elif int(p.end)==2:
        report.verdict="入水"
        report.level=5
    elif not critical.is_empty() and ("脱落" in report.issue or "失效" in report.issue):
        report.verdict="重损"
        report.reason=report.issue
        report.level=3
    elif parts.values().any(func(item):return item.get("fire",0.)>.01):
        report.verdict="起火"
        report.level=6
    elif not critical.is_empty():
        report.verdict="重损"
        report.reason=report.issue
        report.level=3
    elif s.get("crew",[]).any(func(person):return person.get("incapacitated",false) or person.get("dead",false)):
        report.verdict="机组失能"
        report.level=4
    elif parts.get(1,{}).get("openedM2",0.)>.0:
        var nose:Dictionary=parts[1]
        var area:float=nose.openedM2
        var half:Array=nose.get("half",[.6,.6,1.])
        var cross_section:=PI*float(half[0])*float(half[1])
        var major:bool=area>=.1*cross_section or float(nose.get("health",1.))<.54
        report.issue="前机身破口"
        report.verdict="重损" if major else "受损"
        report.level=3 if major else 2
    elif report.health>.995 and (s.get("broken",0)>0 or p.get("damage",[]).any(
        func(part):return part.get("plastic",0.)>0. or part.get("lostSkin",0.)>0. or part.get("openedM2",0.)>0.)):
        report.verdict="轻损"
        report.level=1
    return report

static func code(status:Dictionary)->int:
    if status.has("level"):return int(status.level)
    if status.get("destroyed",false):return 8
    if status.get("detached",false):return 7
    if float(status.get("fire",0.))>.005:return 6
    if float(status.get("water",0.))>.05 or float(status.get("ingestion",0.))>.17:return 5
    if status.has("seat"):
        if status.get("lost",false) or status.get("incapacitated",false):return 4
        if status.get("ejected",false):return 5
        if float(status.get("reserve",1.))<.36:return 3
    var quality:=minf(status.get("health",1.),status.get("mount",1.))
    if quality<.18:return 4
    if quality<.54:return 3
    if quality<.84:return 2
    if quality<.995 or status.get("plastic",0.)>0. or status.get("lostSkin",0.)>0. or status.get("openedM2",0.)>0.:return 1
    return 0

static func tint(status:Dictionary)->Color:
    return PALETTE[code(status)]

static func status_text(status:Dictionary)->String:
    if status.has("verdict"):return status.verdict
    if status.has("seat"):
        if status.get("lost",false):return "死亡"
        # A wound outlasts any load, so it is named before the strain of one.
        var hurt:=float(status.get("injury",0.))
        if int(status.get("condition",2))<2 and hurt>.05:return "重伤" if hurt>=.35 else "受伤"
        if status.has("condition"):return ["清醒","受迫","昏迷","死亡"][clampi(int(status.condition),0,3)]
        if status.get("incapacitated",false):return "昏迷"
        if float(status.get("reserve",1.))<.89:return "受迫"
        return "清醒"
    return CAPTIONS[code(status)]

static func group_data(data:Dictionary,rows:Array)->Dictionary:
    var parts:Dictionary={}
    for row in rows:parts[int(row.id)]=row.duplicate()
    for row in data.own.damage:
        var i:=int(row.id)
        if not parts.has(i):parts[i]={}
        parts[i].merge(row,true)
    if rows.is_empty():
        for extra in range(35,32+data.own.get("legs",[]).size()):
            if not parts.has(extra):parts[extra]={"id":extra}
        for i in 16:
            if (data.own.motors.size()==1 and i==8) or (i==12 and data.own.id in SINGLE_FIN):continue
            if not parts.has(i):parts[i]={"id":i}
    if int(data.own.end)==6:
        for idx in parts:parts[idx].merge({"destroyed":true,"detached":true,"health":0.,"mount":0.,"mass":0.},true)
    for person in data.state.get("crew",[]):parts[CREW+int(person.seat)]=person
    var intake:Array=data.state.get("ingestion",[])
    for i in mini(intake.size(),data.own.motors.size()):
        var slot:=7+i if i<2 else 14+i
        if parts.has(slot):parts[slot].ingestion=intake[i]
    return parts

static func warning(parts:Dictionary)->int:
    var worst:=-1
    var score:=.0
    for i in parts:
        var row:Dictionary=parts[i]
        var kind:=code(row)
        if not kind:continue
        var level:float=[0.,11.,25.,48.,65.,60.,99.,71.,112.][kind]+(1.-float(row.get("health",1.)))*8.
        if i<3:level+=5.
        if i>=CREW:level+=39.
        elif i>=24 and i<35:level-=15.
        if level>score:
            score=level
            worst=int(i)
    return worst

static func icon(ui:Control,profiles:Array,parts:Dictionary,n:int,rect:Rect2)->void:
    if n>=profiles.size():return
    var tex:=TextureRect.new()
    tex.texture=profiles[n]
    # The baked top-view rays arrive from +Y, with aircraft +X stored
    # downwards. With the nose pointing left, starboard belongs at the top.
    tex.flip_v=n==0
    tex.tooltip_text="俯视 · 机头向左" if n==0 else "侧视"
    tex.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    tex.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    tex.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var fill:=ShaderMaterial.new()
    fill.shader=ICON
    var colors:=PackedColorArray([Color.TRANSPARENT])
    for i in 24:
        var row:Dictionary=parts.get(i,{})
        var ink:=tint(row) if code(row)>0 else Color("729eaf")
        if row.get("detached",false):ink.a=.35
        colors.append(ink)
    fill.set_shader_parameter("parts",colors)
    tex.material=fill
    C.place(ui,tex,rect.position.x,rect.position.y,rect.size.x,rect.size.y)

# The two small views look into the same already posed worlds as the
# detailed inspection. Their fixed cameras redraw only when a snapshot
# or selection changes. No GPU readback, extra rig, or per-frame render.
func _project(source:SubViewport,top:bool)->SubViewport:
    var bounds:Array=mesh.asset.get_meta("extent")
    var lo:=RIG.vec(bounds[0])
    var hi:=RIG.vec(bounds[1])
    var span:float=hi.x-lo.x if top else hi.y-lo.y
    var midpoint:=(hi+lo)*.5
    var width:=length_*1.05
    var output:=SubViewport.new()
    output.world_3d=source.find_world_3d()
    output.transparent_bg=true
    output.size=Vector2i(360,maxi(48,ceili((span+length_*.05)*360./width)))
    output.render_target_update_mode=SubViewport.UPDATE_ONCE
    add_child(output)
    var eye:=Camera3D.new()
    output.add_child(eye)
    eye.keep_aspect=Camera3D.KEEP_WIDTH
    eye.set_orthogonal(width,.01,length_*6.)
    # Aircraft -Z points left. From above, right/starboard is screen up.
    var direction:=Vector3.UP if top else Vector3.LEFT
    eye.look_at_from_position(midpoint+direction*length_*2.,midpoint,Vector3.RIGHT if top else Vector3.UP)
    eye.current=true
    return output

func projection(ui:Control,top:bool,rect:Rect2)->void:
    if not projections.has(top):
        var pair:=[_project(stage,top)]
        if reference_stage!=null:pair.append(_project(reference_stage,top))
        projections[top]=pair
    var targets:Array=projections[top]
    for i in targets.size():
        var tex:=TextureRect.new()
        tex.name="Damage"+("Top" if top else "Side")+("Outline" if i else "")
        tex.texture=targets[i].get_texture()
        tex.tooltip_text="俯视 · 机头向左" if top else "侧视"
        tex.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        tex.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        tex.mouse_filter=Control.MOUSE_FILTER_IGNORE
        if i:tex.material=diagram.material
        C.place(ui,tex,rect.position.x,rect.position.y,rect.size.x,rect.size.y)

func _redraw_projections()->void:
    for pair in projections.values():
        for view in pair:view.render_target_update_mode=SubViewport.UPDATE_ONCE

func refresh(snapshot:Dictionary,parts:Dictionary,values:PackedFloat32Array)->void:
    state=snapshot
    inventory=parts
    mesh.restore_structure()
    mesh.load_field(values)
    mesh.pose(state.own,state.state.time,state.state)
    for node in mesh.internal:node.show()
    for jet in mesh.emitters:jet.frame.hide()
    if _missing_members()!=outline_members:
        for pair in projections.values():
            for view in pair:view.queue_free()
        projections.clear()
        if reference_stage!=null:
            reference_stage.queue_free()
            diagram.queue_free()
            reference_stage=null
            diagram=null
        outlines.clear()
        _detached_outline()
        _position()
    elif reference_stage!=null:
        var inverse:=mesh.asset.global_transform.affine_inverse()
        for pair in outlines:
            if is_instance_valid(pair[0]):pair[1].transform=inverse*pair[0].global_transform
        reference_stage.render_target_update_mode=SubViewport.UPDATE_ONCE
    select(selected,selected_component)
    if section_open:_cut()
    _redraw_projections()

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
    if int(state.own.end)==6:_wreckage()
    rest_center=center
    if tint_shader==null:
        tint_shader=Shader.new()
        # An opaque selected wall needs depth testing against its own
        # straps and fittings. Otherwise both sides of every hoop show
        # through the entire tank in the transparent pass.
        var source:String=RIG.SKIN.code.replace("render_mode cull_disabled,", "render_mode depth_prepass_alpha, cull_disabled,")
        source=source.replace("uniform vec3 pigment","uniform vec4 service_cut=vec4(0.);\nuniform vec3 pigment")
        source=source.replace("void fragment(){","void fragment(){\n    if(dot(service_cut,vec4(location,1.))>0.)discard;")
        source=source.replace("uniform vec3 pigment","uniform vec4 status_tint : source_color;\nuniform bool installed_selected=false;\nuniform vec3 pigment")
        tint_shader.code=source.substr(0,source.rfind("}"))+"""
    if(!installed_selected){
        ALBEDO=mix(ALBEDO,status_tint.rgb,fuel_fraction>=0.?.12:.7);
        ROUGHNESS=.65; METALLIC=.13; CLEARCOAT=0.;
        EMISSION=fuel_fraction>=0.?EMISSION:status_tint.rgb*.234;
    }else if(fuel_fraction<0.){
        EMISSION+=ALBEDO*.22;
    }
    float edge=pow(1.-abs(dot(NORMAL,VIEW)),2.);
    ALPHA=installed_selected?1.:min(.95,status_tint.a+(status_tint.a<.06?.065:.29)*edge);
}"""
    _surfaces(mesh.asset,0,false)
    # A primary pickup and a transfer screen are different physical
    # objects. Chamber numbering comes from the same installation list.
    var transfers:={}
    for entry in components.values():
        if entry.tag.begins_with("transfer"):transfers[entry.tag.trim_prefix("transfer").to_int()-1]=true
    for n in wall_parts:
        if not transfers.has(n):primary_pump=n
    for item in surfaces:
        if item.probe==-2:item.probe=primary_pump
    picture=TextureRect.new()
    C.full(self,picture)
    picture.texture=stage.get_texture()
    picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _detached_outline()
    resized.connect(_position)
    select(index)
    _position()

func _missing_members()->Dictionary:
    var members:={}
    if int(state.own.end)==6:return members
    for id in inventory:
        if id<0 or id>=mesh.parts.size() or mesh.parts[id]==null:continue
        var removed:bool=inventory[id].get("detached",false)
        # Keep whole-part outlines. For eroded solid sections draw just
        # the original cells that have actually left the carrier.
        var wing:bool=id in [3,4,5,6]
        if not removed and (not mesh.active_field or id>=24):continue
        if not removed and not wing and inventory[id].get("lostSkin",0.)<=0. and inventory[id].get("openedM2",0.)<=0.:continue
        members[id]=removed
    return members

func _detached_outline()->void:
    outline_members=_missing_members()
    if outline_members.is_empty():return
    var material:=StandardMaterial3D.new()
    material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    material.cull_mode=BaseMaterial3D.CULL_DISABLED
    for id in outline_members:
        var wing:bool=id in [3,4,5,6]
        var removed:bool=outline_members[id]
        if reference_stage==null:
            reference_stage=SubViewport.new()
            reference_stage.own_world_3d=true
            reference_stage.transparent_bg=true
            reference_stage.render_target_update_mode=SubViewport.UPDATE_ONCE
            reference_stage.msaa_3d=Viewport.MSAA_2X
            add_child(reference_stage)
            reference_camera=Camera3D.new()
            reference_camera.current=true
            reference_stage.add_child(reference_camera)
        var source:Node3D=mesh.parts[id]
        # Keep the posed outline independent of the material coordinates.
        # The auxiliary cameras render only the missing-surface mask.
        for child in source.find_children("*","MeshInstance3D",true,false):
            if child.get_meta("inside_part",false) or child.get_meta("part",id)!=id:continue
            if child.mesh==null or child.get_parent().get_meta("label","")=="plume":continue
            var shell:=MeshInstance3D.new()
            shell.mesh=child.mesh
            shell.transform=mesh.asset.global_transform.affine_inverse()*child.global_transform
            if removed:
                shell.material_override=material
            else:
                var mask:=ShaderMaterial.new()
                mask.shader=preload("res://shaders/missing_surface.gdshader")
                mask.set_shader_parameter("skeleton",mesh.skeleton)
                mask.set_shader_parameter("member",id)
                # The display pose can include a deflected rudder, flap or
                # elevator. The material field addresses the original mesh.
                var reference:=Projection(shell.transform)
                var source_material:=child.get_surface_override_material(0) as ShaderMaterial
                if source_material!=null:
                    var rest=source_material.get_shader_parameter("reference")
                    if rest is Projection:reference=rest
                mask.set_shader_parameter("reference",reference)
                if id>=9 and id<=12:RIG.TAIL_PROFILES.bind(mask,mesh.id,id)
                if wing and mesh.rib_stations.size()>=2:
                    var ribs:Array=mesh.rib_stations
                    var table:=PackedVector4Array()
                    for rib in ribs:table.append(Vector4(rib[0],rib[1],rib[2],rib[3]))
                    table.resize(10)
                    mask.set_shader_parameter("rib_count",ribs.size())
                    mask.set_shader_parameter("ribs",table)
                    mask.set_shader_parameter("spar",Vector3(ribs[0][0],ribs[mesh.seam][0],ribs.back()[0]))
                shell.material_override=mask
            shell.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            reference_stage.add_child(shell)
            outlines.append([child,shell])
    if reference_stage==null:return
    diagram=TextureRect.new()
    C.full(self,diagram)
    diagram.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    diagram.texture=reference_stage.get_texture()
    diagram.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var ink:=ShaderMaterial.new()
    ink.shader=preload("res://shaders/missing.gdshader")
    diagram.material=ink

func _wreckage()->void:
    mesh.visible=false
    var data:PackedFloat32Array=state.get("shards",PackedFloat32Array())
    var stream:=PackedFloat32Array()
    var start:=0
    for group in state.get("wreckage",[]):
        if int(group.owner)==int(state.slot):
            if group.has("instances"):
                stream.append_array(PackedFloat32Array(group.instances))
            elif start<data.size():
                stream.append_array(data.slice(start,mini(data.size(),start+16*int(group.count))))
        start+=16*int(group.count)
    if stream.size()<16:return
    var cloud:=MultiMesh.new()
    cloud.transform_format=MultiMesh.TRANSFORM_3D
    cloud.use_custom_data=true
    var block:=BoxMesh.new()
    block.size=Vector3.ONE*2.
    block.subdivide_width=3
    block.subdivide_depth=3
    var paint:=ShaderMaterial.new()
    paint.shader=preload("res://shaders/fragment.gdshader")
    block.material=paint
    cloud.mesh=block
    cloud.instance_count=stream.size()/16
    var mid:=Vector3.ZERO
    for i in cloud.instance_count:
        var k:=i*16
        mid+=Vector3(stream[k+3],stream[k+7],stream[k+11])
        var section:=roundi(stream[k+14])
        piece_counts[section]=int(piece_counts.get(section,0))+1
    mid/=float(cloud.instance_count)
    var radii:=PackedFloat32Array()
    for i in cloud.instance_count:
        var k:=i*16
        var d:=Vector3(stream[k+3],stream[k+7],stream[k+11])-mid
        stream[k+3]=d.x
        stream[k+7]=d.y
        stream[k+11]=d.z
        radii.append(d.length())
    radii.sort()
    center=Vector3.ZERO
    length_=maxf(4.,radii[int(.91*(radii.size()-1))]*2.32)
    cloud.buffer=stream
    wreck=MultiMeshInstance3D.new()
    wreck.multimesh=cloud
    stage.add_child(wreck)

func _surfaces(node:Node3D,parent_part:int,inside:bool,component:=-1,fitting:=-1,probe:=-1)->void:
    var part:=int(node.get_meta("part",parent_part))
    if part<0:part=parent_part
    var tag:=str(node.get_meta("label",""))
    var bay:=RIG.bay_tag(tag)
    if tag.begins_with("vessel "):
        var readings:Array=state.state.get("tanks",[])
        var chambers:Array=readings[2].get("chambers",[]) if readings.size()>2 else []
        for j in chambers.size():
            if tag=="vessel "+str(chambers[j].id):
                fitting=j
                break
    if tag=="tank3":probe=-2
    if tag.begins_with("transfer"):probe=tag.trim_prefix("transfer").to_int()-1
    if tag=="crew member" or parent_part>=CREW:
        part=CREW
        component=-1
    elif (not bay.is_empty() or tag in ["tank1","tank2","tank3"]) and inventory.has(part):
        # One entry per carrier and supply circuit. The pump and the cells
        # are siblings in the assembly, often on different structural parts.
        var circuit:=tag if bay.is_empty() else bay
        var key:=Vector2i(part,int(circuit.right(1))-1)
        if not tank_sections.has(key):
            tank_sections[key]=CHILD+components.size()
            components[tank_sections[key]]={"owner":part,"label":EQUIPMENT[circuit],"tag":circuit,"node":node}
        component=tank_sections[key]
    elif tag.begins_with("fuel wall ") and inventory.has(part):
        # A circuit remains selectable even if its collector belongs to
        # another piece. The physical vessels have independent readouts.
        var n:=tag.trim_prefix("fuel wall ").to_int()
        var tanks:Array=state.state.get("tanks",[])
        var chambers:Array=tanks[2].get("chambers",[]) if tanks.size()>2 else []
        if n>=0 and n<chambers.size():
            wall_parts[n]=part
            var title:=("配平油箱" if part in [9,10] else "分舱")+" "+str(chambers[n].id)
            component=CHILD+components.size()
            components[component]={"owner":part,"label":title,"tag":"tank3","node":node,"chamber":n}
    elif (NODES.has(tag) or EQUIPMENT.has(tag) or tag.begins_with("transfer")) and inventory.has(part):
        component=CHILD+components.size()
        var caption:String=NODES.get(tag,EQUIPMENT.get(tag,""))
        if tag.begins_with("transfer"):
            var j:=int(tag.trim_prefix("transfer"))-1
            var readings:Array=state.state.get("tanks",[])
            var wet:Array=readings[2].get("chambers",[]) if readings.size()>2 else []
            caption="转输装置"+" "+(str(wet[j].id) if j>=0 and j<wet.size() else str(j+1))
        if state.own.id=="B737-800":
            if tag=="hydraulic1":caption="液压储液罐 A"
            if tag=="hydraulic2":caption="液压储液罐 B"
        if state.own.id in ["MiG-29A","Lightning-F6"]:
            if tag=="generator1":caption="直流发电机"
            if tag=="generator2":caption="交流发电机"
        if tag=="battery2" and state.own.id=="B737-800":caption="备用蓄电池"
        if tag=="stabilator" and state.own.id=="J-10A":caption="全动鸭翼"
        if state.own.id=="Mirage-2000-5":
            if tag=="flap":caption="内侧升降副翼"
            if tag=="aileron":caption="外侧升降副翼"
            if tag=="dorsal brake":caption="机翼减速板"
        components[component]={"owner":part,"label":caption,"tag":tag,"node":node}
    elif part!=parent_part:component=-1
    var inner:bool=inside or bool(node.get_meta("internals",false)) or part>=CREW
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
            var circuit:=RIG.bay_tag(str(node.get_parent().get_meta("label","")))
            surfaces.append({"node":node,"shade":shade,"part":part,"internal":inner,"tri":null,"component":component,
                "chamber":RIG.wall_number(tag),"fitting":fitting,"probe":probe,
                "tank":-1 if circuit.is_empty() else int(circuit.right(1))-1})
        else:
            node.hide()
    for child in node.get_children():
        if child is Node3D:_surfaces(child,part,inner,component,fitting,probe)

func select(index:int,component:=-1)->void:
    var changed:=index!=selected or component!=selected_component
    if changed:_redraw_projections()
    selected=index
    selected_component=component
    var circuit:String=components.get(component,{}).get("tag","")
    var fuel_focus:=circuit in ["tank1","tank2","tank3"]
    var equipment_focus:=EQUIPMENT.has(circuit) or circuit.begins_with("transfer")
    var vessel:=int(components.get(component,{}).get("chamber",-1))
    var previous_section:=section_open
    if not can_cut():section_open=false
    var tanks:Array=state.state.get("tanks",[])
    for item in surfaces:
        var part:int=item.part
        var status:Dictionary=inventory.get(part,{})
        var tag:String=components.get(item.component,{}).get("tag","")
        var device:Dictionary=status.get("equipment",{}).get(tag,{})
        if item.tank<0 and not device.is_empty() and not status.get("detached",false):status=device
        var color:=tint(status)
        var severity:=code(status)
        var match_part:bool=part==index and (component<0 or item.component==component or
            (components.has(component) and components[component].node.is_ancestor_of(item.node)))
        if fuel_focus and tag==circuit:match_part=vessel<0 or item.chamber==vessel or item.fitting==vessel
        if section_open and item.probe>=0:match_part=vessel<0 or item.probe==vessel
        item.chosen=match_part
        # A long tank can sort behind every skin and frame in the alpha
        # pass. Draw just the selected wet walls and then their pickup.
        item.shade.render_priority=(1 if item.tank>=0 else 2) if fuel_focus and match_part else 0
        if item.tank>=0:
            # A detached or damaged carrier keeps its structural warning.
            var reading:Dictionary=tanks[item.tank] if severity==0 and item.tank<tanks.size() else {}
            item.shade.set_shader_parameter("inspection",5)
            RIG.fuel_ink(item.shade,reading,part in [0,1,2],item.chamber)
        if severity==0:
            color=Color("8bb3ce") if not item.internal else OK
            if tag.begins_with("tank") or tag.begins_with("transfer"):color=Color("3c92e7")
            elif tag.begins_with("hydraulic"):color=Color("917ef3")
            elif tag=="power" or tag.begins_with("battery") or tag.begins_with("generator"):color=Color("a4cb68")
            elif tag in ["irst","radar","weather_radar"]:color=Color("53e1da")
            if part>=CREW:color=Color("bc9bff")
            if match_part:color=Color("64d7ff")
        color.a=.87 if match_part else .069 if index>=0 else .60 if item.internal or severity>0 else .22
        if (part>=CREW or not device.is_empty()) and index<0:color.a=.92
        if equipment_focus and not match_part and severity==0:
            color.a=.13 if item.tank>=0 and tag==circuit else .035 if fuel_focus else .014
        var mounted:bool=match_part and component>=0 and severity==0 and equipment_focus
        item.shade.set_shader_parameter("installed_selected",mounted)
        item.shade.set_shader_parameter("status_tint",color)
    if wreck:
        wreck.multimesh.mesh.material.set_shader_parameter("focus_part",index)
    if changed and focused and not focus_selection():reset_view()
    if previous_section!=section_open or (changed and section_open):_cut()
    if stage:stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func can_cut()->bool:
    var tanks:Array=state.state.get("tanks",[])
    return components.get(selected_component,{}).get("tag","")=="tank3" and not wall_parts.is_empty() and \
        tanks.size()>2 and tanks[2].has("chambers") and wreck==null

func show_section(opened:bool,amount:=.59)->void:
    section_open=opened and can_cut()
    if section_open:
        section_axis=Vector3.LEFT if sin(yaw)<0. else Vector3.RIGHT
        section_fraction=clampf(amount,.05,.95)
    select(selected,selected_component)
    _cut()

func _cut()->void:
    for cap in cut_faces:
        if is_instance_valid(cap):cap.free()
    cut_faces.clear()
    var planes:={}
    if section_open:
        for item in surfaces:
            if item.chamber<0 or not item.chosen:continue
            var node:MeshInstance3D=item.node
            if not node.is_visible_in_tree():continue
            var ref:=SECTION.rest_transform(node)
            var box:AABB=ref*node.get_aabb()
            var cut_at:=box.get_center().dot(section_axis)+box.size.x*(section_fraction-.5)
            var plane:=Vector4(section_axis.x,section_axis.y,section_axis.z,-cut_at)
            planes[item.chamber]=plane
            var wet:Vector4=item.shade.get_shader_parameter("fuel_plane")
            var fill:float=item.shade.get_shader_parameter("fuel_fraction")
            cut_faces.append_array(SECTION.attach(node,plane,wet,fill))
    for item in surfaces:
        if item.chamber<0 and item.fitting<0:continue
        var index:int=item.chamber if item.chamber>=0 else item.fitting
        item.shade.set_shader_parameter("service_cut",planes.get(index,Vector4.ZERO))
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

# Frame the actual assembly, including the selected feet, with the current
# orbit angles. A circuit can span several carriers and the inspection of
# one bladder must not include its neighbours. No baked camera offsets.
func focus_selection()->bool:
    if selected<0 or wreck!=null or length_<=0.:return false
    var bounds:=AABB()
    var found:=false
    for item in surfaces:
        var node:MeshInstance3D=item.node
        if not item.get("chosen",false) or not node.is_visible_in_tree():continue
        var box:AABB=node.global_transform*node.get_aabb()
        bounds=bounds.merge(box) if found else box
        found=true
    if not found:return false
    center=bounds.get_center()
    # Fit the diagonal at all orbit angles, with a small margin on
    # narrow windows as well as on the wide desktop viewport.
    var aspect:=size.x/maxf(1.,size.y)
    var height:=maxf(.12,bounds.size.length()*1.125)/minf(1.,maxf(.1,aspect))
    zoom=clampf(height/(length_*maxf(.885,1.21/maxf(.1,aspect))),.001,3.5)
    focused=true
    _position()
    return true

func reset_view()->void:
    focused=false
    center=rest_center
    zoom=1.
    _position()

func _position()->void:
    if not is_instance_valid(cam) or size.y<=0:return
    var scale:=clampf(get_window().size.x/maxf(1.,get_viewport_rect().size.x),1.,1.6)
    stage.size=Vector2i((size*scale).max(Vector2(4.,4.)))
    var direction:=Vector3(sin(yaw)*cos(elev),sin(elev),-cos(yaw)*cos(elev))
    cam.set_orthogonal(length_*maxf(.885,1.21*size.y/size.x)*zoom,.01,length_*10.)
    cam.look_at_from_position(center+direction*length_*2.,center,Vector3.UP)
    if reference_stage!=null:
        reference_stage.size=stage.size
        reference_camera.set_orthogonal(cam.size,cam.near,cam.far)
        reference_camera.transform=cam.transform
        reference_stage.render_target_update_mode=SubViewport.UPDATE_ONCE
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
    if hits.is_empty():
        select(-1)
        picked.emit(-1)
        return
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
            var minimum:=.074/maxf(1.,length_) if focused else .11
            zoom=clampf(zoom*(.867 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.154),minimum,3.5)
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
