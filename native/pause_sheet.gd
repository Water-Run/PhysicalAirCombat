# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const CHART=preload("res://navmap.gd")
const LABELS=preload("res://designations.gd")
const PLAN=preload("res://home.gd")
const VIEW=preload("res://inspection.gd")
const HISTORY=preload("res://flight_history.gd")
const INTERESTS:=["自动","飞行","机体","动力","导航","天气"]
var history:HISTORY
var scene:Node
var tab:=0
var interest:=0
var detail:=0
var model_view:VIEW
var info:Control
var detail_choice:OptionButton
var part_numbers:Array=[]
var profiles:Array=[]
var lattice:PackedFloat32Array
var parts:Dictionary={}
var graph_group:=0
var seconds:=60.
var overview:Control
var saved_offset:=Vector2.ZERO
var saved_span:=81000.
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
    detail=maxi(0,VIEW.warning(parts))
    mouse_filter=Control.MOUSE_FILTER_STOP
    resized.connect(build)
    build()

func _layer(index:int)->void:
    layer_idx=index
    display.layer(index)

func _setting(key:String,value)->void:
    options[key]=value
    action.emit("apply_settings",1.)

func _toggle(key:String)->void:
    _setting(key,not options[key])
    build()

func _readout(value:String)->void:
    if is_instance_valid(coords):coords.text=value

func _controls(x:float,y:float,w:float)->void:
    var resume:=C.button(ui,"继续飞行",x,y,w,55.,action.emit.bind("pause",1.),"primary","play--filled",20)
    resume.alignment=HORIZONTAL_ALIGNMENT_LEFT
    if not quick:resume.grab_focus()
    var items:=[["restart","重新开始","renew"],["help","操纵指南","help"],
        ["configure_inputs","外设与按键","keyboard"],["quick","快速设置","settings--adjust"],["exit","返回主菜单","arrow--left"]]
    for i in items.size():
        var item:Array=items[i]
        var btn:=C.button(ui,item[1],x,y+57.+i*52.,w,50.,action.emit.bind(item[0],1.) if i!=3 else _quick,
            "selected" if i==3 and quick else "default",item[2],18)
        btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
        btn.disabled=online and i==0

func _quick()->void:
    quick=not quick
    build()

func _configuration(x:float,y:float,w:float)->void:
    C.label(ui,"快速设置",x,y,w,45.,25,C.INK,1)
    C.button(ui,"返回航图",x+w-160.,y,160.,44.,_quick,"default","map",16)
    var half:=(w-25.)*.5
    C.label(ui,"模拟声场",x,y+74.,half,27.,16,C.MUTED)
    C.field(ui,["静音","25 %","50 %","75 %","100 %"],roundi(options.volume*4.),x,y+108.,half,47.,
        func(i):_setting("volume",i*.25))
    C.label(ui,"机外视角的舱内反馈声",x+half+25.,y+74.,half,27.,16,C.MUTED)
    C.field(ui,["真实","座舱"],int(options.external_cabin),x+half+25.,y+108.,half,47.,
        func(i):_setting("external_cabin",bool(i)))
    var items:=[["head_motion","座舱振动与过载位移"],["all_vision","机外视角也显示红视和黑视"],["axes","操纵轴"],["taa","时间抗锯齿"]]
    for i in items.size():
        var key:String=items[i][0]
        var enabled:bool=options[key]
        var row:=y+180.+i*60.
        C.divider(ui,x,row,w)
        C.label(ui,items[i][1],x,row+5.,w-160.,49.,18)
        C.button(ui,"已启用" if enabled else "关闭",x+w-141.,row+9.,141.,42.,_toggle.bind(key),
            "active" if enabled else "default","checkmark" if enabled else "",16)

