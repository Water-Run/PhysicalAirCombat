# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## The four states a list can be narrowed to. One marker slides between
## them, so the eye can follow which one took over.
const C=preload("res://carbon.gd")
const PARTS=preload("res://launcher/parts.gd")
const MOTION=preload("res://motion.gd")
signal picked(index:int)
var tabs:Array[Tab]=[]
var chosen:=0
var place:=0.

class Tab extends BaseButton:
    var text:=""
    var count:=0
    var shown:=0.
    var warmth:=0.
    var pick:=0.
    func _init()->void:
        mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        focus_entered.connect(queue_redraw)
        focus_exited.connect(queue_redraw)
        mouse_entered.connect(_move.bind(&"warmth",1.))
        mouse_exited.connect(_move.bind(&"warmth",0.))
    func _move(key:StringName,to:float)->void:
        var from:float=get(key)
        MOTION.run(self,key,func(t:float):
            set(key,lerpf(from,to,t))
            queue_redraw(),MOTION.QUICK)
    func _draw()->void:
        draw_rect(Rect2(Vector2.ZERO,size),C.FIELD.lerp(C.PALE,.11*warmth).lerp(C.TINT,pick))
        var font:=C.font()
        var number:="%d"%roundi(shown)
        var px:=17
        while px>13 and font.get_string_size(text+"  "+number,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>size.x-24.:px-=1
        var base:=size.y*.5+font.get_ascent(px)*.5-font.get_descent(px)*.5
        draw_string(font,Vector2(12.,base),text,HORIZONTAL_ALIGNMENT_LEFT,-1,px,C.INK)
        draw_string(font,Vector2(12.+font.get_string_size(text+"  ",HORIZONTAL_ALIGNMENT_LEFT,-1,px).x,base),number,HORIZONTAL_ALIGNMENT_LEFT,-1,px,C.MUTED.lerp(C.INK,pick))
        if has_focus(true):draw_rect(Rect2(1.,1.,size.x-2.,size.y-2.),C.PALE,false,2.)

func fill(titles:Array,selected:int)->void:
    chosen=selected
    place=float(selected)
    var part:=floorf((size.x-titles.size()+1.)/titles.size())
    for i in titles.size():
        var tab:=Tab.new()
        tab.name="Filter%d"%i
        tab.text=titles[i]
        tab.pick=1. if i==selected else 0.
        C.place(self,tab,i*(part+1.),0.,part,size.y)
        tab.pressed.connect(func():picked.emit(i))
        tabs.append(tab)
    var marker:=Control.new()
    marker.name="Marker"
    marker.mouse_filter=Control.MOUSE_FILTER_IGNORE
    C.full(self,marker)
    marker.draw.connect(func():marker.draw_rect(Rect2(place*(part+1.),size.y-3.,part,3.),C.PALE))

func count(values:Array,at_once:=false)->void:
    for i in tabs.size():
        var tab:=tabs[i]
        tab.count=values[i]
        tab.accessibility_name="%s, %d"%[tab.text,tab.count]
        var from:=tab.shown
        if at_once:
            tab.shown=tab.count
            tab.queue_redraw()
        elif not is_equal_approx(from,tab.count):
            MOTION.run(tab,&"count",func(t:float):
                tab.shown=lerpf(from,tab.count,t)
                tab.queue_redraw(),MOTION.MEDIUM)

func choose(index:int)->void:
    if index==chosen:return
    tabs[chosen]._move(&"pick",0.)
    tabs[index]._move(&"pick",1.)
    chosen=index
    var from:=place
    MOTION.run(self,&"place",func(t:float):
        place=lerpf(from,float(index),t)
        (get_node("Marker") as Control).queue_redraw(),MOTION.SHORT)
