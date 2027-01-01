# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Desktop, handheld and in-flight panels share the same semantic colours,
## fonts, keyboard focus treatment and native Godot controls.
# Opaque controls use these tokens, including controls created lazily on a
# tab change. Scene lighting, photos, gauges and warning states stay separate.
const ACCENTS:=[Color("0f62fe"),Color("6929c4"),Color("9f1853"),Color("ba4e00"),Color("007d79"),Color("198038"),Color("005d5d"),Color("465a70")]
const NAMES:=["IBM 蓝","鸢尾紫","莓红","琥珀橙","碧青","松绿","深青","钢蓝灰"]
const ON_MEDIA:=Color("f4f4f4")
const MEDIA_MUTED:=Color("bdc7d2")
static var MEDIA_ACCENT:=Color("78a9ff")
static var palette_events:=Resource.new()
static var LIGHT:=false
static var BLACK:=Color("0d1014")
static var BASE:=Color("161616")
static var PANEL:=Color("202125")
static var LAYER:=Color("292b30")
static var FIELD:=Color("303237")
static var FLOATING:=Color("181c22f5")
static var CANVAS:=Color("101820")
static var GRID:=Color("213042")
static var RULE:=Color("454b52")
static var MUTED:=Color("b7bfca")
static var INK:=ON_MEDIA
static var BLUE:=ACCENTS[0] as Color
static var PALE:=MEDIA_ACCENT
static var TINT:=PANEL.lerp(MEDIA_ACCENT,.16)
static var GOOD:=Color("42be65")
static var WARN:=Color("f1c21b")
static var DANGER:=Color("ff8389")
static var TRAJECTORY:=Color("ffb784")
static var TEAL:=Color("72d6cb")

# Persistent panels may outlive a system theme or sunrise transition. Use
# named colors in the same Theme as the button variants so a focused text
# field or an open overlay does not have to be destroyed to update its ink.
class Surface extends ColorRect:
    var role:StringName
    func _notification(what:int)->void:
        if what==NOTIFICATION_THEME_CHANGED and not role.is_empty() and has_theme_color(role,"CarbonSurface"):
            color=get_theme_color(role,"CarbonSurface")

# A line of one unit is thinner than a pixel when the window is smaller than
# the design. Between two rows of pixels it would not be drawn at all, so the
# missing part of a whole device pixel is added beside it.
class Rule extends Surface:
    func _enter_tree()->void:
        get_viewport().size_changed.connect(queue_redraw)
    func _exit_tree()->void:
        get_viewport().size_changed.disconnect(queue_redraw)
    func _draw()->void:
        if size.x<=0. or size.y<=0.:return
        var unit:=(get_viewport().get_final_transform()*get_global_transform_with_canvas()).get_scale().abs()
        if unit.x<=0. or unit.y<=0.:return
        var least:=Vector2.ONE*1.0005/unit
        if size.y<least.y:draw_rect(Rect2(0.,size.y,size.x,least.y-size.y),color)
        if size.x<least.x:draw_rect(Rect2(size.x,0.,least.x-size.x,size.y),color)

static var text_roles:Dictionary={}
static var surface_roles:Dictionary={}

