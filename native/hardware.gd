# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## Local input routing. A role can have several physical controls. Axis
## ownership changes only with movement, never because a USB enumeration
## order changed. We do not execute, import or change external Lua files.

signal changed(connected:bool,name_:String)
signal binding_seen(token:String)
signal axis_seen(token:String)
signal operate(action:String)
const CHANNELS:=["roll","pitch","yaw","throttle","brake","left_lever","right_lever","look_x","look_y",
    "zoom","cursor_x","cursor_y","brake_left","brake_right"]
const AXES:=["X","Y","Z","RX","RY","RZ","SLIDER1","SLIDER2"]
const AXIS_NAMES:=["横滚","俯仰","方向舵","总油门","机轮刹车","左油门","右油门","水平视线","垂直视线",
    "缩放视野","雷达光标 X","雷达光标 Y","左轮刹车","右轮刹车"]
const CONTINUOUS:=["pitch_down","pitch_up","left","right","yaw_l","yaw_r","brake","runup","overrule","trigger",
    "cannon","increase","decrease","pan_head","look_left","look_right","look_up","look_down","zoom_in","zoom_out"]
const APPS=preload("res://app_catalog.gd")
static var ACTIONS:=APPS.register({
    "increase":"油门增加","decrease":"油门减少","pitch_up":"拉杆","pitch_down":"推杆","left":"向左横滚","right":"向右横滚",
    "yaw_l":"左方向舵","yaw_r":"右方向舵","brake":"机轮刹车","runup":"试车制动","overrule":"超越控制","augmentation":"增稳开关","parking":"驻车制动",
    "idle":"慢车","dry":"军用推力","wet":"加力","idle1":"左发慢车","idle2":"右发慢车",
    "power":"主电源","start":"启动发动机","stop":"停车","engine1":"左发开关","engine2":"右发开关",
    "gear":"收放起落架","gear_up":"收起落架","gear_down":"放起落架","flaps":"襟翼循环","flaps_up":"收襟翼",
    "flaps_less":"收起一级襟翼","flaps_more":"放下一级襟翼",
    "flaps_mid":"起飞襟翼","flaps_down":"着陆襟翼","canopy":"座舱盖","airbrake":"减速板",
    "trim_up":"抬头配平","trim_down":"低头配平","trim_reset":"全部配平回中","reset_roll":"仅横滚配平回中","reset_pitch":"仅俯仰配平回中","reset_yaw":"仅方向舵配平回中","trim_l":"左滚配平","trim_r":"右滚配平",
    "rudder_l":"方向舵左配平","rudder_r":"方向舵右配平","level":"保持平飞","afcs_off":"断开自动驾驶",
    "assist":"键鼠飞行辅助","radar":"雷达开关","irst":"红外搜索跟踪","radar_off":"关闭雷达","lock":"锁定 / 解锁","unlock":"解除锁定",
    "track":"切换航迹","store":"切换武器类型","store_station":"逐挂点切换挂载","default_weapon":"恢复默认武器","arm":"总保险","trigger":"发射所选挂载","cannon":"机炮扳机",
    "flare":"热焰弹","chaff":"箔条","waypoint":"下一航点","home":"返航","mode_next":"下一主模式","mode_prev":"上一主模式",
    "mode1":"导航","mode2":"对空搜索","mode3":"垂直扫描","mode4":"轴向截获","mode5":"头盔瞄准","mode6":"导引头","mode7":"对地训练",
    "wipers":"雨刷档位","window_heat":"风挡加温","mirrors":"折叠或展开后视镜","visor":"遮光镜","nav_lights":"航行灯","landing_lights":"着陆灯","taxi_lights":"滑行灯","panel_lights":"仪表照明","lamp":"座舱手电","vent_on":"打开通风","vent_off":"关闭通风",
    "seat_up":"升高座椅","seat_down":"降低座椅","look_left":"向左看","look_right":"向右看","look_up":"向上看","look_down":"向下看",
    "camera0":"座舱","camera1":"尾随","camera2":"环视","camera3":"飞越","camera4":"仪表","cycle_target":"观察友机",
    "camera5":"电影镜头","camera6":"翼尖镜头","camera7":"地面长焦","camera8":"伴飞镜头",
    "camera9":"俯瞰","camera10":"塔台","camera11":"机腹","photo":"独立摄影模式","fullscreen":"全屏",
    "shot_next":"切换电影机位",
    "zoom_in":"放大","zoom_out":"缩小","instrument":"仪表视角切换","center":"视点回中","pan_head":"视点平移",
    "cursor":"显示或隐藏光标","mouse_stick":"鼠标操纵",
    "suppress1":"左发灭火","suppress2":"右发灭火","silence":"确认告警","jettison":"抛弃全部外挂","jettison_tanks":"仅抛副油箱",
    "capture":"保存截图","eject":"弹射 · 连按三次","eject_hold":"弹射 · 按住三秒","end_flight":"结束任务","reset_mirror":"展开后视镜","gyro":"陀螺仪开关",
    "time_down":"仿真减速","time_up":"仿真加速","time_normal":"恢复正常速度","camera_follow":"尾随滚转方式",
},false)
# These actions previously needed a throttle quadrant, extra mouse
# buttons, a numeric keypad or an OS-reserved shortcut. Keep device
# bindings alongside the keyboard alternatives.
const FALLBACK_KEYS:={
    "flaps_up":"Alt+1","flaps_mid":"Alt+2","flaps_down":"Alt+3",
    "afcs_off":"Ctrl+A","unlock":"Shift+Enter","cannon":"Shift+Space",
    "instrument":"Shift+5","reset_mirror":"Shift+M",
    "mode_prev":"Shift+BracketLeft","mode_next":"Shift+BracketRight",
    "look_left":"Alt+Left","look_right":"Alt+Right","look_up":"Alt+Up","look_down":"Alt+Down",
    "center":"Ctrl+Home","cursor":"Alt+C","pan_head":"Alt+V"}
