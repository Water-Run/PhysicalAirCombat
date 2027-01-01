# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
var state:Dictionary={}
var p:Dictionary={}

func read(hud:Control)->void:
    state=hud.state
    p=hud.p
    queue_redraw()

func _draw()->void:
    if not state.is_empty():_gauge(Vector2.ZERO)

func _text(t:String,at:Vector2,px:=16,color:=C.INK,weight:=2,align:=0) -> void:
    t=C.UI.text(t)
    var font:=C.font(weight)
    var room:=82. if at.y>165. else 77. if at.x<80. else 45. if at.x<140. else 56.
    if at.y<30. or at.y>165.:px=clampi(floori(px*room/maxf(1.,font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)),9 if at.y>165. else 10,px)
    var width:=font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    draw_string(font,at-Vector2(width*.5*align,0.),t,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _line(a:Vector2,b:Vector2,c:Color,w:=1.)->void:draw_line(a,b,c,w,true)

func _gauge(v:Vector2)->void:
    var frame:=Rect2(v,Vector2(231.,176.))
    draw_rect(frame,C.FLOATING)
    draw_rect(Rect2(v,Vector2(3.,176.)),C.PALE)
    _text("操纵轴",v+Vector2(16,26),16,C.INK,1)
    draw_circle(v+Vector2(99.,21.),4.,C.PALE)
    _text("输入",v+Vector2(108.,26.),14,C.MUTED,0)
    draw_arc(v+Vector2(161.,21.),4.,0.,TAU,16,C.INK,1.3,true)
    _text("舵面",v+Vector2(171.,26.),14,C.MUTED,0)
    var center_:=v+Vector2(73.,97.)
    draw_rect(Rect2(center_-Vector2(50.,50.),Vector2(100.,100.)),C.RULE,false,1.)
    for i in 5:
        var f:=(i-2)*25.
        _line(center_+Vector2(f,-4),center_+Vector2(f,4),C.MUTED)
        _line(center_+Vector2(-4,f),center_+Vector2(4,f),C.MUTED)
    _line(center_+Vector2(-50.,0),center_+Vector2(50.,0),C.RULE)
    _line(center_+Vector2(0,-50.),center_+Vector2(0,50.),C.RULE)
    var commanded:=Vector2(state.axes[0],state.axes[1])*49.
    var position_:=Vector2(p.surfaces[1],p.surfaces[2])*49.
    draw_circle(center_+commanded,4.1,C.PALE)
    draw_arc(center_+position_,7.,0,TAU,28,C.INK,1.6,true)
    _line(center_+Vector2(-50,62),center_+Vector2(50,62),C.RULE,3.)
    var rudder:=center_+Vector2(49.*p.surfaces[3],62)
    _line(rudder-Vector2(0,5),rudder+Vector2(0,5),C.INK,2.)
    draw_circle(center_+Vector2(49.*state.axes[2],62.),3.2,C.PALE)
    # Force on the grip, or the computer that stands between it and the tail.
    var path:Dictionary=state.get("controlPath",{})
    if not path.is_empty():
        var wired:bool=path.mostG>0.
        var direct:bool=path.get("degraded",false)
        var rate:float=path.get("rollRate",0.)
        var label:String=C.UI.text("杆力")+" %d N"%roundi(absf(path.force))
        if path.dead:label=C.UI.text("电传断电")
        elif direct:label=C.UI.text("直接法则")
        elif path.overruled or wired:label=C.UI.text("超越" if path.overruled else "电传")+(" %.1f G"%path.mostG if wired else " %d N"%roundi(absf(path.force)))
        elif rate>0.:label=C.UI.text("电传")+" %d°/s"%roundi(rate)
        _text(label,v+Vector2(145.,171.),12,C.WARN if path.dead or direct or path.overruled or path.yielded else C.MUTED,1)
    _text("THR",v+Vector2(155.,63.),14,C.MUTED)
    _text("%3d%%"%roundi(state.throttle*100.),v+Vector2(145.,87.),18,C.INK)
    var parked:bool=state.get("parking",false)
    var runup:bool=state.get("runup",false)
    _text("驻车" if parked else "试车" if runup else "BRK",v+Vector2(155.,122.),14,C.WARN if parked or runup else C.MUTED,1)
    _text("%3d%%"%roundi(state.brake*100.),v+Vector2(145.,146.),18,C.INK)
    for i in 2:
        var level:float=state.throttle if i==0 else state.brake
        var at:=v+Vector2(147.,97.+57.*i)
        draw_rect(Rect2(at,Vector2(60.,4.)),C.RULE)
        draw_rect(Rect2(at,Vector2(level*60.,4.)),C.PALE if i==0 else C.WARN)
        var gate:=float(state.get("augmentGate",0.))
        if i==0 and gate>0. and gate<1.:
            var mark:=at+Vector2(roundf(gate*60.),0.)
            _line(mark-Vector2(0.,3.),mark+Vector2(0.,7.),C.BASE,3.)
            _line(mark-Vector2(0.,3.),mark+Vector2(0.,7.),C.WARN,1.5)
