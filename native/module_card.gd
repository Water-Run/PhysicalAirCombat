# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Live aircraft overlay. Icons are projected from the physical rib table.
const C=preload("res://carbon.gd")
const AUDIO=preload("res://menu_sound.gd")
const NAMES=preload("res://designations.gd")
var naming:=NAMES.Scheme.NATO
const MAKE:={"F-20":"NORTHROP","MiG-29A":"MIKOYAN","F-15C":"McDONNELL DOUGLAS",
    "J-7G":"CHENGDU","J-10A":"CHENGDU","strait":"TAIWAN STRAIT"}
var catalog:Dictionary={}
var expanded:=true
var model:=""
var chart:Dictionary={}
var items:Array=[]
var choice:=""
var caption:=""
var zone:=false
var shade:Texture2D
var upper:Texture2D
var seam:Texture2D
var muted:=false
const SELECTOR=preload("res://inspect_menu.gd")
const RIG=preload("res://rig.gd")
signal display_changed(index:int)
var display_mode:=0
const HOME_MODES:=RIG.STATIC_MODES
var display_buttons:Dictionary={}
var music_button:Button
var music_title:=""
var display_left:=INF

static func gradient(a:Color,b:Color,vertical:=true)->GradientTexture2D:
    var g:=GradientTexture2D.new()
    g.gradient=Gradient.new()
    g.gradient.colors=PackedColorArray([a,b])
    g.fill_to=Vector2.DOWN if vertical else Vector2.RIGHT
    g.height=512 if vertical else 4
    g.width=4 if vertical else 512
    return g

func setup(which:String,data:Dictionary,choices:Array,map_mode:bool,change:Callable,mute:Callable,level:float) -> void:
    model=which
    chart=data
    items=choices
    zone=map_mode
    choice="strait" if zone else model
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    muted=level<=.0001
    shade=gradient(Color(C.BASE,0.),Color(C.BASE,.98))
    upper=gradient(Color(C.BASE,.87),Color(C.BASE,0.))
    if expanded and not zone:_build_strip(change)
    var tune:=str(AUDIO.TITLES.get(model,"主题音乐"))
    var sound:=C.button(self,"静音" if muted else tune,size.x-256.,21.,222.,42.,mute,"dark","headphones",16)
    sound.tooltip_text="开关主页音乐"
    sound.add_theme_font_override("font",C.font(2))
    if not zone:
        music_button=sound
        music_title=sound.text
        for id in HOME_MODES:
            var b:=C.button(self,"",0.,21.,42.,42.,_select_display.bind(id),"dark",SELECTOR.MODEL_ICONS[id],15)
            b.name="DisplayMode"+str(id)
            b.tooltip_text="模型显示 · "+RIG.MODES[id]
            b.add_theme_constant_override("icon_max_width",19)
            display_buttons[id]=b
        resized.connect(_layout_display)
        _layout_display()
    queue_redraw()

func _select_display(index:int)->void:
    display_mode=index
    _layout_display()
    display_changed.emit(index)

func _layout_display()->void:
    if not is_instance_valid(music_button):return
    var margin:=34. if size.x>=730. else 12.
    var music_w:=222. if size.x>=739. else 176. if size.x>=580. else 42.
    music_button.text=music_title if music_w>42. else ""
    music_button.tooltip_text="开关主页音乐 · "+music_title
    music_button.position.x=size.x-margin-music_w
    music_button.size.x=music_w
    var right:=music_button.position.x-8.
    var widths:=[]
    var titles:=[]
    var need:=0.
    var gap:=2.
    for m in HOME_MODES:
        var label:String="应力" if m==6 else RIG.MODES[m]
        titles.append(label)
        var width:=maxf(86.,ceilf(C.font(0).get_string_size(C.UI.text(label),HORIZONTAL_ALIGNMENT_LEFT,-1,15).x)+60.)
        widths.append(width)
        need+=width
    var show_text:=right-margin>=need
    if not show_text:widths.fill(clampf(floorf((right-margin)/HOME_MODES.size()),29.,46.))
    display_left=right
    for i in range(HOME_MODES.size()-1,-1,-1):
        var index:int=HOME_MODES[i]
        var button:Button=display_buttons[index]
        display_left-=widths[i]
        button.text=titles[i] if show_text else ""
        button.accessibility_name=RIG.MODES[index]
        button.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT if show_text else HORIZONTAL_ALIGNMENT_CENTER
        button.position.x=display_left
        button.size.x=float(widths[i])-gap
        C.skin(button,"selected" if index==display_mode else "dark")
    queue_redraw()

