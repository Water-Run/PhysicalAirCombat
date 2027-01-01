# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const ROUTER=preload("res://hardware.gd")
signal closed
var devices:ROUTER
var tab:=0
var left:=0.
var top:=0.
var table_width:=1297.
var axis_scale:=1.
var panel:Control
var scroller:ScrollContainer
var table:Control
var footer:Label
var target:=""
var waiting:Control
var meters:Dictionary={}
var chosen:=0
var old_scroll:=0
var show_until:=0

func open(control:ROUTER,_light:=false)->void:
    theme=C.theme()
    devices=control
    devices.suspended=true
    devices.release()
    devices.binding_seen.connect(_got_button)
    devices.axis_seen.connect(_got_axis)
    devices.changed.connect(_hotplug)
    mouse_filter=Control.MOUSE_FILTER_STOP
    resized.connect(_layout)
    _layout()

func _finish()->void:
    if not is_instance_valid(devices):return
    devices.detecting=false
    devices.enrolling=false
    devices.collecting=""
    devices.suspended=false
    devices.release()
    closed.emit()

func _hotplug(_added:bool,_label:String)->void:
    if visible and tab==1 and waiting==null:call_deferred("_layout")

func _tab(n:int)->void:
    old_scroll=0
    if scroller!=null:scroller.scroll_vertical=0
    tab=n
    _layout()

const FIND=preload("res://directory.gd")
const GROUPS:=["全部操作","操纵与配平","动力与机体","航电与挂载","视角与观察","辅助与系统"]
var filter_group:=0
var query_text:=""
var only_blank:=false
var matches:=0
static func _group(action:String)->int:
    if action.begins_with("camera") or action in ["shot_next","center","zoom_in","zoom_out","instrument","pan_head","mirrors","reset_mirror","cycle_target"]:return 4
    if action.contains("trim") or action.begins_with("reset_") or action in ["rudder_l","rudder_r","pitch_up","pitch_down","left","right","yaw_l","yaw_r","assist","overrule","augmentation","level","afcs_off","gyro","mouse_stick"]:return 1
    if action.begins_with("mode") or action in ["arm","store","store_station","default_weapon","trigger","cannon","radar","radar_off","irst","track","lock","unlock","chaff","flare","waypoint","home","jettison","jettison_tanks"]:return 3
    if action.begins_with("gear") or action.begins_with("flaps") or action.begins_with("idle") or action in ["increase","decrease","dry","wet","brake","runup","parking","engine1","engine2","power","start","stop","canopy","airbrake","eject","suppress1","suppress2","nav_lights","landing_lights","taxi_lights","panel_lights"]:return 2
    return 5

func _filter()->void:
    for child in table.get_children():
        table.remove_child(child)
        child.queue_free()
    _make_rows()
    scroller.scroll_vertical=0

