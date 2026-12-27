# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const LAB=preload("res://detector_lab.gd")
var lab:LAB
var dragging:=false
var radius:=0.
var origin:=Vector2.ZERO

func _gui_input(e:InputEvent)->void:
    if lab==null or lab.radar():return
    if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:dragging=e.pressed
    if e is InputEventScreenTouch:dragging=e.pressed
    if dragging and (e is InputEventMouse or e is InputEventScreenTouch or e is InputEventScreenDrag):
        lab.spot=((e.position-origin)/maxf(radius,1.)).limit_length(1.16)
        queue_redraw()

func _write(point:Vector2,value:String,color:Color,px:=15)->void:
    draw_string(C.font(),point,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _draw()->void:
    if lab==null:return
    draw_rect(Rect2(Vector2.ZERO,size),Color("0c1622"))
    var division:=minf(size.y*1.05,size.x*.36)
    radius=minf((division-32.)*.5,size.y*.348)
    origin=Vector2(division*.5,size.y*.453)
    var r:=radius
    draw_circle(origin,r+3.,Color("29394a"))
    draw_circle(origin,r,Color("0a1017"))
    if lab.radar():
        # Show external illumination as a bar graph, never an optical mask.
        for j in range(-4,5):
            var xx:=float(j)*.2
            var height:=r*sqrt(.92-xx*xx)
            var ink:=Color("384e54").lerp(lab.tint,lab.transmitted)
            draw_line(origin+Vector2(xx*r,-height),origin+Vector2(xx*r,height),ink,4.,true)
        for ring in 3:draw_circle(origin,r*(ring+1)/3.,Color("638b9e"),false,1.,true)
    else:
        for band in lab.bands:
            var rad:=.5*(float(band[0])+float(band[1]))*r
            var thick:=(float(band[1])-float(band[0]))*r
            var amount:=int(band[2])
            for n in amount:
                var a:=lab.phase+TAU*n/amount+float(band[4])
                draw_arc(origin,rad,a,a+TAU/amount*float(band[3]),26,lab.tint,thick,true)
        draw_circle(origin,4.,C.MUTED)
        var spot:=origin+lab.spot*r
        draw_circle(spot,8.,C.BLACK)
        draw_circle(spot,6.,Color("ffb45d") if lab.illuminated else C.MUTED)
        draw_circle(spot,10.,Color.WHITE,false,1.,true)
    var caption:="外部照射" if lab.radar() else "拖动光点"
    _write(Vector2(origin.x-32.,size.y-13.),caption,C.MUTED)
    var x:=division+22.
    var w:=size.x-x-22.
    var h:=size.y-83.
    var y:=48.
    draw_line(Vector2(division,16.),Vector2(division,size.y-16.),C.RULE)
    var input:=Color("aad9fd") if lab.tint.b<.5 else Color("ffb45d")
    _write(Vector2(x,28.),"入射" if lab.radar() else "透过",input)
    _write(Vector2(x+63.,28.),"输出",lab.tint)
    _write(Vector2(x+w-84.,28.),"%5.1f %%"%(lab.signal_level*100.),lab.tint,17)
    for j in 7:
        var xx:=x+w*j/6.
        draw_line(Vector2(xx,y),Vector2(xx,y+h),Color("253340"))
    for i in 5:
        var yy:=y+h*i*.25
        draw_line(Vector2(x,yy),Vector2(x+w,yy),Color("35444e") if i%4==0 else Color("202d39"))
    var signals:=PackedVector2Array()
    var mask:=PackedVector2Array()
    var count:=lab.trace.size()
    for i in count:
        var xx:=x+w*i/(count-1.)
        mask.append(Vector2(xx,y+h*(1.-lab.trace[i].x)))
        signals.append(Vector2(xx,y+h*(1.-lab.trace[i].y)))
    draw_polyline(mask,input,1.3,true)
    draw_polyline(signals,lab.tint,2.5,true)
    draw_circle(signals[-1],3.8,lab.tint)
    _write(Vector2(x,size.y-12.),"过去 3 秒",C.MUTED,14)
    _write(Vector2(x+w-37.,size.y-12.),"现在",C.MUTED,14)
