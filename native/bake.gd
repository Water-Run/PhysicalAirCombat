# SPDX-License-Identifier: GPL-3.0-or-later
# Offline, headless compiler for the aircraft assets. It reads only local
# build intermediates and emits native Godot PackedScenes for each airframe.
extends SceneTree

const SKIN = preload("res://shaders/skin.gdshader")
const GLASS = preload("res://shaders/glass.gdshader")
const DISPLAY = preload("res://shaders/display.gdshader")

var folder := ProjectSettings.globalize_path("res://../local/bake")
var textures := {}
var file: FileAccess
var pit := false
var current := ""
var failed := false
var fleet: Dictionary={}
var wing := {}

func _initialize() -> void:
    fleet=JSON.parse_string(FileAccess.get_file_as_string("res://../data/fleet.json"))
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://generated"))
    var names := OS.get_cmdline_user_args()
    if names.is_empty():
        names = PackedStringArray(["F-20", "F-20.pit", "MiG-29A", "MiG-29A.pit", "J-7G", "J-7G.pit","F-15C","F-15C.pit","J-12", "B737-800", "F-5A", "F-5E"])
        for i in range(2,preload("res://designations.gd").STORES.size()):names.append("store-"+str(i))
    for key in names:
        if not FileAccess.file_exists(folder + "/" + key + ".scene.json"):
            push_error("Missing model " + key)
            failed = true
            continue
        bake_model(key)
    quit(1 if failed else 0)

func vector(v: Array, i := 0) -> Vector3:
    return Vector3(v[i], v[i+1], v[i+2])

func pose(v: Array) -> Transform3D:
    return Transform3D(Basis(vector(v),vector(v,3),vector(v,6)),vector(v,9))

func image(key: String) -> Texture2D:
    if textures.has(key):
        return textures[key]
    var source := Image.load_from_file(folder + "/" + key + ".png")
    if source == null:
        failed = true
        return null
    source.convert(Image.FORMAT_RGB8)
    source.generate_mipmaps()
    var paint := ImageTexture.create_from_image(source)
    paint.resource_name = "AC_" + key
    textures[key] = paint
    return paint

func material(d: Dictionary, desc: Dictionary) -> ShaderMaterial:
    var m := ShaderMaterial.new()
    var tag: String = d.label
    m.resource_name = tag if tag else "paint"
    if tag in ["primary", "powerplant", "alerts","alpha_g","rpm_pair","tape","checks"]:
        m.shader = DISPLAY
        m.set_shader_parameter("crt", tag == "primary")
        m.resource_local_to_scene = true
        return m
    if d.glass:
        m.shader = GLASS
        m.set_shader_parameter("tint",vector(d.color))
        m.set_shader_parameter("weight",float(d.alpha))
        m.set_shader_parameter("polish",float(d.rough))
        m.set_shader_parameter("exterior",not pit)
        m.render_priority = 4 if pit else 1
        return m
    m.shader = SKIN
    m.set_shader_parameter("cockpit",pit)
    # Godot mat4 parameters require Projection. A Transform3D round-trip
    # through PackedScene would silently discard the pivot translation.
    m.set_shader_parameter("reference",Projection(pose(desc.absolute)))
    m.set_shader_parameter("pigment",vector(d.color))
    m.set_shader_parameter("rough",float(d.rough))
    m.set_shader_parameter("metal",float(d.metal))
    var light := vector(d.light)
    if d.unlit and not pit and tag.is_empty():
        light += vector(d.color)*2.48
    m.set_shader_parameter("lamp",light)
    if d.map:
        m.set_shader_parameter("paint",image(d.map))
        if not pit:
            m.set_shader_parameter("panel_scale",0.00084)
            m.set_shader_parameter("lacquer",0.178)
    if d.grain:
        m.set_shader_parameter("grain",image(d.grain))
        m.set_shader_parameter("has_grain",true)
    if tag in ["legend","engraving"]:
        m.set_shader_parameter("stencilled",true)
        m.set_shader_parameter("backlight",0.)
    var part := int(desc.part)
    if not pit and part >= 3 and part <= 6 and not desc.props.get("supported",false):
        var ribs:Array=wing.ribs
        var table:=PackedVector4Array()
        table.resize(10)
        for i in ribs.size():
            var station:Array=ribs[i]
            table[i]=Vector4(station[0],station[1],station[2],station[3])
        var endpoints := Vector3(ribs[0][0],ribs[int(wing.division)][0],ribs.back()[0])
        m.set_shader_parameter("ribs",table)
        m.set_shader_parameter("rib_count",ribs.size())
        m.set_shader_parameter("spar",endpoints)
        m.set_shader_parameter("hinge_u",float(desc.props.get("hinge",-1.)))
        m.resource_local_to_scene=true
        desc.props["spar"] = true
    return m