func _layout()->void:
    if devices==null:return
    var width:=minf(1376.,size.x-48.)
    var height:=minf(814.,size.y-38.)
    left=(size.x-width)*.5
    top=(size.y-height)*.5
    table_width=width-79.
    axis_scale=table_width/1297.
    var search_width:=clampf(width-961.,243.,415.)
    var presets:=maxf(135.,minf(185.,(width-785.)*.5))
    if panel!=null:
        old_scroll=scroller.scroll_vertical
        panel.hide()
        panel.queue_free()
    meters.clear()
    panel=Control.new()
    C.full(self,panel)
    C.divider(panel,0,0,size.x,size.y,C.BASE)
    C.divider(panel,left,top,width,height,C.BASE)
    C.label(panel,"外设与按键",left+32,top+14,375,59,31,C.INK,1)
    C.button(panel,"按键绑定",left+333,top+11,168,60,_tab.bind(0),"nav" if tab==0 else "ghost","keyboard")
    C.button(panel,"轴与校准",left+502,top+11,168,60,_tab.bind(1),"nav" if tab==1 else "ghost","settings--adjust")
    C.button(panel,"",left+width-77.,top+10,62,58,_finish,"ghost","close").name="CloseBindings"
    C.divider(panel,left,top+71,width)
    if tab==0:
        var query:=LineEdit.new()
        query.name="BindingSearch"
        query.text=query_text
        query.clear_button_enabled=true
        query.placeholder_text="搜索动作、按键或设备"
        query.add_theme_stylebox_override("normal",C.rect(C.LAYER,12.,1,C.MUTED))
        query.text_changed.connect(func(v):query_text=v;_filter())
        C.place(panel,query,left+29.,top+89.,search_width,45.)
        C.field(panel,GROUPS,filter_group,left+37.+search_width,top+89.,215.,45.,func(i):filter_group=i;_filter())
        var blank:=C.button(panel,"仅未绑定",left+260.+search_width,top+89.,168.,45.,Callable(),"selected" if only_blank else "default","",16)
        blank.pressed.connect(func():
            only_blank=not only_blank
            C.skin(blank,"selected" if only_blank else "default")
            _filter())
        C.button(panel,"WASDQE 预设",left+width-2.*presets-44.,top+89,presets,45,_restore.bind(false),
            "active" if devices.selected_mode=="WASDQE" else "default","",17)
        C.button(panel,"WASD 预设",left+width-presets-36.,top+89,presets,45,_restore.bind(true),
            "active" if devices.selected_mode=="WASD" else "default","",17)
    else:
        C.label(panel,"选择动作，点击识别轴后移动对应手柄。",left+33,top+87,width-783.,47,17,C.MUTED)
        C.field(panel,ROUTER.AXIS_NAMES,chosen,left+width-742.,top+87.,280,47,func(n):chosen=n)
        C.button(panel,"识别轴",left+width-452.,top+87,193,47,_listen_axis,"primary","settings--adjust")
        C.button(panel,"重新扫描",left+width-250.,top+87,216,47,_refresh,"default","renew")
    C.divider(panel,left+29.,top+155,width-57.,46.,C.PANEL)
    if tab==0:
        for pair in [["动作",44.],["当前绑定",353.],["编辑",width-179.]]:
            C.label(panel,pair[0],left+pair[1],top+159,125,37,15,C.MUTED,1)
    else:
        for pair in [["物理轴",43],["响应",248],["分配",435],["死区",601],["曲线",728],["方向",864],["行程",993],["校准",1110]]:
            C.label(panel,pair[0],left+29.+(pair[1]-29.)*axis_scale,top+159,135.,37,15,C.MUTED,1)
    scroller=ScrollContainer.new()
    scroller.follow_focus=true
    scroller.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(panel,scroller,left+29,top+201,width-57.,height-286.)
    table=Control.new()
    table.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroller.add_child(table)
    if tab==0:_make_rows()
    else:_axes()
    C.divider(panel,left,top+height-81.,width)
    footer=C.label(panel,"",left+33,top+height-61.,width-288.,42,16,C.MUTED)
    C.button(panel,"完成",left+width-228.,top+height-80.,228,80,_finish,"primary","checkmark",20).name="FinishBindings"
    if old_scroll>0:scroller.set_deferred("scroll_vertical",old_scroll)

func _make_rows()->void:
    var y:=0.
    var group:=-1
    matches=0
    var actions:=ROUTER.ACTIONS.keys()
    actions.sort_custom(func(a,b):return _group(a)<_group(b) if _group(a)!=_group(b) else ROUTER.ACTIONS[a]<ROUTER.ACTIONS[b])
    for action in actions:
        var index:=_group(action)
        var keys:Array=devices.buttons.get(action,[])
        if filter_group!=0 and index!=filter_group:continue
        if only_blank and not keys.is_empty():continue
        var tags:=str(action)+" "+" ".join(keys)
        if FIND.score([action,GROUPS[index],ROUTER.ACTIONS[action],tags],query_text)<0:continue
        if group!=index:
            group=index
            C.divider(table,0.,y,table_width-1.,31.,C.TINT)
            C.label(table,GROUPS[index],16.,y,380.,31.,15,C.PALE,1)
            y+=32.
        matches+=1
        C.label(table,ROUTER.ACTIONS[action],16,y+4,300.,48.,17)
        var col:=322.
        var row:=y
        for v in devices.buttons.get(action,[]):
            var title:=ROUTER.caption(v)
            var width:=minf(332.,maxf(93.,C.font(2).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+64.))
            if col+width>table_width-177.:
                col=322.
                row+=49.
            var b:=C.button(table,title,col,row+7.,width,43.,_remove.bind(action,v),"default","close",16)
            b.add_theme_font_override("font",C.font(2))
            b.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            b.add_theme_constant_override("icon_max_width",14)
            b.tooltip_text="移除此绑定  "+title
            col+=width+6.
        C.button(table,"添加绑定",table_width-146.,y+6.,139.,43.,_listen_button.bind(action),"inline","",16)
        y=row+57.
        C.divider(table,0.,y,table_width-1.,1.,C.RULE)
    if matches==0:
        C.label(table,"没有匹配的操作。调整分类或输入其他按键名称。",16.,15.,790.,45.,18,C.MUTED)
        y+=72.
    table.custom_minimum_size=Vector2(table_width,y)

