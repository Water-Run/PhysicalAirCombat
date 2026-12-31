# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Civilian building footprints, estimated infill and bridge decks. Geometry
## shares a tangent frame with the streets in the satellite ground material.
const GEO=preload("res://geo.gd")
const STREAM=preload("res://road_stream.gd")
const INDEX=preload("res://district_index.gd")
var loader:STREAM
## Shared by all districts. Without one, blocks are read on the scene thread.
var reader:RefCounted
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
## Whether a scan is overdue, and what the last call spent on scanning.
var overdue:=false
var scan_us:=0
var lod_distance:=[6450.,12500.,22700.,14100.]


func install_page(geometry:ArrayMesh,desc:Dictionary)->void:
    var network:bool=desc.network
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

# Every district becomes due after the same distance, so the caller spreads the
# scans over a few frames. Seven frames at 300 m/s are 35 m, against 243 m
# between two scans. The first scan of a district never waits.
func stream(anchor:Vector3,budget:int,may_scan:=true)->int:
    scan_us=0
    if not started:return 0
    var now:=(position-anchor)/scale
    var due:=not scanned_at.is_finite() or now.distance_squared_to(scanned_at)>pow(243.,2)
    if due and not may_scan and scanned_at.is_finite():overdue=true
    elif due:
        var began:=Time.get_ticks_usec()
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
        scan_us=Time.get_ticks_usec()-began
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
                var geometry:=STREAM.Packet.build(STREAM.Packet.unpack(file,entry,covers)) if file!=null else null
                if geometry==null:
                    push_error("Truncated urban mesh in "+code)
                else:install_page(geometry,entry)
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


func buildings(budget:int,may_scan:=true)->int:
    scan_us=0
    overdue=false
    var current:=Vector2(-position.x/scale.x,-position.z/scale.z)
    var due:=not scan_blocks.is_finite() or current.distance_squared_to(scan_blocks)>153.*153.
    if due and not may_scan and scan_blocks.is_finite():overdue=true
    elif due:
        var began:=Time.get_ticks_usec()
        scan_blocks=current
        pending_blocks.clear()
        for page in block_pages:
            var d:=current.distance_to(page.center)
            if page.object!=null:
                if d>float(page.range)+2780.:
                    page.object.queue_free()
                    page.object=null
            elif d<float(page.range)+1460. and not page.get("pending",false):
                page.distance=d+float(page.band)*131.
                pending_blocks.append(page)
        pending_blocks.sort_custom(func(a,b):return a.distance>b.distance)
        scan_us=Time.get_ticks_usec()-began
    if reader==null:
        var used:=0
        while not pending_blocks.is_empty() and used<budget:
            var page:Dictionary=pending_blocks.pop_back()
            used+=install_blocks(page,_pack(block_path,[[page.first,page.n]],not compact,code,block_count,omitted,bridge)[0])
        return used
    while not pending_blocks.is_empty() and not reader.full():
        var pages_:=[]
        var rows:=[]
        while not pending_blocks.is_empty() and rows.size()<6:
            var page:Dictionary=pending_blocks.pop_back()
            page.pending=true
            pages_.append(page)
            rows.append([page.first,page.n])
        reader.ask([weakref(self),pages_],_pack.bind(block_path,rows,not compact,code,block_count,omitted,bridge))
    return 0

# Expand the boxes of several pages. The factory only reads its index of
# replacement housing, which never changes after opening.
static func _pack(path:String,rows:Array,rooftop:bool,key_:String,total:int,skip:PackedInt32Array,factory:RefCounted)->Array:
    var out:=[]
    var src:=FileAccess.open(path,FileAccess.READ)
    for row in rows:
        var packed:=PackedFloat32Array()
        if src!=null:
            src.seek(40+int(row[0])*40)
            packed=factory.city_batch(src.get_buffer(int(row[1])*40).to_float32_array(),rooftop,key_,int(row[0]),total,skip)
        out.append(packed)
    return out

func install_blocks(page:Dictionary,packed:PackedFloat32Array)->int:
    page.erase("pending")
    if packed.is_empty() or page.object!=null:return 0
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
    return 1+packed.size()/60000

func open(path:String,detail:Texture2D,low:bool,key_:String,surface_:ShaderMaterial,factory:RefCounted,
          index:INDEX=null) -> bool:
    if index==null:
        index=INDEX.new(path,key_,low,rail_clearance,replaced)
        index.decode()
    if not index.ready or index.code!=key_ or index.base!=path:return false
    bridge=factory
    code=key_
    name="District_"+code
    road=surface_
    compact=low
    road_path=index.road_path
    wall_path=index.wall_path
    block_path=index.block_path
    road_range=index.road_range
    reach=index.reach
    lod_distance=index.lod_distance
    origin=index.origin
    east=index.east
    north=index.north
    omitted=index.omitted
    block_count=index.block_count
    pages=index.pages
    block_pages=index.block_pages
    count=index.count
    if materials==null:
        local_palette=true
        materials=PALETTE.new()
    materials.setup(detail,reach,lod_distance)
    facades=materials.wall
    unit=materials.unit
    lod_materials=materials.bands
    started=true
    return true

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