const LAYOUT_VERSION:=12

static func _with_keyboard(defaults:Dictionary)->Dictionary:
    for action in FALLBACK_KEYS:
        defaults[action]=defaults[action].duplicate()
        defaults[action].append(FALLBACK_KEYS[action])
    return defaults

static var STICK_PRESET:=_with_keyboard(APPS.register({
    "increase":["PageUp","Z","Kp Add"],"decrease":["PageDown","X","Kp Subtract"],
    "pitch_down":["W"],"pitch_up":["S"],"left":["Q"],"right":["E"],"yaw_l":["A"],"yaw_r":["D"],
    "brake":["V"],"runup":["T"],"overrule":["O"],"augmentation":[],"parking":["Ctrl+P","H"],"idle":["0"],"dry":["8"],"wet":["9"],
    "idle1":["U"],"idle2":["I"],"gear":["G"],"gear_up":["Shift+G","TWCS:B11"],"gear_down":["Ctrl+G","TWCS:B13"],
    "start":["Home"],"stop":["End"],"power":["Y"],"engine1":["Shift+1"],"engine2":["Shift+2"],
    "canopy":["K"],"airbrake":["B","TWCS:B14"],"flaps":["F"],"flaps_less":["Shift+F"],"flaps_more":["Ctrl+F"],"flaps_up":["TWCS:B12"],
    "flaps_mid":["TWCS:B3"],"flaps_down":["TWCS:B2"],"assist":["Ctrl+U"],"level":["Shift+A","VKB:B4"],
    "afcs_off":["VKB:B5"],"irst":["Alt+I"],"radar":["R","VKB:B11","VKB:B13"],"radar_off":["Ctrl+R"],"track":["Ctrl+Tab"],
    "lock":["Enter","VKB:B10","TWCS:B6","TWCS:B10"],"unlock":["VKB:B7"],"arm":["Shift+S","VKB:B9"],
    "store":["Shift+C","VKB:B6"],"store_station":["Ctrl+C"],"default_weapon":["Ctrl+Shift+C"],
    "trigger":["Space","VKB:B3","T16:B1"],"cannon":["C","VKB:B2"],
    "flare":["Alt+D","TWCS:B7"],"chaff":["Ctrl+D"],"waypoint":["N"],"home":["Ctrl+I"],
    "trim_up":["Down","BracketRight","VKB:H1D"],"trim_down":["Up","BracketLeft","VKB:H1U"],"trim_reset":["Ctrl+Up","Backspace"],
    "reset_roll":["Ctrl+Down"],"reset_pitch":["Ctrl+PageUp"],"reset_yaw":["Ctrl+PageDown"],
    "trim_l":["Left","VKB:H1L"],"trim_r":["Right","VKB:H1R"],"rudder_l":["Ctrl+Left","VKB:B28","Shift+Left"],"rudder_r":["Ctrl+Right","VKB:B29","Shift+Right"],
    "center":["Kp 5","VKB:B20","T16:B2"],"instrument":["TWCS:B1"],"mirrors":["M"],"reset_mirror":[],
    "wipers":["Ctrl+Shift+W"],"window_heat":["Alt+W"],
    "nav_lights":["Shift+L"],"landing_lights":["Alt+L"],"taxi_lights":["Ctrl+Alt+L"],"panel_lights":["Ctrl+Shift+L"],
    "visor":["Alt+S"],"lamp":["L"],"vent_on":["Shift+H"],"vent_off":["Alt+H"],"seat_up":["Ctrl+Shift+Up"],"seat_down":["Ctrl+Shift+Down"],
    "pan_head":["Mouse5"],"cursor":["Mouse4"],"mouse_stick":["Alt+J"],"gyro":["Shift+T"],
    "mode1":["1"],"mode2":["2"],"mode3":["3"],"mode4":["4"],"mode5":["5","TWCS:B9"],"mode6":["6"],"mode7":["7"],
    "mode_next":["VKB:B22"],"mode_prev":["VKB:B21"],"look_left":["VKB:B19"],"look_up":["VKB:B16"],
    "look_right":["VKB:B17"],"look_down":["VKB:B18"],"zoom_in":["VKB:B25","VKB:B23","Equal"],"zoom_out":["VKB:B26","VKB:B24","Minus"],
    "camera0":["F1"],"camera1":["F3"],"camera2":["F2"],"camera3":["F4"],"camera4":["F5"],"cycle_target":["Ctrl+O"],
    "capture":["Ctrl+K"],
    "camera5":["F7"],"camera6":["F6"],"camera7":["F8"],"camera8":["F9"],
    "camera9":["F10"],"camera10":["F11"],"camera11":["F12"],"photo":["Shift+P"],"fullscreen":["Alt+Enter"],
    "shot_next":["Shift+N"],
    "suppress1":["Ctrl+1"],"suppress2":["Ctrl+2"],"silence":["Insert"],"jettison":["Ctrl+J","VKB:B27"],
    "jettison_tanks":["Ctrl+Shift+J"],
    "eject":["Ctrl+E"],"eject_hold":["J"],"end_flight":["Alt+Escape"],"time_down":["Comma","Shift+Comma","Ctrl+Alt+Shift+Z"],
    "time_up":["Period","Shift+Period","Ctrl+Alt+Shift+X"],"time_normal":["Ctrl+Alt+N"],"camera_follow":["Shift+V"]
},true))
const HAT:=["U","UR","R","DR","D","DL","L","UL"]
const FULL_TRAVEL:=["throttle","brake","zoom","left_lever","right_lever","brake_left","brake_right"]
const FILE:="user://controls.cfg"
var native:RefCounted
var states:Array=[]
var axes:Dictionary={}
var buttons:Dictionary={}
var raw:Dictionary={}
var normalized:Dictionary={}
var routing:Dictionary={}
var held:Dictionary={}
var physical:Dictionary={}
var lookup:Dictionary={}
var preview_only:=false
const STAND_ACTIONS:=["nav_lights","landing_lights","taxi_lights","panel_lights","right","left","pitch_up","pitch_down","yaw_l","yaw_r",
    "gear","gear_down","gear_up","flaps","flaps_less","flaps_more","flaps_up","flaps_mid","flaps_down","airbrake","canopy",
    "roll_trim","trim_up","trim_down","trim_reset","reset_roll","reset_pitch","reset_yaw","trim_l","trim_r","rudder_l","rudder_r"]