func _axes()->void:
    var y:=.0
    var order:=devices.axes.keys()
    for id in devices.raw:
        if not id in order:order.push_front(id)
    order.sort_custom(func(a,b):return int(devices.raw.has(a))>int(devices.raw.has(b)))
    for id in order:
        var active:bool=devices.raw.has(id)
        var title:=C.label(table,id,14,y+3,210.*axis_scale-14.,53.,15,C.INK if active else C.MUTED,2)
        title.tooltip_text=id
        title.mouse_filter=Control.MOUSE_FILTER_PASS
        C.divider(table,218.*axis_scale,y+25.,155.*axis_scale,8.,C.RULE)
        C.divider(table,295.*axis_scale,y+16.,1.,26.,C.MUTED)
        var bar:=C.divider(table,295.*axis_scale,y+19.,5.,21.,C.PALE if active else C.RULE)
        var raw:=C.divider(table,297.*axis_scale,y+32.,2.,9.,C.INK)
        meters[id]=[bar,raw]
        var b:Dictionary=devices.axes.get(id,{})
        var options:=["未分配"]+ROUTER.AXIS_NAMES
        var current:=ROUTER.CHANNELS.find(b.get("channel",""))+1
        var choice:=C.field(table,options,current,404.*axis_scale,y+7.,154.*axis_scale,44.,_set_axis.bind(id))
        choice.add_theme_font_size_override("font_size",14 if axis_scale<.96 else 15)
        if current>0:
            for pair in [["deadzone",567.,0.,.94],["curve",696.,-.99,.99],["output",954.,.06,1.]]:
                var spin:=SpinBox.new()
                spin.min_value=pair[2]
                spin.max_value=pair[3]
                spin.step=.01
                spin.value=float(b.get(pair[0],1.))
                spin.get_line_edit().add_theme_font_size_override("font_size",15)
                spin.value_changed.connect(_adjust.bind(id,pair[0]))
                C.place(table,spin,pair[1]*axis_scale,y+7.,117.*axis_scale,44.)
            C.button(table,"反向" if b.invert else "正向",822.*axis_scale,y+7.,118.*axis_scale,44.,_invert.bind(id),
                "active" if b.invert else "default","",16)
            var btn:=C.button(table,"校准",1080.*axis_scale,y+7.,101.*axis_scale,44.,_calibrate.bind(id),"default","",16)
            btn.disabled=not active
            C.button(table,"清除",1191.*axis_scale,y+7.,99.*axis_scale,44.,_set_axis.bind(0,id),"inline","",16)
        y+=59.
        C.divider(table,0.,y,table_width-2.,1.,C.RULE)
    table.custom_minimum_size=Vector2(table_width,y)

func _set_axis(index:int,id:String)->void:
    if index==0:
        devices.axes.erase(id)
    else:
        if not devices.axes.has(id):
            devices.axes[id]={"deadzone":.032,"curve":.1,"invert":false,"input":1.,"output":1.}
        devices.axes[id].channel=ROUTER.CHANNELS[index-1]
    devices.save()
    _layout()

func _adjust(value:float,id:String,what:String)->void:
    devices.axes[id][what]=value
    devices.save()

func _invert(id:String)->void:
    devices.axes[id].invert=not devices.axes[id].invert
    devices.save()
    _layout()

func _remove(action:String,key:String)->void:
    devices.unassign(action,key)
    _layout()

func _refresh()->void:
    devices.scan()
    _layout()

