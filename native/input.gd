# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## All devices write the same normalized command frame. Stabilization and
## actuator authority belong to the fixed-rate simulator, never the view.
signal action(name:String,value:float)
signal notice(message:String)

const MODES:=["导航","对空搜索","垂直扫描","轴向截获","头盔瞄准","导引头","对地"]
const HARDWARE=preload("res://hardware.gd")
const OPERATIONS=preload("res://operations.gd")
var hotas:=HARDWARE.new()
var axis_source:=0
var pad_owned:=false
var split:=0.
var idle_left:=false
var idle_right:=false
var aim:=Vector2.ZERO
var last_zoom:=-9.
var cursor_visible:=true
var split_active:=false
var throttle:=0.
var roll:=0.
var pitch:=0.
var yaw:=0.
var trim:=0.
const TRIM_PAIRS:=[["trim_l","trim_r","roll_trim",.043],["trim_down","trim_up","trim",.047],["rudder_l","rudder_r","yaw_trim",.047]]
var trim_duration:=[.0,.0,.0]
var trim_direction:=[0,0,0]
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
var hold_start:=-1
var hold_fill:=0.
const HOLD_MS:=3000

func reset_escape_hold()->void:
    hold_start=-1
    hold_fill=0.

func advance_escape_hold(now:int,allowed:bool)->void:
    if not allowed or not hotas.down("eject_hold"):
        reset_escape_hold()
        return
    if hold_start<0:return
    hold_fill=clampf(float(now-hold_start)/HOLD_MS,0.,1.)
    if now-hold_start>=HOLD_MS:
        hold_start=-1
        order("eject_hold")
var vertical_flip:=false
var deadzone:=.095
var expo:=.27
var flight_active:=false
var preview_active:=false
var head_drag:=false
var mouse_steer:=false
var mouse_stick:=Vector2.ZERO
var desired:=Vector3.ZERO
var capture:=-1
var pause_on_focus_loss:=true

func _ready() -> void:
    add_child(hotas)
    hotas.open(OS.get_cmdline_user_args().has("--qa"))
    hotas.operate.connect(button)
    hotas.changed.connect(_device_notice)
    Input.joy_connection_changed.connect(_controller)
    var all:=Input.get_connected_joypads()
    for joypad in all:
        if _is_gamepad(joypad):
            device=joypad
            break

func _is_gamepad(id:int)->bool:
    var family:=HARDWARE.family(Input.get_joy_name(id))
    if family in ["VKB","TWCS","T16","PEDALS"]:return false
    return Input.is_joy_known(id) or "controller" in family.to_lower() or "gamepad" in family.to_lower()

func _device_notice(connected:bool,name_:String)->void:
    if not connected:
        yaw=0.
        split_active=false
    notice.emit(("接入  " if connected else "断开  ")+name_)

func _process(_dt:float)->void:
    hotas.active=flight_active or preview_active
    hotas.poll()

func _controller(device_id:int,connected:bool) -> void:
    if connected and device<0 and _is_gamepad(device_id):
        device=device_id
    elif not connected and device_id==device:
        var all:=Input.get_connected_joypads()
        device=-1
        for key in all:
            if _is_gamepad(key):
                device=key
                break
        clear_held()
    if flight_active:
        notice.emit("已接入控制器" if connected else "控制器已断开")

func clear_held() -> void:
    trim_duration.fill(0.)
    trim_direction.fill(0)
    reset_escape_hold()
    hotas.release()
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
    preview(false)
    clear_held()
    state=s
    split=s.get("split",.0)
    split_active=false
    aim=Vector2.ZERO
    axis_source=0
    pad_owned=false
    last_zoom=-9.
    idle_left=false
    idle_right=false
    throttle=clampf(s.throttle,0.,1.)
    trim=s.get("pitchTrim",0.)
    requests.clear()
    center_pending=true
    flight_active=true

func preview(enable:bool,stand:Dictionary={})->void:
    if preview_active!=enable or (enable and state.get("id","")!=stand.get("id","")):
        clear_held()
        requests.clear()
        look=Vector2.ZERO
    preview_active=enable
    hotas.preview_only=enable
    hotas.active=enable or flight_active
    if enable:state=stand

