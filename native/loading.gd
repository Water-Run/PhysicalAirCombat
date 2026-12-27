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
var tip:Array=[]

func tips(fleet:Dictionary,fields:Array)->void:
    var library:=preload("res://flight_tips.gd").new()
    library.populate(fleet,fields)
    tip=library.pick()
    if OS.get_cmdline_user_args().has("--qa"):print("QA launch tips ",library.seen.size())
    queue_redraw()

func open(model:String,where_:String,phase:String,count:int,naming:=2)->void:
    code=model
    poster=preload("res://aircombat.svg") if code=="brand" else ART.artwork(model)
    shade=ART.gradient(Color("060e1700"),Color("030813ff"))
    info=where_
    title=ART.NAMES.STRAIT_TITLE if model=="strait" else ART.NAMES.alias(model,naming)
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
    if code=="brand":
        _brand()
        return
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

func _brand()->void:
    draw_rect(Rect2(Vector2.ZERO,size),Color("0b1017"))
    var centre:=size*Vector2(.5,.42)
    var span:=clampf(minf(size.x,size.y)*.22,104.,216.)
    var t:=1.-exp(-elapsed*5.)
    centre.y+=span*(1.-t)*.22
    for sign_ in [-1.,1.]:
        for lane in range(1,7):
            var offset:=.10+.104*lane
            var points:=PackedVector2Array()
            var colors:=PackedColorArray()
            for j in 81:
                var u:=float(j)/80.
                var v:=u*2.2-1.07
                var widening:=smoothstep(-.59,.34,v)*(.42-.034*lane)
                points.append(centre+span*Vector2(sign_*(offset+widening),v))
                var pulse:=exp(-pow((u-fposmod(elapsed*.75+lane*.087,1.))/.115,2.))
                colors.append(Color(.26,.67,1.,t*sin(u*PI)*(.08+.52*pulse)))
            draw_polyline_colors(points,colors,1.5,true)
    draw_set_transform(centre,.045*sin(bearing*.65),Vector2.ONE*(.82+.18*t))
    draw_texture_rect(poster,Rect2(Vector2.ONE*(-span*.5),Vector2.ONE*span),false)
    draw_set_transform(Vector2.ZERO)
    var y:=size.y*.42+span*.8
    draw_string(C.font(1),Vector2(size.x*.5-325.,y),"PhysicalAirCombat",HORIZONTAL_ALIGNMENT_CENTER,650.,37,C.INK)
    draw_string(C.font(0),Vector2(size.x*.5-325.,y+37.),info,HORIZONTAL_ALIGNMENT_CENTER,650.,16,C.MUTED)
    var w:=minf(540.,size.x*.54)
    var origin:=Vector2((size.x-w)*.5,size.y-93.)
    if not tip.is_empty():
        var card_width:=minf(1040.,size.x-60.)
        var start:=Vector2((size.x-card_width)*.5,origin.y-85.)
        draw_string(C.font(1),start,tip[0],HORIZONTAL_ALIGNMENT_CENTER,card_width,15,C.PALE)
        draw_multiline_string(C.font(),start+Vector2(0,30),tip[1],HORIZONTAL_ALIGNMENT_CENTER,
            card_width,17,2,C.INK,TextServer.BREAK_MANDATORY|TextServer.BREAK_WORD_BOUND|TextServer.BREAK_ADAPTIVE)

    draw_rect(Rect2(origin,Vector2(w,3)),C.RULE)
    draw_rect(Rect2(origin,Vector2(w*float(stage)/maxi(stages,1),3)),C.BLUE)
    _text(status,origin+Vector2(0.,34.),15,0,C.MUTED)
    _text("%02d / %02d"%[stage,stages],origin+Vector2(w-71.,34.),15,2,C.PALE)