func build()->void:
    if model==null or packet.is_empty() or size.y<320.:return
    if is_instance_valid(display):
        saved_offset=display.offset
        saved_span=display.span
    display=null
    model_view=null
    if is_instance_valid(ui):
        remove_child(ui)
        ui.queue_free()
    ui=Control.new()
    C.full(self,ui)
    var width:=minf(size.x-106.,1592.)
    var height:=minf(size.y-92.,953.)
    var x:=(size.x-width)*.5
    var y:=(size.y-height)*.5
    var rail:=clampf(width*.255,345.,395.)
    var right:=x+rail+29.
    var w:=width-rail-58.
    C.divider(ui,0.,0.,size.x,size.y,Color("06090cba"))
    C.divider(ui,x,y,width,height,C.PANEL)
    C.divider(ui,x,y,rail,height,C.BASE)
    C.divider(ui,x,y,rail,4.,C.BLUE)
    C.label(ui,"联机菜单" if online else "飞行暂停",x+24.,y+20.,rail-48.,56.,34,C.INK,1)
    var tag:=LABELS.title(str(packet.own.id),int(options.naming))
    C.label(ui,tag,x+26.,y+86.,rail-42.,34.,20,C.PALE,2)
    C.label(ui,PLAN.MISSION[int(mission.scenario)]+("  ·  房间仍在运行" if online else "  ·  模拟时间已冻结"),
        x+26.,y+124.,rail-43.,29.,16,C.MUTED)
    _controls(x,y+163.,rail)
    overview=Control.new()
    C.place(ui,overview,x+22.,y+494.,rail-44.,height-603.)
    _overview()
    var runway:Dictionary=model.fields[int(mission.runway)]
    C.label(ui,str(runway.name),x+26.,y+height-99.,rail-36.,33.,18)
    C.label(ui,"%s     RWY %s     %03d°"%[runway.id,runway.end,runway.heading],x+26.,y+height-58.,rail-28.,32.,16,C.MUTED,2)
    var table_y:=y+height-193.
    for i in 4:
        var kind:="nav" if not quick and tab==i else "ghost"
        C.button(ui,["航图","机体","模拟","天气"][i],right+(i*114.),y+15.,114.,48.,_change.bind(i),kind,
            ["map","plane","connection-signal","cloud"][i],18)
    if quick:
        _configuration(right,y+81.,w)
    elif tab==1:
        _structure(right,y+78.,w,table_y-y-88.)
    elif tab==2:
        _simulation(right,y+78.,w,table_y-y-88.)
    elif tab==3:
        _weather(right,y+78.,w,table_y-y-88.)
    else:
        C.field(ui,CHART.LAYERS,layer_idx,right+w-420.,y+16.,205.,45.,_layer)
        display=CHART.new()
        display.embedded=true
        display.ground=model.ground
        display.air=model.air
        display.offset=saved_offset
        display.span=saved_span
        C.place(ui,display,right,y+78.,w,table_y-y-144.)
        display.open(model.chart.get_shader_parameter("atlas"),model.fields,model.geo)
        display.track=model.track.duplicate()
        display.last=model.last
        display.coordinates.connect(_readout)
        display.layer(layer_idx)
        coords=C.label(ui,"",right,table_y-57.,w*.53,40.,16,C.PALE,2)
        var tip:=C.label(ui,"拖动平移    滚轮缩放    双击回中",right+w*.53,table_y-57.,w*.47,40.,15,C.MUTED)
        tip.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        for i in 2:
            var factor:=.71 if i==0 else 1./.71
            C.button(ui,"+" if i==0 else "−",right+w-204.+i*53.,y+16.,51.,45.,
                func():display.zoom_at(factor,display.size*.5),"default","",21)
        C.button(ui,"本机",right+w-98.,y+16.,98.,45.,display.recenter,"default","center--circle",15)
        display.sync(packet)
    stats=Control.new()
    C.place(ui,stats,right,table_y,w,180.)
    _telemetry()

func sync(data:Dictionary)->void:
    packet=data
    if not quick and is_instance_valid(display):display.sync(data)
    if data.state.time-last_update>.32:
        _snapshot()
        _overview()
        _telemetry()
        if is_instance_valid(model_view):
            model_view.inventory=parts
            model_view.mesh.pose(packet.own,packet.state.time,packet.state)
            _select_part(detail)

func _telemetry()->void:
    if not is_instance_valid(stats):return
    for old in stats.get_children():old.queue_free()
    var p:Dictionary=packet.state
    last_update=float(p.time)
    var w:=stats.size.x
    var minutes:=floori(fposmod(float(mission.hour)*60.+float(p.time)/60.,1440.))
    var weather:=str(PLAN.WEATHER[int(mission.weather)])
    var damage:="结构完整" if int(p.broken)==0 else "%d 处断裂"%int(p.broken)
    if p.get("water",false):damage=("迫降  " if p.get("ditched",false) else "入水  ")+"%d L"%int(p.floodedLitres)
    var cells:=[["天气 / 当地时间","%s   %02d:%02d"%[weather,minutes/60,minutes%60]],
        ["真空速","%d km/h"%roundi(p.tas*3.6)],["气压高度","%d m"%roundi(p.altitude)],["航向","%03d°"%roundi(p.heading)],
        ["机体",damage],["燃油","%d kg"%roundi(p.fuel)],["母线电压","%.1f V"%p.volts],["液压  1 / 2","%d / %d %%"%[p.pressure[0]*100,p.pressure[1]*100]]]
    for i in cells.size():
        var x:=(i%4)*w*.25
        var y:=(i/4)*87.
        C.divider(stats,x,y,w*.25)
        C.label(stats,cells[i][0],x,y+9.,w*.25-8.,24.,15,C.MUTED)
        C.label(stats,cells[i][1],x,y+36.,w*.25-8.,37.,20,C.WARN if i==4 and p.broken>0 else C.INK,2)

