# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const PILOT=preload("res://icons/pilot.svg")
const VIEW=preload("res://inspection.gd")
const MUTED=Color("878f99")
var seat:Dictionary={}
var show_number:=false

static func inactive(data:Dictionary)->bool:
    return float(data.get("tolerance",1.))<=0. and int(data.get("condition",0))==0 and not data.get("lost",false) and not data.get("ejected",false)

static func amount(data:Dictionary)->float:
    if data.get("lost",false):return 1.
    if inactive(data):return 0.
    if data.has("authority"):return clampf(1.-float(data.authority),0.,1.)
    var drained:=clampf((1.-data.get("reserve",1.))/.988,0.,1.)
    var shade:=clampf(data.get("blackout",0.)/.88,0.,1.)
    var exhausted:bool=data.get("incapacitated",false)
    return clampf(.83*drained+.17*shade,0.,1. if exhausted else .985)

static func tone(data:Dictionary)->Color:
    if inactive(data):return MUTED
    if data.get("lost",false) or data.get("incapacitated",false):return C.DANGER
    if data.get("ejected",false):return C.PALE
    var load:=amount(data)
    return VIEW.OK.lerp(C.WARN,load*1.5) if load<.666 else C.WARN.lerp(C.DANGER,(load-.666)*2.99)

func assign(data:Dictionary,many:bool=false)->void:
    mouse_filter=MOUSE_FILTER_IGNORE
    seat=data
    show_number=many
    queue_redraw()

func _draw()->void:
    if seat.is_empty():return
    var ink:=tone(seat)
    var edge:=minf(size.y-9.,21.)
    var cy:=(size.y-8.)*.5
    draw_texture_rect(PILOT,Rect2(0.,cy-edge*.5,edge,edge),false,ink)
    var note:=("%02d  "%(int(seat.seat)+1) if show_number else "")+VIEW.status_text(seat)
    draw_string(C.font(1),Vector2(edge+7.,cy+5.),note,HORIZONTAL_ALIGNMENT_LEFT,size.x-edge-7.,15,ink)
    var width:=floorf(size.x)
    var y:=floorf(size.y-5.)
    draw_rect(Rect2(0.,y,width,4.),Color("414852") if not inactive(seat) else Color("35393e"))
    var fill:=amount(seat)*width
    if fill>.001:draw_rect(Rect2(0.,y,fill,4.),ink)
