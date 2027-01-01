# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const AIRCRAFT_GUIDE=preload("res://aircraft_guide.gd")
const AIRFIELD_GUIDE=preload("res://airfield_guide.gd")
const TASK=preload("res://mission_types.gd")
const START_PROFILE=preload("res://start_profile.gd")
const MISSION:=TASK.CN
static var WEATHER:Array=preload("res://weather_kinds.gd").NAMES
const STORES:=["标准制空","近距制空","对地挂载","无外挂"]
const INVENTORY=preload("res://aircraft_inventory.gd")
# Older command tools may ask for the fallback before a catalogue exists.
# No unverified pilot id is available at that point.
const FIGHTERS:=[]
const CARD=preload("res://module_card.gd")
const ILLUSTRATION=preload("res://scenery_mark.gd")
const TABS:=["开始","联机","组件","设置","手册","场景","配置","","","测试"]
const PLACES:=[["福州 · 闽江",26.042,119.302,870.],["长乐 · 海岸",25.942,119.672,1260.],
    ["永泰 · 大樟溪",25.858,118.93,1460.],["平潭 · 海峡",25.507,119.79,1600.],
    ["台北 · 盆地",25.08,121.515,1760.],["玉山 · 山脉",23.51,120.91,4720.]]
const LABELS=preload("res://designations.gd")
const RIG=preload("res://rig.gd")
const FIT=preload("res://loadout.gd")
const MAPS=preload("res://map_packages.gd")
const INFO=preload("res://map_info.gd")
const ZONES=preload("res://ephemeris.gd")
var runtime:RefCounted
var manual_item:=0
var inspection:=0
var label_page:=0
var template_slot:=0
var tank_page:=false
var gun_page:=false
var external_percent:HSlider
var external_value:SpinBox
var external_caption:Label
var load_total:Label
var load_balance:Label
var live:=false
var connection_status:="正在同步天气"
signal plan_changed(field:String)
signal navigated
var bay:SubViewport
var location:=""
var origin_point:Array=[]
var forecast:=""
var time_of_day:=12.
var site_index:=0
var expanded_map:=false
var expanded_fleet:=true
var preview_axes:=Vector3.ZERO
const VIEW:=["外观","座舱","仪表","正上","正侧","正前"]
signal launch
signal roster_launch(plan:Dictionary,editor:Control)
signal run_trial(values:Dictionary)
signal tour_requested(runway:int)
var trial:Dictionary={}
var trial_stores:=preload("res://trial_stores.gd").new()
var task_state:Dictionary={}
var map_selected:=false
signal connect_room(url:String,key:String,role:String,seat:int,callsign:String)
signal preview(model:String,view:int)
signal preview_display_changed(index:int)
var preview_display:=0
signal center_view
signal settings_changed
signal configure_inputs
signal open_agent
signal leave
signal notice(text:String)
var dsh:Node
var config:Dictionary
var preferences:Dictionary
var fields:Array
var catalog:Array=[]
var section:=0
var display:=0
const DEFAULT_AIRCRAFT:="MiG-29A"
var model:=DEFAULT_AIRCRAFT
var width_:=488.
var side:=0.
var ready_ui:=false
var charts:Dictionary={}
var aircraft_options:Array=[]
var music_cache:=.25
var connection:={"url":"ws://127.0.0.1:8777","key":"","role":"pilot","slot":0,"name":"Pilot"}
var page:Control
var view_area:Control
var note:Label
var primary:Button
var drag:=false
var drag_delta:=Vector2.ZERO
var wheel:=0.
var closing:=false

const SIM_DEFAULTS:={"pilotTolerance":1.,"crewInjury":1,"environmentRate":1.,"assistLevel":2,"initialHealth":1.,
    "lifeHours":0.,"wearMode":0,"reliability":0,"flightConvenience":false}
const TOLERANCE:=[1.,.85,.5,1.5,2.5,0.]
const CLOCK_SPEED:=[0.,.5,1.,3.,10.,60.,200.]
# Stable stored IDs keep existing controls and recordings intact.
const HELP_LEVELS:=[0,3,4,1,5,6,2]
const HELP_NAMES:=["直接操纵","自动配平","最小增稳","增稳","增稳与过载保护 Ⅰ","增稳与过载保护 Ⅱ","增稳与过载保护 Ⅲ"]

func _assist_field(x:float,y:float,w:float,h:float)->void:
    var choice:=C.field(page,HELP_NAMES,maxi(0,HELP_LEVELS.find(int(config.assistLevel))),x,y,w,h,
        func(i):_value("assistLevel",HELP_LEVELS[i]))
    choice.name="FlightAssist"
    choice.tooltip_text="Ⅰ 机体限制    Ⅱ 增加余量    Ⅲ 同时考虑飞行员状态"
    for i in HELP_LEVELS.size():choice.set_item_metadata(i,HELP_LEVELS[i])
    choice.add_theme_font_size_override("font_size",15 if w>=180. else 13)

var flight_options:=false
var appearance_open:=false
var language_open:=false
const CARD_INFO=preload("res://performance_card.gd")
var performance:CARD_INFO
var mode_buttons:Array[Button]=[]
# The components page shows either airframes or installed maps. The airframe,
# its view and its display mode stay as they were while maps are open.
var showing_maps:=false
var map_index:=0
var map_field:=-1
var map_layer:=1
var map_view:Control
var map_rows:Dictionary={}
var fuel_slider:HSlider
var fuel_kg:LineEdit
var fuel_caption:Label
var fuel_edited:=false
# This is a stand-only load. Leaving the showroom returns to flight-plan fuel.
var exhibit_fill:=-1.
var tip_readout:Label

func _value(key:String,v:Variant)->void:
    config[key]=v
    preferences[key]=v
    if key=="assistLevel":config.assist=int(v)>0
    settings_changed.emit()

func _toggle(key:String)->void:
    if key in SIM_DEFAULTS:_value(key,not bool(preferences[key]))
    else:
        preferences[key]=not bool(preferences[key])
        settings_changed.emit()
    redraw_page()

func _numeric(key:String,x:float,y:float,w:float,minimum:float,maximum:float,suffix:String,scale:=1.)->void:
    var box:=SpinBox.new()
    box.name=key
    box.min_value=minimum
    box.max_value=maximum
    box.step=1.
    box.value=float(config[key])*scale
    box.suffix=suffix
    box.value_changed.connect(func(v):_value(key,float(v)/scale))
    box.get_line_edit().add_theme_font_override("font",C.font(2))
    box.get_line_edit().add_theme_font_size_override("font_size",17)
    C.place(page,box,x,y,w,46.)

func _physics_options(x:float,w:float)->void:
    var cell:=(w-14.)*.5
    var b:=x+cell+14.
    C.label(page,"机体初始状态",x,180.,w,42.,22,C.INK,1)
    var spec:Dictionary=charts[config.aircraft].get("service",{})
    var automatic:bool=config.wearMode>0
    _focus_mark("wearMode",b,178.,cell,44.)
    C.field(page,["手动指定","随机状态","随机 · 临近退役"],config.wearMode,b,178.,cell,44.,
        func(i):_value("wearMode",i);redraw_page())
    _field_title("初始健康度",x,243.,cell)
    _field_title("部件可靠性",b,243.,cell)
    _focus_mark("initialHealth",x,243.,cell,76.)
    _focus_mark("reliability",b,243.,cell,76.)
    if automatic:C.label(page,"按使用情况抽取",x,273.,cell,46.,17,C.PALE)
    else:_numeric("initialHealth",x,273.,cell,1.,100.,"%",100.)
    C.field(page,["绝对可靠","真实","高故障率","极不可靠"],config.reliability,b,273.,cell,46.,
        func(i):_value("reliability",i))
    _field_title("已飞小时",x,345.,cell)
    _field_title("设计寿命  ·  "+LABELS.short_name(config.aircraft),b,345.,cell)
    _focus_mark("lifeHours",x,345.,cell,76.)
    if automatic:C.label(page,"随机 · 临近退役" if config.wearMode==2 else "随机 · 全寿命区间",x,375.,cell,46.,17,C.PALE)
    else:_numeric("lifeHours",x,375.,cell,0.,300000.,"h")
    var duration:="暂缺" if spec.is_empty() else "%d h   ·   %s"%[int(spec.hours),"估算" if spec.get("estimated",true) else "机型资料"]
    C.label(page,duration,b,375.,cell,46.,18,C.PALE,2)
    C.label(page,"寿命影响疲劳和剩余强度。绝对可靠仅关闭随机故障。",x,433.,w,36.,16,C.MUTED)
    C.divider(page,x,492.,w)
    C.button(page,"恢复机体默认值",x,524.,222.,47.,func():
        for key in ["wearMode","initialHealth","reliability","lifeHours"]:_value(key,SIM_DEFAULTS[key])
        redraw_page(),"secondary","renew",16)
    C.label(page,"变更将在下一次飞行生效",x+249.,524.,w-249.,47.,16,C.PALE)

func _pilot_select(x:float,y:float,w:float)->void:
    var field:=C.field(page,["标准","85 %","50 %","150 %","250 %","无限"],
        TOLERANCE.find(config.pilotTolerance),x,y,w,46.,func(i):_value("pilotTolerance",TOLERANCE[i]))
    field.tooltip_text="飞行员过载耐受。机体仍会受载。"

func _set_fuel(kg:float,notify:bool)->void:
    var capacity:=float(charts[model].fuel_capacity_kg)
    config.fuel=clampf(kg/capacity,0.,1.)
    if is_instance_valid(fuel_slider):
        fuel_slider.set_value_no_signal(config.fuel*100.)
        fuel_caption.text="内油   %.1f %%"%(config.fuel*100.)
        fuel_kg.text=("%.3f"%(capacity*config.fuel)).rstrip("0").rstrip(".")
    if is_instance_valid(performance):performance.update_mass(config.fuel)
    if notify:preview.emit(model,display)

func _commit_kg(text:String)->void:
    if not is_instance_valid(fuel_kg) or not fuel_kg.is_inside_tree():return
    var raw:=text.strip_edges().trim_suffix("kg").strip_edges()
    var current:float=charts[model].fuel_capacity_kg*config.fuel
    var changed:=fuel_edited
    fuel_edited=false
    if not raw.is_valid_float() or not is_finite(raw.to_float()):
        _set_fuel(current,changed)
        return
    _set_fuel(raw.to_float(),changed or absf(current-raw.to_float())>.0005)

func _fuel_control(x:float,w:float)->void:
    var capacity:=float(charts[model].fuel_capacity_kg)
    var offset:=-11. if size.y<820. else 0.
    fuel_caption=C.label(page,"",x,139.+offset,w*.61,27.,16,C.MUTED)
    fuel_slider=HSlider.new()
    fuel_slider.name="FuelPercent"
    fuel_slider.min_value=0
    fuel_slider.max_value=100
    fuel_slider.step=.01
    fuel_slider.value_changed.connect(func(percent):_set_fuel(capacity*percent/100.,not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)))
    fuel_slider.drag_ended.connect(func(changed):
        if changed:preview.emit(model,display))
    C.place(page,fuel_slider,x,177.+offset,w-163.,30.)
    fuel_kg=LineEdit.new()
    fuel_kg.name="FuelKg"
    fuel_kg.select_all_on_focus=false
    fuel_kg.virtual_keyboard_type=LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
    fuel_kg.alignment=HORIZONTAL_ALIGNMENT_RIGHT
    fuel_kg.add_theme_font_override("font",C.font(2))
    fuel_kg.add_theme_font_size_override("font_size",18)
    fuel_kg.text_submitted.connect(func(v):_commit_kg(v);fuel_kg.release_focus())
    fuel_edited=false
    var entry:=fuel_kg
    fuel_kg.text_changed.connect(func(v:String):
        if entry!=fuel_kg:return
        var raw:=v.strip_edges().trim_suffix("kg").strip_edges()
        if not raw.is_valid_float() or not is_finite(raw.to_float()):return
        var ratio:=clampf(raw.to_float()/capacity,0.,1.)
        fuel_edited=fuel_edited or not is_equal_approx(ratio,float(config.fuel))
        config.fuel=ratio
        fuel_caption.text="内油   %.1f %%"%(ratio*100.)
        fuel_slider.set_value_no_signal(ratio*100.)
        if is_instance_valid(performance):performance.update_mass(ratio))
    fuel_kg.focus_exited.connect(func():
        if entry==fuel_kg:_commit_kg(entry.text))
    fuel_kg.tooltip_text="可手输公斤数，最大 %.0f kg"%capacity
    C.place(page,fuel_kg,x+w-145.,169.+offset,106.,45.)
    C.label(page,"kg",x+w-33.,169.+offset,35.,45.,16,C.MUTED,2)
    _set_fuel(config.fuel*capacity,false)

func _performance(margin:float)->void:
    var data:=_stores_for(config)
    if data.is_empty():return
    var mode:=int(preferences.get("stats_mode",1))
    var panel_w:=minf(372.,side*.44) if mode else 196.
    if section==6:
        bay.stats_cover=Vector2((panel_w+43.)/side if mode==2 else 0.,.18 if mode==1 else .093)
        bay.repaint()
    var panel_h:=float([41.,192.,574.][mode])
    if section==0 and mode==2:panel_h=minf(panel_h,maxf(415.,size.y-margin-137.))
    performance=CARD_INFO.new()
    C.place(page,performance,side-panel_w-29.,size.y-margin-panel_h,panel_w,panel_h)
    performance.visible=not (section==0 and expanded_map)
    performance.changed.connect(func(index):preferences.stats_mode=index;settings_changed.emit();redraw_page())
    var info:=FIT.summary(data)
    performance.configure(charts[model],info.total,float(config.fuel),mode,info.fuel,float(data.get("storesCd",-1.)),model)

var preview_corner:=Vector2.ZERO

func preview_bounds()->Rect2:
    # The folded card, the numerical summary and the tall chart leave
    # different portions of the live aircraft visible. The map drawer
    # temporarily replaces the card and keeps its previous detail setting.
    var x:=292. if expanded_map else 24.
    var y:=136. if expanded_map or preview_corner!=Vector2.ZERO else 187.
    var right:=side-24.
    var lower:=size.y-(292. if expanded_fleet else 207.)
    if is_instance_valid(performance) and performance.visible:
        if performance.detail==2:right=performance.position.x-14.
        elif performance.detail==1:lower=minf(lower,performance.position.y-12.)
    return Rect2(x,y,maxf(160.,right-x),maxf(165.,lower-y))

func _view_buttons()->void:
    var names:=RIG.STATIC_ICONS
    mode_buttons.clear()
    for i in names.size():
        var m:int=RIG.STATIC_MODES[i]
        var btn:=C.button(page,"",28.+i*49.,89.,46.,45.,_inspection.bind(m),"selected" if inspection==m else "dark",names[i])
        btn.tooltip_text=RIG.MODES[m]
        btn.set_meta("mode_id",m)
        btn.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        mode_buttons.append(btn)

func setup(mission:Dictionary,options:Dictionary,runways:Array,models:Array)->void:
    config=mission
    preferences=options
    config.merge(SIM_DEFAULTS)
    fields=runways
    catalog=models
    wiki.build(charts,catalog)
    theme=C.theme()
    model=config.aircraft
    section=0
    ready_ui=true
    resized.connect(redraw_page)
    get_window().size_changed.connect(_resize_preview)
    redraw_page()

func _resize_preview()->void:
    if not is_instance_valid(bay) or section not in [2,6,7] or size.x<1. or size.y<1.:return
    var pixels:=Vector2(get_window().size)
    bay.resize_for(Vector2(side-(_nav_width() if section==7 else 0.),size.y-64.)*pixels/size)

func _shade(x:float,y:float,w:float,h:float,front:Color,end:Color,vertical:bool)->void:
    var fade:=GradientTexture2D.new()
    fade.gradient=Gradient.new()
    fade.gradient.colors=PackedColorArray([front,end])
    fade.fill_from=Vector2.ZERO
    fade.fill_to=Vector2.DOWN if vertical else Vector2.RIGHT
    fade.width=8 if vertical else 512
    fade.height=512 if vertical else 8
    var box:=TextureRect.new()
    box.texture=fade
    box.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    box.mouse_filter=MOUSE_FILTER_IGNORE
    C.place(page,box,x,y,w,h)

func _navigate(index:int)->void:
    if index==8:
        entry="load/"+str(EXHIBIT.TYPES[manual_item]) if manual_item<EXHIBIT.TYPES.size() else "start"
        index=4
    if index==section:return
    if index!=2:exhibit_fill=-1.
    # Free the loaded station rig before the reader constructs a second
    # aircraft and cockpit. Hidden meshes still occupy shader slots.
    if index==4 and is_instance_valid(bay):bay.suspend(true)
    navigated.emit()
    if index==5 and section!=9:task_state.clear()
    section=index
    if section not in [2,6]:inspection=0
    if section!=2:
        display=0
        model=config.aircraft
    redraw_page()
    preview.emit(model,display)

func _select_model(id:String)->void:
    if id!="strait" and (id not in catalog or (section in [0,6] and id not in aircraft_options)):return
    map_selected=id=="strait"
    if map_selected:
        redraw_page()
        return
    showing_maps=false
    model=id
    if section in [0,6] and config.aircraft!=id:
        config.aircraft=id
        config.erase("livery")
        FIT.clear(config)
        if charts[id].get("navigation_only",false):config.loadout=3
    if not id in aircraft_options:display=0
    redraw_page()
    preview.emit(model,display)

func _select_view(index:int)->void:
    if index in [1,2] and model not in aircraft_options:return
    display=index
    redraw_page()
    preview.emit(model,display)

func _title(value:String,x:float,y:float,w:float) -> void:
    C.label(page,value,x,y,w,48,32,C.INK,1)

func _field_title(value:String,x:float,y:float,w:float) -> void:
    var width:=C.font().get_string_size(C.UI.text(value),HORIZONTAL_ALIGNMENT_LEFT,-1,16).x
    var px:=clampi(floori(16.*w/maxf(width,1.)),12,16)
    var caption:=C.label(page,value,x,y,w,25,px,C.MUTED)
    if width>w:caption.tooltip_text=C.UI.text(value)

func _settings_line(label_:String,key:String,y:float,media:=false)->void:
    var x:=60. if media else side+34.
    var edge:=side-60. if media else size.x-32.
    _focus_mark(key,x,y,edge-x,51.)
    C.label(page,label_,x,y,edge-x-122.,51,18)
    var enabled:=bool(preferences[key])
    var switch:=C.button(page,"已启用" if enabled else "关闭",edge-118.,y+6,118.,39.,
        func():_toggle(key),
        "active" if enabled else "default","checkmark" if enabled else "",16)
    switch.tooltip_text=label_
    C.divider(page,x,y+52.,edge-x)

