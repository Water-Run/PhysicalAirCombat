# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## One component in the list. Drawn directly, so text, state and switch
## share one hit area, one focus ring and one accessible name.
const C=preload("res://carbon.gd")
const REG=preload("res://components/registry.gd")
const WORDS=preload("res://launcher/words.gd")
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
    accessibility_name=title+", "+state_text(row)
    tooltip_text=WORDS.problem(row)

static func state_text(row:Dictionary)->String:
    return WORDS.say(KEYS[row.state])

static func state_ink(row:Dictionary)->Color:
    if not row.problem.is_empty() and row.problem!="absent":return C.WARN
    return C.GOOD if row.state==REG.State.ENABLED else C.MUTED

static func glyph(name_:String)->Texture2D:
    if not icons.has(name_):icons[name_]=C.icon(name_)
    return icons[name_]

# One device pixel. A design pixel can vanish when the window is small.
static func hair(item:CanvasItem)->float:
    return maxf(1.,1./maxf(.1,item.get_viewport().get_final_transform().get_scale().y)) if item.is_inside_tree() else 1.

func switchable()->bool:
    return entry.state!=REG.State.MISSING and entry.problem.is_empty()

func _switch_rect()->Rect2:
    return Rect2(columns.switch,(size.y-24.)*.5,48.,24.)

func _notification(what:int)->void:
    match what:
        NOTIFICATION_MOUSE_ENTER:hovered=true
        NOTIFICATION_MOUSE_EXIT:hovered=false
        NOTIFICATION_FOCUS_ENTER:chosen.emit()
        NOTIFICATION_FOCUS_EXIT,NOTIFICATION_THEME_CHANGED:pass
        _:return
    queue_redraw()

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
        accept_event()
        grab_focus()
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
    if selected:draw_rect(Rect2(Vector2.ZERO,size),C.TINT)
    elif hovered:draw_rect(Rect2(Vector2.ZERO,size),C.LAYER)
    draw_rect(Rect2(0.,size.y-hair(self),size.x,hair(self)),C.RULE)
    if selected:draw_rect(Rect2(0.,0.,3.,size.y),C.PALE)
    var middle:=size.y*.5
    if picture!=null:
        var room:=Rect2(columns.thumb,10.,88.,size.y-20.)
        var extent:=picture.get_size()
        var fit:=extent*minf(room.size.x/extent.x,room.size.y/extent.y)
        var ink:=C.RULE if absent else C.PALE if selected else C.MUTED
        draw_texture_rect(picture,Rect2(room.get_center()-fit*.5,fit),false,ink)
    else:draw_texture_rect(glyph("map" if entry.kind==REG.LANDSCAPE else "plane"),Rect2(columns.thumb+32.,middle-12.,24.,24.),false,C.RULE if absent else C.MUTED)
    _write(title,columns.name,middle-11.,columns.seat-columns.name-12.,18,C.MUTED if absent else C.INK)
    _write(note,columns.name,middle+13.,columns.seat-columns.name-12.,15,C.MUTED)
    if entry.kind==REG.AIRCRAFT:_write(WORDS.say("pilot" if entry.seat=="pilot" else "ai"),columns.seat,middle,columns.size-columns.seat-8.,16,C.MUTED if absent or entry.seat!="pilot" else C.INK)
    _write(String.humanize_size(entry.bytes),columns.size,middle,columns.state-columns.size-28.,16,C.MUTED,2,true)
    var ink:=state_ink(entry)
    draw_texture_rect(glyph("warning--alt" if not entry.problem.is_empty() and entry.problem!="absent" else ICONS[entry.state]),Rect2(columns.state,middle-9.,18.,18.),false,ink)
    _write(state_text(entry),columns.state+26.,middle,columns.switch-columns.state-34.,16,C.INK if entry.state==REG.State.ENABLED else C.MUTED)
    if switchable():_pill(entry.state==REG.State.ENABLED)
    if has_focus():draw_rect(Rect2(1.,1.,size.x-2.,size.y-2.),C.PALE,false,2.)

func _pill(on:bool)->void:
    var box:=StyleBoxFlat.new()
    box.bg_color=Color("24a148") if on else Color("8d8d8d") if C.LIGHT else Color("6f6f6f")
    box.set_corner_radius_all(12)
    box.corner_detail=12
    var place:=_switch_rect()
    draw_style_box(box,place)
    draw_circle(place.position+Vector2(36. if on else 12.,12.),9.,Color.WHITE,true,-1.,true)
