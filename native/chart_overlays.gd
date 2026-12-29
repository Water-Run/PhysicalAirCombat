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
const SIZES:=[17,16,15,14,13,13,13,12]
const LIMITS:=[1400000.,272000.,86000.,33000.,11500.,64000.,90000.,6200.]
var visible_labels:=0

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
    for row in rows:
        var rank:=int(row[0])
        if rank>=SIZES.size():continue
        # An independent grid for each visibility range bounds both the
        # number of names checked and the number of empty pages visited.
        var step:float=LIMITS[rank]/230000.
        var key:=Vector3i(rank,floori(row[2]/step),floori(row[1]/step))
        if not catalogue.has(key):catalogue[key]=[]
        catalogue[key].append(row)
    loaded_from=root

func paint_names(canvas:Control,geo:GEO,center:Vector2,unit:float,avoid:Array[Rect2])->void:
    visible_labels=0
    if not (flags.places or flags.stations):return
    var font:=C.font(0)
    var tl:=geo.geo(Vector3(-center.x/unit,0.,-center.y/unit),false)
    var br:=geo.geo(Vector3((canvas.size.x-center.x)/unit,0.,(canvas.size.y-center.y)/unit),false)
    var rect:=Rect2(12.,54.,canvas.size.x-24.,canvas.size.y-117.)
    var span:=canvas.size.y/unit
    for rank in SIZES.size():
        if span>LIMITS[rank] or not (flags.places if rank<5 else flags.stations):continue
        var step:float=LIMITS[rank]/230000.
        for x in range(floori(tl[1]/step)-1,2+floori(br[1]/step)):
            for y in range(floori(br[0]/step)-1,2+floori(tl[0]/step)):
                for place in catalogue.get(Vector3i(rank,x,y),[]):
                    var at:=center+Vector2((place[2]-geo.lon)*geo.east_scale,(geo.lat-place[1])*geo.north_scale)*unit
                    if not rect.has_point(at):continue
                    var fs:int=SIZES[rank]
                    var name:String=place[3]
                    var width:=font.get_string_size(name,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x
                    var q:=at+Vector2(6.,5.)
                    var box:=Rect2(q-Vector2(9.,fs+2.),Vector2(width+17.,fs+10.))
                    if not rect.encloses(box) or avoid.any(func(b):return b.intersects(box)):continue
                    avoid.append(box)
                    var ink:Color=C.ON_MEDIA if rank<5 else COLORS[4 if rank==6 else 3]
                    canvas.draw_circle(at,2.7 if rank<2 else 2.,ink)
                    canvas.draw_string_outline(font,q,name,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,5,Color("0d1820"))
                    canvas.draw_string(font,q,name,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,ink)
                    visible_labels+=1
                    if visible_labels>130:return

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