func stand_input(event:InputEvent)->bool:
    if not preview_active or hotas.suspended:return false
    if event is InputEventKey:
        return hotas.handle(event)
    if event is InputEventJoypadButton:
        if hotas.handle(event):return true
        if event.pressed and event.device==device:
            match event.button_index:
                JOY_BUTTON_DPAD_LEFT:button("flaps");return true
                JOY_BUTTON_DPAD_RIGHT:button("gear");return true
                JOY_BUTTON_LEFT_STICK:button("airbrake");return true
    return false

func order(key:String,value:float=1.) -> void:
    if requests.size()<24:
        requests.append([key,value,Time.get_ticks_usec()])

func button(key:String) -> void:
    if state.is_empty():return
    if preview_active and key not in HARDWARE.STAND_ACTIONS:return
    var s:=state
    if key.begins_with("view_") and key.get_slice_count("_")==3:
        action.emit(key.get_slice("_",0)+"_"+key.get_slice("_",1),float(key.get_slice("_",2).to_int()))
        return
    if key.begins_with("mode") and key.length()==5:
        var mode:=int(key.right(1))
        if mode==5 and not s.id in ["MiG-29A","J-10A"]:
            action.emit("denied",1.)
            return
        order("mode",mode)
        return
    match key:
        "gear_up":order("gear",0.)
        "gear_down":order("gear",1.)
        "flaps_up":order("flaps",0.)
        "flaps_mid":order("flaps",.5)
        "flaps_down":order("flaps",1.)
        "idle1","idle2":
            if s.engines.size()==1:
                if key=="idle1":throttle=0.
            else:
                if key=="idle1":idle_left=true
                else:idle_right=true
                if idle_left and idle_right:
                    throttle=0.
                    split=0.
                    idle_left=false
                    idle_right=false
                else:
                    split=1. if idle_left else -1.
                split_active=true
        "trim_l","trim_r":order("roll_trim",clampf(s.rollTrim+(.043 if key=="trim_r" else -.043),-1.,1.))
        "rudder_l","rudder_r":order("yaw_trim",clampf(s.yawTrim+(.047 if key=="rudder_r" else -.047),-1.,1.))
        "afcs_off":order("level",0.)
        "vent_on","vent_off":order("vent",float(key=="vent_on"))
        "radar_off":order("radar",0.)
        "unlock":
            order("lock",0.)
        "mode_prev","mode_next":
            var next:=posmod(int(s.mode)-1+(1 if key=="mode_next" else -1),7)+1
            if next==5 and s.id not in ["MiG-29A","J-10A"]:next=6 if key=="mode_next" else 4
            button("mode%d"%next)
        "camera0","camera1","camera2","camera3","camera4","camera5","camera6","camera7","camera8","camera9","camera10","camera11":action.emit("camera",int(key.substr(6)))
        "cursor":
            cursor_visible=not cursor_visible
            Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if cursor_visible else Input.MOUSE_MODE_HIDDEN
        "mouse_stick":
            mouse_steer=not mouse_steer
            mouse_stick=Vector2.ZERO
        "gear": order("gear",float(not s.gearDown))
        "flaps","flaps_less","flaps_more":
            var previous:float=s.flaps
            for command in requests:
                if command[0]=="flaps":previous=command[1]
            if key=="flaps_less":order("flaps",.5 if previous>.5 else 0.)
            elif key=="flaps_more":order("flaps",.5 if previous<.5 else 1.)
            else:order("flaps",.5 if previous<.2 else 1. if previous<.9 else 0.)
        "airbrake": order("airbrake",float(not s.airbrake))
        "nav_lights":order(key,float(not s.get("navigationLights",true)))
        "taxi_lights":order(key,float(not s.get("taxiLights",false)))
        "landing_lights":order(key,float(not s.get("landingLights",true)))
        "panel_lights":order(key,float(not s.get("backlight",true)))
        "wipers":
            var speed:=int(s.get("windscreen",{}).get("wipers",-1))
            if speed<0:action.emit("denied",1.)
            else:order(key,float((speed+1)%3))
        "window_heat":
            var windshield:Dictionary=s.get("windscreen",{})
            if windshield.get("heatable",false):order(key,float(not windshield.get("heat",false)))
            else:action.emit("denied",1.)
        "parking": order("parking",float(not s.parking))
        "canopy": order("canopy",float(s.get("canopy",0.)<.5))
        "power": order("power",float(not s.battery))
        "start":
            throttle=0.
            split=0.
            idle_left=false
            idle_right=false
            hotas.active_inputs.erase("throttle")
            order("start")
        "stop":order("start",0.)
        "engine1","engine2":
            var side:=OPERATIONS.engine_group(key,s.engines.size())
            var running:=side.any(func(i):return s.engines[i].run)
            for i in side:order("engine%d"%(i+1),float(not running))
        "level": order("level",float(not s.level))
        "assist": order("assist",float(not s.assist))
        "augmentation":
            var path:Dictionary=s.get("controlPath",{})
            if path.get("switchable",false):order(key,float(not path.get("augmentation",true)))
            else:action.emit("denied",1.)
        "irst":order("irst",float(not s.get("irst",false)))
        "radar": order("radar",float(not s.radar))
        "arm": order("arm",float(not s.armed))
        "lock":
            # One authoritative request bit, including after a mode change,
            # extra seat or console command. Honour other taps this frame.
            var requested:=bool(s.get("combat",{}).get("requested",s.get("locked",false)))
            for pending in requests:
                if pending[0]=="lock":requested=pending[1]>.5
                elif pending[0]=="mode" and int(pending[1]) in [1,7]:requested=false
                elif pending[0]=="next_track":requested=true
            order("lock",float(not requested))
        "track":
            order("next_track")
        "store":order("next_type")
        "store_station":order("next_weapon")
        "default_weapon":order("default_weapon")
        "reset_roll":order("roll_trim",0.)
        "reset_yaw":order("yaw_trim",0.)
        "reset_pitch":
            trim=0.
            order("trim",trim)
        "trim_up","trim_down","trim_reset":
            trim=clampf(trim+(.047 if key=="trim_up" else -.047),-1.,1.) if key!="trim_reset" else 0.
            order("trim",trim)
            if key=="trim_reset":
                order("roll_trim",0.)
                order("yaw_trim",0.)
        "center":
            center_pending=true
            gyro_live=false
            action.emit("recenter",0.)
        "gyro":
            gyro=not gyro
            center_pending=true
            gyro_live=false
            notice.emit("倾斜操纵已启用" if gyro else "已切换至摇杆")
        "idle","dry","wet":
            throttle=0. if key=="idle" else .84 if key=="dry" else 1.
            split=0.
            idle_left=false
            idle_right=false
            _take_manual_levers()
        "eject_hold":
            if flight_active and not preview_active:hold_start=Time.get_ticks_msec()
        "eject":
            reset_escape_hold()
            order(key)
        "flare","chaff","home","waypoint","jettison","jettison_tanks","silence":order(key)
        "suppress1":order("extinguish",1.)
        "suppress2":order("extinguish",2.)
        _:action.emit(key,1.)