func choice_restore(current:String,presets:Array)->void:
    var field:=page.get_node_or_null("StartPreset") as OptionButton
    if field!=null:field.select(presets.find(current))

func _apply_departure(point:Dictionary,picker=null)->void:
    if is_instance_valid(dsh):
        var args:={"startPreset":"map","latitude":point.latitude,"longitude":point.longitude,
            "startHeight":point.height,"startHeading":point.heading,"startSpeed":point.speed}
        args["startMSL"]=point.get("seaLevel",false)
        for key in ["heightPreset","speedPreset"]:
            if point.has(key):args[key]=point[key]
        var reply:Dictionary=await dsh.commands.dispatch("update_flight_plan",args,"ui")
        if not reply.get("ok",false) and is_instance_valid(picker):
            picker.refuse(str(reply.get("error","飞行计划未更新")))
    else:
        config.startPoint=point
        config.startPreset="map"
        plan_changed.emit("startPreset")

func _set_location_choice(i:int,places:Array,profile:String)->void:
    if i>=fields.size():
        var point:Dictionary=START_PROFILE.STARTS[places[i-fields.size()]].duplicate()
        if START_PROFILE.HEIGHTS.has(profile):
            point.heightPreset=profile
            point.speedPreset=profile
        _apply_departure(START_PROFILE.resolve_point(point,config.aircraft))
        return
    config.runway=i
    if START_PROFILE.selected(config)=="map" or START_PROFILE.selected(config) in places:
        config.erase("startPoint")
        config.startPreset=profile if START_PROFILE.valid(int(config.scenario),profile) else START_PROFILE.DEFAULT
    plan_changed.emit("runway")

func _pick_departure()->void:
    if get_node_or_null("StartPointMap")!=null:return
    var picker:=preload("res://start_map.gd").new()
    C.full(self,picker)
    picker.picked.connect(_apply_departure.bind(picker))
    if is_instance_valid(dsh):picker.chart.dispatcher=dsh.commands.dispatch
    picker.chart.source_root=REG.ground(bay.data_root)
    picker.open(config,fields,atlas_image,runtime)

func _flight() -> void:
    var x:=side+32.
    var w:=width_-64.
    var tight:=size.y<850.
    var top:=134. if tight else 161.
    var box:=42. if tight else 46.
    var label_h:=28. if tight else 31.
    var room:=size.y-130.-top-label_h-maxf(46.,box)-(25. if live else 1.)
    var interval:=minf(101.,floorf(room/5.))
    _title("飞行计划",x,76. if tight else 88.,w)
    var source:=C.button(page,connection_status if live else "手动环境",x+w-200.,79. if tight else 94.,200.,43.,
        func():plan_changed.emit("environment"),"selected" if live else "default","cloud",16)
    source.tooltip_text="按所选机场获取 Open-Meteo 天气和当地时间。点击切换手动或联网。"
    var has_opponent:=int(config.scenario) in TASK.SINGLES or int(config.scenario) in TASK.PAIRS
    var pilot_w:=w if not has_opponent else (w-14.)*.59
    _field_title("驾驶机型",x,top,pilot_w)
    if has_opponent:
        var fit_width:=w-pilot_w-14.
        _field_title("对方挂载",x+pilot_w+14.,top,fit_width)
        var other_fit:=C.field(page,LABELS.fit_names(config.get("opponent",""),STORES),clampi(int(config.get("opponentLoadout",0)),0,3),
            x+pilot_w+14.,top+label_h,fit_width,box,func(i):config.opponentLoadout=i)
        other_fit.name="OpponentLoadout"
        other_fit.tooltip_text="只用于电脑控制的对方飞机，按对应机型可用挂点安装。"
    var pilot_choice:=C.field(page,aircraft_options.map(LABELS.title),aircraft_options.find(config.aircraft),x,top+label_h,pilot_w,box,
        func(i):_select_model(aircraft_options[i]))
    pilot_choice.name="PilotAircraft"
    for i in aircraft_options.size():pilot_choice.set_item_metadata(i,aircraft_options[i])
    var presets:=START_PROFILE.choices(int(config.scenario))
    var places:Array=[]
    var start_key:=START_PROFILE.selected(config)
    var from_map:=false
    var current:=start_key
    var flexible:=START_PROFILE.map_allowed(int(config.scenario))
    if int(config.scenario)==0 or start_key=="map":
        if int(config.scenario)==0:places=presets.slice(5)
        presets=START_PROFILE.choices(0).slice(0,4)
        from_map=start_key=="map" or start_key in places
        if from_map:
            var point:Dictionary=config.get("startPoint",START_PROFILE.STARTS[start_key])
            current=str(point.get("heightPreset","standard"))
            if current not in presets or current!=point.get("speedPreset",""):current="standard"
    var task_width:=w if presets.is_empty() else (w-14.)*.5
    _field_title(TASK.text("任务","任務","Mission"),x,top+interval,task_width)
    var scenario_menu:=C.field(page,TASK.names(),int(config.scenario),x,top+interval+label_h,task_width,box,func(i):
        if is_instance_valid(dsh):
            dsh.commands.dispatch("update_flight_plan",{"scenario":i},"ui")
        else:
            config.scenario=i
            config.erase("startPreset")
            plan_changed.emit("scenario"))
    if not presets.is_empty():
        var other:=x+task_width+14.
        _field_title(TASK.text("起始状态","起始狀態","Start profile"),other,top+interval,task_width)
        var choice:=C.field(page,presets.map(START_PROFILE.caption),presets.find(current),other,
            top+interval+label_h,task_width,box,func(i):
                if from_map:
                    var point:Dictionary=config.get("startPoint",START_PROFILE.STARTS[start_key]).duplicate()
                    if presets[i]=="standard":
                        point.erase("heightPreset")
                        point.erase("speedPreset")
                        point.erase("seaLevel")
                        point.height=START_PROFILE.STARTS.map.height
                        point.speed=START_PROFILE.STARTS.map.speed
                    else:
                        point.heightPreset=presets[i]
                        point.speedPreset=presets[i]
                    _apply_departure(START_PROFILE.resolve_point(point,config.aircraft))
                    return
                if is_instance_valid(dsh):
                    dsh.commands.dispatch("update_flight_plan",{"startPreset":presets[i]},"ui")
                else:
                    config.startPreset=presets[i]
                    plan_changed.emit("startPreset"))
        choice.name="StartPreset"
        choice.tooltip_text=START_PROFILE.describe(current,config.aircraft)
        for i in presets.size():
            choice.set_item_metadata(i,presets[i])
            choice.get_popup().set_item_tooltip(i,START_PROFILE.describe(presets[i],config.aircraft))
    if TASK.with_peers(int(config.scenario)):
        var edit:=C.button(page,"多机任务",x+task_width-97.,top+interval-1.,97.,label_h,
            _roster,"inline","",14)
        edit.name="EditRoster"
        edit.tooltip_text="逐机设置阵营、机型、载油与挂载，支持全 AI 观战"
    scenario_menu.name="Scenario"
    scenario_menu.tooltip_text=TASK.brief(int(config.scenario))
    var width_airfield:=w-(114. if flexible else 0.)
    _field_title("参考机场" if from_map else "起始地点" if flexible else "起降机场",x,top+2.*interval,width_airfield)
    if flexible:
        var pin:=C.button(page,"选点",x+width_airfield+8.,top+2.*interval+label_h,106.,box,_pick_departure,"secondary","map",16)
        pin.name="MapStart"
        pin.tooltip_text="打开地图设置起点、离地高度、航向和速度"
    var names:=[]
    for r in fields:
        names.append("%s     %s   /   %s"%[AIRFIELD_GUIDE.field_name(r,true),r.id,r.end])
    for place in places:names.append(START_PROFILE.caption(place))
    var airport:=C.field(page,names,int(config.runway),x,top+2.*interval+label_h,width_airfield,box,
        _set_location_choice.bind(places,current))
    airport.name="StartLocation"
    airport.allow_reselect=true
    if from_map:
        airport.add_theme_color_override("font_color",C.MUTED)
        airport.self_modulate=Color(.7,.7,.7)
        airport.tooltip_text="正在使用选点坐标。重新选择机场可切回跑道起点。"
    var half:=(w-14.)*.5
    _field_title("天气",x,top+3.*interval,half)
    _field_title("当地时间",x+half+14.,top+3.*interval,half)
    C.field(page,WEATHER,int(config.weather),x,top+3.*interval+label_h,half,box,func(i):config.weather=i;plan_changed.emit("weather"))
    _local_time(x+half+14.,top+3.*interval+label_h,half,box)
    _field_title("挂载",x,top+4.*interval,w*.667)
    _field_title("内油",x+w*.7,top+4.*interval,w*.3)
    var custom:bool=config.has("stations") or config.get("centerTank",0)>0 or config.has("wingTanks")
    var preset:=2 if int(config.scenario)==6 and config.loadout==0 else int(config.loadout)
    if charts[model].get("navigation_only",false):
        C.button(page,"导航构型  ·  无外挂",x,top+4.*interval+label_h,w*.7-13.,box,
            _navigate.bind(6),"default","arrow--up-right",16).name="NavigationFit"
    else:
        C.field(page,LABELS.fit_names(model,STORES)+["逐挂点配置…"],4 if custom else preset,x,top+4.*interval+label_h,w*.7-13.,box,func(i):
            if i==4:_navigate(6)
            else:_preset(i))
    C.button(page,"%.1f %%"%(config.fuel*100.),x+w*.7,top+4.*interval+label_h,w*.3,box,_navigate.bind(6),"default","",17).tooltip_text="内油 %.3f kg · 点击调整"%(config.fuel*charts[model].fuel_capacity_kg)
    var task:=int(config.scenario)
    var pool:=TASK.participants(task,catalog,charts)
    if task in TASK.EXERCISES:
        # A previous escort can contain airliners. The selector and the
        # actual plan must agree before the start button becomes active.
        for role in TASK.roles(task):
            if config.get(role,"") not in pool:
                config[role]=config.wingman if role=="opposingWingman" else config.aircraft
    if task in TASK.PAIRS:
        var width:=(w-16.)/3.
        var roles:=[TASK.text("本方僚机","本方僚機","Wingman"),TASK.text("对方长机","對方長機","Opp. lead"),
            TASK.text("对方僚机","對方僚機","Opp. wing")]
        for i in 3:
            var key:String=["wingman","opponent","opposingWingman"][i]
            var xx:=x+i*(width+8.)
            _field_title(roles[i],xx,top+5.*interval,width)
            var selected:=pool.find(config.get(key,config.wingman))
            var field:=C.field(page,pool.map(LABELS.short_name),selected,xx,top+5.*interval+label_h,width,box,func(j):
                if key=="wingman" and not config.has("opposingWingman"):config.opposingWingman=config.wingman
                config[key]=pool[j])
            field.name="Scenario"+key.capitalize()
            field.add_theme_font_size_override("font_size",15)
    elif task==TASK.FORMATION or task in TASK.SINGLES:
        _field_title("编队二号" if task==TASK.FORMATION else TASK.text("对手","對手","Opponent"),x,top+5.*interval,half)
        _field_title("编队三号" if task==TASK.FORMATION else TASK.text("飞控","飛控","Flight controls"),x+half+14,top+5.*interval,half)
        if task in TASK.SINGLES:
            C.field(page,pool.map(LABELS.short_name),pool.find(config.opponent),x,top+5.*interval+label_h,half,box,
                func(i):config.opponent=pool[i]).name="ScenarioOpponent"
            _assist_field(x+half+14,top+5.*interval+label_h,half,box)
        else:
            C.field(page,catalog.map(LABELS.short_name),catalog.find(config.wingman),x,top+5.*interval+label_h,half,box,func(i):config.wingman=catalog[i])
            C.field(page,catalog.map(LABELS.short_name),catalog.find(config.opponent),x+half+14.,top+5.*interval+label_h,half,box,func(i):config.opponent=catalog[i])
    else:
        _field_title("键鼠飞行辅助",x,top+5.*interval,half)
        _field_title("飞行员过载耐受",x+half+14.,top+5.*interval,half)
        _assist_field(x,top+5.*interval+label_h,half,box)
        _pilot_select(x+half+14.,top+5.*interval+label_h,half)
    var field:Dictionary=fields[int(config.runway)]
    var profile:=START_PROFILE.selected(config)
    var after:=top+5.*interval+label_h+box+12.
    var room_left:=size.y-(159. if live else 130.)-after
    if profile!=START_PROFILE.DEFAULT and room_left>=26.:
        var detail:=C.label(page,START_PROFILE.describe(profile,config.aircraft),x,after,w,minf(53.,room_left),14,C.PALE)
        detail.name="StartProfileSummary"
        if profile=="map" and config.has("startPoint"):
            var point:Dictionary=config.startPoint
            detail.text="%.4f° N   %.4f° E    ·    %03d°   %.0f m %s"%[point.latitude,point.longitude,point.heading,point.height,"MSL" if point.get("seaLevel",false) else "AGL"]
        detail.tooltip_text=detail.text
        if room_left>=44.:detail.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        else:detail.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    if live:
        C.label(page,str(config.get("weather_source","Open-Meteo · "+connection_status)),x,size.y-155.,w,25.,14,C.MUTED)
    C.divider(page,side,size.y-129.,width_)
    var desc:="RWY %s    %d m    %03d°    ELEV %d m"%[field.end,field.length,field.heading,field.alt]
    if from_map:
        var point:Dictionary=config.get("startPoint",START_PROFILE.STARTS[start_key])
        desc="%.5f° N    %.5f° E    %03d°    %.0f m %s"%[point.latitude,point.longitude,point.heading,point.height,"MSL" if point.get("seaLevel",false) else "AGL"]
    C.label(page,desc,x,size.y-128.,w,47,16,C.MUTED,2)
    primary=C.button(page,"开始飞行",side,size.y-76.,width_,76.,func():launch.emit(),"primary","arrow--right",23)
    _call_to_action(primary)

func _call_to_action(b:Button)->void:
    b.set_meta("cue","confirm" if section<=2 else "return")
    b.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    b.alignment=HORIZONTAL_ALIGNMENT_LEFT
    b.add_theme_constant_override("icon_max_width",28)
    for key in ["normal","hover","pressed"]:
        var s:StyleBoxFlat=b.get_theme_stylebox(key).duplicate()
        s.content_margin_left=32.
        s.content_margin_right=30.
        b.add_theme_stylebox_override(key,s)

const DIR=preload("res://directory.gd")
const EXHIBIT=preload("res://store_manual.gd")
const REG=preload("res://components/registry.gd")
const PREFS:=[
    ["view","界面","视角与界面","镜头 视野 摄影 单位 飞行信息条 主体 残件 观察 主页预览 camera view HUD"],
    ["language","界面","语言与命名","机型 型号 别名 代号 中文 英语 北约 华约 本国 猛龙 支点 language name NATO"],
    ["appearance","界面","外观","主题色 深浅色 系统 日出日落 IBM 蓝 深色 浅色 皮肤 theme color"],
    ["labels","界面","标记与信息","标签 其他飞机 传感器航迹 仅显示 敌我 距离 屏外 提示 消息 本机 marker labels"],
    ["controls","控制","操纵与辅助","键鼠 操纵轴 陀螺仪 触屏 辅助 增稳"],
    ["inputs","控制","外设与按键","键盘 轴 校准 摇杆 手柄 热键 按键绑定"],
    ["media","视听","画面","画面与声音 画面和声音 视听 视场角 画质 分辨率 渲染比例 超分 FSR TAA 抗锯齿 帧率 锁帧 垂直同步"],
    ["sound","视听","声音","音量 声场 提示音 音乐 配乐 效果 反馈声 audio"],
    ["physics","模拟","机体","机体与机组 健康 寿命 可靠性 随机 故障 初始状态 physics"],
    ["crew","模拟","乘员","机组 过载 耐受 飞行员 黑视 红视 振动 位移"],
    ["environment","模拟","环境","速率 环境时间 昼夜 时间 倍率"],
    ["agent","智能体","LLM 连接","大模型 API Base URL DeepSeek OpenAI Claude Anthropic Gemini Ollama 视觉 识图"],
    ["assistant","智能体","内置智能体","工具 温度 系统提示词 截屏 安全 二次确认 飞行助手"],
    ["mcp","智能体","MCP","本机访问 内置内核 DSH 控制台 命令"],
    ["data","通用","数据","飞行记录 导出 Dump 回放 调试 日志 数据目录"],
    ["about","通用","关于","版本 GitHub 项目 仓库 许可 文档 硬件"]]
var settings_section:="view"
var record_source:RefCounted
const REPO:="https://github.com/Water-Run/PhysicalAirCombat"

