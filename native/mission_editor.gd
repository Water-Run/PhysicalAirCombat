# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Local task sheet. The picker, diagram, launch and saved copy all use
## one roster. Opening or discarding it never changes the ordinary plan.
const C=preload("res://carbon.gd")
const M=preload("res://mission_roster.gd")
const FIT=preload("res://loadout.gd")
const N=preload("res://designations.gd")
const G=preload("res://airfield_guide.gd")
const INV=preload("res://aircraft_inventory.gd")
const GEO=preload("res://geo.gd")
const START=preload("res://start_map.gd")
const ZONES=preload("res://ephemeris.gd")
static var WEATHER:Array=preload("res://weather_kinds.gd").NAMES
const FITS:=["标准制空","近距制空","对地挂载","无外挂"]
const DIMS:=["向右  m","向后  m","高差  m","真空速  m/s"]
signal launch(plan:Dictionary)
var source:Control
var plan:Dictionary
var body:Control
var chart:Control
var roster:ScrollContainer
var slots:Array=[]
var selected:=0
var save_index:=0
var save_label:LineEdit
var tab:=0
var draft_title:=""
var brief:Label
var line:Label
var alert:Label
var primary:Button
var zoom_team:=-1
var preview:Array=[]
var panel:Control
var station_scroll:=0
var busy:=false
var update_delay:=-1.
var redraw_pending:=false
var roster_y:=0
var dirty:=false
var restore_confirm:=""
var selected_button:Button
var points:Array[Vector2]=[]

func open(host:Control)->void:
    source=host
    name="MissionEditor"
    mouse_filter=Control.MOUSE_FILTER_STOP
    plan=M.from_plan(host.config,host.catalog,host.charts)
    slots=M.slots()
    for i in slots.size():
        if slots[i].plan.is_empty():
            save_index=i
            break
    _build()
    resized.connect(_resize)

func _resize()->void:
    if not redraw_pending and is_instance_valid(source) and is_inside_tree():
        redraw_pending=true
        _build.call_deferred()

func _process(delta:float)->void:
    if update_delay<0.:return
    update_delay-=delta
    if update_delay<=0.:
        update_delay=-1.
        _review()

func _input(e:InputEvent)->void:
    if not is_visible_in_tree() or get_node_or_null("StartPointMap")!=null:return
    if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_ESCAPE:
        get_viewport().set_input_as_handled()
        _leave()

func _leave()->void:
    if dirty and not _confirm("close","更改尚未保存。再点返回可放弃当前修改。"):return
    hide()
    queue_free()

func _confirm(key:String,text:String)->bool:
    if restore_confirm==key:
        restore_confirm=""
        return true
    restore_confirm=key
    _note(text,true)
    return false

func _note(text:String,bad:=false)->void:
    alert.text=text
    alert.tooltip_text=text
    alert.add_theme_color_override("font_color",C.DANGER if bad else C.PALE)

