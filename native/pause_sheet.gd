# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
const C=preload("res://carbon.gd")
const CHART=preload("res://navmap.gd")
const LABELS=preload("res://designations.gd")
const PLAN=preload("res://home.gd")
const VIEW=preload("res://inspection.gd")
const PILOT_STATUS=preload("res://pilot_status.gd")
const HISTORY=preload("res://flight_history.gd")
const ZONES=preload("res://ephemeris.gd")
const INTERESTS:=["自动","飞行","机体","动力","导航","天气","机组"]
var history:HISTORY
var scene:Node
var tab:=0
var networks:Control
var interest:=0
var detail:=-1
var subpart:=-1
var swipe_start:=Vector2.ZERO
var swipe_active:=false
var page_arrows:Array[Button]=[]
var model_view:VIEW
var inspection:VIEW
var info:Control
var detail_choice:OptionButton
var part_numbers:Array=[]
var profiles:Array=[]
var lattice:PackedFloat32Array
var parts:Dictionary={}
var battle:Control
var tank_details:=false
var graph_group:=0
var seconds:=60.
var overview:Control
var saved_offset:=Vector2.ZERO
var saved_span:=81000.
var weather_layer:=0
var weather_switch:OptionButton
var map_switch:OptionButton
signal action(name:String,value:float)
var model:CHART
var display:CHART
var ui:Control
var mission:Dictionary
var options:Dictionary
var packet:Dictionary
var online:=false
var layer_idx:=0
var quick:=false
var settings_cache:={}
var live_sheet:Control
var coords:Label
var stats:Control
var last_update:=-1.

func open(map:CHART,data:Dictionary,settings:Dictionary,remote:bool,world:Node)->void:
    model=map
    packet=model.packet
    mission=data
    options=settings
    online=remote
    scene=world
    _snapshot()
    detail=-1
    mouse_filter=Control.MOUSE_FILTER_STOP
    resized.connect(build)
    C.palette_events.changed.connect(_refresh_palette)
    build()

func _refresh_palette()->void:
    if is_inside_tree() and is_visible_in_tree():build()

func _layer(index:int)->void:
    layer_idx=index
    if is_instance_valid(map_switch):map_switch.select(index)
    display.layer(index)

func _setting(key:String,value)->void:
    options[key]=value
    action.emit("apply_settings",1.)

func _toggle(key:String)->void:
    _setting(key,not options[key])
    build()

func _readout(value:String)->void:
    if is_instance_valid(coords):coords.text=value

func _controls(x:float,y:float,w:float,compact:bool)->void:
    var base:=42. if compact else 44.
    var step:=32. if compact and not OS.has_feature("mobile") else 34.
    var resume:=C.button(ui,"继续飞行",x,y,w,base,action.emit.bind("pause",1.),"primary","play--filled",17)
    resume.alignment=HORIZONTAL_ALIGNMENT_LEFT
    if not quick:resume.grab_focus()
    var items:=[["agent","调试面板","network--3"],["help","操纵指南","help"],
        ["configure_inputs","外设与按键","keyboard"],["quick","飞行时设置","settings--adjust"],
        ["restart","重新开始","renew"],["paused_photo","摄影模式","camera"],["exit","退出飞行","arrow--left"]]
    for i in items.size():
        var item:Array=items[i]
        var code:String=item[0]
        var btn:=C.button(ui,item[1],x,y+base+4.+i*step,w,step-2.,_quick if code=="quick" else action.emit.bind(code,1.),
            "restart" if code=="restart" else "leave" if code=="exit" else "default",item[2],15)
        if code=="restart":btn.disabled=online
        if code=="paused_photo":
            btn.disabled=online
            btn.tooltip_text="仅本地飞行可冻结时间" if online else "时钟冻结    WASD 移动    Q/E 升降    拖动视角    F12 截图    Esc 返回"
        btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
        if code=="agent":btn.tooltip_text="智能体和控制台    ·    Export-FlightDump"

func _quick()->void:
    quick=not quick
    build()

func _timing(key:String,value:Variant)->void:
    if is_instance_valid(model) and model.dispatcher.is_valid():
        var changes:={}
        changes[key]=value
        model.dispatcher.call("update_settings",{"changes":changes},"ui")
    else:_setting(key,value)

func _configuration(x:float,y:float,w:float,h:float)->void:
    live_sheet=preload("res://flight_settings.gd").new()
    C.place(ui,live_sheet,x,y,w,h)
    live_sheet.setup(self,settings_cache)

func build()->void:
    if model==null or packet.is_empty() or size.y<320.:return
    if is_instance_valid(display):
        saved_offset=display.offset
        saved_span=display.span
    display=null
    if is_instance_valid(model_view):
        model_view.hide()
        model_view.reparent(self,false)
    model_view=null
    battle=null
    if is_instance_valid(ui):
        remove_child(ui)
        ui.queue_free()
    ui=Control.new()
    C.full(self,ui)
    if quick:
        stats=null
        overview=null
        C.divider(ui,0.,0.,size.x,size.y,C.BASE)
        var pad:=clampf(size.x*.032,20.,68.)
        _configuration(pad,23.,size.x-2.*pad,size.y-41.)
        return
    var width:=minf(size.x-84.,1792.)
    var compact:=size.y<880.
    var height:=minf(size.y-(34. if compact else 78.),1040.)
    var x:=(size.x-width)*.5
    var y:=(size.y-height)*.5
    var rail:=clampf(width*.212,319.,358.)
    var right:=x+rail+22.
    var w:=width-rail-44.
    C.divider(ui,0.,0.,size.x,size.y,Color("06090cba"))
    C.divider(ui,x,y,width,height,C.PANEL)
    C.divider(ui,x,y,rail,height,C.BASE)
    C.divider(ui,x,y,rail,4.,C.BLUE)
    C.label(ui,"联机菜单" if online else "飞行暂停",x+22.,y+10.,rail-44.,43.,26,C.INK,1)
    var tag:=LABELS.full_name(str(packet.own.id))
    var px:=clampi(floori(20.*(rail-46.)/C.font(1).get_string_size(tag,HORIZONTAL_ALIGNMENT_LEFT,-1,20).x),13,20)
    var identity:=C.label(ui,tag,x+22.,y+52.,rail-42.,37.,mini(px,17),C.PALE,1)
    identity.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    var task:=PLAN.TASK.name_for(int(mission.scenario))
    if int(mission.get("sandbox",0))>0:
        var preset:=int(mission.get("trialPreset",-1))
        var presets:=preload("res://sandbox.gd").PRESETS
        task="试验 · "+str(presets[preset][0]) if preset>=0 and preset<presets.size() else "独立试验"
    C.label(ui,task+("  ·  房间仍在运行" if online else "  ·  模拟时间已冻结"),
        x+22.,y+88.,rail-43.,26.,14,C.MUTED)
    _controls(x,y+125.,rail,compact)
    var overview_top:=407. if compact and not OS.has_feature("mobile") else 421.
    var footer:=y+height-82.
    overview=Control.new()
    overview.name="FlightOverview"
    C.place(ui,overview,x+22.,y+overview_top,rail-44.,footer-y-overview_top-4.)
    _overview()
    var runway:Dictionary=model.fields[int(mission.runway)]
    C.divider(ui,x+22.,footer,rail-44.)
    C.label(ui,"初始点",x+26.,footer+8.,rail*.56,30.,15,C.MUTED)
    C.label(ui,"模拟时长",x+rail*.606,footer+8.,rail*.37,30.,15,C.MUTED)
    var custom:Dictionary=mission.get("airStart",{})
    var location:="地图选点" if custom.has("latitude") else "%s  %s"%[preload("res://airfield_guide.gd").field_name(runway,true),runway.end]
    if mission.get("testSea",false) and not custom.has("latitude"):location="台湾海峡 · 海面"
    var site:=C.label(ui,location,x+26.,footer+40.,rail*.56,35.,17)
    if custom.has("latitude"):
        site.mouse_filter=Control.MOUSE_FILTER_PASS
        site.tooltip_text="N %.5f°  E %.5f°  ·  %.2f°"%[custom.latitude,custom.longitude,custom.get("heading",0.)]
    C.label(ui,HISTORY.stamp(packet.state.time),x+rail*.606,footer+40.,rail*.37,35.,18,C.INK,2)
    var telemetry_h:=151. if compact else 180.
    var table_y:=y+height-telemetry_h-13.
    var tab_width:=clampf((w-425.)/6.,65.,111.)
    for i in 6:
        var kind:="nav" if not quick and tab==i else "ghost"
        C.button(ui,["航图","部件","子系统","天气","战斗","模拟"][i],right+(i*tab_width),y+15.,tab_width,48.,_change.bind(i),kind,
            ["map","cube-view","network--3","cloud","center--circle","connection-signal"][i] if tab_width>=97. else "",18)
    if tab==1:
        _structure(right,y+78.,w,table_y-y-88.)
    elif tab==3:
        _weather(right,y+78.,w,table_y-y-88.)
    elif tab==2:
        networks=preload("res://subsystems.gd").new()
        C.place(ui,networks,right,y+78.,w,table_y-y-88.)
        networks.setup(packet.state)
    elif tab==4:
        _combat(right,y+78.,w,table_y-y-88.)
    elif tab==5:
        _simulation(right,y+78.,w,table_y-y-88.)
    else:
        map_switch=C.field(ui,CHART.LAYERS,layer_idx,right+w-420.,y+16.,205.,45.,_layer)
        display=CHART.new()
        display.embedded=true
        display.ground=model.ground
        display.air=model.air
        display.offset=saved_offset
        display.span=saved_span
        C.place(ui,display,right,y+78.,w,table_y-y-144.)
        display.open(model.chart.get_shader_parameter("atlas"),model.fields,model.geo)
        display.dispatcher=model.dispatcher
        display.enable_overlays()
        display.track=model.track.duplicate()
        display.last=model.last
        display.coordinates.connect(_readout)
        display.layer(layer_idx)
        coords=C.label(ui,"",right,table_y-57.,w*.53,40.,16,C.PALE,2)
        var tip:=C.label(ui,"左右键平移    滚轮缩放    双击回中",right+w*.53,table_y-57.,w*.47,40.,15,C.MUTED)
        tip.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        for i in 2:
            var factor:=.71 if i==0 else 1./.71
            C.button(ui,"+" if i==0 else "−",right+w-204.+i*53.,y+16.,51.,45.,
                func():display.zoom_at(factor,display.size*.5),"default","",21)
        var follow_title:="本机" if LABELS.locale.begins_with("zh") else C.UI.text("回中")
        var recenter:=C.button(ui,follow_title,right+w-98.,y+16.,98.,45.,display.recenter,"default","center--circle",15)
        recenter.tooltip_text=C.UI.text("本机")
        display.sync(packet)
    stats=Control.new()
    C.place(ui,stats,right,table_y,w,telemetry_h)
    _telemetry()

