# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://coastal_batches.gd"
const ROCK=preload("res://shaders/islet.gdshader")

func open(root:String,low:bool,detail:Texture2D)->bool:
    var path:=root+"/city/islets.shore"
    if not FileAccess.file_exists(path):return true
    source=FileAccess.open(path,FileAccess.READ)
    if source==null or source.get_buffer(4).get_string_from_ascii()!="SI01":return false
    var cells:=source.get_32()
    if source.get_32()!=int(PITCH):return false
    for expected in [119.31,26.057,100069.349705,110788.866478]:
        if source.get_double()!=expected:return false
    distance=25500. if low else 51200.
    material.shader=ROCK
    material.set_shader_parameter("grain",detail)
    return _directory(cells,36)

func _load_tile(key:Vector2i)->void:
    var entry:Array=directory[key]
    var n:int=entry[1]
    source.seek(entry[0])
    var raw:=var_to_bytes(PackedVector3Array())
    raw.encode_u32(4,n*3)
    raw.append_array(source.get_buffer(n*36))
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=bytes_to_var(raw)
    var hull:=ArrayMesh.new()
    hull.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    var node:=MeshInstance3D.new()
    node.position=Vector3((key.x+.5)*PITCH,0.,(key.y+.5)*PITCH)
    node.mesh=hull
    node.material_override=material
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    node.visibility_range_end=distance+10500.
    node.extra_cull_margin=460.
    add_child(node)
    count+=n
    loaded[key]=node

func sync(geo:RefCounted,air:Dictionary)->void:
    if total==0:return
    super.sync(geo,air)
    material.set_shader_parameter("origin_height",geo.alt)
    material.set_shader_parameter("phase",geo.phase(65536.))
