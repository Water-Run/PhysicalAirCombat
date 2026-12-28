# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Live aircraft overlay. Icons are projected from the physical rib table.
const C=preload("res://carbon.gd")
const AUDIO=preload("res://menu_sound.gd")
const NAMES=preload("res://designations.gd")
var naming:=NAMES.Scheme.NATO
const MAKE:={"F-20":"NORTHROP","MiG-29A":"MIKOYAN","F-15C":"McDONNELL DOUGLAS",
    "J-7G":"CHENGDU","J-10A":"CHENGDU","strait":"TAIWAN STRAIT"}
var catalog:Dictionary={}
var expanded:=true
var model:=""
var chart:Dictionary={}
var items:Array=[]
var choice:=""
var caption:=""
var zone:=false
var shade:Texture2D
var upper:Texture2D
var seam:Texture2D
var muted:=false

static func artwork(name_:String)->Texture2D:
    var path:="res://posters/"+name_+".png"
    return load(path) if ResourceLoader.exists(path) else load("res://posters/strait.png")

static func gradient(a:Color,b:Color,vertical:=true)->GradientTexture2D:
    var g:=GradientTexture2D.new()
    g.gradient=Gradient.new()
    g.gradient.colors=PackedColorArray([a,b])
    g.fill_to=Vector2.DOWN if vertical else Vector2.RIGHT
    g.height=512 if vertical else 4
    g.width=4 if vertical else 512
    return g

func setup(which:String,data:Dictionary,choices:Array,map_mode:bool,change:Callable,mute:Callable,level:float) -> void:
    model=which
    chart=data
    items=choices
    zone=map_mode
    choice="strait" if zone else model
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    muted=level<=.0001
    shade=gradient(Color(C.BASE,0.),Color(C.BASE,.98))
    upper=gradient(Color(C.BASE,.87),Color(C.BASE,0.))
    var space:=minf(234.,(size.x-172.)/maxi(1,items.size()))
    for k in (items.size() if expanded else 0):
        var key:String=items[k]
        var current:=key==model
        var x:=32.+k*space
        var target:=C.button(self,"",x,size.y-120.,space-5.,95.,change.bind(key),"selected" if current else "default","",18)
        target.alignment=HORIZONTAL_ALIGNMENT_LEFT
        target.name=key
        target.tooltip_text=NAMES.full_name(key)
        var label:=NAMES.short_name(key)
        var stacked:=space<171.
        var max_width:=space-17. if stacked else space*.49-19.
        var px:=clampi(floori(18.*max_width/maxf(1.,C.font(1).get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x)),13,18)
        if C.font(1).get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>max_width:label=label.replace(" ","\n")
        var caption_label:=C.label(target,label,6. if stacked else 11.,3.,max_width,30. if stacked else 85.,px,C.INK,1)
        if stacked:caption_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        var outline:=preload("res://silhouette.gd").new()
        outline.model=key
        outline.mouse_filter=Control.MOUSE_FILTER_IGNORE
        outline.active=current
        if stacked:C.place(target,outline,8.,34.,space-21.,52.)
        else:C.place(target,outline,space*.49,10.,space*.45,75.)
        if current:C.divider(target,0.,91.,space-5.,4.,C.BLUE)
    var tune:=str(AUDIO.TITLES.get(choice,AUDIO.TITLES.strait))
    var sound:=C.button(self,"静音" if muted else tune,size.x-256.,21.,222.,42.,mute,"dark","headphones",16)
    sound.tooltip_text="开关主页音乐"
    sound.add_theme_font_override("font",C.font(2))
    queue_redraw()