func _text(t:String,v:Vector2,px:int,color:Color=C.INK,weight:=0)->void:
    draw_string(C.font(weight),v,C.UI.text(t),HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _plot(base:Vector2,w:float,h:float)->void:
    var samples:Array=chart.get("lift",[])
    var path:=PackedVector2Array()
    if zone:
        samples=chart.get("heights",[])
    if samples.is_empty():return
    for i in 5:
        var x:=base.x+i*w*.25
        draw_line(Vector2(x,base.y-h),Vector2(x,base.y),C.RULE,1.)
    for i in 3:
        draw_line(base-Vector2(0,i*h*.5),base+Vector2(w,-i*h*.5),C.RULE,1.)
    for row in samples:
        var x:float=row[0] if zone else (row[0]+10.)/50.
        if x<0. or x>1.:continue
        var y:float=clampf(row[1]/3100. if zone else (row[1]+.78)/2.6,.0,1.)
        path.append(base+Vector2(w*x,-h*y))
    if path.size()>1:draw_polyline(path,C.PALE,2.15,true)
    _text("高程剖面    26° N" if zone else "升力系数  Cᴸ    /    迎角 α",base-Vector2(0,h+12.),15,C.MUTED,2)
    _text("118° E" if zone else "−10°",base+Vector2(0,20.),13,C.MUTED,2)
    _text("122° E" if zone else "40°",base+Vector2(w-45,20.),13,C.MUTED,2)

# Keep the designation readable at the map drawer's right edge and
# the performance card's left edge, including localized batch suffixes.
var title_region:=Rect2()
var title_bounds:=Rect2()

func reserve(map_open:bool,performance:Control)->void:
    var left:=302. if map_open else 32.
    var right:=size.x-28.
    var floor_y:=size.y-(138. if expanded else 46.)
    if is_instance_valid(performance) and performance.visible:
        var top:=performance.position.y-position.y
        if top<floor_y-47.:right=minf(right,performance.position.x-19.)
    title_region=Rect2(left,floor_y-147.,maxf(142.,right-left),136.)
    queue_redraw()

func _title(designation:String,nickname:String,h:float)->void:
    var room:=title_region
    if room.size.x<1.:room=Rect2(32.,h-147.,size.x-64.,136.)
    var width:=room.size.x
    var headline:=C.font(1)
    var secondary:=C.font()
    var large:=74
    var small:=33
    var leading:=19.
    var nominal:=headline.get_string_size(designation,HORIZONTAL_ALIGNMENT_LEFT,-1,large).x
    var name_width:=secondary.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,small).x
    var side_by_side:=nickname.is_empty() or nominal+leading+name_width<=width*1.17
    var factor:=minf(1.,width/maxf(1.,nominal+(leading+name_width if side_by_side else 0.)))
    large=clampi(floori(large*factor),20,large)
    small=clampi(floori(small*factor) if side_by_side else 26,16,small)
    while large>12 and headline.get_string_size(designation,HORIZONTAL_ALIGNMENT_LEFT,-1,large).x>width:large-=1
    var text_width:=headline.get_string_size(designation,HORIZONTAL_ALIGNMENT_LEFT,-1,large).x
    if text_width+leading+secondary.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,small).x>width:
        side_by_side=false
    var y:=h-72. if side_by_side else h-76.
    var start:=Vector2(room.position.x,y)
    var head_height:=headline.get_ascent(large)
    if start.y-head_height<room.position.y:start.y=room.position.y+head_height
    title_bounds=Rect2(start-Vector2(0.,head_height),Vector2(text_width,head_height+headline.get_descent(large)))
    _text(designation,start,large,C.INK,1)
    if nickname.is_empty():return
    var point:=start+Vector2(text_width+leading,-3.) if side_by_side else Vector2(start.x,h-29.)
    while small>12 and secondary.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,small).x>width:small-=1
    var alias_width:=secondary.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,small).x
    title_bounds=title_bounds.merge(Rect2(point-Vector2(0.,secondary.get_ascent(small)),
        Vector2(alias_width,secondary.get_height(small))))
    _text(nickname,point,small,C.INK)

