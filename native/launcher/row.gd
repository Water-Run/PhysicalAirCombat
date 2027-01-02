# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## One component in the list. Drawn directly, so text, state and switch
## share one hit area, one focus ring and one accessible name.
const C=preload("res://carbon.gd")
const REG=preload("res://components/registry.gd")
const WORDS=preload("res://launcher/words.gd")
const PARTS=preload("res://launcher/parts.gd")
const MOTION=preload("res://motion.gd")
const HEIGHT:=64.
const ICONS:={REG.State.ENABLED:"checkmark--filled",REG.State.DISABLED:"radio-button",REG.State.MISSING:"circle-dash"}
const KEYS:={REG.State.ENABLED:"enabled",REG.State.DISABLED:"disabled",REG.State.MISSING:"missing"}
signal chosen
signal switched
# The canvas keeps no reference to what it draws, so the row does.
static var icons:Dictionary={}
var entry:Dictionary={}
var title:=""
var note:=""
var picture:Texture2D
var selected:=false
var hovered:=false
var columns:Dictionary={}
# Shares from 0 to 1 of the three things that can change in a row.
var warmth:=0.
var pick:=0.
var turn:=0.

func setup(row:Dictionary,name_:String,below:String,thumb:Texture2D,places:Dictionary)->void:
    entry=row
    title=name_
    note=below
    picture=thumb
    columns=places
    name="Row_"+row.key.replace("/","_").validate_node_name()
    texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    focus_mode=Control.FOCUS_ALL
    mouse_filter=Control.MOUSE_FILTER_PASS
    mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    turn=1. if row.state==REG.State.ENABLED else 0.
    _describe()

func _describe()->void:
    accessibility_name=title+", "+state_text(entry)
    tooltip_text=WORDS.problem(entry)

# The registry has changed the entry in place.
func sync()->void:
    _describe()
    var from:=turn
    var to:=1. if entry.state==REG.State.ENABLED else 0.
    if is_equal_approx(from,to):queue_redraw()
    else:_move(&"turn",func(t:float):turn=lerpf(from,to,t),MOTION.QUICK)

func mark(on:bool,at_once:=false)->void:
    if selected==on and not at_once:return
    selected=on
    var from:=pick
    var to:=1. if on else 0.
    if at_once:
        pick=to
        queue_redraw()
    else:_move(&"pick",func(t:float):pick=lerpf(from,to,t),MOTION.SHORT)

func _warm(on:bool)->void:
    hovered=on
    var from:=warmth
    var to:=1. if on else 0.
    _move(&"warmth",func(t:float):warmth=lerpf(from,to,t),MOTION.FAST if on else MOTION.QUICK)

func _move(name_:StringName,step:Callable,seconds:float)->void:
    MOTION.run(self,name_,func(t:float):
        step.call(t)
        queue_redraw(),seconds)

static func state_text(row:Dictionary)->String:
    return WORDS.say(KEYS[row.state])

static func state_ink(row:Dictionary)->Color:
    if not row.problem.is_empty() and row.problem!="absent":return C.WARN
    return C.GOOD if row.state==REG.State.ENABLED else C.MUTED

static func glyph(name_:String)->Texture2D:
    if not icons.has(name_):icons[name_]=C.icon(name_)
    return icons[name_]

func switchable()->bool:
    return entry.state!=REG.State.MISSING and entry.problem.is_empty()

func _switch_rect()->Rect2:
    return Rect2(columns.switch,(size.y-24.)*.5,48.,24.)

func _notification(what:int)->void:
    match what:
        NOTIFICATION_MOUSE_ENTER:_warm(true)
        NOTIFICATION_MOUSE_EXIT:_warm(false)
        NOTIFICATION_FOCUS_ENTER:chosen.emit()
        NOTIFICATION_FOCUS_EXIT,NOTIFICATION_THEME_CHANGED:pass
        _:return
    queue_redraw()

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
        accept_event()
        grab_focus(true)
        if switchable() and _switch_rect().grow(10.).has_point(event.position):switched.emit()
    elif event.is_action_pressed("ui_accept"):
        accept_event()
        if switchable():switched.emit()

