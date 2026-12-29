# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## OSM layers are shared by the planning, pause and in-flight charts. The
## chart's base map and camera remain local to the current view.
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const SYMBOLS:=["简明","北约风格","轮廓"]
static var style:=0
const SPEC:={"aircraft":"其他飞机","missiles":"导弹","tracks":"传感器航迹","places":"地名","stations":"站名","grid":"距离网格","airports":"机场",
    "roads":"公路","rail":"铁路与轨道交通","bus":"公交与快速公交","ferry":"轮渡与索道"}
static var flags:={"aircraft":true,"missiles":true,"tracks":true,"places":false,"stations":false,"grid":true,"airports":true,
    "roads":true,"rail":true,"bus":true,"ferry":true}
static var revision:=0
static var catalogue:={}
static var loaded_from:=""
const COLORS:=[Color("8196a5"),Color("ffd17a"),Color("e686ac"),Color("64d5e1"),Color("c1a3ff")]
const TAGS:=["道路","铁路","城市轨道","公交","渡轮与索道"]
const GROUPS:=["roads","rail","rail","bus","ferry"]
# The original place list gives counties and provincial capitals the
# same OSM city tag. Keep that file intact, and classify administrative
# levels before doing any cell traversal or text collision tests.
const SIZES:=[19,20,17,15,14,13,12,13,13,12]
const LIMITS:=[1.e12,1.e12,1.e12,330000.,103000.,41500.,11500.,260000.,360000.,16000.]
const INKS:=[Color("afc8e7"),Color("fff4ce"),Color("f5fbff"),Color("b4dcff"),Color("a7dfd4"),
    Color("d0dce1"),Color("bbcbd2"),Color("64d5e1"),Color("c1a3ff"),Color("64d5e1")]
var visible_labels:=0
var drawn:Dictionary={}
static var top_points:Array=[]

static func configure(request:Dictionary)->Dictionary:
    for key in request:
        if not SPEC.has(key) or not request[key] is bool:return {"ok":false,"error":"图层名称或开关值无效"}
    for key in request:flags[key]=request[key]
    if not request.is_empty():revision+=1
    return {"ok":true,"layers":flags.duplicate()}

static func prepare(root:String)->void:
    if root.is_empty() or root==loaded_from:return
    var file:=FileAccess.open(root+"/city/place-names.json",FileAccess.READ)
    if not file:return
    var rows:Variant=JSON.parse_string(file.get_as_text())
    if not rows is Array:return
    catalogue.clear()
    top_points.clear()
    var levels:={}
    var supplement:=FileAccess.open(root+"/city/chart-hierarchy.json",FileAccess.READ)
    if supplement!=null:
        var extra:Variant=JSON.parse_string(supplement.get_as_text())
        if extra is Dictionary:
            levels=extra.cities
            for region in extra.regions:
                top_points.append([0,region[0],region[1],region[2],-1])
    for row in rows:
        var kind:=int(row[0])
        if kind<0 or kind>7:continue
        var label:String=row[3]
        var rank:=kind+2
        if kind==0:
            var meta:Array=levels.get(label,[])
            rank=int(meta[0]) if not meta.is_empty() else (2 if label.ends_with("市") else 3)
            if rank<3:
                top_points.append([rank,row[1],row[2],label,int(meta[1]) if not meta.is_empty() else 0])
                continue
        elif kind==1:
            rank=3 if label.right(1) in ["市","县","縣","区","區"] else 4
        elif kind==2:rank=4
        # Each tier has a local cell size so a minimum-zoom view never
        # has to walk all villages and bus stops.
        var step:float=LIMITS[rank]/230000.
        var key:=Vector3i(rank,floori(row[2]/step),floori(row[1]/step))
        if not catalogue.has(key):catalogue[key]=[]
        catalogue[key].append(row)
    top_points.sort_custom(func(a,b):
        var band_a:int=3 if a[0]==0 else int(a[0])
        var band_b:int=3 if b[0]==0 else int(b[0])
        return a[4]>b[4] if band_a==band_b else band_a<band_b)
    loaded_from=root

static func position_label(at:Vector2,extent:Vector2,room:Rect2,avoid:Array[Rect2],reach:=7.)->Rect2:
    var half:=extent*.5
    var offsets:=[Vector2(reach,-half.y),Vector2(-extent.x-reach,-half.y),
        Vector2(-half.x,-extent.y-reach),Vector2(-half.x,reach),
        Vector2(reach,-extent.y-reach),Vector2(-extent.x-reach,reach),
        Vector2(-extent.x-reach,-extent.y-reach),Vector2(reach,reach)]
    for dir:Vector2 in offsets:
        var box:=Rect2((at+dir).round(),extent)
        if not room.encloses(box):continue
        var occupied:=false
        for prior:Rect2 in avoid:
            if prior.intersects(box):
                occupied=true
                break
        if not occupied:return box
    return Rect2()

