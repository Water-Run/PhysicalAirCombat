# SPDX-License-Identifier: GPL-3.0-or-later
extends Node

const C=preload("res://carbon.gd")
const HOME=preload("res://home.gd")
const DRIVER=preload("res://input.gd")
const ROOM=preload("res://room.gd")
const FLIGHT=preload("res://flight_scene.gd")
const OVERLAY=preload("res://overlay.gd")
const CHART=preload("res://navmap.gd")
const INSTALL=preload("res://installation.gd")

enum State { STARTUP, MENU, OPENING, LOCAL, REMOTE, PAUSE }
var mode:=State.STARTUP
var last_mode:=State.LOCAL
var runtime:RefCounted
var data_root:=""
var selection:={"aircraft":"F-20","runway":0,"scenario":0,"weather":1,"loadout":0,"fuel":.75,
    "assist":true,"hour":16.5,"seed":20,"players":1,"wingman":"F-5E","opponent":"MiG-29A"}
var default_options:={"volume":.75,"fov":64.,"resolution":1.,"quality":2,"head_motion":true,
    "taa":true,"touch":false,"gyro":false,"axes":true,"view":0}
var preferences:Dictionary={}
var run_config:Dictionary={}
var fields:Array
var models:Array=[]
var shell:=CanvasLayer.new()
var layer:=Control.new()
var home:HOME
var hud:OVERLAY
var map:CHART
var cover:Control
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
var frozen:=false
var pending_menu:=false
var preview_angle:=0.
var preview_distance:=22.8
var drag_start:=0.
var view_type:=-1
var script_test:=false
var quick:=false
var arguments:PackedStringArray
var screenshot_requested:=false
var error_count:=0

func _ready()->void:
    print("AirCombat • ",RenderingServer.get_current_rendering_method()," • ",RenderingServer.get_video_adapter_name())
    arguments=OS.get_cmdline_user_args()
    script_test=arguments.has("--qa")
    quick=arguments.has("--fly")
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
    _loading("正在加载飞行数据")
    call_deferred("_boot")

func _preferences()->void:
    if OS.has_feature("mobile"):
        default_options.quality=0
        default_options.resolution=.8
        default_options.taa=false
        default_options.touch=true
        default_options.gyro=true
    preferences=default_options.duplicate(true)
    var store:=ConfigFile.new()
    if not script_test and store.load("user://display.ini")==OK:
        for key in default_options:
            var v=store.get_value("flight",key,default_options[key])
            if typeof(v)==typeof(default_options[key]):preferences[key]=v
    preferences.quality=clampi(preferences.quality,0,3)
    preferences.volume=clampf(preferences.volume,0.,1.)
    preferences.fov=clampf(preferences.fov,43.,90.)
    preferences.resolution=clampf(preferences.resolution,.55,1.25)
    for item in arguments:
        if item=="--mig":selection.aircraft="MiG-29A"
        elif item=="--mobile":preferences.merge({"quality":0,"touch":true,"gyro":true,"resolution":.8,"taa":false},true)
        elif item.begins_with("--view="):preferences.view=clampi(item.get_slice("=",1).to_int(),0,4)
        elif item.begins_with("--mission="):selection.scenario=clampi(item.get_slice("=",1).to_int(),0,8)
        elif item.begins_with("--field="):selection.runway=maxi(0,item.get_slice("=",1).to_int())
        elif item.begins_with("--quality="):preferences.quality=clampi(item.get_slice("=",1).to_int(),0,3)
        elif item.begins_with("--hour="):selection.hour=clampf(item.get_slice("=",1).to_float(),0.,23.99)
    driver.gyro=preferences.gyro

func _save_settings()->void:
    if not script_test:
        var store:=ConfigFile.new()
        for k in default_options:store.set_value("flight",k,preferences[k])
        store.save("user://display.ini")
    driver.gyro=preferences.gyro
    if flight!=null:flight.settings(preferences)

