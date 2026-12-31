# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://coastal_batches.gd"
const ROCK=preload("res://shaders/islet.gdshader")

func open(root:String,low:bool,detail:Texture2D)->bool:
    var path:=root+"/city/islets.shore"
    if not SHARDS.installed(path):return true
    distance=25500. if low else 51200.
    material.shader=ROCK
    material.set_shader_parameter("grain",detail)
    return _directory(path,36)

func _pages(file:FileAccess)->int:
    if file.get_buffer(4).get_string_from_ascii()!="SI01":return -1
    var cells:=int(file.get_32())
    if file.get_32()!=int(PITCH):return -1
    for expected in [119.31,26.057,100069.349705,110788.866478]:
        if file.get_double()!=expected:return -1
    return cells

func _builder()->Callable:return _hull

static func _hull(page:Array)->ArrayMesh:
    var n:int=page[2]
    var file:=FileAccess.open(page[0],FileAccess.READ)
    if file==null:return null
    file.seek(page[1])
    var raw:=var_to_bytes(PackedVector3Array())
    raw.encode_u32(4,n*3)
    raw.append_array(file.get_buffer(n*36))
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=bytes_to_var(raw)
    var hull:=ArrayMesh.new()
    hull.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    return hull

func _place(key:Vector2i,hull:ArrayMesh)->void:
    var node:=MeshInstance3D.new()
    node.position=Vector3((key.x+.5)*PITCH,0.,(key.y+.5)*PITCH)
    node.mesh=hull
    node.material_override=material
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    node.visibility_range_end=distance+10500.
    node.extra_cull_margin=460.
    add_child(node)
    count+=int(directory[key][1])
    loaded[key]=node

func sync(geo:RefCounted,air:Dictionary)->void:
    if total==0:return
    super.sync(geo,air)
    material.set_shader_parameter("origin_height",geo.alt)
    material.set_shader_parameter("phase",geo.phase(65536.))
