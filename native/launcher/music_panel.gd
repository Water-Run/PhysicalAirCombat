# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Music on or off, its volume, and which aircraft it belongs to. Every
## change is heard at once and kept.
const C=preload("res://carbon.gd")
const PARTS=preload("res://launcher/parts.gd")
const WORDS=preload("res://launcher/words.gd")
const MOTION=preload("res://motion.gd")
const TOGGLE=preload("res://launcher/toggle.gd")
const LIST=preload("res://launcher/playlist.gd")
const SOUND=preload("res://menu_sound.gd")
const WIDE:=412.
const ROW:=52.
signal closed
signal changed
signal skipped
var list:LIST
# id -> [name, outline]
var fleet:Dictionary={}
var card:Control
var rows:Array[Track]=[]
var percent:Label
var switch_:TOGGLE
var next:Button
var choices:ScrollContainer
var leaving:=false

class Track extends BaseButton:
    var id:=""
    var title:=""
    var note:=""
    var picture:Texture2D
    var chosen:=false
    var sounding:=false
    var levels:=PackedFloat32Array([.1,.1,.1,.1])
    var warmth:=0.
    func _init()->void:
        mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        focus_entered.connect(queue_redraw)
        focus_exited.connect(queue_redraw)
        mouse_entered.connect(_warm.bind(1.))
        mouse_exited.connect(_warm.bind(0.))
    func _warm(to:float)->void:
        var from:=warmth
        MOTION.run(self,&"warmth",func(t:float):
            warmth=lerpf(from,to,t)
            queue_redraw(),MOTION.FAST)
    func _line(value:String,x:float,y:float,width:float,px:int,ink:Color,weight:=0)->void:
        var line:=TextLine.new()
        line.add_string(value,C.font(weight),px)
        line.width=width
        line.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        line.draw(get_canvas_item(),Vector2(x,y-line.get_size().y*.5),ink)
    func _draw()->void:
        var ground:=C.TINT if chosen else Color(C.LAYER,warmth)
        if ground.a>0.:draw_rect(Rect2(Vector2.ZERO,size),ground)
        var middle:=size.y*.5
        draw_circle(Vector2(27.,middle),7.5,C.PALE if chosen else C.MUTED,false,1.6,true)
        if chosen:draw_circle(Vector2(27.,middle),3.8,C.PALE,true,-1.,true)
        var left:=52.
        if picture!=null:
            var extent:=picture.get_size()
            var fit:=extent*minf(52./extent.x,30./extent.y)
            draw_texture_rect(picture,Rect2(Vector2(left+26.,middle)-fit*.5,fit),false,C.PALE if chosen else C.MUTED)
        left+=66.
        var room:=size.x-left-52.
        _line(title,left,middle-10.,room,16,C.INK)
        _line(note,left,middle+11.,room,14,C.MUTED)
        if sounding:PARTS.bars(self,Rect2(size.x-40.,middle-8.,20.,16.),levels,C.PALE)
        if has_focus(true):draw_rect(Rect2(1.,1.,size.x-2.,size.y-2.),C.PALE,false,2.)

func _ready()->void:
    z_index=90
    mouse_filter=Control.MOUSE_FILTER_STOP
    auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED

func open(corner:Vector2,tallest:float)->void:
    var under:=Panel.new()
    card=Control.new()
    card.name="Card"
    add_child(card)
    var offered:=LIST.offered()
    var top:=136.
    var height:=minf(tallest,top+ROW*(offered.size()+1)+(0. if not offered.is_empty() else 12.))
    card.size=Vector2(WIDE,height)
    card.position=Vector2(corner.x-WIDE,corner.y).round()
    var sheet:=C.rect(C.PANEL)
    sheet.shadow_size=18
    sheet.shadow_color=Color(0.,0.,0.,.22 if C.LIGHT else .5)
    under.add_theme_stylebox_override("panel",sheet)
    C.place(card,under,0.,0.,WIDE,height)
    C.label(card,WORDS.say("music"),20.,10.,WIDE-110.,44.,20,C.INK,1)
    switch_=TOGGLE.new()
    switch_.name="Switch"
    switch_.accessibility_name=WORDS.say("music")
    C.place(card,switch_,WIDE-68.,16.,48.,32.)
    switch_.set_on(list.on)
    switch_.toggled.connect(func(on:bool):
        list.on=on
        list.save()
        _show()
        changed.emit())
    C.label(card,WORDS.say("music_volume"),20.,62.,96.,40.,16,C.MUTED)
    var slider:=HSlider.new()
    slider.name="Volume"
    slider.min_value=0.
    slider.max_value=100.
    slider.step=1.
    slider.value=roundf(list.volume*100.)
    slider.accessibility_name=WORDS.say("music_volume")
    C.place(card,slider,118.,66.,WIDE-118.-76.,32.)
    percent=C.label(card,"%d%%"%slider.value,WIDE-68.,62.,48.,40.,15,C.INK,2)
    percent.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    slider.value_changed.connect(func(value:float):
        list.volume=value*.01
        percent.text="%d%%"%value
        changed.emit())
    slider.drag_ended.connect(func(_moved:bool):list.save_volume())
    slider.focus_exited.connect(list.save_volume)
    C.divider(card,0.,top-20.,WIDE,PARTS.hair(self))
    choices=ScrollContainer.new()
    choices.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    choices.follow_focus=true
    choices.focus_mode=Control.FOCUS_NONE
    C.place(card,choices,0.,top-19.,WIDE,height-top+19.)
    var column:=Control.new()
    column.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    choices.add_child(column)
    if offered.is_empty():
        var words:=C.label(column,WORDS.say("music_none"),20.,4.,WIDE-40.,48.,15,C.MUTED)
        words.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        words.clip_text=false
    else:
        _track(column,0,"",WORDS.say("music_random"),WORDS.say("music_random_note"),null)
        for i in offered.size():
            var shown:Array=fleet.get(offered[i],[offered[i],null])
            _track(column,i+1,offered[i],SOUND.TITLES[offered[i]],shown[0],shown[1])
        # Beside the entry it belongs to, on top of it.
        next=PARTS.action(column,"",WIDE-62.,6.,40.,40.,func():skipped.emit(),"ghost","renew")
        next.name="Next"
        next.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        next.tooltip_text=WORDS.say("music_next")
        next.accessibility_name=next.tooltip_text
    column.custom_minimum_size.y=ROW*rows.size()+19. if not rows.is_empty() else 60.
    _show()
    PARTS.focus(switch_)
    if MOTION.still():return
    MOTION.run(card,&"open",func(t:float):
        card.modulate.a=t
        card.position.y=corner.y-10.*(1.-t),MOTION.SHORT,MOTION.ENTRANCE)

func _track(column:Control,line:int,id:String,title:String,note:String,picture:Texture2D)->void:
    var row:=Track.new()
    row.name="Track_"+(id if not id.is_empty() else "random").validate_node_name()
    row.id=id
    row.title=title
    row.note=note
    row.picture=picture
    row.accessibility_name=title+", "+note
    C.place(column,row,0.,ROW*line,WIDE,ROW)
    row.pressed.connect(func():
        list.aircraft=id
        if not list.on:
            list.on=true
            switch_.set_on(true)
        list.save()
        _show()
        changed.emit())
    rows.append(row)

func _show()->void:
    for row in rows:
        row.chosen=row.id==("" if list.random() else list.aircraft)
        row.sounding=list.on and not row.id.is_empty() and row.id==list.playing
        row.modulate.a=1. if list.on else .5
        row.queue_redraw()
    if is_instance_valid(next):next.visible=list.on and list.random() and rows.size()>2

func follow(levels:PackedFloat32Array)->void:
    for row in rows:
        var now:=list.on and not row.id.is_empty() and row.id==list.playing
        if now!=row.sounding or now:
            row.sounding=now
            row.levels=levels
            row.queue_redraw()

func close()->void:
    if leaving:return
    leaving=true
    closed.emit()

func _gui_input(event:InputEvent)->void:
    if event is InputEventMouseButton and event.pressed and not card.get_rect().has_point(event.position):
        accept_event()
        close()

func _unhandled_key_input(event:InputEvent)->void:
    if event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        close()
