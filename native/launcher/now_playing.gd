# SPDX-License-Identifier: GPL-3.0-or-later
extends BaseButton
## The theme that is playing, in the header. Opens the choice of music.
const C=preload("res://carbon.gd")
const PARTS=preload("res://launcher/parts.gd")
const MOTION=preload("res://motion.gd")
const WIDE:=300.
var title:=""
var owner_name:=""
var fallback:=""
var levels:=PackedFloat32Array([.12,.12,.12,.12])
var sounding:=false
var warmth:=0.
var opened:=false
var entry_share:=1.

func _init()->void:
    mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    focus_mode=Control.FOCUS_ALL
    focus_entered.connect(queue_redraw)
    focus_exited.connect(queue_redraw)
    mouse_entered.connect(_warm.bind(1.))
    mouse_exited.connect(_warm.bind(0.))

func _warm(to:float)->void:
    var from:=warmth
    MOTION.run(self,&"warmth",func(t:float):
        warmth=lerpf(from,to,t)
        queue_redraw(),MOTION.QUICK)

func show_track(name_:String,aircraft:String,quiet:String)->void:
    if title==name_ and owner_name==aircraft and fallback==quiet:return
    title=name_
    owner_name=aircraft
    fallback=quiet
    accessibility_name=quiet if name_.is_empty() else name_+", "+aircraft
    tooltip_text=accessibility_name
    MOTION.run(self,&"entry",func(t:float):
        entry_share=t
        queue_redraw(),MOTION.MEDIUM,MOTION.ENTRANCE)

func follow(values:PackedFloat32Array)->void:
    levels=values
    queue_redraw()

func _draw()->void:
    var fill:=1. if opened else warmth
    if fill>0.:draw_rect(Rect2(Vector2.ZERO,size),Color(C.LAYER,fill))
    var middle:=size.y*.5
    var quiet:=title.is_empty()
    PARTS.bars(self,Rect2(14.,middle-9.,20.,18.),levels if not quiet else PackedFloat32Array([.1,.1,.1,.1]),C.PALE if not quiet else C.MUTED)
    var room:=size.x-46.-34.
    var first:=fallback if quiet else title
    var ink:=Color(C.MUTED if quiet else C.INK,entry_share)
    var slide:=6.*(1.-entry_share)
    var px:=16
    var used:=minf(room,C.font().get_string_size(first,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)
    _line(first,Vector2(46.+slide,middle),room,px,ink,0 if quiet else 1)
    if not quiet and used+14.<room-40.:_line(owner_name,Vector2(46.+slide+used+16.,middle),room-used-16.,15,Color(C.MUTED,entry_share),0)
    var chevron:=PackedVector2Array([Vector2(size.x-26.,middle-2.5),Vector2(size.x-20.,middle+3.5),Vector2(size.x-14.,middle-2.5)])
    draw_polyline(chevron,C.MUTED,1.6,true)
    if has_focus(true):draw_rect(Rect2(1.,1.,size.x-2.,size.y-2.),C.PALE,false,2.)

func _line(value:String,at:Vector2,width:float,px:int,ink:Color,weight:int)->void:
    var line:=TextLine.new()
    line.add_string(value,C.font(weight),px)
    line.width=width
    line.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    line.draw(get_canvas_item(),at-Vector2(0.,line.get_size().y*.5),ink)
