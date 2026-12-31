# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://coastal_batches.gd"
const SURFACE=preload("res://shaders/bridgeline.gdshader")

func open(root:String,low:bool)->bool:
    material.shader=SURFACE
    distance=38200. if low else 68100.
    material.set_shader_parameter("start_lod",4110. if low else 10400.)
    material.set_shader_parameter("end_lod",distance)
    return _directory(root+"/city/bridges.batches",48)

func _pages(file:FileAccess)->int:
    return int(file.get_32()) if file.get_buffer(4).get_string_from_ascii()=="BR01" else -1

func _builder()->Callable:return _hull

static func _hull(page:Array)->ArrayMesh:
    var n:int=page[2]
    var file:=FileAccess.open(page[0],FileAccess.READ)
    if file==null:return null
    file.seek(page[1])
    var raw:=var_to_bytes(PackedVector3Array())
    raw.encode_u32(4,n*4)
    raw.append_array(file.get_buffer(n*48))
    var vertices:PackedVector3Array=bytes_to_var(raw)
    var indices:=PackedInt32Array()
    var coords:=PackedVector2Array()
    indices.resize(6*n)
    coords.resize(4*n)
    for j in n:
        var base:=j*4
        for x in 4:coords[base+x]=Vector2(-1 if x%2==0 else 1,0.)
        var off:=j*6
        indices[off]=base
        indices[off+1]=base+1
        indices[off+2]=base+3
        indices[off+3]=base+3
        indices[off+4]=base+2
        indices[off+5]=base
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=vertices
    arrays[Mesh.ARRAY_TEX_UV]=coords
    arrays[Mesh.ARRAY_INDEX]=indices
    var hull:=ArrayMesh.new()
    hull.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    return hull

func _place(key:Vector2i,hull:ArrayMesh)->void:
    var obj:=MeshInstance3D.new()
    obj.mesh=hull
    obj.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    obj.material_override=material
    obj.visibility_range_end=distance+9210.
    obj.extra_cull_margin=460.
    add_child(obj)
    count+=int(directory[key][1])
    loaded[key]=obj