func _loading(status:String) -> void:
    if cover!=null:
        cover.queue_free()
        cover.hide()
    cover=Control.new()
    C.full(layer,cover)
    cover.mouse_filter=Control.MOUSE_FILTER_STOP
    var box:=ColorRect.new()
    C.full(cover,box)
    box.color=C.BLACK
    var s:=layer.size
    var c:=s*.5
    C.divider(cover,c.x-153.,c.y-64.,48.,4.,C.BLUE)
    C.label(cover,"AirCombat",c.x-155.,c.y-48.,390.,69.,49,C.INK,1)
    C.label(cover,status,c.x-153.,c.y+39.,651.,44.,18,C.MUTED)
    C.label(cover,"FLIGHTGEAR   /   120 HZ     •     GPL-3.0+",32.,s.y-59.,580.,30.,15,C.MUTED,2)

func _clear_cover()->void:
    if cover!=null:
        cover.hide()
        cover.queue_free()
        cover=null

func _fail(message:String)->void:
    push_error(message)
    error_count+=1
    mode=State.STARTUP
    driver.flight_active=false
    _loading(message)
    C.button(cover,"退出",layer.size.x*.5-152.,layer.size.y*.5+112.,143.,51.,get_tree().quit,"secondary","close")
    if script_test:get_tree().quit(1)

func _read(request:Dictionary)->bool:
    packet=runtime.exchange(JSON.stringify(request,"",false,true))
    var result=JSON.parse_string(packet)
    if not result is Dictionary or not result.get("ok",false):
        _fail("仿真请求失败  "+str(result.get("error","")) if result is Dictionary else "仿真响应不可读")
        return false
    frame=result
    return true

func _boot()->void:
    await get_tree().process_frame
    data_root=INSTALL.locate()
    if data_root.is_empty():
        _fail("地景或飞行数据缺失，请检查安装目录")
        return
    runtime=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(data_root):
        _fail("无法初始化本机飞行核心")
        return
    fields=JSON.parse_string(FileAccess.get_file_as_string(data_root+"/airfields.json"))
    selection.runway=clampi(selection.runway,0,fields.size()-1)
    var info:Dictionary=JSON.parse_string(runtime.exchange('{"op":"info"}'))
    for model in info.aircraft:
        if ResourceLoader.exists("res://generated/"+model.id+".scn"):
            models.append(model.id)
    home=HOME.new()
    C.full(layer,home)
    home.hide()
    home.setup(selection,preferences,fields,models)
    home.launch.connect(_start)
    home.preview.connect(_preview)
    home.settings_changed.connect(_save_settings)
    home.leave.connect(_quit)
    home.connect_room.connect(_connection)
    home.notice.connect(_notice)
    if quick:
        _start()
    else:
        _menu()
    if script_test and ResourceLoader.exists("res://tests/workflow.gd"):
        var probe:Node=load("res://tests/workflow.gd").new()
        add_child(probe)
        probe.call_deferred("run",self)

func _world(force:=false)->bool:
    # Retain immutable scenery and shader caches between planning and flying.
    if flight!=null and (force or flight.quality!=int(preferences.quality)
            or flight.config.get("runway")!=run_config.runway or flight.slot!=int(frame.slot)):
        flight.hide()
        flight.close()
        flight=null
    if flight==null:
        flight=FLIGHT.new()
        add_child(flight)
        if not flight.open(data_root,frame,run_config,preferences):
            _fail("原生场景初始化失败")
            return false
    else:
        flight.config=run_config.duplicate(true)
        flight.air.setup(run_config)
        flight.settings(preferences)
        flight.sound.reset()
        flight.last_tick=-1
    return true

func _dispose_controls()->void:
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
        flight.camera.h_offset=0.
        flight.camera.v_offset=0.
        for key in flight.aircraft.keys():
            var rig:Node3D=flight.aircraft[key]
            rig.hide()
            rig.queue_free()
        flight.aircraft.clear()
        flight.ownship=null
        flight.fx.queue_free()
        flight.fx=FLIGHT.VFX.new()
        flight.add_child(flight.fx)
        flight.fx.open(flight.air.surface,flight.quality)

func _menu()->void:
    room.exit_room()
    generation=-1
    network_config.clear()
    pending.clear()
    _dispose_controls()
    mode=State.MENU
    home.section=0
    home.model=selection.aircraft
    home.display=0
    home.redraw_page()
    home.show()
    _preview(home.model,0)
    _clear_cover()

