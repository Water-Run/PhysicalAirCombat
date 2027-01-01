# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Look at every aircraft from all around and count what must never be seen:
## the inner face of an outer skin. Each skin sheet is painted with its own
## number on the inside and black on the outside, everything else is black, so
## a coloured pixel is a place where the skin is open to view. A second picture
## numbers the outer faces: a sheet whose outer face is never seen is a lining.
## godot --path native -s res://tests/shell_leaks.gd -- LABEL [--brake] [--down] [TYPE ...]
## Then python tools/shell_leaks.py build/pictures/leaks/LABEL measures the pictures.
## A second run with --zoom photographs every place it listed in normal paint.
const STAGE=preload("res://bay.gd")
const SWEEP=preload("res://tests/gear_sweep.gd")
const EDGE:=900
const LEVELS:=8
## Pipes are single sheets meant to be seen from inside. Listed, not counted.
const PIPES:=["variable nozzle","jet pipe","mixed exhaust","intake duct","upper intake duct","exhaust","hot ring","bypass vent","louvre"]
var bay:=STAGE.new()
var sim:RefCounted
var data:=ProjectSettings.globalize_path("res://../data")
var folder:String
var down:=false
var brake:=false
var zoom:=false
var places:={}
var coat:=Shader.new()
var plain:=Shader.new()

func _initialize()->void:
    var args:=Array(OS.get_cmdline_user_args())
    if args.is_empty() or not str(args[0]).is_valid_filename():quit(2);return
    folder=ProjectSettings.globalize_path("res://../build/pictures/leaks/")+str(args.pop_front())+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    down="--down" in args
    brake="--brake" in args
    zoom="--zoom" in args
    if zoom:
        places=JSON.parse_string(FileAccess.get_file_as_string(folder+"leaks.json"))
        if places.is_empty():quit(3);return
    args=args.filter(func(a:String)->bool:return not a.begins_with("--"))
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):quit(4);return
    var source:String=STAGE.RIG.SKIN.code
    # The same vertices, cut-outs and damage as in flight; only the colour differs.
    var head:=source.replace("render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;","render_mode cull_disabled, unshaded, fog_disabled;\nuniform vec3 mark=vec3(0.);\nuniform bool outside=false;")
    if head==source:push_error("skin shader render mode changed");quit(4);return
    coat.code=head.substr(0,head.rfind("}"))+"\n    ALBEDO=FRONT_FACING==outside?mark:vec3(0.);EMISSION=vec3(0.);\n}"
    plain.code="shader_type spatial;\nrender_mode cull_disabled, unshaded, fog_disabled;\nvoid fragment(){ALBEDO=vec3(0.);}"
    root.add_child(bay)
    call_deferred("run",args)

func key(n:int)->Vector3:
    return Vector3(n%LEVELS,(n/LEVELS)%LEVELS,n/(LEVELS*LEVELS)%LEVELS)/float(LEVELS-1)

func title(node:Node3D)->String:
    var names:PackedStringArray=[]
    var at:Node=node
    var part:=-1
    while at!=null and at!=bay.rig:
        var label:=str(at.get_meta("label",""))
        if label=="":label=str(at.get_meta("surface",""))
        if label!="" and not label in names:names.append(label)
        if part<0 and at.has_meta("part"):part=int(at.get_meta("part"))
        at=at.get_parent()
    if names.is_empty():names.append(str(node.name))
    return "%d:%s"%[part,"<".join(names)]

func directions()->Array:
    var out:Array=[]
    for pitch in [-75,-40,-12,12,40,75]:
        for yaw in range(0,360,45 if absi(pitch)<70 else 180):out.append([pitch,yaw])
    return out

func run(wanted:Array)->void:
    bay.size=Vector2i(EDGE,EDGE)
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var report:={}
    for model:String in (profiles.keys() if wanted.is_empty() else wanted):
        if not profiles.has(model) or not bay.inspect(sim,{"loadout":3,"fuel":.6},model,0,profiles[model],"guide"):
            push_error("cannot open "+model);continue
        # A type that cannot fold its gear is still looked at as it stands.
        var packet:=SWEEP.seek(sim,model,bay.frame,1. if down else 0.)
        if packet.is_empty():packet=bay.frame
        if brake:
            for i in 60:
                packet=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","steps":12,"buttons":[["airbrake",1.]]})))
        if zoom:
            await closeups(model,packet)
            continue
        report[model]=await survey(model,packet)
        print("seen ",model)
    if zoom:quit();return
    var file:=FileAccess.open(folder+"views.json",FileAccess.WRITE)
    file.store_string(JSON.stringify(report,"  "))
    file.close()
    sim.close()
    quit()

