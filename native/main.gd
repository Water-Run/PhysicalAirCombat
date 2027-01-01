# SPDX-License-Identifier: GPL-3.0-or-later
extends Node

const C=preload("res://carbon.gd")
const STAND_POSE=preload("res://stand_pose.gd")
const HOME=preload("res://home.gd")
const DRIVER=preload("res://input.gd")
const ROOM=preload("res://room.gd")
const FLIGHT=preload("res://flight_scene.gd")
const OVERLAY=preload("res://overlay.gd")
const CHART=preload("res://navmap.gd")
const FORECAST=preload("res://forecast.gd")
const DSH_RUNTIME=preload("res://dsh/dsh_runtime.gd")
const AGENT_PANEL=preload("res://agent_panel.gd")
const LLM_SETTINGS=preload("res://llm_settings.gd")
var forecast_service:=FORECAST.new()
var dsh:DSH_RUNTIME
var command_page:=preload("res://command_page.gd").new()
var command_console:=preload("res://console/panel.gd").new()
var agent_panel:AGENT_PANEL
var llm_modal:Control
var live_weather:=false
var auto_hour:=true
const INSTALL=preload("res://installation.gd")
const REG=preload("res://components/registry.gd")
const NOTES=preload("res://components/words.gd")

enum State { STARTUP, MENU, OPENING, LOCAL, REMOTE, PAUSE, REPLAY, TOUR }
const TOUR_VIEW=preload("res://map_tour.gd")
var tour:TOUR_VIEW
var inspection_menu:
    get:return hud.apps.inspection if is_instance_valid(hud) else null
const TAPE=preload("res://flight_tape.gd")
const REPLAY=preload("res://replay.gd")
var tape:=TAPE.new()
var playback:REPLAY
var play_path:=""
var offline_playback:=false
var held_view:=0
var dump_alert:=false
var right_start:=-1
var right_drag:=0.
var free_look:=false
var mode:=State.STARTUP
var last_mode:=State.LOCAL
var runtime:RefCounted
var meter:=preload("res://store_meter.gd").new()
var data_root:=""
var selection:={"aircraft":HOME.DEFAULT_AIRCRAFT,"runway":0,"scenario":0,"weather":1,"loadout":0,"fuel":.75,
    "assist":true,"hour":16.5,"seed":20,"players":1,"wingman":"F-5A","opponent":"MiG-29A","opponentLoadout":0}
var default_options:={"liveries":{},"volume":.75,"ui_gain":.50,"bgm":.25,"fov":64.,"resolution":1.,"upscaler":0,"quality":2,"head_motion":true,
    "military_icons":0,"flight_pins":"","frame_limit":0,"vsync":false,"taa":true,"touch":false,"gyro":false,"axes":false,"view":0,"scene_location":0,"scene_weather":0,"scene_hour":0,
    "all_vision":false,"view_strip":0,"palette":2,"accent":0,"backdrop":0,"units":0,"naming":2,"localized_names":true,"language":"system","local_place_names":false,"domestic_aliases":true,"external_cabin":false,"mirror":true,"live_weather":true,"observe_attached":false,"observe_objects":true,
    "observe_fragments":false,"photo":false,"labels":false,"edges":false,"edge_detail":true,
    "own_marker":true,"feedback_level":1,"feedback_condition":0,"feedback_view":0,"feedback_life":4,
    "stats_mode":1,"feedback":true,"marker_fields":3,"label_view":0,"label_filter":0,"label_objects":true,
    "label_distance":10,"only_tracks":false,"strip_fields":2047}
var preferences:Dictionary={}
var run_config:Dictionary={}
var fields:Array
var models:Array=[]
const SOUND=preload("res://menu_sound.gd")
const GLASS=preload("res://glass.gd")
# Still open when it comes from the launcher, with the theme playing.
var menu_audio:SOUND=SOUND.take()
# The window shows the desktop around the emblem until the menu is ready.
var glass:=false
# The window fills the screen once the menu is there.
var whole:=false
const LOADING_RATE:=120
var shell:=CanvasLayer.new()
var layer:=Control.new()
var home:HOME
var hud:OVERLAY
var map:CHART
var cover:Control
var gallery:=preload("res://flight_gallery.gd").new()
const LOADER=preload("res://loading.gd")
var banner:Label
var guide:Control
var driver:=DRIVER.new()
var room:=ROOM.new()
var flight:FLIGHT
var frame:Dictionary={}
var packet:=""
var previous:Dictionary={}
var pending:Dictionary={}
var network_packet:=""
var network_delta:=0.
var network_clock:=0.
var network_config:Dictionary={}
var generation:=-1
var accumulator:=.0
var last_axes:Dictionary={}
var recorded_axes_queue:Array[Dictionary]=[]
var frozen:=false
var pending_menu:=false
const REVEAL_GROUP:=6
var bay:=preload("res://bay.gd").new()
var preview_time:=0.
var preview_distance:=22.8
var preview_point:Array=[]
var preview_heading:=0.
var preview_speed:=170.
var preview_ground:=0.
var preview_approach:=false
var field_wait:=false
var field_queued:=0
var field_spinner:Control
var preview_air:={}
var preview_choice:=[]
var preview_model:=""
var touch_pair_time:=-1000
var touch_pair:Dictionary={}
var preview_accumulator:=0.
var view_type:=-1
var script_test:=false
var quick:=false
var arguments:PackedStringArray
var screenshot_requested:=false
var paused_view:Dictionary={}
var photo_selector:Control
var photo_slash:=false
var error_count:=0
var binding_sheet:Control
var runtime_speed:=1.
const FRAME_MONITOR=preload("res://frame_monitor.gd")
var monitor:FRAME_MONITOR:
    get:
        if not is_instance_valid(hud) or not hud.apps.applets.has("fps"):return null
        return hud.apps.applets.fps if hud.apps.applets.fps.visible else null
var earth_cache:Dictionary={}
var earth_thread:Thread
var decoder:MeshInstance3D
var captured:Dictionary={}

# Desktop logical size changes gradually with the available pixels. Keep
# touch targets and compact laptop layouts at their original design sizes.
func _desktop_density()->void:
    var window:=get_window()
    var pixels:=window.size
    var ratio:=minf(pixels.x/1600.,pixels.y/900.)
    var width:=roundi(clampf(1600.*ratio,1600.,2000.)/16.)*16
    var design:=Vector2i(width,roundi(width*9./16.))
    if window.content_scale_size!=design:window.content_scale_size=design

func _ready()->void:
    print("PhysicalAirCombat • ",RenderingServer.get_current_rendering_method()," • ",RenderingServer.get_video_adapter_name())
    arguments=OS.get_cmdline_user_args()
    script_test=arguments.has("--qa")
    if not OS.has_feature("mobile") and not arguments.has("--mobile") and DisplayServer.get_name()!="headless":
        _desktop_density()
        get_window().size_changed.connect(_desktop_density,CONNECT_DEFERRED)
    quick=arguments.has("--fly")
    for opt in arguments:
        if opt.begins_with("--replay="):
            play_path=opt.substr(9)
            quick=true
    whole=not script_test and not OS.has_feature("mobile") and DisplayServer.get_name()!="headless" and not arguments.has("--windowed")
    glass=not script_test and GLASS.available()
    if glass:
        GLASS.clear(get_window())
        # Without the launcher there is no mark yet whose place to keep.
        if GLASS.mark_width<=0.:GLASS.spread(get_window(),whole)
    else:GLASS.solid(get_window(),whole)
    OS.low_processor_usage_mode=false
    if not script_test:INSTALL.upgrade_profile()
    get_tree().auto_accept_quit=false
    if menu_audio.get_parent()==null:add_child(menu_audio)
    add_child(shell)
    C.full(shell,layer)
    layer.theme=C.theme()
    add_child(driver)
    driver.action.connect(_command)
    driver.notice.connect(_notice)
    add_child(room)
    room.joined.connect(_joined)
    room.received.connect(_snapshot)
    room.lost.connect(_lost)
    room.warning.connect(_notice)
    _preferences()
    add_child(forecast_service)
    forecast_service.received.connect(_forecast_arrived)
    live_weather=preferences.live_weather and (not script_test or arguments.has("--qa-weather")) and not quick and not arguments.has("--offline")
    # An hour given on the command line is a chosen start, like a loaded plan.
    auto_hour=(not script_test or arguments.has("--qa-weather")) and not quick and not Array(arguments).any(func(item):return item.begins_with("--hour="))
    if auto_hour:_local_clock()
    _loading("正在加载飞行数据")
    RenderingServer.frame_pre_draw.connect(_step_ahead)
    RenderingServer.frame_post_draw.connect(_collect_ahead)
    if script_test and DisplayServer.get_name()!="headless":
        RenderingServer.frame_post_draw.connect(_loading_capture)
    call_deferred("_boot")

func _presentation_settings()->void:
    # Presentation timing belongs to the window. The fixed-step world,
    # recorder, replay cursor and preview input clock retain their own rates.
    var cap:=int(preferences.frame_limit)
    if cap!=0 and (cap<20 or cap>500):cap=0
    preferences.frame_limit=cap
    # The emblem needs few frames. The rest of the machine is for loading.
    var rate:=mini(cap,LOADING_RATE) if cap>0 else LOADING_RATE
    if not glass:rate=cap
    if Engine.max_fps!=rate:Engine.max_fps=rate
    if DisplayServer.get_name()=="headless":return
    var desired:=DisplayServer.VSYNC_ENABLED if preferences.vsync else DisplayServer.VSYNC_DISABLED
    if DisplayServer.window_get_vsync_mode()!=desired:
        DisplayServer.window_set_vsync_mode(desired)

func _read_options(store:ConfigFile)->Dictionary:
    var result:=default_options.duplicate(true)
    for key in default_options:
        var value=store.get_value("flight",key,default_options[key])
        if typeof(value)==typeof(default_options[key]):result[key]=value
    return result

func _write_options(path:String)->Error:
    var store:=ConfigFile.new()
    for k in default_options:store.set_value("flight",k,preferences[k])
    return store.save(path)

func _preferences()->void:
    if OS.has_feature("mobile"):
        default_options.quality=0
        default_options.resolution=.8
        default_options.taa=false
        default_options.touch=false
        default_options.gyro=true
    default_options.merge(HOME.SIM_DEFAULTS)
    preferences=default_options.duplicate(true)
    var store:=ConfigFile.new()
    if not script_test and store.load("user://display.ini")==OK:
        preferences=_read_options(store)
    _presentation_settings()
    preferences.naming=clampi(int(preferences.naming),0,HOME.LABELS.OPTIONS.size()-1)
    if preferences.language not in HOME.LABELS.LOCALES:preferences.language="system"
    preferences.accent=clampi(int(preferences.accent),0,C.ACCENTS.size()-1)
    preload("res://chart_overlays.gd").style=clampi(int(preferences.military_icons),0,2)
    preload("res://airspeed_units.gd").preference=int(preferences.units)
    HOME.LABELS.configure(preferences)
    C.apply_palette(home._light_scheme() if is_instance_valid(home) and home.ready_ui else preferences.palette==1,preferences.accent)
    layer.theme=C.theme()
    for k in HOME.SIM_DEFAULTS:selection[k]=preferences[k]
    selection.physicsHz=540
    selection.assist=int(selection.assistLevel)>0
    preferences.quality=clampi(preferences.quality,0,3)
    preferences.upscaler=clampi(preferences.upscaler,0,2)
    preferences.volume=clampf(preferences.volume,0.,1.)
    preferences.fov=clampf(preferences.fov,43.,90.)
    preferences.resolution=clampf(preferences.resolution,.55,1.25)
    for item in arguments:
        if item=="--mig":selection.aircraft="MiG-29A"
        elif item=="--mobile":preferences.merge({"quality":0,"touch":true,"gyro":true,"resolution":.8,"taa":false},true)
        elif item.begins_with("--view="):preferences.view=clampi(item.get_slice("=",1).to_int(),0,11)
        elif item.begins_with("--mission="):selection.scenario=clampi(item.get_slice("=",1).to_int(),0,HOME.MISSION.size()-1)
        elif item.begins_with("--field="):selection.runway=maxi(0,item.get_slice("=",1).to_int())
        elif item.begins_with("--quality="):preferences.quality=clampi(item.get_slice("=",1).to_int(),0,3)
        elif item.begins_with("--hour="):selection.hour=clampf(item.get_slice("=",1).to_float(),0.,23.99)
    driver.gyro=preferences.gyro
    menu_audio.apply(preferences)

