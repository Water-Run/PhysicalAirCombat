# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Progress advances only at completed loading milestones. The sweep is
## independent of that progress, so an expensive resource never fakes a tick.
const C=preload("res://carbon.gd")
const ART=preload("res://module_card.gd")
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
var tip:Array=[]

func tips(fleet:Dictionary,fields:Array,id:String="")->void:
    var library:=preload("res://flight_tips.gd").new()
    library.populate(fleet,fields,id)
    tip=library.pick()
    if OS.get_cmdline_user_args().has("--qa"):print("QA launch tips ",library.seen.size())
    queue_redraw()

func open(selection:Dictionary,where_:String,phase:String,count:int)->void:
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
    queue_redraw()

func advance(step:int,label_:String)->void:
    stage=clampi(step,0,stages)
    status=label_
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
    if photo.is_empty():
        _brand()
        return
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

func _brand()->void:
    draw_rect(Rect2(Vector2.ZERO,size),C.BASE)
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
                colors.append(Color(C.PALE,t*sin(u*PI)*(.08+.52*pulse)))
            draw_polyline_colors(points,colors,1.5,true)
    draw_set_transform(centre,.045*sin(bearing*.65),Vector2.ONE*(.82+.18*t))
    draw_texture_rect(picture,Rect2(Vector2.ONE*(-span*.5),Vector2.ONE*span),false)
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