func _preview(model:String,view:int) -> void:
    if mode!=State.MENU:return
    run_config=selection.duplicate(true)
    run_config.scenario=0
    var ai:=not model in HOME.FIGHTERS
    run_config.aircraft="F-20" if ai else model
    if not _read({"op":"start","config":run_config}):return
    if ai:
        frame.own.id=model
        frame.own.mounts=[[0,3,0],[0,3,0],[0,3,0],[0,3,0]]
        frame.own.motors.resize(10)
        for j in frame.own.motors.size():frame.own.motors[j]=[.77,.4,0.,.8,3,640.,1.,12900.]
    if not _world():return
    flight.ownship=flight._prepare(frame.own,not ai)
    if flight.ownship==null:
        _fail("找不到对应机型资源")
        return
    flight.show()
    preview_distance=21.4
    var extent:Array=flight.ownship.asset.get_meta("extent",[])
    if extent.size()==2:
        preview_distance=maxf(float(extent[1][2])-extent[0][2],float(extent[1][0])-extent[0][0])*1.602
    view_type=view
    preview_angle=0.
    var cam:=flight.camera
    flight.switch(0 if view==1 else 4 if view==2 else 2)
    cam.projection=Camera3D.PROJECTION_PERSPECTIVE
    cam.elevation=-.27 if not cam.inside() else cam.elevation
    cam.azimuth=-2.331 if not cam.inside() else 0.
    cam.distance=preview_distance
    cam.force_sync=true
    _menu_frame(0.)

func _menu_frame(delta:float)->void:
    if flight==null or flight.ownship==null:return
    var cam:=flight.camera
    if home.drag_delta.length_squared()>.0:
        cam.pan(home.drag_delta)
        home.drag_delta=Vector2.ZERO
    elif not cam.inside() and view_type==0:
        preview_angle+=delta*.067
        cam.azimuth=-2.337+.222*sin(preview_angle) if preview_angle<.15 else cam.azimuth+cos(preview_angle)*.0149*delta
    if home.wheel!=0.:
        cam.zoom(home.wheel)
        home.wheel=0.
    var fraction:=home.width_/maxf(1.,layer.size.x)
    var ratio:=layer.size.x/maxf(1.,layer.size.y)
    if cam.inside():
        cam.h_offset=.122*fraction
        cam.v_offset=0.
    else:
        cam.h_offset=cam.distance*tan(deg_to_rad(cam.fov_target*.5))*ratio*fraction*.84
        cam.v_offset=-.35
    flight.present(frame,delta,"",false)
    if view_type>=3:
        var mid:=flight.ownship.position-flight.ownship.basis.z*1.32
        var scale_:=cam.distance
        var dir:=Vector3.UP if view_type==3 else Vector3.LEFT if view_type==4 else Vector3.FORWARD
        var up:=Vector3.FORWARD if view_type==3 else Vector3.UP
        cam.look_at_from_position(mid+flight.ownship.basis*dir*scale_,mid,flight.ownship.basis*up)
        var span:=scale_*(.921 if view_type==3 else .669)
        cam.set_orthogonal(span,.093,410000.)
        cam.h_offset=span*ratio*fraction*.5

func _normalize(config:Dictionary)->Dictionary:
    var result:=selection.duplicate(true)
    result.merge(config,true)
    for key in ["scenario","weather","runway","seed","players","loadout"]:result[key]=int(result[key])
    return result

func _start()->void:
    if mode==State.OPENING:return
    run_config=_normalize(selection)
    if not _read({"op":"start","config":run_config}):return
    _fly(false)

func _fly(remote:bool)->void:
    mode=State.OPENING
    _dispose_controls()
    home.hide()
    _loading("准备飞行   /   "+str(frame.own.id))
    await get_tree().process_frame
    if mode!=State.OPENING:return
    if not _world():return
    flight.ownship=flight._prepare(frame.own,true)
    if flight.ownship==null:
        _fail("无法获取飞行员座舱")
        return
    flight.camera.projection=Camera3D.PROJECTION_PERSPECTIVE
    flight.switch(preferences.view)
    flight.show()
    driver.start(frame.state)
    accumulator=0.
    network_delta=0.
    network_clock=0.
    mode=State.REMOTE if remote else State.LOCAL
    hud=OVERLAY.new()
    C.full(layer,hud)
    hud.open(driver,run_config,preferences,flight.camera,remote)
    hud.command.connect(_command)
    map=CHART.new()
    C.full(layer,map)
    map.open(flight.ground.coarse,fields,flight.geo)
    map.hide()
    _present(0.)
    if int(run_config.scenario)>0:
        hud.announce(OVERLAY.BRIEF[run_config.scenario],5.)
    _clear_cover()