func _save_settings()->void:
    preload("res://chart_overlays.gd").style=clampi(int(preferences.military_icons),0,2)
    preload("res://airspeed_units.gd").preference=int(preferences.units)
    HOME.LABELS.configure(preferences)
    C.apply_palette(home._light_scheme() if is_instance_valid(home) and home.ready_ui else preferences.palette==1,preferences.accent)
    layer.theme=C.theme()
    _presentation_settings()
    if not script_test:_write_options("user://display.ini")
    driver.gyro=preferences.gyro
    menu_audio.apply(preferences)
    if flight!=null:flight.settings(preferences)
    if is_instance_valid(hud) and hud.on_glass!=(preferences.touch or OS.has_feature("mobile")):
        hud.on_glass=preferences.touch or OS.has_feature("mobile")
        hud.layout()
        hud.set_aids(hud.on_glass)
        if is_instance_valid(hud.pause_sheet):hud.move_child(hud.pause_sheet,-1)
    if home!=null and preview_choice!=[preferences.scene_location,preferences.scene_weather,preferences.scene_hour]:
        _pick_view()
        home.redraw_page()
        if home.section==0:_preview(home.model,0)

func _loading(status:String) -> void:
    if cover!=null:
        cover.queue_free()
        cover.hide()
    cover=LOADER.new()
    C.full(layer,cover)
    var photo:Dictionary={}
    var location:="基于物理的飞行战斗模拟器    /    "+str(ProjectSettings.get_setting("application/config/version"))
    if mode==State.OPENING:
        var field:Dictionary=fields[int(run_config.runway)]
        photo=gallery.choose(frame,field,run_config,not script_test)
        if not photo.is_empty():
            photo.title=gallery.title(photo,field,preferences.naming)
            location=HOME.LABELS.short_name(frame.own.id)+"    /    "+HOME.AIRFIELD_GUIDE.field_name(field,true)+"    RWY "+str(field.end)
            if script_test:print("QA flight photograph ",photo.id,"  ",photo.subject)
    if not photo.is_empty():_close_glass()
    cover.open(photo,location,status,6,glass)

func _close_glass()->void:
    if not glass:return
    glass=false
    GLASS.solid(get_window(),whole)
    _presentation_settings()

func _clear_cover()->void:
    _close_glass()
    if cover!=null:
        cover.hide()
        cover.queue_free()
        cover=null

func _loading_capture()->void:
    if not is_instance_valid(cover) or not cover.visible:return
    var name_:String="loading" if mode==State.OPENING else "boot"
    var tag:=name_+"-first" if cover.elapsed<.37 else name_+"-motion"
    if captured.has(tag):return
    captured[tag]=true
    var folder:=ProjectSettings.globalize_path("res://../build/qa-native") if OS.has_feature("editor") else ProjectSettings.globalize_path("user://qa-native")
    DirAccess.make_dir_recursive_absolute(folder)
    get_viewport().get_texture().get_image().save_png(folder+"/"+tag+".png")
    print("QA animation ",tag,"  stage ",cover.stage,"  bearing ",cover.bearing)

func _load_ground(point:Array)->void:
    if not earth_cache.is_empty():return
    decoder=FLIGHT.LAND.new()
    earth_thread=Thread.new()
    var decode:Callable=decoder.prepare.bind(REG.ground(data_root),point,int(preferences.quality)==0)
    if earth_thread.start(decode,Thread.PRIORITY_LOW)==OK:
        while earth_thread.is_alive():
            await get_tree().process_frame
        earth_cache=earth_thread.wait_to_finish()
    else:earth_cache=decode.call()
    earth_thread=null
    decoder.free()
    decoder=null

func _fail(message:String)->void:
    push_error(message)
    error_count+=1
    mode=State.STARTUP
    driver.flight_active=false
    if glass:
        _close_glass()
        # The words are placed by the size of the page.
        for i in 2:await get_tree().process_frame
    _loading(message)
    var words:=C.label(cover,message,layer.size.x*.5-360.,layer.size.y*.5+56.,720.,72.,18,C.INK)
    words.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    words.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    C.button(cover,"退出",layer.size.x*.5-152.,layer.size.y*.5+142.,143.,51.,get_tree().quit,"secondary","close")
    if script_test:get_tree().quit(1)

# Components are a choice of the player, not a fault of the program. Say
# what is missing and offer the way to change it.
func _needs(lacks:PackedStringArray)->void:
    print("Components needed  "," ".join(lacks))
    mode=State.STARTUP
    driver.flight_active=false
    _close_glass()
    var reason:=NOTES.needs(lacks)
    _loading(reason)
    cover.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
    var page:=ColorRect.new()
    page.color=C.BASE
    C.full(cover,page)
    var column:=Control.new()
    page.add_child(column)
    column.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
    var mark:=TextureRect.new()
    mark.texture=preload("res://aircombat.svg")
    mark.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    C.place(column,mark,-320.,-150.,72.,72.)
    C.label(column,"PhysicalAirCombat",-320.,-62.,640.,52.,36,C.INK,1)
    var words:=C.label(column,reason,-320.,4.,640.,92.,20,C.MUTED)
    words.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    words.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    var choices:=[C.button(column,NOTES.text("open_launcher"),-320.,112.,300.,56.,_open_launcher,"primary","launch",18),
        C.button(column,NOTES.text("quit"),-8.,112.,180.,56.,get_tree().quit,"secondary","close",18)]
    for choice in choices:
        choice.alignment=HORIZONTAL_ALIGNMENT_LEFT
        choice.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    choices[0].grab_focus()
    if script_test:get_tree().quit(3)

func _open_launcher()->void:
    frozen=true
    get_tree().auto_accept_quit=true
    if menu_audio.get_parent()!=self:menu_audio.queue_free()
    get_tree().change_scene_to_file.call_deferred(REG.LAUNCHER)

# Every aircraft in a frame that has no usable exterior here.
func _absent(value:Dictionary,extra:Array=[])->String:
    var ids:=extra.duplicate()
    ids.append(value.get("own",{}).get("id",""))
    for peer in value.get("peers",[]):ids.append(peer.get("id",""))
    var names:=PackedStringArray()
    for id in ids:
        if REG.exterior(str(id)).is_empty() and HOME.LABELS.short_name(str(id)) not in names:names.append(HOME.LABELS.short_name(str(id)))
    return ", ".join(names)

func _read(request:Dictionary)->bool:
    if request.get("op")=="frame":request["packedDebris"]=true
    packet=runtime.exchange(JSON.stringify(request,"",false,true))
    var result=JSON.parse_string(packet)
    if not result is Dictionary or not result.get("ok",false):
        _fail("仿真请求失败  "+str(result.get("error","")) if result is Dictionary else "仿真响应不可读")
        return false
    frame=result
    if frame.has("siteCount"):frame["burnSites"]=runtime.burn_sites()
    return true

func _boot()->void:
    for i in 3:await get_tree().process_frame
    cover.advance(1,"正在检查本地飞行数据")
    if OS.has_feature("android"):
        var install_job:=Thread.new()
        if install_job.start(INSTALL.locate)==OK:
            while install_job.is_alive():
                await get_tree().process_frame
            data_root=install_job.wait_to_finish()
        else:
            data_root=INSTALL.locate()
    else:
        data_root=INSTALL.locate()
    if data_root.is_empty():
        _needs(PackedStringArray(["core"]))
        return
    REG.use_core(data_root)
    var ready:=REG.readiness()
    if not ready.ready:
        _needs(ready.lacks)
        return
    var map_root:=REG.ground(data_root)
    cover.advance(2,"正在初始化飞行与动力系统")
    await get_tree().process_frame
    runtime=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(data_root,REG.terrain_file(data_root)):
        _fail("无法初始化本机飞行核心")
        return
    fields=JSON.parse_string(FileAccess.get_file_as_string(map_root+"/airfields.json"))
    selection.runway=clampi(selection.runway,0,fields.size()-1)
    var info:Dictionary=JSON.parse_string(runtime.exchange('{"op":"info"}'))
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data_root+"/fleet.json"))
    var inventory:=HOME.INVENTORY.scan(info.aircraft,fleet,data_root)
    models.assign(inventory.models)
    if inventory.pilots.is_empty():
        _needs(PackedStringArray(["pilot"]))
        return
    if selection.aircraft not in inventory.pilots:
        selection.aircraft=HOME.DEFAULT_AIRCRAFT if HOME.DEFAULT_AIRCRAFT in inventory.pilots else inventory.pilots[0]
        HOME.FIT.clear(selection)
    for key in ["wingman","opponent"]:
        if selection[key] not in models:selection[key]=selection.aircraft
    bay.data_root=data_root
    bay.high_quality=preferences.quality>=1
    add_child(bay)
    home=HOME.new()
    home.bay=bay
    home.input_profile=driver.hotas
    home.runtime=runtime
    home.charts=fleet
    home.trial_stores.install(info.get("trialStores",[]),info.get("guns",[]))
    home.aircraft_options.assign(inventory.pilots)
    dsh=DSH_RUNTIME.new()
    dsh.name="DshRuntime"
    add_child(dsh)
    dsh.boot(self,script_test)
    add_child(command_page)
    command_page.setup()
    command_page.requested.connect(_show_commands)
    command_page.dismissed.connect(_close_commands)
    C.full(command_page.body,command_console)
    command_console.setup(dsh)
    command_console.open_requested.connect(_show_commands.bind(false))
    command_console.close_requested.connect(_close_commands)
    home.dsh=dsh
    home.record_source=tape
    home.open_agent.connect(_open_agent)
    home.plan_changed.connect(_plan_changed)
    home.navigated.connect(func():
        if is_instance_valid(banner):_expire_notice(banner.get_instance_id()))
    _pick_view()
    C.full(layer,home)
    home.hide()
    preload("res://performance.gd").install(data_root)
    preload("res://airfield_guide.gd").install(map_root)
    if FileAccess.file_exists(data_root+"/escape_trials.json"):
        home.wiki.trials=JSON.parse_string(FileAccess.get_file_as_string(data_root+"/escape_trials.json"))
    var atlas:RefCounted=ClassDB.instantiate("FlightAtlas")
    if atlas!=null and atlas.open(map_root,REG.terrain_file(data_root)):
        var ridge:=[]
        for i in 121:
            ridge.append([i/120.,maxf(0.,atlas.elevation(26.,118.+4.*i/120.))])
        home.charts.strait={"heights":ridge}
    home.setup(selection,preferences,fields,models)
    home.live=live_weather
    if preferences.scene_location==0 or int(selection.scenario)==3 or HOME.START_PROFILE.selected(selection)!="standard":_station_view()
    if live_weather:call_deferred("_lookup")
    cover.advance(3,"正在解码地形高度与卫星图层")
    if not quick:await _load_ground(preview_point)
    if earth_cache.has("strait"):
        preload("res://navmap.gd").install_satellite(earth_cache.strait)
        earth_cache.erase("strait")
    if earth_cache.has("coarse"):home.atlas_image=ImageTexture.create_from_image(earth_cache.coarse)
    cover.advance(4,"正在准备三维机体与场景")
    await get_tree().process_frame
    home.launch.connect(_start)
    home.roster_launch.connect(_launch_roster)
    home.tour_requested.connect(_tour_open)
    home.run_trial.connect(func(values:Dictionary):
        run_config=values.duplicate(true)
        _start(true))
    home.configure_inputs.connect(_configure_inputs)
    home.preview.connect(_preview)
    home.preview_display_changed.connect(_preview_display)
    home.center_view.connect(_recenter_display)
    home.settings_changed.connect(_save_settings)
    home.leave.connect(_confirm_exit)
    home.connect_room.connect(_connection)
    home.notice.connect(_notice)
    if not play_path.is_empty():
        _load_replay(play_path)
    elif quick:
        _start()
    else:
        if not await _build_ahead():return
        cover.advance(5,"正在建立操纵与显示连接")
        _menu(true)
        if mode!=State.MENU:return
        await _reveal()
        if mode!=State.MENU:return
        cover.advance(6,"飞行计划已就绪")
        while is_instance_valid(cover) and not cover.can_close(.5 if script_test else 0.):
            await get_tree().process_frame
        if mode!=State.MENU:return
        await _fade_cover()
    if arguments.has("--dsh-test") and ResourceLoader.exists("res://tests/dsh_agent_test.gd"):
        var dsh_probe:Node=load("res://tests/dsh_agent_test.gd").new()
        add_child(dsh_probe)
        dsh_probe.call_deferred("run",self)
    elif script_test and ResourceLoader.exists("res://tests/workflow.gd"):
        var probe:Node=load("res://tests/workflow.gd").new()
        add_child(probe)
        probe.call_deferred("run",self)

func _world(force:=false)->bool:
    # Retain immutable scenery and shader caches between planning and flying.
    if flight!=null and (force or flight.quality!=int(preferences.quality)
            or flight.slot!=int(frame.slot)):
        flight.hide()
        flight.close()
        flight=null
    if flight==null:
        flight=FLIGHT.new()
        add_child(flight)
        if not flight.open(data_root,frame,run_config,preferences,earth_cache):
            _fail("原生场景初始化失败")
            return false
        earth_cache={}
    else:
        flight.select_field(int(run_config.runway))
        flight.config=run_config.duplicate(true)
        flight.air.setup(run_config)
        flight.settings(preferences)
        flight.sound.reset()
        flight.last_tick=-1
    flight.physical=null if run_config.has("generation") else runtime
    return true