var previous:Dictionary={}
var active_inputs:Dictionary={}
var candidates:Dictionary={}
var sample_reference:Dictionary={}
var axis_baseline:Dictionary={}
var collecting:=""
var detecting:=false
var enrolling:=false
var active:=false
var suspended:=false
var last_refresh:=0
var refresh_interval:=5300
var moved:=0.
var calibration:Dictionary={}
var clean_start:=false
var connected:Dictionary={}
var selected_mode:="WASDQE"

static func preset() -> Dictionary:
    var items:={}
    var pair:=func(id:String,channel:String,dz:float,bend:float,reverse:=false):
        items[id]={"channel":channel,"deadzone":dz,"curve":bend,"invert":reverse,"input":1.,"output":1.}
    pair.call("VKB:X","roll",.019,.14)
    pair.call("VKB:Y","pitch",.019,.14)
    pair.call("VKB:RZ","yaw",.015,.06,true)
    pair.call("VKB:RX","look_x",.02,.4)
    pair.call("VKB:RY","look_y",.02,.4,true)
    pair.call("VKB:Z","brake",.031,0.,true)
    pair.call("TWCS:Z","throttle",.0,.0,true)
    pair.call("TWCS:RZ","yaw",.03,.15)
    pair.call("TWCS:X","cursor_x",.06,0.)
    pair.call("TWCS:Y","cursor_y",.09,0.)
    pair.call("TWCS:SLIDER1","zoom",.0,.0,true)
    pair.call("T16:X","roll",.035,.12)
    pair.call("T16:Y","pitch",.035,.12)
    pair.call("T16:RZ","yaw",.34,0.)
    pair.call("T16:SLIDER1","throttle",0.,0.,true)
    pair.call("PEDALS:RZ","yaw",.03,.11)
    pair.call("PEDALS:X","brake_left",.023,.05,true)
    pair.call("PEDALS:Y","brake_right",.023,.05,true)
    return items