func _present(dt:float)->void:
    if flight==null or hud==null:return
    driver.state=frame.state
    driver.state["canopy"]=frame.own.canopy
    flight.camera.pan(driver.look)
    driver.look=Vector2.ZERO
    flight.present(frame,dt,packet)
    hud.sync(frame,dt)
    map.sync(frame)

func _local(dt:float)->void:
    accumulator+=minf(dt,.16)*120.
    var steps:=mini(20,int(accumulator))
    if steps==0:return
    accumulator-=steps
    var axes:=driver.sample(steps/120.)
    var buttons:=driver.drain()
    if frame.state.mode==5 and flight.camera.inside() and frame.own.end==0:
        buttons.append(["look_az",rad_to_deg(-flight.camera.azimuth)])
        buttons.append(["look_el",rad_to_deg(flight.camera.elevation)])
    if not _read({"op":"frame","steps":steps,"axes":axes,"buttons":buttons}):return
    _present(steps/120.)

func _process(delta:float)->void:
    if frozen:return
    match mode:
        State.MENU:_menu_frame(delta)
        State.LOCAL:_local(delta)
        State.REMOTE:_remote(delta)
        State.PAUSE:
            if last_mode==State.REMOTE:_remote(delta)

func _connection(url:String,key:String,role:String,seat:int,callsign:String)->void:
    if room.enter(url,key,role,seat,callsign)!=OK:
        _notice("无法打开连接，请检查房间地址")
        return
    home.clear_connection()
    _notice("正在等待房间确认")

func _joined(hello:Dictionary)->void:
    generation=int(hello.generation)
    network_config=_normalize(hello.config)
    pending={}
    _notice("已加入房间  /  %02d"%(hello.slot+1))

func _snapshot(value:Dictionary,raw:String)->void:
    if int(value.generation)!=generation:return
    if mode==State.MENU or not run_config.has("generation") or int(run_config.generation)!=generation:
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
    network_delta+=dt
    if network_delta>=1./60. and not frame.is_empty():
        if mode==State.REMOTE and room.controlled:
            room.transmit(driver.sample(network_delta),driver.drain(),int(frame.tick))
        network_delta=0.
    if not pending.is_empty():
        frame=pending
        packet=network_packet
        pending={}
        _present(dt)
    elif driver.look.length_squared()>.0:
        _present(dt)

func _lost(reason:String)->void:
    if mode==State.REMOTE or mode==State.OPENING or mode==State.PAUSE:_menu()
    _notice(reason)