func _dispose_controls()->void:
    if flight!=null:flight.inspect_mode=0
    if hud!=null:
        hud.hide()
        hud.queue_free()
        hud=null
    if map!=null:
        map.hide()
        map.queue_free()
        map=null
    if guide!=null:
        guide.hide()
        guide.queue_free()
        guide=null
    driver.clear_held()
    driver.flight_active=false
    if flight!=null:
        flight.pause(false)
        flight.release_previews()
        flight.mirrors=null
        flight.handlight.visible=false
        flight.sunshield.visible=false
        flight.camera.seat_adjust=0.
        flight.camera.h_offset=0.
        flight.camera.v_offset=0.
        for key in flight.aircraft.keys():
            var rig:Node3D=flight.aircraft[key]
            rig.hide()
            rig.queue_free()
        flight.aircraft.clear()
        flight.clear_escapes()
        flight.ownship=null
        flight.fx.queue_free()
        flight.fx=FLIGHT.VFX.new()
        flight.add_child(flight.fx)
        flight.fx.open(flight.air.surface,flight.quality,flight.air.volume)

func _menu(booting:=false)->void:
    _close_photo_selector()
    paused_view.clear()
    _unlock_pointer()
    tape.finish()
    offline_playback=false
    room.exit_room()
    generation=-1
    network_config.clear()
    pending.clear()
    _dispose_controls()
    mode=State.MENU
    Engine.physics_ticks_per_second=120
    Engine.max_physics_steps_per_frame=20
    preview_model=""
    Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
    runtime_speed=1.
    home.map_selected=false
    home.expanded_map=false
    home.expanded_fleet=true
    home.section=9 if not booting and run_config.get("sandbox",0)>0 and not home.trial.is_empty() else 0
    home.model=selection.aircraft
    home.display=0
    if auto_hour:
        _local_clock()
        home.time_of_day=selection.hour
        preview_air.merge({"hour":selection.hour,"day":selection.day},true)
    home.redraw_page()
    home.show()
    _preview(home.model,0)
    if not booting:_clear_cover()

func _pick_view()->void:
    var rng:=RandomNumberGenerator.new()
    if script_test:rng.seed=440
    else:rng.randomize()
    var loc:=int(preferences.scene_location)-1
    if loc<0:loc=0
    loc=clampi(loc,0,HOME.PLACES.size()-1)
    var site:Array=HOME.PLACES[loc]
    preview_heading=0.
    preview_speed=170.
    preview_ground=0.
    preview_approach=false
    preview_point=[site[1],site[2],site[3]]
    var forecast:=int(preferences.scene_weather)-1
    if forecast<0:forecast=rng.randi_range(0,3)
    var hours:=[6.5,9.5,12.,15.,17.5,20.]
    var sun:=int(preferences.scene_hour)-1
    if sun<0:sun=rng.randi_range(0,4)
    preview_air={"weather":clampi(forecast,0,HOME.WEATHER.size()-1),"hour":hours[clampi(sun,0,5)],"weatherSeed":rng.randi_range(0,10000000),"runway":int(selection.runway)}
    # Preview and mission share the active weather and time.
    var base:float=[7020.,3280.,1150.,626.,610.,455.][int(preview_air.weather)]
    if loc!=5:preview_point[2]=minf(float(preview_point[2]),base*.68)
    if preferences.scene_weather>0 and not live_weather:selection.weather=preview_air.weather
    if preferences.scene_hour>0 and not auto_hour:selection.hour=preview_air.hour
    preview_air.weather=selection.weather
    preview_air.hour=selection.hour
    preview_choice=[preferences.scene_location,preferences.scene_weather,preferences.scene_hour]
    home.location=site[0]
    home.origin_point=[float(preview_point[0]),float(preview_point[1])]
    home.forecast=HOME.WEATHER[preview_air.weather]
    home.time_of_day=float(preview_air.hour)
    home.site_index=loc
    if preferences.scene_location==0 or int(selection.scenario)==3 or HOME.START_PROFILE.selected(selection)!="standard":_station_view()
    preview_air=selection.duplicate(true)

func _local_clock(unix_seconds:float=-1.)->void:
    # Every start on the chart keeps UTC+08 civil time. Weather may be manual
    # while the clock still follows the present at the chosen place.
    var now:=(Time.get_unix_time_from_system() if unix_seconds<0. else unix_seconds)+28800.
    selection.day=floori(now/86400.)
    selection.hour=float(floori(fposmod(now,86400.)))/3600.

func _lookup()->void:
    if not live_weather or not is_instance_valid(home):return
    FORECAST.clear(selection)
    home.connection_status="正在同步天气"
    if auto_hour:_local_clock()
    forecast_service.lookup(fields[selection.runway])

func _forecast_arrived(id:String,observed:Dictionary)->void:
    if not live_weather or fields[selection.runway].id!=id:return
    if not observed.is_empty():
        selection.merge(observed,true)
        home.connection_status="机场天气" if not "缓存" in observed.weather_source else "缓存天气"
    else:
        home.connection_status="离线预设"
        selection.weather_source="天气服务离线 · 使用预设"
    if auto_hour:_local_clock()
    if mode in [State.STARTUP,State.MENU]:_plan_changed("observed")

func _station_view()->void:
    var r:Dictionary=fields[selection.runway]
    var preset:=HOME.START_PROFILE.selected(selection)
    var initial:=_normalize(selection)
    HOME.START_PROFILE.apply(selection,initial)
    var origin:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"departure","config":initial})))
    preview_approach=int(selection.scenario)==3
    preview_heading=float(r.heading)
    preview_speed=float(origin.get("speed",115. if preview_approach else 170.))
    preview_ground=float(r.alt)
    if origin.get("ok",false):
        preview_point=origin.position
        preview_heading=origin.heading
        preview_ground=origin.ground
    else:
        preview_point=[r.lat,r.lon,float(r.alt)+390.]
    home.origin_point=[float(preview_point[0]),float(preview_point[1])]
    home.location=r.name+"  "+r.id+" / "+r.end
    if preview_approach and origin.get("ok",false):home.location+="    ·    入口前 %.1f km"%(absf(origin.along)*.001)
    if preset!="standard":home.location=HOME.START_PROFILE.caption(preset)+"    ·    "+home.location
    home.site_index=-1

func _plan_changed(reason:String)->void:
    # The left 3D environment follows the active plan, including saved
    # missions. The display camera is independent of the pilot's spawn.
    if home==null:return
    if reason in ["runway","scenario","restore","startPreset"] or (reason in ["hour","weather","aircraft"] and (int(selection.scenario)==3 or selection.has("startPreset"))):_station_view()
    if reason=="environment":
        live_weather=not live_weather
        # Going online returns to the present. Going manual keeps the clock
        # as it was, following now or fixed at an hour somebody picked.
        if live_weather:auto_hour=true
        preferences.live_weather=live_weather
        _save_settings()
    if reason=="hour":auto_hour=false
    if reason=="restore":auto_hour=false
    if reason=="weather" or reason=="restore":
        live_weather=false
        preferences.live_weather=false
        _save_settings()
    if not live_weather:
        forecast_service.cancel()
        if reason not in ["restore","plan","aircraft"]:FORECAST.clear(selection)
    elif reason in ["environment","runway"]:_lookup()
    home.live=live_weather
    preview_air=selection.duplicate(true)
    home.forecast=HOME.WEATHER[selection.weather]
    home.time_of_day=selection.hour
    home.redraw_page()
    if home.section==0:_preview(home.model,home.display)

func _stop_field_wait()->void:
    field_wait=false
    if is_instance_valid(field_spinner):
        field_spinner.hide()
        field_spinner.queue_free()
        field_spinner=null

func _preview(model:String,view:int,prepared:=false) -> void:
    if mode!=State.MENU:return
    _stop_field_wait()
    if not prepared and home.section==0 and is_instance_valid(flight) and flight.quality==int(preferences.quality) and int(flight.config.runway)!=int(selection.runway):
        # Freeze the old frame while the low-priority producer decodes.
        # Only one request exists. Rapid changes replace the destination.
        field_wait=true
        field_queued=Time.get_ticks_msec()
        field_spinner=preload("res://field_loading.gd").new()
        field_spinner.title=home.location
        home.add_child(field_spinner)
        field_spinner.move_to_front()
        return
    var preserve:=home.section==0 and model==preview_model and is_instance_valid(flight) and flight.visible
    # The room uses a separate theme. A chart or manual leaves the selection alone.
    menu_audio.choose(menu_audio.LOBBY if home.section==1 else selection.aircraft)
    if flight!=null:
        flight.hide()
        flight.camera.current=false
        flight.air.shell.visible=false
        flight.sound.reset()
    bay.suspend()
    driver.preview(false)
    preview_model=""
    if not home.shows_airframe():return
    run_config=_normalize(selection)
    if model!=selection.aircraft:HOME.FIT.clear(run_config)
    run_config.aircraft=model
    run_config.livery=preload("res://liveries.gd").active(model,preferences)
    if int(run_config.scenario)==6 and run_config.loadout==0:run_config.loadout=2
    run_config.scenario=0
    if home.section!=0:
        var activity:="hangar" if home.section!=6 else "stores"
        if home.section==2 and home.exhibit_fill>=0.:run_config.fuel=home.exhibit_fill
        bay.set_site(fields[int(selection.runway)])
        bay.choose_backdrop(preferences.backdrop if home.section!=7 else 2)
        if not bay.inspect(runtime,run_config,model,view,home.charts.get(model,{}),activity):
            _notice("无法加载机型  "+HOME.LABELS.title(model))
            return
        bay.rig.inspect(home.inspection if home.section in [2,6] else 0)
        driver.preview(true,bay.frame.state)
        preview_model=model
        return
    var parked:=int(selection.scenario) in [1,2] and home.site_index==-1
    var site:={"lat":preview_point[0],"lon":preview_point[1],"altitude":preview_point[2],
        "ground":preview_ground,"heading":preview_heading,"speed":preview_speed,"cold":int(selection.scenario)==1}
    if not _read({"op":"stand","config":run_config,"steps":3,"approach":preview_approach,
            "site":site,"parked":parked}):return
    _locate_preview()
    var active_scene:=flight
    if not _world():return
    preserve=preserve and is_instance_valid(active_scene) and active_scene==flight
    flight.reset_camera()
    flight.inspect_mode=home.preview_display
    flight.ownship=flight._prepare(frame.own,true,true)
    flight.install_cockpit()
    if flight.ownship==null:
        _fail("找不到对应机型资源")
        return
    for index in flight.aircraft:
        if int(index)!=0:flight.aircraft[index].hide()
    flight.show()
    flight.camera.current=true
    flight.air.setup(preview_air)
    var chart:Dictionary=home.charts[model]
    preview_distance=maxf(chart.length_m,chart.span_m)*1.515
    var cam:=flight.camera
    if not preserve:
        flight.switch(2)
        cam.projection=Camera3D.PROJECTION_PERSPECTIVE
        cam.elevation=-.298
        cam.azimuth=-2.088
        cam.fov_target=39.
        cam.distance=preview_distance
    if preview_approach:
        cam.elevation=-.126
        cam.azimuth=.16
        cam.fov_target=34.
        cam.distance=preview_distance*1.36
    cam.force_sync=true
    preview_accumulator=0.
    preview_model=model
    driver.preview(true,frame.state)
    _menu_frame(0.)

# Build the menu's scene a part per frame, so the loading mark keeps moving.
# _menu() then finds it ready.
func _build_ahead()->bool:
    run_config=_normalize(selection)
    run_config.livery=preload("res://liveries.gd").active(selection.aircraft,preferences)
    run_config.scenario=0
    if not _read({"op":"stand","config":run_config,"steps":3,"approach":false,
            "site":{"lat":preview_point[0],"lon":preview_point[1],"altitude":preview_point[2],
            "ground":preview_ground,"heading":preview_heading,"speed":preview_speed,"cold":false},"parked":false}):return false
    _locate_preview()
    var scene:=FLIGHT.new()
    scene.hide()
    scene.process_mode=Node.PROCESS_MODE_DISABLED
    add_child(scene)
    for step in scene.stages(data_root,frame,run_config,preferences,earth_cache):
        var began:=Time.get_ticks_usec()
        if not step.call():
            scene.close()
            _fail("原生场景初始化失败")
            return false
        scene.camera.current=false
        if arguments.has("--boot-times"):print("Boot part  %6.0f ms"%((Time.get_ticks_usec()-began)*.001))
        await get_tree().process_frame
    scene.process_mode=Node.PROCESS_MODE_INHERIT
    earth_cache={}
    flight=scene
    return true