func _snapshot()->void:
    var rows:Array=[]
    if scene.physical!=null:
        var result:Variant=JSON.parse_string(scene.physical.exchange(JSON.stringify({"op":"inspection","slot":int(packet.slot)})))
        if result is Dictionary and result.get("ok",false):rows=result.members
    profiles=scene.ownship.asset.get_meta("profiles",[])
    lattice=scene.ownship.last_lattice
    parts=VIEW.group_data(packet,rows)
    part_numbers=parts.keys()
    part_numbers.sort()

func _change(index:int)->void:
    tab=index
    quick=false
    build()

func _choose(index:int)->void:
    interest=index
    _overview()

func _overview()->void:
    if not is_instance_valid(overview):return
    for child in overview.get_children():
        overview.remove_child(child)
        child.queue_free()
    var s:Dictionary=packet.state
    var alert:=VIEW.warning(parts)
    var attention:=interest
    var engine_fault:=false
    for motor in packet.own.motors:
        if motor[6]<.5:engine_fault=true
    if attention==0:
        if alert>=0 or s.get("water",false):attention=2
        elif engine_fault or s.lowFuel or (not s.wow and s.volts<15.):attention=3
        elif s.approach or s.get("gearDown",false) and s.agl<450. and not s.wow:attention=4
        else:attention=1
    var w:=overview.size.x
    var h:=overview.size.y
    C.divider(overview,0,0,w,1.)
    var head:="自动 · "+str(INTERESTS[attention]) if interest==0 else "关注 · "+str(INTERESTS[attention])
    C.button(overview,head,0.,6.,w-114.,41.,_choose.bind((interest+1)%INTERESTS.size()),"ghost","",16).tooltip_text="单击轮换关注项"
    for i in INTERESTS.size():
        var dot:=C.button(overview,"",w-114.+i*19.,9.,19.,33.,_choose.bind(i),"ghost","",12)
        dot.tooltip_text=INTERESTS[i]
        dot.add_theme_stylebox_override("normal",C.rect(Color.TRANSPARENT,0.))
        C.divider(dot,3.,14.,13.,4.,C.PALE if interest==i else C.RULE)
    var rows:Array=[]
    var current:=floori(fposmod(float(mission.hour)*60.+float(s.time)/60.,1440.))
    if attention==2:
        var part:=maxi(0,alert)
        var btn:=C.button(overview,"",0.,48.,w,h-54.,_jump_to.bind(part),"dark","")
        btn.tooltip_text="打开机体并检查"+VIEW.label(part,packet.own.id)
        C.label(btn,"机体正常" if alert<0 else VIEW.label(part,packet.own.id)+"   ·   "+VIEW.status_text(parts[part]),
            14.,2.,w-47.,32.,17,VIEW.OK if alert<0 else VIEW.tint(parts[part]),1)
        C.label(btn,"↗",w-31.,2.,26.,31.,17,C.MUTED)
        var height:=maxf(64.,h-100.)
        VIEW.icon(btn,profiles,parts,0,Rect2(10.,37.,(w-23.)*.512,height))
        VIEW.icon(btn,profiles,parts,1,Rect2(w*.55,39.,w*.4,height-4.))
        return
    if attention==1:
        rows=[["真空速","%d km/h"%roundi(s.tas*3.6)],["剩余燃油","%d kg"%roundi(s.fuel)],
            ["当地时间","%02d:%02d"%[current/60,current%60]],["飞行时长",HISTORY.stamp(s.time)]]
    elif attention==5:
        var air:=model.air
        var wind:=air.shift_wind
        rows=[["天气",PLAN.WEATHER[int(mission.weather)]],["风速","%.1f m/s"%wind.length()],
            ["云底","%d m"%air.base_height if air.weather_cover>.01 else "晴空"],["月面照明","%d %%"%roundi(air.phase*100.)]]
    elif attention==3:
        rows=[["燃油","%d kg"%roundi(s.fuel)],["母线","%.1f V"%s.volts]]
        for i in mini(2,packet.own.motors.size()):
            var e:Array=packet.own.motors[i]
            var water:bool=float(s.get("ingestion",[0.,0.])[i])>.1
            rows.append(["发动机 %d"%(i+1),"进水" if water else "%.1f %%"%(100.*e[0])])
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
    _change(1)