func _place(canvas:Control,geo:GEO,center:Vector2,unit:float,avoid:Array[Rect2],room:Rect2,place:Array,rank:int)->void:
    var at:=center+Vector2((place[2]-geo.lon)*geo.east_scale,(geo.lat-place[1])*geo.north_scale)*unit
    if not room.has_point(at):return
    var font:=C.font(1 if rank<3 else 0)
    var name_:String=place[3]
    var fs:int=SIZES[rank]
    if unit<.0009:fs-=2
    if rank<=2 and unit>.01:fs+=2
    var dims:=font.get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).ceil()+Vector2(8.,3.)
    var box:=position_label(at,dims,room,avoid,7. if rank<3 else 4.)
    if not box.has_area() and rank<3:box=position_label(at,dims,room,avoid,24.)
    if not box.has_area() and rank<3:box=position_label(at,dims,room,avoid,39.)
    if not box.has_area():return
    var q:=box.position+Vector2(4.,1.+font.get_ascent(fs))
    avoid.append(box)
    var ink:Color=INKS[rank]
    var edge:=Color("081420")
    var edge_point:=at.clamp(box.position,box.end)
    if rank<3 and at.distance_to(edge_point)>14.:
        canvas.draw_line(at,edge_point,Color(ink,.58),1.,true)
    if rank==1 or rank==2:
        canvas.draw_circle(at,5.,edge)
        canvas.draw_arc(at,3.6,0.,TAU,18,ink,1.35,true)
        if rank==1:canvas.draw_circle(at,1.72,ink)
    elif rank==3:
        canvas.draw_rect(Rect2(at-Vector2(3.,3.),Vector2(6.,6.)),edge)
        canvas.draw_rect(Rect2(at-Vector2(2.,2.),Vector2(4.,4.)),ink)
    elif rank>=4:canvas.draw_circle(at,2.35 if rank==4 else 1.63,ink)
    canvas.draw_string_outline(font,q,name_,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,4,edge)
    canvas.draw_string(font,q,name_,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,ink)
    visible_labels+=1
    drawn[name_]=box

func paint_names(canvas:Control,geo:GEO,center:Vector2,unit:float,avoid:Array[Rect2],room:=Rect2())->void:
    visible_labels=0
    drawn.clear()
    if not (flags.places or flags.stations):return
    if not room.has_area():room=Rect2(8.,54.,canvas.size.x-16.,canvas.size.y-117.)
    var span:=canvas.size.y/unit
    if flags.places:
        for place:Array in top_points:
            var rank:=int(place[0])
            if rank==0 and span<305000.:continue
            _place(canvas,geo,center,unit,avoid,room,place,rank)
    var ll:=Vector2((room.position.x-center.x)/unit/geo.east_scale,(center.y-room.position.y)/unit/geo.north_scale)
    var rb:=Vector2((room.end.x-center.x)/unit/geo.east_scale,(center.y-room.end.y)/unit/geo.north_scale)
    for rank in range(3,SIZES.size()):
        if span>LIMITS[rank] or not (flags.places if rank<7 else flags.stations):continue
        var step:float=LIMITS[rank]/230000.
        for x in range(floori((geo.lon+ll.x)/step),1+floori((geo.lon+rb.x)/step)):
            for y in range(floori((geo.lat+rb.y)/step),1+floori((geo.lat+ll.y)/step)):
                for place:Array in catalogue.get(Vector3i(rank,x,y),[]):
                    _place(canvas,geo,center,unit,avoid,room,place,rank)
                    if visible_labels>=130:return

static func key(canvas:Control)->void:
    var x:=13.
    var y:=canvas.size.y-55.
    for i in TAGS.size():
        if not flags[GROUPS[i]]:continue
        var w:=41.+13.*len(TAGS[i])
        if x+w>canvas.size.x-10.:break
        canvas.draw_rect(Rect2(x,y,w,26.),Color("101b29e8"))
        canvas.draw_line(Vector2(x+7.,y+13.),Vector2(x+23.,y+13.),COLORS[i],2.4)
        canvas.draw_string(C.font(0),Vector2(x+29.,y+18.),TAGS[i],HORIZONTAL_ALIGNMENT_LEFT,-1,13,C.ON_MEDIA)
        x+=w
