# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Authored municipal sites use the district tangent plane. Geometry
## streams with the observer, while physical solids remain independent of
## visibility and of the graphics quality setting.
const GEO=preload("res://geo.gd")
const SURFACE=preload("res://shaders/landmark.gdshader")
var material:=ShaderMaterial.new()
var replacements:Dictionary={}
var stream:FileAccess
var nearby:Dictionary={}
var live:Dictionary={}
var compact:=false
var land:MeshInstance3D
var first:=true
var loaded_bytes:=0
var loads:=0
var anchors:=0

func open(root:String,grain:Texture2D,low:bool,terrain:MeshInstance3D)->bool:
    var path:=root+"/city/landmarks.json"
    if not FileAccess.file_exists(path):return true
    var book:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
    if not book is Dictionary or book.get("format",0)!=1:return false
    stream=FileAccess.open(root+"/city/landmarks.lmk",FileAccess.READ)
    if not stream or stream.get_length()!=int(book.bytes) or stream.get_buffer(4).get_string_from_ascii()!="LM01":return false
    compact=low
    land=terrain
    material.shader=SURFACE
    material.set_shader_parameter("grain",grain)
    replacements=book.zones
    for entry in book.sites:
        # The files store offsets rather than scene resource paths.
        # Reject malformed ranges before allocating decompression buffers.
        for record in [entry.low,entry.high]:
            if record.size()!=4:return false
            var at:=int(record[0])
            var bytes:=int(record[1])
            var nv:=int(record[2])
            var ni:=int(record[3])
            if at<4 or bytes<1 or at+bytes>stream.get_length() or nv<3 or ni<3 or ni%3!=0 or nv>600000 or ni>1200000:return false
        var radius:float=minf(entry.far,13900. if compact else 31500.)+entry.radius
        entry["end"]=radius
        var dx:=radius/94500.
        var dz:=radius/110000.
        for x in range(floori((entry.lon-dx)*4.),floori((entry.lon+dx)*4.)+1):
            for z in range(floori((entry.lat-dz)*4.),floori((entry.lat+dz)*4.)+1):
                var k:=Vector2i(x,z)
                if not nearby.has(k):nearby[k]=[]
                nearby[k].append(entry)
        anchors+=1
    return true

static func _read_array(raw:PackedByteArray,offset:int,n:int,bytes:int,shape):
    var header:=var_to_bytes(shape)
    header.encode_u32(4,n)
    header.append_array(raw.slice(offset,offset+n*bytes))
    return bytes_to_var(header)

func _decode(desc:Array)->ArrayMesh:
    var n:=int(desc[2])
    var size_:=n*56+int(desc[3])*4
    stream.seek(int(desc[0]))
    var raw:=stream.get_buffer(int(desc[1])).decompress(size_,FileAccess.COMPRESSION_DEFLATE)
    if raw.size()!=size_:return null
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=_read_array(raw,0,n,12,PackedVector3Array())
    arrays[Mesh.ARRAY_NORMAL]=_read_array(raw,n*12,n,12,PackedVector3Array())
    arrays[Mesh.ARRAY_TEX_UV]=_read_array(raw,n*24,n,8,PackedVector2Array())
    arrays[Mesh.ARRAY_TEX_UV2]=_read_array(raw,n*32,n,8,PackedVector2Array())
    arrays[Mesh.ARRAY_COLOR]=_read_array(raw,n*40,n,16,PackedColorArray())
    arrays[Mesh.ARRAY_INDEX]=raw.slice(n*56).to_int32_array()
    var mesh:=ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    if mesh.get_surface_count()!=1:return null
    loaded_bytes+=size_
    loads+=1
    return mesh

func _attach(site:Dictionary,close:bool)->void:
    var mesh:=_decode(site.high if close else site.low)
    if mesh==null:
        push_error("Invalid landmark mesh "+str(site.key))
        return
    var node=live.get(site.key)
    if node==null:
        node=MeshInstance3D.new()
        node.name="Site_"+str(site.key)
        node.extra_cull_margin=56.
        node.material_override=material
        live[site.key]=node
        add_child(node)
    node.mesh=mesh
    node.set_meta("close",close)
    node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if close and not compact else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func sync(geo:GEO,air:Dictionary)->void:
    if not stream or land==null:return
    var bucket:=Vector2i(floori(geo.lon*4.),floori(geo.lat*4.))
    if not nearby.has(bucket) and live.is_empty():return
    var retained:={}
    var pending:=[]
    for s in nearby.get(bucket,[]):
        var pos:=geo.delta(s.lat,s.lon,s.base,false)
        var d:=Vector2(pos.x,pos.z).length()
        if d>s.end:continue
        retained[s.key]=pos
        var node=live.get(s.key)
        var reach:=float(s.near)*(.57 if compact else 1.)
        if node!=null and node.get_meta("close"):reach*=1.18
        var close:=pos.length()<reach+float(s.radius)
        if node==null or close!=node.get_meta("close"):pending.append([pos.length()-float(s.radius),s,close])
    for key in live.keys():
        if not retained.has(key):
            live[key].hide()
            live[key].queue_free()
            live.erase(key)
    if not pending.is_empty():
        pending.sort_custom(func(a,b):return a[0]<b[0])
        var budget:=3 if first else 1
        for job in pending:
            _attach(job[1],job[2])
            budget-=1
            if budget==0:break
    first=false
    if live.is_empty():return
    for key in live:live[key].position=retained[key]
    material.set_shader_parameter("detailed",land.detailed)
    material.set_shader_parameter("rim",float(land.size_m))
    material.set_shader_parameter("stride",16. if compact else 8.)
    material.set_shader_parameter("bed_phase",geo.phase(65536.))
    material.set_shader_parameter("patch",Vector2(geo.lon-land.origin.x,geo.lat-land.origin.y))
    material.set_shader_parameter("scales",Vector2(geo.east_scale,geo.north_scale))
    material.set_shader_parameter("latitude_factor",tan(deg_to_rad(geo.lat))*.5*PI/180.)
    material.set_shader_parameter("origin_height",geo.alt)
    material.set_shader_parameter("wet",float(air.surface_wetness.call(geo.lon,geo.lat)) if air.has("surface_wetness") else 0.)
    for key in ["night","extinction","haze"]:material.set_shader_parameter(key,air[key])