func _take_manual_levers()->void:
    for key in ["throttle","left_lever","right_lever"]:
        hotas.active_inputs.erase(key)
        hotas.normalized.erase(key)
    split=0.
    split_active=true
    idle_left=false
    idle_right=false

func key_event(e:InputEventKey) -> bool:
    if HARDWARE.system_key(e):return hotas.handle(e)
    if e.pressed and not e.echo and e.keycode==KEY_P and not e.ctrl_pressed and not e.alt_pressed and not e.shift_pressed:
        action.emit("pause",1.)
        return true
    return hotas.handle(e)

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
        if head_drag or down("pan_head"):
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
    return hotas.down(key)

# Taps use the same detent as the hat. Holding adds smoothly metered
# travel after the tap window, independent of keyboard repeat settings.
func _trim_hold(dt:float)->void:
    for axis in 3:
        var pair:Array=TRIM_PAIRS[axis]
        var sign_:=int(down(pair[1]))-int(down(pair[0]))
        if sign_!=trim_direction[axis] or not sign_:
            trim_duration[axis]=0.
            trim_direction[axis]=sign_
        if sign_==0:continue
        var before:=float(trim_duration[axis])
        trim_duration[axis]+=dt
        var active:=maxf(0.,trim_duration[axis]-.31)-maxf(0.,before-.31)
        if active<=0.:continue
        var prior:float=trim if axis==1 else state.get("rollTrim" if axis==0 else "yawTrim",0.)
        var next:=clampf(prior+sign_*float(pair[3])*active*8.,-1.,1.)
        if axis==1:trim=next
        if next!=prior:order(pair[2],next)