# The first drawing of a material builds its pipeline. Behind the cover, let
# the parts of the scene in one after another instead of all in one frame.
func _reveal()->void:
    if not is_instance_valid(flight) or flight.ownship==null:return
    var parts:Array[Node]=[]
    for owner:Node in [flight.ownship,flight]:
        for item in owner.get_children():
            if item!=flight.ownship and item is VisualInstance3D or item.get_class()=="Node3D":
                if item.visible and item!=flight.ownship:parts.append(item)
    for item in parts:item.hide()
    while not parts.is_empty():
        await get_tree().process_frame
        var began:=Time.get_ticks_usec()
        while not parts.is_empty() and Time.get_ticks_usec()-began<2000:
            # The scene may replace a part while it is being let in.
            var item:Variant=parts.pop_back()
            if is_instance_valid(item):item.show()
            if parts.size()%REVEAL_GROUP==0:break
    await get_tree().process_frame

func _preview_display(index:int)->void:
    if home.section!=0 or not is_instance_valid(flight):return
    flight.inspect_mode=index
    if is_instance_valid(flight.ownship):flight.ownship.inspect(index)

func _recenter_display()->void:
    if mode!=State.MENU:return
    if home.section==0 and flight!=null:
        flight.camera.recenter()
        flight.camera.azimuth=-2.088
        flight.camera.elevation=-.298
        flight.camera.fov_target=39.
        flight.camera.distance=preview_distance
    elif bay.awake:
        bay.reset_view()

func _locate_preview()->void:
    frame.merge({"slot":0,"peers":[],"objects":[],"debris":[],"decoys":[],"events":[],"wreckage":[]},true)
    frame.own.livery=int(run_config.get("livery",0))
    STAND_POSE.at_site(frame,preview_point,preview_ground,preview_heading)
    frame.state.canopy=frame.own.canopy
    frame.tick=int(preview_time*120.)

func _menu_frame(delta:float)->void:
    if field_wait:
        if home.section!=0 or not is_instance_valid(flight):
            _stop_field_wait()
            return
        if Time.get_ticks_msec()-field_queued<80:return
        var status:=flight.ground.prepare_position(preview_point)
        if status<0:
            _stop_field_wait()
            _notice("机场地形读取失败，请重新选择机场")
        elif status>0:_preview(home.model,home.display,true)
        return
    if preview_model.is_empty() or home.section not in [0,2,6,7] or not driver.preview_active:return
    var controls:Dictionary={} if is_instance_valid(binding_sheet) else driver.sample(delta)
    var events:=driver.drain()
    var drag:=home.drag_delta+driver.look
    var wheel:=home.wheel
    driver.look=Vector2.ZERO
    home.drag_delta=Vector2.ZERO
    home.wheel=0.
    if home.section!=0:
        bay.tick(delta,controls,events,drag,wheel)
        if home.section==2:home.update_stand(bay.frame.own)
        driver.state=bay.frame.state
        driver.state.canopy=bay.frame.own.canopy
        return
    if flight==null or flight.ownship==null:return
    preview_time+=delta
    preview_accumulator+=minf(.1,delta)*120.
    var steps:=mini(12,int(preview_accumulator))
    preview_accumulator-=steps
    if steps>0 or not events.is_empty():
        if not _read({"op":"stand","axes":controls,"buttons":events,"steps":steps}):return
        _locate_preview()
        driver.state=frame.state
    var cam:=flight.camera
    if drag.length_squared()>.0:cam.pan(drag)
    if wheel!=0.:cam.zoom(wheel)
    cam.preview_area=home.preview_bounds()
    cam.preview_corner=home.preview_corner
    var center:=cam.preview_area.get_center()*2./layer.size-Vector2.ONE
    cam.composition=Vector2(center.x,-center.y)
    flight.present(frame,delta,"",false,-1.,true)
    home.preview_axes=driver.desired

func _normalize(config:Dictionary,recorded:=false)->Dictionary:
    var result:=selection.duplicate(true)
    HOME.FIT.clear(result)
    result.merge(config,true)
    result.erase("startPreset")
    result.erase("startPoint")
    result.physicsHz=540
    if recorded:
        result.livery=int(config.get("livery",0))
        result.aiLiveries=config.get("aiLiveries",{})
    elif not config.has("livery") or config.get("aircraft",selection.aircraft)!=selection.aircraft:
        result.livery=preload("res://liveries.gd").active(str(result.aircraft),preferences)
    else:result.livery=int(config.livery)
    if not recorded and not config.has("aiLiveries"):
        var paints:=preload("res://liveries.gd").companions(preferences)
        if paints.is_empty():result.erase("aiLiveries")
        else:result.aiLiveries=paints
    for key in ["stations","wingTanks","gunBelts"]:
        if result.has(key):result[key]=HOME.FIT.integers(result[key])
    for key in ["scenario","weather","runway","seed","weatherSeed","players","loadout","opponentLoadout","centerTank","sandbox","testWeapon","testGun","testRoundKind","testRoundCount","testDirection","physicsHz"]:
        if result.has(key):result[key]=int(result[key])
    return result

func _launch_roster(plan:Dictionary,editor:Control)->void:
    if mode!=State.MENU:return
    var proposed:=_normalize(plan)
    for key in ["airStart","finalDistanceM","opponent","wingman","opposingWingman",
                "opponentLoadout","weatherSeed","cover","rain","humidity","wind_east",
                "wind_north","temperature","pressure","pressure_msl","weather_source"]:
        if not plan.has(key):proposed.erase(key)
    # Keep coordinate, terrain and overlap failures in the editor.
    # The ordinary flight plan stays intact even on successful launch.
    var raw:String=runtime.exchange(JSON.stringify({"op":"start","config":proposed,"archive":true},"",false,true))
    var result:Variant=JSON.parse_string(raw)
    if not result is Dictionary or not result.get("ok",false):
        editor.reject(str(result.get("error","")) if result is Dictionary else "")
        return
    run_config=proposed
    packet=raw
    frame=result
    if frame.has("siteCount"):frame["burnSites"]=runtime.burn_sites()
    editor.hide()
    editor.queue_free()
    _unlock_pointer()
    tape.finish()
    offline_playback=false
    _fly(false)

func _start(restarting:=false)->void:
    if mode==State.OPENING:return
    if not restarting:
        if auto_hour:_local_clock()
        run_config=_normalize(selection)
        HOME.START_PROFILE.apply(selection,run_config)
        if run_config.get("airStart",{}).has("latitude"):
            var planned:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"departure","config":run_config})))
            var conflict:=HOME.START_PROFILE.clearance_message(planned,run_config.airStart)
            if not conflict.is_empty():
                _notice(conflict)
                return
        if not script_test:run_config.weatherSeed=randi_range(0,10000000)
        if not script_test and (run_config.wearMode>0 or run_config.reliability>0):
            run_config.seed=randi_range(0,10000000)
    _unlock_pointer()
    tape.finish()
    offline_playback=false
    run_config.physicsHz=540
    if not _read({"op":"start","config":run_config,"archive":true}):return
    _fly(false)

func _fly(remote:bool)->void:
    _stop_field_wait()
    mode=State.OPENING
    driver.preview(false)
    bay.suspend(true)
    last_axes.clear()
    recorded_axes_queue.clear()
    Engine.physics_ticks_per_second=clampi(int(frame.get("hz",run_config.get("physicsHz",540))),30,720)
    # Keep Godot's wall-time clamp in step with the 160 ms accumulator.
    Engine.max_physics_steps_per_frame=ceili(Engine.physics_ticks_per_second*.16)
    if flight!=null:
        flight.release_previews()
        flight.hide()
        flight.air.shell.visible=false
    menu_audio.enter_flight()
    _dispose_controls()
    home.hide()
    _loading("准备飞行   /   "+HOME.LABELS.title(frame.own.id))
    await get_tree().process_frame
    if mode!=State.OPENING:return
    cover.advance(1,"飞行模型已就绪")
    var paths:=[REG.exterior(str(frame.own.id))]
    if frame.own.id in home.aircraft_options:paths.append(REG.cockpit(str(frame.own.id)))
    for peer in frame.peers:paths.append(REG.exterior(str(peer.id)))
    var packs:=[]
    var unique:={}
    for path in paths:
        if not unique.has(path) and ResourceLoader.exists(path):
            unique[path]=true
            ResourceLoader.load_threaded_request(path,"PackedScene")
    for path in unique:
        while ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
            await get_tree().process_frame
            if mode!=State.OPENING:return
        packs.append(ResourceLoader.load_threaded_get(path))
    cover.advance(2,"正在载入地形与气象")
    await get_tree().process_frame
    if mode!=State.OPENING:return
    if flight==null or flight.quality!=int(preferences.quality) or flight.slot!=int(frame.slot):
        await _load_ground(frame.own.position)
    else:
        var ready:=flight.ground.prepare_position(frame.own.position)
        while ready==0:
            await get_tree().process_frame
            if mode!=State.OPENING:return
            ready=flight.ground.prepare_position(frame.own.position)
        if ready<0:
            _fail("无法载入飞行区域")
            return
    cover.advance(3,"正在装载机场和地景")
    await get_tree().process_frame
    if mode!=State.OPENING:return
    if not _world():return
    cover.advance(4,"地景与环境已就绪")
    await get_tree().process_frame
    if mode!=State.OPENING:return
    flight.ownship=flight._prepare(frame.own,true)
    flight.install_cockpit()
    if flight.ownship==null:
        _fail("无法获取飞行员座舱")
        return
    flight.camera.projection=Camera3D.PROJECTION_PERSPECTIVE
    flight.reset_camera()
    var encounter:bool=run_config.get("testPair",false) or int(run_config.get("sandbox",0))>1
    flight.switch(2 if run_config.get("sandbox",0)>0 or frame.get("allAI",false) else preferences.view)
    if encounter:flight.camera.frame_trial(frame)
    flight.show()
    flight.camera.current=true
    driver.start(frame.state)
    driver.hotas.active=true
    runtime_speed=run_config.get("trialSpeed",1.)
    flight.sound.prime_clock(runtime_speed)
    step_cost_us=0.
    accumulator=0.
    frame_pace=0.
    _reset_ahead()
    network_delta=0.
    network_clock=0.
    hud=OVERLAY.new()
    C.full(layer,hud)
    hud.open(driver,run_config,preferences,flight.camera,remote)
    hud.apps.dispatcher=dsh.commands.dispatch
    hud.apps.rate_sample(0.,0.,runtime_speed)
    hud.command.connect(_command)
    map=CHART.new()
    C.full(layer,map)
    map.ground=flight.ground
    map.dispatcher=dsh.commands.dispatch
    map.air=flight.air
    map.open(flight.ground.coarse,fields,flight.tracked)
    hud.map=map
    hud.scene=flight
    map.hide()
    if not offline_playback:
        meter.reset()
        meter.sample(frame)
        _begin_record(remote)
        tape.capture(frame,packet,null if remote else runtime,{"op":"start"})
    cover.advance(5,"正在校验座舱与控制设备")
    _present(0.)
    if preferences.photo:flight.observer.toggle(flight)
    if run_config.has("participants"):
        var group:Array=run_config.participants
        var a_count:=group.filter(func(p):return p.team==0).size()
        var summary:="%d 架编队"%group.size() if a_count==group.size() else "A 队 %d 架    /    B 队 %d 架"%[a_count,group.size()-a_count]
        if frame.get("allAI",false):
            _roster_observer(group)
            summary="全 AI 观战    ·    "+summary
        hud.announce(summary,5.)
    elif int(run_config.scenario)>0:
        hud.announce(OVERLAY.briefing(int(run_config.scenario)),5.)
    cover.advance(6,"飞行准备完成")
    while is_instance_valid(cover) and not cover.can_close(.97):
        await get_tree().process_frame
    if mode!=State.OPENING:return
    await _fade_cover()
    if mode==State.OPENING:
        mode=State.REMOTE if remote else State.LOCAL
        if offline_playback:_replay(true)

func _fade_cover()->void:
    var loading:=cover
    if not is_instance_valid(loading):return
    if glass:
        # Until now the window was no larger than the mark. The menu settles in
        # the full size out of sight. Then comes the page colour, the frame of
        # the window and the menu.
        GLASS.spread(get_window(),whole)
        for i in 4:await get_tree().process_frame
        if not is_instance_valid(loading):return
        await loading.mark.fade_ground(1.)
        _close_glass()
        for i in 2:await get_tree().process_frame
        GLASS.mend(get_window())
        if not is_instance_valid(loading):return
    var fade:=loading.create_tween()
    fade.tween_property(loading,"modulate:a",0.,.34)
    fade.tween_callback(_finish_loading.bind(loading.get_instance_id()))
    await fade.finished

func _finish_loading(id:int)->void:
    if is_instance_valid(cover) and cover.get_instance_id()==id:
        _clear_cover()