func block(data: Array) -> PackedByteArray:
    file.seek(int(data[0]))
    return file.get_buffer(int(data[1]))

func typed(data: Array, empty, stride: int):
    # Only the fixed-width payload of a packed numeric array comes from
    # the model. The Variant tag and element count are made locally.
    var header := var_to_bytes(empty)
    header.encode_u32(4,int(data[1])/stride)
    header.append_array(block(data))
    return bytes_to_var(header)

func make_mesh(desc: Dictionary, paint: Dictionary) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    var mesh := ArrayMesh.new()
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    var data: Array=desc.mesh
    arrays[Mesh.ARRAY_VERTEX]=typed(data[0],PackedVector3Array(),12)
    arrays[Mesh.ARRAY_NORMAL]=typed(data[1],PackedVector3Array(),12)
    arrays[Mesh.ARRAY_TEX_UV]=typed(data[2],PackedVector2Array(),8)
    arrays[Mesh.ARRAY_COLOR]=typed(data[3],PackedColorArray(),16)
    arrays[Mesh.ARRAY_INDEX]=block(data[4]).to_int32_array()
    var lods: Dictionary = {}
    for lod in desc.lod:
        var threshold := .020 if int(lod[0])==0 else .088
        lods[threshold] = block([lod[1],lod[2]]).to_int32_array()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],lods)
    if mesh.get_surface_count() != 1:
        failed = true
        return node
    mesh.surface_set_material(0,material(paint,desc))
    node.mesh=mesh
    node.extra_cull_margin = .035 if pit else 1.9
    if paint.glass or paint.unlit or desc.get("binding","")!="":
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    else:
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    return node

func bake_model(key: String) -> void:
    var data_path := folder + "/" + key
    var doc: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data_path+".scene.json"))
    var nodes: Array[Node3D]=[]
    var path := "res://generated/"+key+".scn"
    file=FileAccess.open(data_path+".skin",FileAccess.READ)
    pit=key.ends_with(".pit")
    current=key
    wing=fleet.get(key,{}).get("plan",{})
    if file==null or int(doc.format)!=1:
        failed=true
        return
    var meshes:=0
    for desc in doc.nodes:
        var node: Node3D
        if desc.has("mesh"):
            node=make_mesh(desc,doc.materials[int(desc.mat)])
            meshes+=1
        else:
            node=Node3D.new()
        var tag: String=desc.get("binding",desc.name)
        var job: String=desc.get("kind","")
        node.name="A%03d_%s"%[nodes.size(),tag.validate_node_name().replace(" ","_")]
        if tag!="":
            node.set_meta("label",tag)
        if job!="":
            node.set_meta("surface",job)
        node.set_meta("part",int(desc.part))
        for prop in desc.props:
            node.set_meta(prop,desc.props[prop])
        node.transform=pose(desc.local)
        if int(desc.parent)>=0:
            nodes[int(desc.parent)].add_child(node)
            node.owner=nodes[0]
        nodes.append(node)
    if doc.has("profiles"):
        var profiles:Array=[]
        for row in doc.profiles:
            profiles.append(ImageTexture.create_from_image(Image.create_from_data(512,int(row[0]),false,
                Image.FORMAT_RG8,block([row[1],row[2]]))))
        nodes[0].set_meta("profiles",profiles)
    file.close()
    nodes[0].set_meta("eye",vector(doc.eye))
    if not wing.is_empty():
        nodes[0].set_meta("plan",wing)
    nodes[0].set_meta("type",key)
    nodes[0].set_meta("extent",doc.extent)
    var result := PackedScene.new()
    var error := result.pack(nodes[0])
    if error == OK:
        error = ResourceSaver.save(result,path,ResourceSaver.FLAG_COMPRESS)
    if error!=OK:
        failed=true
        push_error("Asset compile failed " + path + " " + error_string(error))
    else:
        print("Baked %s   %d nodes   %d surfaces"%[key,nodes.size(),meshes])
    nodes[0].free()
    textures.clear()