static func apply_palette(light:bool,index:int)->void:
    var next:Color=ACCENTS[clampi(index,0,ACCENTS.size()-1)]
    if LIGHT==light and BLUE==next:return
    LIGHT=light
    BLUE=next
    MEDIA_ACCENT=Color("78a9ff") if index==0 else BLUE.lerp(Color.WHITE,.57)
    PALE=BLUE.darkened(.21) if LIGHT else MEDIA_ACCENT
    BLACK=Color("e7ebef") if LIGHT else Color("0d1014")
    BASE=Color("f4f4f4") if LIGHT else Color("161616")
    PANEL=Color.WHITE if LIGHT else Color("202125")
    LAYER=Color("e9ecef") if LIGHT else Color("292b30")
    FIELD=Color("e0e3e6") if LIGHT else Color("303237")
    FLOATING=Color("fffffff5") if LIGHT else Color("181c22f5")
    CANVAS=Color("edf2f6") if LIGHT else Color("101820")
    GRID=Color("d7e0e8") if LIGHT else Color("213042")
    RULE=Color("c4c9ce") if LIGHT else Color("454b52")
    MUTED=Color("464f58") if LIGHT else Color("b7bfca")
    INK=Color("161616") if LIGHT else ON_MEDIA
    TINT=PANEL.lerp(BLUE,.14) if LIGHT else PANEL.lerp(MEDIA_ACCENT,.16)
    GOOD=Color("11642c") if LIGHT else Color("42be65")
    WARN=Color("805000") if LIGHT else Color("f1c21b")
    DANGER=Color("a2191f") if LIGHT else Color("ff8389")
    TRAJECTORY=Color("ae4400") if LIGHT else Color("ffb784")
    TEAL=Color("006965") if LIGHT else Color("72d6cb")
    # Menus, popups, flight overlays and the console can all be alive at
    # once. Retain the Theme instance already inherited by their controls.
    if shared_theme!=null:shared_theme.merge_with(_build_theme())
    palette_events.emit_changed()

static func accent(index:int)->void:
    apply_palette(LIGHT,index)

static func contrast(ink:Color)->Color:
    # For categorical tints such as a damage legend, preserve the hue.
    if not LIGHT:return ink
    var result:=ink
    while result.srgb_to_linear().get_luminance()>.135:result=result.darkened(.12)
    return result

const IBM := preload("res://fonts/IBMPlexSans-Regular.ttf")
const BOLD := preload("res://fonts/IBMPlexSans-SemiBold.ttf")
const MONO := preload("res://fonts/IBMPlexMono-Medium.ttf")
const UI=preload("res://ui_language.gd")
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
    var east:=SystemFont.new()
    east.font_names=PackedStringArray(["Malgun Gothic","Noto Sans KR","Apple SD Gothic Neo","Noto Sans CJK KR","Yu Gothic","Noto Sans JP"])
    east.font_weight=600 if source==BOLD else 400
    result.fallbacks=[cjk,east]
    return result

static func font(weight:=0) -> Font:
    if normal==null:
        normal=face(IBM)
        semibold=face(BOLD)
        numeric=face(MONO)
        # A chart can draw 130 names plus stations, airport codes and
        # scales. The default 64 lines evict the first labels before the
        # next pan. Bound the cache per shared font, not per window.
        normal.set_cache_capacity(512,16)
        semibold.set_cache_capacity(128,16)
        numeric.set_cache_capacity(256,16)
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

static func focus_ring(ink:Color=PALE)->StyleBoxFlat:
    var ring:=rect(Color.TRANSPARENT)
    ring.set_border_width_all(2)
    ring.border_color=ink
    return ring

static func theme()->Theme:
    if shared_theme==null:shared_theme=_build_theme()
    return shared_theme

static func _track(color:Color,vertical:bool,width:float)->StyleBoxFlat:
    var track:=rect(color)
    if vertical:
        track.content_margin_left=width*.5
        track.content_margin_right=width*.5
    else:
        track.content_margin_top=width*.5
        track.content_margin_bottom=width*.5
    return track

static func _knob(fill:Color)->Texture2D:
    var disk:=GradientTexture2D.new()
    disk.width=18
    disk.height=18
    disk.fill=GradientTexture2D.FILL_RADIAL
    disk.fill_from=Vector2(.5,.5)
    disk.fill_to=Vector2(1.,.5)
    var gradient:=Gradient.new()
    gradient.offsets=PackedFloat32Array([0.,.73,.86,.91,1.])
    gradient.colors=PackedColorArray([fill,fill,PANEL,PANEL,Color(PANEL,0.)])
    disk.gradient=gradient
    return disk