func _build()->void:
    redraw_pending=false
    if not is_inside_tree() or is_queued_for_deletion():return
    if is_instance_valid(body):
        if is_instance_valid(roster):roster_y=roster.scroll_vertical
        remove_child(body)
        body.queue_free()
    body=Control.new()
    C.full(self,body)
    C.divider(body,0.,0.,size.x,size.y,C.PANEL)
    var pad:=clampf(floorf(size.x*.024),21.,44.)
    var sidebar:=clampf(roundf(size.x*.232),264.,392.)
    var bottom:=size.y-76.
    C.divider(body,0.,0.,size.x,78.,C.BASE)
    C.button(body,"任务库",pad,16.,126.,45.,_leave,"ghost","arrow--left",16).name="Back"
    C.label(body,"多机任务",pad+149.,8.,192.,59.,29,C.INK,1)
    var slotwidth:=clampf(size.x*.166,155.,266.)
    var namewidth:=clampf(size.x*.164,145.,276.)
    var sx:=size.x-pad-slotwidth-namewidth-216.
    save_label=LineEdit.new()
    save_label.name="MissionTitle"
    save_label.max_length=28
    save_label.placeholder_text="任务名称"
    save_label.text=draft_title
    C.place(body,save_label,sx,17.,namewidth,44.)
    save_label.text_changed.connect(func(v):draft_title=v;_change(false))
    var captions:=[]
    for i in slots.size():
        captions.append("%02d   %s"%[i+1,"空位" if slots[i].plan.is_empty() else slots[i].title])
    var selector:=C.field(body,captions,save_index,sx+namewidth+9.,17.,slotwidth,44.,_select_slot)
    selector.name="MissionSlots"
    C.fit_choice(selector,16)
    var use:=C.button(body,"读取",size.x-pad-198.,17.,94.,44.,_restore_slot,"secondary","",16)
    use.name="ReadSlot"
    use.disabled=slots[save_index].plan.is_empty()
    C.button(body,"保存",size.x-pad-96.,17.,96.,44.,_save_slot,"default","save",16).name="WriteSlot"
    C.divider(body,0.,78.,sidebar,bottom-78.,C.BASE)
    C.label(body,"飞机   %d / 8"%plan.participants.size(),pad,88.,sidebar-pad-141.,46.,19,C.INK,1)
    var add:=C.button(body,"添加",sidebar-116.,90.,98.,42.,_add_member,"secondary","add",16)
    add.name="AddAircraft"
    add.disabled=plan.participants.size()>=M.LIMIT
    roster=ScrollContainer.new()
    roster.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(body,roster,0.,146.,sidebar,bottom-214.)
    var list:=VBoxContainer.new()
    list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation",2)
    roster.add_child(list)
    var grouped:=range(plan.participants.size())
    grouped.sort_custom(func(a,b):
        if plan.participants[a].team==plan.participants[b].team:return a<b
        return plan.participants[a].team<plan.participants[b].team)
    for i in grouped:
        var row:Dictionary=plan.participants[i]
        var b:=C.button(list,"",0.,0.,sidebar-15.,68.,_select.bind(i),"selected" if i==selected else "ghost","",16)
        b.name="Member"+str(i)
        if i==selected:selected_button=b
        b.custom_minimum_size.y=68.
        var strip:=C.divider(b,0.,0.,4.,68.,_ink(row.team))
        strip.mouse_filter=Control.MOUSE_FILTER_IGNORE
        C.label(b,_badge(i),pad,3.,54.,34.,17,_ink(row.team),2)
        var n:=C.label(b,N.short_name(row.aircraft),pad+55.,3.,sidebar-pad-81.,34.,18,C.INK,1)
        n.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        b.tooltip_text=N.full_name(row.aircraft)
        var person:="玩家" if row.control==0 else "AI"
        var label:String="自定" if _custom(row) else FITS[row.loadout]
        if source.charts[row.aircraft].get("navigation_only",false):label="无外挂"
        C.label(b,"%s     %s     %.1f%%"%[person,label,row.fuel*100.],pad,32.,sidebar-pad-17.,28.,14,C.MUTED).name="MemberFit"
    roster.set_deferred("scroll_vertical",roster_y)
    roster.ensure_control_visible.call_deferred(selected_button)
    var tools_w:=(sidebar-pad-26.)*.5
    var copy_button:=C.button(body,"复制",pad,bottom-55.,tools_w,40.,_duplicate_member,"default","copy",15)
    copy_button.name="DuplicateAircraft"
    copy_button.disabled=plan.participants.size()>=M.LIMIT
    var remove:=C.button(body,"移除",pad+tools_w+7.,bottom-55.,tools_w-1.,40.,_remove_member,"ghost","trash-can",15)
    remove.name="RemoveAircraft"
    remove.disabled=selected==0 or plan.participants.size()<=2
    if selected==0:remove.tooltip_text="第一席是任务基准，可直接更换机型"
    C.divider(body,sidebar-1.,78.,1.,bottom-78.,C.RULE)
    var x:=sidebar+pad
    var w:=size.x-x-pad
    var left:=floorf(w*.55)
    var right:=w-left-26.
    var xx:=x+left+26.
    var gap:=11.
    var airportw:=maxf(220.,w*.346)
    var fieldw:=maxf(141.,w*.202)
    var gapw:=w-airportw-fieldw-gap*3.
    var timew:=floorf(gapw*.473)
    var weatherw:=gapw-timew
    var a0:=x+fieldw+gap
    var a1:=a0+airportw+gap
    var a2:=a1+weatherw+gap
    C.label(body,"任务",x,89.,fieldw,26.,14,C.MUTED)
    C.label(body,"起始位置",a0,89.,airportw,26.,14,C.MUTED)
    C.label(body,"天气",a1,89.,weatherw,26.,14,C.MUTED)
    C.label(body,"当地时间",a2,89.,timew,26.,14,C.MUTED)
    var mode:=C.field(body,M.PRESETS,M.MODES.find(plan.scenario),x,118.,fieldw,42.,_mode)
    mode.name="TaskMode"
    C.fit_choice(mode,16)
    var allow:bool=plan.scenario in M.MODES
    var locations:=[]
    for r in source.fields:locations.append("%s   %s / %s"%[G.field_name(r,true),r.id,r.end])
    if plan.has("airStart"):locations.append("自选起点")
    var airport:=C.field(body,locations,locations.size()-1 if plan.has("airStart") else plan.runway,a0,118.,airportw-(69. if allow else 0.),42.,_runway)
    airport.name="ReferenceRunway"
    C.fit_choice(airport,16)
    if allow:C.button(body,"地图",a0+airportw-64.,118.,64.,42.,_pick_point,"secondary","",15).name="SetMap"
    C.field(body,WEATHER,plan.weather,a1,118.,weatherw,42.,_weather).name="Weather"
    var clock:=LineEdit.new()
    clock.name="Hour"
    clock.alignment=HORIZONTAL_ALIGNMENT_CENTER
    clock.max_length=8
    clock.add_theme_font_override("font",C.font(2))
    clock.add_theme_font_size_override("font_size",16)
    clock.text=preload("res://flight_history.gd").stamp(ZONES.wall_seconds(plan.hour,source.fields[plan.runway]))
    C.place(body,clock,a2,118.,timew,42.)
    clock.text_submitted.connect(func(_v):clock.release_focus())
    clock.focus_exited.connect(_set_clock.bind(clock))
    C.divider(body,x,180.,w,1.,C.RULE)
    var title:=C.label(body,_badge(selected)+"    "+N.title(plan.participants[selected].aircraft),x,190.,left-18.,40.,22,C.INK,1)
    title.name="CurrentMember"
    title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    var pp:=plan.participants[selected] as Dictionary
    var crew:="全 AI 观战" if M.is_observer(plan) else "玩家驾驶"
    var pilot:=C.button(body,crew,xx+right-139.,191.,139.,38.,_swap_control,"secondary","pilot",15)
    pilot.name="ControlSource"
    pilot.tooltip_text="切到玩家驾驶" if M.is_observer(plan) else "切到全 AI 观战"
    var a_count:=_a_count()
    var group:="%d 架编队"%a_count if a_count==plan.participants.size() else "A  %d     /     B  %d"%[a_count,plan.participants.size()-a_count]
    C.label(body,group,xx,185.,right-144.,49.,17,C.PALE,1)
    var band:=left*.40
    var opts:=_available(selected)
    var aircraft:=C.field(body,opts.map(N.short_name),opts.find(pp.aircraft),x,238.,left-band-gap,43.,_model.bind(opts))
    aircraft.name="Aircraft"
    C.fit_choice(aircraft,17)
    var team:=C.field(body,["A 队","B 队"],pp.team,x+left-band,238.,band,43.,_team)
    team.disabled=selected==0 or plan.scenario==4
    team.name="Team"
    var tabs:=["挂载与燃油","起始状态"]
    for i in 2:
        var key:=C.button(body,tabs[i],x+i*floorf(left*.5),295.,floorf(left*.5)-2.,39.,_tab.bind(i),"selected" if i==tab else "ghost","",16)
        key.name=["Load","Placement"][i]
    var scroll:=ScrollContainer.new()
    scroll.name="Details"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(body,scroll,x,340.,left,bottom-354.)
    panel=Control.new()
    panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(panel)
    if tab==0:_loads(pp,left-17.)
    else:_positions(pp,left-17.)
    scroll.set_deferred("scroll_vertical",station_scroll)
    chart=Control.new()
    C.place(body,chart,xx,238.,right,maxf(136.,bottom-330.))
    chart.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    chart.draw.connect(_diagram)
    chart.gui_input.connect(_diagram_input)
    if plan.scenario==4:zoom_team=-1
    else:
        for k in 3:
            var labels:=["全局","A 队","B 队"]
            var zoom:=C.button(chart,labels[k],9.+63.*k,9.,61.,32.,_zoom.bind(k-1),"selected" if zoom_team==k-1 else "default","",14)
            zoom.name="Zoom"+str(k)
    brief=C.label(body,"",xx,chart.position.y+chart.size.y+6.,right,35.,15,C.PALE,1)
    line=C.label(body,"",xx,chart.position.y+chart.size.y+37.,right,43.,14,C.MUTED)
    line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    C.divider(body,0.,bottom,size.x,76.,C.BASE)
    C.divider(body,0.,bottom,size.x,1.,C.RULE)
    alert=C.label(body,"",pad,bottom+9.,size.x-340.-pad,57.,16,C.MUTED)
    alert.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    primary=C.button(body,"开始观战" if M.is_observer(plan) else "加入飞行",size.x-286.,bottom,286.,76.,_launch,"primary","arrow--right",22)
    primary.name="Begin"
    primary.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    _review()