const SETTING_ITEMS:=[
    ["view:view","界面","视角与界面 · 进入飞行时的镜头","F1 F2 F3 默认镜头 视角 camera view"],
    ["view:military_icons","界面","视角与界面 · 军标样式","航图 其它飞机 导弹 军事标记 北约 符号 NATO"],
    ["view:units","界面","视角与界面 · 速度与信息条单位","公制 英制 跟随机型 unit"],
    ["crew:all_vision","模拟","乘员 · 红视和黑视","黑视 红视 第一人称 全部视角 blackout redout"],
    ["view:view_strip","界面","视角与界面 · 底部飞行信息条","信息条 HUD strip Ctrl+Shift+I"],
    ["view:observe_objects","界面","视角与界面 · 观察离架挂载","离架 导弹 观察主体 observer"],
    ["view:observe_attached","界面","视角与界面 · 观察挂架上的挂载","挂架 观察主体"],
    ["view:observe_fragments","界面","视角与界面 · 观察残件","残片 碎片 残骸"],
    ["view:photo","界面","视角与界面 · 摄影模式启动","摄影 Shift+P 巡游"],
    ["language:local_place_names","界面","语言与命名 · 显示地区本地语言名称","地名 站名 机场 简体 繁体 当地 台湾 地图 航图"],
    ["language:localized_names","界面","语言与命名 · 机型语言","原文 原语言 翻译 自由战士"],
    ["language:domestic_aliases","界面","语言与命名 · 本国别名","仅本国机体使用本国别名 其他使用北约 火鸟 猛龙 歼十"],
    ["language:naming","界面","语言与命名 · 机型与挂载代号","北约 华约 中国 代号 别名 NATO"],
    ["sound:external_cabin","视听","声音 · 机外视角的舱内反馈声","真实 座舱 开关声 听音"],
    ["view:scene_location","界面","视角与界面 · 主页预览位置","预览 福州 机场 地点"],
    ["appearance:palette","界面","外观 · 深浅色策略","系统 日出日落 浅色 深色 theme palette"],
    ["appearance:accent","界面","外观 · 主题色","IBM 蓝 颜色 皮肤 accent color"],
    ["labels/0:labels","界面","标记与信息 · 画面内标记","标签 标记 开关 marker labels"],
    ["labels/1:edges","界面","标记与信息 · 画面外方向提示","屏外 箭头 态势 edges"],
    ["labels/0:label_filter","界面","标记与信息 · 对象范围","所有阵营 仅其他阵营 仅己方 敌我"],
    ["labels/0:label_view","界面","标记与信息 · 显示视角","全部 仅座舱 仅机外"],
    ["labels/0:label_distance","界面","标记与信息 · 显示距离上限","距离 1 km 3 km 5 km 10 km 20 km 50 km 80 km 100 km 150 km 180 km"],
    ["labels/0:only_tracks","界面","标记与信息 · 其他飞机仅显示传感器航迹","航迹 雷达 目视 过滤 看不见 缺失 tracks only_tracks"],
    ["labels/0:label_objects","界面","标记与信息 · 显示离架挂载","导弹 离架"],
    ["labels/0:own_marker","界面","标记与信息 · 显示本机标记","本机 own marker"],
    ["labels/1:edge_detail","界面","标记与信息 · 方向箭头旁的信息","箭头 细节"],
    ["labels/0:marker_fields","界面","标记与信息 · 标记内容","机型 距离 高度 速度 过载 G 机体状态 飞行员状态"],
    ["labels/2:feedback","界面","标记与信息 · 命中与损伤提示","命中 受损 提示 feedback"],
    ["labels/2:feedback_level","界面","标记与信息 · 提示内容级别","简洁 部件 完整度"],
    ["labels/2:feedback_condition","界面","标记与信息 · 推送条件","本机受损 命中 严重故障"],
    ["labels/2:feedback_view","界面","标记与信息 · 通知视角","左上 仅机外 全部 关闭"],
    ["labels/2:feedback_life","界面","标记与信息 · 停留时间","2秒 4秒 6秒 10秒"],
    ["labels/2:strip_fields","界面","标记与信息 · 底部信息条内容","表速 真空速 马赫 海拔 迎角 过载 燃油"],
    ["media:quality","视听","画面 · 画面质量","移动端 性能 高画质 精细体积云 quality"],
    ["media:resolution","视听","画面 · 三维渲染比例","分辨率 缩放 67 80 90 100 115"],
    ["media:upscaler","视听","画面 · 三维超分","FSR 1.0 2.2 放大 双线性 重建"],
    ["media:frame_limit","视听","画面 · 帧率上限","不限帧 帧率锁定 开放 FPS frame limit"],
    ["media:vsync","视听","画面 · 垂直同步","刷新率 撕裂 垂直同步 vsync"],
    ["media:taa","视听","画面 · 时间抗锯齿","TAA 模糊 抗锯齿"],
    ["controls:axes","控制","操纵与辅助 · 显示操纵轴","操纵轴 Alt+X axes"],
    ["crew:head_motion","模拟","乘员 · 座舱振动与过载位移","振动 晃动 过载位移"],
    ["controls:gyro","控制","操纵与辅助 · 陀螺仪操纵","陀螺仪 倾斜"],
    ["controls:touch","控制","操纵与辅助 · 触屏控制面板","触屏 虚拟按键"],
    ["media:fov","视听","画面 · 座舱垂直视场角","FOV 视场角 52 58 64 70 78"],
    ["sound:volume","视听","声音 · 模拟声场音量","音量 静音 volume"],
    ["sound:bgm","视听","声音 · 主题音乐","音乐 bgm"],
    ["sound:ui_gain","视听","声音 · 界面提示音","提示音 UI音效"],
    ["crew:pilotTolerance","模拟","乘员 · 飞行员过载耐受","G力 过载 无限 耐受 昏迷 tolerance"],
    ["crew:crewInjury","模拟","乘员 · 乘员伤情","injury immortal invulnerable wound"],
    ["controls:assistLevel","控制","操纵与辅助 · 键鼠飞行辅助","直接操纵 增稳 过载保护 assist"],
    ["controls:flightConvenience","控制","操纵与辅助 · 飞行便利性辅助","起飞 给油 自动松刹车 驻车制动 convenience"],
    ["physics:wearMode","模拟","机体 · 机体初始状态","手动 随机 临近退役 wear"],
    ["physics:initialHealth","模拟","机体 · 初始健康度","健康度 完好"],
    ["physics:reliability","模拟","机体 · 部件可靠性","绝对可靠 真实 高故障率 极不可靠 故障"],
    ["physics:lifeHours","模拟","机体 · 已飞小时与设计寿命","寿命 疲劳 小时 service life"],
    ["environment:environmentRate","模拟","环境 · 环境时间速率","静止 0.5 现实 3 10 60 200 时间 倍率"],
    ["agent:base_url","智能体","LLM 连接 · 服务地址 (Base URL)","LLM API DeepSeek OpenAI Gemini Anthropic Ollama 代理 网关 URL"],
    ["agent:timeout_sec","智能体","LLM 连接 · 超时","超时 秒 请求 timeout"],
    ["assistant:auto_screenshot","智能体","内置智能体 · 自动附图","自动 截屏 附加 画面"],
    ["assistant:max_context_images","智能体","内置智能体 · 图片上限","历史 图片 数量"],
    ["agent:api_key","智能体","LLM 连接 · API 密钥","API Key token 凭证 密钥 sk-"],
    ["agent:model","智能体","LLM 连接 · 模型名称","model deepseek-flash gpt qwen claude gemini 模型"],
    ["agent:supports_vision","智能体","LLM 连接 · 多模态视觉发图","多模态 视觉 图片 截屏 识图 vision image"],
    ["mcp:mcp_mode","智能体","MCP · 控制台与 MCP 访问","DSH Cordis 内置内核 控制台 console 命令 MCP Agent","DSH Cordis 控制台 console"],
    ["assistant:temperature","智能体","内置智能体 · 温度 / Token / 工具步数","temperature max_tokens steps 推理 参数"],
    ["assistant:approval_mode","智能体","内置智能体 · 操作审批","逐次 手动 自动 审批 审查 高危 安全 弹射 抛挂 确认 approval"],
    ["assistant:system_prompt","智能体","内置智能体 · 自定义系统提示词","system prompt 人设 提示词 指令"]]
var media_open:=false
var agent_open:=false
var focused_setting:=""
var searches:={3:"",4:""}
var entry:="start"
var wiki:=preload("res://wiki_catalog.gd").new()
var wiki_history:Array[Dictionary]=[]
var book:=preload("res://handbook.gd").new()
var manual_saved:Dictionary={}
var bookmarked:Button
var store_links:Dictionary={}
var aircraft_links:Dictionary={}
var forward_guns:Dictionary={}
var store_weights:Array=[]
var store_dry:Array=[]
var store_capacity:Array=[]
var guide_display:=0
var atlas_image:Texture2D
var shelf:DIR
var reader:Control
var directory_states:={3:{"collapsed":false,"groups":{},"y":0},4:{"collapsed":false,"groups":{},"y":0}}

func _toggle_index()->void:
    var idx:=3 if section==7 else section
    directory_states[idx].collapsed=not directory_states[idx].collapsed
    redraw_page()

var pane_layer:Control
var scroll_positions:Dictionary={}

func _scroll_page(parent:Control,sheet:Control,key:String,window:Rect2,origin:Vector2,content_h:float)->ScrollContainer:
    var scroll:=ScrollContainer.new()
    scroll.name="SettingsReader"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    scroll.follow_focus=true
    C.place(parent,scroll,window.position.x,window.position.y,window.size.x,window.size.y)
    var body:=Control.new()
    body.custom_minimum_size.y=content_h-window.position.y
    body.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    body.mouse_filter=Control.MOUSE_FILTER_IGNORE
    scroll.add_child(body)
    C.place(body,sheet,origin.x,origin.y,window.size.x-origin.x,content_h)
    scroll.get_v_scroll_bar().value_changed.connect(func(position):scroll_positions[key]=int(position))
    _restore_scroll.call_deferred(scroll,sheet,int(scroll_positions.get(key,0)))
    return scroll

func _restore_scroll(scroll:ScrollContainer,sheet:Control,offset:int)->void:
    if not is_instance_valid(scroll) or not scroll.is_inside_tree():return
    scroll.scroll_vertical=offset
    var mark:=sheet.get_node_or_null("SettingFocus") as Control
    if mark!=null:scroll.ensure_control_visible(mark)

func _side_sheet(labels:bool)->void:
    # Keep the CTA outside the scrollbar. The right-hand form still uses
    # the same logical coordinates as the full-size flight planner.
    var height:float=[807.,859.,828.][label_page] if labels else 766.
    var parent:=page
    if height>size.y-76.:
        page=Control.new()
        page.mouse_filter=Control.MOUSE_FILTER_IGNORE
        _scroll_page(parent,page,"labels"+str(label_page) if labels else "room",
            Rect2(side,64.,width_,size.y-140.),Vector2(-side,-64.),height)
    if labels:_labels()
    else:_network()
    page=parent
    primary=C.button(page,"返回设置" if labels else "加入房间",side,size.y-76.,width_,76.,
        _navigate.bind(3) if labels else _join,"primary","arrow--left" if labels else "connection-signal",22)
    _call_to_action(primary)

func _content()->void:
    # Only the reading pane changes on selection. In particular the selected
    # list item, scroll offset and keyboard focus stay on the same control.
    if is_instance_valid(pane_layer) and pane_layer.get_parent()==page:
        page.remove_child(pane_layer)
        pane_layer.queue_free()
    reader=Control.new()
    reader.name="Content"
    reader.mouse_filter=Control.MOUSE_FILTER_IGNORE
    var group:=_active_settings()
    var height:float={"media":648.,"physics":702.,"appearance":738.,"language":738.,"view":892.,"data":640.,"about":624.}.get(group,594.)
    if section==3 and not agent_open and height>size.y:
        pane_layer=_scroll_page(page,reader,group,Rect2(width_,64.,side,size.y-64.),Vector2(0.,-64.),height)
    else:
        pane_layer=reader
        C.place(page,reader,width_,0.,side,size.y)
    var parent:=page
    page=reader
    _hero()
    page=parent


func _focus_mark(target:String,x:float,y:float,w:float,h:float)->void:
    if focused_setting.is_empty() or focused_setting!=target:return
    var mark:=Panel.new()
    mark.name="SettingFocus"
    mark.mouse_filter=MOUSE_FILTER_IGNORE
    var box:=StyleBoxFlat.new()
    box.bg_color=Color(C.BLUE,.09)
    box.border_color=C.PALE
    box.set_border_width_all(2)
    box.set_corner_radius_all(3)
    mark.add_theme_stylebox_override("panel",box)
    C.place(page,mark,x-4.,y-4.,w+8.,h+8.)

func _nav_width()->float:
    return 60. if directory_states[3].collapsed else clampf(size.x*.221,295.,390.)

func _directory(rows:Array,selection:String,deep:Array=[])->void:
    var idx:=3 if section==7 else section
    var nav_width:=_nav_width() if section==7 else width_
    shelf=DIR.new()
    if section==4:shelf.book=book
    shelf.deep_rows=deep
    var settings:Dictionary=directory_states[idx]
    shelf.compact=settings.collapsed
    shelf.hidden_groups=settings.groups
    shelf.restore_y=settings.y
    shelf.set_meta("section",idx)
    shelf.toggle_requested.connect(_toggle_index)
    C.place(page,shelf,0.,64.,nav_width,size.y-(177. if idx==3 else 124.))
    shelf.query_changed.connect(func(v):searches[idx]=v)
    shelf.picked.connect(_pick_entry)
    shelf.setup("设置" if idx==3 else "飞行手册",rows,selection,searches[idx],_light_scheme())
    if idx==3:
        var input_btn:=C.button(page,"" if shelf.compact else "外设与按键",0.,size.y-113.,nav_width,52.,
            func():configure_inputs.emit(),"secondary","keyboard",17)
        input_btn.tooltip_text="外设与按键"
        input_btn.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER if shelf.compact else HORIZONTAL_ALIGNMENT_LEFT
    var return_label:String=book.words("返回飞行计划","返回飛行計畫","Flight plan") if section==4 else "返回飞行计划"
    primary=C.button(page,"" if shelf.compact else return_label,0.,size.y-60.,nav_width,60.,_navigate.bind(0),
        "primary","arrow--left",17)
    primary.tooltip_text="返回飞行计划"
    if shelf.compact:primary.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    else:_call_to_action(primary)

func _pick_entry(key:String,related:=false)->void:
    if section==4 and not related:
        if key!=entry:_wiki_follow(key)
        return
    var from_labels:=section==7
    if section==3 or from_labels:
        var group:=key
        focused_setting=""
        if key.contains(":"):
            group=key.get_slice(":",0)
            focused_setting=key.get_slice(":",1)
        if group=="inputs":configure_inputs.emit();return
        if group.begins_with("labels"):
            label_page=int(group.get_slice("/",1)) if group.contains("/") else 0
            if from_labels:redraw_page()
            else:_navigate(7)
            return
        settings_section=group
        flight_options=group=="physics"
        appearance_open=group=="appearance"
        language_open=group=="language" or focused_setting in ["naming","localized_names","domestic_aliases","local_place_names"]
        media_open=group=="media"
        agent_open=group in ["agent","assistant","mcp"]
        if from_labels:_navigate(3);return
    elif section==4:
        entry=key
    if section in [3,4] and is_instance_valid(shelf) and shelf.is_inside_tree():
        if not shelf.compact and section==3 and searches[section]!=shelf.query.text:
            shelf.query.text=searches[section]
            shelf.render()
        shelf.select(key)
        _content()
        # The content's top backdrop must stay behind the tab bar.
        page.move_child(pane_layer,0)
    else:redraw_page()

func _active_settings()->String:
    if agent_open:return settings_section if settings_section in ["assistant","mcp"] else "agent"
    if language_open:return "language"
    if appearance_open:return "appearance"
    if flight_options:return "physics"
    if media_open:return "media"
    return settings_section if settings_section in ["controls","sound","environment","crew","data","about"] else "view"

func _settings()->void:
    _directory(PREFS,_active_settings(),SETTING_ITEMS)

const FRAME_LIMITS:=[0,30,40,45,50,60,72,75,90,100,120,144,165,180,200,240,300,360]

static func timing_fields(parent:Control,opts:Dictionary,x:float,y:float,w:float,fn:Callable)->void:
    var half:=(w-16.)*.5
    var current:=int(opts.get("frame_limit",0))
    var limits:=FRAME_LIMITS.duplicate()
    if current not in limits:
        limits.append(current)
        limits.sort()
    var names:=limits.map(func(cap):return "不限帧" if cap==0 else str(cap)+" FPS")
    C.label(parent,"帧率上限",x,y,half,24.,16,C.MUTED)
    var limit:=C.field(parent,names,limits.find(current),x,y+29.,half,43.,
        func(i):fn.call("frame_limit",limits[i]))
    limit.name="FrameLimit"
    limit.tooltip_text="控制绘制帧率。不限帧时按设备能力绘制，不改变模拟倍率。"
    C.label(parent,"垂直同步",x+half+16.,y,half,24.,16,C.MUTED)
    var sync:=C.field(parent,["关闭","开启"],int(opts.get("vsync",false)),x+half+16.,y+29.,half,43.,
        func(i):fn.call("vsync",i==1))
    sync.name="VSync"
    sync.tooltip_text="开启时等待显示器刷新。与帧率上限同时使用时，实际帧率受两者约束。"

func _timing(key:String,value:Variant)->void:
    if is_instance_valid(dsh):
        var changes:={}
        changes[key]=value
        dsh.commands.dispatch("update_settings",{"changes":changes},"ui")
    else:
        preferences[key]=value
        settings_changed.emit()

func _media()->void:
    var x:=60.
    var w:=side-120.
    var half:=(w-16.)*.5
    _title("画面",x,93.,w)
    _field_title("画面质量",x,151.,half)
    _focus_mark("quality",x,151.,half,74.)
    C.field(page,["移动端","性能","高画质","精细体积云"],int(preferences.quality),x,180.,half,43.,
        func(i):preferences.quality=i;settings_changed.emit())
    _field_title("三维渲染比例",x+half+16.,151.,half)
    _focus_mark("resolution",x+half+16.,151.,half,74.)
    C.field(page,["67 %","80 %","90 %","100 %","115 %"],[.67,.8,.9,1.,1.15].find(float(preferences.resolution)),x+half+16.,180.,half,43.,
        func(i):preferences.resolution=[.67,.8,.9,1.,1.15][i];settings_changed.emit())
    _focus_mark("frame_limit",x,238.,half,74.)
    _focus_mark("vsync",x+half+16.,238.,half,74.)
    timing_fields(page,preferences,x,238.,w,_timing)
    var hint:=C.label(page,"垂直同步受屏幕刷新率约束。帧率上限不改变模拟倍率。",x,315.,w,41.,14,C.MUTED)
    hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    _settings_line("时间抗锯齿","taa",365.,true)
    _field_title("座舱垂直视场角",x,442.,half)
    _focus_mark("fov",x,442.,half,79.)
    C.field(page,["52°","58°","64°","70°","78°"],[52.,58.,64.,70.,78.].find(float(preferences.fov)),
        x,471.,half,43.,func(i):_timing("fov",[52.,58.,64.,70.,78.][i]))
    _field_title("三维超分",x+half+16.,442.,half)
    _focus_mark("upscaler",x+half+16.,442.,half,79.)
    var upscale:=C.field(page,preload("res://upscaling.gd").MODES,int(preferences.get("upscaler",0)),
        x+half+16.,471.,half,43.,func(i):_timing("upscaler",i))
    var supported:=RenderingServer.get_current_rendering_method()=="forward_plus"
    upscale.disabled=not supported
    var info:="渲染比例低于 100% 时生效。FSR 2.2 自带时间抗锯齿。" if supported else "当前渲染器只支持双线性缩放。"
    C.label(page,info,x,521.,w,39.,14,C.MUTED).autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    C.label(page,RenderingServer.get_video_adapter_name(),x,563.,w,35.,16,C.MUTED)

