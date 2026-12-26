# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Progress advances only at completed loading milestones. The sweep is
## independent of that progress, so an expensive resource never fakes a tick.
const C=preload("res://carbon.gd")
const ART=preload("res://module_card.gd")
var poster:Texture2D
var shade:Texture2D
var title:=""
var info:=""
var status:=""
var stage:=0
var stages:=6
var elapsed:=0.
var bearing:=0.
var closing:=false
var code:=""
var visible_frames:=0
var drawn_seconds:=0.
var last_tick:=0
var skip:=false

func open(model:String,where_:String,phase:String,count:int,naming:=2)->void:
    code=model
    poster=ART.artwork(model)
    shade=ART.gradient(Color("060e1700"),Color("030813ff"))
    info=where_
    title="海峡两岸" if model=="strait" else ART.NAMES.alias(model,naming)
    status=phase
    stages=count
    mouse_filter=Control.MOUSE_FILTER_STOP
    z_index=2000
    last_tick=Time.get_ticks_msec()
    queue_redraw()

func advance(step:int,label_:String)->void:
    stage=clampi(step,0,stages)
    status=label_
    queue_redraw()

func _process(dt:float)->void:
    if closing or poster==null:return
    var now:=Time.get_ticks_msec()
    var step:=minf(float(now-last_tick)*.001,.068)
    last_tick=now
    # A long blocked call doesn't count as an interval of visible motion.
    elapsed+=step
    bearing=fmod(bearing+step*3.281,TAU)
    queue_redraw()

func can_close(seconds:float)->bool:
    return skip or DisplayServer.get_name()=="headless" or (drawn_seconds>=seconds and visible_frames>=10)

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseButton and event.pressed:skip=true
    if event is InputEventScreenTouch and event.pressed:skip=true

func _text(value:String,point:Vector2,px:int,weight:=0,ink:=C.INK)->void:
    draw_string(C.font(weight),point,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

func _draw()->void:
    if poster==null:return
    visible_frames+=1
    drawn_seconds=elapsed
    var scale_:=maxf(size.x/poster.get_width(),size.y/poster.get_height())
    var pixels:=Vector2(poster.get_size())*scale_
    draw_rect(Rect2(Vector2.ZERO,size),C.BLACK)
    draw_texture_rect(poster,Rect2((size-pixels)*.5,pixels),false)
    draw_texture_rect(shade,Rect2(0,size.y*.39,size.x,size.y*.61),false)
    var corner:=Vector2(67.,size.y-163.)
    _text("AIRCOMBAT     /     "+info,corner-Vector2(0,78),19,2,Color("c2dffa"))
    _text(title if code=="strait" else code+"   "+title,corner,52,1)
    _text(status,corner+Vector2(0,63),20,0,Color("e4edf4"))
    var centre:=Vector2(size.x-142.,size.y-163.)
    for k in 18:
        var angle:=bearing-.054*k
        var brush:=Vector2(sin(angle),-cos(angle))
        draw_line(centre+brush*20.,centre+brush*53.,Color(.46,.73,1.,.33*exp(-k*.154)),3.,true)
    for i in 48:
        var angle:=TAU*i/48.
        var v:=Vector2(sin(angle),-cos(angle))
        var weight:=1. if i%4 else 2.
        var length_:=4. if i%4 else 10.
        var opacity:=.21+.72*exp(-fposmod(bearing-angle,TAU)*.768)
        draw_line(centre+v*64.,centre+v*(64.-length_),Color(.88,.94,1.,opacity),weight,true)
    draw_arc(centre,45.,0,TAU,96,Color("91a1b756"),1.,true)
    draw_arc(centre,45.,-.5*PI,bearing-.5*PI,96,C.PALE,2.,true)
    _text("%02d"%stage,centre+Vector2(-17,10),27,2)
    var width:=(size.x-134.)/stages
    for i in stages:
        var pos:=Vector2(67.+i*width,size.y-63.)
        draw_rect(Rect2(pos,Vector2(width-7.,4.)),C.BLUE if i<stage else Color("60728b85"))
        if stage==i:
            draw_rect(Rect2(pos+Vector2((width-35.)*fposmod(elapsed*1.283,1.),0),Vector2(28.,4.)),C.PALE)
