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
var code:=""
var road:ShaderMaterial
var pages:Array[Dictionary]=[]
var road_path:=""
var road_range:=10600.
var scanned_at:=Vector3.INF
var need:Array[Dictionary]=[]
var supports:=ShaderMaterial.new()

func _data_block(buffer:PackedByteArray,offset:int,empty,count_:int,bytes:int):
    var header:=var_to_bytes(empty)
    header.encode_u32(4,count_)
    header.append_array(buffer.slice(offset,offset+count_*bytes))
    return bytes_to_var(header)

func _directory(path:String,network:bool)->bool:
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null or file.get_buffer(4).get_string_from_ascii()!="WL01":
        return false
    var n:=file.get_32()
    if n>1000:return false
    for k in n:
        var x:=int(file.get_32())
        var z:=int(file.get_32())
        if x>=2147483648:x-=4294967296
        if z>=2147483648:z-=4294967296
        var nv:=file.get_32()
        var ni:=file.get_32()
        var size_bytes:=file.get_32()
        var encoded:=file.get_32()
        if nv<1 or ni<3 or size_bytes!=nv*40+ni*4 or size_bytes>64*1024*1024 or encoded>size_bytes+4128:
            return false
        var desc:={"point":Vector2((x+.5)*2000.,(z+.5)*2000.),"offset":file.get_position(),
            "vertices":nv,"size":size_bytes,"encoded":encoded,"node":null,"distance":0.}
        if network:
            pages.append(desc)
        else:
            _chunk(file,desc,false)
        file.seek(desc.offset+desc.encoded)
    return true

func _chunk(file:FileAccess,desc:Dictionary,network:bool)->void:
    file.seek(desc.offset)
    var payload:=file.get_buffer(desc.encoded).decompress(desc.size,FileAccess.COMPRESSION_DEFLATE)
    if payload.size()!=desc.size:return
    var nv:int=desc.vertices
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
    item.name=("Road_" if network else "Footprint_")+str(chunks)
    item.mesh=geometry
    item.material_override=road if network else facades
    item.extra_cull_margin=46.
    item.visibility_range_end=(road_range if network else reach)+1580.
    item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    add_child(item)
    desc.node=item
    chunks+=1

func stream(anchor:Vector3,budget:int)->int:
    if not started:return 0
    var now:=position-anchor
    if not scanned_at.is_finite() or now.distance_squared_to(scanned_at)>pow(243.,2):
        scanned_at=now
        need.clear()
        for page in pages:
            var p:Vector2=Vector2(now.x,now.z)+page.point
            var d:=p.length()
            if page.node!=null:
                if d>road_range+3350.:
                    page.node.queue_free()
                    page.node=null
            elif d<road_range+1550.:
                page.distance=d
                need.append(page)
        need.sort_custom(func(a,b):return a.distance>b.distance)
    var num:=0
    if not need.is_empty() and budget>0:
        var file:=FileAccess.open(road_path,FileAccess.READ)
        while not need.is_empty() and num<budget:
            var entry:Dictionary=need.pop_back()
            _chunk(file,entry,true)
            num+=1
    return num

func _blocks(path:String) -> bool:
    var src:=FileAccess.open(path+"/city/"+code+".blocks",FileAccess.READ)
    if src==null or src.get_buffer(4).get_string_from_ascii()!="BL01":
        return false
    var entries:=src.get_32()
    if entries>300000 or src.get_length()!=entries*40+40:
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
        if mode in [0,2] or (compact and mode==1 and h<23. and i%3!=0):
            continue
        var tile:=Vector3i(floori(x/2520.),int(mode==3),floori(z/2520.))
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
        else:
            paint=Color("948d81")
        var basis_:=Basis(Vector3.UP,yaw)
        var batch:TILES=cells[tile]
        batch.block(Vector3(x,y+(h-increment)*.5,z),Vector3(w,h+increment,d),paint,style,basis_)
        count+=1
        if mode==1 and h>34. and not compact:
            batch.block(Vector3(x,y+h+1.13,z),Vector3(w*.369,2.39,d*.54),Color("b6b3ad"),5.,basis_)
    for tile in cells:
        var batch:TILES=cells[tile]
        var node:=batch.compile(self,"City_%04d"%chunks,unit,supports if tile.y else box_surface)
        node.visibility_range_end=(road_range if tile.y else reach)+1450.
        chunks+=1
    cells.clear()
    return true

func open(path:String,detail:Texture2D,low:bool,key_:String,surface_:ShaderMaterial) -> bool:
    code=key_
    name="District_"+code
    road=surface_
    road_path=path+"/city/"+code+".roads"
    road_range=4510. if low else 11660.
    compact=low
    reach=10280. if compact else 21200.
    facades.shader=WALL
    facades.set_shader_parameter("grain",detail)
    facades.set_shader_parameter("view_range",reach)
    box_surface.shader=BLOCK
    box_surface.set_shader_parameter("grain",detail)
    box_surface.set_shader_parameter("fade_start",reach*.633)
    box_surface.set_shader_parameter("fade_end",reach)
    supports=box_surface.duplicate()
    supports.set_shader_parameter("fade_start",road_range*.77)
    supports.set_shader_parameter("fade_end",road_range*.97)
    started=_blocks(path) and _directory(path+"/city/"+code+".walls",false) and _directory(road_path,true)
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
        supports.set_shader_parameter(key,air[key])