# SpinBox ships with a white two-arrow bitmap on some platforms. Supply
# independent icons so disabled, hover and pressed states remain legible.
static func _step_icon(direction:String,ink:Color)->Texture2D:
    var points:="3,9 8,4 13,9" if direction=="up" else "3,3 8,8 13,3"
    var svg:='<svg xmlns="http://www.w3.org/2000/svg" width="16" height="12"><polyline points="%s" stroke="#%s" stroke-width="1.7" fill="none"/></svg>'%[points,ink.to_html(false)]
    return _mark(svg)

static func _mark(svg:String)->Texture2D:
    var bitmap:=Image.new()
    if bitmap.load_svg_from_string(svg)!=OK:return null
    return ImageTexture.create_from_image(bitmap)

static func _radio(selected:bool,ink:Color)->Texture2D:
    var code:=ink.to_html(false)
    var dot:='<circle cx="8" cy="8" r="3.5" fill="#%s"/>'%code if selected else ""
    return _mark('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><circle cx="8" cy="8" r="6.5" fill="none" stroke="#%s" stroke-width="1.5"/>%s</svg>'%[code,dot])

static func _embedded_window(t:Theme)->void:
    # Preserve the title and resize margins of the active engine version.
    for key in ["embedded_border","embedded_unfocused_border"]:
        var base:=ThemeDB.get_default_theme().get_stylebox(key,"Window") as StyleBoxFlat
        if base==null:continue
        var frame:=base.duplicate() as StyleBoxFlat
        frame.bg_color=PANEL
        frame.border_color=FIELD if key=="embedded_border" else LAYER
        frame.shadow_color=Color(0.,0.,0.,.23)
        t.set_stylebox(key,"Window",frame)
    for key in ["close","close_pressed"]:
        var ink:=INK if key=="close" else PALE
        t.set_icon(key,"Window",_mark('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><path d="M3 3L13 13M3 13L13 3" stroke="#%s" stroke-width="1.6"/></svg>'%ink.to_html(false)))