static func family(name_:String)->String:
    var lower:=name_.strip_edges().to_lower().replace(".","").replace(" ","")
    if "gladiator" in lower or "vkbsim" in lower:return "VKB"
    if "twcs" in lower:return "TWCS"
    if "16000" in lower:return "T16"
    if "rudder" in lower or "pedal" in lower:return "PEDALS"
    return name_.strip_edges().replace(":","_")

static func caption(token:String)->String:
    return token.replace("Comma",",").replace("Period",".").replace("PageUp","Page Up").replace("PageDown","Page Down").replace("Mouse","鼠标 ").replace("BracketRight","]").replace("BracketLeft","[").replace("Backslash","\\")

# Never claim OS modifiers/toggles or system chords from the game,
# including when the "add binding" dialog has focus.
static func system_key(e:InputEventKey)->bool:
    var c:Key=e.keycode if e.keycode else e.physical_keycode
    return e.meta_pressed or c in [KEY_META,KEY_CAPSLOCK,KEY_NUMLOCK,KEY_SCROLLLOCK,KEY_PRINT] or (
        e.alt_pressed and c in [KEY_TAB,KEY_F4,KEY_SPACE,KEY_ESCAPE]) or (e.ctrl_pressed and c==KEY_ESCAPE)

static func bindable(token:String)->bool:
    if token.is_empty() or ":" in token:return not token.is_empty()
    var parts:=token.replace(" ","").to_lower().split("+")
    for k in parts:
        if k in ["meta","super","win","windows","capslock","numlock","scrolllock","print","printscreen"]:return false
    if parts[-1] in ["ctrl","shift","alt","control","`","quoteleft","grave","backquote"]:return false
    if "alt" in parts and parts[-1] in ["tab","f4","space","escape"]:return false
    return not ("ctrl" in parts and parts[-1]=="escape")

static func _sample_key(e:InputEventKey)->String:
    var code:=e.physical_keycode if e.physical_keycode else e.keycode
    if system_key(e) or code in [KEY_NONE,KEY_ALT,KEY_CTRL,KEY_SHIFT]:return ""
    var prefix:=("Ctrl+" if e.ctrl_pressed else "")+("Alt+" if e.alt_pressed else "")+("Shift+" if e.shift_pressed else "")
    var key:=OS.get_keycode_string(code)
    match code:
        KEY_PAGEUP:key="PageUp"
        KEY_PAGEDOWN:key="PageDown"
        KEY_KP_ADD:key="Kp Add"
        KEY_KP_SUBTRACT:key="Kp Subtract"
        KEY_KP_5:key="Kp 5"
        KEY_BRACKETLEFT:key="BracketLeft"
        KEY_BRACKETRIGHT:key="BracketRight"
        KEY_BACKSLASH:key="Backslash"
        KEY_SLASH:key="Slash"
        KEY_COMMA,KEY_LESS:key="Comma"
        KEY_PERIOD,KEY_GREATER:key="Period"
        KEY_MINUS:key="Minus"
        KEY_EQUAL:key="Equal"
        KEY_ESCAPE:key="Escape"
    return prefix+key

