# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const COLORS:=[Color("fbd37a"),Color("6ce0fa"),Color("a89acb"),Color("a7b3bd")]
const OVERLAYS=preload("res://chart_overlays.gd")
const JOBS=preload("res://chart_jobs.gd")
const KEY:=["地面","高架","隧道","层位待核"]
var cells:Array=[]
var stops:Array=[]
var is_road:=false
var initialized:=false
var unknown:=false
var pages:Dictionary={}
# Reuse immutable lines between in-flight, pause and planning charts.
static var library:Dictionary={}

# Workers decode independent archives into plain arrays. Only the render
# thread publishes pages and allocates rendering resources. Concurrent
# charts subscribe to the same task, even while a map is being closed.
static var budget_frame:=-1
static var uploaded_us:=0
class Archive:
    var cells:Array=[]
    var stops:Array=[]
    var unknown:=false
    var pages:Dictionary={}
    var buffers:Dictionary={}
    var quad:QuadMesh
    var grid:Dictionary={}
    var uploaded:=0

var cache:Archive
var path_:=""
var last_upload:=-1
var stop_bounds:=Rect2i()
var nearby_stops:Array=[]

# Half-degree bins only select candidates. A local view should not test
# every station and motorway exit in the atlas on each mouse motion.
static func _index_stops(rows:Array)->Dictionary:
    var grid:Dictionary={}
    for i in rows.size():
        var row:Array=rows[i]
        var key:=Vector2i(floori(row[1]*2.),floori(row[0]*2.))
        if not grid.has(key):grid[key]=[]
        grid[key].append(i)
    return grid

func _nearby(geo:GEO,origin:Vector2,size:Vector2,scale:float)->Array:
    # Pad the candidate region by a pixel, leaving final clipping to names().
    var dx:=2./(geo.east_scale*scale)
    var dy:=2./(geo.north_scale*scale)
    var first:=Vector2i(floori(2.*geo.lon-(origin.x+1.)*dx),floori(2.*geo.lat+(origin.y-size.y-1.)*dy))
    var end:=Vector2i(1+floori(2.*geo.lon+(size.x-origin.x+1.)*dx),1+floori(2.*geo.lat+(origin.y+1.)*dy))
    var bounds:=Rect2i(first,end-first)
    if stop_bounds==bounds:return nearby_stops
    stop_bounds=bounds
    var grid:=cache.grid
    var indices:Array[int]=[]
    for x in range(first.x,end.x):
        for y in range(first.y,end.y):
            var key:=Vector2i(x,y)
            if grid.has(key):indices.append_array(grid[key])
    # Higher priority names occupy space first. Never let a bin boundary
    # change the original sort order or the choice between two close stops.
    indices.sort()
    nearby_stops.clear()
    for i in indices:nearby_stops.append(stops[i])
    return nearby_stops

static func _build(cells_:Array)->Dictionary:
    var groups:Dictionary={}
    for row in cells_:
        var key:=Vector2i((row[0]/100000.).floor())
        var page:=Vector3i(key.x,key.y,int(row[3]))
        if not groups.has(page):groups[page]=[]
        groups[page].append(row)
    var result:Dictionary={}
    for page:Vector3i in groups:
        var data:PackedFloat32Array=ClassDB.class_call_static("FlightAtlas","chart_batch",groups[page])
        if data.is_empty():continue
        if not result.has(page.z):result[page.z]=[]
        var bounds:=Rect2(Vector2(page.x,page.y)*100000.,Vector2.ONE*100000.).grow(8100.)
        result[page.z].append([bounds,data])
    return result

# A modest time budget also bounds latency when a second chart opens
# during a pan. Preserve immutable GPU meshes, discard temporary bytes.
func upload_step()->bool:
    if cache==null:return false
    var buffers:=cache.buffers
    # Another open chart may have uploaded pages since our last draw.
    var dirty:=last_upload!=cache.uploaded
    last_upload=cache.uploaded
    if buffers.is_empty():return dirty
    var now:=Engine.get_process_frames()
    if budget_frame!=now:
        budget_frame=now
        uploaded_us=0
    for service in buffers.keys():
        if not pages.has(service):pages[service]=[]
        var waiting:Array=buffers[service]
        while not waiting.is_empty():
            if uploaded_us>=2100:return dirty
            var before:=Time.get_ticks_usec()
            var page:Array=waiting.pop_back()
            var bounds:Rect2=page[0]
            var data:PackedFloat32Array=page[1]
            var batch:=MultiMesh.new()
            batch.transform_format=MultiMesh.TRANSFORM_2D
            batch.use_custom_data=true
            batch.mesh=cache.quad
            batch.instance_count=data.size()/12
            batch.buffer=data
            batch.custom_aabb=AABB(Vector3(bounds.position.x,bounds.position.y,-1.),Vector3(bounds.size.x,bounds.size.y,2.))
            pages[service].append([bounds,batch])
            last_upload+=1
            cache.uploaded=last_upload
            uploaded_us+=Time.get_ticks_usec()-before
            dirty=true
        buffers.erase(service)
    return dirty

