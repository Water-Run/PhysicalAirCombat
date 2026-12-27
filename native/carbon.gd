# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Desktop, handheld and in-flight panels share the same semantic colours,
## fonts, keyboard focus treatment and native Godot controls.
const BLACK := Color("0d1014")
const BASE := Color("161616")
const PANEL := Color("202125")
const LAYER := Color("292b30")
const FOCUS := Color("ffffff")
const RULE := Color("42464b")
const MUTED := Color("a8b0bb")
const INK := Color("f4f4f4")
const ACCENTS:=[Color("0f62fe"),Color("6929c4"),Color("9f1853"),Color("ba4e00"),Color("007d79"),Color("198038"),Color("005d5d"),Color("465a70")]
const NAMES:=["IBM 蓝","鸢尾紫","莓红","琥珀橙","碧青","松绿","深青","钢蓝灰"]
static var BLUE:=ACCENTS[0] as Color
static var PALE:=Color("78a9ff")
static func accent(idx:int)->void:
    var next:Color=ACCENTS[clampi(idx,0,ACCENTS.size()-1)]
    if BLUE==next:return
    BLUE=next
    PALE=Color("78a9ff") if idx==0 else BLUE.lerp(Color.WHITE,.54)
    shared_theme=null
const GOOD := Color("42be65")
const WARN := Color("f1c21b")
const DANGER := Color("ff8389")
const IBM := preload("res://fonts/IBMPlexSans-Regular.ttf")
const BOLD := preload("res://fonts/IBMPlexSans-SemiBold.ttf")
const MONO := preload("res://fonts/IBMPlexMono-Medium.ttf")
const CN := preload("res://fonts/NotoSansSC.ttf")
static var normal:FontVariation
static var semibold:FontVariation
static var numeric:FontVariation
static var shared_theme:Theme

static func face(source:Font) -> FontVariation:
    var result:=FontVariation.new()
    result.base_font=source
    var cjk:=FontVariation.new()
    cjk.base_font=CN
    cjk.variation_opentype={0x77676874:635.0 if source==BOLD else 455.0}
    result.fallbacks=[cjk]
    return result

static func font(weight:=0) -> Font:
    if normal==null:
        normal=face(IBM)
        semibold=face(BOLD)
        numeric=face(MONO)
    return [normal,semibold,numeric][weight]

static func icon(name_:String) -> Texture2D:
    if not name_:return null
    return load("res://icons/"+name_+".svg")

static func rect(color:Color,margin:=0.,bottom:=0,rule:=RULE) -> StyleBoxFlat:
    var style:=StyleBoxFlat.new()
    style.bg_color=color
    style.content_margin_left=margin
    style.content_margin_right=margin
    style.content_margin_top=0.
    style.content_margin_bottom=0.
    style.border_width_bottom=bottom
    style.border_color=rule
    style.anti_aliasing=false
    return style

static func focus_ring() -> StyleBoxFlat:
    var ring:=rect(Color.TRANSPARENT)
    ring.set_border_width_all(2)
    ring.border_color=PALE.lerp(Color.WHITE,.61)
    return ring

static func theme() -> Theme:
    if shared_theme!=null:return shared_theme
    var t:=Theme.new()
    t.default_font=font()
    t.default_font_size=18
    for type in ["Button","OptionButton","CheckButton","LineEdit","Label","PopupMenu"]:
        t.set_color("font_color",type,INK)
        t.set_color("font_hover_color",type,Color.WHITE)
        t.set_color("font_hover_pressed_color",type,Color.WHITE)
        t.set_color("font_pressed_color",type,Color.WHITE)
        t.set_color("font_focus_color",type,Color.WHITE)
        t.set_color("font_disabled_color",type,Color("7a828d"))
        t.set_stylebox("focus",type,focus_ring())
    t.set_constant("h_separation","Button",11)
    t.set_constant("h_separation","OptionButton",13)
    t.set_constant("v_separation","PopupMenu",12)
    t.set_constant("item_start_padding","PopupMenu",13)
    t.set_constant("item_end_padding","PopupMenu",11)
    t.set_stylebox("panel","PopupMenu",rect(PANEL,4.))
    t.set_stylebox("hover","PopupMenu",rect(Color("41464c"),8.))
    t.set_stylebox("normal","LineEdit",rect(LAYER,14.,1,MUTED))
    t.set_stylebox("read_only","LineEdit",rect(PANEL,12.))
    t.set_color("caret_color","LineEdit",INK)
    t.set_color("selection_color","LineEdit",BLUE)
    t.set_color("font_placeholder_color","LineEdit",MUTED)
    t.set_stylebox("scroll","VScrollBar",rect(Color("202329"),4.))
    t.set_stylebox("grabber","VScrollBar",rect(Color("636a75"),4.))
    t.set_stylebox("grabber_highlight","VScrollBar",rect(PALE,4.))
    t.set_font_size("font_size","TooltipLabel",16)
    t.set_stylebox("panel","TooltipPanel",rect(Color("f4f4f4"),12.))
    t.set_color("font_color","TooltipLabel",Color("161616"))
    shared_theme=t
    return t

