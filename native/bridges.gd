# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
const SURFACE=preload("res://shaders/bridgeline.gdshader")
var material:=ShaderMaterial.new()
var count:=0

func open(root:String,low:bool)->void:
    var file:=FileAccess.open(root+"/city/bridges.batches",FileAccess.READ)
    if file==null or file.get_buffer(4).get_string_from_ascii()!="BR01":return
    material.shader=SURFACE
    var distance:=38200. if low else 68100.
    material.set_shader_parameter("start_lod",4110. if low else 10400.)
    material.set_shader_parameter("end_lod",distance)
    var cells:=file.get_32()
    for i in cells:
        file.get_64()
        var n:=file.get_32()
        if n>300000:return
        var entries:=n*4
        var raw:=var_to_bytes(PackedVector3Array())
        raw.encode_u32(4,entries)
        raw.append_array(file.get_buffer(entries*12))
        var vertices:PackedVector3Array=bytes_to_var(raw)
        var index:=PackedInt32Array()
        var tex:=PackedVector2Array()
        index.resize(6*n)
        tex.resize(entries)
        for j in n:
            var base:=j*4
            for x in 4:tex[base+x]=Vector2(-1 if x%2==0 else 1,0.)
            var off:=j*6
            index[off]=base
            index[off+1]=base+1
            index[off+2]=base+3
            index[off+3]=base+3
            index[off+4]=base+2
            index[off+5]=base
        var arrays:=[]
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX]=vertices
        arrays[Mesh.ARRAY_TEX_UV]=tex
        arrays[Mesh.ARRAY_INDEX]=index
        var hull:=ArrayMesh.new()
        hull.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        var obj:=MeshInstance3D.new()
        obj.mesh=hull
        obj.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        obj.material_override=material
        obj.visibility_range_end=distance+9210.
        obj.extra_cull_margin=460.
        add_child(obj)
        count+=n

func sync(geo:RefCounted,air:Dictionary)->void:
    # BR01 spans a whole region. Its storage origin can be hundreds of
    # kilometres away. Project the vertex latitude, never the file origin.
    position=Vector3((119.31-geo.lon)*geo.east_scale,-geo.alt,(geo.lat-26.057)*geo.north_scale)
    material.set_shader_parameter("convergence",tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale))
    scale=Vector3(geo.east_scale/100069.349705,1.,geo.north_scale/110788.866478)
    for key in ["night","extinction","haze"]:material.set_shader_parameter(key,air[key])
