# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## All devices write the same normalized command frame. Stabilization and
## actuator authority belong to the fixed-rate simulator, never the view.
signal action(name:String,value:float)
signal notice(message:String)

const MODES:=["导航","对空搜索","垂直扫描","轴向截获","头盔瞄准","导引头","对地"]
const DEFAULTS:={
    "gear":KEY_G,"flaps":KEY_F,"airbrake":KEY_B,"parking":KEY_H,"power":KEY_Y,
    "canopy":KEY_K,"start":KEY_HOME,"stop":KEY_END,"level":KEY_L,"assist":KEY_U,
    "radar":KEY_R,"arm":KEY_M,"lock":KEY_ENTER,"track":KEY_TAB,"store":KEY_C,
    "flare":KEY_Z,"chaff":KEY_X,"waypoint":KEY_N,"center":KEY_T,"home":KEY_I,
    "pitch_down":KEY_W,"pitch_up":KEY_S,"left":KEY_A,"right":KEY_D,"yaw_l":KEY_Q,"yaw_r":KEY_E,
    "brake":KEY_V,"trigger":KEY_SPACE,"increase":KEY_PAGEUP,"decrease":KEY_PAGEDOWN,
}
var bindings:=DEFAULTS.duplicate()
var throttle:=0.
var roll:=0.
var pitch:=0.
var yaw:=0.
var trim:=0.
var gyro:=false
var gyro_live:=false
var mobile:=OS.has_feature("mobile")
var sense:=Vector2.ZERO
var center_pending:=false
var device:=-1
var requests:Array=[]
var state:Dictionary={}
var look:=Vector2.ZERO
var trigger_touch:=false
var brake_touch:=false
var yaw_touch:=0.
var touch_stick:=Vector2.ZERO
var touching:=false
var lock_request:=false
var vertical_flip:=false
var deadzone:=.095
var expo:=.27
var flight_active:=false
var head_drag:=false
var mouse_steer:=false
var mouse_stick:=Vector2.ZERO
var desired:=Vector3.ZERO
var capture:=-1
var pause_on_focus_loss:=true

func _ready() -> void:
    Input.joy_connection_changed.connect(_controller)
    var all:=Input.get_connected_joypads()
    if not all.is_empty():device=all[0]

func _controller(device_id:int,connected:bool) -> void:
    if connected and device<0:
        device=device_id
    elif not connected and device_id==device:
        var all:=Input.get_connected_joypads()
        device=-1 if all.is_empty() else all[0]
        clear_held()
    if flight_active:
        notice.emit("已接入控制器" if connected else "控制器已断开")

func clear_held() -> void:
    roll=0.
    pitch=0.
    yaw=0.
    trigger_touch=false
    brake_touch=false
    yaw_touch=0.
    touching=false
    touch_stick=Vector2.ZERO
    mouse_stick=Vector2.ZERO
    head_drag=false
    gyro_live=false
    capture=-1

func start(s:Dictionary) -> void:
    clear_held()
    state=s
    throttle=clampf(s.throttle,0.,1.)
    trim=0.
    requests.clear()
    center_pending=true
    flight_active=true
    lock_request=false

func order(key:String,value:float=1.) -> void:
    if requests.size()<28:
        requests.append([key,value])

func button(key:String) -> void:
    if state.is_empty():return
    var s:=state
    match key:
        "gear": order("gear",float(not s.gearDown))
        "flaps": order("flaps",.5 if s.flaps<.2 else 1. if s.flaps<.9 else 0.)
        "airbrake": order("airbrake",float(not s.airbrake))
        "parking": order("parking",float(not s.parking))
        "canopy": order("canopy",float(s.get("canopy",0.)<.5))
        "power": order("power",float(not s.battery))
        "start":
            throttle=0.
            order("start")
        "stop":order("start",0.)
        "engine1","engine2":
            var index:=0 if key=="engine1" else 1
            if s.engines.size()>index:
                order(key,float(not s.engines[index].run))
        "level": order("level",float(not s.level))
        "assist": order("assist",float(not s.assist))
        "radar": order("radar",float(not s.radar))
        "arm": order("arm",float(not s.armed))
        "lock":
            lock_request=not (s.locked or lock_request)
            order("lock",float(lock_request))
        "track":
            order("next_track")
            lock_request=true
        "store":order("next_weapon")
        "trim_up","trim_down","trim_reset":
            trim=clampf(trim+(.047 if key=="trim_up" else -.047),-1.,1.) if key!="trim_reset" else 0.
            order("trim",trim)
        "center":
            center_pending=true
            gyro_live=false
            action.emit("recenter",0.)
        "gyro":
            gyro=not gyro
            center_pending=true
            gyro_live=false
            notice.emit("倾斜操纵已启用" if gyro else "已切换至摇杆")
        "idle":throttle=0.
        "dry":throttle=.84
        "wet":throttle=1.
        "flare","chaff","home","waypoint","jettison","eject":order(key)
        "suppress1":order("extinguish",1.)
        "suppress2":order("extinguish",2.)
        _:action.emit(key,1.)

