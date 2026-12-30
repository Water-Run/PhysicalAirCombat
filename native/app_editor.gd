# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const GAUGE=preload("res://flight_gauge.gd")
const SPEC=preload("res://app_catalog.gd")
const DEVICES=preload("res://hardware.gd")
signal finished
var manager:Control
var rail:Control
var left:=true
var selected:=""
var drag:=""
var at:=Vector2.ZERO
var bind_to:=""
var waiting:=""
var help:Label
var tab:=0
var scroll:=0
var rename:LineEdit

func setup(provider:Control)->void:
    manager=provider
    name="PanelEditor"
    resized.connect(refresh)
    refresh()

func _finish()->void:
    if not is_instance_valid(manager):return
    _rename()
    finished.emit()

func _rename()->void:
    if not is_instance_valid(rename) or int(rename.get_meta("panel",-1))!=manager.active:return
    var title:=rename.text.strip_edges().left(16)
    if title!="":
        if manager.titles[manager.active]!=title:manager.request({"title":title})

func _change(tab_:int)->void:
    _rename()
    tab=tab_
    scroll=0
    refresh()

func refresh()->void:
    if not is_instance_valid(manager):return
    if is_instance_valid(rail):
        var list=rail.get_node_or_null("Scroll")
        if list!=null and int(rail.get_meta("tab"))==tab:scroll=list.scroll_vertical
        remove_child(rail)
        rail.queue_free()
    var w:=384.
    var h:=size.y-44.
    var x:=19. if left else size.x-w-19.
    rail=Control.new()
    rail.set_meta("tab",tab)
    C.place(self,rail,x,22.,w,h)
    C.divider(rail,0.,0.,w,h,C.FLOATING)
    C.divider(rail,0.,0.,w,3.,C.BLUE)
    C.label(rail,"飞行小程序",18.,11.,190.,41.,22,C.INK,1)
    C.button(rail,"换边",w-118.,9.,102.,40.,func():left=not left;refresh(),"dark","renew",15)
    var titles:=[]
    for i in manager.titles.size():titles.append("%d    %s"%[i,manager.titles[i]])
    var pick:=C.field(rail,titles,manager.active,17.,62.,170.,43.,func(i):_rename();manager.activate(i))
    pick.name="PanelNumber"
    rename=LineEdit.new()
    rename.max_length=16
    rename.text=manager.titles[manager.active]
    rename.set_meta("panel",manager.active)
    rename.tooltip_text="面板名称"
    rename.text_submitted.connect(func(_v):_rename();refresh())
    rename.focus_exited.connect(_rename)
    C.place(rail,rename,195.,62.,171.,43.)
    for i in 2:
        C.button(rail,["小程序","快捷键"][i],17.+i*175.,116.,173.,42.,_change.bind(i),
            "selected" if tab==i else "dark",["grid","keyboard"][i],16)
    help=C.label(rail,"拖动面板内的小程序，滚轮缩放。可切换编辑栏位置。" if not tab else "点按右侧键位重新绑定。Esc 取消录入。",18.,166.,346.,52.,15,C.MUTED)
    help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    var scroller:=ScrollContainer.new()
    scroller.name="Scroll"
    scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(rail,scroller,16.,229.,w-25.,h-286.)
    var table:=Control.new()
    table.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroller.add_child(table)
    var y:=0.
    var entries:Array=SPEC.ITEMS.keys()
    if tab:entries.append_array(SPEC.COMMANDS.keys())
    if not tab:
        var sets:=GAUGE.SETS.keys()
        var menu:=C.field(table,["套用仪表组合"]+GAUGE.SETS.values(),0,0.,0.,336.,36.,
            func(i):
                if i>0:manager.request({"preset":sets[i-1]}))
        menu.name="GaugePreset"
        y=42.
    for key in entries:
        var enabled:bool=manager.enabled(key) if key in SPEC.ITEMS else false
        var row:Button
        var item:Button
        if not tab:
            row=C.button(table,SPEC.ITEMS[key][0],0.,y,222.,36.,_focus.bind(key),
                "selected" if selected==key else "dark",SPEC.ITEMS[key][2],15)
            item=C.button(table,"移除" if enabled else "添加",225.,y,111.,36.,_toggle.bind(key),
                "secondary" if enabled else "primary","close" if enabled else "arrow--right",15)
        else:
            var keys:Array=manager.inputs.buttons.get(key,[])
            var shown:=DEVICES.caption(str(keys[0])) if not keys.is_empty() else "未绑定"
            row=C.button(table,DEVICES.ACTIONS[key],0.,y,177.,36.,_begin.bind(key),"dark","",15)
            item=C.button(table,shown,180.,y,156.,36.,_begin.bind(key),"selected" if bind_to==key else "default","",15)
            item.tooltip_text=" / ".join(keys)
        row.alignment=HORIZONTAL_ALIGNMENT_LEFT
        item.name="Action_"+key
        y+=40.
        if not tab and selected==key:
            y=_options(table,key,y)
    table.custom_minimum_size.y=y
    scroller.set_deferred("scroll_vertical",scroll)
    C.button(rail,"重置本面板",0.,h-51.,170.,51.,func():selected="";manager.reset_active(),"secondary","renew",16)
    C.button(rail,"完成",172.,h-51.,w-172.,51.,_finish,"primary","checkmark",17)
    queue_redraw()