func _extra_settings(group:String)->void:
    var x:=60.
    var w:=side-120.
    var half:=(w-16.)*.5
    var right:=x+half+16.
    var title:String={"controls":"操纵与辅助","sound":"声音","crew":"乘员","environment":"环境","data":"数据","about":"关于"}[group]
    _title(title,x,93.,w)
    match group:
        "controls":
            _field_title("键鼠飞行辅助",x,169.,half)
            _focus_mark("assistLevel",x,169.,half,77.)
            _assist_field(x,198.,half,44.)
            C.button(page,"外设与按键",right,198.,half,44.,func():configure_inputs.emit(),"secondary","keyboard",16)
            _settings_line("显示操纵轴","axes",266.,true)
            _settings_line("陀螺仪操纵","gyro",319.,true)
            _settings_line("触屏控制面板","touch",372.,true)
            _settings_line("飞行便利性辅助","flightConvenience",425.,true)
            C.label(page,"起飞时推油门自动松开驻车制动。下一次飞行生效。",x,478.,w,28.,16,C.MUTED)
        "sound":
            for i in 3:
                var key:String=["volume","bgm","ui_gain"][i]
                var xx:=x if i%2==0 else right
                var yy:=169.+float(i/2)*101.
                _field_title(["模拟声场","主题音乐","界面提示音"][i],xx,yy,half)
                _focus_mark(key,xx,yy,half,78.)
                C.field(page,["静音","25 %","50 %","75 %","100 %"],roundi(float(preferences[key])*4.),xx,yy+29.,half,44.,
                    func(v):_timing(key,v*.25))
            _field_title("机外视角的舱内反馈声",right,270.,half)
            _focus_mark("external_cabin",right,270.,half,78.)
            C.field(page,["真实","座舱"],int(preferences.external_cabin),right,299.,half,44.,func(v):_timing("external_cabin",bool(v)))
        "crew":
            _field_title("飞行员过载耐受",x,169.,half)
            _focus_mark("pilotTolerance",x,169.,half,78.)
            C.field(page,["标准","85 %","50 %","150 %","250 %","无限"],TOLERANCE.find(config.pilotTolerance),x,198.,half,44.,
                func(i):_value("pilotTolerance",TOLERANCE[i]))
            _field_title("红视和黑视",right,169.,half)
            _focus_mark("all_vision",right,169.,half,78.)
            C.field(page,["仅第一人称","全部视角"],int(preferences.all_vision),right,198.,half,44.,func(i):_timing("all_vision",bool(i)))
            _field_title("乘员伤情",x,270.,half)
            _focus_mark("crewInjury",x,270.,half,78.)
            C.field(page,["免伤","实际伤情"],int(config.crewInjury),x,299.,half,44.,func(i):_value("crewInjury",i))
            _settings_line("座舱振动与过载位移","head_motion",371.,true)
            C.label(page,"过载耐受影响乘员意识。选择无限耐受时，机体仍承受实际载荷。",x,445.,w,28.,16,C.MUTED)
            C.label(page,"免伤时撞击、火烧和缺氧不伤害乘员。座舱损毁仍判定遇难。",x,477.,w,54.,16,C.MUTED)
        "environment":
            _field_title("环境时间速率",x,169.,half)
            _focus_mark("environmentRate",x,169.,half,78.)
            C.field(page,["静止","0.5 ×","现实 · 1 ×","3 ×","10 ×","60 ×","200 ×"],
                CLOCK_SPEED.find(config.environmentRate),x,198.,half,44.,func(i):_value("environmentRate",CLOCK_SPEED[i]))
            C.label(page,"决定下一架次中环境时钟的推进速度。天气和当地时间在飞行计划中设置。",x,269.,w,54.,16,C.MUTED)
            C.button(page,"返回飞行计划",x,347.,half,45.,_navigate.bind(0),"secondary","arrow--left",16)
        "data":_data_settings(x,w,half)
        "about":_about_settings(x,w,half)

func _about_settings(x:float,w:float,half:float)->void:
    var meta:Dictionary={}
    var base:=OS.get_executable_path().get_base_dir()
    var file:=base.path_join("build-info.json")
    var version:=str(ProjectSettings.get_setting("application/config/version",""))
    if not OS.has_feature("editor") and FileAccess.file_exists(file):
        var record:Variant=JSON.parse_string(FileAccess.get_file_as_string(file))
        if record is Dictionary and record.get("product","")=="PhysicalAirCombat" and record.get("version","")==version:meta=record
    var revision:=str(meta.get("commit",""))
    if revision.length()!=40 or not revision.is_valid_hex_number(false):revision=""
    var known:=not revision.is_empty()
    var author:="Water-Run"
    var build:=str(meta.get("builtAt",""))
    var compiled:=str(meta.get("compiledAt",""))
    var right:=x+half+16.
    C.label(page,"PhysicalAirCombat",x,153.,w,43.,27,C.INK,1)
    for row in [["作者",author,x,213.],["版本",version,right,213.],
                ["原生库编译时间 · 北京时间",compiled if not compiled.is_empty() else "开发环境",x,291.],
                ["整包构建时间 · 北京时间",build if not build.is_empty() else "未导出",right,291.]]:
        C.label(page,row[0],row[2],row[3],half,23.,15,C.MUTED)
        var value:=C.label(page,row[1],row[2],row[3]+24.,half,35.,18,C.INK,2)
        value.name="Build"+str(int(row[3]))+("L" if row[2]==x else "R")
    C.divider(page,x,366.,w)
    C.label(page,"源码提交 · Commit",x,379.,w,22.,15,C.MUTED)
    var sha:=C.label(page,revision if known else "开发运行",x,403.,w-143.,40.,16,C.PALE,2)
    sha.name="Revision"
    sha.tooltip_text=sha.text
    var copy:=C.button(page,"复制提交号",x+w-137.,400.,137.,41.,func():
        DisplayServer.clipboard_set(revision)
        notice.emit("已复制完整提交号"),"secondary","",15)
    copy.disabled=not known
    for i in 4:
        var link:String=REPO+["","/commit/"+revision,"/tree/main/docs","/blob/main/LICENSE"][i]
        var b:=C.button(page,["GitHub 仓库","查看此提交","图文手册","软件许可"][i],x+i*(w+8.)*.25,461.,(w-24.)*.25,44.,
            func():OS.shell_open(link),"secondary","launch",15)
        b.disabled=i==1 and not known
        b.tooltip_text=link
    C.label(page,OS.get_name()+"    /    "+RenderingServer.get_video_adapter_name(),x,520.,w,29.,15,C.MUTED)
    C.label(page,"GPL v3+    ·    地图数据 © OpenStreetMap 贡献者 · ODbL 1.0",x,550.,w,28.,14,C.MUTED)

const RecordIndex=preload("res://debug_dump.gd")
const RECORD_PAGE:=24
var record_scan:=Thread.new()
var recent_records:Array=[]
var record_result:=Callable()
# The list that asked for the scan. It can be gone when the worker returns.
var record_view:Control

func _exit_tree()->void:
    record_result=Callable()
    if record_scan.is_started():record_scan.wait_to_finish()

func _collect_records()->void:
    if record_scan.is_started() and not record_scan.is_alive():
        recent_records=record_scan.wait_to_finish()
        if record_result.is_valid() and is_instance_valid(record_view) and record_view.is_inside_tree():record_result.call()
        record_result=Callable()

func _data_settings(x:float,w:float,half:float)->void:
    var entries:=recent_records.duplicate()
    var view:={"offset":0,"loading":false}
    var hits:=[]
    var query:=LineEdit.new()
    query.name="FlightFilter"
    query.placeholder_text="搜索日期、机型或文件名"
    query.clear_button_enabled=true
    C.place(page,query,x,165.,w-132.,42.)
    var refresh:=C.button(page,"刷新",x+w-126.,165.,126.,42.,Callable(),"secondary","renew",16)
    var title:=C.label(page,"",x,222.,w,23.,15,C.MUTED)
    var picker:=C.field(page,[],0,x,251.,w-106.,44.,Callable())
    var prev:=C.button(page,"",x+w-98.,251.,46.,44.,Callable(),"default","arrow--left",15)
    var next:=C.button(page,"",x+w-46.,251.,46.,44.,Callable(),"default","arrow--right",15)
    prev.name="OlderPageBack"
    prev.tooltip_text="上一页"
    next.name="OlderPageNext"
    next.tooltip_text="下一页"
    picker.name="FlightRecord"
    var current:=C.label(page,"",x,300.,w,33.,14,C.MUTED,2)
    var status:=C.label(page,"",x,403.,w,48.,15,C.PALE)
    status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    var button:=C.button(page,"导出所选飞行 Dump",x,344.,half,46.,Callable(),"primary","arrow--right",16)
    button.name="ExportFlightDump"
    var select_record:=func(idx:int):
        status.text=""
        current.text="" if idx<0 else str(picker.get_item_metadata(idx))
        current.tooltip_text=current.text
        button.disabled=idx<0 or not is_instance_valid(dsh)
        if idx>=0:C.fit_choice(picker,17)
    picker.item_selected.connect(select_record)
    var redraw:=func():
        var keep:=current.text
        picker.clear()
        var pos:=0
        var first:=int(view.offset)
        var stop:=mini(hits.size(),first+RECORD_PAGE)
        for i in range(first,stop):
            var item:Dictionary=hits[i]
            var line:="%s   /   %s   /   %s   /   %d Hz"%[item.date,item.aircraft,String.humanize_size(int(item.bytes)),item.hz]
            if item.recording==keep:pos=picker.item_count
            picker.add_item(line)
            picker.set_item_metadata(picker.item_count-1,item.recording)
            picker.set_item_tooltip(picker.item_count-1,item.recording)
        title.text="飞行记录    %d–%d / %d    ·    最新在前"%[mini(first+1,stop),stop,hits.size()]
        if view.loading:title.text="正在读取飞行记录…" if hits.is_empty() else title.text+"    ·    正在更新"
        prev.disabled=first==0
        next.disabled=stop==hits.size()
        picker.disabled=picker.item_count==0
        if picker.disabled:
            picker.text="正在读取…" if view.loading else "尚无完整记录" if entries.is_empty() else "没有匹配的记录"
            select_record.call(-1)
        else:
            picker.select(pos)
            select_record.call(pos)
    var search:=func(q:String,keep:=false):
        view.offset=0
        hits.clear()
        q=q.strip_edges().to_lower()
        for item in entries:
            if not q.is_empty() and not (item.date+" "+item.aircraft+" "+item.recording+" "+item.version).to_lower().contains(q):continue
            if keep and current.text==item.recording:view.offset=hits.size()-hits.size()%RECORD_PAGE
            hits.append(item)
        redraw.call()
    query.text_changed.connect(search)
    prev.pressed.connect(func():view.offset-=RECORD_PAGE;redraw.call())
    next.pressed.connect(func():view.offset+=RECORD_PAGE;redraw.call())
    var scan:=func(force:bool):
        view.loading=true
        refresh.disabled=true
        search.call(query.text,true)
        record_view=query
        record_result=func():
            entries.assign(recent_records)
            refresh.disabled=false
            view.loading=false
            search.call(query.text,true)
        if record_scan.is_started():return
        var err:=record_scan.start(RecordIndex.recordings.bind([] if force else recent_records),Thread.PRIORITY_LOW)
        if err!=OK:
            view.loading=false
            refresh.disabled=false
            title.text="无法读取记录，请重试"
            record_result=Callable()
    refresh.pressed.connect(scan.bind(true))
    scan.call(false)
    button.pressed.connect(func():
        if current.text.is_empty():return
        button.disabled=true
        var result:Dictionary=await dsh.commands.dispatch("export_flight_dump",{"recording":current.text},"ui")
        if not is_instance_valid(status):return
        status.text="已导出   "+str(result.get("path","")).get_file() if result.get("ok",false) else str(result.get("error","导出失败"))
        status.tooltip_text=result.get("path","")
        button.disabled=picker.disabled)
    C.button(page,"打开导出目录",x+half+16.,344.,half,46.,_local_folder.bind("user://exports"),"secondary","launch",16)
    C.divider(page,x,459.,w)
    C.button(page,"原始飞行记录",x,478.,half,44.,_local_folder.bind("user://dumps"),"default","launch",16)
    C.button(page,"本机截图",x+half+16.,478.,half,44.,_local_folder.bind("user://captures"),"default","launch",16)
    C.label(page,"导出会在本机创建一份独立的 .acr 调试记录，保留原件。",x,531.,w,35.,15,C.MUTED)

func _local_folder(path:String)->void:
    var directory:=ProjectSettings.globalize_path(path)
    if DirAccess.make_dir_recursive_absolute(directory)!=OK or OS.shell_open(directory)!=OK:notice.emit("无法打开本机目录")

func _network()->void:
    var x:=side+32.
    var w:=width_-64.
    _title("连接服务器",x,88,w)
    C.label(page,"输入房间地址和对应角色的访问密钥。",x,150,w,30,17,C.MUTED)
    for i in 3:
        var y:=213.+112.*i
        var key:String=["url","name","key"][i]
        _field_title(["服务器地址","呼号","访问密钥"][i],x,y,w)
        var field:=LineEdit.new()
        field.secret=i==2
        field.placeholder_text=["wss://","Pilot","密钥仅在本次连接使用"][i]
        field.text=connection[key]
        field.max_length=192 if i!=1 else 40
        field.text_changed.connect(func(v):connection[key]=v)
        C.place(page,field,x,y+33.,w,51.)
    var half:=(w-16.)*.5
    _field_title("身份",x,557.,half)
    _field_title("座位",x+half+16.,557.,half)
    C.field(page,["飞行员","观察员"],0 if connection.role=="pilot" else 1,x,588.,half,48.,
        func(i):connection.role=["pilot","watch"][i])
    C.field(page,["01","02","03","04","05","06","07","08"],int(connection.slot),x+half+16.,588.,half,48.,
        func(i):connection.slot=i)
    var hint:=C.label(page,"本机房间可使用 ws://127.0.0.1:8777。连接远程服务器时请使用 wss://。",x,659,w,92,17,C.MUTED)
    hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART

func _join()->void:
    var url:String=connection.url.strip_edges()
    if connection.key.is_empty():
        notice.emit("请填写房间访问密钥")
        return
    if not url.begins_with("wss://") and url.get_slice("/",2).get_slice(":",0) not in ["127.0.0.1","localhost"]:
        notice.emit("远程地址需使用 wss://")
        return
    connect_room.emit(url,connection.key,connection.role,int(connection.slot),connection.name)
    connection.key=""

func _load_selector()->void:
    var values:=["计划油量"]
    for i in 5:values.append("内油 %d%%"%(i*25))
    var select:=C.field(page,values,0 if exhibit_fill<0. else 1+roundi(exhibit_fill*4.),199.,89.,188.,45.,
        func(i:int):
            exhibit_fill=-1. if i==0 else float(i-1)*.25
            preview.emit(model,display))
    select.name="ExhibitFuel"
    select.tooltip_text="只改变当前展台载油量，飞行计划保持不变。"
    var wrap:=side<764.
    var left:=28. if wrap else 398.
    var y:=143. if wrap else 89.
    var width:=minf(412.,side-left-15.)
    tip_readout=C.label(page,"",left,y,width,45.,15,C.INK,2)
    tip_readout.name="WingOffsets"
    tip_readout.add_theme_stylebox_override("normal",C.rect(C.FLOATING,12.))
    tip_readout.tooltip_text="左右翼尖相对各自翼根的垂直位移，沿机体向上为正。扣除原始上反角，小翼取根部。"
    tip_readout.mouse_filter=Control.MOUSE_FILTER_PASS

func update_stand(data:Dictionary)->void:
    if not is_instance_valid(tip_readout) or not tip_readout.is_inside_tree():return
    var rails:Array=data.get("rails",[])
    if rails.size()!=2 or rails[0].size()!=66 or rails[1].size()!=66:
        tip_readout.text="翼尖位移    —"
        return
    var delta:=[]
    for edge in rails:
        # Rails are signed tenths of a millimetre. Compare at the same
        # chord fraction used for the structural twist reference.
        var dy:=lerpf(edge[61]-edge[1],edge[64]-edge[4],.383)
        delta.append(.1*dy)
    var text_:="翼尖   左 %+.1f   右 %+.1f mm"%delta
    if tip_readout.text!=text_:tip_readout.text=text_

func shows_airframe()->bool:
    return section in [0,2,6,7] and not (section==2 and showing_maps)

func _component_kind(maps:bool)->void:
    if maps==showing_maps:return
    showing_maps=maps
    redraw_page()
    preview.emit(model,display)

func _component_tabs(x:float,w:float)->void:
    var counts:=[catalog.size(),MAPS.browse(REG.ground(bay.data_root),bay.data_root).size()]
    var each:=minf(126.,(w-120.)*.5)
    for i in 2:
        var active:=showing_maps==(i==1)
        var tab:=C.button(page,"%s  %d"%[["机型","地图"][i],counts[i]],x+w-(2-i)*(each+3.)+3.,92.,each,42.,
            _component_kind.bind(i==1),"selected" if active else "default",["plane","map"][i],16)
        tab.name=["AircraftParts","MapParts"][i]
        tab.set_meta("count",counts[i])

func _map_place(runway:int)->void:
    # Move the open chart instead of rebuilding its transport and name layers.
    map_field=runway
    for id in map_rows:
        if is_instance_valid(map_rows[id]):C.skin(map_rows[id],"selected" if id==fields[runway].id else "default")
    if not is_instance_valid(map_view):return
    map_view.geo.set_origin([fields[runway].lat,fields[runway].lon,0.])
    map_view.overview=false
    map_view.span=118000.
    map_view.sync({"atlas_only":true,"state":{},"selected_runway":runway})
    map_view.recenter()

func _map_choice()->Dictionary:
    var maps:=MAPS.browse(REG.ground(bay.data_root),bay.data_root)
    return maps[clampi(map_index,0,maps.size()-1)] if not maps.is_empty() else {}

# Airport rows start from the flight plan's strip and do not write to it.
func _map_runway(places:Array)->int:
    for wanted in [map_field,int(config.runway)]:
        if wanted<0 or wanted>=fields.size():continue
        for row in places:
            if row.id==fields[wanted].id:return wanted if wanted==int(config.runway) else int(row.runway)
    return int(places[0].runway) if not places.is_empty() else -1

