# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const LAB=preload("res://detector_lab.gd")
signal field_changed
var lab:LAB
var dragging:=false
var secondary:=false
var radius:=0.
var origin:=Vector2.ZERO

func _gui_input(e:InputEvent)->void:
    if lab==null:return
    if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
        dragging=e.pressed and e.position.distance_to(origin)<radius*1.24
    if e is InputEventScreenTouch:dragging=e.pressed and e.position.distance_to(origin)<radius*1.24
    if not dragging:return
    if e is InputEventMouseButton or e is InputEventScreenTouch:
        var local:Vector2=(e.position-origin)/maxf(radius,1.)
        secondary=lab.paired and local.distance_squared_to(lab.second)<local.distance_squared_to(lab.spot)
    if e is InputEventMouse or e is InputEventScreenTouch or e is InputEventScreenDrag:
        var location:Vector2=((e.position-origin)/maxf(radius,1.)).limit_length(1.16)
        if secondary:lab.second=location
        else:lab.spot=location
        lab.refresh()
        field_changed.emit()
        queue_redraw()
        accept_event()

func _write(point:Vector2,value:String,color:Color,px:=15)->void:
    draw_string(C.font(),point,C.UI.text(value),HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _draw()->void:
    if lab==null:return
    draw_rect(Rect2(Vector2.ZERO,size),C.BASE)
    var division:=minf(size.y*1.05,size.x*.36)
    radius=minf((division-32.)*.5,size.y*.348)
    origin=Vector2(division*.5,size.y*.453)
    var r:=radius
    draw_circle(origin,r+3.,C.RULE)
    draw_circle(origin,r,C.CANVAS)
    if lab.radar():
        # The two radio sources have different power paths.
        for j in range(-4,5):
            var xx:=float(j)*.2
            var height:=r*sqrt(.92-xx*xx)
            var ink:=C.RULE.lerp(C.contrast(lab.tint),lab.transmitted)
            draw_line(origin+Vector2(xx*r,-height),origin+Vector2(xx*r,height),ink,4.,true)
        for ring in 3:draw_circle(origin,r*(ring+1)/3.,C.MUTED,false,1.,true)
    elif lab.imaging():
        var pitch:=2.*r/LAB.GRID
        for y in LAB.GRID:
            for i in LAB.GRID:
                var at:=origin+Vector2(i+.5-LAB.GRID*.5,y+.5-LAB.GRID*.5)*pitch
                if at.distance_to(origin)>r:continue
                var value:=lab.cell_input(i,y) if lab.running() else 0.
                var ink:=C.RULE.lerp(C.contrast(lab.tint),clampf(value,0.,1.))
                draw_rect(Rect2(at-Vector2.ONE*(pitch*.46),Vector2.ONE*(pitch*.92)),ink)
        draw_circle(origin+lab.spot*r,r*.14,C.INK,false,1.,true)
    else:
        for band in lab.bands:
            var rad:=.5*(float(band[0])+float(band[1]))*r
            var thick:=(float(band[1])-float(band[0]))*r
            var amount:=int(band[2])
            for n in amount:
                var a:=lab.phase+TAU*n/amount+float(band[4])
                draw_arc(origin,rad,a,a+TAU/amount*float(band[3]),26,C.contrast(lab.tint),thick,true)
        draw_circle(origin,float(lab.bands[0][0])*r,C.MUTED)
    for j in (2 if lab.paired else 1):
        var point:=origin+(lab.second if j else lab.spot)*r
        var color:=C.TEAL if j else C.TRAJECTORY
        if not lab.radar() and not lab.imaging():draw_circle(point,lab.skirt*r,color,false,1.,true)
        draw_circle(point,5.5,C.BLACK,true,-1.,true)
        draw_circle(point,3.9,color if lab.illuminated else C.MUTED,true,-1.,true)
        draw_circle(point,7.,color,false,1.,true)
    if lab.transmitted>0. and lab.running():
        var measured:=origin+lab.observed*r
        draw_line(measured+Vector2.LEFT*9.,measured+Vector2.RIGHT*9.,C.INK,1.6,true)
        draw_line(measured+Vector2.UP*9.,measured+Vector2.DOWN*9.,C.INK,1.6,true)
    var caption:="拖动双光点" if lab.paired else "自身回波" if lab.active_radar() else "外部照射" if lab.radar() else "拖动光点"
    _write(Vector2(origin.x-32.,size.y-13.),caption,C.MUTED)
    var x:=division+22.
    var w:=size.x-x-22.
    var h:=size.y-83.
    var y:=48.
    draw_line(Vector2(division,16.),Vector2(division,size.y-16.),C.RULE)
    var input:=C.PALE if lab.tint.b<.5 else C.TRAJECTORY
    var output:=C.contrast(lab.tint)
    _write(Vector2(x,28.),"入射" if lab.radar() else "峰值" if lab.imaging() else "透过",input)
    _write(Vector2(x+63.,28.),"输出",output)
    _write(Vector2(x+w-84.,28.),"%5.1f %%"%(lab.signal_level*100.),output,17)
    for j in 7:
        var xx:=x+w*j/6.
        draw_line(Vector2(xx,y),Vector2(xx,y+h),C.GRID)
    for i in 5:
        var yy:=y+h*i*.25
        draw_line(Vector2(x,yy),Vector2(x+w,yy),C.RULE if i%4==0 else C.GRID)
    var signals:=PackedVector2Array()
    var mask:=PackedVector2Array()
    var count:=lab.trace.size()
    for i in count:
        var xx:=x+w*i/(count-1.)
        mask.append(Vector2(xx,y+h*(1.-lab.trace[i].x)))
        signals.append(Vector2(xx,y+h*(1.-lab.trace[i].y)))
    draw_polyline(mask,input,1.3,true)
    draw_polyline(signals,output,2.5,true)
    draw_circle(signals[-1],3.8,output)
    _write(Vector2(x,size.y-12.),"过去 3 秒",C.MUTED,14)
    _write(Vector2(x+w-37.,size.y-12.),"现在",C.MUTED,14)
