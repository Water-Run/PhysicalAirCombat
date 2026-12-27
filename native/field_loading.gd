# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
var title:=""
var angle:=0.

func _ready()->void:
    name="FieldLoading"
    mouse_filter=MOUSE_FILTER_IGNORE
    position=Vector2(24.,147.)
    size=Vector2(maxf(288.,C.font(1).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+135.),50.)

func _process(delta:float)->void:
    angle=fmod(angle+delta*5.,TAU)
    queue_redraw()

func _draw()->void:
    draw_rect(Rect2(Vector2.ZERO,size),Color("10161deb"))
    var p:=Vector2(25.,25.)
    draw_arc(p,10.,0.,TAU,36,Color("3b4757"),2.5,true)
    draw_arc(p,10.,angle,angle+4.15,30,C.PALE,2.5,true)
    draw_string(C.font(1),Vector2(50.,31.),"加载中    "+title,HORIZONTAL_ALIGNMENT_LEFT,size.x-60.,16,C.INK)