static func migrate_camera_keys(keys:Dictionary,version:int)->void:
    # Only the old unmodified pair moves. A partial or custom pair is intentional.
    if version<8:
        var original:Array=keys.get("eject",[])
        if "Ctrl+E" in original:original.erase("J")
        for role in keys:
            if role!="eject_hold" and "J" in keys[role]:keys.get("eject_hold",[]).erase("J")
    if version<9:
        for role in ["time_down","time_up"]:
            var defaults:Array=STICK_PRESET[role]
            if keys.get(role,[])!=[defaults.back()] and keys.get(role,[])!=defaults:continue
            keys[role]=defaults.duplicate()
            for other in keys:
                if other==role:continue
                for token in keys[other]:keys[role].erase(token)
    if version<7:
        var bindings:Array=keys.get("track",[])
        if bindings.has("Tab") and not keys.values().any(func(value):return value is Array and "Ctrl+Tab" in value):
            bindings[bindings.find("Tab")]="Ctrl+Tab"
        if keys.get("inspection",[])==["Tab"]:keys.inspection=["Slash"]
        for role in ["inspection","flight_layout","edit_apps"]:
            if not keys.has(role):continue
            var name_:String=STICK_PRESET[role][0]
            for action in keys:
                if action!=role and name_ in keys[action]:
                    keys[role].erase(name_)
                    break
    if version<5 and keys.get("camera1",[])==["F2"] and keys.get("camera2",[])==["F3"]:
        for role in ["camera1","camera2"]:keys[role]=STICK_PRESET[role].duplicate()

# Move only unchanged keyboard defaults. A saved blank or a competing
# custom chord wins, including bindings from before the two new actions.
static func migrate_stores(keys:Dictionary,cfg:ConfigFile)->void:
    if int(cfg.get_value("controls","layout_version",0))>=12:return
    var old:={"store":["C","VKB:B6"],"cannon":["VKB:B2","Shift+Space"],
        "center":["Kp 5","VKB:B20","T16:B2","Shift+C"]}
    var change:=[]
    for role in ["store","cannon","center","store_station","default_weapon"]:
        if not keys.has(role):continue
        if not cfg.has_section_key("buttons",role) or (old.has(role) and keys[role]==old[role]):
            change.append(role)
    for role in change:keys[role]=[]
    for role in change:
        for token in STICK_PRESET[role]:
            if not keys.values().any(func(b):return b is Array and token in b):keys[role].append(token)

# Explicitly cleared rows and user remaps belong to the pilot. Add the
# new alternative only on an unchanged row and never steal another key.
static func migrate_keyboard(keys:Dictionary,cfg:ConfigFile)->void:
    if int(cfg.get_value("controls","layout_version",0))>=LAYOUT_VERSION:return
    if keys.get("end_flight",[])==["Shift+Escape"]:
        keys.end_flight=["Alt+Escape"]
    for role in FALLBACK_KEYS:
        var token:String=FALLBACK_KEYS[role]
        var prior:Array=STICK_PRESET[role].duplicate()
        prior.erase(token)
        if role=="reset_mirror":prior=["Meta+M"]
        if cfg.has_section_key("buttons",role) and keys.get(role,[])!=prior:continue
        if keys.values().any(func(bound):return bound is Array and token in bound):
            if not cfg.has_section_key("buttons",role):
                for other in keys:
                    if role!=other and token in keys[other]:
                        keys[role].erase(token)
                        break
            continue
        if keys.has(role):keys[role].append(token)