func _present(dt:float,wall:float=-1.)->void:
    if flight==null or hud==null:return
    driver.state=frame.state
    driver.state["canopy"]=frame.own.canopy
    flight.camera.pan_head=driver.down("pan_head")
    flight.camera.pan(driver.look)
    driver.look=Vector2.ZERO
    if not frame.has("shards") and not frame.get("wreckage",[]).is_empty() and not run_config.has("generation") and not frame.has("recorded_fields"):
        frame["shards"]=runtime.fragments(int(frame.slot))
    flight.present(frame,dt,packet,true,wall,false,_display_fields())
    hud.sync(frame,dt)
    if frame.get("allAI",false) and hud.has_node("WatchSeat"):
        var picker:=hud.get_node("WatchSeat") as OptionButton
        var key:String=flight.observer.current.get_slice("/",0)
        var idx:=0 if key=="own" else int(key.substr(1)) if key.begins_with("a") else -1
        if picker.selected!=idx:picker.select(idx)
        picker.visible=not map.visible and not hud.panel_open and not flight.observer.photo
    map.sync(frame)

# A full contact frame can take longer than its simulated duration. Bound
# CPU time per visual frame, never the resolution of a step or the tape.
const LOCAL_BUDGET_US:=16000
var step_cost_us:=0.
# Microseconds of the last display frame, read by tests/frame_budget.gd.
var spent:={"simulate":0,"present":0,"wait":0,"overlap":0,"worker":0,"commit":0}
# Steps for the coming frame are solved while this one is being drawn. ahead
# counts those already in frame but not yet shown.
const AHEAD=preload("res://step_ahead.gd")
var stepper:=AHEAD.new()
var ahead:=0
var ahead_fresh:=0
var ahead_ready:=false
var ahead_events:Array=[]
var frame_pace:=0.
var draw_started:=0
var draw_overlap_us:=0.
# Sampled axes which no step has carried yet.
var held_axes:Dictionary={}
var captured_frame:Dictionary={}
var captured_fields:Dictionary={}

func _display_fields()->Dictionary:
    # Tick numbers can repeat after a restart or a seek. Only the exact
    # packet decoded alongside these buffers may use them for live drawing.
    return captured_fields if is_same(frame,captured_frame) else {}

func _reset_ahead()->void:
    _collect_ahead()
    ahead=0
    ahead_fresh=0
    ahead_ready=false
    ahead_events=[]
    draw_started=0
    draw_overlap_us=0.
    frame_pace=0.
    step_cost_us=0.
    held_axes={}
    captured_frame={}
    captured_fields={}

# Exactly one thread advances the world. While it does so the previous
# immutable snapshot can already be decoded. Commit in tick order, including
# events.
func _record_steps(count:int,axes:Dictionary,buttons:Array,started:int,budget:int)->int:
    var frames:Array[Array]=[]
    var tasks:=PackedInt64Array()
    var threaded:=count>1 and tape.parallel_pack
    var first_tick:=int(frame.tick)
    var fresh:=count-recorded_axes_queue.size()
    for index in fresh:
        recorded_axes_queue.append(DRIVER.recorded_axes(last_axes,axes,index,fresh))
    for sub in count:
        var changes:=driver.drain(first_tick+sub)
        if sub==0:changes.append_array(buttons)
        var sample:=AHEAD.solve(runtime,AHEAD.request(recorded_axes_queue[sub],changes))
        frames.append(sample)
        var last:bool=sub+1==count or Time.get_ticks_usec()-started>=budget or sample[1].is_empty()
        if threaded and not last:
            tasks.append(WorkerThreadPool.add_task(AHEAD.decode.bind(sample),true,"Flight readout"))
        else:AHEAD.decode(sample)
        if last:break
    recorded_axes_queue=recorded_axes_queue.slice(frames.size())
    for task in tasks:WorkerThreadPool.wait_for_task_completion(task)
    var crossed:=ahead_events
    ahead_events=[]
    var failure:=_commit_steps(frames,crossed)
    if not failure.is_empty():
        _fail("仿真请求失败  "+failure)
        return 0
    _publish_events(crossed)
    return frames.size()

func _commit_steps(frames:Array[Array],crossed:Array)->String:
    for row in frames:
        var decoded:Variant=row[6]
        if not decoded is Dictionary or not decoded.get("ok",false) or row[2].is_empty():
            return str(decoded.get("error","载荷数据不完整")) if decoded is Dictionary else "仿真响应不可读"
        frame=decoded
        packet=row[0]
        if frame.has("siteCount"):frame.burnSites=row[4]
        if not row[3].is_empty():frame.shards=row[3]
        meter.sample(frame)
        tape.capture(frame,packet,null,row[5],row[1],row[2])
        crossed.append_array(frame.events)
    if not frames.is_empty():
        captured_frame=frame
        captured_fields=frames.back()[2]
    return ""

# The picture and the sound need every event since the last frame shown.
func _publish_events(crossed:Array)->void:
    if crossed.size()==frame.events.size():return
    frame.events=crossed
    var audio_frame:=frame.duplicate()
    audio_frame.erase("burnSites")
    audio_frame.erase("shards")
    packet=JSON.stringify(audio_frame,"",false,true)

# Called when all scripts of this frame have finished and drawing begins.
func _step_ahead()->void:
    if not ahead_ready:return
    ahead_ready=false
    if mode!=State.LOCAL or frozen or not tape.running:return
    # Stay short of the time the next frame will ask for. Whatever is
    # missing then runs with the latest input.
    var hz:=clampi(int(frame.get("hz",540)),30,720)
    var count:=int(accumulator+.85*frame_pace*hz*runtime_speed)
    # Waiting for the last batch is not rendering time. Counting that
    # wait as available work made the next batch even longer on impact.
    # Limit speculative inputs before draining them, never drop a request.
    var overlap:=draw_overlap_us if draw_overlap_us>0. else float(LOCAL_BUDGET_US)
    var available:=minf(frame_pace*900000.,clampf(overlap*1.08,4000.,36000.))
    count=mini(count,maxi(1,int(available/maxf(step_cost_us,1.))))
    if count<=0:return
    var fresh:=maxi(0,count-recorded_axes_queue.size())
    var axes:=held_axes if not held_axes.is_empty() else last_axes
    for index in fresh:
        recorded_axes_queue.append(DRIVER.recorded_axes(last_axes,axes,index,fresh))
    var list:Array[Dictionary]=[]
    var tick:=int(frame.tick)
    for sub in count:list.append(AHEAD.request(recorded_axes_queue[sub],driver.drain(tick+sub)))
    recorded_axes_queue=recorded_axes_queue.slice(count)
    if fresh:
        last_axes=axes
        held_axes={}
    ahead_fresh=fresh
    draw_started=Time.get_ticks_usec()
    if not stepper.launch(runtime,list):
        # No thread to be had. Solve here, the inputs are already taken.
        for req in list:
            var sample:=AHEAD.solve(runtime,req)
            AHEAD.decode(sample)
            _take_ahead([sample])

func _collect_ahead()->void:
    spent.wait=0
    spent.overlap=0
    spent.worker=0
    spent.commit=0
    if not stepper.out:return
    var began:=Time.get_ticks_usec()
    var overlap:=float(began-draw_started)
    draw_overlap_us=overlap if draw_overlap_us<=0. else minf(overlap,lerpf(draw_overlap_us,overlap,.25))
    var rows:=stepper.collect()
    var joined:=Time.get_ticks_usec()
    spent.wait=joined-began
    spent.overlap=overlap
    spent.worker=stepper.elapsed_us
    _take_ahead(rows)
    spent.commit=Time.get_ticks_usec()-joined

func _take_ahead(rows:Array[Array])->void:
    ahead+=rows.size()
    var failure:=_commit_steps(rows,ahead_events)
    if not failure.is_empty():_fail.call_deferred("仿真请求失败  "+failure)

# Bring the world up to this display frame. Returns the ticks to show, none
# while slow motion spans several display frames, or -1 after a failure.
func _advance(dt:float,sim_hz:int)->int:
    var inv_hz:=1./float(sim_hz)
    # Preserve short stalls as debt. Dropping everything over a 16 ms
    # estimate made 1x impossible at low display FPS, even with spare CPU.
    # Cap the recovery interval after an OS sleep and keep whole physics
    # ticks at every speed. A visual frame still has a hard latency bound.
    var wanted:=maxf(0.,dt)*sim_hz
    var shown_tick:=float(frame.tick)-ahead
    var prior:=shown_tick+accumulator
    var received:=Time.get_ticks_usec()
    accumulator=minf(accumulator+wanted*runtime_speed,ceil(.2*sim_hz))
    driver.stamp_buttons(prior,shown_tick+accumulator,received-roundi(dt*1000000.),received)
    frame_pace=dt if frame_pace<=0. else minf(dt,lerpf(frame_pace,dt,.2))
    ahead_ready=tape.running and tape.parallel_pack
    # Steps solved during the last picture already belong to this frame.
    var steps:=maxi(0,int(accumulator)-ahead)
    if steps+ahead==0:return 0
    var catch_up:=maxf(0.,(steps+ahead-wanted*runtime_speed)*step_cost_us)
    var budget:=int(clampf(maxf(LOCAL_BUDGET_US,dt*790000.)+catch_up*.45,
        LOCAL_BUDGET_US,36000.)*maxf(runtime_speed,1.))
    var started:=Time.get_ticks_usec()
    # Previously scheduled samples survive a short recording budget.
    # A held lever must not advance twice while the simulation catches up.
    var fresh:=maxi(0,steps-recorded_axes_queue.size())
    var axes:=driver.sample((fresh+ahead_fresh)*inv_hz) if fresh+ahead_fresh else last_axes
    # A short press must reach a step even if no step carried its sample.
    for key in ["center","trigger","cannon"]:
        if held_axes.get(key,false):axes[key]=true
    driver.stamp_buttons(prior,shown_tick+accumulator,received-roundi(dt*1000000.),received)
    var buttons:=[] if tape.running else driver.drain(int(frame.tick),steps)
    if frame.state.mode==5 and flight.camera.inside() and frame.own.end==0:
        buttons.append(["look_az",rad_to_deg(-flight.camera.azimuth)])
        buttons.append(["look_el",rad_to_deg(flight.camera.elevation)])
    if not tape.running:
        var req:={"op":"frame","steps":steps,"axes":axes,"buttons":buttons}
        if not last_axes.is_empty():req["prevAxes"]=last_axes
        if not _read(req):return -1
        meter.sample(frame)
        ahead_events=[]
    elif steps>0:
        steps=_record_steps(steps,axes,buttons,started,budget)
        if steps==0:return -1
    else:
        _publish_events(ahead_events)
        ahead_events=[]
    var elapsed:=Time.get_ticks_usec()-started
    var solved:=steps
    steps+=ahead
    accumulator-=steps
    var cost:=float(elapsed+(stepper.elapsed_us if ahead else 0))/steps
    var attack:=.75 if spent.wait>LOCAL_BUDGET_US and cost>step_cost_us else .23
    step_cost_us=cost if step_cost_us<=0. else lerpf(step_cost_us,cost,attack)
    if fresh and solved:
        last_axes=axes.duplicate()
        held_axes={}
    elif ahead_fresh:held_axes=axes.duplicate()
    ahead=0
    ahead_fresh=0
    spent.simulate=elapsed
    return steps

func _local(dt:float)->void:
    spent.simulate=0
    spent.present=0
    var sim_hz:=clampi(int(frame.get("hz",run_config.get("physicsHz",540))),30,720)
    var steps:=_advance(dt,sim_hz)
    if steps<0:return
    if steps==0:
        # Even a 1/32-speed tick may span multiple display frames.
        flight.camera.pan_head=driver.down("pan_head")
        if not driver.look.is_zero_approx():flight.camera.pan(driver.look)
        driver.look=Vector2.ZERO
        if flight.observer.photo:flight.observer.move(flight,dt)
        else:flight.present_camera(frame,dt)
        flight.sound.advance_clock(0.,dt,runtime_speed,sim_hz)
        hud.apps.rate_sample(dt,0.,runtime_speed)
        return
    var span:=steps/float(sim_hz)
    flight.sound.advance_clock(span,dt,runtime_speed,sim_hz)
    hud.apps.rate_sample(dt,span,runtime_speed)
    if is_instance_valid(monitor):monitor.sample_simulation(spent.simulate+spent.wait,steps,sim_hz,frame)
    var shown:=Time.get_ticks_usec()
    _present(span,dt)
    spent.present=Time.get_ticks_usec()-shown

func _roster_observer(group:Array)->void:
    var entries:=[]
    var count:=[0,0]
    for member in group:
        var team:=int(member.team)
        count[team]+=1
        var code:="A" if team==0 else "B"
        entries.append("观战    %s%02d    %s"%[code,count[team],HOME.LABELS.short_name(member.aircraft)])
    var pick:=C.field(hud,entries,0,0.,0.,348.,42.,func(index):
        var key:="own" if index==0 else "a"+str(index)
        var choice:=flight.observer.choose(flight,2,key)
        if flight.observer.current!=key:
            hud.get_node("WatchSeat").select(0)
            hud.announce("该机已离场",2.)
        else:hud.announce(choice,2.))
    pick.name="WatchSeat"
    pick.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
    pick.position=Vector2((hud.size.x-pick.size.x)*.5,hud.size.y-61.)
    pick.tooltip_text="切换观察对象。仪表显示 A01 的飞行状态。"
    C.fit_choice(pick,16)

