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
var rail_clearance:Dictionary={}
var replaced:Dictionary={}
var exclude_blocks:Array=[]
var road:ShaderMaterial
var pages:Array[Dictionary]=[]
var road_path:=""
var wall_path:=""
var road_range:=10600.
var scanned_at:=Vector3.INF
var need:Array[Dictionary]=[]
var supports:=ShaderMaterial.new()
var lod_materials:Array[ShaderMaterial]=[]
var block_pages:Array[Dictionary]=[]
var pending_blocks:Array[Dictionary]=[]
var block_path:=""
var bridge:RefCounted
var unit:=BoxMesh.new()
var scan_blocks:=Vector2.INF
var lod_distance:=[6450.,12500.,22700.,14100.]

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
            "vertices":nv,"size":size_bytes,"encoded":encoded,"node":null,"distance":0.,
            "network":network,"range":road_range if network else reach}
        if desc.offset+encoded>file.get_length():return false
        # A dense urban district can contain hundreds of thousands of
        # facade triangles. Read its directory now, then stream both types
        # of surface in order of proximity to the current camera.
        if not network and not replaced.is_empty():
            var lookup:Dictionary=replaced.walls
            var cut:Array=lookup.get("%d,%d"%[x,z],[])
            if not cut.is_empty():
                if cut.size()!=4 or nv!=int(cut[0]) or ni!=int(cut[1]) or encoded!=int(cut[2]):return false
                var last:=0
                if cut[3].size()%2:return false
                for stop in cut[3]:
                    if stop<last or stop>ni or int(stop)%3:return false
                    last=int(stop)
                desc["omit"]=cut[3]
        pages.append(desc)
        file.seek(desc.offset+desc.encoded)
    return file.get_position()==file.get_length()

func _chunk(file:FileAccess,desc:Dictionary,network:bool)->void:
    file.seek(desc.offset)
    var payload:=file.get_buffer(desc.encoded).decompress(desc.size,FileAccess.COMPRESSION_DEFLATE)
    if payload.size()!=desc.size:
        push_error("Truncated urban mesh in "+code)
        return
    var nv:int=desc.vertices
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=_data_block(payload,0,PackedVector3Array(),nv,12)
    arrays[Mesh.ARRAY_NORMAL]=_data_block(payload,nv*12,PackedVector3Array(),nv,12)
    arrays[Mesh.ARRAY_TEX_UV]=_data_block(payload,nv*24,PackedVector2Array(),nv,8)
    arrays[Mesh.ARRAY_TEX_UV2]=_data_block(payload,nv*32,PackedVector2Array(),nv,8)
    arrays[Mesh.ARRAY_INDEX]=payload.slice(nv*40).to_int32_array()
    # A large station shell should leave its rail approaches open. Match
    # measured faces by the per-building seed within the source tile.
    if not network and rail_clearance.has("covers"):
        var points:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
        var flags:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV2]
        for canopy in rail_clearance.covers:
            var where_:=Vector2(canopy[3]+.5,canopy[4]+.5)*2000.
            if not where_.is_equal_approx(desc.point):continue
            for i in points.size():
                if absf(flags[i].y-canopy[1])>.00000003:continue
                var top:bool=arrays[Mesh.ARRAY_NORMAL][i].y>.5 or arrays[Mesh.ARRAY_TEX_UV][i].y>0.
                points[i].y=float(canopy[2])-(0. if top else 1.35)
                flags[i].x=3.
        arrays[Mesh.ARRAY_VERTEX]=points
        arrays[Mesh.ARRAY_TEX_UV2]=flags
    if desc.has("omit"):
        # Mesh triangle ranges are prepared from building seeds at cook
        # time. Keep the original page and all unrelated vertices intact.
        var keep:=PackedInt32Array()
        var begin:=0
        var src:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
        for i in range(0,desc.omit.size(),2):
            keep.append_array(src.slice(begin,int(desc.omit[i])))
            begin=int(desc.omit[i+1])
        keep.append_array(src.slice(begin))
        arrays[Mesh.ARRAY_INDEX]=keep
    var geometry:=ArrayMesh.new()
    if not arrays[Mesh.ARRAY_INDEX].is_empty():
        geometry.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    var item:=MeshInstance3D.new()
    item.name=("Road_" if network else "Footprint_")+str(chunks)
    item.mesh=geometry
    item.material_override=road if network else facades
    item.extra_cull_margin=46.
    # Road pages are selected in the horizontal tangent plane. A 3-D
    # distance gate deleted even the tile under a high-altitude observer.
    # The loader below handles horizontal range and the warm cache.
    if not network:item.visibility_range_end=reach+1580.
    if network:
        desc.altitude=geometry.get_aabb().get_center().y
        _road_visibility(item,desc.distance,absf(position.y+desc.altitude))
    else:item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    add_child(item)
    desc.node=item
    chunks+=1