func open(reset_local:=false)->void:
    clean_start=reset_local
    buttons=STICK_PRESET.duplicate(true)
    axes=preset()
    if not reset_local:
        var cfg:=ConfigFile.new()
        if cfg.load(FILE)==OK:
            for action in ACTIONS:
                var bindings=cfg.get_value("buttons",action,buttons.get(action,[]))
                if bindings is Array:buttons[action]=bindings.duplicate()
            # Preserve bindings the pilot already assigned to a new chord.
            for role in ["flaps_less","flaps_more"]:
                if cfg.has_section_key("buttons",role):continue
                var chord:String=STICK_PRESET[role][0]
                for other in buttons:
                    if other!=role and chord in buttons[other]:buttons[role].erase(chord)
            if not cfg.has_section_key("buttons","overrule"):
                for other in buttons:
                    if other!="overrule" and "O" in buttons[other]:buttons["overrule"].erase("O")
            axes=cfg.get_value("controls","axes",axes)
            selected_mode=cfg.get_value("controls","preset","WASDQE")
            if int(cfg.get_value("controls","layout_version",0))<2:
                var old:={"capture":"F8","hide_ui":"F9","map":"F10","axes":"F12","camera6":"Shift+F2",
                    "camera7":"Shift+F4","camera8":"Shift+F3","shot_next":"Ctrl+F7","view_strip":"Shift+F9",
                    "cycle_target":"F6","camera_follow":"Shift+F2"}
                for action in old:
                    if buttons[action]==[old[action]]:buttons[action]=STICK_PRESET[action].duplicate()
            if int(cfg.get_value("controls","layout_version",0))<1:
                if selected_mode=="WASDQE" and buttons.pitch_down==["A","Up"] and buttons.yaw_l==["W"]:
                    buttons.pitch_down=["W","Up"]
                    buttons.yaw_l=["A"]
                if buttons.increase==["PageUp","Z","Kp Add"]:buttons.increase=STICK_PRESET.increase.duplicate()
                if buttons.decrease==["PageDown","X","Kp Subtract"]:buttons.decrease=STICK_PRESET.decrease.duplicate()
            if int(cfg.get_value("controls","layout_version",0))<4:
                migrate_trim(cfg)
            migrate_camera_keys(buttons,int(cfg.get_value("controls","layout_version",0)))
            migrate_keyboard(buttons,cfg)
            migrate_stores(buttons,cfg)
    migrate_modifiers()
    _index_actions()
    if OS.get_name() in ["Windows","Linux"] and DisplayServer.get_name()!="headless":
        native=ClassDB.instantiate("FlightDevices")
        if native!=null:
            var handle:=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE) if OS.get_name()=="Windows" else 0
            native.open(handle)
    last_refresh=Time.get_ticks_msec()
    Input.joy_connection_changed.connect(_hotplug)
    poll(true)

func _hotplug(_device:int,_connected:bool)->void:
    last_refresh=-refresh_interval

func migrate_trim(cfg:ConfigFile)->void:
    # Upgrade only unmodified default bindings. Explicit device mappings,
    # other uses for the same key and intentionally blank actions win.
    var old:={"pitch_up":["S","Down"],"pitch_down":["W","Up"],
        "left":["A" if selected_mode=="WASD" else "Q","Left"],
        "right":["D" if selected_mode=="WASD" else "E","Right"],
        "trim_up":["BracketRight","VKB:H1D"],"trim_down":["BracketLeft","VKB:H1U"],
        "trim_l":["VKB:H1L"],"trim_r":["VKB:H1R"],"trim_reset":["Backspace"],
        "rudder_l":["VKB:B28","Shift+Left"],"rudder_r":["VKB:B29","Shift+Right"],
        "mouse_stick":["J"],"eject":["Ctrl+E"]}
    var upgrade:=[]
    for name_ in old.keys()+["reset_roll","reset_pitch","reset_yaw"]:
        if not cfg.has_section_key("buttons",name_) or buttons[name_]==old.get(name_,[]):
            upgrade.append(name_)
            buttons[name_]=[]
    for name_ in upgrade:
        var defaults:Array=STICK_PRESET[name_]
        if selected_mode=="WASD" and name_ in ["left","right"]:defaults=[old[name_][0]]
        for token in defaults:
            if not buttons.values().any(func(arr):return token in arr):buttons[name_].append(token)

func migrate_modifiers()->void:
    for action in buttons:
        var before:Array=buttons[action]
        var after:=before.filter(func(k):return k is String and (bindable(k) or (action=="end_flight" and k=="Alt+Escape")))
        if after.size()!=before.size() and after.is_empty() and action in ["increase","decrease"]:
            for k in STICK_PRESET[action]:
                if not buttons.values().any(func(keys):return k in keys):after.append(k)
        buttons[action]=after