func _spin(parent:Control,id:String,x:float,y:float,w:float,lo:float,hi:float,step:float,value:float,callback:Callable)->SpinBox:
    var box:=SpinBox.new()
    box.name=id
    box.min_value=lo
    box.max_value=hi
    box.step=step
    box.value=value
    box.update_on_text_changed=false
    box.get_line_edit().select_all_on_focus=true
    box.get_line_edit().add_theme_font_size_override("font_size",16)
    C.place(parent,box,x,y,w,42.)
    box.value_changed.connect(callback)
    return box

func _available(index:int)->Array:
    var pool:=M.aircraft_set(plan.scenario,source.catalog,source.charts)
    if index==0 and not M.is_observer(plan):
        pool=pool.filter(func(id):return id in source.aircraft_options)
    return pool

func _ink(team:int)->Color:
    return C.PALE if team==0 else (Color("a34056") if C.LIGHT else Color("ff9c9a"))

func _badge(index:int)->String:
    var side:int=plan.participants[index].team
    var pos:=1
    for i in index:
        if plan.participants[i].team==side:pos+=1
    return ("A" if side==0 else "B")+"%02d"%pos

func _a_count()->int:
    return plan.participants.filter(func(p):return p.team==0).size()

static func _custom(p:Dictionary)->bool:
    return p.has("stations") or p.get("centerTank",0)>0 or p.has("wingTanks")