static func _build_theme()->Theme:
    var t:=Theme.new()
    t.default_font=font()
    t.default_font_size=18
    var colors:={"Ink":INK,"Muted":MUTED,"Accent":PALE,"Good":GOOD,"Warn":WARN,"Danger":DANGER,"Teal":TEAL,"Trajectory":TRAJECTORY}
    text_roles.clear()
    surface_roles.clear()
    for key in colors:
        var kind:="CarbonLabel"+str(key)
        t.set_type_variation(kind,"Label")
        t.set_color("font_color",kind,colors[key])
        text_roles[colors[key]]=kind
    colors.merge({"Canvas":CANVAS,"Panel":PANEL,"Base":BASE,"Layer":LAYER,"Field":FIELD,"Rule":RULE,"Grid":GRID,"Brand":BLUE,"Tint":TINT,"Floating":FLOATING})
    for key in colors:
        t.set_color(key,"CarbonSurface",colors[key])
        surface_roles[colors[key]]=key
    var disabled:=Color("646d76") if LIGHT else Color("8b94a0")
    var hover:=LAYER.lerp(PALE,.11)
    var focus:=focus_ring()
    for type in ["Button","OptionButton","CheckButton","CheckBox","LineEdit","TextEdit","CodeEdit","Label","PopupMenu","Tree","ItemList","MenuButton"]:
        for key in ["font_color","font_hover_color","font_hovered_color","font_focus_color","font_hovered_selected_color","icon_normal_color","icon_focus_color","icon_hover_color"]:
            t.set_color(key,type,INK)
        for key in ["font_disabled_color","icon_disabled_color","font_disabled_hovered_color"]:t.set_color(key,type,disabled)
        for key in ["font_pressed_color","font_hover_pressed_color","icon_hover_pressed_color","icon_pressed_color"]:t.set_color(key,type,Color.WHITE)
        t.set_stylebox("focus",type,focus)
    for type in ["Button","OptionButton","CheckBox","CheckButton","MenuButton"]:
        t.set_stylebox("normal",type,rect(LAYER,9.))
        t.set_stylebox("hover",type,rect(hover,9.))
        t.set_stylebox("pressed",type,rect(BLUE.darkened(.19),9.))
        t.set_stylebox("disabled",type,rect(LAYER,9.))
    for key in ["checked","unchecked"]:
        t.set_color("button_"+key+"_color","CheckButton",PALE if key=="checked" else MUTED)
        t.set_color("checkbox_"+key+"_color","CheckBox",PALE if key=="checked" else MUTED)
    for key in ["panel","hovered","hovered_selected","hovered_selected_focus","selected","selected_focus","disabled","disabled_hovered"]:
        for type in ["Tree","ItemList"]:
            t.set_stylebox(key,type,rect(PANEL if key=="panel" else TINT if "selected" in key else hover))
            t.set_color("font_selected_color",type,INK)
            t.set_color("guide_color",type,RULE)
    for type in ["Panel","PanelContainer","PopupPanel","AcceptDialog","PopupMenu"]:
        t.set_stylebox("panel",type,rect(PANEL,4. if type=="PopupMenu" else 0.))
    _embedded_window(t)
    t.set_color("title_color","Window",INK)
    t.set_icon("radio_checked","PopupMenu",_radio(true,PALE))
    t.set_icon("radio_unchecked","PopupMenu",_radio(false,MUTED))
    t.set_icon("radio_checked_disabled","PopupMenu",_radio(true,disabled))
    t.set_icon("radio_unchecked_disabled","PopupMenu",_radio(false,disabled))
    for key in ["folder_icon_color","file_icon_color"]:t.set_color(key,"FileDialog",PALE)
    t.set_color("file_disabled_color","FileDialog",disabled)
    t.set_constant("h_separation","Button",9)
    t.set_constant("h_separation","OptionButton",10)
    t.set_constant("modulate_arrow","OptionButton",1)
    t.set_constant("v_separation","PopupMenu",12)
    t.set_constant("item_start_padding","PopupMenu",13)
    t.set_constant("item_end_padding","PopupMenu",11)
    t.set_stylebox("hover","PopupMenu",rect(TINT,8.))
    t.set_color("font_accelerator_color","PopupMenu",MUTED)
    t.set_color("font_separator_color","PopupMenu",PALE)
    var popup:=rect(PANEL,4.)
    popup.set_border_width_all(1)
    popup.border_color=RULE
    popup.shadow_color=Color(0.,0.,0.,.18)
    popup.shadow_size=6
    t.set_stylebox("panel","PopupMenu",popup)
    for type in ["LineEdit","TextEdit","CodeEdit"]:
        t.set_stylebox("normal",type,rect(FIELD,12.,1,MUTED))
        t.set_stylebox("read_only",type,rect(LAYER,12.,1,RULE))
        t.set_color("caret_color",type,INK)
        t.set_color("selection_color",type,BLUE)
        t.set_color("font_selected_color",type,Color.WHITE)
        for key in ["font_uneditable_color","font_readonly_color","clear_button_color","font_placeholder_color"]:t.set_color(key,type,MUTED)
        t.set_color("clear_button_color_pressed",type,PALE)
    t.set_color("default_color","RichTextLabel",INK)
    t.set_color("selection_color","RichTextLabel",BLUE)
    t.set_color("font_selected_color","RichTextLabel",Color.WHITE)
    t.set_color("table_border","RichTextLabel",RULE)
    t.set_color("table_even_row_bg","RichTextLabel",LAYER)
    for direction in ["up","down"]:
        for state in ["","hover_","pressed_","disabled_"]:
            var col:=INK if state=="" else PALE if state=="hover_" else disabled if state=="disabled_" else Color.WHITE
            t.set_icon(direction+"_"+state.trim_suffix("_") if not state.is_empty() else direction,"SpinBox",_step_icon(direction,col))
            t.set_color(direction+"_"+state+"icon_modulate","SpinBox",Color.WHITE)
        t.set_stylebox(direction+"_background","SpinBox",rect(FIELD))
        t.set_stylebox(direction+"_background_hovered","SpinBox",rect(TINT))
        t.set_stylebox(direction+"_background_pressed","SpinBox",rect(BLUE))
        t.set_stylebox(direction+"_background_disabled","SpinBox",rect(LAYER))
    t.set_constant("buttons_width","SpinBox",29)
    t.set_constant("buttons_vertical_separation","SpinBox",1)
    t.set_constant("field_and_buttons_separation","SpinBox",1)
    var knob:=_knob(PALE)
    var dim:=_knob(disabled)
    for prefix in ["V","H"]:
        var vertical:bool=prefix=="V"
        var type:String=prefix+"ScrollBar"
        t.set_stylebox("scroll",type,_track(LAYER,vertical,9.))
        t.set_stylebox("scroll_focus",type,_track(TINT,vertical,9.))
        t.set_stylebox("grabber",type,_track(disabled,vertical,9.))
        t.set_stylebox("grabber_highlight",type,_track(PALE,vertical,9.))
        t.set_stylebox("grabber_pressed",type,_track(PALE,vertical,9.))
        type=prefix+"Slider"
        t.set_stylebox("slider",type,_track(RULE,vertical,4.))
        t.set_stylebox("grabber_area",type,_track(PALE,vertical,4.))
        t.set_stylebox("grabber_area_highlight",type,_track(PALE,vertical,5.))
        t.set_icon("grabber",type,knob)
        t.set_icon("grabber_highlight",type,knob)
        t.set_icon("grabber_disabled",type,dim)
    t.set_stylebox("background","ProgressBar",rect(LAYER))
    t.set_stylebox("fill","ProgressBar",rect(PALE))
    t.set_font_size("font_size","TooltipLabel",16)
    var tip:=rect(PANEL,12.,2,PALE)
    tip.content_margin_top=7.
    tip.content_margin_bottom=7.
    tip.shadow_size=5
    tip.shadow_color=Color(0.,0.,0.,.2)
    t.set_stylebox("panel","TooltipPanel",tip)
    t.set_color("font_color","TooltipLabel",INK)
    for kind in ["default","dark","field","primary","secondary","ghost","nav","selected","active","inline","danger","restart","leave"]:
        _variant(t,kind,false,disabled)
        _variant(t,kind,true,disabled)
    return t