func invalidate_readings()->void:
    # A paused switch or a short console step can change measured state
    # without crossing the normal periodic refresh interval.
    last_update=-INF

func sync(data:Dictionary)->void:
    packet=data
    if not quick and is_instance_valid(display):display.sync(data)
    if not quick and data.state.time-last_update>.32:
        _snapshot()
        _overview()
        _telemetry()
        if is_instance_valid(battle):_combat_readings()
        if is_instance_valid(networks):networks.sync(packet.state)
        if is_instance_valid(model_view):
            _select_part(detail,subpart)

func _telemetry()->void:
    if not is_instance_valid(stats):return
    for old in stats.get_children():old.queue_free()
    var p:Dictionary=packet.state
    last_update=float(p.time)
    var w:=stats.size.x
    var local:=HISTORY.stamp(fposmod(ZONES.wall_seconds(float(mission.hour),model.fields[int(mission.runway)])+float(p.get("environmentTime",p.time)),86400.))
    var weather:=str(PLAN.WEATHER[int(mission.weather)])
    var quality:=float(p.get("integrity",packet.own.get("integrity",1.)))
    var damage:="结构完整" if int(p.broken)==0 and quality>.9999 else "%.1f %%  /  %d 断裂"%[quality*100.,int(p.broken)]
    if p.get("water",false):damage="进水  %d L"%int(p.floodedLitres)
    var result:=VIEW.overall(packet,parts)
    if result.has("verdict"):
        damage=result.verdict+" · "+result.issue if result.has("issue") else "%s  ·  %.2f %%"%[result.verdict,100.*quality]
        if result.verdict=="轻损" and quality>=.99995:damage="局部受损"
    if int(packet.own.end)==6:damage="全损  ·  机体解体"
    var cells:=[["天气 / 当地时间","%s  %s"%[weather,local]],
        ["真空速",SPD.format_speed(p.tas,packet.own.id)],["气压高度","%d m"%roundi(p.altitude)],["航向  /  最大过载","%03d°   %+.2f g"%[roundi(p.heading),p.get("peakG",p.nz)]],
        ["机体",damage],["燃油","%d kg"%roundi(p.fuel)],["母线电压","%.1f V"%p.volts],["液压  1 / 2","%d / %d %%"%[p.pressure[0]*100,p.pressure[1]*100]]]
    if packet.own.get("externalCapacityKg",0.)>0.:
        cells[5]=["内油 / 外油","%.0f / %.0f kg"%[p.fuel,packet.own.externalFuelKg]]
    for i in cells.size():
        var x:=(i%4)*w*.25
        var y:=(i/4)*minf(87.,stats.size.y*.5)
        C.divider(stats,x,y,w*.25)
        C.label(stats,cells[i][0],x,y+9.,w*.25-8.,24.,15,C.MUTED)
        var available:=w*.25-16.
        var value:=str(cells[i][1])
        var px:=20
        while px>12 and C.font(2).get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>available:px-=1
        var status:=C.label(stats,value,x,y+36.,available,37.,px,C.WARN if i==4 and (p.broken>0 or quality<.9999 or result.get("verdict")=="失控") else C.INK,2)
        status.clip_text=true
        status.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        status.tooltip_text=value

func _snapshot()->void:
    var rows:Array=packet.get("members",[])
    if rows.is_empty() and scene.physical!=null and not packet.has("recorded_fields"):
        var result:Variant=JSON.parse_string(scene.physical.exchange(JSON.stringify({"op":"inspection","slot":int(packet.slot)})))
        if result is Dictionary and result.get("ok",false):rows=result.members
    profiles=scene.ownship.asset.get_meta("profiles",[])
    # A replay seek may precede presentation of the next flight frame.
    # Never borrow a newer aircraft's live field for the paused packet.
    if packet.has("recorded_fields"):
        lattice=packet.recorded_fields.get(int(packet.slot),PackedFloat32Array())
    else:lattice=scene.ownship.last_lattice
    parts=VIEW.group_data(packet,rows)
    if is_instance_valid(inspection):
        if inspection.mesh.id!=packet.own.id or int(inspection.state.own.end)==6 or int(packet.own.end)==6:
            inspection.queue_free()
            inspection=null
            model_view=null
            if tab==1:call_deferred("build")
        else:inspection.refresh(packet,parts,lattice)
    part_numbers=parts.keys()
    part_numbers.sort()
    part_numbers.push_front(-1)

func _change(index:int)->void:
    if index==1:detail=-1;subpart=-1
    tab=index
    quick=false
    build()

func _choose(index:int)->void:
    interest=index
    _overview()

func _input(event:InputEvent)->void:
    if not is_visible_in_tree() or not is_instance_valid(overview):return
    var within:=overview.get_global_rect().has_point(get_global_mouse_position())
    if event is InputEventMouseMotion:
        for b in page_arrows:
            if is_instance_valid(b):b.visible=within
    if (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT) or event is InputEventScreenTouch:
        if event.pressed:
            swipe_active=overview.get_global_rect().has_point(event.position)
            swipe_start=event.position
        elif swipe_active:
            swipe_active=false
            var shift:Vector2=event.position-swipe_start
            if absf(shift.x)>42. and absf(shift.y)<absf(shift.x)*.75:
                _choose(posmod(interest+(-1 if shift.x>0 else 1),INTERESTS.size()))
                get_viewport().set_input_as_handled()

func _crew_display(parent:Control,where:Rect2,people:Array)->void:
    if people.is_empty():return
    var area:=(where.size.x+10.)/people.size()
    for i in people.size():
        var item:=PILOT_STATUS.new()
        item.assign(people[i],people.size()>1)
        C.place(parent,item,where.position.x+area*i,where.position.y,area-10.,where.size.y)