func _loads(p:Dictionary,w:float)->void:
    var half:=floorf((w-12.)*.5)
    var data:Dictionary=source._stores_for(p)
    var config:=N.fit_names(p.aircraft,FITS)+["逐挂点"]
    C.label(panel,"挂载方案",0.,9.,half,27.,14,C.MUTED)
    C.label(panel,"内油  %",half+12.,9.,half,27.,14,C.MUTED)
    var preset:=C.field(panel,config,4 if _custom(p) else p.loadout,0.,39.,half,42.,_fit)
    C.fit_choice(preset,16)
    preset.name="Preset"
    _spin(panel,"Fuel",half+12.,39.,half,0.,100.,.5,p.fuel*100.,_fuel)
    var y:=96.
    if data.is_empty() or source.charts[p.aircraft].get("navigation_only",false):
        preset.clear()
        preset.add_item("无外挂")
        preset.select(0)
        preset.disabled=true
        C.label(panel,"当前机型不使用外挂。",0.,y,w,40.,16,C.MUTED)
        panel.custom_minimum_size.y=y+52.
        return
    var total:=FIT.summary(data)
    if total.tanks:
        C.label(panel,"外油  %",0.,y,half-6.,34.,14,C.MUTED)
        _spin(panel,"ExternalFuel",half+12.,y,half,0.,100.,.5,data.externalFuel*100.,_external)
        y+=51.
    var detail:=C.label(panel,"",0.,y,w,29.,15,C.PALE,1)
    detail.name="LoadTotals"
    _mass(data)
    y+=36.
    var col:=0
    for i in data.options.size():
        var options:Array=data.options[i]
        if options.size()<=1:continue
        var x:=col*(half+12.)
        var place:=INV.role_name(p.aircraft,i)
        if p.aircraft=="MiG-29A":
            if i%2==1:continue
            place="挂点 %02d + %02d"%[i+1,i+2]
        C.label(panel,place,x,y,half,23.,14,C.MUTED)
        _stores("Station"+str(i),options,data.stations[i],x,y+26.,half,_station.bind(i))
        col=1-col
        if col==0:y+=75.
    if col:y+=75.
    if data.centerOptions.size()>1:
        C.label(panel,"机腹油箱",0.,y,half,23.,14,C.MUTED)
        _stores("CenterTank",data.centerOptions,data.centerTank,0.,y+26.,half,_tank.bind(-1))
        y+=75.
    if data.wingOptions.size()>1:
        for side in 2:
            var x:=side*(half+12.)
            C.label(panel,"左翼油箱" if side==0 else "右翼油箱",x,y,half,23.,14,C.MUTED)
            _stores("WingTank"+str(side),data.wingOptions,data.wingTanks[side],x,y+26.,half,_tank.bind(side))
        y+=75.
    y=FIT.belt_fields(panel,data,0.,y,w,func(kind,slot):
        _apply_fit(FIT.with_belt(plan.participants[selected],data,kind,slot)))
    panel.custom_minimum_size.y=y+6.

