# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const COLORS:=[Color("fbd37a"),Color("6ce0fa"),Color("a89acb"),Color("a7b3bd")]
const OVERLAYS=preload("res://chart_overlays.gd")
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
static var tasks:Dictionary={}
static var budget_frame:=-1
static var uploaded_us:=0
var cache:Array=[]
var path_:=""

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
    if cache.is_empty():return false
    var buffers:Dictionary=cache[4]
    if buffers.is_empty():return false
    var now:=Engine.get_process_frames()
    if budget_frame!=now:
        budget_frame=now
        uploaded_us=0
    var dirty:=false
    var quad:QuadMesh=cache[5]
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
            batch.mesh=quad
            batch.instance_count=data.size()/12
            batch.buffer=data
            batch.custom_aabb=AABB(Vector3(bounds.position.x,bounds.position.y,-1.),Vector3(bounds.size.x,bounds.size.y,2.))
            pages[service].append([bounds,batch])
            uploaded_us+=Time.get_ticks_usec()-before
            dirty=true
        buffers.erase(service)
    return dirty

func _decode(path:String)->void:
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
        if type%4==3:unknown=true
    var length:=file.get_32()
    if length>1000000 or file.get_position()+length!=file.get_length():return
    var names:Variant=JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
    if not names is Array:return
    cells=parsed
    stops=names
    # Interchanges and intercity rail are considered before minor stops.
    if not is_road:stops.sort_custom(func(a,b):return int(a[3] if a.size()>=4 else 0)>int(b[3] if b.size()>=4 else 0))
    cache=[cells,stops,unknown,{},_build(cells),null]

static func _publish(path:String,source:RefCounted)->void:
    if source.cache.is_empty():
        # Cache an unavailable optional layer once, rather than opening
        # a missing archive on every refresh.
        library[path]=[[],[],false,{},{},null]
        return
    var quad:=QuadMesh.new()
    quad.size=Vector2.ONE
    source.cache[5]=quad
    library[path]=source.cache

func _subscribe()->void:
    cache=library[path_]
    cells=cache[0]
    stops=cache[1]
    unknown=cache[2]
    pages=cache[3]
    initialized=true

func request(root:String,filename:String="railway-map.rlm")->bool:
    if initialized:return true
    is_road=filename=="roads-map.rlm"
    path_=root+"/city/"+filename
    if library.has(path_):
        _subscribe()
        return true
    if not tasks.has(path_):
        var job:RefCounted=get_script().new()
        job.is_road=is_road
        var task:=WorkerThreadPool.add_task(job._decode.bind(path_),false,"Chart "+filename)
        tasks[path_]=[task,job]
    return poll()

func poll()->bool:
    if initialized:return true
    if path_.is_empty():return false
    if tasks.has(path_):
        var work:Array=tasks[path_]
        if not WorkerThreadPool.is_task_completed(work[0]):return false
        WorkerThreadPool.wait_for_task_completion(work[0])
        _publish(path_,work[1])
        tasks.erase(path_)
    if not library.has(path_):return false
    _subscribe()
    return true

func pending()->bool:
    return not path_.is_empty() and (not initialized or not cache[4].is_empty())

static func finish_jobs()->void:
    for path in tasks:
        var work:Array=tasks[path]
        WorkerThreadPool.wait_for_task_completion(work[0])
        _publish(path,work[1])
    tasks.clear()

# Synchronous reader for archive validation, without a scene or frame loop.
func open(root:String,filename:String="railway-map.rlm")->void:
    if initialized:return
    path_=root+"/city/"+filename
    is_road=filename=="roads-map.rlm"
    if tasks.has(path_):finish_jobs()
    if not library.has(path_):
        _decode(path_)
        _publish(path_,self)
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

func names(canvas:Control,geo:GEO,origin:Vector2,scale:float,service:int,labels:Array[Rect2])->void:
    var span:=canvas.size.y/scale
    var occupied:={}
    var font:=C.font(0)
    if span>520000. or is_road and span>87000.:return
    for stop in stops:
        var mask:=int(stop[3]) if stop.size()>=4 else 1
        if (mask&service)==0:continue
        # Roads group 3 denotes a motorway junction, not a station.
        var junction:=is_road and mask==3
        if junction and span>47500.:continue
        if not is_road and span>235000. and mask<4:continue
        var point:=origin+Vector2((stop[1]-geo.lon)*geo.east_scale,(geo.lat-stop[0])*geo.north_scale)*scale
        if not Rect2(Vector2(12.,55.),canvas.size-Vector2(24.,120.)).has_point(point):continue
        var cell:=Vector2i(floorf(stop[1]*geo.east_scale*scale/132.),floorf(stop[0]*geo.north_scale*scale/52.))
        if span>96000. and occupied.has(cell):continue
        var name_:=OVERLAYS.display_name(stop[2],stop[0],stop[1])
        if junction:
            if not name_.contains("互通") and not name_.contains("出口"):
                name_=str({"zh_CN":"出口","zh_TW":"出口","ja":"出口","ko":"출구","fr":"Sortie","de":"Ausfahrt","es":"Salida","ru":"Выезд"}.get(OVERLAYS.LABELS.locale,"Exit"))+" "+name_
        elif OVERLAYS.is_short_code(name_):continue
        var box:=Rect2(point-Vector2(4.,12.),Vector2(16.+font.get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x,23.))
        if box.end.x>canvas.size.x or labels.any(func(other):return box.intersects(other)):continue
        occupied[cell]=true
        labels.append(box)
        canvas.draw_circle(point,4.,Color("17242d"))
        canvas.draw_circle(point,2.6,Color("ffe098"))
        canvas.draw_string_outline(font,point+Vector2(7.,5.),name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13,4,Color("121923"))
        canvas.draw_string(font,point+Vector2(7.,5.),name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13,C.ON_MEDIA)
        if labels.size()>118:break