func key_event(e:InputEventKey) -> bool:
    if not e.pressed or e.echo or not flight_active:return false
    var key:=e.physical_keycode if e.physical_keycode!=KEY_NONE else e.keycode
    if e.alt_pressed or e.meta_pressed:return false
    if e.ctrl_pressed:
        match key:
            KEY_E: button("eject")
            KEY_J: button("jettison")
            KEY_1: button("suppress1")
            KEY_2: button("suppress2")
            _:return false
        return true
    if e.shift_pressed and key in [KEY_1,KEY_2]:
        button("engine1" if key==KEY_1 else "engine2")
        return true
    if key>=KEY_1 and key<=KEY_7:
        var mode:=key-KEY_1+1
        order("mode",mode)
        lock_request=false
        return true
    match key:
        KEY_F1,KEY_F2,KEY_F3,KEY_F4,KEY_F5:action.emit("camera",float(key-KEY_F1))
        KEY_F6:action.emit("cycle_target",1.)
        KEY_F8:action.emit("capture",1.)
        KEY_F9:action.emit("hide_ui",1.)
        KEY_F10:action.emit("map",1.)
        KEY_F11:action.emit("fullscreen",1.)
        KEY_BACKSLASH:action.emit("panel",1.)
        KEY_P,KEY_ESCAPE:action.emit("pause",1.)
        KEY_F12:action.emit("axes",1.)
        KEY_0:throttle=0.
        KEY_8:throttle=.84
        KEY_9:throttle=1.
        KEY_BRACKETLEFT:button("trim_down")
        KEY_BRACKETRIGHT:button("trim_up")
        KEY_BACKSPACE:button("trim_reset")
        KEY_MINUS:action.emit("zoom",1.)
        KEY_EQUAL:action.emit("zoom",-1.)
        KEY_J:
            mouse_steer=not mouse_steer
            mouse_stick=Vector2.ZERO
            notice.emit("鼠标操纵已开启" if mouse_steer else "鼠标操纵已关闭")
        _:
            for k in bindings:
                if key==bindings[k]:
                    if k not in ["pitch_down","pitch_up","left","right","yaw_l","yaw_r","brake","increase","decrease","trigger"]:
                        button(k)
                    return true
            return false
    return true

func pointer(e:InputEvent) -> bool:
    if not flight_active:return false
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_RIGHT or e.button_index==MOUSE_BUTTON_MIDDLE:
            head_drag=e.pressed
        elif e.button_index==MOUSE_BUTTON_WHEEL_UP and e.pressed:
            action.emit("zoom",-1.)
        elif e.button_index==MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
            action.emit("zoom",1.)
        elif e.button_index==MOUSE_BUTTON_LEFT and mouse_steer:
            trigger_touch=e.pressed
        else:return false
        return true
    if e is InputEventMouseMotion:
        if head_drag:
            look+=e.relative
            return true
        if mouse_steer:
            mouse_stick=(mouse_stick+e.relative*.0041).limit_length()
            return true
    if e is InputEventScreenTouch:
        if e.pressed and capture<0:capture=e.index
        elif not e.pressed and capture==e.index:capture=-1
    if e is InputEventScreenDrag and capture==e.index:
        look+=e.relative
        return true
    return false

func joy(e:InputEventJoypadButton) -> bool:
    if not flight_active or not e.pressed or e.device!=device:return false
    match e.button_index:
        JOY_BUTTON_A:button("lock")
        JOY_BUTTON_B:button("flare")
        JOY_BUTTON_X:button("store")
        JOY_BUTTON_Y:button("track")
        JOY_BUTTON_BACK:action.emit("camera_next",1.)
        JOY_BUTTON_START:action.emit("pause",1.)
        JOY_BUTTON_DPAD_LEFT:button("flaps")
        JOY_BUTTON_DPAD_RIGHT:button("gear")
        JOY_BUTTON_RIGHT_STICK:button("center")
        JOY_BUTTON_LEFT_STICK:button("airbrake")
        _:return false
    return true