func _index_actions()->void:
    lookup.clear()
    for action in buttons:
        for token in buttons[action]:
            lookup[token]=action

func save()->void:
    _index_actions()
    if clean_start:return
    var cfg:=ConfigFile.new()
    for action in ACTIONS:cfg.set_value("buttons",action,buttons.get(action,[]))
    cfg.set_value("controls","axes",axes)
    cfg.set_value("controls","preset",selected_mode)
    cfg.set_value("controls","layout_version",LAYOUT_VERSION)
    cfg.save(FILE)

func reset_profile(wasd:=false)->void:
    buttons=STICK_PRESET.duplicate(true)
    axes=preset()
    selected_mode="WASD" if wasd else "WASDQE"
    if wasd:
        buttons.merge({"pitch_up":["S"],"pitch_down":["W"],"left":["A"],"yaw_l":["Q"],"yaw_r":["E"],
            "right":["D"],"level":["L","VKB:B4"],"brake":["V"],"visor":["Alt+S"],
            "lamp":["Shift+K"],"flare":["Alt+D","TWCS:B7"]},true)
    release()
    save()

func assign(action:String,token:String)->void:
    if not ACTIONS.has(action) or not bindable(token):return
    for existing in buttons.values():existing.erase(token)
    if not buttons.has(action):buttons[action]=[]
    buttons[action].append(token)
    release()
    save()

func unassign(action:String,token:String)->void:
    if buttons.has(action):
        buttons[action].erase(token)
        release()
        save()

func release()->void:
    held.clear()
    physical.clear()
    previous.clear()
    active_inputs.clear()
    candidates.clear()
    normalized.clear()
    sample_reference.clear()

func _button(token:String,pressed:bool)->bool:
    if not pressed:
        held.erase(token)
        return false
    if detecting:
        detecting=false
        binding_seen.emit(token)
        return true
    if not active or suspended or not lookup.has(token):return false
    if held.has(token):return true
    var action:String=lookup[token]
    if preview_only and action not in STAND_ACTIONS:return false
    held[token]=action
    if not action in CONTINUOUS:operate.emit(action)
    return true

func handle(event:InputEvent) -> bool:
    var token:=""
    var control:=""
    if event is InputEventKey:
        if event.echo:return false
        var code:Key=event.physical_keycode if event.physical_keycode else event.keycode
        control="K"+str(code)
        if not event.pressed and physical.has(control):
            held.erase(physical[control])
            physical.erase(control)
            return false
        token=_sample_key(event)
        if token.is_empty():return false
        # Only dispatch the exact chord. An unassigned Ctrl+X cannot
        # fall through to bare X and momentarily close the throttle.
    elif event is InputEventMouseButton:
        var n:int=event.button_index
        if n in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:return false
        if n==MOUSE_BUTTON_XBUTTON1:n=4
        if n==MOUSE_BUTTON_XBUTTON2:n=5
        control="M"+str(n)
        token="Mouse"+str(n)
    elif event is InputEventJoypadButton:
        token="Pad:B"+str(event.button_index+1)
        control="P"+str(event.device)+token
    else:return false
    if event is InputEventKey and event.pressed and not detecting and active and not suspended and not preview_only and not lookup.has(token):
        var bare:=token.get_slice("+",token.get_slice_count("+")-1)
        var role:String=lookup.get(bare,"")
        if role.begins_with("camera") and role.substr(6).is_valid_int() and (event.shift_pressed or event.ctrl_pressed or event.alt_pressed):
            var step:="list" if event.ctrl_pressed and event.shift_pressed else "last" if event.alt_pressed else "prev" if event.ctrl_pressed else "next"
            operate.emit("view_"+step+"_"+role.substr(6))
            return true
    if event.pressed:
        physical[control]=token
    else:
        token=physical.get(control,token)
        physical.erase(control)
    return _button(token,event.pressed)

func down(action:String)->bool:
    return held.values().has(action)

