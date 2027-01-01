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
var approaching:Array[Dictionary]=[]
var edge_pages:Array[Dictionary]=[]
var missing_roads:Array[Dictionary]=[]
const SCAN_DISTANCE:=243.
const ROAD_MARGIN:=1580.
const WALL_MARGIN:=1770.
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
var observer:=Vector3.ZERO
var look:=Vector3.ZERO
var cone_cos:=0.
var reorder_mesh:=false
var reorder_blocks:=false
var zoom_cover:=0.
var ridge_range:=1.e8
var last_alt:=INF

# A conservative cone includes the corners of the viewport. A page can
# straddle its edge or stand above the nominal ground. Keep nearby pages
# ready behind the pilot too. Never use this score for physical distances.
func _priority(point:Vector2,d:float)->float:
    if d<1800. or look==Vector3.ZERO:return d
    var delta:=position-observer+Vector3(point.x*scale.x,0.,point.y*scale.z)
    return d if delta.dot(look)+1650.>=delta.length()*cone_cos else d+12500.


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
    if network:
        desc.altitude=geometry.get_aabb().get_center().y
        _road_visibility(item,desc.distance,absf(position.y-observer.y+desc.altitude))
    else:
        item.visible=desc.distance<reach+WALL_MARGIN
        item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    add_child(item)
    desc.node=item
    chunks+=1

func _road_visibility(item:MeshInstance3D,d:float,alt:float)->void:
    item.visible=d<road_range+ROAD_MARGIN
    # Keep the nearby elevated deck shadow. A 2 km tile outside the
    # shadow frustum need not enter the caster list on overflight.
    var shadow:=d<3350. and alt<3400.
    item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# Every district becomes due after the same distance, so the caller spreads the
# scans over a few frames. Seven frames at 300 m/s are 35 m, against 243 m
# between two scans. The first scan of a district never waits.
func stream(anchor:Vector3,budget:int,may_scan:=true)->int:
    scan_mesh(anchor,may_scan)
    return issue(need,budget)

func scan_mesh(anchor:Vector3,may_scan:bool)->void:
    scan_us=0
    if not started:return
    var now:=(position-anchor)/scale
    var due:=not scanned_at.is_finite() or now.distance_squared_to(scanned_at)>SCAN_DISTANCE*SCAN_DISTANCE
    if due and not may_scan and scanned_at.is_finite():overdue=true
    elif due:
        var began:=Time.get_ticks_usec()
        var offset:=Vector2(now.x,now.z)
        var motion:=offset-Vector2(scanned_at.x,scanned_at.z) if scanned_at.is_finite() else Vector2.ZERO
        scanned_at=now
        need.clear()
        approaching.clear()
        edge_pages.clear()
        missing_roads.clear()
        for page in pages:
            var p:Vector2=offset+page.point
            var d:=p.length()
            var limit:=float(page.range)+(ROAD_MARGIN if page.network else WALL_MARGIN)
            if d>=limit and d<limit+2.*SCAN_DISTANCE:edge_pages.append(page)
            if page.node!=null:
                if d>page.range+3350.:
                    page.node.queue_free()
                    page.node=null
                elif page.network:
                    _road_visibility(page.node,d,absf(now.y+page.altitude))
                else:page.node.visible=d<limit
            elif d<limit:
                page.distance=d
                if page.network:missing_roads.append(page)
                if not page.get("pending",false):need.append(page)
            elif loader!=null and d<limit+2.*SCAN_DISTANCE and p.dot(motion)<0. and not page.get("pending",false):
                # One scan interval to issue a read and one for the worker
                # to finish. Speculative pages never enter deck_coverage.
                page.distance=d
                approaching.append(page)
        missing_roads.sort_custom(func(a,b):return a.distance>b.distance)
        reorder_mesh=true
        scan_us=Time.get_ticks_usec()-began
    # A prefetched page can cross the visibility boundary between scans.
    # Reveal it against the current eye, without rescanning the district.
    if not edge_pages.is_empty():
        var offset:=Vector2(now.x,now.z)
        for page in edge_pages:
            if page.node==null or page.node.visible:continue
            var d:=offset.distance_to(-Vector2(page.point))
            if page.network:_road_visibility(page.node,d,absf(now.y+page.altitude))
            elif d<reach+WALL_MARGIN:page.node.visible=true
    if reorder_mesh:
        var began:=Time.get_ticks_usec()
        for page in need:page.priority=_priority(page.point,page.distance)
        need.sort_custom(func(a,b):return a.priority>b.priority)
        for page in approaching:page.priority=_priority(page.point,page.distance)
        approaching.sort_custom(func(a,b):return a.priority>b.priority)
        reorder_mesh=false
        scan_us+=Time.get_ticks_usec()-began