func _mass(data:Dictionary)->void:
    if data.is_empty() or not is_instance_valid(panel) or not panel.has_node("LoadTotals"):return
    var total:=FIT.summary(data)
    var label:Label=panel.get_node("LoadTotals")
    label.text="外挂 %.1f kg"%total.total
    if total.tanks:label.text+="    ·    外油 %.1f kg"%total.fuel

func _stores(id:String,options:Array,current:int,x:float,y:float,w:float,callback:Callable)->void:
    var list:=[]
    for which in options:
        list.append("空挂点" if which==0 else N.store_title(which,true))
    var f:=C.field(panel,list,options.find(current),x,y,w,39.,func(i):callback.call(options[i]))
    f.name=id
    for i in list.size():f.set_item_metadata(i,options[i])
    C.fit_choice(f,15)
    f.tooltip_text=f.get_item_text(f.selected)

func _positions(p:Dictionary,w:float)->void:
    var n:=0
    var lead:=true
    for i in selected:
        if plan.participants[i].team==p.team:
            n+=1
            lead=false
    var title:="长机相对本队起点偏移" if lead else "僚机相对本队长机偏移"
    C.label(panel,title,0.,8.,w,29.,16,C.PALE,1)
    var y:=48.
    for i in M.POSITIONS.size():
        var key:String=M.POSITIONS[i]
        var manual:=p.has(key)
        var width:=clampf(w*.37,109.,188.)
        C.label(panel,DIMS[i],0.,y,w-width-102.,42.,15,C.MUTED)
        var sign_:=1 if n%2==1 else -1
        var value:float=p.get(key,[sign_*145.*((n+1)/2),154.*((n+1)/2),sign_*9.*((n+1)/2),170.][i])
        var field:=_spin(panel,key,w-width-95.,y,width,M.RANGES[i][0],M.RANGES[i][1],1.,value,_offset.bind(key))
        field.editable=manual
        field.modulate.a=1. if manual else .54
        var toggle:=C.button(panel,"手动" if manual else "自动",w-89.,y,89.,42.,_edit_axis.bind(key),"selected" if manual else "default","",15)
        toggle.name="Axis"+key
        toggle.tooltip_text="切换为场景默认值" if manual else "自定义这一项"
        y+=51.
    var help:=C.label(panel,"负值表示向左、向前或向下。自动跟随任务的默认队形。",0.,y,w,51.,15,C.MUTED)
    help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    panel.custom_minimum_size.y=y+58.

func _review()->bool:
    var error:=M.check(plan,source.catalog,source.aircraft_options,source.charts,source.fields.size())
    preview=[]
    if error.is_empty():
        var packet:Variant=JSON.parse_string(source.runtime.exchange(JSON.stringify({
            "op":"departure","config":M.request(plan),"includeParticipants":true},"",false,true)))
        if packet is Dictionary and packet.get("ok",false) and packet.get("allowed",false):
            preview=packet.get("participantStarts",[])
            if preview.size()!=plan.participants.size():error="缺少编队起点"
        else:
            error=M.message(str(packet.get("error","clearance")) if packet is Dictionary else "")
    chart.queue_redraw()
    primary.disabled=not error.is_empty() or busy
    var ref:Dictionary=source.fields[plan.runway]
    if error.is_empty():
        var sample:Dictionary=preview[selected]
        var name_:String="地图选点" if plan.has("airStart") else G.field_name(ref,true)
        brief.text="%03d°    %.0f m    %.0f m/s"%[int(sample.heading)%360,sample.position[2],sample.speed]
        line.text="%s    ·    海拔   /   真空速"%name_
        line.tooltip_text="%.5f° N     %.5f° E"%[sample.position[0],sample.position[1]]
        if tab==1:
            for i in M.POSITIONS.size():
                var key:String=M.POSITIONS[i]
                if not panel.has_node(key) or plan.participants[selected].has(key):continue
                var axis:SpinBox=panel.get_node(key)
                if i==3:axis.set_value_no_signal(sample.speed)
        if restore_confirm.is_empty():
            _note("全 AI 观战    ·    可随时切换跟随的飞机" if M.is_observer(plan) else "你将驾驶 A01    ·    其他飞机由 AI 控制")
    else:
        brief.text="请调整编组"
        line.text=error
        _note(error,true)
    return error.is_empty()

