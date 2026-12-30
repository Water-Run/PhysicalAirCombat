# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Circular attitude indicator. Bank rotates the horizon, never the aircraft.
const C=preload("res://carbon.gd")
const FACE:=Vector2(94,87)
const RADIUS:=74.
const SCALE:=2.38
const SKY:=Color("32699b")
const LAND:=Color("76503a")
const POINTER:=Color("ffcc5e")
var pitch:=0.
var bank:=0.
var valid:=false

func read(hud:Control)->void:
    var state:Dictionary=hud.state
    var reading:Dictionary=state.get("indicated",state)
    valid=state.get("gyroReady",false) and reading.has("roll") and reading.has("pitch")
    bank=wrapf(float(reading.get("roll",0.)),-180.,180.)
    pitch=clampf(float(reading.get("pitch",0.)),-90.,90.)
    queue_redraw()

static func normal(roll:float)->Vector2:
    return Vector2.DOWN.rotated(-deg_to_rad(roll))

func _draw()->void:
    draw_rect(Rect2(Vector2.ZERO,size),C.FLOATING)
    draw_rect(Rect2(0.,0.,3.,size.y),C.PALE)
    draw_circle(FACE,RADIUS+5.,Color("111921"))
    if not valid:
        draw_string(C.font(1),Vector2(6,92),C.UI.text("姿态不可用"),HORIZONTAL_ALIGNMENT_CENTER,176,14,C.WARN)
        return
    var angle:=deg_to_rad(bank)
    var y:=pitch*SCALE
    draw_set_transform(FACE,-angle)
    draw_circle(Vector2.ZERO,RADIUS,SKY if y>=RADIUS else LAND)
    if absf(y)<RADIUS:
        var edge:=asin(y/RADIUS)
        var sky:=PackedVector2Array()
        for k in 81:
            sky.append(Vector2.from_angle(lerpf(PI-edge,TAU+edge,k/80.))*RADIUS)
        draw_colored_polygon(sky,SKY)
        draw_line(sky[0],sky[-1],Color.WHITE,1.75,true)
    for step in range(-85,90,5):
        if step==0:continue
        var at:=y-step*SCALE
        if absf(at)>RADIUS-11.:continue
        var tick:=18. if step%10==0 else 9.
        draw_line(Vector2(-tick,at),Vector2(tick,at),Color.WHITE,1.25,true)
        if step%10==0 and absf(at)<49.:
            for x in [-41.,21.]:
                draw_string(C.font(2),Vector2(x,at+4),str(absi(step)),HORIZONTAL_ALIGNMENT_CENTER,20.,11,Color.WHITE)
    draw_colored_polygon(PackedVector2Array([Vector2(-4,-54),Vector2(0,-63),Vector2(4,-54)]),POINTER)
    draw_set_transform(FACE,0.)
    for tick in [-60,-45,-30,-20,-10,0,10,20,30,45,60]:
        var d:=Vector2.UP.rotated(deg_to_rad(tick))
        draw_line(d*73.,d*(63. if tick%30==0 else 68.),Color.WHITE,2.,true)
    for side in [-1.,1.]:
        var arm:=PackedVector2Array([Vector2(45*side,0),Vector2(16*side,0),Vector2(16*side,6)])
        draw_polyline(arm,Color("17212e"),6.,true)
        draw_polyline(arm,POINTER,3.,true)
    draw_circle(Vector2.ZERO,4.,Color("17212e"))
    draw_circle(Vector2.ZERO,2.4,POINTER)
    draw_set_transform(Vector2.ZERO,0.)
    draw_string(C.font(2),Vector2(3,182),"P %+.0f°   B %+.0f°"%[pitch,bank],HORIZONTAL_ALIGNMENT_CENTER,182,14,C.INK)