func issue(queue:Array[Dictionary],budget:int)->int:
    var num:=0
    if not queue.is_empty() and budget>0:
        while not queue.is_empty() and num<budget:
            var entry:Dictionary=queue.back()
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
            queue.pop_back()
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


func _block_mesh(page:Dictionary,d:float)->BoxMesh:
    # Include the maximum building extent and the whole scan interval.
    # On the coarser mesh the two roof slopes have already met in the
    # shader. The 20 triangle box can be replaced by the 12 triangle box.
    var lateral:=maxf(0.,d*minf(scale.x,scale.z)-float(page.radius)-280.)
    var vertical:=maxf(0.,observer.y-position.y-float(page.ceiling)-200.)
    var limit:=ridge_range
    if page.object!=null and page.object.multimesh.mesh==unit:limit+=360.
    return materials.flat_unit if lateral*lateral+vertical*vertical>limit*limit else unit

func buildings(budget:int,may_scan:=true)->int:
    scan_buildings(may_scan)
    return issue_buildings(budget)

func scan_buildings(may_scan:bool)->void:
    scan_us=0
    overdue=false
    var current:=Vector2((observer.x-position.x)/scale.x,(observer.z-position.z)/scale.z)
    var due:=not scan_blocks.is_finite() or current.distance_squared_to(scan_blocks)>153.*153. or absf(observer.y-position.y-last_alt)>153.
    if due and not may_scan and scan_blocks.is_finite():overdue=true
    elif due:
        var began:=Time.get_ticks_usec()
        scan_blocks=current
        last_alt=observer.y-position.y
        pending_blocks.clear()
        for page in block_pages:
            var d:=current.distance_to(page.center)
            var reach_m:=float(page.range)+zoom_cover*float(page.extra)
            if page.object!=null:
                if d>reach_m+2780.:
                    page.object.queue_free()
                    page.object=null
                else:
                    var draw:=d<reach_m+1460.
                    if page.object.visible!=draw:page.object.visible=draw
                    if draw:
                        var shape:=_block_mesh(page,d)
                        if page.object.multimesh.mesh!=shape:page.object.multimesh.mesh=shape
            elif d<reach_m+1460. and not page.get("pending",false):
                page.distance=d+float(page.band)*131.
                pending_blocks.append(page)
        reorder_blocks=true
        scan_us=Time.get_ticks_usec()-began
    if reorder_blocks:
        var began:=Time.get_ticks_usec()
        for page in pending_blocks:page.priority=_priority(page.center,page.distance)
        pending_blocks.sort_custom(func(a,b):return a.priority>b.priority)
        reorder_blocks=false
        scan_us+=Time.get_ticks_usec()-began

func issue_buildings(budget:int)->int:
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
    var centre:=Vector2((observer.x-position.x)/scale.x,(observer.z-position.z)/scale.z)
    batch.mesh=_block_mesh(page,centre.distance_to(page.center))
    batch.instance_count=packed.size()/20
    batch.buffer=packed
    var node:=MultiMeshInstance3D.new()
    node.name="Structures_%d"%chunks
    node.multimesh=batch
    node.material_override=lod_materials[int(page.band)]
    # Like the building shader, use distance on the map. A spherical
    # visibility range previously clipped whole pages on a high overflight.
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

func sync(geo:GEO,air:Dictionary,eye:=Vector3.ZERO,forward:=Vector3.ZERO,cone:=0.,lens_scale:=1.,ridge:=1.e8) -> void:
    if not started:
        return
    observer=eye
    if ridge>ridge_range or ridge<ridge_range*.75:
        # Reserve a small zoom band so a smooth lens move does not
        # invalidate every district directory on every frame.
        ridge_range=ridge*1.12
        last_alt=INF
    # Predict the next zoom step. Quantise only I/O, never the GPU fade.
    var zoom:=1.-smoothstep(.20,1.,lens_scale)
    if zoom>zoom_cover or zoom<zoom_cover-.38:
        zoom_cover=ceilf(zoom*4.)*.25
        scan_blocks=Vector2.INF
    if forward.distance_squared_to(look)>.12 or absf(cone-cone_cos)>.09:
        look=forward
        cone_cos=cone
        reorder_mesh=true
        reorder_blocks=true
    # Apply convergence per vertex in all three district materials.
    # Applying it only to the district centre displaces the bridge edges.
    var shift:=Vector3((origin[1]-geo.lon)*geo.east_scale,-geo.alt,(geo.lat-origin[0])*geo.north_scale)
    if position!=shift:position=shift
    visible=Vector2(position.x-eye.x,position.z-eye.z).length_squared()<(reach+21000.)*(reach+21000.)
    if not visible:return
    var metric:=Vector3(geo.east_scale/east,1.,geo.north_scale/north)
    if scale!=metric:scale=metric
    if local_palette:
        var convergence:=tan(deg_to_rad(geo.lat))*.5*PI/(180.*geo.north_scale)
        materials.sample(convergence,air,0.)