func _overview()->void:
    if not is_instance_valid(overview):return
    for child in overview.get_children():
        overview.remove_child(child)
        child.queue_free()
    var s:Dictionary=packet.state
    var alert:=VIEW.warning(parts)
    var verdict:=VIEW.overall(packet,parts)
    var attention:=interest
    var engine_fault:=false
    for motor in packet.own.motors:
        if motor[6]<.5:engine_fault=true
    if attention==0:
        if alert>=VIEW.CREW:attention=6
        elif verdict.get("verdict","") in ["失控","全损"] or alert>=0 or s.get("water",false):attention=2
        elif engine_fault or s.lowFuel or (not s.wow and s.volts<15.):attention=3
        elif s.approach or s.get("gearDown",false) and s.agl<450. and not s.wow:attention=4
        else:attention=1
    var w:=overview.size.x
    var h:=overview.size.y
    C.divider(overview,0,0,w,1.)
    var head:="自动 · "+str(INTERESTS[attention]) if interest==0 else "关注 · "+str(INTERESTS[attention])
    C.button(overview,head,30.,0.,w-60.,30.,_choose.bind((interest+1)%INTERESTS.size()),"ghost","",15).tooltip_text="左右滑动或点击切换"
    page_arrows.clear()
    for step in [-1,1]:
        var arrow:=C.button(overview,"‹" if step<0 else "›",0. if step<0 else w-29.,3.,29.,42.,
            _choose.bind(posmod(interest+step,INTERESTS.size())),"ghost","",25)
        arrow.visible=overview.get_global_rect().has_point(get_global_mouse_position())
        page_arrows.append(arrow)
    for i in INTERESTS.size():
        var dot:=C.button(overview,"",(w-INTERESTS.size()*17.)*.5+i*17.,30.,17.,17.,_choose.bind(i),"ghost","",12)
        dot.tooltip_text=INTERESTS[i]
        dot.add_theme_stylebox_override("normal",C.rect(Color.TRANSPARENT,0.))
        C.divider(dot,3.,5.,11.,4.,C.PALE if interest==i else C.RULE)
    var rows:Array=[]
    var current:=HISTORY.stamp(fposmod(ZONES.wall_seconds(float(mission.hour),model.fields[int(mission.runway)])+float(s.get("environmentTime",s.time)),86400.))
    if attention==2:
        var part:=int(verdict.get("primary",alert if alert>=0 and alert<VIEW.CREW else -1))
        var btn:=C.button(overview,"",0.,48.,w,h-54.,_jump_to.bind(part),"dark","")
        btn.tooltip_text="打开机体并检查"+VIEW.label(part,packet.own.id)
        var overview_name:="整机 · %.1f %%"%(s.get("integrity",1.)*100.)
        if int(packet.own.end)==6:overview_name="机体解体 · 0 %"
        elif part>=0:overview_name=VIEW.label(part,packet.own.id)+" · "+VIEW.status_text(parts[part])
        if verdict.get("verdict","") in ["失控","全损"]:overview_name=verdict.verdict+" · "+str(verdict.get("reason","操纵失效"))
        C.label(btn,overview_name,9.,2.,w-37.,32.,16,C.contrast(VIEW.tint(verdict) if verdict.has("verdict") else VIEW.OK if part<0 else VIEW.tint(parts[part])),1)
        C.label(btn,"↗",w-31.,2.,26.,31.,17,C.MUTED)
        var height:=maxf(32.,h-144.)
        if int(packet.own.end)!=6 and not packet.own.get("damage",[]).is_empty():
            var view:=_inspection()
            if height>=w*.72:
                view.projection(btn,true,Rect2(10.,34.,w-20.,height*.61))
                view.projection(btn,false,Rect2(10.,34.+height*.63,w-20.,height*.37))
            else:
                view.projection(btn,true,Rect2(10.,34.,(w-23.)*.512,height))
                view.projection(btn,false,Rect2(w*.55,36.,w*.4,height-4.))
        elif int(packet.own.end)!=6:
            VIEW.icon(btn,profiles,parts,0,Rect2(10.,34.,(w-23.)*.512,height))
            VIEW.icon(btn,profiles,parts,1,Rect2(w*.55,36.,w*.4,height-4.))
        else:
            C.label(btn,"残片  %d 件"%(packet.get("shards",PackedFloat32Array()).size()/16),12.,34.,w-22.,height,20,C.MUTED,2)
        var flight_crew:Array=s.get("crew",[])
        _crew_display(btn,Rect2(10.,h-101.,w-22. if flight_crew.size()>1 else w*.53,38.),flight_crew)
        if flight_crew.size()==1:C.label(btn,"%+.1f g"%s.get("peakG",0.),w*.65,h-101.,w*.34,30.,16,C.MUTED,2)
        return
    if attention==1:
        rows=[["真空速",SPD.format_speed(s.tas,packet.own.id)],["机内燃油","%d kg"%roundi(s.fuel)],
            ["当地时间",current],["飞行时长",HISTORY.stamp(s.time)]]
    elif attention==5:
        var air:=model.air
        var wind:=Vector2(-s.wind[1],s.wind[0]) if s.has("wind") else air.shift_wind
        rows=[["天气",PLAN.WEATHER[int(mission.weather)]],["风速","%.1f m/s"%wind.length()],
            ["云底","%d m"%air.local_base if air.local_cover>.01 else "晴空"],["月面照明","%d %%"%roundi(air.phase*100.)]]
    elif attention==3:
        var motors:Array=packet.own.motors
        var slots:=mini(motors.size(),10)
        var columns:=2 if slots<=4 else 3 if slots<=6 else 5
        var rows_:=maxi(1,ceili(slots/float(columns)))
        var tile:=w/columns
        var row_h:=(h-83.)/rows_
        for i in slots:
            var e:Array=motors[i]
            var part:=i+7 if i<2 else i+14
            var damage:Dictionary=parts.get(part,{})
            var condition:=VIEW.code(damage)
            var warn:=condition>0 or float(e[6])<.6
            var btn:=C.button(overview,"",i%columns*tile,47.+(i/columns)*row_h,tile-4.,row_h-3.,_jump_to.bind(part),"dark")
            btn.tooltip_text=VIEW.label(part,packet.own.id)+"  ·  %.2f kN"%(e[7]*.001)
            if i+2<profiles.size() and row_h>=55.:
                VIEW.icon(btn,profiles,parts,i+2,Rect2(9.,1.,tile-22.,maxf(20.,row_h-36.)))
            var reading:="%.1f %%"%(100.*e[0])
            if condition>=5 or condition==4:reading=VIEW.status_text(damage)
            C.label(btn,"%02d  %s"%[i+1,reading],8.,maxf(1.,row_h-36.),tile-14.,29.,16,C.contrast(VIEW.tint(damage)) if warn else C.INK,2)
        C.label(overview,"内油  %d kg"%roundi(s.fuel),3.,h-33.,w*.53,29.,15,C.WARN if s.lowFuel else C.MUTED)
        C.label(overview,"母线  %.1f V"%s.volts,w*.55,h-33.,w*.45,29.,15,C.WARN if s.volts<15. else C.MUTED)
        return
    elif attention==6:
        var members:Array=s.get("crew",[])
        var count:=maxi(1,members.size())
        for i in members.size():
            var item:Dictionary=members[i]
            var row_h:=minf(58.,(h-88.)/count)
            var btn:=C.button(overview,"",0.,48.+i*row_h,w,row_h-2.,_jump_to.bind(VIEW.CREW+i),"dark")
            _crew_display(btn,Rect2(12.,3.,w*.61,row_h-9.),[item])
            C.label(btn,"%+.1f g"%item.nz,w*.721,0.,w*.25,row_h-2.,17,C.MUTED,2)
        C.label(overview,"最大 %+.2f g    最小 %+.2f g"%[s.get("peakG",0.),s.get("minG",0.)],5.,h-34.,w-10.,31.,16,C.MUTED,2)
        return
    else:
        rows=[["航向","%03d°"%roundi(s.heading)],["离地高度","%d m"%roundi(s.agl)],
            ["至航路点","%.1f km"%(s.range*.001)],["升降率","%+.1f m/s"%s.climb]]
    for i in rows.size():
        var left:=i%2*(w*.5+4.)
        var top:=52.+(i/2)*minf(80.,(h-54.)*.5)
        C.label(overview,rows[i][0],left,top,w*.48,23.,15,C.MUTED)
        var severity:bool=rows[i][1]=="进水" or (rows[i][0] in ["剩余燃油","燃油"] and s.lowFuel) or (rows[i][0]=="母线" and s.volts<15.)
        C.label(overview,rows[i][1],left,top+25.,w*.49,32.,20,C.WARN if severity else C.INK,2)

func _jump_to(part:int)->void:
    detail=part
    subpart=-1
    tab=1
    quick=false
    build()

func _inspection()->VIEW:
    if not is_instance_valid(inspection):
        inspection=VIEW.new()
        inspection.hide()
        add_child(inspection)
        inspection.open(packet,parts,lattice,detail)
        inspection.picked.connect(_select_part)
    return inspection