func _map_parts()->void:
    var x:=side+32.
    var w:=width_-64.
    var maps:=MAPS.browse(REG.ground(bay.data_root),bay.data_root)
    _title("组件",x,88,w)
    _component_tabs(x,w)
    C.label(page,"%02d   /   已装载地图"%maps.size(),x,158,w,30,16,C.MUTED,2)
    primary=C.button(page,"返回飞行计划",side,size.y-76.,width_,76.,_navigate.bind(0),"primary","arrow--right",22)
    _call_to_action(primary)
    if maps.is_empty():
        var none:=C.label(page,"没有可用的地图数据",x,204.,w,60.,18,C.MUTED)
        none.name="NoMaps"
        return
    var y:=204.
    for i in maps.size():
        var item:=C.button(page,maps[i].name,x,y,w,51.,func():
            map_index=i
            map_field=-1
            redraw_page(),"selected" if i==map_index else "default","checkmark" if i==map_index else "map",17)
        item.name="Map_"+str(maps[i].id)
        item.alignment=HORIZONTAL_ALIGNMENT_LEFT
        item.tooltip_text=MAPS.extent(maps[i])
        var version:String=maps[i].get("version","") if maps[i].get("preview_only",false) else REG.entry(REG.LANDSCAPE,maps[i].id).get("version",maps[i].get("version",""))
        INFO.version(item,version)
        y+=54.
    var map:=_map_choice()
    var units:=int(preferences.get("units",0))
    if map.get("preview_only",false):
        map_view.panel(page,x,y,w,size.y-90.,model,units)
        return
    INFO.panel(page,map,x,y,w,model,units)
    var places:=MAPS.airports(map,fields)
    for row in places:
        row.title=AIRFIELD_GUIDE.field_name(fields[row.runway],true)
        row.tooltip=AIRFIELD_GUIDE.field_name(fields[row.runway])
    var chosen:=_map_runway(places)
    var panel:=INFO.airport_list(page,map,places,x,y+INFO.HEIGHT,w,size.y-90.,
        fields[chosen].id if chosen>=0 else "",_map_place,func():tour_requested.emit(_map_runway(places)),
        "另有 %d 处场址仅收录资料，不能起降"%AIRFIELD_GUIDE.references.size())
    map_rows=panel.rows

func _map_hero()->void:
    var map:=_map_choice()
    if map.get("preview_only",false):
        map_view=preload("res://survey/view.gd").mount(page,map,Rect2(0.,64.,side,size.y-64.))
        return
    if map.is_empty() or atlas_image==null:return
    var chosen:=_map_runway(MAPS.airports(map,fields))
    var chart:=preload("res://navmap.gd").new()
    chart.name="MapSheet"
    chart.embedded=true
    chart.source_root=REG.ground(bay.data_root)
    C.place(page,chart,0.,64.,side,size.y-64.)
    var at:=preload("res://geo.gd").new()
    if chosen>=0:at.set_origin([fields[chosen].lat,fields[chosen].lon,0.])
    chart.open(atlas_image,fields,at)
    chart.enable_overlays()
    chart.layer([0,1,3,5][map_layer])
    chart.sync({"atlas_only":true,"state":{},"selected_runway":maxi(0,chosen)})
    if map_field>=0:
        chart.span=118000.
        chart.recenter()
    else:chart.show_all()
    map_view=chart
    var layer_field:=C.field(page,["地形","卫星影像","分层设色","交通"],map_layer,28.,89.,170.,45.,func(i:int):
        map_layer=i
        chart.layer([0,1,3,5][i]))
    layer_field.name="MapLayer"
    layer_field.tooltip_text="地图图层"
    C.button(page,"全图",206.,89.,96.,45.,chart.show_all,"dark","",16).name="MapFit"