func _structure(x:float,y:float,w:float,h:float)->void:
    var b:=clampf(w*.31,306.,376.)
    var left:=w-b-15.
    C.divider(ui,x,y,left,h-45.,Color("10161d"))
    for i in 12:C.divider(ui,x+left*(i+.5)/12.,y,1.,h-45.,Color("a5d5ef0a"))
    for i in 8:C.divider(ui,x,y+(h-45.)*(i+.5)/8.,left,1.,Color("a5d5ef0a"))
    model_view=VIEW.new()
    C.place(ui,model_view,x,y,left,h-45.)
    model_view.open(packet,parts,lattice,detail)
    model_view.picked.connect(_select_part)
    var order:=[VIEW.OK,VIEW.HURT,VIEW.WET,VIEW.FIRE,VIEW.LOST]
    for i in order.size():
        var pos:=x+15.+i*(left-25.)/5.
        C.divider(ui,pos,y+15.,11.,11.,order[i])
        C.label(ui,["正常","受损","进水","起火","脱落"][i],pos+19.,y+5.,77.,31.,15,order[i])
    C.label(ui,"拖动旋转    滚轮缩放    点击检查    再点选择内层",x,y+h-41.,left,36.,15,C.MUTED)
    var names:Array=[]
    for item in part_numbers:names.append(VIEW.label(item,packet.own.id))
    detail_choice=C.field(ui,names,part_numbers.find(detail),x+w-b,y-61.,b,45.,
        func(i):_select_part(part_numbers[i]))
    info=Control.new()
    C.place(ui,info,x+w-b,y,b,h)
    _select_part(detail)

func _select_part(part:int)->void:
    if not parts.has(part):return
    detail=part
    model_view.select(detail)
    detail_choice.select(part_numbers.find(detail))
    for child in info.get_children():child.queue_free()
    var data:Dictionary=parts[detail]
    var w:=info.size.x
    C.divider(info,0.,0.,w,info.size.y-12.,C.BASE)
    C.label(info,VIEW.label(detail,packet.own.id),16.,14.,w-105.,39.,23,C.INK,1)
    C.label(info,VIEW.status_text(data),w-73.,15.,70.,36.,18,VIEW.tint(data),1)
    var values:=[["完整度","%.1f %%"%(data.get("health",1.)*100.)]]
    if data.has("mass"):
        var v:Array=data.load
        var force:=Vector3(v[0],v[1],v[2]).length()
        values.append_array([["当前质量","%.1f kg"%data.mass],["连接完整度","%.1f %%"%(data.mount*100.)],
            ["结构疲劳","%.2f %%"%(data.fatigue*100.)],["外载荷","%.2f kN"%(force*.001)]])
    if detail in [7,8] and detail-7<packet.own.motors.size():
        var motor:Array=packet.own.motors[detail-7]
        values.append_array([["低压转子","%.1f %%"%(motor[0]*100.)],["推力","%.2f kN"%(motor[7]*.001)],
            ["进水影响","%.0f %%"%(100.*data.get("ingestion",0.))]])
    elif detail>=24:
        values.append(["挂载",LABELS.STORES[int(packet.own.mounts[detail-24][0])]])
    elif detail in [3,4,5,6]:
        var wing:Array=packet.own.servos[(detail-3)%2]
        values.append(["舵面","%+.1f°"%rad_to_deg(wing[0 if detail<5 else 1])])
    else:
        values.append(["进水比例","%.1f %%"%(100.*data.get("water",0.))])
    values.append(["火情","%.1f %%"%(data.get("fire",0.)*100.)])
    var gap:=minf(51.,(info.size.y-94.)/values.size())
    for j in values.size():
        var top:=67.+j*gap
        C.divider(info,14.,top,w-28.)
        C.label(info,values[j][0],16.,top,w*.42,gap,16,C.MUTED)
        var value:=C.label(info,values[j][1],w*.4,top,w*.6-18.,gap,17,C.INK,2)
        value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT

