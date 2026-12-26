# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Civilian building footprints, estimated infill and bridge decks. Geometry
## shares a tangent frame with the streets in the satellite ground material.
const GEO=preload("res://geo.gd")
const TILES=preload("res://instances.gd")
const WALL=preload("res://shaders/city.gdshader")
const BLOCK=preload("res://shaders/building.gdshader")
var facades:=ShaderMaterial.new()
var box_surface:=ShaderMaterial.new()
var origin: Array
var east:float
var north:float
var compact:=false
var reach:=21900.
var count:=0
var cells:Dictionary={}
var chunks:=0
var started:=false

func _data_block(buffer:PackedByteArray,offset:int,empty,count_:int,bytes:int):
    var header:=var_to_bytes(empty)
    header.encode_u32(4,count_)
    header.append_array(buffer.slice(offset,offset+count_*bytes))
    return bytes_to_var(header)

func _walls(path:String) -> bool:
    var file:=FileAccess.open(path+"/city/fuzhou.walls",FileAccess.READ)
    if file==null or file.get_buffer(4).get_string_from_ascii()!="WL01":
        return false
    var n:=file.get_32()
    if n>1000:
        return false
    for k in n:
        var _i:=file.get_32()
        var _j:=file.get_32()
        var nv:=file.get_32()
        var ni:=file.get_32()
        var size_bytes:=file.get_32()
        var encoded:=file.get_32()
        if nv<1 or ni<3 or size_bytes!=nv*40+ni*4 or size_bytes>64*1024*1024 or encoded>size_bytes+4128:
            return false
        var payload:=file.get_buffer(encoded).decompress(size_bytes,FileAccess.COMPRESSION_DEFLATE)
        if payload.size()!=size_bytes:
            return false
        var arrays:=[]
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX]=_data_block(payload,0,PackedVector3Array(),nv,12)
        arrays[Mesh.ARRAY_NORMAL]=_data_block(payload,nv*12,PackedVector3Array(),nv,12)
        arrays[Mesh.ARRAY_TEX_UV]=_data_block(payload,nv*24,PackedVector2Array(),nv,8)
        arrays[Mesh.ARRAY_TEX_UV2]=_data_block(payload,nv*32,PackedVector2Array(),nv,8)
        arrays[Mesh.ARRAY_INDEX]=payload.slice(nv*40).to_int32_array()
        var geometry:=ArrayMesh.new()
        geometry.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        var item:=MeshInstance3D.new()
        item.name="Footprints_"+str(k)
        item.mesh=geometry
        item.material_override=facades
        item.extra_cull_margin=42.
        item.visibility_range_end=reach+1560.
        item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
        add_child(item)
        chunks+=1
    return true

func _blocks(path:String) -> bool:
    var src:=FileAccess.open(path+"/city/fuzhou.blocks",FileAccess.READ)
    if src==null or src.get_buffer(4).get_string_from_ascii()!="BL01":
        return false
    var entries:=src.get_32()
    if entries>150000 or src.get_length()!=entries*40+40:
        return false
    var lon:=src.get_double()
    var lat:=src.get_double()
    origin=[lat,lon,0.]
    east=src.get_double()
    north=src.get_double()
    var values:=src.get_buffer(entries*40).to_float32_array()
    var unit:=BoxMesh.new()
    for i in entries:
        var k:=i*10
        var x:=values[k]
        var z:=values[k+1]
        var y:=values[k+2]
        var w:=values[k+3]
        var h:=values[k+4]
        var d:=values[k+5]
        var yaw:=values[k+6]
        var style:=values[k+7]
        var shade:=values[k+8]
        var mode:=int(values[k+9])
        if mode==0 or (compact and mode==1 and h<23. and i%3!=0):
            continue
        var tile:=Vector2i(floori(x/2520.),floori(z/2520.))
        if not cells.has(tile):
            cells[tile]=TILES.new()
        var paint:=Color("a69886").lerp(Color("c8c5bb"),shade)
        var increment:=.0
        if mode==1:
            if style==1:
                paint=Color("a1b7bc")
            elif style==2:
                paint=Color("8c9ea7")
            increment=3.2
        elif mode==2:
            paint=Color("696867")
        else:
            paint=Color("948d81")
        var basis_:=Basis(Vector3.UP,yaw)
        var batch:TILES=cells[tile]
        batch.block(Vector3(x,y+(h-increment)*.5,z),Vector3(w,h+increment,d),paint,style,basis_)
        count+=1
        if mode==2 and w>12. and not compact:
            for sign_ in [-1.,1.]:
                var rail:=Vector3(x,y+h+.27,z)+basis_*Vector3(0,0,sign_*(d*.5-.128))
                batch.block(rail,Vector3(w,.64,.316),Color("b3b1a9"),5.,basis_)
        if mode==1 and h>34. and not compact:
            batch.block(Vector3(x,y+h+1.13,z),Vector3(w*.369,2.39,d*.54),Color("b6b3ad"),5.,basis_)
    for tile in cells:
        var batch:TILES=cells[tile]
        var node:=batch.compile(self,"City_%04d"%chunks,unit,box_surface)
        node.visibility_range_end=reach+1450.
        chunks+=1
    cells.clear()
    return true

func open(path:String,detail:Texture2D,low:bool) -> bool:
    compact=low
    reach=10280. if compact else 21200.
    facades.shader=WALL
    facades.set_shader_parameter("grain",detail)
    facades.set_shader_parameter("view_range",reach)
    box_surface.shader=BLOCK
    box_surface.set_shader_parameter("grain",detail)
    box_surface.set_shader_parameter("fade_start",reach*.633)
    box_surface.set_shader_parameter("fade_end",reach)
    started=_blocks(path) and _walls(path)
    return started

func sync(geo:GEO,air:Dictionary) -> void:
    if not started:
        return
    position=geo.local(origin,false)
    visible=position.length()<reach+21000.
    if not visible:
        return
    scale=Vector3(geo.east_scale/east,1.,geo.north_scale/north)
    for key in ["night","extinction","haze"]:
        facades.set_shader_parameter(key,air[key])
        box_surface.set_shader_parameter(key,air[key])