static func _decode(path:String,is_road_map:bool,result:Archive)->void:
    var file:=FileAccess.open(path,FileAccess.READ)
    if file==null:return
    var parsed:=[]
    var tag:=file.get_buffer(4).get_string_from_ascii()
    if tag not in ["RM01","RM02"]:return
    var n:=file.get_32()
    if n>20000:return
    for i in n:
        var x:=file.get_32()
        var z:=file.get_32()
        if x>=2147483648:x-=4294967296
        if z>=2147483648:z-=4294967296
        var type:=int(file.get_32())
        var count:=int(file.get_32())
        if type>=(12 if tag=="RM02" else 3) or count<=0 or count>250000:return
        var bytes:=var_to_bytes(PackedVector2Array())
        bytes.encode_u32(4,2*count)
        bytes.append_array(file.get_buffer(16*count))
        var coords:Variant=bytes_to_var(bytes)
        if not coords is PackedVector2Array or coords.size()!=2*count:return
        parsed.append([Vector2(x+.5,z+.5)*20000.,type%4,coords,type/4])
        if type%4==3:result.unknown=true
    var length:=file.get_32()
    if length>1000000 or file.get_position()+length!=file.get_length():return
    var names:Variant=JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
    if not names is Array:return
    result.cells=parsed
    result.stops=names
    # Interchanges and intercity rail are considered before minor stops.
    if not is_road_map:result.stops.sort_custom(func(a,b):return int(a[3] if a.size()>=4 else 0)>int(b[3] if b.size()>=4 else 0))
    result.buffers=_build(parsed)
    result.grid=_index_stops(names)

static func _publish(path:String,result:Archive)->void:
    if not result.buffers.is_empty():
        result.quad=QuadMesh.new()
        result.quad.size=Vector2.ONE
    # Remember unavailable optional layers too.
    library[path]=result

func _subscribe()->void:
    cache=library[path_]
    cells=cache.cells
    stops=cache.stops
    unknown=cache.unknown
    pages=cache.pages
    last_upload=cache.uploaded
    stop_bounds=Rect2i()
    initialized=true

func request(root:String,filename:String="railway-map.rlm")->bool:
    var path:=root+"/city/"+filename
    if initialized and path==path_:return true
    if path_!=path:
        initialized=false
        cache=null
        stops=[]
        cells=[]
        pages={}
    is_road=filename=="roads-map.rlm"
    path_=path
    if library.has(path_):
        _subscribe()
        return true
    if not JOBS.pending(path_):
        var result:=Archive.new()
        JOBS.request(path_,_decode.bind(path_,is_road,result),_publish.bind(path_,result))
    return poll()

func poll()->bool:
    if initialized:return true
    if path_.is_empty():return false
    if not library.has(path_):return false
    _subscribe()
    return true

func pending()->bool:
    return not path_.is_empty() and (not initialized or not cache.buffers.is_empty() or last_upload!=cache.uploaded)

# Synchronous reader for archive validation, without a scene or frame loop.
func open(root:String,filename:String="railway-map.rlm")->void:
    if initialized:return
    path_=root+"/city/"+filename
    is_road=filename=="roads-map.rlm"
    JOBS.join(path_)
    if not library.has(path_):
        var result:=Archive.new()
        _decode(path_,is_road,result)
        _publish(path_,result)
    _subscribe()

func draw_service(canvas:Control,geo:GEO,origin:Vector2,scale:float,service:int)->void:
    if not initialized:return
    var at:=Vector2(geo.world_x,geo.world_z)
    var width:=Vector2(geo.east_scale/100120.,geo.north_scale/110790.)*scale
    var view:=Rect2(-origin/width+at,canvas.size/width)
    canvas.draw_set_transform(origin-at*width,0.,width)
    for row in pages.get(service,[]):
        if view.intersects(row[0]):canvas.draw_multimesh(row[1],null)
    canvas.draw_set_transform(Vector2.ZERO)

func names(canvas:Control,geo:GEO,origin:Vector2,scale:float,service:int,labels:OVERLAYS.LabelBoxes)->void:
    var span:=canvas.size.y/scale
    var occupied:={}
    var font:=C.font(0)
    if stops.is_empty() or span>520000. or is_road and span>87000.:return
    var room:=Rect2(Vector2(12.,55.),canvas.size-Vector2(24.,120.))
    for stop in _nearby(geo,origin,canvas.size,scale):
        var mask:=int(stop[3]) if stop.size()>=4 else 1
        if (mask&service)==0:continue
        # Roads group 3 denotes a motorway junction, not a station.
        var junction:=is_road and mask==3
        if junction and span>47500.:continue
        if not is_road and span>235000. and mask<4:continue
        var point:=origin+Vector2((stop[1]-geo.lon)*geo.east_scale,(geo.lat-stop[0])*geo.north_scale)*scale
        if not room.has_point(point):continue
        var cell:=Vector2i(floorf(stop[1]*geo.east_scale*scale/132.),floorf(stop[0]*geo.north_scale*scale/52.))
        if span>96000. and occupied.has(cell):continue
        var name_:=OVERLAYS.display_name(stop[2],stop[0],stop[1])
        if junction:
            if not name_.contains("互通") and not name_.contains("出口"):
                name_=str({"zh_CN":"出口","zh_TW":"出口","ja":"出口","ko":"출구","fr":"Sortie","de":"Ausfahrt","es":"Salida","ru":"Выезд"}.get(OVERLAYS.LABELS.locale,"Exit"))+" "+name_
        elif OVERLAYS.is_short_code(name_):continue
        var box:=Rect2(point-Vector2(4.,12.),Vector2(16.+font.get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x,23.))
        if box.end.x>canvas.size.x or labels.occupied(box):continue
        occupied[cell]=true
        labels.append(box)
        canvas.draw_circle(point,4.,Color("17242d"))
        canvas.draw_circle(point,2.6,Color("ffe098"))
        canvas.draw_string_outline(font,point+Vector2(7.,5.),name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13,4,Color("121923"))
        canvas.draw_string(font,point+Vector2(7.,5.),name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13,C.ON_MEDIA)
        if labels.count>118:break