func _wait(title:String,help:String,accept:Callable=Callable())->void:
    if waiting!=null:
        waiting.hide()
        waiting.queue_free()
    waiting=Control.new()
    C.full(self,waiting)
    waiting.mouse_filter=Control.MOUSE_FILTER_STOP
    var x:=size.x*.5-324.
    var y:=size.y*.5-137.
    C.divider(waiting,0,0,size.x,size.y,Color("06090d8c"))
    C.divider(waiting,x,y,648,274,C.PANEL)
    C.label(waiting,title,x+27.,y+19.,596.,56.,24,C.INK,1)
    var hint:=C.label(waiting,help,x+27.,y+78.,570.,89.,17,C.MUTED)
    hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    C.button(waiting,"取消    Esc",x,y+211,324 if accept.is_valid() else 648,63.,_cancel,"secondary")
    if accept.is_valid():C.button(waiting,"确认",x+324.,y+211,324,63,accept,"primary","checkmark")

func _cancel()->void:
    devices.detecting=false
    devices.enrolling=false
    devices.collecting=""
    if waiting!=null:
        waiting.hide()
        waiting.queue_free()
        waiting=null

func _restore(wasd:bool)->void:
    _wait("应用预设","这会替换本模拟器当前的按键和轴设置。外部软件的配置不会变更。",
        func():devices.reset_profile(wasd);_cancel();_layout())

func _listen_button(action:String)->void:
    target=action
    _wait("添加绑定    /    "+ROUTER.ACTIONS[action],"Ctrl、Shift、Alt 请搭配主键。系统键保留。也可使用鼠标侧键、手柄或飞行外设。")
    devices.detecting=true

func _got_button(token:String)->void:
    if waiting==null:return
    var prior:String=devices.lookup.get(token,"")
    if not prior.is_empty() and prior!=target:
        var why:="这个按键已用于「%s」。确认后改为「%s」，原动作的其他绑定会保留。"%[
            ROUTER.ACTIONS[prior],ROUTER.ACTIONS[target]]
        _wait(ROUTER.caption(token),why,_confirm_button.bind(token))
    else:
        _confirm_button(token)

func _confirm_button(token:String)->void:
    devices.assign(target,token)
    _cancel()
    _layout()

func _listen_axis()->void:
    _wait("识别轴    /    "+ROUTER.AXIS_NAMES[chosen],"移动一个摇杆、油门或踏板。其他轴请保持静止。")
    devices.axis_baseline=devices.raw.duplicate()
    devices.enrolling=true

func _got_axis(id:String)->void:
    if waiting==null:return
    _wait("识别到  "+id,"分配给「%s」。保留此通道的其他控制轴。"%ROUTER.AXIS_NAMES[chosen],
        func():_cancel();_set_axis(chosen+1,id))

func _calibrate(id:String)->void:
    devices.calibrate(id)
    _wait("校准   "+id,"缓慢移到两个行程端点，再回到中立位置。油门和刹车以全行程校准，不使用中点。",
        func():
            var ok:=devices.finish_calibration()
            _cancel()
            _layout()
            footer.text="校准已保存" if ok else "行程不足或中点无效，已保留原校准"
            show_until=Time.get_ticks_msec()+3600)

func receive(event:InputEvent)->bool:
    if event is InputEventKey and ROUTER.system_key(event):return false
    if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
        if waiting!=null:_cancel()
        else:_finish()
        return true
    if devices.detecting and not (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT):
        return devices.handle(event)
    return false

func _process(_dt:float)->void:
    if not is_instance_valid(devices) or footer==null:return
    for id in meters:
        if not devices.raw.has(id):continue
        var data:Dictionary=devices.axes.get(id,{})
        var value:float=devices.raw[id]
        var out:=value
        if not data.is_empty():
            out=ROUTER.curve(value,data)
            if data.channel in ROUTER.FULL_TRAVEL:out=out*2.-1.
        meters[id][0].position.x=(293.+out*76.)*axis_scale
        meters[id][1].position.x=(295.+value*76.)*axis_scale
    if Time.get_ticks_msec()>show_until:
        var count:=devices.connected.size()
        var reported:="  /  ".join(devices.connected.values())
        footer.text=("%d 个动作     ·     "%matches if tab==0 else "")+"已连接 %d 台独立飞行外设     %s"%[count,reported] if count else "未检测到独立飞行外设。可先编辑绑定，插入设备后重新扫描。"