func _write(value:String,x:float,y:float,width:float,px:int,ink:Color,weight:=0,right:=false)->void:
    var line:=TextLine.new()
    line.add_string(value,C.font(weight),px)
    line.width=width
    line.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    line.alignment=HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
    line.draw(get_canvas_item(),Vector2(x,y-line.get_size().y*.5),ink)

func _draw()->void:
    var absent:bool=entry.state==REG.State.MISSING
    var ground:=Color(C.LAYER,warmth).blend(Color(C.TINT,pick))
    if ground.a>0.:draw_rect(Rect2(Vector2.ZERO,size),ground)
    draw_rect(Rect2(0.,size.y-PARTS.hair(self),size.x,PARTS.hair(self)),C.RULE)
    if pick>0.:draw_rect(Rect2(0.,size.y*.5*(1.-pick),3.,size.y*pick),C.PALE)
    var middle:=size.y*.5
    if picture!=null:
        # The nose points to the left. An aircraft under the pointer moves up.
        var room:=Rect2(columns.thumb-5.*maxf(warmth,pick),10.,88.,size.y-20.)
        var extent:=picture.get_size()
        var fit:=extent*minf(room.size.x/extent.x,room.size.y/extent.y)
        var ink:=C.RULE.lerp(C.MUTED,.35*warmth) if absent else C.MUTED.lerp(C.INK,.6*warmth).lerp(C.PALE,pick)
        draw_texture_rect(picture,Rect2(room.get_center()-fit*.5,fit),false,ink)
    else:draw_texture_rect(glyph("map" if entry.kind==REG.LANDSCAPE else "plane"),Rect2(columns.thumb+32.,middle-12.,24.,24.),false,C.RULE if absent else C.MUTED)
    _write(title,columns.name,middle-11.,columns.version-columns.name-10.,18,C.MUTED if absent else C.INK)
    var note_room:float=columns.version-columns.name-10.
    var note_px:=15
    while note_px>12 and C.font().get_string_size(note,HORIZONTAL_ALIGNMENT_LEFT,-1,note_px).x>note_room:note_px-=1
    _write(note,columns.name,middle+13.,note_room,note_px,C.MUTED)
    if columns.version<columns.seat:_write("v"+str(entry.version),columns.version,middle,columns.seat-columns.version-8.,14,C.MUTED,2)
    if entry.kind==REG.AIRCRAFT:_write(WORDS.say("pilot" if entry.seat=="pilot" else "ai"),columns.seat,middle,columns.size-columns.seat-8.,16,C.MUTED if absent or entry.seat!="pilot" else C.INK)
    _write(String.humanize_size(entry.bytes),columns.size,middle,columns.state-columns.size-28.,16,C.MUTED,2,true)
    if absent or not entry.problem.is_empty():_status(entry.state,1.)
    else:
        _status(REG.State.ENABLED,turn)
        _status(REG.State.DISABLED,1.-turn)
    if switchable():PARTS.pill(self,_switch_rect(),turn)
    if has_focus(true):draw_rect(Rect2(1.,1.,size.x-2.,size.y-2.),C.PALE,false,2.)

func _status(state:int,share:float)->void:
    if share<=0.:return
    var middle:=size.y*.5
    var on:=state==REG.State.ENABLED
    var faulty:bool=not entry.problem.is_empty() and entry.problem!="absent"
    var ink:=C.WARN if faulty else C.GOOD if on else C.MUTED
    draw_texture_rect(glyph("warning--alt" if faulty else ICONS[state]),Rect2(columns.state,middle-9.,18.,18.),false,Color(ink,share))
    _write(WORDS.say(KEYS[state]),columns.state+26.,middle,columns.switch-columns.state-34.,16,Color(C.INK if on else C.MUTED,share))