func _notice(message:String)->void:
    if is_instance_valid(hud) and hud.visible:
        hud.announce(message)
        return
    if banner!=null:banner.queue_free()
    var w:=clampf(C.font(0).get_string_size(message,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+50.,235.,770.)
    banner=C.label(layer,message,layer.size.x*.5-w*.5,87.,w,52.,18)
    banner.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    banner.add_theme_stylebox_override("normal",C.rect(Color("12181ef5"),15.,2,C.PALE))
    var label:=banner
    get_tree().create_timer(3.7).timeout.connect(func():
        if is_instance_valid(label):label.queue_free()
        if banner==label:banner=null)

func _toggle_pause()->void:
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
        hud.pause(true)
        if last_mode==State.LOCAL:flight.pause(true)
        elif room.controlled:room.transmit({"throttle":driver.throttle,"trigger":false,"center":true},[],int(frame.tick))

func _guide()->void:
    if guide!=null:
        guide.hide()
        guide.queue_free()
        guide=null
        return
    guide=Control.new()
    C.full(layer,guide)
    guide.mouse_filter=Control.MOUSE_FILTER_STOP
    C.divider(guide,0.,0.,layer.size.x,layer.size.y,Color("080b10ed"))
    var x:=layer.size.x*.5-497.
    C.label(guide,"飞行操纵",x,89.,720.,63.,34,C.INK,1)
    var list:=[
        ["俯仰与滚转","W S  /  A D"],["偏航与轮刹","Q E  /  V"],["增减油门","Page Up / Page Down"],
        ["慢车、军推、加力","0   8   9"],["电源与舱盖","Y  /  K"],["启动与关车","Home / End"],
        ["驻车与起落架","H  /  G"],["襟翼与减速板","F  /  B"],["增稳与平飞","U  /  L"],
        ["主模式","1 – 7"],["雷达与锁定","R  /  Enter"],["切换挂载与航迹","C  /  Tab"],
        ["总保险与发射","M  /  Space"],["热焰弹与箔条","Z  /  X"],["座舱与外视角","F1 – F5"],
        ["控制面板、地图","\\  /  F10"],["操纵轴、界面显隐","F12  /  F9"],["视线与回中","右键拖动  /  T"]]
    for i in list.size():
        var off:=x+(i/9)*522.
        var y:=193.+(i%9)*57.
        C.label(guide,list[i][0],off,y,218.,44.,18)
        C.label(guide,list[i][1],off+220,y,274.,44.,18,C.PALE,2)
        C.divider(guide,off,y+45.,462.)
    C.button(guide,"返回",x,757.,219.,57.,_guide,"primary","arrow--left")

func _command(key:String,value:=1.) -> void:
    if flight==null:return
    match key:
        "camera":flight.switch(int(value))
        "camera_next":flight.switch((flight.camera.view+1)%5)
        "cycle_target":flight.cycle()
        "zoom":flight.camera.zoom(value)
        "recenter":
            driver.mouse_stick=Vector2.ZERO
            flight.camera.recenter()
        "fullscreen":
            var window:=get_window()
            window.mode=Window.MODE_WINDOWED if window.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN] else Window.MODE_FULLSCREEN
        "map":
            map.visible=not map.visible
            if map.visible:
                map.offset=Vector2.ZERO
                map.sync(frame)
        "panel":hud.set_panel(not hud.panel_open)
        "hide_ui":
            hud.clean=not hud.clean
            hud.above.visible=not hud.clean
            hud.queue_redraw()
        "axes":
            hud.axes=not hud.axes
            hud.queue_redraw()
        "capture":_capture()
        "pause":_toggle_pause()
        "restart":_start()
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

func _input(e:InputEvent)->void:
    if e is InputEventKey and e.pressed and not e.echo:
        if e.keycode==KEY_F11:_command("fullscreen");get_viewport().set_input_as_handled();return
        if e.keycode==KEY_ESCAPE:
            if guide!=null:_guide()
            elif map!=null and map.visible:map.hide()
            elif mode==State.PAUSE:_toggle_pause()
            elif mode in [State.LOCAL,State.REMOTE]:_toggle_pause()
            elif mode==State.MENU and home.section!=0:home._navigate(0)
            get_viewport().set_input_as_handled()
            return
        if mode==State.PAUSE and e.keycode==KEY_P and guide==null:
            _toggle_pause()
            return
    if mode not in [State.LOCAL,State.REMOTE]:return
    if e is InputEventMouseButton and not e.pressed:
        if e.button_index==MOUSE_BUTTON_LEFT:driver.trigger_touch=false
        if e.button_index in [MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE]:driver.head_drag=false
    if e is InputEventKey and driver.key_event(e):
        get_viewport().set_input_as_handled()
    elif e is InputEventJoypadButton and driver.joy(e):
        get_viewport().set_input_as_handled()
    elif not map.visible and hud.touch(e):
        get_viewport().set_input_as_handled()

func _unhandled_input(e:InputEvent)->void:
    if mode==State.MENU and e is InputEventKey and e.pressed and not e.echo:
        if e.keycode==KEY_ENTER and home.section==0:_start()
    elif mode in [State.LOCAL,State.REMOTE] and not map.visible:
        if driver.pointer(e):get_viewport().set_input_as_handled()

func _notification(what:int)->void:
    if what==NOTIFICATION_APPLICATION_FOCUS_OUT and driver!=null:
        driver.clear_held()
        if mode==State.LOCAL and not script_test and driver.pause_on_focus_loss:_toggle_pause()
    if what==NOTIFICATION_WM_GO_BACK_REQUEST and mode in [State.LOCAL,State.REMOTE,State.PAUSE]:
        _toggle_pause()

func _quit()->void:
    get_tree().quit()

func _exit_tree()->void:
    if room!=null:room.exit_room()
    if runtime!=null:runtime.close()
