# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## One module is selected at a time. Art is a still image. The performance
## curve is drawn from the actual simulator table in angle-of-attack space.
const C=preload("res://carbon.gd")
const AUDIO=preload("res://menu_sound.gd")
const NAMES:={"F-20":"Tigershark","MiG-29A":"Fulcrum","F-15C":"Eagle","J-7G":"歼-7G","J-10A":"歼-10A",
    "strait":"海峡两岸"}
const MAKE:={"F-20":"NORTHROP","MiG-29A":"MIKOYAN","F-15C":"McDONNELL DOUGLAS",
    "J-7G":"CHENGDU","J-10A":"CHENGDU","strait":"FUJIAN  /  TAIWAN"}
var poster:Texture2D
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
    poster=artwork(choice)
    muted=level<=.0001
    shade=gradient(Color("07090c00"),Color("080c13"))
    upper=gradient(Color("040b18ac"),Color("040b1800"))
    seam=gradient(C.BLACK,Color("0d101400"))
    var wp:=size.x
    var row_h:=108.
    var margin:=32.
    var space:=(wp-margin*2.-27.)/(items.size()+1)
    var xpos:=margin
    for k in items.size()+1:
        var map_:bool=k==items.size()
        if map_:xpos+=21.
        var key:String="strait" if map_ else items[k]
        var current:=choice==key
        var bounds:=Rect2(xpos,size.y-row_h-27.,space-6.,row_h)
        var target:=TextureButton.new()
        target.name=key
        target.texture_normal=artwork(key)
        target.ignore_texture_size=true
        target.stretch_mode=TextureButton.STRETCH_KEEP_ASPECT_COVERED
        target.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        target.tooltip_text="海峡两岸" if map_ else key+"   "+NAMES.get(key,"")
        target.pressed.connect(change.bind(key))
        C.place(self,target,bounds.position.x,bounds.position.y,bounds.size.x,bounds.size.y)
        var cover:=TextureRect.new()
        cover.texture=gradient(Color("0410210a" if current else "11162258"),Color("030c1eca" if current else "080d19f3"))
        cover.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        C.full(target,cover)
        var line:=C.divider(target,0.,row_h-4.,bounds.size.x,4.,C.BLUE if current else C.RULE)
        target.mouse_entered.connect(func():line.color=C.PALE)
        target.mouse_exited.connect(func():line.color=C.BLUE if current else C.RULE)
        target.focus_entered.connect(func():line.color=C.PALE)
        target.focus_exited.connect(func():line.color=C.BLUE if current else C.RULE)
        C.label(target,"海峡两岸" if map_ else key,13.,row_h-43.,bounds.size.x-24.,33.,18,C.INK,1 if map_ else 2)
        if current:C.divider(target,0.,0.,bounds.size.x,2.,C.PALE)
        xpos+=space
    var tune:=str(AUDIO.TITLES.get(choice,""))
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
        draw_line(Vector2(x,base.y-h),Vector2(x,base.y),Color("adc2d832"),1.)
    for i in 3:
        draw_line(base-Vector2(0,i*h*.5),base+Vector2(w,-i*h*.5),Color("adc2d838"),1.)
    for row in samples:
        var x:float=row[0] if zone else (row[0]+10.)/50.
        if x<0. or x>1.:continue
        var y:float=clampf(row[1]/3100. if zone else (row[1]+.78)/2.6,.0,1.)
        path.append(base+Vector2(w*x,-h*y))
    if path.size()>1:draw_polyline(path,Color("a6c8ff"),2.15,true)
    _text("高程剖面    26° N" if zone else "升力系数  Cᴸ    /    迎角 α",base-Vector2(0,h+12.),15,C.MUTED,2)
    _text("118° E" if zone else "−10°",base+Vector2(0,20.),13,C.MUTED,2)
    _text("122° E" if zone else "40°",base+Vector2(w-45,20.),13,C.MUTED,2)

func _draw()->void:
    if poster==null:return
    draw_rect(Rect2(Vector2.ZERO,size),C.BLACK)
    var h:=size.y-158.
    var width:=size.x
    var fit:=width*poster.get_height()/float(poster.get_width())
    var y:=maxf(0.,(h-fit)*.32)
    draw_texture_rect(poster,Rect2(0,y,width,fit),false)
    if y>0.:draw_texture_rect(seam,Rect2(0,y,width,53.),false)
    draw_texture_rect(upper,Rect2(0,0,width,148.),false)
    var fade_at:=minf(y+fit*.57,h-244.)
    draw_texture_rect(shade,Rect2(0,fade_at,width,h-fade_at),false)
    draw_rect(Rect2(0,h,width,size.y-h),Color("080c13"))
    draw_rect(Rect2(37.,33.,29.,3.),C.PALE)
    var maker:=str(MAKE.get(choice,choice))
    _text(maker,Vector2(81.,41.),16,Color("e3efff"),2)
    var title:=str(NAMES.get(choice,""))
    if zone:
        _text(title,Vector2(33.,h-86.),55,C.INK,1)
        _text("福建   /   台湾   /   台湾海峡",Vector2(37.,h-41.),19,Color("d0dbe9"),0)
    else:
        _text(model,Vector2(32.,h-87.),74,C.INK,1)
        var offset:=C.font(1).get_string_size(model,HORIZONTAL_ALIGNMENT_LEFT,-1,74).x
        _text(title,Vector2(53.+offset,h-90.),33,Color("e0e7f0"),0)
        var dimensions:="机长 %.2f m      翼展 %.2f m      %d 发"%[chart.get("length_m",0.),chart.get("span_m",0.),int(chart.get("engine_count",1))]
        _text(dimensions,Vector2(37.,h-43.),18,Color("cbd6e6"),2)
    _plot(Vector2(width-302.,h-63.),254.,61.)
    _text("机型",Vector2(32.,h+10.),15,C.MUTED,0)
    var region_x:=width-32.-(width-91.)/(items.size()+1)
    _text("地图",Vector2(region_x,h+10.),15,C.MUTED)
    draw_line(Vector2(region_x-15.,h+23.),Vector2(region_x-15.,size.y-28.),C.RULE,1.)
    _text("© OpenStreetMap contributors   /   ESA WorldCover 2021   /   Copernicus Sentinel-2",Vector2(33.,size.y-8.),12,Color("939daa"),2)