static func _variant(t:Theme,kind:String,icon_only:bool,disabled:Color)->void:
    var type:="Carbon"+kind+("Icon" if icon_only else "")
    t.set_type_variation(type,"OptionButton" if kind=="field" else "Button")
    var bg:=PANEL if LIGHT else LAYER
    var hover:=bg.lerp(PALE,.12)
    var border:=Color.TRANSPARENT
    var text:=INK
    var pad:=4. if icon_only else 12.
    var strong:=kind in ["primary","active","danger"]
    match kind:
        "primary":bg=BLUE;hover=BLUE.darkened(.10)
        "secondary":bg=FIELD;hover=FIELD.lerp(PALE,.14)
        "ghost":bg=Color.TRANSPARENT;hover=LAYER.lerp(PALE,.08);text=MUTED
        "nav":bg=PANEL;hover=PANEL.lerp(PALE,.10);border=PALE
        "selected":bg=TINT;hover=TINT.lerp(PALE,.09);border=PALE
        "active":bg=BLUE.darkened(.12);hover=BLUE.darkened(.23)
        "inline":bg=Color.TRANSPARENT;hover=TINT;text=PALE;pad=7.
        "dark":bg=FLOATING;hover=PANEL.lerp(PALE,.14)
        "danger":bg=Color("a2191f");hover=Color("b81924")
        "restart":
            bg=Color("f3ead5") if LIGHT else Color("332f27")
            hover=Color("ead9b5") if LIGHT else Color("443a29")
            text=Color("704c09") if LIGHT else Color("e0b869")
        "leave":
            bg=Color("f6e6e6") if LIGHT else Color("35282b")
            hover=Color("edcccc") if LIGHT else Color("493037")
            text=Color("98272f") if LIGHT else Color("f09a9f")
        "field":bg=FIELD;hover=FIELD.lerp(PALE,.09);border=MUTED
    if strong:text=Color.WHITE
    var lower:=0 if border.a==0 else 1 if kind=="field" else 3
    var pressed:=Color("750e13") if kind=="danger" else BLUE.darkened(.24) if strong else TINT.lerp(PALE,.10)
    if kind in ["restart","leave"]:pressed=hover
    t.set_stylebox("normal",type,rect(bg,pad,lower,border))
    t.set_stylebox("hover",type,rect(hover,pad,lower,border))
    t.set_stylebox("pressed",type,rect(pressed,pad,lower,PALE))
    t.set_stylebox("disabled",type,rect(LAYER,pad,lower,RULE))
    t.set_stylebox("focus",type,focus_ring(text if kind in ["restart","leave"] else Color.WHITE if strong else PALE))
    for key in ["font_color","icon_normal_color","font_focus_color","icon_focus_color"]:t.set_color(key,type,text)
    for key in ["font_hover_color","icon_hover_color"]:t.set_color(key,type,text if kind in ["restart","leave"] else Color.WHITE if strong else INK)
    for key in ["font_pressed_color","icon_pressed_color","font_hover_pressed_color","icon_hover_pressed_color"]:t.set_color(key,type,text if kind in ["restart","leave"] else Color.WHITE if strong else INK)
    for key in ["font_disabled_color","icon_disabled_color"]:t.set_color(key,type,disabled)

