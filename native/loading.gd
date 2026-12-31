# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Progress advances only at completed loading milestones. The sweep is
## independent of that progress, so an expensive resource never fakes a tick.
const C=preload("res://carbon.gd")
const ART=preload("res://module_card.gd")
const MARK=preload("res://startup_mark.gd")
var picture:Texture2D
var photo:Dictionary={}
var shade:Texture2D
var title:=""
var info:=""
var status:=""
var stage:=0
var stages:=6
var elapsed:=0.
var bearing:=0.
var closing:=false
var visible_frames:=0
var drawn_seconds:=0.
var last_tick:=0
var skip:=false
# Without a photograph there is only the emblem and the name.
var mark:MARK

func open(selection:Dictionary,where_:String,phase:String,count:int,clear:=false)->void:
    photo=selection
    picture=preload("res://aircombat.svg") if photo.is_empty() else photo.image
    shade=ART.gradient(Color("060e1700"),Color("030813f7"))
    info=where_
    title=photo.get("title","")
    status=phase
    stages=count
    mouse_filter=Control.MOUSE_FILTER_STOP
    z_index=2000
    last_tick=Time.get_ticks_msec()
    if photo.is_empty():
        mark=MARK.new()
        mark.ground=0. if clear else 1.
        add_child(mark)
    queue_redraw()

func advance(step:int,label_:String)->void:
    stage=clampi(step,0,stages)
    status=label_
    if mark!=null:mark.progress=float(stage)/maxi(stages,1)
    queue_redraw()

func _process(dt:float)->void:
    if closing or picture==null:return
    var now:=Time.get_ticks_msec()
    var step:=minf(float(now-last_tick)*.001,.068)
    last_tick=now
    # A long blocked call doesn't count as an interval of visible motion.
    elapsed+=step
    bearing=fmod(bearing+step*3.281,TAU)
    queue_redraw()

func can_close(seconds:float)->bool:
    if mark!=null:return DisplayServer.get_name()=="headless" or (mark.filled and elapsed>=seconds)
    return skip or DisplayServer.get_name()=="headless" or (drawn_seconds>=seconds and visible_frames>=10)

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseButton and event.pressed:skip=true
    if event is InputEventScreenTouch and event.pressed:skip=true

func _text(value:String,point:Vector2,px:int,weight:=0,ink:=C.INK)->void:
    draw_string(C.font(weight),point,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

func _draw()->void:
    if picture==null:return
    visible_frames+=1
    drawn_seconds=elapsed
    if photo.is_empty():return
    var scale_:=maxf(size.x/picture.get_width(),size.y/picture.get_height())
    var pixels:=Vector2(picture.get_size())*scale_
    # Crop toward the point selected in the original still. At extreme
    # aspect ratios, never extend either edge beyond the loaded image.
    var focus:Vector2=photo.focus
    var offset:=(size*.5-pixels*focus).clamp(size-pixels,Vector2.ZERO)
    draw_texture_rect(picture,Rect2(offset,pixels),false)
    var unit:=clampf(minf(size.x/1300.,size.y/780.),.62,1.45)
    var pad:=floorf(54.*unit)
    var footer:=size.y-51.*unit
    var depth:=minf(size.y,396.*unit)
    draw_texture_rect(shade,Rect2(0,size.y-depth,size.x,depth),false)
    var radius:=floorf(54.*unit)
    var centre:=Vector2(size.x-pad-radius,footer-88.*unit)
    var space:=maxf(120.,centre.x-radius-pad*1.65)
    var subtitle:=str(photo.caption)
    _fitted(subtitle,Vector2(pad,footer-146.*unit),space,roundi(20.*unit),1,C.MEDIA_ACCENT)
    _fitted(title,Vector2(pad,footer-79.*unit),space,roundi(51.*unit),1,C.ON_MEDIA)
    _fitted(status,Vector2(pad,footer-29.*unit),space,roundi(19.*unit),0,C.ON_MEDIA)
    _fitted(info,Vector2(pad,footer+30.*unit),size.x-2.*pad,roundi(16.*unit),0,C.MEDIA_MUTED)
    draw_set_transform(centre,0.,Vector2.ONE*unit)
    for i in 48:
        var angle:=TAU*i/48.
        var v:=Vector2(sin(angle),-cos(angle))
        var weight:=1. if i%4 else 2.
        var length_:=4. if i%4 else 10.
        var opacity:=.23+.76*exp(-fposmod(bearing-angle,TAU)*.768)
        draw_line(v*54.,v*(54.-length_),Color(C.ON_MEDIA,opacity),weight,true)
    draw_arc(Vector2.ZERO,39.,0,TAU,96,Color(C.MEDIA_MUTED,.32),1.,true)
    draw_arc(Vector2.ZERO,39.,-.5*PI,bearing-.5*PI,96,C.MEDIA_ACCENT,2.,true)
    _text("%02d"%stage,Vector2(-16,9),26,2,C.ON_MEDIA)
    draw_set_transform(Vector2.ZERO)
    var width:=(size.x-2.*pad)/stages
    var span:=maxf(1.,width-6.*unit)
    for i in stages:
        var pos:=Vector2(pad+i*width,footer)
        draw_rect(Rect2(pos,Vector2(span,4.*unit)),C.MEDIA_ACCENT if i<stage else Color(C.MEDIA_MUTED,.34))
        if stage==i:
            var dot:=minf(span,27.*unit)
            draw_rect(Rect2(pos+Vector2((span-dot)*fposmod(elapsed*1.283,1.),0),Vector2(dot,4.*unit)),C.ON_MEDIA)

func _fitted(text:String,point:Vector2,width:float,px:int,weight:int,tone:Color)->void:
    var font:=C.font(weight)
    while px>12 and font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:px-=1
    draw_string(font,point,text,HORIZONTAL_ALIGNMENT_LEFT,width,px,tone)