func _road_visibility(item:MeshInstance3D,d:float,alt:float)->void:
    item.visible=d<road_range+1580.
    # Keep the nearby elevated deck shadow. A 2 km tile outside the
    # shadow frustum need not enter the caster list on overflight.
    var shadow:=d<3350. and alt<3400.
    item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func stream(anchor:Vector3,budget:int)->int:
    if not started:return 0
    var now:=(position-anchor)/scale
    if not scanned_at.is_finite() or now.distance_squared_to(scanned_at)>pow(243.,2):
        scanned_at=now
        need.clear()
        for page in pages:
            var p:Vector2=Vector2(now.x,now.z)+page.point
            var d:=p.length()
            if page.node!=null:
                if d>page.range+3350.:
                    page.node.queue_free()
                    page.node=null
                elif page.network:
                    _road_visibility(page.node,d,absf(now.y+page.altitude))
            elif d<page.range+1550.:
                page.distance=d
                need.append(page)
        need.sort_custom(func(a,b):return a.distance>b.distance)
    var num:=0
    if not need.is_empty() and budget>0:
        var roads:FileAccess
        var walls:FileAccess
        while not need.is_empty() and num<budget:
            var entry:Dictionary=need.pop_back()
            if entry.network:
                if roads==null:roads=FileAccess.open(road_path,FileAccess.READ)
                _chunk(roads,entry,true)
            else:
                if walls==null:walls=FileAccess.open(wall_path,FileAccess.READ)
                _chunk(walls,entry,false)
            num+=1+int(entry.size)/1048576
    return num

func _blocks(path:String) -> bool:
    block_path=path+"/city/"+code+".blocks"
    var src:=FileAccess.open(block_path,FileAccess.READ)
    if src==null or src.get_buffer(4).get_string_from_ascii()!="BL01":return false
    var entries:=src.get_32()
    if entries>2000000 or src.get_length()!=entries*40+40:return false
    if int(replaced.get("count",entries))!=entries:
        push_error("Stale landmark replacements for "+code)
        return false
    exclude_blocks=rail_clearance.get("skip",[]).duplicate()
    for index in replaced.get("skip",[]):
        if index<0 or index>=entries:return false
        var k:=exclude_blocks.bsearch(int(index))
        if k==exclude_blocks.size() or int(exclude_blocks[k])!=int(index):
            exclude_blocks.insert(k,int(index))
    if rail_clearance.get("count",entries)!=entries:
        push_error("Stale rail clearance index for "+code)
        return false
    var lon:=src.get_double()
    var lat:=src.get_double()
    origin=[lat,lon,0.]
    east=src.get_double()
    north=src.get_double()
    var directory:=FileAccess.open(path+"/city/"+code+".cells",FileAccess.READ)
    if directory==null or directory.get_buffer(4).get_string_from_ascii()!="CX01":return false
    var stride:=float(directory.get_32())
    var total:=directory.get_32()
    if directory.get_length()!=12+28*total:return false
    for j in total:
        var x:=directory.get_32()
        var z:=directory.get_32()
        if x>=2147483648:x-=4294967296
        if z>=2147483648:z-=4294967296
        var tier:=directory.get_32()
        var index:=directory.get_32()
        var n:=directory.get_32()
        directory.get_float()
        directory.get_float()
        if tier>=4 or index+n>entries:continue
        var target:float=lod_distance[tier]
        block_pages.append({"center":Vector2(x+.5,z+.5)*stride,"range":target,
            "band":tier,"first":index,"n":n,"object":null,"distance":0.})
        count+=n
    return true