func _begin_record(remote:bool)->void:
    tape.finish()
    dump_alert=false
    var version:=str(ProjectSettings.get_setting("application/config/version"))
    var build:=str(ProjectSettings.get_setting("application/config/build_id","development"))
    var sim_hz:=clampi(int(frame.get("hz",run_config.get("physicsHz",540))),30,720)
    var trial_store:Dictionary={} if remote else home.trial_stores.snapshot(run_config)
    if not tape.begin(run_config,version,remote,"user://dumps",build,sim_hz,trial_store):
        _notice(tape.error)
        dump_alert=true
    else:print("Dump ",tape.path)

func _load_replay(filename:String)->void:
    if not tape.load_index(filename):
        _fail("回放记录无效或文件不完整")
        return
    var first:=tape.result(0)
    if first.is_empty():
        _fail("回放首帧无法读取")
        return
    run_config=_normalize(tape.rerun_config(),true)
    run_config.physicsHz=int(tape.header.hz)
    var lacks:=_absent(first.frame,[run_config.aircraft])
    if not lacks.is_empty():
        # The record is fine, so stay in the program and name the aircraft.
        _menu()
        _notice(NOTES.text("replay_lacks",[lacks]))
        return
    offline_playback=true
    packet=first.packet
    frame=first.frame
    _fly(false)

func _replay(from_file:=false)->void:
    if not from_file:
        if mode!=State.PAUSE or last_mode!=State.LOCAL:return
        if not tape.running or not tape.load_index(tape.path):
            _notice("当前没有可读取的结果记录")
            return
    held_view=flight.camera.view
    _unlock_pointer()
    mode=State.REPLAY
    driver.flight_active=false
    driver.clear_held()
    hud.hide()
    map.hide()
    playback=REPLAY.new()
    C.full(layer,playback)
    playback.closed.connect(_end_replay)
    playback.ask.connect(_open_agent)
    playback.shortcuts=driver.hotas.lookup.duplicate()
    playback.open(tape,flight,from_file)

func _end_replay()->void:
    if mode!=State.REPLAY:return
    flight.pin_replay(false)
    flight.lock_airframe(false)
    flight.inspect_mode=playback.previous_mode
    playback.set_process(false)
    playback.hide()
    playback.queue_free()
    playback=null
    tape.reader=null
    flight.reset_effects()
    flight.sound.reset()
    if offline_playback:
        _menu()
        return
    mode=State.PAUSE
    flight.sound.prime_clock(runtime_speed)
    flight.reset_camera()
    flight.switch(held_view)
    flight.present(frame,0.,packet,false)
    flight.pause(true)
    hud.show()

func _unlock_pointer()->void:
    free_look=false
    right_start=-1
    driver.head_drag=false
    if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED:Input.mouse_mode=Input.MOUSE_MODE_VISIBLE

func _mouse_look(e:InputEvent)->bool:
    if paused_view.is_empty() and mode!=State.TOUR and (mode not in [State.LOCAL,State.REMOTE] or map.visible or hud.panel_open or is_instance_valid(flight.observer.menu)):return false
    if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_RIGHT:
        if e.pressed:
            right_start=Time.get_ticks_msec()
            right_drag=0.
            driver.head_drag=true
        elif right_start>=0:
            var long_hold:=Time.get_ticks_msec()-right_start>=390
            right_start=-1
            if long_hold:_unlock_pointer()
            elif right_drag<6.:
                free_look=true
                Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
            driver.head_drag=free_look
        return true
    if e is InputEventMouseMotion and (right_start>=0 or free_look):
        right_drag+=e.relative.length()
        if mode==State.TOUR:tour.pan(e.relative)
        elif flight.observer.photo:flight.observer.pan_photo(e.relative)
        else:driver.look+=e.relative
        return true
    return false

func _tour_open(index:int)->void:
    if mode!=State.MENU:return
    _stop_field_wait()
    if not is_instance_valid(flight):
        run_config=_normalize(selection)
        if not _read({"op":"stand","config":run_config,"steps":2}):return
        _locate_preview()
        if not _world():return
    driver.preview(false)
    driver.clear_held()
    mode=State.TOUR
    home.hide()
    bay.suspend()
    flight.air.setup(selection)
    tour=TOUR_VIEW.new()
    C.full(layer,tour)
    tour.closed.connect(_tour_close)
    var preview:Array=HOME.PLACES[home.site_index] if home.site_index>=0 else []
    tour.setup(flight,fields,index,preview)

func _tour_close()->void:
    if not is_instance_valid(tour):return
    _unlock_pointer()
    tour.release()
    tour.hide()
    tour.queue_free()
    tour=null
    mode=State.MENU
    driver.clear_held()
    home.show()
    _preview(home.model,home.display)

func _process(delta:float)->void:
    if frozen:return
    if command_page.opened and mode in [State.LOCAL,State.REPLAY,State.TOUR]:
        if mode==State.TOUR:tour.clear()
        if is_instance_valid(hud):hud.apps.cancel()
        return
    if driver.hold_start>=0 or driver.hold_fill>0.:
        var can_hold:=mode in [State.LOCAL,State.REMOTE] and is_instance_valid(hud) and get_window().has_focus() and not command_page.opened and not is_instance_valid(binding_sheet) and not is_instance_valid(hud.apps.editor)
        if can_hold:
            var seat:Dictionary=frame.own.get("escape",{})
            can_hold=seat.get("ready",seat.get("available",false)) and int(seat.get("phase",0))==0 and int(frame.own.end) in [0,1] and not frame.own.damage.any(func(part):return int(part.id)==1 and part.detached) and not frame.state.get("crew",[{}])[0].get("incapacitated",false)
        driver.advance_escape_hold(Time.get_ticks_msec(),can_hold)
        if is_instance_valid(hud):hud.queue_redraw()
    if is_instance_valid(hud):
        if mode in [State.LOCAL,State.REMOTE] and not command_page.opened and not is_instance_valid(binding_sheet) and not (is_instance_valid(agent_panel) and agent_panel.visible):
            hud.apps.advance_gestures(Time.get_ticks_msec())
            if is_instance_valid(hud.apps.editor) and mode==State.LOCAL:return
        else:hud.apps.cancel()
    if right_start>=0 and free_look and Time.get_ticks_msec()-right_start>=390:_unlock_pointer()
    if free_look and paused_view.is_empty() and mode!=State.TOUR and (mode not in [State.LOCAL,State.REMOTE] or map.visible or hud.panel_open or is_instance_valid(flight.observer.menu)):_unlock_pointer()
    if tape.running and not tape.error.is_empty() and not dump_alert:
        dump_alert=true
        _notice(tape.error)
        tape.finish()
    match mode:
        State.MENU:_menu_frame(delta)
        State.TOUR:
            if not get_window().has_focus() or command_page.opened:
                _unlock_pointer()
                tour.clear()
            tour.advance(delta)
        State.LOCAL:_local(delta)
        State.REMOTE:_remote(delta)
        State.PAUSE:
            if not paused_view.is_empty():
                if is_instance_valid(photo_selector):photo_selector.update(Time.get_ticks_msec(),photo_slash)
                flight.present(frame,0.,"",false,delta)
            elif last_mode==State.REMOTE:_remote(delta)

func _connection(url:String,key:String,role:String,seat:int,callsign:String)->void:
    var paint:=preload("res://liveries.gd").active(selection.aircraft,preferences)
    if room.enter(url,key,role,seat,callsign,selection.aircraft,paint)!=OK:
        menu_audio.cue("denied")
        _notice("无法打开连接，请检查房间地址")
        return
    home.clear_connection()
    _notice("正在等待房间确认")

func _joined(hello:Dictionary)->void:
    menu_audio.cue("connect")
    generation=int(hello.generation)
    network_config=_normalize(hello.config)
    pending={}
    _notice("已加入房间  /  %02d"%(hello.slot+1))

func _snapshot(value:Dictionary,raw:String)->void:
    if int(value.generation)!=generation:return
    if mode==State.MENU or not run_config.has("generation") or int(run_config.generation)!=generation:
        var lacks:=_absent(value)
        if not lacks.is_empty():
            room.exit_room()
            if mode!=State.MENU:_menu()
            _notice(NOTES.text("room_lacks",[lacks]))
            return
        run_config=network_config.duplicate(true)
        run_config.generation=generation
        frame=value
        packet=raw
        _fly(true)
        return
    if value.tick<frame.tick:return
    network_packet=raw
    pending=value

func _remote(dt:float)->void:
    network_clock+=dt
    network_delta+=dt
    if network_delta>=1./60. and not frame.is_empty():
        if mode==State.REMOTE and room.controlled:
            room.transmit(driver.sample(network_delta),driver.drain(),int(frame.tick))
        network_delta=0.
    if not pending.is_empty():
        var hz:=maxf(1.,float(pending.get("hz",540.)))
        var advanced:=maxf(0.,float(pending.tick-frame.tick)/hz)
        flight.sound.advance_clock(advanced,network_clock,1.,hz)
        network_clock=0.
        frame=pending
        packet=network_packet
        pending={}
        meter.sample(frame)
        tape.capture(frame,packet,null,{"op":"server"})
        _present(dt)
    elif driver.look.length_squared()>.0:
        _present(dt)

func _lost(reason:String)->void:
    menu_audio.cue("unplug")
    if mode==State.REMOTE or mode==State.OPENING or mode==State.PAUSE:_menu()
    _notice(reason)