func sample(dt:float) -> Dictionary:
    _trim_hold(dt)
    var x:=float(down("right"))-float(down("left"))
    var y:=float(down("pitch_up"))-float(down("pitch_down"))
    var z:=float(down("yaw_r"))-float(down("yaw_l"))+yaw_touch
    var thrust:=float(down("increase"))-float(down("decrease"))
    var brake:=float(down("brake") or brake_touch)
    var trigger:=down("trigger") or trigger_touch
    var hardware:=hotas.normalized
    look+=Vector2(float(down("look_right"))-float(down("look_left")),
                  float(down("look_down"))-float(down("look_up")))*dt*420.
    if down("zoom_in") or down("zoom_out"):
        action.emit("zoom",(float(down("zoom_out"))-float(down("zoom_in")))*dt*6.)
    if absf(float(hardware.get("look_x",0.)))+absf(float(hardware.get("look_y",0.)))>.014:
        look+=Vector2(hardware.get("look_x",0.),hardware.get("look_y",0.))*dt*790.
    if hardware.has("zoom") and absf(float(hardware.zoom)-last_zoom)>.004:
        last_zoom=hardware.zoom
        action.emit("zoom_axis",last_zoom)
    var cursor:=Vector2(hardware.get("cursor_x",0.),hardware.get("cursor_y",0.))
    if cursor.length()>.014:
        aim=(aim+cursor*dt*.719).clamp(Vector2(-1,-1),Vector2.ONE)
        order("cursor_x",aim.x)
        order("cursor_y",aim.y)
    var keys_pressed:=absf(x)+absf(y)+absf(z-yaw_touch)>.004
    if keys_pressed:pad_owned=false
    var smoothing:bool=state.get("assist",true)
    if smoothing:
        var increase:=1.-exp(-dt*6.2)
        var recover:=1.-exp(-dt*12.6)
        roll=lerpf(roll,x,increase if x!=0. else recover)
        pitch=lerpf(pitch,y,1.-exp(-dt*5.1) if y!=0. else recover)
        yaw=lerpf(yaw,clampf(z,-1.,1.),1.-exp(-dt*7.2) if z!=0. else recover)
    else:
        roll=x
        pitch=y
        yaw=clampf(z,-1.,1.)
    var stick:=Vector2(roll,pitch)
    var pedals:=yaw
    if device>=0:
        var analog:=Vector2(_curve(Input.get_joy_axis(device,JOY_AXIS_LEFT_X)),
                            _curve(Input.get_joy_axis(device,JOY_AXIS_LEFT_Y)))
        if analog.length()>.01:
            stick=analog
            pad_owned=true
        if Input.is_joy_button_pressed(device,JOY_BUTTON_LEFT_SHOULDER) or Input.is_joy_button_pressed(device,JOY_BUTTON_RIGHT_SHOULDER):
            pad_owned=true
        var left:=float(Input.is_joy_button_pressed(device,JOY_BUTTON_LEFT_SHOULDER))
        var right:=float(Input.is_joy_button_pressed(device,JOY_BUTTON_RIGHT_SHOULDER))
        pedals=clampf(pedals+right-left,-1.,1.)
        var hat:=float(Input.is_joy_button_pressed(device,JOY_BUTTON_DPAD_UP))-float(Input.is_joy_button_pressed(device,JOY_BUTTON_DPAD_DOWN))
        thrust+=hat
        trigger=trigger or Input.get_joy_axis(device,JOY_AXIS_TRIGGER_RIGHT)>.38
        brake=maxf(brake,Input.get_joy_axis(device,JOY_AXIS_TRIGGER_LEFT))
        look+=Vector2(_curve(Input.get_joy_axis(device,JOY_AXIS_RIGHT_X)),
                      _curve(Input.get_joy_axis(device,JOY_AXIS_RIGHT_Y)))*dt*680.
    if hardware.has("roll") and absf(x)<.001:stick.x=hardware.roll
    if hardware.has("pitch") and absf(y)<.001:stick.y=hardware.pitch
    if hardware.has("yaw") and absf(z)<.001:pedals=hardware.yaw
    if hardware.has("brake"):brake=maxf(brake,hardware.brake)
    if absf(thrust)>.0001:_take_manual_levers()
    if hardware.has("throttle"):
        throttle=hardware.throttle
        split=0.
        split_active=true
        idle_left=false
        idle_right=false
    elif hardware.has("left_lever") or hardware.has("right_lever"):
        var left:=float(hardware.get("left_lever",throttle*(1.-maxf(split,.0))))
        var right:=float(hardware.get("right_lever",throttle*(1.-maxf(-split,.0))))
        throttle=maxf(left,right)
        split=(right-left)/maxf(.0001,throttle)
        split_active=true
    if mouse_steer and mouse_stick.length()>.01:stick=mouse_stick
    if touching:stick=touch_stick
    if vertical_flip:stick.y=-stick.y
    throttle=clampf(throttle+thrust*.37*dt,0.,1.)
    var axes:={"throttle":throttle,"yaw":pedals,"brake":brake,"trigger":trigger,"center":center_pending}
    axes["runup"]=down("runup")
    axes["overrule"]=down("overrule")
    axes["cannon"]=down("cannon") or (trigger_touch and int(state.get("weapon",0))==1)
    axes["brake_left"]=hardware.get("brake_left",0.)
    axes["brake_right"]=hardware.get("brake_right",0.)
    if split_active:axes["split"]=split
    var stick_detected:bool=hardware.has("pitch") or hardware.has("roll") or hardware.has("yaw")
    var inertial:bool=gyro and not touching and not stick_detected and _sensor(dt)
    if touching or absf(yaw_touch)>.01:axis_source=4
    elif inertial:axis_source=5
    elif stick_detected and (not keys_pressed or Vector2(hardware.get("roll",0.),hardware.get("pitch",0.)).length()>.025):axis_source=2
    elif pad_owned:axis_source=3
    elif mouse_steer:axis_source=1
    elif keys_pressed or not mobile:axis_source=0
    axes["source"]=axis_source
    if inertial:
        axes["pose"]=[sense.x,-sense.y if vertical_flip else sense.y]
        if absf(stick.x)>.01:axes["roll"]=stick.x
        if absf(stick.y)>.01:axes["pitch"]=stick.y
    else:
        axes["roll"]=stick.x
        axes["pitch"]=stick.y
    desired=Vector3(stick.x,stick.y,pedals)
    center_pending=false
    return axes

