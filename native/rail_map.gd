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

func _prepare(service:int)->Array:
    if pages.has(service):return pages[service]
    var groups:Dictionary={}
    # Group nearby 20 km cells. The page has a conservative fringe for
    # segments assigned by midpoint, including the longest ferry link.
    for row in cells:
        if row[3]!=service:continue
        var key:=Vector2i((row[0]/100000.).floor())
        if not groups.has(key):groups[key]=[]
        groups[key].append(row)
    var result:=[]
    var quad:=QuadMesh.new()
    quad.size=Vector2.ONE
    for key:Vector2i in groups:
        var rows:Array=groups[key]
        var data:PackedFloat32Array=ClassDB.class_call_static("FlightAtlas","chart_batch",rows)
        if data.is_empty():continue
        var bounds:=Rect2(Vector2(key)*100000.,Vector2.ONE*100000.).grow(8100.)
        var batch:=MultiMesh.new()
        batch.transform_format=MultiMesh.TRANSFORM_2D
        batch.use_custom_data=true
        batch.mesh=quad
        batch.instance_count=data.size()/12
        batch.buffer=data
        batch.custom_aabb=AABB(Vector3(bounds.position.x,bounds.position.y,-1.),Vector3(bounds.size.x,bounds.size.y,2.))
        result.append([bounds,batch])
    pages[service]=result
    return result

func open(root:String,filename:String="railway-map.rlm")->void:
    if initialized:return
    is_road=filename=="roads-map.rlm"
    var path:=root+"/city/"+filename
    if library.has(path):
        var item:Array=library[path]
        cells=item[0]
        stops=item[1]
        unknown=item[2]
        pages=item[3]
        initialized=true
        return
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
    initialized=true
    library[path]=[cells,stops,unknown,pages]

func draw_service(canvas:Control,geo:GEO,origin:Vector2,scale:float,service:int)->void:
    if not initialized:return
    var at:=Vector2(geo.world_x,geo.world_z)
    var width:=Vector2(geo.east_scale/100120.,geo.north_scale/110790.)*scale
    var view:=Rect2(-origin/width+at,canvas.size/width)
    canvas.draw_set_transform(origin-at*width,0.,width)
    for row in _prepare(service):
        if view.intersects(row[0]):canvas.draw_multimesh(row[1],null)
    canvas.draw_set_transform(Vector2.ZERO)

func names(canvas:Control,geo:GEO,origin:Vector2,scale:float,service:int,labels:Array[Rect2])->void:
    var span:=canvas.size.y/scale
    var occupied:={}
    var font:=C.font(0)
    if is_road and span>87000.:return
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
        elif name_.left(1).is_valid_int() and name_.to_upper()==name_ and name_.to_lower()==name_:continue
        var box:=Rect2(point-Vector2(4.,12.),Vector2(16.+font.get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x,23.))
        if box.end.x>canvas.size.x or labels.any(func(other):return box.intersects(other)):continue
        occupied[cell]=true
        labels.append(box)
        canvas.draw_circle(point,4.,Color("17242d"))
        canvas.draw_circle(point,2.6,Color("ffe098"))
        canvas.draw_string_outline(font,point+Vector2(7.,5.),name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13,4,Color("121923"))
        canvas.draw_string(font,point+Vector2(7.,5.),name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13,C.ON_MEDIA)
        if labels.size()>118:break