func _zoom(team:int)->void:
    zoom_team=team
    for i in 3:
        C.skin(chart.get_node("Zoom"+str(i)),"selected" if zoom_team==i-1 else "default")
    chart.queue_redraw()

func _diagram()->void:
    if not is_instance_valid(chart):return
    var area:=chart.size
    chart.draw_rect(Rect2(Vector2.ZERO,area),C.CANVAS)
    points.clear()
    for i in range(0,int(area.x),40):chart.draw_line(Vector2(i,0.),Vector2(i,area.y),C.GRID)
    for i in range(0,int(area.y),40):chart.draw_line(Vector2(0.,i),Vector2(area.x,i),C.GRID)
    if preview.size()!=plan.participants.size():return
    var origin:=GEO.new()
    origin.set_origin(preview[0].position)
    var bounds:=Rect2()
    var dims:=Vector2(maxf(90.,area.x-128.),maxf(35.,area.y-149.))
    var shown:=[]
    for i in preview.size():
        var p:Array=preview[i].position
        var local:=Vector2((p[1]-origin.lon)*origin.east_scale,(origin.lat-p[0])*origin.north_scale)
        if plan.participants[i].team==zoom_team or zoom_team<0:
            bounds=Rect2(local,Vector2.ZERO) if shown.is_empty() else bounds.expand(local)
            shown.append(i)
        points.append(local if i in shown else Vector2(-10000.,-10000.))
    if shown.is_empty():return
    var scale_:float=minf(dims.x/maxf(bounds.size.x,150.),dims.y/maxf(bounds.size.y,150.))
    var center:=area*.5+Vector2(0.,10.)
    var used:Array[Rect2]=[]
    for i in shown:points[i]=center+(points[i]-bounds.get_center())*scale_
    for i in shown:
        var k:=int(preview[i].leader)
        if k<0 or k not in shown:continue
        chart.draw_dashed_line(points[k],points[i],Color(_ink(plan.participants[i].team),.45),1.,5.)
    var order:=shown.duplicate()
    if selected in order:
        order.erase(selected)
        order.push_front(selected)
    var room:=Rect2(3.,44. if plan.scenario!=4 else 25.,area.x-6.,area.y-(49. if plan.scenario!=4 else 30.))
    used.append(Rect2(0.,area.y-43.,132.,43.))
    for i in order:
        var extent:=17. if i==selected else 9.
        used.append(Rect2(points[i]-Vector2.ONE*extent,Vector2.ONE*extent*2.))
    for i in order:
        var p:=points[i]
        var ink:=_ink(plan.participants[i].team)
        var label:=Rect2()
        for distance in [20.,32.,47.,67.,91.,125.]:
            label=preload("res://chart_overlays.gd").position_label(p,Vector2(40.,22.),room,used,distance)
            if label.has_area():break
        if not label.has_area():continue
        used.append(label.grow(2.))
        chart.draw_line(p,p.clamp(label.position,label.end),Color(ink,.65),1.,true)
        chart.draw_rect(label,C.CANVAS)
        chart.draw_string(C.font(2),label.position+Vector2(5.,16.),_badge(i),HORIZONTAL_ALIGNMENT_LEFT,-1.,15,ink)
    for i in order:
        var p:=points[i]
        var ink:=_ink(plan.participants[i].team)
        var heading:=deg_to_rad(float(preview[i].heading))
        if i==selected:chart.draw_arc(p,16.,0.,TAU,30,ink,1.6,true)
        var poly:=PackedVector2Array()
        var tiny:=false
        for j in shown:
            if i!=j and p.distance_to(points[j])<25.:tiny=true
        for v in [Vector2(0.,-12.),Vector2(9.,10.),Vector2(0.,6.),Vector2(-9.,10.)]:
            poly.append(p+v.rotated(heading)*(.55 if tiny else 1.))
        chart.draw_colored_polygon(poly,ink)
    chart.draw_string(C.font(2),Vector2(area.x-26.,24.),"N",HORIZONTAL_ALIGNMENT_LEFT,-1.,14,C.MUTED)
    var scale_len:=pow(10.,floorf(log(100./scale_)/log(10.)))
    if scale_len*scale_<30.:scale_len*=2.
    if scale_len*scale_<30.:scale_len*=2.5
    chart.draw_line(Vector2(15.,area.y-16.),Vector2(15.+scale_len*scale_,area.y-16.),C.MUTED,2.)
    var text_:="%.0f m"%scale_len if scale_len<1000. else "%.1f km"%(scale_len/1000.)
    chart.draw_string(C.font(2),Vector2(15.,area.y-25.),text_,HORIZONTAL_ALIGNMENT_LEFT,-1.,13,C.MUTED)