func _notice(message:String)->void:
    if is_instance_valid(hud) and hud.visible:
        hud.announce(message)
        return
    if banner!=null:banner.queue_free()
    var w:=clampf(C.font(0).get_string_size(message,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+50.,235.,770.)
    banner=C.label(layer,message,24.,83.,w,45.,16)
    banner.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
    banner.add_theme_stylebox_override("normal",C.rect(C.FLOATING,15.,2,C.PALE))
    get_tree().create_timer(3.7).timeout.connect(_expire_notice.bind(banner.get_instance_id()))

func _expire_notice(id:int)->void:
    if is_instance_valid(banner) and banner.get_instance_id()==id:
        banner.queue_free()
        banner=null

func _toggle_pause()->void:
    _unlock_pointer()
    menu_audio.cue("return" if mode==State.PAUSE else "pause")
    if is_instance_valid(agent_panel) and agent_panel.visible:close_agent_panel()
    if is_instance_valid(llm_modal):_close_llm_modal()
    if mode==State.PAUSE:
        mode=last_mode
        hud.pause(false)
        flight.pause(false)
        driver.flight_active=true
    elif mode==State.LOCAL or mode==State.REMOTE:
        last_mode=mode
        mode=State.PAUSE
        driver.flight_active=false
        driver.clear_held()
        map.hide()
        flight.observer.held.clear()
        flight.observer.close_list()
        Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
        hud.pause(true)
        if last_mode==State.LOCAL:flight.pause(true)
        elif room.controlled:room.transmit({"throttle":driver.throttle,"trigger":false,"center":true},[],int(frame.tick))

func _guide()->void:
    if guide!=null:
        guide.hide()
        guide.queue_free()
        guide=null
        return
    var page:=preload("res://control_guide.gd").new()
    guide=page
    C.full(layer,page)
    page.setup(driver.hotas,_guide)

func _configure_inputs()->void:
    if is_instance_valid(binding_sheet):return
    binding_sheet=preload("res://bindings.gd").new()
    C.full(layer,binding_sheet)
    binding_sheet.open(driver.hotas,is_instance_valid(home) and home._light_scheme())
    binding_sheet.closed.connect(func():
        binding_sheet.queue_free()
        binding_sheet=null
        if mode==State.MENU and home.section==4:home.redraw_page())

func _command(key:String,value:=1.) -> void:
    if mode in [State.LOCAL,State.REMOTE] and is_instance_valid(hud) and hud.apps.trigger(key):
        if key=="edit_apps":_unlock_pointer()
        return
    if mode==State.MENU and key=="zoom":
        home.wheel+=value
        return
    if key=="agent":
        _open_agent()
        return
    if flight==null and key!="fullscreen":return
    match key:
        "dump_flight":
            var result:Dictionary=await dsh.commands.dispatch("export_flight_dump",{},"ui")
            _notice("已导出到 exports    "+str(result.get("path","")).get_file() if result.get("ok",false) else str(result.get("error","导出失败")))
        "apply_settings":
            _save_settings()
            if is_instance_valid(hud):hud.apps.legacy()
        "denied":menu_audio.cue("denied")
        "configure_inputs":_configure_inputs()
        "paused_photo":
            if mode==State.PAUSE and last_mode==State.LOCAL and paused_view.is_empty():
                var o=flight.observer
                paused_view={"photo":o.photo,"view":flight.camera.view,"subject":o.current,
                    "lens":flight.camera.fov_target,"station":o.station}
                if not o.photo:o.toggle(flight,true)
                _close_photo_selector()
                photo_selector=preload("res://inspect_menu.gd").new()
                C.full(layer,photo_selector)
                photo_selector.z_index=1950
                photo_selector.setup("模型显示",preload("res://rig.gd").MODES,preload("res://inspect_menu.gd").MODEL_ICONS)
                photo_selector.choice=flight.inspect_mode
                photo_selector.changed.connect(func(i:int):
                    flight.inspect_mode=i
                    hud.apps.inspection.choice=i)
                hud.hide()
                Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
        "edit_layout":
            if mode==State.PAUSE:_toggle_pause()
            _command("edit_apps")
        "camera":
            if map!=null:map.hide()
            flight.observer.choose(flight,int(value),"own")
        "view_next","view_prev","view_last","cycle_target":
            if map!=null:map.hide()
            var step:=2 if key=="view_last" else -1 if key=="view_prev" else 1
            var title:=flight.observer.cycle(flight,2 if key=="cycle_target" else int(value),step)
            _notice(title)
        "view_list":
            if map!=null:map.hide()
            driver.clear_held()
            flight.observer.open_list(flight,layer,int(value))
        "photo":
            driver.clear_held()
            flight.observer.toggle(flight)
            _notice("摄影   W S 前后    A D 左右    Q E 升降    滚轮调速" if flight.observer.photo else "回到本机")
        "camera_follow":flight.camera.locked_to_airframe=not flight.camera.locked_to_airframe
        "seat_up","seat_down":
            flight.camera.seat_adjust=clampf(flight.camera.seat_adjust+(.012 if key=="seat_up" else -.012),-.118,.118)
        "instrument":flight.switch(0 if flight.camera.view==4 else 4)
        "zoom_axis":flight.camera.fov_target=lerpf(88.,22.,clampf(value,0.,1.))
        "time_down","time_up","time_normal":
            if mode==State.LOCAL:
                runtime_speed=1. if key=="time_normal" else clampf(runtime_speed*(.5 if key=="time_down" else 2.),1./32.,2.)
                hud.apps.rate_sample(0.,0.,runtime_speed)
                _notice("实时模拟    "+("1/%d ×"%roundi(1./runtime_speed) if runtime_speed<1. else "%d ×"%int(runtime_speed)))
        "end_flight":_menu()
        "mirrors","reset_mirror","lamp","visor":flight.cockpit_control(key)
        "toggle_labels":
            preferences.labels=not preferences.labels
            _save_settings()
            _notice("画面内标签已开启" if preferences.labels else "画面内标签已关闭")
        "camera_next":flight.switch((flight.camera.view+1)%flight.camera.NAMES.size())
        "shot_next":flight.camera.next_shot()
        "zoom":flight.camera.zoom(value)
        "recenter":
            driver.mouse_stick=Vector2.ZERO
            flight.camera.recenter()
        "fullscreen":GLASS.turn_full(get_window())
        "map":
            map.visible=not map.visible
            if map.visible:
                map.offset=Vector2.ZERO
                map.sync(frame)
        "panel":hud.set_panel(not hud.panel_open)
        "hide_ui":hud.set_aids(hud.clean)
        "capture":_capture()
        "pause":_toggle_pause()
        "replay":_replay()
        "restart":_start(true)
        "exit":_menu()
        "help":_guide()

func _capture()->void:
    if screenshot_requested:return
    screenshot_requested=true
    await RenderingServer.frame_post_draw
    var directory:=ProjectSettings.globalize_path("user://captures")
    DirAccess.make_dir_recursive_absolute(directory)
    var dest:=directory+"/flight-"+Time.get_datetime_string_from_system().replace(":","-")+".png"
    if get_viewport().get_texture().get_image().save_png(dest)==OK:
        _notice("截图已保存  "+dest)
    screenshot_requested=false

func _open_agent()->void:
    _show_commands(true)

func _show_commands(agent:bool)->void:
    if dsh==null or frozen or is_instance_valid(exit_dialog) or is_instance_valid(binding_sheet) or is_instance_valid(guide):return
    if mode not in [State.MENU,State.LOCAL,State.REMOTE,State.PAUSE,State.REPLAY,State.TOUR]:return
    if is_instance_valid(agent_panel) and agent_panel.picker_visible():return
    if command_page.opened and command_page.current_agent==agent:
        if agent and is_instance_valid(agent_panel._input):agent_panel._input.grab_focus()
        elif not agent:command_console.command.grab_focus()
        return
    # Keep the entry scene while changing tabs. An agent opened directly
    # in flight uses the same paused inspector as the HUD's agent button.
    if not command_page.opened:
        if mode==State.REMOTE or (mode==State.LOCAL and agent):_toggle_pause()
        if mode==State.REPLAY:playback.cancel_navigation()
        if mode==State.REPLAY and agent:
            playback.playing=false
            playback._readout()
    _close_llm_modal()
    if is_instance_valid(agent_panel) and agent_panel.visible:agent_panel.suspend()
    if command_console.visible:command_console.conceal(false)
    command_page.enter(self,agent)
    if not agent:
        command_console.activate()
        return
    if not is_instance_valid(agent_panel):
        agent_panel=AGENT_PANEL.new()
        agent_panel.hide()
        C.full(command_page.body,agent_panel)
        agent_panel.closed.connect(_close_commands)
        agent_panel.activity_changed.connect(command_page.status)
        agent_panel.edit_command.connect(_edit_tool_command)
        agent_panel.open_settings.connect(_open_agent_settings)
        agent_panel.request_capture.connect(_attach_viewport_screenshot)
    var context:="replay" if mode==State.REPLAY else "pause" if mode in [State.LOCAL,State.PAUSE] else "menu"
    agent_panel.open(dsh,self,context,C.LIGHT)

func _edit_tool_command(line:String)->void:
    if not command_page.opened or not command_page.current_agent or dsh.loop.is_running():return
    if not command_console.stage(line):
        agent_panel.status_text="控制台正在执行或已有输入。请先处理原命令，也可复制这条命令。"
        agent_panel._rebuild()
        return
    _show_commands(false)

func _close_commands()->void:
    if not command_page.opened:return
    if is_instance_valid(agent_panel) and agent_panel.picker_visible():
        agent_panel.step_back()
        return
    if is_instance_valid(agent_panel):agent_panel.leave_page()
    command_console.conceal(true)
    command_page.finish(self)

func close_agent_panel()->void:
    if command_page.opened and command_page.current_agent:_close_commands()

func _open_agent_settings()->void:
    close_agent_panel()
    if mode==State.LOCAL:_toggle_pause()
    if mode==State.MENU and is_instance_valid(home):
        home.settings_section="agent"
        home.agent_open=true
        home.flight_options=false
        home.appearance_open=false
        home.language_open=false
        home.media_open=false
        if home.section==3:home.redraw_page()
        else:home._navigate(3)
        return
    if mode in [State.PAUSE,State.REPLAY]:
        _open_llm_modal()

func _open_llm_modal()->void:
    _close_llm_modal()
    llm_modal=Control.new()
    llm_modal.mouse_filter=Control.MOUSE_FILTER_STOP
    C.full(layer,llm_modal)
    C.divider(llm_modal,0.,0.,layer.size.x,layer.size.y,Color("06090cc8"))
    var w:=minf(layer.size.x-84.,1040.)
    var h:=minf(layer.size.y-64.,820.)
    var x:=(layer.size.x-w)*.5
    var y:=(layer.size.y-h)*.5
    C.divider(llm_modal,x,y,w,h,C.BASE)
    C.divider(llm_modal,x,y,w,4.,C.BLUE)
    var settings_view:=LLM_SETTINGS.new()
    C.place(llm_modal,settings_view,x,y+6.,w,h-64.)
    settings_view.open_agent.connect(func():_close_llm_modal();_open_agent())
    settings_view.notice.connect(_notice)
    settings_view.setup(dsh,C.LIGHT,"")
    C.button(llm_modal,"返回智能体",x+w-204.,y+h-52.,184.,42.,func():_close_llm_modal();_open_agent(),"primary","arrow--left",16)

func _close_llm_modal()->void:
    if is_instance_valid(llm_modal):
        llm_modal.queue_free()
        llm_modal=null

func capture_agent_screenshot(local_console:=false)->Image:
    if DisplayServer.get_name()=="headless" or command_page.active_capture:return null
    if command_console.visible!=local_console or (is_instance_valid(agent_panel) and agent_panel.picker_visible()):return null
    var version:=command_page.revision
    var showing:=command_page.opened
    command_page.active_capture=true
    # Hide the entire command surface, including its tabs. Keep the scene
    # frozen and reject a late result after a switch, close or scene change.
    if showing:
        if is_instance_valid(agent_panel):agent_panel._remember_view()
        command_page.shell.hide()
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var img:Image
    if version==command_page.revision and dsh!=null and dsh.tools.capture_allowed(local_console) and command_console.visible==local_console:
        img=get_viewport().get_texture().get_image()
    command_page.active_capture=false
    if showing and command_page.opened and version==command_page.revision:
        command_page.shell.show()
        if local_console:command_console.command.grab_focus()
        if is_instance_valid(agent_panel) and agent_panel.visible and is_instance_valid(agent_panel._input):
            agent_panel._input.grab_focus()
            agent_panel._restore_input()
    return img

func _attach_viewport_screenshot()->void:
    if dsh==null or not is_instance_valid(agent_panel):return
    var snap:Dictionary=await dsh.commands.dispatch("capture_screenshot",{"label":"manual"},"dsh")
    if not snap.get("ok",false):
        _notice(snap.get("error","无法截取当前画面"))
        return
    if is_instance_valid(agent_panel) and agent_panel.visible:
        agent_panel.add_image_attachment(snap.attachments[0])

func _overlay_input(e:InputEvent)->bool:
    # Keep the keyboard back action, system back and the visible draw order
    # in sync. A captured key must not toggle pause or close a parent page.
    var key:=e as InputEventKey
    var escape:=key!=null and key.keycode==KEY_ESCAPE
    var press:=key!=null and key.pressed and not key.echo
    if is_instance_valid(exit_dialog):
        if escape and press:_cancel_exit()
        return escape
    if is_instance_valid(guide):
        if escape and press:_guide()
        return escape
    if is_instance_valid(binding_sheet):return binding_sheet.receive(e)
    if is_instance_valid(llm_modal):
        if escape and press:
            _close_llm_modal()
            _open_agent()
        return escape
    if is_instance_valid(agent_panel) and agent_panel.picker_visible():
        if escape and press:agent_panel.step_back()
        return escape
    if key!=null and not DRIVER.HARDWARE.system_key(key):
        var grave:=key.keycode==KEY_QUOTELEFT or key.physical_keycode==KEY_QUOTELEFT
        var console:=grave and key.alt_pressed and not key.ctrl_pressed and not key.shift_pressed
        var agent:=(grave and not key.alt_pressed and not key.ctrl_pressed and not key.shift_pressed) or (
            key.keycode==KEY_A and key.ctrl_pressed and key.shift_pressed and not key.alt_pressed)
        if console or agent:
            if press:
                if command_page.opened and command_page.current_agent==agent:_close_commands()
                else:_show_commands(agent)
            return true
    if command_page.active_capture:
        if escape and press:_close_commands()
        return true
    if command_page.opened:
        if not command_page.current_agent:return command_console.receive(e)
        if escape:
            if press:agent_panel.step_back()
            return true
    return false

func _close_photo_selector()->void:
    photo_slash=false
    if is_instance_valid(photo_selector):
        photo_selector.hide()
        photo_selector.queue_free()
        photo_selector=null

func _input(e:InputEvent)->void:
    if mode==State.MENU and is_instance_valid(home) and home.has_node("MissionEditor"):return
    if not paused_view.is_empty() and mode==State.PAUSE and not is_instance_valid(exit_dialog):
        if paused_view.get("uncluttered",false):
            # Freeze the solver, leave the current observer and its lens
            # intact. No aircraft commands are forwarded while stopped.
            if e is InputEventKey and e.pressed and not e.echo:
                if e.keycode==KEY_ESCAPE:
                    if e.alt_pressed:
                        _menu()
                    else:
                        paused_view.clear()
                        hud.show()
                        _toggle_pause()
                else:
                    var key_name:=preload("res://hardware.gd")._sample_key(e)
                    var action:String=driver.hotas.lookup.get(key_name,"")
                    if action.begins_with("camera") and action.substr(6).is_valid_int():
                        _command("camera",int(action.substr(6)))
                    elif action=="capture":_capture()
                    else:flight.observer.input(e)
            elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
                flight.camera.zoom(-1. if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.)
            elif _mouse_look(e):
                flight.camera.pan(driver.look)
                driver.look=Vector2.ZERO
            else:flight.observer.input(e)
            get_viewport().set_input_as_handled()
            return
        if e is InputEventKey and e.keycode in [KEY_SLASH,KEY_KP_DIVIDE] and is_instance_valid(photo_selector):
            if not e.echo:
                photo_slash=e.pressed
                if photo_slash:photo_selector.press(Time.get_ticks_msec())
                else:photo_selector.update(Time.get_ticks_msec(),false)
        elif is_instance_valid(photo_selector) and photo_selector.receive(e):pass
        elif e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_ESCAPE,KEY_F12]:
            if e.keycode==KEY_F12:
                if is_instance_valid(photo_selector):photo_selector.cancel()
                _capture()
            elif free_look:_unlock_pointer()
            else:
                _unlock_pointer()
                _close_photo_selector()
                var o=flight.observer
                o.held.clear()
                if not paused_view.photo:
                    o.station=paused_view.station
                    o.choose(flight,paused_view.view,paused_view.subject,true)
                    flight.camera.fov_target=paused_view.lens
                    flight.present(frame,0.,"",false,0.)
                hud.show()
                paused_view.clear()
        elif is_instance_valid(photo_selector) and photo_selector.opened:return
        elif not _mouse_look(e):flight.observer.input(e)
        get_viewport().set_input_as_handled()
        return
    if _overlay_input(e):
        get_viewport().set_input_as_handled()
        return
    if is_instance_valid(exit_dialog) or command_page.opened or is_instance_valid(guide) or is_instance_valid(binding_sheet) or is_instance_valid(llm_modal):
        return
    var input_focus:=get_viewport().gui_get_focus_owner()
    if mode==State.PAUSE and e is InputEventKey and input_focus is LineEdit and input_focus.name=="FlightSettingsSearch":
        if e.pressed and e.keycode==KEY_ESCAPE:
            if not input_focus.text.is_empty():
                input_focus.clear()
                input_focus.text_changed.emit("")
            else:input_focus.release_focus()
            get_viewport().set_input_as_handled()
        return
    if mode in [State.LOCAL,State.REMOTE] and is_instance_valid(hud):
        if hud.apps.receive(e):
            get_viewport().set_input_as_handled()
            return
        if is_instance_valid(hud.apps.editor):return
        if hud.apps.picker.opened or hud.apps.inspection.opened:
            if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_RIGHT and not e.pressed:
                right_start=-1
                driver.head_drag=free_look
            if not e is InputEventKey or e.pressed:return
    # Windows may reserve Alt+Escape. Honor it locally if the window
    # received the event, without capturing keys outside the game.
    if e is InputEventKey and e.pressed and not e.echo and not e.ctrl_pressed and not e.meta_pressed:
        if e.keycode==KEY_ESCAPE and e.alt_pressed and (mode==State.LOCAL or (mode==State.PAUSE and last_mode==State.LOCAL)):
            _menu()
            get_viewport().set_input_as_handled()
            return
        if e.keycode==KEY_ESCAPE and e.shift_pressed and mode==State.LOCAL:
            _toggle_pause()
            paused_view={"uncluttered":true}
            hud.hide()
            driver.look=Vector2.ZERO
            get_viewport().set_input_as_handled()
            return
    if e is InputEventKey and DRIVER.HARDWARE.system_key(e):
        if not e.pressed:driver.hotas.handle(e)
        return
    if e is InputEventKey and e.keycode==KEY_ESCAPE and e.pressed and not e.echo and free_look:
        _unlock_pointer()
        get_viewport().set_input_as_handled()
        return
    if _mouse_look(e):
        get_viewport().set_input_as_handled()
        return
    if mode==State.TOUR:
        if tour.receive(e):get_viewport().set_input_as_handled()
        return
    if mode==State.REPLAY:
        if playback.control(e):get_viewport().set_input_as_handled()
        return
    if e is InputEventKey and e.pressed and not e.echo:
        if mode==State.MENU and (e.keycode==KEY_F11 or (e.keycode==KEY_ENTER and e.alt_pressed)):
            _command("fullscreen")
            get_viewport().set_input_as_handled()
            return
        if mode in [State.LOCAL,State.REMOTE] and e.keycode==KEY_ESCAPE and is_instance_valid(flight.observer.menu):
            flight.observer.close_list()
            get_viewport().set_input_as_handled()
            return
        if e.keycode==KEY_ESCAPE:
            if guide!=null:_guide()
            elif map!=null and map.visible:map.hide()
            elif mode==State.PAUSE and is_instance_valid(hud.pause_sheet) and hud.pause_sheet.quick:
                hud.pause_sheet._quick()
            elif mode==State.PAUSE:_toggle_pause()
            elif mode in [State.LOCAL,State.REMOTE]:_toggle_pause()
            elif mode==State.MENU and home.section!=0 and not home.manual_back():home._navigate(4 if home.section==8 else 0)
            get_viewport().set_input_as_handled()
            return
        if mode==State.PAUSE and e.keycode==KEY_P and guide==null:
            _toggle_pause()
            return
    var focus_owner:=get_viewport().gui_get_focus_owner()
    if mode==State.MENU and e is InputEventKey and (focus_owner is LineEdit or focus_owner is TextEdit):return
    if mode==State.MENU and driver.stand_input(e):
        get_viewport().set_input_as_handled()
        return
    if mode not in [State.LOCAL,State.REMOTE]:return
    if is_instance_valid(flight.observer.menu):return
    if flight.observer.photo and _mouse_look(e):
        get_viewport().set_input_as_handled()
        return
    if flight.observer.input(e):
        get_viewport().set_input_as_handled()
        return
    if e is InputEventScreenTouch:
        if e.pressed:
            var now:=Time.get_ticks_msec()
            if not touch_pair.is_empty() and now-touch_pair_time<165 and not map.visible and not hud.panel_open:
                hud.set_aids(hud.clean)
                touch_pair.clear()
                get_viewport().set_input_as_handled()
                return
            touch_pair[e.index]=now
            touch_pair_time=now
        else:touch_pair.erase(e.index)
    if e is InputEventMouseButton and not e.pressed:
        if e.button_index==MOUSE_BUTTON_LEFT:driver.trigger_touch=false
        if e.button_index in [MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE]:driver.head_drag=false
    if (e is InputEventMouseButton or e is InputEventJoypadButton) and driver.hotas.handle(e):
        get_viewport().set_input_as_handled()
    elif e is InputEventKey and driver.key_event(e):
        get_viewport().set_input_as_handled()
    elif e is InputEventJoypadButton and driver.joy(e):
        get_viewport().set_input_as_handled()
    elif not map.visible and hud.touch(e):
        get_viewport().set_input_as_handled()