func buildings(budget:int)->int:
    var current:=Vector2(-position.x/scale.x,-position.z/scale.z)
    if not scan_blocks.is_finite() or current.distance_squared_to(scan_blocks)>153.*153.:
        scan_blocks=current
        pending_blocks.clear()
        for page in block_pages:
            var d:=current.distance_to(page.center)
            if page.object!=null:
                if d>float(page.range)+2780.:
                    page.object.queue_free()
                    page.object=null
            elif d<float(page.range)+1460.:
                page.distance=d+float(page.band)*131.
                pending_blocks.append(page)
        pending_blocks.sort_custom(func(a,b):return a.distance>b.distance)
    if pending_blocks.is_empty() or budget<=0:return 0
    var src:=FileAccess.open(block_path,FileAccess.READ)
    var used:=0
    while not pending_blocks.is_empty() and used<budget:
        var page:Dictionary=pending_blocks.pop_back()
        src.seek(40+int(page.first)*40)
        var values:=src.get_buffer(int(page.n)*40).to_float32_array()
        if not exclude_blocks.is_empty():
            var skip:Array=exclude_blocks
            var at:=skip.bsearch(int(page.first))
            var a:=0
            var retained:=PackedFloat32Array()
            while at<skip.size() and int(skip[at])<page.first+page.n:
                var b:=(int(skip[at])-int(page.first))*10
                retained.append_array(values.slice(a,b))
                a=b+10
                at+=1
            if a>0:
                retained.append_array(values.slice(a))
                values=retained
        if values.is_empty():continue
        var packed:PackedFloat32Array=bridge.city_batch(values,not compact)
        if packed.is_empty():continue
        var batch:=MultiMesh.new()
        batch.transform_format=MultiMesh.TRANSFORM_3D
        batch.use_colors=true
        batch.use_custom_data=true
        batch.mesh=unit
        batch.instance_count=packed.size()/20
        batch.buffer=packed
        var node:=MultiMeshInstance3D.new()
        node.name="Structures_%d"%chunks
        node.multimesh=batch
        node.material_override=lod_materials[int(page.band)]
        node.visibility_range_end=float(page.range)+1850.
        node.extra_cull_margin=54.
        node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if not compact else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(node)
        page.object=node
        chunks+=1
        used+=1+packed.size()/60000
    return used

func open(path:String,detail:Texture2D,low:bool,key_:String,surface_:ShaderMaterial,factory:RefCounted) -> bool:
    bridge=factory
    code=key_
    name="District_"+code
    road=surface_
    road_path=path+"/city/"+code+".roads"
    wall_path=path+"/city/"+code+".walls"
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
    if compact:lod_distance=[3290.,6210.,10500.,5940.]
    for reach_ in lod_distance:
        var m:ShaderMaterial=box_surface.duplicate()
        m.set_shader_parameter("fade_start",float(reach_)*.79)
        m.set_shader_parameter("fade_end",float(reach_))
        lod_materials.append(m)
    started=_blocks(path) and _directory(wall_path,false) and _directory(road_path,true)
    return started

func sync(geo:GEO,air:Dictionary) -> void:
    if not started:
        return
    # Apply convergence per vertex in all three district materials.
    # Applying it only to the district centre displaces the bridge edges.
    position=Vector3((origin[1]-geo.lon)*geo.east_scale,-geo.alt,(geo.lat-origin[0])*geo.north_scale)
    visible=position.length()<reach+21000.
    if not visible:
        return
    scale=Vector3(geo.east_scale/east,1.,geo.north_scale/north)
    var convergence:=tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale)
    facades.set_shader_parameter("convergence",convergence)
    for mat in lod_materials:mat.set_shader_parameter("convergence",convergence)
    for key in ["night","extinction","haze"]:
        facades.set_shader_parameter(key,air[key])
        box_surface.set_shader_parameter(key,air[key])
        supports.set_shader_parameter(key,air[key])
        for mat in lod_materials:mat.set_shader_parameter(key,air[key])