func _hangar()->void:
    if showing_maps:
        _map_parts()
        return
    var x:=side+32.
    var w:=width_-64.
    _title("组件",x,88,w)
    _component_tabs(x,w)
    C.label(page,"%02d   /   已装载机型"%catalog.size(),x,158,w*.56,30,16,C.MUTED,2)
    var standards=preload("res://simulation_grade.gd")
    var level:=C.label(page,standards.level(model),x+w*.54,158.,w*.46,30.,16,C.BLUE,1)
    level.name="FlightBaseline"
    level.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    level.mouse_filter=Control.MOUSE_FILTER_STOP
    level.tooltip_text=standards.detail(model)
    var scroll:=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(page,scroll,x,204.,w,size.y-556.)
    var list:=VBoxContainer.new()
    list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation",2)
    scroll.add_child(list)
    for name_ in catalog:
        var b:=C.button(list,LABELS.title(name_),0,0,w,51.,
            _select_model.bind(name_),"selected" if name_==model else "default",
            "checkmark" if name_==model else "plane",17)
        b.custom_minimum_size.y=52.
        b.name="Catalogue_"+str(name_)
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        b.tooltip_text=LABELS.full_name(name_)+"    ·    "+standards.level(name_)+"\n"+standards.detail(name_)
        INFO.version(b,REG.entry(REG.AIRCRAFT,name_).get("version",""),56. if name_ not in aircraft_options else 0.)
        if not name_ in aircraft_options:
            var badge:=C.label(b,"AI",0.,0.,42.,24.,14,Color.WHITE,2)
            badge.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
            badge.offset_left=-63.
            badge.offset_right=-16.
            badge.offset_top=-13.
            badge.offset_bottom=13.
            badge.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
            var chip:=C.rect(C.BLUE.darkened(.25),0.)
            chip.set_corner_radius_all(13)
            chip.anti_aliasing=true
            badge.add_theme_stylebox_override("normal",chip)
            b.tooltip_text+="    /    仅 AI 驾驶 · 可查看三维外形"
    # This catalogue includes the aircraft without a selectable cockpit.
    var label_w:=maxf(58.,ceilf(C.font().get_string_size(tr("涂装"),HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)+12.)
    C.label(page,"涂装",x,size.y-339.,label_w,45.,16,C.MUTED)
    _livery_picker(x+label_w,size.y-339.,w-label_w)
    _field_title("查看视角",x,size.y-276.,w)
    for i in VIEW.size():
        var btn:=C.button(page,VIEW[i],x+(i%3)*(w+3.)/3.,size.y-241.+(i/3)*51.,
             (w-6.)/3.,48.,_select_view.bind(i),"active" if i==display else "default","",17)
        btn.disabled=i in [1,2] and model not in aircraft_options
    mode_buttons.clear()
    var pitch:=w/RIG.HANGAR_MODES.size()
    var mode_w:=minf(46.,pitch-6.)
    for i in RIG.HANGAR_MODES.size():
        var m:int=RIG.HANGAR_MODES[i]
        var btn:=C.button(page,"",x+i*pitch+(pitch-mode_w)*.5,size.y-132.,mode_w,43.,_inspection.bind(m),"selected" if inspection==m else "dark",RIG.MODE_ICONS[m],15)
        btn.name="ModelMode"+str(m)
        btn.accessibility_name=RIG.MODES[m]
        btn.tooltip_text=RIG.MODES[m]
        btn.set_meta("mode_id",m)
        btn.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        btn.alignment=HORIZONTAL_ALIGNMENT_CENTER
        mode_buttons.append(btn)
    primary=C.button(page,"选择这架飞机" if model in aircraft_options else "返回飞行计划",side,size.y-76.,width_,76.,
        func():
            if model in aircraft_options and config.aircraft!=model:
                config.aircraft=model
                config.livery=preload("res://liveries.gd").active(model,preferences)
                FIT.clear(config)
            _navigate(0),
        "primary","arrow--right",22)
    _call_to_action(primary)

var input_profile:Node
var controls:Dictionary={}
var manual_rows:Array=[]

func _bindings()->Dictionary:
    if is_instance_valid(input_profile):return input_profile.buttons
    return preload("res://hardware.gd").STICK_PRESET

func _index_stores()->void:
    if not aircraft_links.is_empty():return
    # One read-only loadout query per installed airframe. The index is
    # rebuilt on startup and does not inherit any saved custom stations.
    for id in catalog:
        var fit:=_stores_for({"aircraft":id,"loadout":3})
        if fit.is_empty():continue
        aircraft_links[id]={}
        forward_guns[id]=fit.get("guns",[])
        store_weights=fit.weights
        store_dry=fit.get("dryWeights",[])
        store_capacity=fit.get("capacity",[])
        for station in fit.options.size():
            for kind in fit.options[station]:
                _link_store(id,kind,station+1)
        for kind in fit.centerOptions:_link_store(id,kind,"中线")
        for kind in fit.wingOptions:
            _link_store(id,kind,"左翼箱")
            _link_store(id,kind,"右翼箱")

func _link_store(id:String,kind:int,slot:Variant)->void:
    if kind not in EXHIBIT.TYPES:return
    if not aircraft_links[id].has(kind):aircraft_links[id][kind]=[]
    aircraft_links[id][kind].append(slot)
    if not store_links.has(kind):store_links[kind]={}
    store_links[kind][id]=aircraft_links[id][kind]

func _guide_index()->void:
    controls.clear()
    var rows:=[["start","操作","首页与快速入门","新手 起飞 滑行 入门 飞行"]]
    for item in preload("res://control_guide.gd").profile_rows(_bindings()):
        if not controls.has(item[0]):controls[item[0]]=[]
        controls[item[0]].append(item)
    for group in controls:
        var words:=PackedStringArray(["按键","快捷键","手柄"])
        for item in controls[group]:words.append(" ".join(item))
        rows.append(["key/"+group,"操作",group," ".join(words)])
    for id in catalog:
        rows.append(["air/"+id,"机体",LABELS.full_name(id,charts[id].name),
            LABELS.keywords(id)+" "+AIRCRAFT_GUIDE.keywords(id,charts[id])+" "+AIRCRAFT_GUIDE.SERVICE.keywords(id)+" 飞机 图鉴 历史 沿革 内构",LABELS.keywords(id)])
    for code in EXHIBIT.TYPES:
        var note:Array=EXHIBIT.NOTES[code]
        var aliases:=LABELS.keywords(LABELS.STORES[code])
        var family:="导弹" if code not in [8,9] else "训练载荷"
        if code in LABELS.TANK_TYPES:
            # A related aircraft is a secondary search term, never an
            # alias for the tank. Preserve both languages for cross-search.
            var volume:=str(LABELS.STORES[code]).get_slice(" ",0)
            aliases+=" "+volume+" 油箱 副油箱 外油 tank tanks タンク 탱크 бак réservoir Tank depósito"
            family="drop fuel "+LABELS.keywords(LABELS.TANK_TYPES[code])
        rows.append(["load/"+str(code),"挂载",LABELS.store_title(code),
            family+" 图鉴 内构 历史 沿革 "+note[0]+" "+note[1]+" "+note[2]+" "+aliases+" "+EXHIBIT.STORIES.keywords("store-"+str(code)),aliases])
    var airports:={}
    for i in fields.size():
        var airport:Dictionary=fields[i]
        if not airports.has(airport.id):
            airports[airport.id]=["map/"+str(i),"机场",AIRFIELD_GUIDE.field_name(airport,true)+"   "+airport.id,
                "机场 航图 跑道 台湾海峡 图鉴 "+AIRFIELD_GUIDE.keywords(airport)]
        else:airports[airport.id][3]+=" "+airport.end+" "+airport.opposite
    rows.append_array(airports.values())
    for ident in AIRFIELD_GUIDE.references:
        var reference:Dictionary=AIRFIELD_GUIDE.references[ident]
        rows.append(["site/"+ident,"机场资料",AIRFIELD_GUIDE.reference_name(reference)+"   ·   "+reference.status,
            "机场 场址 "+AIRFIELD_GUIDE.reference_terms(reference)])
    rows.append_array(wiki.rows())
    # The book opens on airframes. Group the full catalogue by subject,
    # keeping the original keys, aliases and order within each subject.
    var chapters:Dictionary={"机体":[],"发动机":[],"挂载":[],"雷达":[],"救生系统":[]}
    for row in rows:
        if not chapters.has(row[1]):chapters[row[1]]=[]
        chapters[row[1]].append(row)
    manual_rows=[]
    for chapter in chapters.values():manual_rows.append_array(chapter)
    book.index(manual_rows,wiki)

func _reader_state()->Dictionary:
    if not is_instance_valid(reader):return {}
    for child in reader.get_children():
        if child.has_method("save_reader"):return child.save_reader()
    return {}

func _restore_reader(state:Dictionary)->void:
    if state.is_empty():return
    for child in reader.get_children():
        if child.has_method("restore_reader"):
            child.restore_reader(state)
            return

func _wiki_follow(key:String)->void:
    var state:Dictionary={}
    if key=="back":
        if wiki_history.is_empty():return
        var item:Dictionary=wiki_history.pop_back()
        key=item.key
        state=item.state
    elif key=="start":
        wiki_history.clear()
    else:
        if key==entry:return
        if wiki_history.size()>=32:wiki_history.pop_front()
        wiki_history.append({"key":entry,"state":_reader_state()})
    _pick_entry(key,true)
    _restore_reader(state)

func manual_back()->bool:
    if section!=4:return false
    for child in reader.get_children():
        if child.has_method("step_back") and child.step_back():return true
    if not wiki_history.is_empty():_wiki_follow("back")
    elif not shelf.compact and not shelf.query.text.is_empty():
        shelf.query.clear()
        searches[4]=""
        shelf.render()
    elif book.filter!=book.Filter.ALL and not shelf.compact:shelf._filter(book.Filter.ALL)
    elif entry!="start":_wiki_follow("start")
    else:return false
    return true

func _canonical_entry()->String:
    if entry.begins_with("map/"):
        var row:=int(entry.get_slice("/",1))
        if row>=0 and row<fields.size():
            for i in row:
                if fields[i].id==fields[row].id:return "map/"+str(i)
    return entry

func _bookmark()->void:
    book.toggle(_canonical_entry())
    _bookmark_title()
    if book.filter==book.Filter.SAVED:shelf.refresh_preserving_position()

func _bookmark_title()->void:
    var saved:=_canonical_entry() in book.starred
    bookmarked.text=book.words("已收藏","已收藏","Saved") if saved else (book.words("收藏","收藏","Save") if LABELS.locale.begins_with("zh") else C.UI.text("加入收藏"))
    bookmarked.icon=C.icon("checkmark") if saved else null
    bookmarked.tooltip_text=book.words("从收藏移除","從收藏移除","Remove bookmark") if saved else book.words("加入手册收藏","加入手冊收藏","Bookmark")
    C.skin(bookmarked,"selected" if saved else "secondary")

func _read_entry()->void:
    var code:=entry.get_slice("/",1)
    _index_stores()
    book.visit(_canonical_entry())
    if entry=="start":
        var start:=preload("res://handbook_start.gd").new()
        C.place(page,start,0.,64.,side,size.y-64.)
        start.follow.connect(_wiki_follow)
        start.configure.connect(configure_inputs.emit)
        start.setup(book,config,fields[config.runway],wiki,_bindings())
    elif entry.begins_with("wiki/") and wiki.articles[code].has("model"):
        var model_page:=preload("res://equipment_manual.gd").new()
        C.place(page,model_page,0.,64.,side,size.y-64.)
        model_page.follow.connect(_wiki_follow)
        model_page.setup(wiki,code,runtime,not wiki_history.is_empty(),bay.data_root,preferences.get("volume",.75))
    elif entry.begins_with("wiki/"):
        var article:=preload("res://wiki_page.gd").new()
        C.place(page,article,0.,64.,side,size.y-64.)
        article.follow.connect(_wiki_follow)
        article.setup(wiki,code,not wiki_history.is_empty())
    elif entry.begins_with("key/"):
        var key_page:=preload("res://handbook_keys.gd").new()
        C.place(page,key_page,0.,64.,side,size.y-64.)
        key_page.follow.connect(_wiki_follow)
        key_page.configure.connect(configure_inputs.emit)
        key_page.setup(code,controls.get(code,[]),not wiki_history.is_empty())
    elif entry.begins_with("load/"):
        var manual:=EXHIBIT.new()
        C.place(page,manual,0.,64.,side,size.y-64.)
        manual.follow.connect(_wiki_follow)
        manual.setup(EXHIBIT.TYPES.find(int(code)),store_weights,not wiki_history.is_empty(),
            store_links.get(int(code),{}),store_dry,store_capacity,trial_stores.entries.get(int(code),{}),runtime)
    elif entry.begins_with("site/") and AIRFIELD_GUIDE.references.has(code):
        var ref:=AIRFIELD_GUIDE.new()
        C.place(page,ref,0.,64.,side,size.y-64.)
        ref.open_reference(AIRFIELD_GUIDE.references[code])
    elif entry.begins_with("map/"):
        var guide:=AIRFIELD_GUIDE.new()
        C.place(page,guide,0.,64.,side,size.y-64.)
        guide.select.connect(func(i):_pick_entry("map/"+str(i)))
        guide.expanded.connect(func(full:bool):
            for action in ["ArticleBack","BookmarkArticle"]:
                var control:=reader.get_node_or_null(action)
                if control!=null:control.visible=not full)
        guide.setup(fields,int(code),atlas_image)
    else:
        var specs:=AIRCRAFT_GUIDE.new()
        C.place(page,specs,0.,64.,side,size.y-64.)
        specs.follow.connect(_wiki_follow)
        specs.display_changed.connect(func(value:int):guide_display=value)
        specs.setup(code,charts[code],runtime,code in aircraft_options,wiki.equipment.get(code,{}),not wiki_history.is_empty(),guide_display,
            aircraft_links.get(code,{}),store_weights,bay.data_root,forward_guns.get(code,[]))

    if entry!="start":
        var pad:=clampf(side*.036,26.,56.)
        bookmarked=C.button(page,"收藏",side-pad-106.,70.,106.,34.,_bookmark,"secondary","",15)
        bookmarked.name="BookmarkArticle"
        _bookmark_title()
        if entry.begins_with("map/"):
            if not wiki_history.is_empty():
                C.button(page,"返回上页",side-pad-245.,70.,132.,34.,_wiki_follow.bind("back"),"ghost","arrow--left",15).name="ArticleBack"
    reader.set_meta("entry",entry)

func _sky_controls(offset:float,y:float=89.)->void:
    if offset+325.>side:
        offset=28.
        y+=51.
    var w:=minf(381.,side-offset-20.)
    C.divider(page,offset,y,w,45.,C.FLOATING)
    var label:=C.label(page,"",offset+12.,y,76.,45.,17,C.INK,2)
    label.name="SkyClock"
    var bar:=HSlider.new()
    bar.name="SkyTime"
    bar.min_value=0.
    bar.max_value=1439.
    bar.step=1.
    bar.value=roundi((float(bay.sky_hour) if bay.sky_hour>=0. else float(config.get("hour",16.5)))*60.)
    bar.tooltip_text="海上预览时间 · 不影响飞行计划" if int(preferences.get("backdrop",0))==2 else "停机位预览时间 · 不影响飞行计划"
    C.place(page,bar,offset+84.,y+6.,w-152.,33.)
    var center:=C.button(page,"",offset+w-48.,y,48.,45.,bay.look_at_light,"dark","sun")
    center.name="SkyLook"
    center.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    var describe:=func():
        var mins:=int(bar.value)
        var wall:int=posmod(mins+(ZONES.zone_shift(fields[int(config.runway)])/60 if int(preferences.get("backdrop",0))==1 else 0),1440)
        label.text="%02d:%02d"%[wall/60,wall%60]
        var at:Dictionary=bay.sky_positions(mins/60.)
        var sun:bool=at.sun.y>-.012
        center.icon=C.icon("sun" if sun else "moon")
        center.disabled=display!=0 or (not sun and at.moon.y<-.012)
        center.tooltip_text="环视模式下对准日月" if display!=0 else "太阳和月亮都在海平面下" if center.disabled else "朝向太阳" if sun else "朝向月亮"
    # Opening the page only reads the clock. The stage follows the flight
    # plan until this slider is moved.
    bar.value_changed.connect(func(value:float):
        bay.set_sky_hour(value/60.)
        describe.call())
    describe.call()
    center.mouse_entered.connect(describe)

func _view_input(event:InputEvent)->void:
    if (event is InputEventMouseButton and event.double_click and event.pressed) or (event is InputEventScreenTouch and event.double_tap and event.pressed):
        drag=false
        drag_delta=Vector2.ZERO
        wheel=0.
        center_view.emit()
        return
    if event is InputEventMouseButton:
        if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
            drag=event.pressed
            if drag:view_area.mouse_default_cursor_shape=Control.CURSOR_DRAG
            else:view_area.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
        elif event.pressed:
            if event.button_index==MOUSE_BUTTON_WHEEL_DOWN:wheel+=1.
            if event.button_index==MOUSE_BUTTON_WHEEL_UP:wheel-=1.
    if event is InputEventMouseMotion and drag:drag_delta+=event.relative
    if event is InputEventScreenDrag:drag_delta+=event.relative

func _toggle_music()->void:
    if preferences.bgm>.001:
        music_cache=preferences.bgm
        preferences.bgm=0.
    else:preferences.bgm=music_cache
    settings_changed.emit()
    redraw_page()

func _blueprint(parent:Control,w:float,h:float)->void:
    C.divider(parent,0.,64.,w,h,C.CANVAS)
    for i in 16:C.divider(parent,w*(i+.5)/16.,64.,1.,h,C.GRID)
    for i in 12:C.divider(parent,0.,64.+h*(i+.5)/12.,w,1.,C.GRID)

func _store_summary(parts:PackedStringArray)->void:
    var width:=side-207.
    var lines:PackedStringArray=[]
    var px:=17
    var all:="  /  ".join(parts)
    if C.font(2).get_string_size(all,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
        px=15
    var row:=""
    for part in parts:
        var next:=row+"  /  "+part if not row.is_empty() else part
        if C.font(2).get_string_size(next,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
            lines.append(row)
            row=part
        else:row=next
    lines.append(row)
    var summary:=C.label(page,"\n".join(lines),171.,size.y-73.,width,58.,px,C.INK,2)
    summary.name="StoresSummary"
    summary.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    summary.tooltip_text=all
    summary.mouse_filter=Control.MOUSE_FILTER_PASS

func _hero()->void:
    if section==2 and showing_maps:
        _map_hero()
        return
    if section in [2,6,7]:
        if section!=7 and int(preferences.get("backdrop",0))==3:
            _blueprint(page,side,size.y-64.)
        var display_bay:=TextureRect.new()
        display_bay.texture=bay.get_texture()
        display_bay.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        display_bay.mouse_filter=MOUSE_FILTER_IGNORE
        var panel_x:=_nav_width() if section==7 else 0.
        C.place(page,display_bay,panel_x,64.,side-panel_x,size.y-64.)
        _resize_preview()
        if section in [2,6]:
            var setting:=C.field(page,preload("res://bay.gd").BACKDROPS,int(preferences.get("backdrop",0)),(242. if section==6 else 28.),89.,160.,45.,
                func(i):
                    preferences.backdrop=i
                    settings_changed.emit()
                    redraw_page()
                    preview.emit(model,display))
            setting.name="Backdrop"
            setting.tooltip_text="预览场景"
            var loads:bool=section==2 and display not in [1,2] and setting.selected in [0,1]
            if setting.selected==1 and loads:_sky_controls(28.,197. if side<764. else 143.)
            elif setting.selected in [1,2]:_sky_controls(416. if section==6 else 203.)
            if loads:_load_selector()
        if section==7:
            var sample:=preload("res://awareness.gd").new()
            sample.options=preferences
            sample.frame={"id":model}
            sample.preview=true
            C.place(page,sample,panel_x,64.,side-panel_x,size.y-64.)
            C.label(page,"Ctrl + L    切换画面内标签",panel_x+24.,size.y-65.,267.,36.,16,C.INK).add_theme_stylebox_override("normal",C.rect(C.FLOATING,12.))
            return
        if display not in [1,2]:
            _shade(0,size.y-246.,side,246.,Color(C.BASE,0.),Color(C.BASE,.96),true)
            var short_title:=LABELS.short_name(model)
            C.label(page,short_title,45.,size.y-147.,side-90.,83.,58,C.INK,1)
            var alias_name:=LABELS.alias(model,preferences.naming)
            var title_end:=C.font(1).get_string_size(short_title,HORIZONTAL_ALIGNMENT_LEFT,-1,58).x+68.
            C.label(page,alias_name,title_end,size.y-128.,side-title_end-35.,58.,29,C.MUTED)
            if section==6:
                _view_buttons()
                _performance(79.)
                var summary:=_stores_for(config)
                if not summary.is_empty():
                    var counts:Dictionary={}
                    for kind in FIT.contents(summary):
                        if kind>0:counts[kind]=int(counts.get(kind,0))+1
                    var parts:=PackedStringArray()
                    for kind in counts:parts.append("%s × %d"%[LABELS.store_title(kind,true) if kind in LABELS.TANK_TYPES else LABELS.STORES[kind],counts[kind]])
                    _store_summary(parts)
            C.label(page,"飞行员座舱" if model in aircraft_options else "AI 机型",49.,size.y-59.,410.,33.,18,C.MUTED)
        return
    if section==0:
        preview_corner=Vector2.ZERO
        var cover:=CARD.new()
        cover.catalog=charts
        cover.naming=int(preferences.naming)
        C.place(page,cover,0.,64.,side,size.y-64.)
        cover.expanded=expanded_fleet
        cover.display_mode=preview_display
        cover.display_changed.connect(func(which:int):
            preview_display=which
            preview_display_changed.emit(which))
        cover.setup(model,charts.get(model,{}),aircraft_options,false,_select_model,_toggle_music,preferences.bgm)
        _performance(156. if expanded_fleet else 87.)
        cover.name="FlightCover"
        cover.reserve(expanded_map,performance if is_instance_valid(performance) else null)
        if expanded_map:
            C.divider(page,24.,137.,256.,147.+PLACES.size()*48.,C.BASE)
        var choose:=C.button(page,LABELS.STRAIT_TITLE if expanded_map else "",24.,137.,256. if expanded_map else 54.,52.,func():
            expanded_map=not expanded_map
            redraw_page(),"dark","arrow--left" if expanded_map else "map",17)
        choose.name="MapPicker"
        choose.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT if expanded_map else HORIZONTAL_ALIGNMENT_CENTER
        choose.alignment=HORIZONTAL_ALIGNMENT_LEFT if expanded_map else HORIZONTAL_ALIGNMENT_CENTER
        choose.add_theme_constant_override("icon_max_width",23)
        choose.tooltip_text="收起地图" if expanded_map else "展开地图 · "+LABELS.STRAIT_TITLE
        C.button(page,"收起" if expanded_fleet else "机型",side-129.,size.y-119. if expanded_fleet else size.y-77.,102.,43.,
            func():expanded_fleet=not expanded_fleet;redraw_page(),"dark","chevron--down" if expanded_fleet else "plane",15)
        if expanded_map:
            var tour_button:=C.button(page,"地图巡游",24.,190.,256.,47.,
                func():tour_requested.emit(int(config.runway)),"secondary","map",17)
            tour_button.name="MapTour"
            tour_button.tooltip_text="从当前地点进入巡游    ·    "+location
            for i in PLACES.size():
                var index:=i
                C.button(page,PLACES[i][0],24.,238.+i*48.,256.,47.,func():
                    preferences.scene_location=index+1
                    settings_changed.emit(),"selected" if i==site_index else "dark","checkmark" if i==site_index else "location",16)
            C.button(page,"跟随机场",24.,238.+PLACES.size()*48.,256.,46.,func():
                preferences.scene_location=0
                settings_changed.emit(),"dark","renew",16)
        else:
            var place:=location
            var r:Dictionary=fields[int(config.runway)]
            if place.begins_with(str(r.name)+"  "):
                place=AIRFIELD_GUIDE.field_name(r,true)+place.trim_prefix(str(r.name))
            var lat:=float(origin_point[0]) if origin_point.size()>=2 else float(r.lat)
            var lon:=float(origin_point[1]) if origin_point.size()>=2 else float(r.lon)
            var coords:="%s %.4f°  %s %.4f°"%["N" if lat>=0. else "S",absf(lat),"E" if lon>=0. else "W",absf(lon)]
            var summary_text:="%s    /    %s    /    %s   %s"%[place,coords,C.UI.text(forecast),preload("res://flight_history.gd").stamp(ZONES.wall_seconds(time_of_day,r if location.begins_with(str(r.name)+"  ") else {}))]
            var right_limit:=minf(side-20.,size.x-20.)
            if is_instance_valid(performance) and performance.position.y<190.:
                right_limit=minf(right_limit,performance.position.x-12.)
            var available:=maxf(220.,right_limit-93.)
            var summary:=C.label(page,summary_text,93.,144.,minf(available,420.),36.,16,C.INK)
            summary.name="OriginSummary"
            summary.clip_text=true
            summary.tooltip_text=summary_text
            summary.add_theme_stylebox_override("normal",C.rect(C.FLOATING,12.))
            var text_w:=C.font().get_string_size(summary_text,HORIZONTAL_ALIGNMENT_LEFT,-1.,16).x
            summary.size.x=minf(available,text_w+26.)
            if text_w+26.>available:
                summary.add_theme_font_size_override("font_size",clampi(floori(16.*(available-25.)/text_w),12,16))
            if is_instance_valid(performance) and performance.detail!=2:
                preview_corner=summary.get_rect().end+Vector2(9.,11.)
        return
    C.divider(page,0.,64.,side if section in [3,4] else size.x,page.size.y-64. if section==3 else size.y-64.,C.CANVAS)
    if section==4:
        _read_entry()
    elif section==1:
        var diagram:=ILLUSTRATION.new()
        diagram.tab=section
        C.place(page,diagram,48.,192.,side-96.,size.y-335.)
        C.label(page,"联机大厅",57.,95.,side-124.,77.,37,C.INK,1)
        C.label(page,"房间由服务器同步飞行状态。飞行员可以接管 Agent 驾驶的座位。",61.,size.y-104.,side-92.,46.,17,C.MUTED)
        C.label(page,"WEBSOCKET   /   540 HZ",61.,size.y-60.,side-95.,36.,15,C.PALE,2)
    elif section==3:
        if agent_open:
            var llm_view:=preload("res://llm_settings.gd").new()
            C.place(page,llm_view,0.,64.,side,size.y-64.)
            llm_view.open_agent.connect(func():open_agent.emit())
            llm_view.notice.connect(func(msg:String):notice.emit(msg))
            llm_view.set("section",_active_settings())
            llm_view.setup(dsh,_light_scheme(),focused_setting)
        elif media_open:_media()
        elif _active_settings() in ["controls","sound","crew","environment","data","about"]:_extra_settings(_active_settings())
        else:_view_settings()

func _name_option(key:String,value:Variant)->void:
    preferences[key]=value
    LABELS.configure(preferences)
    settings_changed.emit()
    if key=="language":
        redraw_page()
        return
    _content()
    page.move_child(pane_layer,0)

func _languages(x:float,w:float)->void:
    var half:=(w-16.)*.5
    var gap:=clampf((page.size.y-738.)/101.,0.,1.)
    var first:=lerpf(158.,188.,gap)
    var second:=lerpf(252.,296.,gap)
    var row:=lerpf(44.,51.,gap)
    var preview:=lerpf(442.,510.,gap)
    C.label(page,"语言与命名",x,lerpf(81.,102.,gap),w-246.,58.,34,C.INK,1)
    C.button(page,"返回视角与界面",x+w-222.,lerpf(85.,105.,gap),222.,48.,_pick_entry.bind("view"),"secondary","arrow--left",17)
    _field_title("界面语言",x,first,half)
    _focus_mark("localized_names",x+half+16.,first,half,78.)
    _field_title("机型、厂商与代号",x+half+16.,first,half)
    C.field(page,LABELS.LANGUAGES,LABELS.LOCALES.find(preferences.get("language","system")),x,first+30.,half,46.,
        func(i):_name_option("language",LABELS.LOCALES[i])).name="NameLanguage"
    C.field(page,["保留原文","跟随语言"],int(preferences.localized_names),x+half+16.,first+30.,half,46.,
        func(i):_name_option("localized_names",bool(i))).name="LocalizeNames"
    _field_title("机型与挂载代号",x,second,half)
    _focus_mark("naming",x,second,half,78.)
    C.field(page,LABELS.OPTIONS,preferences.naming,x,second+30.,half,46.,
        func(i):_name_option("naming",i)).name="NameScheme"
    _focus_mark("domestic_aliases",x+half+16.,second,half,78.)
    _field_title("仅本国机体使用本国别名，其他使用北约",x+half+16.,second,half)
    var domestic:=bool(preferences.get("domestic_aliases",true))
    var toggle:=C.button(page,"已启用" if domestic else "关闭",x+half+16.,second+30.,half,46.,
        _name_option.bind("domestic_aliases",not domestic),"selected" if domestic else "default","checkmark" if domestic else "",17)
    toggle.name="DomesticAliases"
    toggle.disabled=preferences.naming!=LABELS.Scheme.NATO
    toggle.tooltip_text="选择北约代号时可用。按名称语言判断本国，挂载代号不受影响。"
    var local:=bool(preferences.get("local_place_names",false))
    var place_y:=second+lerpf(92.,101.,gap)
    _focus_mark("local_place_names",x,place_y,half,46.)
    var names:=C.button(page,"显示地区本地语言名称",x,place_y,half,46.,
        _name_option.bind("local_place_names",not local),"selected" if local else "default","checkmark" if local else "",17)
    names.name="LocalPlaceNames"
    names.toggle_mode=true
    names.set_pressed_no_signal(local)
    names.tooltip_text="开启后，地名、站名和机场使用当地写法。关闭时跟随界面语言。"
    var places:=preload("res://chart_overlays.gd")
    var label_source:=C.UI.text("当地名称" if local else "跟随界面语言")
    var example:=C.label(page,label_source+"   ·   "+places.display_name("厦门市",24.480107,118.085348)+"   "+places.display_name("臺北市",25.03752,121.56368)+"   "+places.display_name("桃園市",24.992999,121.301),x+half+16.,place_y,half,46.,16,C.MUTED)
    example.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
    example.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    C.divider(page,x,place_y+56.,w)
    C.label(page,"机型与挂载名称预览",x,preview-41.,w,39.,21,C.INK,1)
    var examples:=["MiG-29A","J-10A","F-5A","B737-800","AIM-9B"]
    for i in examples.size():
        var key:String=examples[i]
        var y:=preview+i*row
        C.divider(page,x,y,w,row-1.,C.LAYER if i%2==0 else C.PANEL)
        C.label(page,key,x+16.,y,w*.22-20.,row-1.,16,C.MUTED,2)
        C.label(page,LABELS.full_name(key),x+w*.22,y,w*.78-20.,row-1.,17,C.INK)
    C.label(page,"左栏为存档和联机使用的标识。预览包含示例机型，实际可选范围以飞行计划为准。",x,preview+5.*row+10.,w,44.,16,C.MUTED)

func _view_settings()->void:
    var x:=60.
    var width:=side-120.
    var third:=(width-24.)/3.
    if language_open:
        _languages(x,width)
        return
    if appearance_open:
        var appearance:=preload("res://appearance.gd").new()
        C.place(page,appearance,0.,64.,side,page.size.y-64.)
        appearance.apply.connect(func(key,v):
            preferences[key]=v
            settings_changed.emit()
            redraw_page())
        appearance.back.connect(func():appearance_open=false;redraw_page())
        appearance.setup(preferences)
        return
    C.label(page,"机体" if flight_options else "视角与界面",x,102.,width-507.,58.,34,C.INK,1)
    C.button(page,"标记与信息",side-524.,104.,228.,52.,_navigate.bind(7),"default","view",17)
    C.button(page,"外设与按键",side-284.,104.,224.,52.,func():configure_inputs.emit(),"primary","settings--adjust",17)
    if flight_options:
        _physics_options(x,width)
        return
    _field_title("进入飞行时的镜头",x,190.,third)
    _field_title("速度与信息条单位",x+third+12.,190.,third)
    _field_title("乘员视觉",x+2.*(third+12.),190.,third)
    _focus_mark("view",x,190.,third,76.)
    _focus_mark("units",x+third+12.,190.,third,76.)
    var names:Array=preload("res://camera.gd").NAMES
    var keys:Array=preload("res://camera.gd").SHORTCUTS
    C.field(page,names,preferences.view,x,220.,third,46.,func(i):preferences.view=i;settings_changed.emit())
    C.field(page,["跟随机型","公制 · km/h","英制 · kt"],preferences.units,x+third+12.,220.,third,46.,func(i):preferences.units=i;settings_changed.emit())
    C.button(page,"红视与黑视",x+2.*(third+12.),220.,third,46.,_pick_entry.bind("crew"),"secondary","arrow--right",16)
    _focus_mark("view_strip",x,306.,width,236.)
    C.label(page,"底部飞行信息条",x,306.,370.,40.,21,C.INK,1)
    var hint:=C.label(page,"Ctrl + Shift + I    当前视角切换",x+width-393.,310.,393.,36.,16,C.MUTED,2)
    hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    for order_idx in names.size():
        var i:int=[0,1,2,3,4,6,5,7,8,9,10,11][order_idx]
        var active:=bool(int(preferences.view_strip)&(1<<i))
        var n:=i
        var label_:String=names[i]+"     "+keys[i]
        var button:=C.button(page,label_,x+(order_idx%3)*(third+12.),346.+(order_idx/3)*50.,third,46.,func():
            preferences.view_strip=int(preferences.view_strip)^(1<<n)
            settings_changed.emit()
            redraw_page(),"selected" if active else "default","checkmark" if active else "camera",17)
        button.alignment=HORIZONTAL_ALIGNMENT_LEFT
    C.divider(page,x,556.,width)
    C.label(page,"观察主体",x,568.,184.,38.,21,C.INK,1)
    C.label(page,"Shift 前进     Ctrl 后退     Alt 上次     Ctrl + Shift 列表",x+176.,568.,width-176.,38.,16,C.MUTED)
    var toggles:=[["observe_objects","离架挂载"],["observe_attached","挂架上的挂载"],["observe_fragments","残件"],["photo","摄影模式启动"]]
    var quarter:=(width-18.)/4.
    for i in toggles.size():
        var code:String=toggles[i][0]
        var enabled:bool=preferences[code]
        _focus_mark(code,x+i*(quarter+6.),615.,quarter,46.)
        C.button(page,toggles[i][1],x+i*(quarter+6.),615.,quarter,46.,func():
            preferences[code]=not preferences[code]
            settings_changed.emit()
            redraw_page(),"selected" if enabled else "default","checkmark" if enabled else "",16)
    var col:=(width-36.)*.25
    _field_title("机型与挂载代号",x,685.,col)
    var names_link:=C.button(page,LABELS.title("MiG-29A"),x,715.,col,45.,_pick_entry.bind("language"),"default","arrow--right",17)
    names_link.alignment=HORIZONTAL_ALIGNMENT_LEFT
    names_link.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    names_link.tooltip_text="语言与命名"
    _field_title("军标样式",x+col+12.,685.,col)
    _focus_mark("military_icons",x+col+12.,685.,col,76.)
    C.field(page,preload("res://chart_overlays.gd").SYMBOLS,int(preferences.military_icons),x+col+12.,715.,col,45.,
        func(i):_timing("military_icons",i))
    _field_title("声场",x+2.*(col+12.),685.,col)
    C.button(page,"声音设置",x+2.*(col+12.),715.,col,45.,_pick_entry.bind("sound"),"secondary","arrow--right",16)
    var sites:=["跟随机场"]
    for place in PLACES:sites.append(place[0])
    _field_title("主页预览位置",x+3.*(col+12.),685.,col)
    _focus_mark("scene_location",x+3.*(col+12.),685.,col,75.)
    C.field(page,sites,preferences.scene_location,x+3.*(col+12.),715.,col,45.,
        func(i):preferences.scene_location=i;settings_changed.emit())
    C.label(page,"Shift + P    独立摄影      Ctrl + M    航图      Shift + N    电影机位",x,779.,width,38.,16,C.MUTED)
    C.label(page,RenderingServer.get_video_adapter_name()+"     /     "+str(ProjectSettings.get_setting("application/config/version")),x,page.size.y-60.,width,32.,15,C.PALE,2)

func redraw_page()->void:
    if not ready_ui or size.x<430. or size.y<320.:return
    _last_light=_light_scheme()
    C.apply_palette(_last_light,preferences.accent)
    theme=C.theme()
    mode_buttons.clear()
    performance=null
    fuel_slider=null
    fuel_kg=null
    if is_instance_valid(reader) and reader.get_meta("entry","")==entry:
        manual_saved={"key":entry,"state":_reader_state()}
    if is_instance_valid(shelf) and shelf.is_inside_tree() and is_instance_valid(shelf.scroll):
        directory_states[int(shelf.get_meta("section"))].y=shelf.scroll.scroll_vertical
    if page!=null:
        remove_child(page)
        page.queue_free()
    drag=false
    page=Control.new()
    C.full(self,page)
    width_=clampf(size.x*.312,482.,578.)
    if section in [3,4]:width_=60. if directory_states[section].collapsed else clampf(size.x*.221,295.,390.)
    side=size.x-width_
    if is_instance_valid(view_area) and view_area.get_parent()==null:view_area.free()
    view_area=Control.new()
    view_area.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    view_area.gui_input.connect(_view_input)
    if section in [3,4]:
        if section==4:_guide_index()
        page.add_child(view_area)
        view_area.hide()
        _content()
        C.divider(page,0.,64.,width_,size.y-64.,C.BASE)
        C.divider(page,width_-1.,64.,1.,size.y-64.,C.RULE)
    else:
        var offset:=_nav_width() if section==7 else 0.
        C.place(page,view_area,offset,64.,side-offset,size.y-64.)
        _hero()
        if section!=8:C.divider(page,side,62.,width_,size.y-62.,C.BASE)
        C.divider(page,side,64.,1.,size.y-64.,C.RULE)
    C.divider(page,0.,.0,size.x,64.,C.BASE)
    C.divider(page,0.,63.,size.x,1.,C.RULE)
    var brand:=TextureRect.new()
    brand.texture=preload("res://aircombat.svg")
    brand.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    brand.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    C.place(page,brand,25.,12.,40.,40.)
    var title:="PhysicalAirCombat"
    var dx:=78.
    if size.x>=1380.:
        var brand_end:=80.+C.font(1).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,24).x
        C.label(page,title,79.,7.,brand_end-73.,48.,24,C.INK,1)
        dx=brand_end+40.
        C.divider(page,brand_end+18.,18.,1.,27.,C.RULE)
    var w:=minf(117.,floorf((size.x-dx-15.)/10.))
    var icons:=w>=108. and LABELS.locale in ["zh_CN","zh_TW","ja","ko"]
    var right_x:=size.x-4.*w-15.
    for i in [0,6,5,9,1,2,4,3]:
        if i==4:
            var ai_btn:=C.button(page,"调试",right_x,0.,w+15.,63.,func():open_agent.emit(),"ghost","network--3" if icons else "",18)
            ai_btn.name="tab_agent"
            ai_btn.tooltip_text="打开调试面板（智能体 / 控制台）  `"
            dx=right_x+w+15.
        var symbol:String=["plane","user--multiple","cube","settings","help","map","settings--adjust","","","activity"][i]
        var b:=C.button(page,TABS[i],dx,0.,w,63.,_navigate.bind(i),"nav" if section==i or (section==7 and i==3) or (section==8 and i==4) else "ghost",
            symbol if icons else "",18)
        b.name="tab_"+str(i)
        dx+=w
    var close:=C.button(page,"退出",size.x-w,0.,w,63.,func():leave.emit(),"ghost","close" if icons else "",18)
    close.tooltip_text="退出模拟器"
    match section:
        0:_flight()
        1:_side_sheet(false)
        2:_hangar()
        3:_settings()
        4:
            _directory(manual_rows,entry)
            if manual_saved.get("key","")==entry:_restore_reader(manual_saved.state)
            manual_saved.clear()
        5:_scenarios()
        6:_configure()
        7:
            C.divider(page,0.,64.,_nav_width(),size.y-64.,C.BASE)
            _directory(PREFS,"labels",SETTING_ITEMS)
            _side_sheet(true)
        9:
            if trial.is_empty():
                trial=config.duplicate(true)
                trial["testFuel"]=config.fuel*100.
                trial["trialSpeed"]=.25
            var editor:=preload("res://sandbox.gd").new()
            editor.name="Sandbox"
            editor.data_root=bay.data_root
            editor.environment.plan=config.duplicate(true)
            editor.atlas_image=atlas_image
            editor.pilots=aircraft_options
            editor.stores=trial_stores
            if is_instance_valid(dsh):editor.dispatcher=dsh.commands.dispatch
            C.place(page,editor,0.,64.,size.x,size.y-64.)
            editor.back.connect(_navigate.bind(0))
            editor.run_trial.connect(func(v):run_trial.emit(v))
            editor.setup(trial,catalog,fields,charts,_light_scheme())

var _last_light:=false
var _last_check_ms:=0

func _light_scheme()->bool:
    match int(preferences.palette):
        1:return true
        2:return DisplayServer.is_dark_mode_supported() and not DisplayServer.is_dark_mode()
        3:
            var r:Dictionary=fields[config.runway]
            return preload("res://ephemeris.gd").daylight_now(r.lat,r.lon)
    return false

func _process(_dt:float)->void:
    if record_scan.is_started():_collect_records()
    if not ready_ui or int(preferences.palette)<2:return
    var now:=Time.get_ticks_msec()
    if now<_last_check_ms:return
    _last_check_ms=now+(2500 if preferences.palette==2 else 15000)
    var day:=_light_scheme()
    if not is_visible_in_tree():
        C.apply_palette(day,preferences.accent)
    elif day!=_last_light:redraw_page()

func clear_connection()->void:
    connection.key=""
    if section==1:redraw_page()

func _inspection(index:int)->void:
    if index not in RIG.HANGAR_MODES:return
    inspection=index
    for btn in mode_buttons:C.skin(btn,"selected" if int(btn.get_meta("mode_id",-1))==index else "dark")
    if bay!=null and bay.awake and is_instance_valid(bay.rig):
        bay.rig.inspect(inspection)
        bay.repaint()

func _preset(index:int)->void:
    if index>=STORES.size():return
    config.loadout=index
    FIT.clear(config,true)
    if config.scenario==6 and index==0:
        var cfg:=config.duplicate(true)
        cfg.scenario=0
        var choice:Dictionary=_stores_for(cfg)
        if choice.get("ok",false):config.stations=choice.stations
    redraw_page()
    preview.emit(model,display)

func _stores_for(cfg:Dictionary)->Dictionary:
    var response:Variant=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"loadout","config":cfg})))
    if not response is Dictionary or not response.get("ok",false):return {}
    return FIT.normalize(response)