static func curve(v:float,b:Dictionary)->float:
    var lo:=float(b.get("lo",-1.))
    var mid:=float(b.get("mid",0.))
    var hi:=float(b.get("hi",1.))
    var unipolar:bool=b.channel in FULL_TRAVEL
    var value:float=(v-lo)/maxf(.001,hi-lo) if unipolar else ((v-mid)/maxf(.001,hi-mid) if v>=mid else (v-mid)/maxf(.001,mid-lo))
    if b.invert:value=1.-value if unipolar else -value
    var dead:=clampf(b.deadzone,0.,.94)
    var t:=clampf((absf(value)-dead)/maxf(.014,b.input-dead),0.,1.)
    var c:=clampf(b.curve,-1.,1.)
    var target:=t*t*t if c>=0. else 1.-pow(1.-t,3.)
    return signf(value)*lerpf(t,target,absf(c))*clampf(b.output,.0,1.)

func scan()->void:
    if native!=null:native.refresh()
    last_refresh=Time.get_ticks_msec()
    poll()

func poll(initial:=false)->void:
    if native==null:return
    if Time.get_ticks_msec()-last_refresh>refresh_interval:
        last_refresh=Time.get_ticks_msec()
        native.refresh()
    ingest(native.snapshot(),initial)

func ingest(devices:Array,initial:=false)->void:
    states=devices
    var online:Dictionary={}
    var now:Dictionary={}
    var all_axes:Dictionary={}
    var families:Dictionary={}
    for dev in devices:
        var token:=family(dev.name)
        var ordinal:int=families.get(token,0)+1
        families[token]=ordinal
        if ordinal>1:token+="#"+str(ordinal)
        dev["family"]=token
        online[token]=dev.name
        if not initial and not connected.has(token):changed.emit(true,dev.name)
        if not dev.ready:continue
        for i in 8:
            if not (int(dev.mask)&(1<<i)):continue
            var k:=token+":"+str(AXES[i])
            var value:=float(dev.axes[i])
            if is_finite(value):all_axes[k]=clampf(value,-1.,1.)
        for id in dev.pressed:
            var code:String=("B"+str(id)) if id<=128 else ("H"+str(1+(id-129)/8)+HAT[(id-129)%8])
            now[token+":"+code]=true
    for key in connected:
        if not online.has(key):changed.emit(false,connected[key])
    connected=online
    for id in previous:
        if not now.has(id):_button(id,false)
    for id in now:
        if not previous.has(id) and not initial:_button(id,true)
    previous=now
    raw=all_axes
    for key in raw:
        if enrolling:
            if not axis_baseline.has(key):axis_baseline[key]=raw[key]
            if absf(float(raw[key])-float(axis_baseline[key]))>.271:
                enrolling=false
                axis_seen.emit(key)
        if collecting==key:
            calibration.lo=minf(calibration.lo,raw[key])
            calibration.hi=maxf(calibration.hi,raw[key])
    if not active or suspended:
        normalized.clear()
        return
    normalized.clear()
    for key in axes:
        if not raw.has(key):
            sample_reference.erase(key)
            continue
        var b:Dictionary=axes[key]
        var output:=curve(raw[key],b)
        var channel:String=b.channel
        if not sample_reference.has(key):
            sample_reference[key]=raw[key]
        var moved_by:=absf(raw[key]-float(sample_reference[key]))
        if (moved_by>.023 and (channel in FULL_TRAVEL or absf(output)>.001 or active_inputs.get(channel,"")==key)) or (not channel in FULL_TRAVEL and not active_inputs.has(channel) and absf(output)>.067):
            active_inputs[channel]=key
            sample_reference[key]=raw[key]
    for channel in active_inputs.keys():
        var key:String=active_inputs[channel]
        if not raw.has(key) or not axes.has(key):
            active_inputs.erase(channel)
            continue
        normalized[channel]=curve(raw[key],axes[key])

func calibrate(id:String)->void:
    collecting=id
    var v:=float(raw.get(id,0.))
    calibration={"lo":v,"hi":v,"mid":v}

func finish_calibration()->bool:
    var key:=collecting
    collecting=""
    if not axes.has(key) or not raw.has(key) or calibration.hi-calibration.lo<.55:return false
    if not axes[key].channel in FULL_TRAVEL:
        calibration.mid=raw[key]
        if minf(calibration.mid-calibration.lo,calibration.hi-calibration.mid)<.094:return false
    axes[key].merge(calibration,true)
    save()
    return true