func _structure(x:float,y:float,w:float,h:float)->void:
    var b:=clampf(w*.31,306.,376.)
    var left:=w-b-15.
    C.divider(ui,x,y,left,h-45.,C.CANVAS)
    for i in 12:C.divider(ui,x+left*(i+.5)/12.,y,1.,h-45.,C.GRID)
    for i in 8:C.divider(ui,x,y+(h-45.)*(i+.5)/8.,left,1.,C.GRID)
    model_view=_inspection()
    model_view.reparent(ui,false)
    model_view.position=Vector2(x,y)
    model_view.size=Vector2(left,h-45.)
    model_view.show()
    var order:=VIEW.PALETTE
    var stride:=8 if left>=552. else 4
    for i in 8:
        var idx:=8 if i==7 and int(packet.own.end)==6 else i
        var pos:=x+12.+i%stride*(left-16.)/stride
        var top:=y+(i/stride)*26.
        C.divider(ui,pos,top+15.,10.,10.,order[idx])
        C.label(ui,VIEW.CAPTIONS[idx],pos+16.,top+5.,54.,30.,14,C.contrast(order[idx]))
    if int(packet.own.end)!=6:
        var reserve:=minf(190.,left*.48)
        var help:="旋转 / 缩放    点选部件    再点看内层    点空白还原" if left-reserve>370. else "点选部件"
        C.label(ui,help,x,y+h-41.,left-reserve-6.,36.,15,C.MUTED)
        C.button(ui,"查看细节",x+left-reserve,y+h-41.,reserve*.56-3.,36.,model_view.focus_selection,"default","",15)
        C.button(ui,"全机",x+left-reserve*.44,y+h-41.,reserve*.44,36.,model_view.reset_view,"default","",15)
    else:
        C.label(ui,"残骸分布    拖动旋转    滚轮缩放    列表筛选来源",x,y+h-41.,left,36.,15,C.MUTED)
    var names:Array=[]
    for item in part_numbers:names.append(VIEW.label(item,packet.own.id))
    detail_choice=C.field(ui,names,part_numbers.find(detail),x+w-b,y-61.,b,45.,
        func(i):_select_part(part_numbers[i]))
    info=Control.new()
    C.place(ui,info,x+w-b,y,b,h)
    _select_part(detail)

# Do not replace a missing channel on a legacy recording with a live
# reading or a zero. The source and units match the archived state.
static func _line_readings(flow:Dictionary,i:int)->Array:
    var rows:=[]
    if flow.has("inventoryL"):rows.append(["回路剩余液量","%.2f L"%flow.inventoryL[i]])
    if flow.has("openingM2"):rows.append(["管路等效破口","%.2f mm²"%(flow.openingM2[i]*1000000.)])
    if flow.has("leakLps"):rows.append(["外泄流量","%.3f L/s"%flow.leakLps[i]])
    return rows

static func _supply_readings(tag:String,s:Dictionary,device:Dictionary={})->Array:
    var rows:=[]
    if tag.begins_with("hydraulic"):
        var i:=int(tag.right(1))-1
        if s.has("pressure"):rows.append(["回路压力","%.1f %%"%(100.*s.pressure[i])])
        if s.has("reserveL"):rows.append(["蓄液余量","%.3f L"%s.reserveL[i]])
        if s.has("pumpLps"):rows.append(["泵供液","%.3f L/s"%s.pumpLps[i]])
        if s.has("hydraulics"):
            var flow:Dictionary=s.hydraulics
            rows.append_array([["作动流量","%.3f L/s"%flow.actuatorLps[i]],
                ["回流与泄漏","%.3f L/s"%flow.returnLps[i]],["蓄压储能","%.2f kJ"%(flow.storedJ[i]*.001)],
                ["液压泵输出","%.2f kW"%(flow.pumpW[i]*.001)]])
            rows.append_array(_line_readings(flow,i))
            if flow.unmetLps[i]>.0005:rows.append(["流量缺口","%.3f L/s"%flow.unmetLps[i]])
        return rows
    if s.has("volts"):rows.append(["母线电压","%.1f V"%s.volts])
    if s.has("current"):rows.append(["负载电流","%.1f A"%s.current])
    if tag.begins_with("generator") and s.has("generated"):
        # Older tapes expose aggregate current for just two buses.
        var index:=int(tag.trim_prefix("generator"))-1
        var electrical:Dictionary=s.get("electrical",{})
        var units:Array=electrical.get("sourceA",s.generated)
        if index<0 or index>=units.size():return rows
        if index<electrical.get("drive",[]).size():
            rows.append(["传动可用率","%.1f %%"%(100.*electrical.drive[index])])
        if device.has("dcAmps") and device.dcAmps<=0.:return rows
        var amps:float=units[index]
        rows.append(["本路发电电流","%.1f A"%amps])
        if s.has("electrical"):rows.append(["本路输出","%.1f W"%(amps*s.electrical.sourceV)])
    elif s.has("electrical"):
        var bus:Dictionary=s.electrical
        if tag.begins_with("battery"):
            var index:=0 if tag=="battery" else int(tag.right(1))-1
            if index<bus.get("packs",[]).size():
                bus=bus.packs[index]
                rows.append(["额定电量","%.1f Ah"%bus.ratedAh])
            elif index>0:return rows
            var action:="电瓶电流" if absf(bus.batteryA)<.005 else "放电电流" if bus.batteryA>0. else "充电电流"
            rows.append_array([["电瓶电量","%.2f %%"%(100.*bus.charge)],[action,"%.2f A"%absf(bus.batteryA)],
                ["电瓶储能","%.2f kJ"%(bus.storedJ*.001)],["电瓶与限流损耗","%.1f W"%bus.cellHeatW]])
        else:
            rows.append_array([["供电端电压","%.1f V"%bus.sourceV],["用电功率","%.1f W"%bus.loadW],
                ["线路损耗","%.1f W"%bus.feederHeatW]])
            if bus.faultA>.005:rows.append(["短路电流","%.2f A"%bus.faultA])
    return rows