func _fit_station(index:int,store:int)->void:
    var data:=_stores_for(config)
    if data.is_empty() or store not in data.options[index]:return
    var stations:Array=data.stations.duplicate()
    stations[index]=store
    if model=="MiG-29A" and index%2==1:return
    if not INVENTORY.tandem(model,index) and (model=="MiG-29A" or preferences.mirror) and store in data.options[index^1]:stations[index^1]=store
    var trial:=config.duplicate(true)
    trial.stations=stations
    _apply_stores(trial)

func _apply_stores(trial:Dictionary)->void:
    var fitted:=_stores_for(trial)
    if not FIT.matches(trial,fitted):
        notice.emit("这组挂点与当前机型不兼容")
        return
    FIT.compact(trial,fitted)
    FIT.clear(config)
    for key in FIT.KEYS:
        if trial.has(key):config[key]=trial[key]
    redraw_page()
    preview.emit(model,display)

func _template(save:bool)->void:
    var ini:=ConfigFile.new()
    var path:="user://loadouts.cfg" if "--qa" not in OS.get_cmdline_user_args() else "user://qa-loadouts.cfg"
    ini.load(path)
    var key:="preset-%d"%template_slot
    if save:
        var data:=_stores_for(config)
        if data.is_empty():return
        var record:={"stations":data.stations,"fuel":config.fuel,"livery":preload("res://liveries.gd").active(model,preferences)}
        for field in ["centerTank","wingTanks","externalFuel","gunBelts"]:
            if config.has(field):record[field]=config[field]
        ini.set_value(model,key,record)
        notice.emit("已保存  "+LABELS.title(model)+"  /  模板 "+str(template_slot+1) if ini.save(path)==OK else "无法保存挂载模板")
    else:
        var entry:Variant=ini.get_value(model,key,{})
        if not entry is Dictionary or not entry.has("stations"):
            notice.emit("这个机型的模板位为空")
            return
        var trial:=config.duplicate(true)
        FIT.clear(trial)
        for field in FIT.KEYS:
            if entry.has(field):trial[field]=entry[field]
        trial.fuel=entry.get("fuel",config.fuel)
        if not FIT.valid_fields(trial):
            notice.emit("挂载模板的站位或油量无效，当前配置已保留")
            return
        var old_stations:Array=trial.stations
        trial.stations=FIT.saved_stations(model,old_stations)
        var fitted:=_stores_for(trial)
        if not FIT.matches(trial,fitted):
            notice.emit("挂载模板与机型或对称规则不兼容，当前配置已保留")
            return
        FIT.compact(trial,fitted)
        FIT.clear(config)
        config.merge(trial,true)
        if trial.stations!=old_stations and old_stations.slice(0,2).has(6):
            notice.emit("旧模板中的麻雀已移至同侧机腹挂架，原模板保留。")
        if entry.has("livery") and entry.livery is int and entry.livery>=0 and entry.livery<preload("res://liveries.gd").choices(model).size():
            _set_livery(entry.livery,false)
        redraw_page()
        preview.emit(model,display)

func _set_livery(index:int,update:=true)->void:
    if index<0 or index>=preload("res://liveries.gd").choices(model).size():return
    if not preferences.has("liveries"):preferences.liveries={}
    preferences.liveries[model]=index
    if model==config.aircraft:config.livery=index
    settings_changed.emit()
    if not update:return
    if section in [2,6] and bay.awake and bay.subject==model and is_instance_valid(bay.rig):
        bay.set_livery(index)
    else:preview.emit(model,display)

func _livery_picker(x:float,y:float,width:float)->void:
    var paint=preload("res://liveries.gd")
    var colors:=paint.choices(model)
    var picker:=C.field(page,colors,paint.active(model,preferences),x,y,width,45.,_set_livery)
    picker.name="AirframeLivery"
    var fit:=func(i:int):
        var label:=tr(colors[i])
        var length:=C.font().get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x
        picker.add_theme_font_size_override("font_size",clampi(floori(16.*(picker.size.x-48.)/maxf(1.,length)),12,16))
        picker.tooltip_text=label+"\n"+tr("涂装按机型保存，机库和飞行使用同一选择。") if colors.size()>1 else tr("当前机型仅一套涂装 · ")+label
    fit.call(picker.selected)
    picker.item_selected.connect(fit)