func closeups(model:String,packet:Dictionary)->void:
    var rig:=bay.rig
    rig.restore_structure()
    rig.load_field(sim.skin_field(0))
    rig.pose(packet.own,float(packet.state.time),packet.state)
    # The stage would stand between a camera below the floor and the aircraft.
    for item in bay.find_children("*","GeometryInstance3D",true,false):
        if not rig.is_ancestor_of(item):item.hide()
    bay.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    var n:=0
    for part in places.get(model,{}).get("parts",{}):
        var row:Dictionary=places[model].parts[part]
        if row.cm2<30.:continue
        var turn:=Basis.from_euler(Vector3(deg_to_rad(row.view[0]),deg_to_rad(row.view[1]),0.))
        var wide:=maxf(.7,3.2*sqrt(row.cm2)*.01+float(row.reach_m)*1.3)
        bay.camera.set_orthogonal(wide,.05,200.)
        var focus:=Vector3(places[model].centre[0],places[model].centre[1],places[model].centre[2])
        bay.camera.global_transform=Transform3D(turn,focus+turn.x*float(row.at_m[0])+turn.y*float(row.at_m[1])+turn.z*60.)
        for i in 4:await RenderingServer.frame_post_draw
        bay.get_texture().get_image().save_png(folder+"zoom-%s-%d.png"%[model,n])
        n+=1

func survey(model:String,packet:Dictionary)->Dictionary:
    var rig:=bay.rig
    rig.restore_structure()
    rig.load_field(sim.skin_field(0))
    rig.pose(packet.own,float(packet.state.time),packet.state)
    var labels:Array=[""]
    var pipe:Array=[false]
    var marks:Array[ShaderMaterial]=[]
    var box:=AABB()
    for item in rig.find_children("*","GeometryInstance3D",true,false):
        if not item is MeshInstance3D:item.hide();continue
        var mesh:MeshInstance3D=item
        if mesh.mesh==null:continue
        if mesh in rig.shells:
            var skin:ShaderMaterial=mesh.get_surface_override_material(0)
            var mark:ShaderMaterial=skin.duplicate()
            mark.shader=coat
            labels.append(title(mesh))
            pipe.append(PIPES.any(func(word:String)->bool:return word in labels.back().get_slice(":",1).split("<")))
            mark.set_shader_parameter("mark",key(labels.size()-1))
            marks.append(mark)
            mesh.material_override=mark
            if mesh.is_visible_in_tree():
                var b:=mesh.global_transform*mesh.get_aabb()
                box=b if box.size==Vector3.ZERO else box.merge(b)
        else:
            var dark:=ShaderMaterial.new()
            dark.shader=plain
            mesh.material_override=dark
    if labels.size()>LEVELS**3:push_error(model+" has too many skins: "+str(labels.size()))
    # Only the aircraft: no stage, lines, ground or lamps.
    for item in bay.find_children("*","VisualInstance3D",true,false):
        if item is Light3D or not rig.is_ancestor_of(item):item.hide()
    # A flat picture: no tone curve, no smoothing, nothing behind the aircraft.
    var air:=Environment.new()
    air.background_mode=Environment.BG_COLOR
    air.background_color=Color.BLACK
    air.tonemap_mode=Environment.TONE_MAPPER_LINEAR
    bay.camera.environment=air
    bay.msaa_3d=Viewport.MSAA_DISABLED
    bay.screen_space_aa=Viewport.SCREEN_SPACE_AA_DISABLED
    bay.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    var reach:=box.size.length()
    var metre:=reach/EDGE
    var views:=[]
    for d in directions():
        var turn:=Basis.from_euler(Vector3(deg_to_rad(d[0]),deg_to_rad(d[1]),0.))
        bay.camera.set_orthogonal(reach,.05,reach*4.)
        bay.camera.global_transform=Transform3D(turn,box.get_center()+turn.z*reach*1.5)
        var name:="%s_%d_%d.png"%[model,d[0],d[1]]
        for outside in [false,true]:
            for mark in marks:mark.set_shader_parameter("outside",outside)
            for i in 3:await RenderingServer.frame_post_draw
            var image:=bay.get_texture().get_image()
            image.convert(Image.FORMAT_RGB8)
            image.save_png(folder+("outer-" if outside else "")+name)
        views.append(name)
    return {"metre":metre,"centre":[box.get_center().x,box.get_center().y,box.get_center().z],"labels":labels,"pipe":pipe,"views":views}