func _options(table:Control,key:String,y:float)->float:
    var item:Dictionary=manager.panels[manager.active].items[key]
    var fields:=[["condition","显示条件",GAUGE.WHEN]]
    if key in GAUGE.KEYS:
        var units:={}
        for unit in GAUGE.units_for(item.source):units[unit]=GAUGE.UNITS[unit]
        fields=[["source","数据",GAUGE.SOURCES],["unit","单位",units],["style","样式",GAUGE.STYLES]]
        if item.style in ["digital","dial"]:fields.append(["form","外形",GAUGE.FORMS])
        fields.append(["condition","显示条件",GAUGE.WHEN])
        if item.style=="cluster":
            fields.append(["second","左下",GAUGE.SOURCES])
            fields.append(["third","右下",GAUGE.SOURCES])
    for i in fields.size():
        var field:Array=fields[i]
        var x:=float(i%2)*170.
        var top:=y+floorf(i*.5)*62.
        C.label(table,field[1],x+3.,top,160.,21.,13,C.MUTED)
        var options:Dictionary=field[2]
        var keys:=options.keys()
        var button:=C.field(table,options.values(),keys.find(item[field[0]]),x,top+21.,166.,35.,
            _configure.bind(key,field[0],keys))
        button.name="Meter_"+str(field[0])
        button.disabled=keys.size()<2
    return y+ceilf(fields.size()*.5)*62.+6.

func _configure(index:int,key:String,prop:String,keys:Array)->void:
    if index<0 or index>=keys.size():return
    var patch:={"item":key}
    patch[prop]=keys[index]
    manager.request(patch)

func _focus(key:String)->void:
    selected=key
    if not manager.enabled(key):manager.toggle(key)
    else:refresh()

func _toggle(key:String)->void:
    selected="" if manager.enabled(key) else key
    manager.toggle(key)

func _begin(key:String)->void:
    bind_to=key
    waiting=""
    refresh()
    help.text="输入新按键    "+DEVICES.ACTIONS[key]+"    ·    Delete 清除键盘绑定"

func _bind(e:InputEventKey)->void:
    if e.keycode==KEY_ESCAPE:
        bind_to=""
        refresh()
        return
    var key:=DEVICES._sample_key(e)
    if key.is_empty():return
    if e.keycode==KEY_QUOTELEFT or not DEVICES.bindable(key):
        help.text="系统或控制台保留键，请换一个按键。"
        return
    var prior:String=manager.inputs.lookup.get(key,"")
    if e.keycode!=KEY_DELETE and prior!="" and prior!=bind_to and waiting!=key:
        waiting=key
        help.text=key+" 已绑定「"+DEVICES.ACTIONS[prior]+"」。再按一次确认改绑。"
        return
    var inputs=manager.inputs
    var keep:Array=[]
    for prior_key in inputs.buttons.get(bind_to,[]):
        if ":" in prior_key or prior_key.begins_with("Mouse"):keep.append(prior_key)
    if e.keycode!=KEY_DELETE:
        for group in inputs.buttons.values():group.erase(key)
        keep.push_front(key)
    inputs.buttons[bind_to]=keep
    inputs.release()
    inputs.save()
    bind_to=""
    waiting=""
    refresh()

func receive(e:InputEvent)->bool:
    if e is InputEventKey:
        if bind_to!="":
            if e.pressed and not e.echo:_bind(e)
            return true
        if e.keycode==KEY_ESCAPE and e.pressed:
            _finish()
            return true
        if is_instance_valid(rename) and rename.has_focus():return false
        return true
    if not e is InputEventMouse:return false
    if e is InputEventMouseButton and not e.pressed:
        drag=""
        return false
    if drag!="" and e is InputEventMouseMotion:
        manager.move(drag,e.position-at)
        queue_redraw()
        return true
    if rail.get_global_rect().has_point(e.position):return false
    var keys:Array=manager.applets.keys()
    keys.reverse()
    for key in keys:
        var node:Control=manager.applets[key]
        if not node.visible or not node.get_global_rect().has_point(e.position):continue
        if e is InputEventMouseButton and e.pressed:
            selected=key
            if e.button_index==MOUSE_BUTTON_LEFT:
                drag=key
                at=e.position-node.position
            if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
                var scale_:float=manager.panels[manager.active].items[key].scale
                manager.resize_widget(key,scale_+(.065 if e.button_index==MOUSE_BUTTON_WHEEL_UP else -.065))
            queue_redraw()
        return true
    return false

func _draw()->void:
    if not is_instance_valid(manager):return
    for key in manager.applets:
        var item:Control=manager.applets[key]
        if not item.visible:continue
        var bounds:=Rect2(item.position,item.size*item.scale).grow(4.)
        draw_rect(bounds,C.PALE if key==selected else Color(C.MUTED,.67),false,2.)