func _diagram_input(event:InputEvent)->void:
    if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
        var dist:=24.
        var best:=-1
        for i in points.size():
            var d:=points[i].distance_to(event.position)
            if d<=dist:
                best=i
                dist=d
        if best>=0:_select(best)

func _change(refresh:=true)->void:
    dirty=true
    restore_confirm=""
    if refresh:
        _resize()
    else:
        update_delay=.12

func _select(index:int)->void:
    if index==selected:return
    selected=index
    if zoom_team>=0:zoom_team=plan.participants[index].team
    station_scroll=0
    restore_confirm=""
    _resize()

func _tab(index:int)->void:
    if tab==index:return
    tab=index
    station_scroll=0
    _resize()

func _add_member()->void:
    if plan.participants.size()>=M.LIMIT:return
    var pool:=M.aircraft_set(plan.scenario,source.catalog,source.charts)
    var team:=0 if plan.scenario==4 or _a_count()*2<=plan.participants.size() else 1
    var id:String="F-20" if team==0 else "MiG-29A"
    if not id in pool:id=pool[0]
    plan.participants.append(M.member(id,team))
    selected=plan.participants.size()-1
    station_scroll=0
    _change()

func _duplicate_member()->void:
    if plan.participants.size()>=M.LIMIT:return
    var row:Dictionary=plan.participants[selected].duplicate(true)
    row.control=1
    for key in M.POSITIONS:row.erase(key)
    plan.participants.append(row)
    selected=plan.participants.size()-1
    station_scroll=0
    _change()

func _remove_member()->void:
    if selected==0 or plan.participants.size()<=2:return
    plan.participants.remove_at(selected)
    selected=mini(plan.participants.size()-1,selected)
    station_scroll=0
    _change()

func _mode(i:int)->void:
    var old:=int(plan.scenario)
    plan.scenario=M.MODES[i]
    if plan.scenario==4:
        for p in plan.participants:p.team=0
    elif old==4:
        for j in range(ceili(plan.participants.size()*.5),plan.participants.size()):plan.participants[j].team=1
    for j in plan.participants.size():
        var row:Dictionary=plan.participants[j]
        var pool:=_available(j)
        if row.aircraft not in pool:
            row.aircraft=pool[0]
            row.loadout=0
            FIT.clear(row)
    _change()

func _model(i:int,models:Array)->void:
    var p:Dictionary=plan.participants[selected]
    if models[i]==p.aircraft:return
    p.aircraft=models[i]
    FIT.clear(p)
    p.loadout=3 if source.charts[p.aircraft].get("navigation_only",false) else 0
    station_scroll=0
    _change()

func _swap_control()->void:
    var lead:Dictionary=plan.participants[0]
    if M.is_observer(plan) and lead.aircraft not in source.aircraft_options:
        selected=0
        _note("请先为 A01 选择有驾驶席的机型",true)
        return
    lead.control=1-int(lead.control)
    _change()

func _team(i:int)->void:
    if selected>0 and plan.scenario!=4:
        plan.participants[selected].team=i
        _change()

func _fuel(v:float)->void:
    plan.participants[selected].fuel=v*.01
    if is_instance_valid(selected_button):
        var label:=selected_button.get_node("MemberFit") as Label
        label.text=label.text.rsplit("     ",true,1)[0]+"     %.1f%%"%v
    _change(false)

func _external(v:float)->void:
    var p:Dictionary=plan.participants[selected]
    p.externalFuel=v*.01
    _mass(source._stores_for(p))
    _change(false)

func _offset(v:float,key:String)->void:
    plan.participants[selected][key]=v
    _change(false)

func _edit_axis(key:String)->void:
    var member:Dictionary=plan.participants[selected]
    if member.has(key):member.erase(key)
    else:member[key]=panel.get_node(key).value
    station_scroll=int(panel.get_parent().scroll_vertical)
    _change()

func _fit(i:int)->void:
    var p:Dictionary=plan.participants[selected]
    if i==4:
        var data:Dictionary=source._stores_for(p)
        if not data.is_empty():p.stations=data.stations.duplicate()
    else:
        FIT.clear(p,true)
        p.loadout=i
    station_scroll=0
    _change()