# One optical height for wide wordmarks and tall emblems, never stretched.
# Drawing commands do not keep the texture alive, so the card holds it.
var mark:Texture2D
var mark_bounds:=Rect2()
func _mark_rect()->Rect2:
    var pixels:=mark.get_size()
    var height:=minf(24. if pixels.x/pixels.y<5. else 19.,132.*pixels.y/pixels.x)
    var width:=height*pixels.x/pixels.y
    return Rect2(37.,35.5-height*.5,width,height)

func _draw()->void:
    var h:=size.y-(138. if expanded else 46.)
    var width:=size.x
    draw_texture_rect(upper,Rect2(0,0,width,142.),false)
    var fade_at:=h-258.
    draw_texture_rect(shade,Rect2(0,fade_at,width,h-fade_at),false)
    draw_rect(Rect2(0,h,width,size.y-h),C.BASE)
    var maker:=NAMES.maker(choice) if not zone else str(MAKE.get(choice,choice))
    var maker_width:=C.font(1).get_string_size(C.UI.text(maker),HORIZONTAL_ALIGNMENT_LEFT,-1,16).x
    mark=NAMES.maker_mark(choice) if not zone else null
    mark_bounds=_mark_rect() if mark!=null else Rect2()
    if mark!=null and display_left<=mark_bounds.end.x+27.+maker_width:
        mark=null
        mark_bounds=Rect2()
    if mark!=null:
        draw_texture_rect(mark,mark_bounds,false,C.INK)
        _text(maker,Vector2(mark_bounds.end.x+14.,41.),16,C.INK,1)
    elif display_left>94.+maker_width:
        draw_rect(Rect2(37.,33.,29.,3.),C.PALE)
        _text(maker,Vector2(81.,41.),16,C.INK,1)
    var title:=NAMES.STRAIT_TITLE if zone else NAMES.alias(choice,naming)
    if zone:
        _text(title,Vector2(33.,h-86.),55,C.INK,1)
        _text("福建   /   台湾   /   海峡诸岛",Vector2(37.,h-41.),19,C.MUTED,0)
    else:
        _title(NAMES.short_name(model),title,h)
    if zone:_plot(Vector2(width-302.,h-63.),254.,61.)
    if expanded:
        _text("机型",Vector2(32.,h+10.),15,C.MUTED,0)
        var help:=C.UI.text("拖动旋转     滚轮缩放     试舵  Q E  /  W S  /  A D")
        var begin:=maxf(112.,width-32.-C.font().get_string_size(help,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x)
        draw_string(C.font(),Vector2(begin,h+10.),help,HORIZONTAL_ALIGNMENT_LEFT,width-begin-12.,14,C.MUTED)
    _text("© OpenStreetMap contributors   /   ESA WorldCover 2021   /   Copernicus Sentinel-2",Vector2(33.,size.y-8.),12,C.MUTED,2)


const SHELF_PATH:="user://aircraft-strip.cfg"
var order:Array=[]
var concealed:Array=[]
var all_choices:Array=[]
var popup:PopupMenu
var focused_aircraft:=""
var select_model:Callable

func _build_strip(change:Callable)->void:
    select_model=change
    var cfg:=ConfigFile.new()
    all_choices=items.duplicate()
    if cfg.load(SHELF_PATH)==OK:
        for item in cfg.get_value("fleet","order",[]):
            if item in items and item not in order:order.append(item)
        for item in cfg.get_value("fleet","hidden",[]):
            if item in items and item not in concealed:concealed.append(item)
    for item in items:
        if item not in order:order.append(item)
    items=order.filter(func(item):return item not in concealed or item==model)
    var available:=maxf(105.,size.x-172.)
    var strip:=ScrollContainer.new()
    strip.name="AircraftStrip"
    strip.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    strip.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
    C.place(self,strip,32.,size.y-120.,available,95.)
    var rail:=Control.new()
    strip.add_child(rail)
    var space:=clampf(available/maxi(1,items.size()),105.,234.)
    rail.custom_minimum_size=Vector2(space*items.size(),95.)
    var highlighted:Button
    for k in (items.size() if expanded else 0):
        var key:String=items[k]
        var current:=key==model
        var x:=k*space
        var target:=C.button(rail,"",x,0.,space-5.,95.,change.bind(key),"selected" if current else "default","",18)
        target.alignment=HORIZONTAL_ALIGNMENT_LEFT
        target.name=key
        if current:highlighted=target
        target.tooltip_text=NAMES.full_name(key)+"    右键管理机型"
        target.gui_input.connect(_strip_input.bind(strip,key))
        var label:=NAMES.short_name(key)
        var stacked:=space<171.
        var max_width:=space-17. if stacked else space*.49-19.
        var px:=clampi(floori(18.*max_width/maxf(1.,C.font(1).get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x)),13,18)
        if C.font(1).get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>max_width:label=label.replace(" ","\n")
        var caption_label:=C.label(target,label,6. if stacked else 11.,3.,max_width,30. if stacked else 85.,px,C.INK,1)
        if stacked:caption_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        var outline:=preload("res://silhouette.gd").new()
        outline.model=key
        outline.mouse_filter=Control.MOUSE_FILTER_IGNORE
        outline.active=current
        if stacked:C.place(target,outline,8.,34.,space-21.,52.)
        else:C.place(target,outline,space*.49,10.,space*.45,75.)
        if current:C.divider(target,0.,91.,space-5.,4.,C.BLUE)
    if highlighted!=null:strip.ensure_control_visible.call_deferred(highlighted)
    var manage:=C.button(self,"管理",size.x-129.,size.y-71.,102.,41.,_edit_strip.bind(model),"dark","settings--adjust",15)
    manage.name="ManageFleet"
    manage.tooltip_text="置顶、排序、隐藏或恢复机型"
    popup=PopupMenu.new()
    add_child(popup)
    popup.id_pressed.connect(_reorder)

func _strip_input(event:InputEvent,strip:ScrollContainer,key:String)->void:
    if not event is InputEventMouseButton or not event.pressed:return
    if event.button_index==MOUSE_BUTTON_RIGHT:_edit_strip(key)
    elif event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
        strip.scroll_horizontal+=-116 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 116
    else:return
    accept_event()

func _edit_strip(key:String)->void:
    if not is_instance_valid(popup) or key not in items:return
    focused_aircraft=key
    popup.clear()
    popup.add_separator(NAMES.short_name(key))
    popup.add_item("移到最前",1)
    popup.add_item("向左移",2)
    popup.add_item("向右移",3)
    popup.add_item("从机型条隐藏",4)
    popup.set_item_disabled(popup.get_item_index(4),items.size()<2)
    popup.add_separator()
    for m in concealed:
        popup.add_item("显示  "+NAMES.short_name(m),10+order.find(m))
    popup.add_item("恢复默认顺序及全部机型",5)
    popup.reset_size()
    var p:=get_screen_position()+Vector2(size.x-popup.size.x-32.,size.y-126.-popup.size.y)
    popup.popup(Rect2i(Vector2i(p),popup.size))

func _reorder(action:int)->void:
    var key:=focused_aircraft
    var current:=model
    var n:=items.find(key)
    if n<0:return
    if action in [1,2,3]:
        var target:=0 if action==1 else clampi(n+(-1 if action==2 else 1),0,items.size()-1)
        var to:=order.find(items[target])
        order.erase(key)
        order.insert(to,key)
    elif action==4 and items.size()>1:
        if key not in concealed:concealed.append(key)
        if current==key:current=items[(n+1)%items.size()]
    elif action==5:
        order=all_choices.duplicate()
        concealed.clear()
    elif action>=10 and action-10<order.size():
        concealed.erase(order[action-10])
    var cfg:=ConfigFile.new()
    cfg.set_value("fleet","order",order)
    cfg.set_value("fleet","hidden",concealed)
    cfg.save(SHELF_PATH)
    select_model.call(current)