func stamp_buttons(first:float,last:float,earliest_usec:int,latest_usec:int)->void:
    # Keep wall time local. Store a simulation tick just once, including
    # when slow motion or a recording deadline defers this input.
    for row in requests:
        if row.size()!=3:continue
        var portion:=clampf(float(int(row[2])-earliest_usec)/float(maxi(1,latest_usec-earliest_usec)),0.,1.)
        row.append(lerpf(first,last,portion))

func drain(tick:int=-1,count:int=1) -> Array:
    # Stand and network messages retain the two-field format. A local
    # frame gives both paths the same time, measured from its first tick.
    var events:=[]
    var pending:=[]
    var last_press:=tick-1
    for row in requests:
        var at:=maxf(tick,float(row[3])) if tick>=0 and row.size()>3 else float(tick)
        if row[0]=="eject":
            # The handle accepts one distinct press per simulated tick.
            at=maxf(at,last_press+1)
            last_press=floori(at)
        if at>=tick+count:
            pending.append(row)
            continue
        var command:=[row[0],row[1]]
        if tick>=0:command.append((at-tick)/count)
        events.append(command)
    requests=pending
    return events

static func recorded_axes(previous:Dictionary,current:Dictionary,index:int,steps:int)->Dictionary:
    var ramp:=steps>1 and not previous.is_empty() and current!=previous
    if index>0 and not ramp and not current.has("pose"):return {}
    var result:={"axes":current}
    if index>0 and current.get("center",false):
        result.axes=current.duplicate()
        result.axes.center=false
    if ramp:
        result.prevAxes=previous
        result.axisTicks=[index,steps]
    return result