func _simulation(x:float,y:float,w:float,h:float)->void:
    C.field(ui,HISTORY.GROUPS,graph_group,x+w-334.,y-61.,149.,45.,func(i):graph_group=i;build())
    C.field(ui,["近 30 秒","近 1 分钟","近 5 分钟"],[30.,60.,300.].find(seconds),x+w-173.,y-61.,173.,45.,
        func(i):seconds=[30.,60.,300.][i];build())
    var logs_w:=clampf(w*.308,282.,380.)
    var gx:=x+w-logs_w
    var plot:=Control.new()
    C.place(ui,plot,x,y+5.,w-logs_w-32.,h-10.)
    plot.draw.connect(history.graph.bind(plot,graph_group,seconds))
    plot.gui_input.connect(func(e):
        if e is InputEventMouseMotion:plot.queue_redraw())
    plot.mouse_exited.connect(plot.queue_redraw)
    C.divider(ui,gx-7.,y,1.,h-7.)
    C.label(ui,"飞行日志",gx+17.,y,logs_w-32.,36.,20,C.INK,1)
    var scroll:=ScrollContainer.new()
    C.place(ui,scroll,gx+14.,y+48.,logs_w-17.,h-58.)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    var list:=VBoxContainer.new()
    list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(list)
    for event in history.logs:
        var row:=Control.new()
        row.custom_minimum_size.y=40.
        list.add_child(row)
        C.label(row,HISTORY.stamp(event.tick/120.),0.,0.,73.,36.,15,C.PALE,2)
        var text_:String=HISTORY.EVENTS.get(event.key,event.key)
        var idx:=int(event.part)
        if idx>=0 and event.key in ["separation","failure","shedding","impact"]:
            text_+=" · "+VIEW.label(idx,packet.own.id)
        C.label(row,text_,73.,0.,logs_w-114.,36.,16,C.INK)
        C.divider(row,0.,39.,logs_w-44.)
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
    C.label(ui,"实时云图  /  模拟",x+18.,y+13.,252.,32.,17,C.INK,1).add_theme_stylebox_override("normal",C.rect(Color("10161ad2"),8.))
    var wind:=air.shift_wind
    var wind_from:=fposmod(rad_to_deg(atan2(wind.x,-wind.y)),360.)
    var head:=str(PLAN.WEATHER[int(mission.weather)])
    var deck:="无明显云层" if air.weather_cover<.02 else "%d — %d m"%[air.base_height,air.top_height]
    var altitude:=float(packet.state.altitude)
    var msl:=float(mission.get("pressure_msl",1013.25))
    var field_alt:=float(model.fields[mission.runway].alt)
    var temperature:=float(mission.get("temperature",15.-.0065*field_alt))
    var aboard:=temperature-.0065*(clampf(altitude,0.,11000.)-field_alt)
    var moon:=air.moon_direction
    var az:=fposmod(rad_to_deg(atan2(moon.x,-moon.z)),360.)
    var lunar:="地平线下" if moon.y<0. else "%03d°  /  %+.1f°"%[roundi(az),rad_to_deg(asin(moon.y))]
    var source:="模拟估算" if not mission.has("wind_east") else "机场格点"
    C.label(ui,head,rx,y,right,42.,24,C.INK,1)
    C.label(ui,source,rx+right-127.,y,127.,42.,15,C.MUTED).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var lines:=[["风向 / 风速","%03d°  %.1f m/s"%[roundi(wind_from),wind.length()] if wind.length()>.1 else "静风"],
        ["云层海拔",deck],["云量参数","%d %%"%roundi(air.weather_cover*100.)],
        ["海平面气压","%.1f hPa"%msl],["本机气温估算","%+.1f °C"%aboard],
        ["太阳高度角","%+.1f°"%rad_to_deg(asin(air.sun_direction.y))],
        ["月面照明","%.1f %%"%(air.phase*100.)],["月方位 / 高度",lunar]]
    if mission.has("humidity"):lines.insert(4,["场面相对湿度","%d %%"%roundi(mission.humidity)])
    var gap:=minf(51.,(h-70.)/lines.size())
    for i in lines.size():
        var top:=y+54.+i*gap
        C.divider(ui,rx,top,right)
        C.label(ui,lines[i][0],rx,top,right*.47,gap,16,C.MUTED)
        C.label(ui,lines[i][1],rx+right*.4,top,right*.6,gap,17,C.INK,2).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