static func skin(b:Button,kind:String) -> void:
    b.set_meta("variant",kind)
    var bg:=LAYER
    var hover:=Color("393d43")
    var border:=Color.TRANSPARENT
    var text:=INK
    # Do not give icon-only actions two full text margins.
    var pad:=6. if b.text.is_empty() else 16.
    match kind:
        "primary": bg=BLUE;hover=BLUE.darkened(.094)
        "secondary":bg=Color("393d44");hover=Color("4c5159")
        "ghost":bg=Color.TRANSPARENT;hover=Color("262a31");text=MUTED
        "nav":bg=Color("181a1f");hover=Color("2a2d32");border=BLUE
        "selected":bg=LAYER.lerp(PALE,.13);hover=LAYER.lerp(PALE,.22);border=PALE
        "active":bg=BLUE.darkened(.26);hover=BLUE
        "inline":bg=Color.TRANSPARENT;hover=Color("232931");text=PALE;pad=8.
        "dark":bg=Color("16191fe9");hover=Color("373b41")
        "danger":bg=Color("8d1821");hover=Color("b81924")
        "field":bg=Color("303237");hover=Color("393d44");border=Color("878d96")
    var lower:=0 if border.a==0 else 1 if kind=="field" else 3
    b.add_theme_stylebox_override("normal",rect(bg,pad,lower,border))
    b.add_theme_stylebox_override("hover",rect(hover,pad,lower,border))
    b.add_theme_stylebox_override("pressed",rect(BLUE.darkened(.22),pad,lower,PALE))
    b.add_theme_stylebox_override("disabled",rect(Color("1e2126"),pad))
    b.add_theme_stylebox_override("focus",focus_ring())
    b.add_theme_color_override("font_color",text)
    b.add_theme_color_override("icon_normal_color",text)
    b.add_theme_color_override("icon_hover_color",Color.WHITE)
    b.add_theme_constant_override("icon_max_width",21)
    b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    b.focus_mode=Control.FOCUS_ALL

static func place(parent:Control,object:Control,x:float,y:float,w:float,h:float) -> Control:
    parent.add_child(object)
    object.position=Vector2(x,y)
    object.size=Vector2(w,h)
    return object

static func label(parent:Control,value:String,x:float,y:float,w:float,h:float,px:=18,ink:=INK,weight:=0) -> Label:
    var v:=Label.new()
    v.text=value
    v.add_theme_color_override("font_color",ink)
    v.add_theme_font_override("font",font(weight))
    v.add_theme_font_size_override("font_size",px)
    v.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    v.clip_text=true
    v.mouse_filter=Control.MOUSE_FILTER_IGNORE
    place(parent,v,x,y,w,h)
    return v

static func button(parent:Control,value:String,x:float,y:float,w:float,h:float,
                    fn:Callable,kind:="default",symbol:="",px:=18) -> Button:
    var b:=Button.new()
    if not value.is_empty() or not symbol.is_empty():b.name=value.validate_node_name() if not value.is_empty() else symbol
    b.text=value
    b.icon=icon(symbol)
    b.add_theme_font_override("font",font(1 if kind=="primary" else 0))
    b.add_theme_font_size_override("font_size",px)
    b.clip_text=true
    skin(b,kind)
    if fn.is_valid():b.pressed.connect(fn)
    place(parent,b,x,y,w,h)
    return b

static func field(parent:Control,names:Array,selected:int,x:float,y:float,w:float,h:float,fn:Callable)->OptionButton:
    var options:=OptionButton.new()
    options.fit_to_longest_item=false
    options.clip_text=true
    for value in names:options.add_item(str(value))
    options.select(clampi(selected,0,names.size()-1))
    options.item_selected.connect(fn)
    options.alignment=HORIZONTAL_ALIGNMENT_LEFT
    skin(options,"field")
    options.add_theme_icon_override("arrow",icon("chevron--down"))
    options.add_theme_font_size_override("font_size",18)
    var popup:=options.get_popup()
    popup.theme=theme()
    popup.max_size=Vector2i(maxi(460,roundi(w)),532)
    place(parent,options,x,y,w,h)
    # PopupMenu positions itself on the selected row by default. Resolve
    # against the actual transformed control after the popup has its size.
    popup.visibility_changed.connect(func():
        if popup.visible:_fit_popup.call_deferred(options))
    return options

