# SPDX-License-Identifier: GPL-3.0-or-later
extends BaseButton
## The switch of the component list as a control of its own.
const C=preload("res://carbon.gd")
const PARTS=preload("res://launcher/parts.gd")
const MOTION=preload("res://motion.gd")
var turn:=0.

func _init()->void:
    toggle_mode=true
    mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    custom_minimum_size=Vector2(48.,24.)
    toggled.connect(_slide)
    focus_entered.connect(queue_redraw)
    focus_exited.connect(queue_redraw)

func set_on(on:bool)->void:
    set_pressed_no_signal(on)
    turn=1. if on else 0.
    queue_redraw()

func _slide(on:bool)->void:
    var from:=turn
    var to:=1. if on else 0.
    MOTION.run(self,&"turn",func(t:float):
        turn=lerpf(from,to,t)
        queue_redraw(),MOTION.QUICK)

func _draw()->void:
    PARTS.pill(self,Rect2(0.,(size.y-24.)*.5,48.,24.),turn)
    if has_focus(true):draw_rect(Rect2(-4.,(size.y-24.)*.5-4.,56.,32.),C.PALE,false,2.)