func _text(t:String,v:Vector2,px:int,color:Color=C.INK,weight:=0)->void:
    draw_string(C.font(weight),v,t,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _plot(base:Vector2,w:float,h:float)->void:
    var samples:Array=chart.get("lift",[])
    var path:=PackedVector2Array()
    if zone:
        samples=chart.get("heights",[])
    if samples.is_empty():return
    for i in 5:
        var x:=base.x+i*w*.25
        draw_line(Vector2(x,base.y-h),Vector2(x,base.y),C.RULE,1.)
    for i in 3:
        draw_line(base-Vector2(0,i*h*.5),base+Vector2(w,-i*h*.5),C.RULE,1.)
    for row in samples:
        var x:float=row[0] if zone else (row[0]+10.)/50.
        if x<0. or x>1.:continue
        var y:float=clampf(row[1]/3100. if zone else (row[1]+.78)/2.6,.0,1.)
        path.append(base+Vector2(w*x,-h*y))
    if path.size()>1:draw_polyline(path,C.PALE,2.15,true)
    _text("高程剖面    26° N" if zone else "升力系数  Cᴸ    /    迎角 α",base-Vector2(0,h+12.),15,C.MUTED,2)
    _text("118° E" if zone else "−10°",base+Vector2(0,20.),13,C.MUTED,2)
    _text("122° E" if zone else "40°",base+Vector2(w-45,20.),13,C.MUTED,2)

# Keep the designation readable at the map drawer's right edge and
# the performance card's left edge, including localized batch suffixes.
var title_region:=Rect2()
var title_bounds:=Rect2()

func reserve(map_open:bool,performance:Control)->void:
    var left:=302. if map_open else 32.
    var right:=size.x-28.
    var floor_y:=size.y-(138. if expanded else 46.)
    if is_instance_valid(performance) and performance.visible:
        var top:=performance.position.y-position.y
        if top<floor_y-47.:right=minf(right,performance.position.x-19.)
    title_region=Rect2(left,floor_y-147.,maxf(142.,right-left),136.)
    queue_redraw()

func _title(designation:String,nickname:String,h:float)->void:
    var room:=title_region
    if room.size.x<1.:room=Rect2(32.,h-147.,size.x-64.,136.)
    var width:=room.size.x
    var headline:=C.font(1)
    var secondary:=C.font()
    var large:=74
    var small:=33
    var leading:=19.
    var nominal:=headline.get_string_size(designation,HORIZONTAL_ALIGNMENT_LEFT,-1,large).x
    var name_width:=secondary.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,small).x
    var side_by_side:=nickname.is_empty() or nominal+leading+name_width<=width*1.17
    var factor:=minf(1.,width/maxf(1.,nominal+(leading+name_width if side_by_side else 0.)))
    large=clampi(floori(large*factor),20,large)
    small=clampi(floori(small*factor) if side_by_side else 26,16,small)
    while large>12 and headline.get_string_size(designation,HORIZONTAL_ALIGNMENT_LEFT,-1,large).x>width:large-=1
    var text_width:=headline.get_string_size(designation,HORIZONTAL_ALIGNMENT_LEFT,-1,large).x
    if text_width+leading+secondary.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,small).x>width:
        side_by_side=false
    var y:=h-72. if side_by_side else h-76.
    var start:=Vector2(room.position.x,y)
    var head_height:=headline.get_ascent(large)
    if start.y-head_height<room.position.y:start.y=room.position.y+head_height
    title_bounds=Rect2(start-Vector2(0.,head_height),Vector2(text_width,head_height+headline.get_descent(large)))
    _text(designation,start,large,C.INK,1)
    if nickname.is_empty():return
    var point:=start+Vector2(text_width+leading,-3.) if side_by_side else Vector2(start.x,h-29.)
    while small>12 and secondary.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,small).x>width:small-=1
    var alias_width:=secondary.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,small).x
    title_bounds=title_bounds.merge(Rect2(point-Vector2(0.,secondary.get_ascent(small)),
        Vector2(alias_width,secondary.get_height(small))))
    _text(nickname,point,small,C.INK)

func _draw()->void:
    var h:=size.y-(138. if expanded else 46.)
    var width:=size.x
    draw_texture_rect(upper,Rect2(0,0,width,142.),false)
    var fade_at:=h-258.
    draw_texture_rect(shade,Rect2(0,fade_at,width,h-fade_at),false)
    draw_rect(Rect2(0,h,width,size.y-h),C.BASE)
    draw_rect(Rect2(37.,33.,29.,3.),C.PALE)
    var maker:=NAMES.maker(choice) if not zone else str(MAKE.get(choice,choice))
    _text(maker,Vector2(81.,41.),16,C.INK,1)
    var title:=NAMES.STRAIT_TITLE if zone else NAMES.alias(choice,naming)
    if zone:
        _text(title,Vector2(33.,h-86.),55,C.INK,1)
        _text("福建   /   台湾   /   海峡诸岛",Vector2(37.,h-41.),19,C.MUTED,0)
    else:
        _title(NAMES.short_name(model),title,h)
    if zone:_plot(Vector2(width-302.,h-63.),254.,61.)
    if expanded:
        _text("机型",Vector2(32.,h+10.),15,C.MUTED,0)
        _text("拖动旋转     滚轮缩放     试舵  Q E  /  W S  /  A D",Vector2(width-394.,h+10.),14,C.MUTED)
    _text("© OpenStreetMap contributors   /   ESA WorldCover 2021   /   Copernicus Sentinel-2",Vector2(33.,size.y-8.),12,C.MUTED,2)