func _select_part(part:int,child:=-1)->void:
    if not parts.has(part) and part!=-1:return
    detail=part
    subpart=child
    model_view.select(detail,child)
    detail_choice.select(part_numbers.find(detail))
    for old in info.get_children():old.queue_free()
    var s:Dictionary=packet.state
    var p:Dictionary=packet.own
    var data:Dictionary=parts[detail] if detail>=0 else VIEW.overall(packet,parts)
    var w:=info.size.x
    C.divider(info,0.,0.,w,info.size.y-12.,C.BASE)
    C.label(info,VIEW.label(detail,p.id),16.,9.,w-92.,39.,22,C.INK,1)
    if detail>=VIEW.CREW:
        _crew_display(info,Rect2(w-125.,7.,109.,40.),[data])
    else:C.label(info,VIEW.status_text(data),w-66.,10.,62.,36.,17,C.contrast(VIEW.tint(data)),1)
    var offset:=55.
    var choices:Array=[-1]
    var names:Array=["整个部件"]
    var dup:Dictionary={}
    var tag:=""
    for key in model_view.components:
        var branch:Dictionary=model_view.components[key]
        if branch.owner!=detail:continue
        var n:=int(dup.get(branch.label,0))+1
        dup[branch.label]=n
        choices.append(key)
        names.append(branch.label+(" %d"%n if n>1 else ""))
        if key==child:tag=branch.tag
    if choices.size()>1 and not data.get("destroyed",false):
        C.field(info,names,choices.find(child),13.,offset-3.,w-26.,39.,func(i):_select_part(part,choices[i]))
        offset+=45.
    if model_view.can_cut() and not data.get("destroyed",false):
        var cut:=model_view.section_open
        C.button(info,"合上油舱" if cut else "剖开油舱",13.,offset,108.,35.,func():
            model_view.show_section(not cut,model_view.section_fraction)
            if not cut:model_view.focus_selection()
            _select_part(part,child),"selected" if cut else "default","",15)
        if cut:
            var slider:=HSlider.new()
            slider.min_value=5
            slider.max_value=95
            slider.step=1
            slider.value=model_view.section_fraction*100.
            slider.tooltip_text="保留宽度"
            slider.value_changed.connect(func(n):model_view.show_section(true,n*.01))
            C.place(info,slider,133.,offset,w-151.,35.)
        else:
            C.label(info,"沿机身纵向剖开",132.,offset,w-145.,35.,14,C.MUTED)
        offset+=41.
    var values:Array=[]
    if VIEW.EQUIPMENT.has(tag) or tag.begins_with("transfer"):
        var device:Dictionary=data.get("equipment",{}).get(tag,{})
        var vessel:=int(model_view.components.get(child,{}).get("chamber",-1))
        if vessel>=0:device={}
        var remaining:=float(device.get("health",data.get("health",0.)))
        values=[["设备完整度","%.1f %%"%(remaining*100.)],["安装区完整度","%.1f %%"%(100.*data.get("health",0.))]]
        if tag.begins_with("tank") and s.get("tanks",[]).size()>=int(tag.right(1)):
            var tank:Dictionary=s.tanks[int(tag.right(1))-1]
            if device.is_empty():values.pop_front()
            if vessel>=0 and vessel<tank.get("chambers",[]).size():
                var chamber:Dictionary=tank.chambers[vessel]
                values.append(["本舱容积","%.1f L"%chamber.litres])
                if chamber.has("kg"):values.append(["本舱余油","%.2f kg"%chamber.kg])
                if chamber.has("fill"):values.append(["本舱液量","%.1f %%"%(100.*chamber.fill)])
                if chamber.has("transferKgS"):values.append(["分舱流量","%+.3f kg/s"%chamber.transferKgS])
            if tank.has("capacityKg"):
                values.append_array([["全箱可用容量","%.2f kg"%tank.capacityKg],["全箱余量","%.1f %%"%(100.*tank.fill)]])
            if tank.has("outboardKg"):
                values.append_array([["外段余油","%.2f kg"%tank.outboardKg],
                    ["外段可用容量","%.2f kg"%tank.outboardCapacityKg]])
            values.append_array([["全箱余油","%.2f kg"%tank.kg],["集油余量","%.2f kg"%tank.collector],
                ["吸油口浸没","%.0f %%"%(100.*tank.pickup)],["供油压力","%.0f %%"%(100.*tank.pressure)],
                ["供油通路","可用" if tank.open else "中断"]])
            if tank.has("supplyLineKg"):
                values.append(["供油管存油","%.3f kg"%tank.supplyLineKg])
                values.append(["连续露空","%.3f s"%tank.supplyDryS])
                if tank.has("fuelAccumulator"):
                    var acc:Dictionary=tank.fuelAccumulator
                    values.append(["燃油蓄压器","%.1f L"%acc.vesselL])
                    values.append(["蓄压器存油","%.3f kg"%acc.kg])
                    values.append(["隔膜气压","%.1f kPa"%acc.pressureKPa])
                    values.append(["充放流量","%+.3f kg/s"%acc.flowKgS])
            if tank.has("collectorLitres"):
                values.append(["集油格容积","%.2f L"%tank.collectorLitres])
                values.append(["翼内分格数",str(tank.wingCells)])
                if tank.has("feedZoneEquivalentL"):
                    values.append(["供油区折合容积","%.1f L"%tank.feedZoneEquivalentL])
                    values.append(["供油舱油量","%.2f kg"%tank.feedTankKg])
                for port in tank.intakeCells:
                    var no:="  %d"%(int(port.cell)+1)
                    values.append([C.UI.text("吸油口浸没")+no,"%.0f %%"%(port.wet*100.)])
                    values.append([C.UI.text("连续露空")+no,"%.3f s"%port.dryS])
                    values.append([C.UI.text("分舱流量")+no,"%+.3f kg/s"%port.transferKgS])
            if tank.has("apparentG"):
                var pull:Array=tank.apparentG
                values.append(["右 / 上 / 后","%+.2f %+.2f %+.2f g"%pull])
            if tank.has("wallM2"):
                values.append_array([["油箱壁破口","%.2f cm²"%(float(tank.wallM2)*10000.)],
                    ["破口流量","%.3f kg/s"%float(tank.wallKgS)]])
            if tank.get("branchKgS",0.)>0.:
                values.append(["供油管外泄","%.4f kg/s"%float(tank.branchKgS)])
        elif tag.begins_with("transfer"):
            var j:=int(tag.trim_prefix("transfer"))-1
            var cells:Array=s.tanks[2].get("chambers",[]) if s.get("tanks",[]).size()>2 else []
            if j>=0 and j<cells.size():
                var wet:Dictionary=cells[j]
                values.append_array([["分舱",str(wet.id)],["本舱余油","%.2f kg"%wet.kg],
                    ["本舱液量","%.1f %%"%(100.*wet.fill)],["分舱流量","%+.3f kg/s"%wet.transferKgS]])
                if wet.has("pickup"):values.append(["吸油口浸没","%.0f %%"%(100.*wet.pickup)])
        elif tag in ["radar","irst"]:
            var powered:bool=s.get(tag,false) and s.powered and remaining>.2
            var observed:=0
            for track in s.get("tracks",[]):
                if track.get(tag,false) and track.age<.25:observed+=1
            values.append_array([["接收机","工作" if powered else "离线"],["本机观测","%d 条"%observed],
                ["母线电压","%.1f V"%s.volts]])
            if tag=="irst":values.append(["冷却","%.1f %%"%(s.cooling*100.)])
        else:
            values.append_array(_supply_readings(tag,s,device))
        if device.get("massKg",0.)>0.:
            values.append_array([["油泵质量" if tag.begins_with("tank") else "设备质量","%.2f kg"%device.massKg],
                ["固定件余量","%.1f %%"%(100.*device.mount)]])
            if device.get("boltMm",0.)>0.:
                values.append(["安装螺栓","4 × Ø%.1f mm"%device.boltMm])
        if device.has("center"):
            var a:Array=device.center
            values.append_array([["横向 / 高度","%+.2f / %+.2f m"%[a[0],a[1]]],["纵向位置","%+.2f m"%a[2]]])
    elif part==-1:
        var detached:=0
        var impaired:=0
        for idx in parts:
            if idx>=VIEW.CREW:continue
            if parts[idx].get("detached",false):detached+=1
            elif VIEW.code(parts[idx])>0:impaired+=1
        values=[["质量加权完整度","%.1f %%"%(100.*data.health)],["当前总质量","%.1f kg"%s.mass],
            ["受损 / 脱落","%d / %d"%[impaired,detached]],["结构断裂","%d 处"%int(s.broken)],
            ["实时过载","%+.2f g"%s.nz],["最大 / 最小","%+.2f / %+.2f g"%[s.get("peakG",s.nz),s.get("minG",s.nz)]],
            ["设计正过载","%.1f g"%s.get("maxG",0.)],
            ["已飞 / 参考","%.1f / %s h"%[s.get("lifeHours",0.),str(int(s.serviceLife)) if s.get("serviceLife",0.)>0. else "—"]],
            ["参考寿命占比","%.1f %%"%(100.*s.get("lifeHours",0.)/s.serviceLife) if s.get("serviceLife",0.)>0. else "未记录"],
            ["机组",""]]
        if data.has("issue"):
            values.push_front(["主要损伤",data.issue])
            if data.has("function_loss"):values.insert(1,["受影响功能",data.function_loss])
            if p.has("finSupport") and minf(p.finSupport[0],p.finSupport[1] if p.finSupport[1]>=0. else 1.)<.995:
                var support:float=.5*(p.finSupport[0]+p.finSupport[1]) if p.finSupport[1]>=0. else p.finSupport[0]
                values.insert(2,["垂尾有效占比","%.1f %%"%(100.*support)])
        if data.destroyed:
            var total:=0
            for n in model_view.piece_counts.values():total+=int(n)
            values.insert(3,["在场残片","%d 件"%total])
    elif part>=VIEW.CREW:
        var tolerance:=float(data.get("tolerance",1.))
        values=[["座位","%02d"%(int(data.seat)+1)],["耐受级别","无限" if tolerance==0. else "%d %%"%roundi(100.*tolerance)],
            ["实时过载","%+.2f g"%data.nz],["最大过载","%+.2f g"%data.high],["最小过载","%+.2f g"%data.low],
            ["意识储备","%.1f %%"%(100.*data.reserve)],["黑视","%.1f %%"%(100.*data.blackout)],
            ["红视","%.1f %%"%(100.*data.redout)],["弹射状态","已离机" if data.ejected else "未离机"]]
        if data.has("authority"):
            values.append_array([["操纵能力","%.1f %%"%(100.*data.authority)],
                ["受伤程度","%.1f %%"%(100.*data.injury)],["缺氧程度","%.1f %%"%(100.*data.hypoxia)]])
    else:
        values=[["部件完整度","%.1f %%"%(data.get("health",1.)*100.)]]
        if data.has("mass"):
            var v:Array=data.load
            var force:=Vector3(v[0],v[1],v[2]).length()
            values.append_array([["脱落质量" if data.detached else "当前质量","%.1f kg"%data.mass],
                ["连接完整度","%.1f %%"%(data.mount*100.)],["结构疲劳","%.2f %%"%(data.fatigue*100.)],
                ["外载荷","%.2f kN"%(force*.001)],["峰值载荷","%.2f g"%data.get("peakG",0.)]])
            if data.has("stress") and not data.detached:
                values.append(["应力 / 屈服","%.1f %%"%(100.*data.stress)])
                values.append(["应力 / 瞬断","%.1f %%"%(100.*data.stress/1.15)])
        if data.get("plastic",0.)>0.:
            values.append(["塑性损失","%.3f %%"%(data.plastic*100.)])
        if data.get("openedM2",0.)>0.:
            values.append(["蒙皮撕开面积",HISTORY.area(float(data.openedM2))])
        if data.has("wearMm3"):
            values.append_array([["累计磨损量","%.3f mm³"%data.wearMm3],
                ["磨损耗功","%.3f J"%data.wearWorkJ],["摩擦热","%.2f J"%data.rubHeatJ]])
        if child<0 and detail in [3,4] and s.has("hydraulics"):
            var line:=detail-3
            if s.has("pressure"):values.append(["主供回路压力","%.1f %%"%(100.*s.pressure[line])])
            values.append_array(_line_readings(s.hydraulics,line))
        if tag=="airframe frames" or (child<0 and detail<3):
            values.append_array([["循环损伤","%.4f %%"%(data.get("cycles",0.)*100.)],["体积应变","%.2f %%"%(data.get("volumetric",0.)*100.)],["破裂单元","%d"%int(data.get("voids",0))]])
        if data.get("destroyed",false):
            values.append(["在场残片","%d 件"%int(model_view.piece_counts.get(part,0))])
        elif detail in [7,8] or (detail>=16 and detail<24):
            var m:=detail-7 if detail<16 else detail-14
            if m<p.motors.size():
                var motor:Array=p.motors[m]
                values.append_array([["低压 / 高压","%.1f / %.1f %%"%[motor[0]*100.,motor[3]*100.]],
                    ["推力","%.2f kN"%(motor[7]*.001)],["耗油率","%.1f kg/h"%motor[5]],["供油压力","%.1f %%"%(s.feed[m]*100.)],
                    ["进水影响","%.0f %%"%(100.*data.get("ingestion",0.))]])
                if m<s.get("engines",[]).size():
                    var route:Dictionary=s.engines[m]
                    if route.has("controlLink"):
                        values.append_array([["油门传动","%.1f %%"%(route.controlLink*100.)],
                            ["计量阀指令","%.1f %%"%(route.meter*100.)],
                            ["供油管完整度","%.1f %%"%(route.feedLink*100.)],
                            ["供油管外泄","%.4f kg/s"%route.lineLossKgS]])
        elif detail>=24 and detail-24<p.mounts.size():
            var attachment:Array=p.mounts[detail-24]
            values.append(["挂载",LABELS.store_title(int(attachment[0]),true)])
            if attachment.size()>=11 and attachment[9]>0.:
                values.append(["剩余外油","%.1f kg"%attachment[8]])
                values.append(["输油流量","%.2f kg/s"%attachment[10]])
        elif detail in [3,4,5,6,9,10,11,12]:
            var side:=(detail-3)%2
            var wing:Array=p.servos[side]
            var channel:=2 if tag=="leading edge" else 0 if detail<5 else 1 if detail<7 else 3 if detail<11 else 4
            var surface_names:=["襟翼","副翼","前缘缝翼","鸭翼" if p.id=="J-10A" else "平尾","方向舵"]
            if p.id=="Mirage-2000-5":
                surface_names[0]="内侧升降副翼"
                surface_names[1]="外侧升降副翼"
            var roll:Array=p.get("ailerons",[[],[]])[side] if channel==1 else []
            if roll.is_empty():values.append([surface_names[channel],"%+.1f°"%rad_to_deg(wing[channel])])
            for k in range(0,roll.size(),3):
                values.append(["内侧副翼" if k==0 else "外侧副翼" if k+3==roll.size() else "中段副翼","%+.1f°"%rad_to_deg(roll[k+2])])
            if detail<7 and p.get("loads",[]).size()>side:
                values.append(["蒙皮损失","%.1f %%"%(100.*data.get("lostSkin",0.))])
                values.append(["单侧升力","%+.2f kN"%(p.loads[side][1]*.001)])
        elif p.has("legs") and (detail in [13,14,15] or (detail>=35 and detail-32<p.legs.size())):
            var i:=detail-32 if detail>=35 else detail-13
            values.append_array([["伸出行程","%.1f %%"%(100.*p.legs[i])],["轮速","%.0f rpm"%(p.wheelRate[i]*60./TAU)],
                ["支柱压缩","%.0f mm"%(p.compression[i]*1000.)],["轮胎温度","%.1f °C"%s.tireC[i]],
                ["支撑载荷","%.2f kN"%(s.gearLoad[i]*.001)]])
            if i<s.get("struts",[]).size() and i<p.get("strutMotion",[]).size() and p.strutMotion[i].size()==4:
                var stroke:Dictionary=s.struts[i]
                values[-3]=["活塞行程","%.0f / %.0f mm"%[1000.*stroke.pistonM,1000.*stroke.strokeM]]
                values.append_array([["轮胎压缩","%.0f mm"%(1000.*stroke.tyreM)],["端部缓冲","%.0f mm"%(1000.*stroke.bufferM)],
                    ["弹性储能","%.1f kJ"%(stroke.springJ*.001)],["阻尼耗散","%.1f kW"%(stroke.lossW*.001)]])
        else:values.append(["进水比例","%.1f %%"%(100.*data.get("water",0.))])
        if data.get("fire",0.)>0.:values.append(["火情","%.1f %%"%(data.fire*100.)])
    var rows:Control=info
    var gap:=minf(51.,(info.size.y-19.-offset)/maxi(1,values.size()))
    if gap<26.:
        var scroll:=ScrollContainer.new()
        scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
        C.place(info,scroll,0.,offset,w,info.size.y-19.-offset)
        rows=Control.new()
        scroll.add_child(rows)
        w-=20.
        gap=31.
        rows.custom_minimum_size=Vector2(w,values.size()*gap)
        offset=0.
    for j in values.size():
        var top:=offset+j*gap
        C.divider(rows,14.,top,w-28.)
        var px:=14 if gap<34. else 16
        C.label(rows,values[j][0],16.,top,w*.43,gap,px,C.MUTED)
        if values[j][0]=="机组":
            var crew:Array=s.get("crew",[])
            _crew_display(rows,Rect2(99. if crew.size()<3 else 66.,top+2.,w-(117. if crew.size()<3 else 77.),gap-5.),crew)
            continue
        var value:=C.label(rows,values[j][1],w*.39,top,w*.61-18.,gap,px+1,C.INK,2)
        value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT

func _combat(x:float,y:float,w:float,h:float)->void:
    battle=Control.new()
    C.place(ui,battle,x,y,w,h)
    _combat_readings()

func _combat_readings()->void:
    if not is_instance_valid(battle):return
    for child in battle.get_children():
        battle.remove_child(child)
        child.queue_free()
    var w:=battle.size.x
    var h:=battle.size.y-10.
    var left:=w*.568
    var x:=left+17.
    var right:=w-x
    var s:Dictionary=packet.state
    var p:Dictionary=packet.own
    var has_tanks:bool=p.get("externalCapacityKg",0.)>0. or tank_details or p.mounts.any(func(a):return int(a[0]) in LABELS.TANK_TYPES)
    var installed:=0
    var total:=0.
    for a in p.mounts:
        if a[1]<=1 and a[0]>0:
            installed+=1
            total+=a[6]
    C.divider(battle,0.,0.,left,h,C.BASE)
    if has_tanks:
        var bw:=minf(119.,(left-202.)*.5)
        for i in 2:
            var switch:=C.button(battle,["本机挂载","副油箱"][i],14.+i*bw,10.,bw-3.,40.,func():
                tank_details=i==1
                _combat_readings(),"selected" if tank_details==(i==1) else "default","",16)
            switch.name=["StoresTab","FuelTab"][i]
    else:C.label(battle,"本机挂载",18.,11.,left-200.,38.,22,C.INK,1)
    var summary:=C.label(battle,"%d 件    %.0f kg"%[installed,total],left-215.,12.,196.,37.,17,C.PALE,2)
    summary.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    if tank_details:_external_readings(p,left,h)
    else:_station_readings(p,s,left,h)
    C.label(battle,"交战记录",x+3.,9.,right-110.,40.,22,C.INK,1)
    C.button(battle,"飞行日志",x+right-111.,9.,110.,38.,_change.bind(4),"ghost","",16)
    var scroll:=ScrollContainer.new()
    C.place(battle,scroll,x,58.,right,h-60.)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    var feed:=VBoxContainer.new()
    feed.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(feed)
    for event in history.logs:
        if event.key not in ["direct","proximity","gun","release","latch","jettison","jettison_tanks","flare","chaff","decoy","arm","radar",
            "irst","power_loss","motor_loss","inert_contact","break_lock","mount_lost","store_break","store_strike","expired","impact","collision","breakup","fire","eject"]:continue
        var card:=Control.new()
        var detail_:=HISTORY.receipt(event,packet)
        var lines:=HISTORY.receipt_rows(detail_.get("lines",PackedStringArray()),right-37.)
        feed.add_child(card)
        var mine:bool=event.actor==packet.slot
        var note:=HISTORY.describe(event,int(packet.slot),packet)
        if not event.has("workJ"):note=("本机   " if mine else "来向   ")+note
        if int(event.weapon)>0:note+="    "+str(event.get("gunName",LABELS.store_title(int(event.weapon))))
        var stack:=C.font().get_string_size(note,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x>right-156.
        var head:=59. if stack else 45.
        card.custom_minimum_size.y=head+10.+lines.size()*25.
        C.divider(card,0.,0.,right-12.)
        C.label(card,HISTORY.event_stamp(event,packet.hz),3.,3.,124.,25. if stack else 47.,14,C.PALE,2)
        var note_w:=right-25. if stack else right-152.
        var caption:=C.label(card,note,3. if stack else 130.,28. if stack else 3.,note_w,28. if stack else 47.,
            preload("res://handbook.gd").point_size(note,C.font(),note_w-4.,16,11),C.INK if mine else C.WARN)
        caption.mouse_filter=Control.MOUSE_FILTER_PASS
        caption.tooltip_text=note+"\n"+"\n".join(lines)
        for k in lines.size():
            var row_px:=preload("res://handbook.gd").point_size(lines[k],C.font(),right-37.,14,11)
            var value:=C.label(card,lines[k],12.,head+25.*k,right-33.,25.,row_px,C.PALE)
            value.set_meta("combat_receipt",true)
    if feed.get_child_count()==0:
        C.divider(battle,x,58.,right)
        C.label(battle,"本架次尚无交战记录",x+3.,69.,right-8.,41.,16,C.MUTED)

func _external_readings(p:Dictionary,left:float,h:float)->void:
    var remaining:=float(p.get("externalFuelKg",0.))
    var capacity:=float(p.get("externalCapacityKg",0.))
    var rate:=float(p.get("externalFlowKgS",0.))
    C.label(battle,"在架外油    /    容量",16.,64.,left*.58,30.,15,C.MUTED)
    C.label(battle,"流入机内",left*.64,64.,left*.32,30.,15,C.MUTED)
    var amount:=C.label(battle,"%.1f / %.1f kg"%[remaining,capacity],16.,96.,left*.61,38.,20,C.PALE,2)
    amount.name="ExternalReading"
    C.label(battle,"%.2f kg/s"%rate,left*.64,96.,left*.34,38.,18,C.INK,2)
    var width:=left-34.
    C.divider(battle,16.,142.,width,5.,C.RULE)
    if capacity>0.:C.divider(battle,16.,142.,width*clampf(remaining/capacity,0.,1.),5.,C.PALE)
    var yy:=162.
    for i in p.mounts.size():
        var a:Array=p.mounts[i]
        var code:=int(a[0])
        if code not in LABELS.TANK_TYPES:continue
        var where_:=PLAN.INVENTORY.role_name(p.id,i)
        var present:bool=int(a[1])<2
        C.label(battle,where_+"    /    "+LABELS.store_title(code,true),16.,yy,width-96.,31.,16,C.INK,1)
        var leak:=float(a[11]) if present and a.size()>11 else 0.
        var status:=C.label(battle,"漏油" if leak>0. else "在架" if present else "已离架",left-109.,yy,90.,31.,15,C.WARN if leak>0. else C.GOOD if present else C.MUTED)
        status.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        var detail_:="—"
        if present and a.size()>=11:
            detail_="%.1f / %.1f kg    %.2f kg/s"%[a[8],a[9],a[10]]
            if leak>0.:detail_+="   漏 %.2f kg/s"%leak
        C.label(battle,detail_,16.,yy+28.,width,31.,15,C.MUTED,2)
        C.divider(battle,16.,yy+63.,width)
        yy+=69.
    if yy==162.:C.label(battle,"当前没有在架副油箱。",16.,yy,width,38.,16,C.MUTED)
    if h-yy>68.:
        var note:=C.label(battle,"流量为当前物理步向机内输送的燃油质量。已离架的油箱不再计入在架容量。",16.,h-66.,width,61.,15,C.MUTED)
        note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART

func _station_readings(p:Dictionary,s:Dictionary,left:float,h:float)->void:
    var rack:=int(s.rack)
    var status:=["在架","解锁中","离架","空挂点","损坏"]
    var col:=(left-36.)*.5
    var pairs:=[0,2,6,4] if p.id=="F-15C" and p.mounts.size()>=8 else [0,2,4] if p.id in ["MiG-29A","J-10A"] else [0,4,2]
    var rows:=["翼内轨","翼外轨","机身前","机身后"] if pairs.size()==4 else ["内","中","外"]
    var meter:Dictionary=s.get("storeMeter",{})
    var split_meter:=left<570.
    var meter_h:=0. if meter.is_empty() else 56. if split_meter else 41.
    var feeds:Array=s.get("combat",{}).get("feeds",[])
    var show_feeds:bool=not feeds.is_empty() and feeds[0].has("heat") and h>=410.
    var row:=minf(77.,(h-184.-meter_h-(38. if show_feeds else 0.))/float(pairs.size()))
    for i in pairs.size():
        for k in 2:
            var slot:int=pairs[i]+k
            if slot>=p.mounts.size():continue
            var station:Array=p.mounts[slot]
            var state:=int(station[1])
            var loaded:=int(station[0])>0 and state<2
            var item:=LABELS.store_title(int(station[0]),true) if loaded else "—"
            var active:=loaded and rack==slot
            var yy:=63.+row*i
            var xx:=14.+(col+8.)*k
            var b:=C.button(battle,"",xx,yy,col,row-7.,_jump_to.bind(24+slot),
                "selected" if active else "default")
            b.disabled=not parts.has(24+slot)
            b.tooltip_text="检查安装部件" if not b.disabled else "无挂载连接"
            C.label(b,"%02d  %s%s"%[slot+1,"左" if not k else "右",rows[i]],11.,1.,col*.44,(row-7.)*.49,14,C.MUTED)
            var px:=clampi(floori(16.*(col-98.)/maxf(1.,C.font(0).get_string_size(item,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)),13,16)
            C.label(b,item,11.,(row-7.)*.42,col-90.,(row-7.)*.51,px,C.INK if loaded else C.MUTED)
            if loaded:b.tooltip_text=item+"    /    "+b.tooltip_text
            var condition:=C.label(b,"已选" if active else status[state],col*.61,1.,col*.39-12.,(row-7.)*.49,14,
                C.WARN if state==4 else C.PALE if active else C.MUTED)
            condition.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            if loaded:
                var mass:=C.label(b,"%.0f kg"%station[6],col*.54,(row-7.)*.42,col*.46-12.,(row-7.)*.51,15,C.MUTED,2)
                mass.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var start:=72.+row*pairs.size()
    if not meter.is_empty():
        var marker:="挂点 %02d    %s    %s"%[int(meter.slot)+1,LABELS.store_title(int(meter.code)),"通电" if meter.active else "待机"]
        C.divider(battle,14.,start,left-28.)
        C.label(battle,marker,14.,start+(2. if split_meter else 4.),left-28. if split_meter else left*.5-16.,25. if split_meter else 32.,15,C.PALE)
        var values_:="%.1f °C   电量 %.1f %%   响应 %.1f %%"%[meter.temperature,100.*meter.charge,100.*meter.reading]
        var line:=C.label(battle,values_,14. if split_meter else left*.5,start+(26. if split_meter else 4.),
            left-28. if split_meter else left*.5-14.,25. if split_meter else 32.,14,C.INK)
        if not split_meter:line.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        line.tooltip_text="挂载演示仪表，随供电和环境变化。可在回放中按物理步查看。"
        start+=meter_h
    if show_feeds:
        var stride:=(left-24.)/feeds.size()
        for i in feeds.size():
            var feed:Dictionary=feeds[i]
            var level:=clampf(float(feed.heat),0.,1.)
            var x:=14.+stride*i
            var area:=stride-6.
            var caption:="%d mm   × %d"%[feed.boreMm,feed.rounds]
            var tone:=C.DANGER if not feed.connected or level>.95 else C.WARN if level>.65 else C.TEAL
            var note:=C.label(battle,caption,x,start,area-55.,25.,15,C.INK,2)
            note.name="GunFeed"+str(i)
            note.mouse_filter=Control.MOUSE_FILTER_PASS
            note.tooltip_text=C.UI.text("供弹组断开") if not feed.connected else "%.1f kJ    %.1f W"%[feed.heatJ*.001,feed.coolingW]
            var status_:="%.0f %%"%(level*100.) if feed.connected else "×"
            C.label(battle,status_,x+area-57.,start,57.,25.,14,tone,2).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            C.divider(battle,x,start+26.,area,3.,C.RULE)
            if level>0.:C.divider(battle,x,start+26.,area*level,3.,tone)
        start+=38.
    var values:=[["机炮余弹","%d"%s.rounds],["热焰弹","%d"%s.flares],["箔条","%d"%s.chaff],
        ["总保险","接通" if s.armed else "安全"],["雷达","供电" if s.radar and s.powered else "关闭"],
        ["本机观测","%d 条"%s.tracks.filter(func(t):return not t.shared).size()]]
    var slot_h:=minf(79.,(h-start-6.)*.5)
    for i in values.size():
        var xx:=16.+(i%3)*(left-25.)/3.
        var yy:=start+(i/3)*slot_h
        C.divider(battle,xx,yy,(left-25.)/3.-7.)
        C.label(battle,values[i][0],xx,yy+3.,left*.29,slot_h*.4,15,C.MUTED)
        C.label(battle,values[i][1],xx,yy+slot_h*.393,left*.29,slot_h*.54,19,C.WARN if i==3 and s.armed else C.INK,2)

func _simulation(x:float,y:float,w:float,h:float)->void:
    C.field(ui,HISTORY.GROUPS,graph_group,x+w-334.,y-61.,149.,45.,func(i):graph_group=i;build())
    C.field(ui,["近 30 秒","近 1 分钟","近 5 分钟"],[30.,60.,300.].find(seconds),x+w-173.,y-61.,173.,45.,
        func(i):seconds=[30.,60.,300.][i];build())
    var logs_w:=clampf(w*.335,321.,437.)
    var gx:=x+w-logs_w
    var plot:=Control.new()
    C.place(ui,plot,x,y+5.,w-logs_w-32.,h-10.)
    plot.draw.connect(history.graph.bind(plot,graph_group,seconds))
    plot.gui_input.connect(func(e):
        if e is InputEventMouseMotion:plot.queue_redraw())
    plot.mouse_exited.connect(plot.queue_redraw)
    C.divider(ui,gx-7.,y,1.,h-7.)
    C.label(ui,"飞行日志",gx+17.,y,logs_w-140.,36.,20,C.INK,1)
    if not online:C.button(ui,"回放",gx+logs_w-100.,y,100.,37.,action.emit.bind("replay",1.),"selected","play--filled",15)
    var scroll:=ScrollContainer.new()
    C.place(ui,scroll,gx+14.,y+48.,logs_w-17.,h-58.)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    var list:=VBoxContainer.new()
    list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(list)
    for event in history.logs:
        var row:=Control.new()
        var detail_:=HISTORY.receipt(event,packet)
        row.custom_minimum_size.y=40. if detail_.is_empty() else 65.
        list.add_child(row)
        C.label(row,HISTORY.event_stamp(event,packet.hz),0.,0.,122.,36.,14,C.PALE,2)
        var text_:=HISTORY.describe(event,int(packet.slot),packet)
        var idx:=int(event.part)
        if idx>=0 and event.key in ["separation","failure","shedding","impact"]:
            text_+=" · "+VIEW.label(idx,packet.own.id)
        var info:=C.label(row,text_,123.,0.,logs_w-155.,36.,14 if event.has("workJ") else 15,C.INK)
        info.tooltip_text=text_
        if not detail_.is_empty():
            var receipt:=C.label(row,detail_.summary,0.,31.,logs_w-45.,26.,14,C.PALE)
            var more:=text_+"    "+str(detail_.model)+"\n"+"\n".join(detail_.lines)
            info.tooltip_text=more
            receipt.tooltip_text=more
            receipt.mouse_filter=Control.MOUSE_FILTER_PASS
        C.divider(row,0.,row.custom_minimum_size.y-1.,logs_w-44.)
    if history.logs.is_empty():C.label(list,"尚无事件",0.,0.,logs_w-36.,44.,16,C.MUTED)

func _weather(x:float,y:float,w:float,h:float)->void:
    var air:=model.air
    var right:=clampf(w*.326,317.,390.)
    var width:=w-right-21.
    var rx:=x+w-right
    var status:=str(mission.get("weather_source","手动天气"))
    C.label(ui,status,x+w-467.,y-60.,465.,45.,15,C.MUTED).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    display=CHART.new()
    display.embedded=true
    display.ground=model.ground
    display.air=air
    display.span=saved_span
    display.offset=saved_offset
    C.place(ui,display,x,y,width,h-68.)
    display.open(model.chart.get_shader_parameter("atlas"),model.fields,model.geo)
    display.layer(4)
    display.coordinates.connect(_readout)
    coords=C.label(ui,"",x,y+h-60.,width-126.,43.,15,C.PALE,2)
    C.button(ui,"本机",x+width-116.,y+h-59.,116.,42.,display.recenter,"default","center--circle",15)
    display.sync(packet)
    display.weather_layer(weather_layer)
    var legend:=C.label(ui,"",x+18.,y+13.,212.,35.,15,C.INK,1)
    legend.add_theme_stylebox_override("normal",C.rect(C.FLOATING,8.))
    var keys:=["垂直云量  ·  模拟","蓝 < 4   黄 9   红 14 km","蓝 2   黄 22   红 38 mm/h"]
    legend.text=keys[weather_layer]
    weather_switch=C.field(ui,["云量","云顶高度","地面降水"],weather_layer,x+width-158.,y+13.,142.,35.,func(i):
        weather_layer=i
        legend.text=keys[i]
        display.weather_layer(i))
    var local:Dictionary=packet.state.get("atmosphere",{})
    var wind:=air.shift_wind
    if packet.state.has("wind"):
        wind=Vector2(-packet.state.wind[1],packet.state.wind[0])
    var wind_from:=fposmod(rad_to_deg(atan2(wind.x,-wind.y)),360.)
    var head:=str(PLAN.WEATHER[int(mission.weather)])
    var cover:=float(local.get("cover",air.local_cover))
    var deck:="无明显云层" if cover<.02 else "%d — %d m"%[local.get("base",air.local_base),local.get("top",air.local_top)]
    var altitude:=float(packet.state.altitude)
    var msl:=float(local.get("msl",mission.get("pressure_msl",1013.25)))
    var field_alt:=float(model.fields[mission.runway].alt)
    var temperature:=float(packet.state.get("tempC",mission.get("temperature",15.-.0065*field_alt)))
    var aboard:=float(packet.state.get("airC",temperature-.0065*(clampf(altitude,0.,11000.)-field_alt)))
    var moon:=air.moon_direction
    var az:=fposmod(rad_to_deg(atan2(moon.x,-moon.z)),360.)
    var lunar:="地平线下" if moon.y<0. else "%03d°  /  %+.1f°"%[roundi(az),rad_to_deg(asin(moon.y))]
    var source:="模拟估算" if not mission.has("wind_east") else "机场格点"
    C.label(ui,head,rx,y,right,42.,24,C.INK,1)
    C.label(ui,source,rx+right-127.,y,127.,42.,15,C.MUTED).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var lines:=[["风向 / 风速","%03d°  %.1f m/s"%[roundi(wind_from),wind.length()] if wind.length()>.1 else "静风"],
        ["当地云底 / 云顶",deck],["局地云量","%d %%"%roundi(cover*100.)],
        ["海平面气压","%.1f hPa"%msl],["本机气温估算","%+.1f °C"%aboard],
        ["太阳高度角","%+.1f°"%rad_to_deg(asin(air.sun_direction.y))],
        ["月面照明","%.1f %%"%(air.phase*100.)],["月方位 / 高度",lunar]]
    if not local.is_empty():
        lines.insert(3,["降水强度","%.1f mm/h"%local.rain])
        lines.insert(4,["垂直气流","%+.1f m/s"%packet.state.wind[2]])
        # Old recordings have only the previous synthetic shear channel.
        if local.has("wingWindDelta"):
            lines.insert(5,["翼尖法向风差","%+.2f m/s"%local.wingWindDelta])
    if packet.state.has("humidity"):
        lines.insert(4,["本机相对湿度估算","%.1f %%"%(packet.state.humidity*100.)])
    elif mission.has("humidity"):lines.insert(4,["场面相对湿度","%d %%"%roundi(mission.humidity)])
    var gap:=minf(51.,(h-70.)/lines.size())
    for i in lines.size():
        var top:=y+54.+i*gap
        C.divider(ui,rx,top,right)
        var caption:=C.label(ui,lines[i][0],rx,top,right*.47,gap,16,C.MUTED)
        if lines[i][0]=="翼尖法向风差":
            caption.tooltip_text="沿机体上方的风速分量，左翼尖减右翼尖。正值表示左侧更强。"
            caption.mouse_filter=Control.MOUSE_FILTER_PASS
        C.label(ui,lines[i][1],rx+right*.4,top,right*.6,gap,17,C.INK,2).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