func _configure()->void:
    var x:=side+32.
    var w:=width_-64.
    var font_:Font=C.font()
    var ac_lw:=maxf(44.,ceilf(font_.get_string_size(tr("机型"),HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)+10.)
    var lv_lw:=maxf(44.,ceilf(font_.get_string_size(tr("涂装"),HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)+10.)
    var remaining:=maxf(220.,w-ac_lw-lv_lw-18.)
    var aircraft_width:=clampf(roundf(remaining*.44),96.,158.)
    C.label(page,"机型",x,81.,ac_lw,45.,16,C.MUTED)
    var pilot_choice:=C.field(page,aircraft_options.map(LABELS.short_name),aircraft_options.find(config.aircraft),x+ac_lw,81.,aircraft_width,45.,func(i):_select_model(aircraft_options[i]))
    pilot_choice.name="LoadoutAircraft"
    pilot_choice.tooltip_text=LABELS.full_name(config.aircraft)
    for i in aircraft_options.size():pilot_choice.set_item_metadata(i,aircraft_options[i])
    var lx:=x+ac_lw+aircraft_width+18.
    C.label(page,"涂装",lx,81.,lv_lw,45.,16,C.MUTED)
    _livery_picker(lx+lv_lw,81.,maxf(1.,x+w-(lx+lv_lw)))
    var data:=_stores_for(config)
    if data.is_empty() and FIT.KEYS.any(func(key):return config.has(key)):
        FIT.clear(config)
        data=_stores_for(config)
        notice.emit("原挂载与机型不兼容，已恢复预设。")
    if data.is_empty():
        C.label(page,"无法读取机型数据",x,187.,w,35.,18,C.WARN)
        return
    _fuel_control(x,w)
    var summary:=FIT.summary(data)
    var compact:=size.y<820.
    var top:=212. if compact else 229.
    var footer:=size.y-(205. if compact else 226.)
    var tanks:=FIT.possible(data)
    var armed:bool=not data.get("guns",[]).is_empty()
    if not tanks:tank_page=false
    if not armed:gun_page=false
    external_percent=null
    external_value=null
    external_caption=null
    if tanks or armed:
        var tabs:=[0]
        if tanks:tabs.append(1)
        if armed:tabs.append(2)
        var current:=2 if gun_page else 1 if tank_page else 0
        var span:=(w+6.)/tabs.size()
        var tank_title:="副油箱" if armed else "副油箱与外油"
        if summary.tanks:tank_title+=" × %d"%summary.tanks
        for k in tabs.size():
            var i:int=tabs[k]
            var b:=C.button(page,["挂载与挂点",tank_title,"机炮弹种"][i],x+k*span,top,span-6.,37. if compact else 43.,
                func():tank_page=i==1;gun_page=i==2;redraw_page(),"selected" if current==i else "default",
                ["grid","opacity","activity"][i] if span>147. else "",15)
            b.name=["StationTab","TankTab","GunTab"][i]
        top+=45. if compact else 56.
    if gun_page:
        var list:=ScrollContainer.new()
        list.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
        C.place(page,list,x,top,w,footer-top)
        var body:=Control.new()
        list.add_child(body)
        var needed:=FIT.belt_fields(body,data,0.,0.,w-16.,func(kind,slot):
            _apply_stores(FIT.with_belt(config,data,kind,slot)))
        body.custom_minimum_size=Vector2(w-16.,needed)
    elif tank_page:_tanks(data,x,top,w,footer-top)
    else:_stations(data,x,top,w,footer-top,tanks or armed)
    C.divider(page,x,footer,w)
    C.label(page,"外挂合计",x,footer+4.,w*.5,35.,17,C.MUTED)
    load_total=C.label(page,"",x+w*.42,footer+2.,w*.58,37.,23,C.INK,2)
    load_total.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    load_total.name="ExternalMass"
    load_balance=C.label(page,"",x,footer+38.,w,30.,14,C.MUTED,2)
    load_balance.name="LoadBalance"
    _mass_labels(data)
    var row:=size.y-(129. if compact else 145.)
    C.field(page,["模板 1","模板 2","模板 3","模板 4"],template_slot,x,row,w*.407,43.,func(i):template_slot=i).tooltip_text="当前机型的挂载和内外油模板"
    C.button(page,"保存",x+w*.426,row,w*.274,43.,_template.bind(true),"secondary","",17)
    C.button(page,"载入",x+w*.716,row,w*.284,43.,_template.bind(false),"default","",17)
    primary=C.button(page,"应用并返回",side,size.y-76.,width_,76.,_navigate.bind(0),"primary","arrow--right",22)
    _call_to_action(primary)

func _mass_labels(data:Dictionary)->void:
    var summary:=FIT.summary(data)
    load_total.text="%.1f kg"%summary.total
    load_balance.text="左 %.1f   右 %.1f   外油 %.1f kg"%[data.mass[0],data.mass[1],summary.fuel]
    if is_instance_valid(external_caption):
        external_caption.text="空箱 %.1f kg    +    外油 %.1f / %.1f kg"%[summary.dry,summary.fuel,summary.capacity]

func _external_fuel(percent:float,from_slider:bool)->void:
    if not is_instance_valid(external_percent) or not external_percent.editable:return
    var trial:=config.duplicate(true)
    trial.externalFuel=clampf(percent*.01,0.,1.)
    var data:=_stores_for(trial)
    if data.is_empty():return
    config.externalFuel=data.externalFuel
    external_percent.set_value_no_signal(config.externalFuel*100.)
    external_value.set_value_no_signal(config.externalFuel*100.)
    _mass_labels(data)
    if is_instance_valid(performance):
        var info:=FIT.summary(data)
        performance.update_external(info.total,info.fuel,float(config.fuel),float(data.get("storesCd",-1.)))
    if not from_slider or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):preview.emit(model,display)

func _tank_selector(choices:Array,chosen:int,x:float,y:float,w:float,target:String,fn:Callable)->OptionButton:
    var labels:=choices.map(func(code):return "不安装" if code==0 else LABELS.store_title(code,true))
    var field:=C.field(page,labels,choices.find(chosen),x,y,w,39.,func(index):fn.call(choices[index]))
    C.fit_choice(field,15,str(LABELS.STORES[chosen]).trim_suffix(" 副油箱") if chosen>0 else "")
    field.name=target
    for j in choices.size():field.set_item_metadata(j,choices[j])
    return field

func _set_center(kind:int)->void:
    var trial:=config.duplicate(true)
    trial.centerTank=kind
    _apply_stores(trial)

func _set_wing(kind:int,side_index:int,independent:bool)->void:
    if not independent:
        _fit_station(side_index,kind)
        return
    var trial:=config.duplicate(true)
    var pair:Array=trial.get("wingTanks",[0,0]).duplicate()
    pair[side_index]=kind
    if preferences.mirror:pair[side_index^1]=kind
    trial.wingTanks=pair
    _apply_stores(trial)

func _tanks(data:Dictionary,x:float,y:float,w:float,height:float)->void:
    var summary:=FIT.summary(data)
    var half:=(w-32.)*.5
    var mirror:=bool(preferences.mirror)
    var independent:bool=data.wingOptions.size()>1
    var row:=clampf(height*.245,67.,82.)
    if data.centerOptions.size()>1:
        _field_title("机身中线",x,y,w)
        _tank_selector(data.centerOptions,data.centerTank,x,y+25.,w,"CenterTank",_set_center)
        y+=row
    var wings:=[[],[]]
    for k in 2:
        if independent:wings[k]=data.wingOptions
        elif k<data.options.size():
            wings[k]=data.options[k].filter(func(code):return code==0 or FIT.capacity(data,code)>0.)
    if wings[0].size()>1 or wings[1].size()>1:
        for k in 2:
            var left:=x+k*(half+32.)
            var caption:=("左翼" if k==0 else "右翼")+("独立油箱" if independent else "挂点 %02d"%(k+1))
            _field_title(caption,left,y,half)
            var chosen:int=data.wingTanks[k] if independent else data.stations[k]
            var field:=_tank_selector(wings[k],chosen if chosen in wings[k] else 0,left,y+25.,half,
                "WingTank"+str(k),_set_wing.bind(k,independent))
            field.disabled=(mirror and k==1) or wings[k].size()<2
            field.tooltip_text="与左翼同步。可在挂载与挂点页切换联动。" if field.disabled and mirror else (
                "独立于相邻导轨" if independent else "选择副油箱会替换该挂点的原有外挂。")
        if mirror:
            var link:=TextureRect.new()
            link.texture=C.icon("link")
            link.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
            link.modulate=C.PALE
            C.place(page,link,x+half+5.,y+34.,22.,22.)
        y+=row
    _field_title("初始充填比例    /    全部副油箱",x,y,w)
    external_percent=HSlider.new()
    external_percent.name="ExternalFuel"
    external_percent.step=.1
    external_percent.value=data.externalFuel*100.
    external_percent.editable=summary.tanks>0
    external_percent.value_changed.connect(_external_fuel.bind(true))
    external_percent.drag_ended.connect(func(changed):if changed:preview.emit(model,display))
    C.place(page,external_percent,x,y+30.,w-143.,30.)
    external_value=SpinBox.new()
    external_value.name="ExternalFuelValue"
    external_value.suffix="%"
    external_value.step=.1
    external_value.value=data.externalFuel*100.
    external_value.editable=summary.tanks>0
    external_value.value_changed.connect(_external_fuel.bind(false))
    C.place(page,external_value,x+w-130.,y+25.,130.,39.)
    y+=row
    external_caption=C.label(page,"",x,y,w,27.,15,C.PALE,2)
    var note:="选择油箱后再设充填比例。未装油箱时外油为零。" if summary.tanks==0 else (
        "中线和独立翼箱不占导轨。中线质量平分到左右两侧。" if independent else
        "翼下油箱会占用相应挂点。中线质量平分到左右两侧。")
    var tip:=C.label(page,note,x,y+26.,w,44.,14,C.MUTED)
    tip.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    tip.vertical_alignment=VERTICAL_ALIGNMENT_TOP

func _stations(data:Dictionary,x:float,y0:float,w:float,height:float,tanks:bool)->void:
    var half:=(w-42.)*.5
    var top:=y0
    if charts[model].get("navigation_only",false):
        C.label(page,"导航构型",x,top,w,35.,21,C.INK,1)
        var note:=C.label(page,"本机不带外挂。可在上方调整内油，再从机体参数观察总质量、翼载和推重比的变化。",x,top+40.,w,72.,16,C.MUTED)
        note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        return
    if not tanks and height>376.:
        _field_title("挂载预设",x,top,w)
        top+=28.
    var automatic:=2 if int(config.scenario)==6 and config.loadout==0 else int(config.loadout)
    var preset:=4 if config.has("stations") or config.has("centerTank") or config.has("wingTanks") else automatic
    var presets:=LABELS.fit_names(model,STORES)
    if preset==4:presets.append("自定义挂载")
    C.field(page,presets,preset,x,top,w-151.,41.,_preset).tooltip_text="选择挂载预设会同时清空已选副油箱。"
    var required:=model=="MiG-29A"
    var linked:=required or bool(preferences.mirror)
    var lock:=C.button(page,"联动" if linked else "独立",x+w-139.,top,139.,41.,func():
        preferences.mirror=not preferences.mirror
        if preferences.mirror:
            config.stations=data.stations.duplicate()
            for s in range(0,data.stations.size(),2):
                if INVENTORY.tandem(model,s):continue
                if config.stations[s] in data.options[s+1]:config.stations[s+1]=config.stations[s]
            if config.has("wingTanks"):config.wingTanks[1]=config.wingTanks[0]
            var joined:=_stores_for(config)
            if not joined.is_empty():FIT.compact(config,joined)
            preview.emit(model,display)
        settings_changed.emit()
        redraw_page(),"active" if linked else "default","link",16)
    lock.disabled=required
    lock.tooltip_text="本机型按左右成对挂载，修改左侧同步右侧" if required else "左右同位置的挂点联动"
    top+=47. if height<322. else 52.
    var order:=INVENTORY.station_order(model,charts[model].get("stations",[]),data.stations.size())
    order=order.filter(func(k):return k+1<data.options.size() and (data.options[k].size()>1 or data.options[k+1].size()>1))
    var step:=minf(90.,(y0+height-top)/maxi(1,order.size()))
    var line:=21. if step<61. else 25.
    var field_h:=clampf(step-line-4.,28.,45.)
    for row in order.size():
        var y:=top+row*step
        var paired:=linked and not INVENTORY.tandem(model,order[row])
        if paired:
            var link:=TextureRect.new()
            link.texture=C.icon("link")
            link.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
            link.modulate=C.PALE
            link.tooltip_text="对称挂点 · 修改左侧同步右侧"
            C.place(page,link,x+half+10.,y+line+(field_h-22.)*.5,22.,22.)
        for s in 2:
            var i:int=order[row]+s
            var opts:Array=data.options[i]
            var labels:Array=[]
            for value in opts:labels.append(LABELS.store_title(value,true))
            var idx:=opts.find(data.stations[i])
            var kg:float=data.weights[data.stations[i]]
            var px:=x+s*(half+42.)
            var level:="内" if row==0 else "外" if row==order.size()-1 else "中"
            if model=="F-15C":level={0:"翼内轨",2:"翼外轨",6:"机身前",4:"机身后"}.get(order[row],level)
            if model=="F-CK-1A":level={0:"内翼",2:"外翼",4:"翼尖"}.get(order[row],level)
            var side_label:=INVENTORY.role_name(model,i) if INVENTORY.tandem(model,i) else ("左" if s==0 else "右")+level
            var text_:="%02d   %s"%[i+1,side_label]
            _field_title(text_,px,y,half)
            var mass:=C.label(page,"%.0f kg"%kg,px+half-91.,y,89.,25.,15,C.MUTED,2)
            mass.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            var box:=C.field(page,labels,idx,px,y+line,half,field_h,func(j):_fit_station(i,opts[j]))
            var code:int=opts[idx]
            C.fit_choice(box,15,str(LABELS.STORES[code]).trim_suffix(" 副油箱") if code>0 else "")
            for j in opts.size():box.set_item_metadata(j,opts[j])
            box.name="station_"+str(i)
            box.disabled=paired and s==1
            var basis:=LABELS.store_basis(model,opts[idx])
            box.tooltip_text="跟随左侧挂点 %02d，不能单独设置"%i if box.disabled else LABELS.store_title(opts[idx])+("" if basis.is_empty() else " · "+basis)

func _roster()->void:
    if is_instance_valid(get_node_or_null("MissionEditor")):return
    var editor:=preload("res://mission_editor.gd").new()
    C.full(self,editor)
    editor.launch.connect(func(data):roster_launch.emit(data,editor))
    editor.open(self)

func _scenarios()->void:
    var library:=preload("res://mission_library.gd").new()
    C.place(page,library,0.,64.,size.x,size.y-64.)
    library.notice.connect(notice.emit)
    library.apply_plan.connect(_use_plan)
    library.edit_team.connect(_roster)
    library.setup(config,task_state,aircraft_options,catalog,fields,TASK.names(),side,_light_scheme(),charts)
    primary=library.primary
    _call_to_action(primary)

func _use_plan(values:Dictionary)->void:
    if values.aircraft not in aircraft_options:return
    if not FIT.valid_fields(values) or not FIT.matches(values,_stores_for(values)):
        notice.emit("存档中的挂载或油量与当前机型不兼容，飞行计划未更改。")
        return
    # A mission picked from the library copies the current conditions. Only a
    # stored plan brings its own hour and weather, at a new airport as well.
    var moved:=int(config.runway)!=int(values.runway)
    var stored:=roundi(float(values.get("hour",config.hour))*3600.)!=roundi(float(config.hour)*3600.) or int(values.get("weather",config.weather))!=int(config.weather)
    FIT.clear(config)
    config.erase("opposingWingman")
    config.erase("startPreset")
    config.merge(values,true)
    if not START_PROFILE.valid(int(config.scenario),str(config.get("startPreset","standard"))):
        config.erase("startPreset")
    model=config.aircraft
    map_selected=false
    _navigate(0)
    plan_changed.emit("restore" if stored else "runway" if moved else "scenario")

func _options_row(key:String,labels:Array,x:float,y:float,w:float,columns:int)->void:
    for idx in labels.size():
        var enabled:=bool(int(preferences[key])&(1<<idx))
        var button:=C.button(page,labels[idx],x+(w+5.)/columns*(idx%columns),y+(idx/columns)*53.,
            (w+5.)/columns-5.,48.,func():
                preferences[key]=int(preferences[key])^(1<<idx)
                settings_changed.emit()
                redraw_page(),"selected" if enabled else "default","checkmark" if enabled else "",16)
        button.tooltip_text=labels[idx]

func _labels()->void:
    var x:=side+32.
    var w:=width_-64.
    var half:=(w-12.)*.5
    _title("标记与信息",x,88.,w)
    for i in 3:
        var tab_:=i
        C.button(page,["标记","态势","信息"][i],x+i*w/3.,159.,w/3.,52.,func():
            label_page=tab_
            redraw_page(),"nav" if label_page==i else "ghost","",18)
    if label_page<2:
        if label_page==0:_settings_line("画面内标记","labels",233.)
        else:_settings_line("画面外方向提示","edges",233.)
        _field_title("对象范围",x,303.,half)
        _field_title("显示视角",x+half+12.,303.,half)
        _focus_mark("label_filter",x,303.,half,78.)
        _focus_mark("label_view",x+half+12.,303.,half,78.)
        C.field(page,["所有阵营","仅其他阵营","仅己方"],preferences.label_filter,x,335.,half,46.,func(i):
            preferences.label_filter=i;settings_changed.emit())
        C.field(page,["全部","仅座舱","仅机外"],preferences.label_view,x+half+12.,335.,half,46.,func(i):
            preferences.label_view=i;settings_changed.emit())
        _field_title("显示距离上限",x,403.,w)
        _focus_mark("label_distance",x,403.,w,79.)
        var distances:=[1,3,5,10,20,50,80,100,150,180]
        C.field(page,distances.map(func(km):return "%d km"%km),distances.find(preferences.label_distance),x,436.,w,46.,
            func(i):preferences.label_distance=distances[i];settings_changed.emit())
        _settings_line("其他飞机仅显示传感器或目视航迹","only_tracks",493.)
        _settings_line("显示离架挂载","label_objects",547.)
        _settings_line("显示本机标记","own_marker",601.)
        if label_page==1:_settings_line("显示方向箭头旁的信息","edge_detail",655.)
        var y:=718. if label_page==1 else 664.
        _field_title("标记内容",x,y,w)
        var columns:=7 if w>=950. else 4
        _focus_mark("marker_fields",x,y,w,77. if columns==7 else 130.)
        _options_row("marker_fields",["机型","距离","高度","速度","过载 G","机体状态","飞行员状态"],x,y+29.,w,columns)
        var reasons:=PackedStringArray()
        if preferences.only_tracks:reasons.append("仅航迹（断电仍保留目视）")
        if int(preferences.label_filter)==1:reasons.append("隐藏己方")
        elif int(preferences.label_filter)==2:reasons.append("隐藏其他阵营")
        if int(preferences.label_view)==1:reasons.append("仅座舱显示")
        elif int(preferences.label_view)==2:reasons.append("仅机外显示")
        reasons.append("距离 ≤ %d km"%int(preferences.label_distance))
        C.label(page,C.UI.text("过滤")+"    "+"  ·  ".join(reasons),x,y+(81. if columns==7 else 134.),w,30.,14,C.MUTED)
    else:
        _settings_line("命中与损伤提示","feedback",236.)
        var definitions:=[["提示内容","feedback_level",["简洁","含部件","时间与完整度"]],
            ["推送条件","feedback_condition",["全部相关事件","仅本机受损","仅命中反馈","仅严重故障"]],
            ["通知视角","feedback_view",["全部视角","仅机外","关闭"]],
            ["停留时间","feedback_life",["2 秒","4 秒","6 秒","10 秒"]]]
        for i in definitions.size():
            var j:=i
            var xx:=x+(half+12.)*(i%2)
            var yy:=316.+(i/2)*91.
            var key:String=definitions[i][1]
            var initial:=int(preferences[key]) if i<3 else [2,4,6,10].find(int(preferences[key]))
            _field_title(definitions[i][0],xx,yy,half)
            _focus_mark(key,xx,yy,half,70.)
            C.field(page,definitions[i][2],initial,xx,yy+26.,half,44.,func(v):
                preferences[key]=v if j<3 else [2,4,6,10][v]
                settings_changed.emit()
                redraw_page())
        _field_title("底部信息条内容",x,512.,w)
        _focus_mark("strip_fields",x,512.,w,238.)
        _options_row("strip_fields",["表速","真空速","马赫数","海拔高度","离地高度","升降率","航向","迎角","过载","发动机","燃油"],x,547.,w,3)
        C.label(page,"Ctrl + Shift + I    切换当前视角信息条",x,759.,w,49.,16,C.MUTED)

func _local_time(x:float,y:float,w:float,h:float)->void:
    var edit:=LineEdit.new()
    edit.name="LocalClock"
    edit.alignment=HORIZONTAL_ALIGNMENT_CENTER
    edit.max_length=8
    edit.add_theme_font_override("font",C.font(2))
    edit.add_theme_font_size_override("font_size",15)
    edit.tooltip_text="当地时间，可输入时分秒，例如 18:36:05"
    var secs:=ZONES.wall_seconds(float(config.hour),fields[int(config.runway)])
    edit.text=preload("res://flight_history.gd").stamp(secs)
    var slot:=minf(100.,w*.52)
    C.place(page,edit,x+w-slot,y,slot,h)
    var slider:=HSlider.new()
    slider.name="DayTime"
    slider.min_value=0
    slider.max_value=86399
    slider.step=1
    slider.value=secs
    slider.tooltip_text="从午夜到深夜，拖动后松开应用"
    C.place(page,slider,x,y,w-slot-7.,h)
    slider.value_changed.connect(func(v):
        edit.text=preload("res://flight_history.gd").stamp(roundi(v))
        if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):_set_clock(roundi(v)))
    slider.drag_ended.connect(func(changed):
        if changed:_set_clock(roundi(slider.value)))
    var submit:=func():
        var parts:=edit.text.strip_edges().split(":")
        var valid:=parts.size() in [2,3]
        var n:=0
        for i in 3:
            var part:=parts[i] if i<parts.size() else "0"
            if not part.is_valid_int() or part.to_int()<0 or part.to_int()>(23 if i==0 else 59):valid=false
            n=60*n+part.to_int()
        if not valid:n=ZONES.wall_seconds(float(config.hour),fields[int(config.runway)])
        slider.set_value_no_signal(n)
        edit.text=preload("res://flight_history.gd").stamp(n)
        if valid:_set_clock(n)
    edit.text_submitted.connect(func(_raw):edit.release_focus())
    edit.focus_exited.connect(submit)

func _set_clock(seconds:int)->void:
    # Wall clock at the airport, stored on the civil clock of the simulation.
    var hour:=ZONES.civil_hour(seconds,fields[int(config.runway)])
    if roundi(hour*3600.)==roundi(float(config.hour)*3600.):return
    config.hour=hour
    plan_changed.emit("hour")