func _unhandled_input(e:InputEvent)->void:
    if mode==State.MENU and is_instance_valid(home) and home.has_node("MissionEditor"):return
    if is_instance_valid(hud) and is_instance_valid(hud.apps.editor):return
    if mode==State.TOUR or command_page.opened:return
    if is_instance_valid(exit_dialog):return
    if is_instance_valid(llm_modal) or (is_instance_valid(agent_panel) and agent_panel.visible):return
    var focus_owner:=get_viewport().gui_get_focus_owner()
    if mode==State.MENU and e is InputEventKey and e.pressed and not e.echo:
        if e.keycode==KEY_ENTER and home.section==0 and not (focus_owner is LineEdit or focus_owner is TextEdit):_start()
    elif mode in [State.LOCAL,State.REMOTE] and not map.visible and not is_instance_valid(flight.observer.menu):
        if (e is InputEventMouseButton and e.pressed and e.double_click and e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]) or (e is InputEventScreenTouch and e.pressed and e.double_tap):
            _command("recenter")
            get_viewport().set_input_as_handled()
            return
        if driver.pointer(e):get_viewport().set_input_as_handled()

func _notification(what:int)->void:
    if what==NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree():
        _confirm_exit()
        return
    if what==NOTIFICATION_APPLICATION_FOCUS_OUT and driver!=null:
        _unlock_pointer()
        driver.clear_held()
        if mode==State.LOCAL and not command_page.opened and not script_test and driver.pause_on_focus_loss:_toggle_pause()
    if what==NOTIFICATION_WM_GO_BACK_REQUEST:
        var back:=InputEventKey.new()
        back.keycode=KEY_ESCAPE
        back.pressed=true
        if _overlay_input(back):return
    if what==NOTIFICATION_WM_GO_BACK_REQUEST and mode in [State.LOCAL,State.REMOTE,State.PAUSE]:
        if map!=null and map.visible:map.hide()
        elif hud!=null and hud.panel_open:hud.set_panel(false)
        else:_toggle_pause()

var exit_dialog:Control
var exit_return:Control
var resume_on_cancel:=false

func _confirm_exit()->void:
    if is_instance_valid(exit_dialog):
        exit_dialog.get_node("Modal/Cancel").grab_focus()
        return
    if frozen:return
    if is_instance_valid(driver):driver.clear_held()
    exit_return=get_viewport().gui_get_focus_owner()
    _unlock_pointer()
    resume_on_cancel=mode==State.LOCAL and not command_page.opened
    if resume_on_cancel:_toggle_pause()
    exit_dialog=Control.new()
    exit_dialog.name="QuitConfirmation"
    exit_dialog.z_index=3800
    # A CanvasLayer always draws above the normal menu, even at a
    # lower z_index. Parent the modal to the active full-screen layer.
    C.full(command_console.sheet if command_console.visible else command_page.shell if command_page.opened else layer,exit_dialog)
    var scrim:=ColorRect.new()
    scrim.color=Color("090b108c")
    C.full(exit_dialog,scrim)
    scrim.mouse_filter=Control.MOUSE_FILTER_STOP
    var card:=Control.new()
    card.name="Modal"
    exit_dialog.add_child(card)
    card.set_anchors_preset(Control.PRESET_CENTER)
    card.size=Vector2(490.,206.)
    card.offset_left=-245.
    card.offset_top=-103.
    card.offset_right=245.
    card.offset_bottom=103.
    C.divider(card,0,0,490,206,C.PANEL)
    C.label(card,"退出模拟器？",22,15,418,43,23,C.INK,1)
    var text:="当前飞行将结束，已录制的回放会保留。" if mode in [State.PAUSE,State.REMOTE] else "回放将停止，录制文件会保留。" if mode==State.REPLAY else "即将关闭 PhysicalAirCombat。"
    var line:=C.label(card,text,23,64,436,57,17,C.MUTED)
    line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    line.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    var dismiss:=C.button(card,"",441,0,49,49,_cancel_exit,"ghost","close",16)
    dismiss.name="Dismiss"
    dismiss.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    dismiss.tooltip_text="取消退出  ·  Esc"
    var cancel:=C.button(card,"取消",0,146,245,60,_cancel_exit,"secondary","",17)
    var confirm:=C.button(card,"退出模拟器",245,146,245,60,_accept_exit,"primary","",17)
    cancel.name="Cancel"
    confirm.name="Confirm"
    cancel.alignment=HORIZONTAL_ALIGNMENT_LEFT
    confirm.alignment=HORIZONTAL_ALIGNMENT_LEFT
    var buttons:=[cancel,confirm,dismiss]
    if mode==State.MENU and not script_test:
        var back:=C.button(card,NOTES.text("back_to_launcher"),13,101,300,38,_open_launcher,"inline","arrow--left",16)
        back.name="Launcher"
        back.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
        back.alignment=HORIZONTAL_ALIGNMENT_LEFT
        line.size.y=36
        buttons.append(back)
    for i in buttons.size():
        var button:Button=buttons[i]
        button.focus_next=button.get_path_to(buttons[(i+1)%buttons.size()])
        button.focus_previous=button.get_path_to(buttons[(i-1+buttons.size())%buttons.size()])
        button.focus_neighbor_left=button.focus_previous
        button.focus_neighbor_right=button.focus_next
        button.focus_neighbor_top=button.focus_previous
        button.focus_neighbor_bottom=button.focus_next
    cancel.grab_focus()

func _cancel_exit()->void:
    if not is_instance_valid(exit_dialog) or frozen:return
    exit_dialog.hide()
    exit_dialog.queue_free()
    exit_dialog=null
    if resume_on_cancel and mode==State.PAUSE:_toggle_pause()
    elif is_instance_valid(exit_return) and exit_return.is_visible_in_tree():exit_return.grab_focus()

func _accept_exit()->void:
    if not frozen:_quit()

func _quit(status:int=0)->void:
    if not is_inside_tree():return
    frozen=true
    if room!=null:room.exit_room()
    if flight!=null:flight.sound.reset()
    if menu_audio!=null:menu_audio.flush()
    # A frame spent loading terrain can be longer than the whole audio
    # drain. Count real time after stop(), never the preceding frame delta.
    var silence_until:=Time.get_ticks_msec()+284
    await get_tree().process_frame
    while Time.get_ticks_msec()<silence_until:
        await get_tree().process_frame
    get_tree().quit(status)

func _exit_tree()->void:
    stepper.close()
    tape.finish()
    if earth_thread!=null and earth_thread.is_started():earth_thread.wait_to_finish()
    if is_instance_valid(decoder):decoder.free()
    if room!=null:room.exit_room()
    if runtime!=null:runtime.close()