func _station(code:int,index:int)->void:
    var next:Dictionary=plan.participants[selected].duplicate(true)
    var data:Dictionary=source._stores_for(next)
    next.stations=data.stations.duplicate()
    next.stations[index]=code
    if next.aircraft=="MiG-29A" and (index^1)<next.stations.size():next.stations[index^1]=code
    _apply_fit(next)

func _tank(code:int,side:int)->void:
    var next:Dictionary=plan.participants[selected].duplicate(true)
    if side<0:next.centerTank=code
    else:
        var data:Dictionary=source._stores_for(next)
        next.wingTanks=data.wingTanks.duplicate()
        next.wingTanks[side]=code
    _apply_fit(next)

func _apply_fit(next:Dictionary)->void:
    var fitted:Dictionary=source._stores_for(next)
    if not FIT.matches(next,fitted):
        _note("这个挂点不支持所选挂载",true)
        _resize()
        return
    FIT.compact(next,fitted)
    station_scroll=int(panel.get_parent().scroll_vertical)
    plan.participants[selected]=next
    _change()

func _runway(i:int)->void:
    if i<source.fields.size():
        plan.runway=i
        plan.erase("airStart")
        _change()

func _weather(i:int)->void:
    plan.weather=i
    _change(false)

func _set_clock(edit:LineEdit)->void:
    if not is_instance_valid(edit) or not edit.is_inside_tree() or not is_inside_tree():return
    var parts:=edit.text.strip_edges().split(":")
    var ok:=parts.size() in [2,3]
    var seconds:=0
    for i in 3:
        var part:=parts[i] if i<parts.size() else "0"
        if not part.is_valid_int() or int(part)<0 or int(part)>(23 if i==0 else 59):ok=false
        seconds=60*seconds+int(part)
    if ok:
        var hour:=ZONES.civil_hour(seconds,source.fields[plan.runway])
        if roundi(hour*3600.)!=roundi(plan.hour*3600.):
            plan.hour=hour
            _change(false)
    else:_note("请输入有效的当地时间，例如 16:30",true)
    edit.text=preload("res://flight_history.gd").stamp(ZONES.wall_seconds(plan.hour,source.fields[plan.runway]))

func _pick_point()->void:
    if get_node_or_null("StartPointMap")!=null:return
    var picker:=START.new()
    C.full(self,picker)
    var config:=M.request(plan)
    # Keep the whole formation in the preview, including offset overrides.
    if config.has("airStart"):
        config.startPoint=config.airStart
        config.startPreset="map"
        config.erase("airStart")
    picker.picked.connect(func(point):
        plan.airStart=M.map_point(point)
        _change())
    picker.chart.source_root=preload("res://components/registry.gd").ground(source.bay.data_root)
    picker.open(config,source.fields,source.atlas_image,source.runtime)

func _select_slot(i:int)->void:
    save_index=i
    restore_confirm=""
    body.get_node("ReadSlot").disabled=slots[i].plan.is_empty()

func _save_slot()->void:
    if not _review():return
    if not slots[save_index].plan.is_empty() and not _confirm("save","将覆盖此任务存档。再点保存确认。"):return
    var title:=draft_title.strip_edges()
    if title.is_empty():title="%s · %d 架"%[M.PRESETS[M.MODES.find(plan.scenario)],plan.participants.size()]
    if M.save_slot(save_index,title,plan)!=OK:
        _note("保存失败，请检查存储空间",true)
        return
    draft_title=title
    slots=M.slots()
    dirty=false
    _build()
    _note("已保存    "+title)

func _restore_slot()->void:
    if slots[save_index].plan.is_empty():return
    var sample:Dictionary=slots[save_index].plan.duplicate(true)
    var problem:=M.check(sample,source.catalog,source.aircraft_options,source.charts,source.fields.size())
    if not problem.is_empty():
        _note(problem,true)
        return
    if dirty and not _confirm("read","读取会替换当前修改。再点读取确认。"):return
    draft_title=slots[save_index].title
    plan=sample
    station_scroll=0
    roster_y=0
    selected=0
    dirty=false
    _build()

func _launch()->void:
    if busy or not _review():return
    primary.disabled=true
    busy=true
    launch.emit(M.request(plan))

func reject(error:String)->void:
    busy=false
    primary.disabled=false
    _note(M.message(error),true)