static func skin(b:Button,kind:String)->void:
    if not b.is_inside_tree():b.theme=theme()
    b.set_meta("variant",kind)
    b.theme_type_variation="Carbon"+kind+("Icon" if b.text.is_empty() else "")
    if b.text.is_empty() and kind!="field":b.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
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
    if text_roles.has(ink):v.theme_type_variation=text_roles[ink]
    else:v.add_theme_color_override("font_color",ink)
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
    if w>40. and not value.is_empty() and not UI.language.begins_with("zh"):
        var caption:=UI.text(value)
        var room:=w-26.-(31. if b.icon!=null else 0.)
        var font_:Font=font(1 if kind=="primary" else 0)
        if font_.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>room:
            if b.icon!=null and room<95.:
                b.icon=null
                room+=31.
            var target:=clampi(floori(px*room/maxf(1.,font_.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)),mini(12,px),px)
            b.add_theme_font_size_override("font_size",target)
            b.tooltip_text=caption
    place(parent,b,x,y,w,h)
    return b

static func field(parent:Control,names:Array,selected:int,x:float,y:float,w:float,h:float,fn:Callable)->OptionButton:
    var options:=OptionButton.new()
    options.fit_to_longest_item=false
    options.clip_text=true
    for value in names:options.add_item(str(value))
    options.select(clampi(selected,0,names.size()-1))
    if fn.is_valid():options.item_selected.connect(fn)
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

static func fit_choice(field:OptionButton,largest:int,shorter:="")->void:
    if field.selected<0:return
    var label:=field.get_item_text(field.selected)
    var width:=field.size.x-field.get_theme_stylebox("normal").get_minimum_size().x-field.get_theme_icon("arrow").get_width()-field.get_theme_constant("h_separation")-4.
    var px:=largest
    while px>13 and font().get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:px-=1
    field.tooltip_text=label
    if not shorter.is_empty() and font().get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
        label=shorter
        px=mini(largest,15)
    field.text=label
    field.add_theme_font_size_override("font_size",px)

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
    var line:=Rule.new()
    line.role=surface_roles.get(ink,"")
    line.color=ink
    line.mouse_filter=Control.MOUSE_FILTER_IGNORE
    place(parent,line,x,y,w,h)
    return line

static func full(parent:Node,child:Control) -> void:
    parent.add_child(child)
    child.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    child.mouse_filter=Control.MOUSE_FILTER_IGNORE