static func _fit_popup(options:OptionButton)->void:
    if not is_instance_valid(options) or not options.is_inside_tree():return
    var popup:=options.get_popup()
    if not popup.visible:return
    var rect:=options.get_screen_transform()*Rect2(Vector2.ZERO,options.size)
    if popup.is_embedded():
        rect=options.get_global_transform_with_canvas()*Rect2(Vector2.ZERO,options.size)
    var viewport:=options.get_viewport().get_visible_rect() if popup.is_embedded() else Rect2(DisplayServer.screen_get_usable_rect(options.get_window().current_screen))
    var below:=viewport.end.y-rect.end.y-4.
    var above:=rect.position.y-viewport.position.y-4.
    var up:=below<popup.size.y and above>below
    var room:=maxi(24,floori(above if up else below))
    popup.size=Vector2i(mini(popup.size.x,int(viewport.size.x)),mini(popup.size.y,room))
    var py:=rect.position.y-popup.size.y-2. if up else rect.end.y+2.
    popup.position=Vector2i(roundi(clampf(rect.position.x,viewport.position.x,viewport.end.x-popup.size.x)),roundi(py))

static func divider(parent:Control,x:float,y:float,w:float,h:=1.,ink:=RULE) -> ColorRect:
    var line:=ColorRect.new()
    line.color=ink
    line.mouse_filter=Control.MOUSE_FILTER_IGNORE
    place(parent,line,x,y,w,h)
    return line

static func full(parent:Node,child:Control) -> void:
    parent.add_child(child)
    child.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    child.mouse_filter=Control.MOUSE_FILTER_IGNORE

# Apply the light palette to opaque application chrome. The 3D viewport,
# photographic overlays and flight instruments retain their own contrast.
static func daylight(root:Control,split:float)->void:
    for control in root.get_children():
        if control is Control:
            if control.position.y>=64. and control.position.x<split-1. and control.size.x<=split+1.:continue
            _light(control)

static func _light(control:Control)->void:
    if control.get_meta("fixed_preview",false):return
    var foreground:=Color("161616")
    if control is ColorRect:
        if control.size.x<3. or control.size.y<3.:control.color=Color("c6c6c6")
        elif control.color.a>.74:control.color=Color("f4f4f4")
    elif control is Label:
        var old:=control.get_theme_color("font_color")
        control.add_theme_color_override("font_color",BLUE.darkened(.17) if old.is_equal_approx(PALE) else             Color("525252") if old.is_equal_approx(MUTED) else foreground)
    elif control is LineEdit:
        control.add_theme_stylebox_override("normal",rect(Color("e0e0e0"),12.,1,Color("6f6f6f")))
        control.add_theme_stylebox_override("read_only",rect(Color("e0e0e0"),12.,1,Color("c6c6c6")))
        var active:=rect(Color("e0e0e0"),12.)
        active.set_border_width_all(2)
        active.border_color=BLUE
        control.add_theme_stylebox_override("focus",active)
        for key in ["font_color","caret_color","clear_button_color"]:control.add_theme_color_override(key,foreground)
        control.add_theme_color_override("font_placeholder_color",Color("6f6f6f"))
        control.add_theme_color_override("selection_color",Color(BLUE,.25))
    elif control is Button:
        var kind:String=control.get_meta("variant","default")
        if control is OptionButton:
            var popup:PopupMenu=control.get_popup()
            popup.add_theme_stylebox_override("panel",rect(Color.WHITE,4.))
            popup.add_theme_stylebox_override("hover",rect(Color.WHITE.lerp(BLUE,.13),8.))
            for key in ["font_color","font_hover_color","font_accelerator_color"]:popup.add_theme_color_override(key,foreground)
        if kind in ["primary","active","danger","secondary","dark"]:return
        if control is OptionButton:control.add_theme_constant_override("modulate_arrow",1)
        var fill:=Color("e0e0e0") if kind=="field" else Color("ffffff")
        if kind in ["ghost","inline"]:fill=Color.TRANSPARENT
        if kind=="selected":fill=Color.WHITE.lerp(BLUE,.155)
        var stripe:=1 if kind=="field" else 3 if kind in ["selected","nav"] else 0
        var pad:=6. if control.text.is_empty() else 16.
        control.add_theme_stylebox_override("normal",rect(fill,pad,stripe,Color("6f6f6f") if kind=="field" else BLUE))
        control.add_theme_stylebox_override("hover",rect(Color.WHITE.lerp(BLUE,.12),pad,stripe,BLUE))
        control.add_theme_stylebox_override("disabled",rect(Color("e0e0e0"),pad))
        var focus:=focus_ring()
        focus.border_color=BLUE
        control.add_theme_stylebox_override("focus",focus)
        for item in ["font_color","font_hover_color","font_focus_color","icon_normal_color","icon_hover_color"]:
            control.add_theme_color_override(item,foreground)
    if control is SpinBox:
        _light(control.get_line_edit())
        for key in ["up_icon_modulate","down_icon_modulate"]:control.add_theme_color_override(key,foreground)
    for item in control.get_children():
        if item is Control:_light(item)
