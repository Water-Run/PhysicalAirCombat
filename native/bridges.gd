# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
const SURFACE=preload("res://shaders/bridgeline.gdshader")
const PITCH:=12000.
var material:=ShaderMaterial.new()
var count:=0
var total:=0
var distance:=68100.
var directory:Dictionary={}
var loaded:Dictionary={}
var pending:Array=[]
var source:FileAccess
var last:=Vector2.INF
var indices:=PackedInt32Array()
var coords:=PackedVector2Array()

func open(root:String,low:bool)->bool:
    source=FileAccess.open(root+"/city/bridges.batches",FileAccess.READ)
    if source==null or source.get_buffer(4).get_string_from_ascii()!="BR01":return false
    material.shader=SURFACE
    distance=38200. if low else 68100.
    material.set_shader_parameter("start_lod",4110. if low else 10400.)
    material.set_shader_parameter("end_lod",distance)
    var cells:=source.get_32()
    if cells>120000:return false
    for i in cells:
        var key:=Vector2i(source.get_32(),source.get_32())
        var n:=source.get_32()
        if n>300000 or n<1 or directory.has(key):return false
        var offset:=source.get_position()
        if offset+n*48>source.get_length():return false
        directory[key]=[offset,n]
        total+=n
        source.seek(offset+n*48)
    return source.get_position()==source.get_length()

func _load_tile(key:Vector2i)->void:
    var entry:Array=directory[key]
    var n:int=entry[1]
    source.seek(entry[0])
    var raw:=var_to_bytes(PackedVector3Array())
    raw.encode_u32(4,n*4)
    raw.append_array(source.get_buffer(n*48))
    var vertices:PackedVector3Array=bytes_to_var(raw)
    # The triangle pattern is common to every batch. Grow it only when a
    # larger page is encountered, then reuse a prefix for subsequent pages.
    var present:=coords.size()/4
    if n>present:
        indices.resize(6*n)
        coords.resize(4*n)
        for j in range(present,n):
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
    arrays[Mesh.ARRAY_TEX_UV]=coords.slice(0,4*n)
    arrays[Mesh.ARRAY_INDEX]=indices.slice(0,6*n)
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
    loaded[key]=obj

func _stream(eye:Vector2)->void:
    var first:=not last.is_finite()
    if first or eye.distance_squared_to(last)>1800.*1800.:
        last=eye
        pending.clear()
        for key in loaded.keys():
            if eye.distance_to((Vector2(key)+Vector2(.5,.5))*PITCH)>distance+20200.:
                loaded[key].queue_free()
                count-=int(directory[key][1])
                loaded.erase(key)
        # Cell centres can be half a diagonal outside the visible radius.
        # Reserve another 5 km for requests before the viewer reaches it.
        var radius:=distance+14500.
        var lo:=Vector2i(((eye-Vector2.ONE*radius)/PITCH).floor())
        var hi:=Vector2i(((eye+Vector2.ONE*radius)/PITCH).floor())
        for i in range(lo.x,hi.x+1):
            for j in range(lo.y,hi.y+1):
                var key:=Vector2i(i,j)
                if not directory.has(key) or loaded.has(key):continue
                var d:=eye.distance_to((Vector2(key)+Vector2(.5,.5))*PITCH)
                if d<radius:pending.append([d,key])
        pending.sort_custom(func(a,b):return a[0]>b[0])
    var budget:=6 if first else 2
    while not pending.is_empty() and budget>0:
        var entry:Array=pending.pop_back()
        _load_tile(entry[1])
        budget-=1

func sync(geo:RefCounted,air:Dictionary)->void:
    # BR01 spans a whole region. Its storage origin can be hundreds of
    # kilometres away. Project the vertex latitude, never the file origin.
    position=Vector3((119.31-geo.lon)*geo.east_scale,-geo.alt,(geo.lat-26.057)*geo.north_scale)
    material.set_shader_parameter("convergence",tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale))
    scale=Vector3(geo.east_scale/100069.349705,1.,geo.north_scale/110788.866478)
    _stream(Vector2(-position.x/scale.x,-position.z/scale.z))
    for key in ["night","extinction","haze"]:material.set_shader_parameter(key,air[key])
