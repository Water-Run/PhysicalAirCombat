# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Civilian building footprints, estimated infill and bridge decks. Geometry
## shares a tangent frame with the streets in the satellite ground material.
const GEO=preload("res://geo.gd")
const STREAM=preload("res://road_stream.gd")
var loader:STREAM
const TILES=preload("res://instances.gd")
const PALETTE=preload("res://urban_materials.gd")
var materials:PALETTE
var local_palette:=false
var facades:ShaderMaterial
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
var omitted:=PackedInt32Array()
var block_count:=0
var road:ShaderMaterial
var pages:Array[Dictionary]=[]
var road_path:=""
var wall_path:=""
var road_range:=10600.
var scanned_at:=Vector3.INF
var need:Array[Dictionary]=[]
var missing_roads:Array[Dictionary]=[]
var lod_materials:Array[ShaderMaterial]=[]
var block_pages:Array[Dictionary]=[]
var pending_blocks:Array[Dictionary]=[]
var block_path:=""
var bridge:RefCounted
var unit:BoxMesh
var scan_blocks:=Vector2.INF
var lod_distance:=[6450.,12500.,22700.,14100.]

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
                # A small facade page can be replaced in its entirety.
                # It has no visible triangles, so do not enqueue an empty
                # mesh or later request surface 0 on an empty resource.
                var removed:=0
                for j in range(0,cut[3].size(),2):
                    removed+=int(cut[3][j+1])-int(cut[3][j])
                if removed==ni:
                    file.seek(desc.offset+desc.encoded)
                    continue
                desc["omit"]=cut[3]
        pages.append(desc)
        file.seek(desc.offset+desc.encoded)
    return file.get_position()==file.get_length()

func install_page(arrays:Array,desc:Dictionary)->void:
    var network:bool=desc.network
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
        missing_roads.clear()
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
                if page.network:missing_roads.append(page)
                if not page.get("pending",false):need.append(page)
        missing_roads.sort_custom(func(a,b):return a.distance>b.distance)
        need.sort_custom(func(a,b):return a.distance>b.distance)
    var num:=0
    if not need.is_empty() and budget>0:
        while not need.is_empty() and num<budget:
            var entry:Dictionary=need.back()
            var path:=road_path if entry.network else wall_path
            var covers:Array=[] if entry.network else rail_clearance.get("covers",[])
            if loader!=null:
                if not loader.issue(self,entry,path,covers):break
            else:
                var file:=FileAccess.open(path,FileAccess.READ)
                var arrays:=STREAM.Packet.unpack(file,entry,covers) if file!=null else []
                if arrays.is_empty():
                    push_error("Truncated urban mesh in "+code)
                else:install_page(arrays,entry)
            need.pop_back()
            num+=1+int(entry.size)/1048576
    return num

# Largest disk in which every requested road mesh has arrived. The
# margin covers the half diagonal of a 2 km page plus the scan step.
func deck_coverage()->float:
    if not visible:return 0.
    while not missing_roads.is_empty() and missing_roads.back().node!=null:
        missing_roads.pop_back()
    if missing_roads.is_empty():return road_range
    return maxf(0.,float(missing_roads.back().distance)-1730.)

func _blocks(path:String) -> bool:
    block_path=path+"/city/"+code+".blocks"
    var src:=FileAccess.open(block_path,FileAccess.READ)
    if src==null or src.get_buffer(4).get_string_from_ascii()!="BL01":return false
    var entries:=src.get_32()
    if entries>2000000 or src.get_length()!=entries*40+40:return false
    if int(replaced.get("count",entries))!=entries:
        push_error("Stale landmark replacements for "+code)
        return false
    var exclude_blocks:Array=rail_clearance.get("skip",[]).duplicate()
    for index in replaced.get("skip",[]):
        if index<0 or index>=entries:return false
        var k:=exclude_blocks.bsearch(int(index))
        if k==exclude_blocks.size() or int(exclude_blocks[k])!=int(index):
            exclude_blocks.insert(k,int(index))
    omitted=PackedInt32Array(exclude_blocks)
    block_count=entries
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
        var packed:PackedFloat32Array=bridge.city_batch(values,not compact,code,int(page.first),block_count,omitted)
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
    if compact:lod_distance=[3290.,6210.,10500.,5940.]
    if materials==null:
        local_palette=true
        materials=PALETTE.new()
    materials.setup(detail,reach,lod_distance)
    facades=materials.wall
    unit=materials.unit
    lod_materials=materials.bands
    started=_blocks(path) and _directory(wall_path,false) and _directory(road_path,true)
    return started

func sync(geo:GEO,air:Dictionary) -> void:
    if not started:
        return
    # Apply convergence per vertex in all three district materials.
    # Applying it only to the district centre displaces the bridge edges.
    var shift:=Vector3((origin[1]-geo.lon)*geo.east_scale,-geo.alt,(geo.lat-origin[0])*geo.north_scale)
    if position!=shift:position=shift
    visible=position.length_squared()<(reach+21000.)*(reach+21000.)
    if not visible:return
    var metric:=Vector3(geo.east_scale/east,1.,geo.north_scale/north)
    if scale!=metric:scale=metric
    if local_palette:
        var convergence:=tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale)
        materials.sample(convergence,air,0.)