func _curve(v:float) -> float:
    var fraction:=clampf((absf(v)-deadzone)/(1.-deadzone),0.,1.)
    return signf(v)*lerpf(fraction,fraction*fraction*fraction,expo)

func _sensor(dt:float) -> bool:
    var gravity:=Input.get_gravity()
    if gravity.length()<2.:gravity=Input.get_accelerometer()
    var angular:=Input.get_gyroscope()
    if gravity.length()<2. and angular.length()<.00001:
        return false
    var down:=gravity.normalized()
    var bank:=atan2(down.x,-down.y)
    var elevation:=atan2(-down.z,sqrt(down.x*down.x+down.y*down.y))
    if not gyro_live:
        sense=Vector2(bank,elevation)
        gyro_live=true
        return true
    sense+=Vector2(angular.z,angular.x)*dt
    var gain:=1.-exp(-dt*(2.76 if angular.length()>.001 else 7.1))
    if absf(gravity.length()-9.81)>1.6:gain*=.11
    sense.x=wrapf(lerp_angle(sense.x,bank,gain),-PI,PI)
    sense.y=wrapf(lerp_angle(sense.y,elevation,gain),-PI,PI)
    return true

func down(key:String) -> bool:
    return Input.is_physical_key_pressed(bindings[key])

func sample(dt:float) -> Dictionary:
    var x:=float(down("right") or Input.is_key_pressed(KEY_RIGHT))-float(down("left") or Input.is_key_pressed(KEY_LEFT))
    var y:=float(down("pitch_up") or Input.is_key_pressed(KEY_DOWN))-float(down("pitch_down") or Input.is_key_pressed(KEY_UP))
    var z:=float(down("yaw_r"))-float(down("yaw_l"))+yaw_touch
    var thrust:=float(down("increase") or Input.is_physical_key_pressed(KEY_KP_ADD))-float(down("decrease") or Input.is_physical_key_pressed(KEY_KP_SUBTRACT))
    var brake:=float(down("brake") or brake_touch)
    var trigger:=down("trigger") or trigger_touch
    roll=move_toward(roll,x,dt*(2.41 if x!=0 else 4.44))
    pitch=move_toward(pitch,y,dt*(1.81 if y!=0 else 3.47))
    yaw=move_toward(yaw,clampf(z,-1,1),3.1*dt)
    var stick:=Vector2(roll,pitch)
    var pedals:=yaw
    if device>=0:
        var analog:=Vector2(_curve(Input.get_joy_axis(device,JOY_AXIS_LEFT_X)),
                            _curve(Input.get_joy_axis(device,JOY_AXIS_LEFT_Y)))
        if analog.length()>.01:stick=analog
        var left:=float(Input.is_joy_button_pressed(device,JOY_BUTTON_LEFT_SHOULDER))
        var right:=float(Input.is_joy_button_pressed(device,JOY_BUTTON_RIGHT_SHOULDER))
        pedals=clampf(pedals+right-left,-1.,1.)
        var hat:=float(Input.is_joy_button_pressed(device,JOY_BUTTON_DPAD_UP))-float(Input.is_joy_button_pressed(device,JOY_BUTTON_DPAD_DOWN))
        thrust+=hat
        trigger=trigger or Input.get_joy_axis(device,JOY_AXIS_TRIGGER_RIGHT)>.38
        brake=maxf(brake,Input.get_joy_axis(device,JOY_AXIS_TRIGGER_LEFT))
        look+=Vector2(_curve(Input.get_joy_axis(device,JOY_AXIS_RIGHT_X)),
                      _curve(Input.get_joy_axis(device,JOY_AXIS_RIGHT_Y)))*dt*680.
    if mouse_steer and mouse_stick.length()>.01:stick=mouse_stick
    if touching:stick=touch_stick
    if vertical_flip:stick.y=-stick.y
    throttle=clampf(throttle+thrust*.37*dt,0.,1.)
    var axes:={"throttle":throttle,"yaw":pedals,"brake":brake,"trigger":trigger,"center":center_pending}
    if gyro and not touching and _sensor(dt):
        axes["pose"]=[sense.x,-sense.y if vertical_flip else sense.y]
        if absf(stick.x)>.01:axes["roll"]=stick.x
        if absf(stick.y)>.01:axes["pitch"]=stick.y
    else:
        axes["roll"]=stick.x
        axes["pitch"]=stick.y
    desired=Vector3(stick.x,stick.y,pedals)
    center_pending=false
    return axes

func drain() -> Array:
    var events:=requests
    requests=[]
    return events
