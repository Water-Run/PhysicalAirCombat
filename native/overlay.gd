# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const DRIVER=preload("res://input.gd")
const OPERATIONS=preload("res://operations.gd")
const CAMERA=preload("res://camera.gd")
const MODES:=["导航","搜索","垂扫","轴向","头瞄","导引","对地"]
const BRIEF:=["","接通电源启动发动机，起飞后收轮","解除驻车，起飞并收轮","进近着陆并减速脱离",
    "保持编队","完成空中拦截","到达训练区并命中标志","控制受损飞机返航","完成双机对抗"]

static func briefing(scenario:int)->String:
    var message:=preload("res://mission_types.gd").notice(scenario)
    if not message.is_empty():return message
    return BRIEF[scenario] if scenario>=0 and scenario<BRIEF.size() else ""

signal command(name:String,value:float)
var input:DRIVER
var state:Dictionary={}
var p:Dictionary={}
var mission:Dictionary={}
var settings:Dictionary={}
var buttons:Dictionary={}
var nav:Array=[]
var camera:CAMERA
var above:Control
var panel:Control
var map:Control
var panel_open:=false
var paused:=false
var clean:=true
var on_glass:=false
var network:=false
var controls_owned:=true
var objective:=0
const PAUSE_VIEW=preload("res://pause_sheet.gd")
var pause_sheet:PAUSE_VIEW
var scene:Node
var aids:=preload("res://awareness.gd").new()
var history:=preload("res://flight_history.gd").new()
var interest:=0
var all_touches:Dictionary={}
var pad_center:=Vector2.ZERO
var lever_rect:=Rect2()
var overlay_id:=0
var material_shade:ShaderMaterial
var blackout:ColorRect
var cockpit_refresh:=0.
var apps:=preload("res://flight_apps.gd").new()
var strip:=preload("res://flight_strip.gd").new()

func open(driver:DRIVER,config:Dictionary,prefs:Dictionary,cam:CAMERA,remote:bool)->void:
    input=driver
    settings=prefs
    network=remote
    mission=config
    camera=cam
    theme=C.theme()
    on_glass=settings.touch or OS.has_feature("mobile")
    clean=not bool(settings.touch)
    C.full(self,aids)
    C.full(self,apps)
    apps.setup(self)
    material_shade=ShaderMaterial.new()
    material_shade.shader=preload("res://shaders/vision.gdshader")
    blackout=ColorRect.new()
    C.full(self,blackout)
    blackout.material=material_shade
    blackout.visible=false
    resized.connect(layout)
    layout()

func _dispatch(label:String) -> void:
    if label in ["pause","panel","camera_next","map","recenter"]:
        command.emit(label,1.)
    elif label=="brake":
        input.brake_touch=not input.brake_touch
    elif label=="fire":
        return
    else:
        input.button(label)

## Panel wording for controls that send no simulator command of their own.
const PANEL_ONLY:={"stop":"停车","brake":"轮刹","trim_down":"低头配平","trim_up":"抬头配平","reset_pitch":"配平回中"}
static func _caption(key:String)->String:
    return PANEL_ONLY.get(key,"") if PANEL_ONLY.has(key) else OPERATIONS.short(key)

func _key_button(text_:String,key:String,x:float,y:float,w:float,h:float,kind:="default") -> Button:
    var item:=C.button(panel,text_,x,y,w,h,_dispatch.bind(key),kind,"",17)
    buttons[key]=item
    item.focus_mode=Control.FOCUS_NONE
    return item

func layout()->void:
    if not is_node_ready() or input==null:return
    if above!=null:
        remove_child(above)
        above.queue_free()
    buttons.clear()
    nav.clear()
    above=Control.new()
    C.full(self,above)
    pad_center=Vector2(size.x-191.,size.y-179.)
    lever_rect=Rect2(34.,size.y-332.,88.,280.)
    var right:=size.x-26.
    var top:=23.
    var controls:=[["pause","pause","暂停    Esc"],["settings--adjust","panel","控制面板    \\"],
        ["view","camera_next","切换视角    F1 – F12"],["map","map","地图    Ctrl+M"]]
    for i in controls.size():
        var values:Array=controls[i]
        var btn:=C.button(above,"",right-(i+1)*55.,top,50.,47.,_dispatch.bind(values[1]),"dark",values[0])
        btn.add_to_group("flight_overlay_panels")
        btn.tooltip_text=values[2]
        btn.focus_mode=Control.FOCUS_NONE
    if on_glass:
        for i in 7:
            var b:=C.button(above,"%d  %s"%[i+1,MODES[i]],size.x*.5-333.+i*96.,size.y-68.,94.,55.,
                input.order.bind("mode",i+1),"dark","",17)
            b.focus_mode=Control.FOCUS_NONE
            nav.append(b)
        var quick:=["gear","flaps","parking","brake","center"]
        for index in quick.size():
            var btn:=C.button(above,_caption(quick[index]),148.,size.y-330.+index*58.,104.,51.,_dispatch.bind(quick[index]),"dark","",19)
            btn.focus_mode=Control.FOCUS_NONE
        var fire:=C.button(above,"发射",size.x-339.,size.y-325.,92.,67.,Callable(),"danger","",18)
        fire.button_down.connect(func():input.trigger_touch=true)
        fire.button_up.connect(func():input.trigger_touch=false)
        fire.focus_mode=Control.FOCUS_NONE
    panel=Control.new()
    C.place(above,panel,size.x-428.,83.,404.,724.)
    panel.scale=Vector2.ONE*clampf((size.y-96.)/panel.size.y,.5,1.)
    panel.position.x=size.x-24.-panel.size.x*panel.scale.x
    panel.add_to_group("flight_overlay_panels")
    _build_panel()
    panel.visible=panel_open
    above.visible=not clean or panel_open
    queue_redraw()

func _build_panel()->void:
    C.divider(panel,0.,0.,404.,panel.size.y,C.FLOATING)
    C.label(panel,"控制面板",22,15,271,39,23,C.INK,1)
    C.button(panel,"",340.,8.,53.,48.,_dispatch.bind("panel"),"ghost","close").focus_mode=Control.FOCUS_NONE
    C.divider(panel,0,64,404,1)
    if mission.get("aircraft","")=="B737-800":
        _airliner_controls()
        return
    C.label(panel,"主模式",22,72,330,31,15,C.MUTED)
    for i in 7:
        var item:=C.button(panel,"%d  %s"%[i+1,MODES[i]],19.+(i%4)*92.,109.+(i/4)*49.,90.,47.,
            input.order.bind("mode",i+1),"default","",16)
        item.focus_mode=Control.FOCUS_NONE
        nav.append(item)
    _key_button(_caption("center"),"center",295.,158.,90.,47.)
    _key_button("弹射 ×3","eject",213.,11.,112.,45.,"danger").tooltip_text="按住 Ctrl 连按三次 E，或按住 J 三秒"
    var sections:=[
        ["动力与地面",["power","start","stop","engine1","engine2","canopy","parking","gear","flaps"]],
        ["飞行与航电",["assist","level","airbrake","radar","track","lock","store","arm","flare","waypoint","home","chaff"]]]
    var y:=219.
    for group in sections:
        C.label(panel,group[0],22,y,320,29,15,C.MUTED)
        y+=35.
        for i in group[1].size():
            var key:String=group[1][i]
            _key_button(_caption(key),key,19.+123.*(i%3),y+49.*(i/3),121.,47.)
        y+=49.*ceilf(group[1].size()/3.)+11.
    var tanks:=DRIVER.HARDWARE.ACTIONS.has("jettison_tanks")
    var width:=92. if tanks else 123.
    _key_button("陀螺仪","gyro",19.,y,width-2.,51.)
    _key_button(_caption("jettison"),"jettison",19.+width,y,width-2.,51.).tooltip_text="抛弃全部外挂"
    if tanks:
        var drop:=_key_button(_caption("jettison_tanks"),"jettison_tanks",19.+width*2.,y,width-2.,51.)
        drop.add_theme_font_size_override("font_size",15)
        drop.tooltip_text="只抛副油箱，保留其他外挂"
    var fire:=_key_button("按住发射","fire",19.+width*(3 if tanks else 2),y,width-2.,51.,"danger")
    if tanks:fire.add_theme_font_size_override("font_size",15)
    fire.button_down.connect(func():input.trigger_touch=true)
    fire.button_up.connect(func():input.trigger_touch=false)

func _airliner_controls()->void:
    # Send the same switch positions used by the cockpit and replay.
    C.label(panel,"风挡雨刷",20,73,354,27,16,C.MUTED)
    for n in 3:
        var button:=C.button(panel,["关闭","慢速","快速"][n],19.+123.*n,106.,121.,45.,
            input.order.bind("wipers",n),"default","",17)
        button.focus_mode=Control.FOCUS_NONE
        button.name="Wiper"+str(n)
        buttons["wipe"+str(n)]=button
    C.label(panel,"水平安定面",20.,168.,195.,30.,16,C.MUTED)
    var value:=C.label(panel,"",195.,168.,185.,30.,17,C.PALE,2)
    value.name="StabilizerAngle"
    value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var groups:=[
        ["trim_down","reset_pitch","trim_up"],["power","start","stop"],["engine1","engine2","parking"],
        ["gear","flaps","airbrake"],["window_heat","taxi_lights","landing_lights"],
        ["panel_lights","nav_lights","center"],["assist","level","waypoint"]]
    C.label(panel,"动力与地面",20.,262.,360.,30.,16,C.MUTED)
    C.label(panel,"灯光与辅助",20.,462.,360.,30.,16,C.MUTED)
    for row in groups.size():
        var y:=204. if row==0 else 297.+(row-1)*49. if row<=3 else 497.+(row-4)*49.
        for col in 3:
            var key:String=groups[row][col]
            _key_button(_caption(key),key,19.+123.*col,y,121.,46.)
    C.divider(panel,19.,659.,366.,1.,C.RULE)
    C.label(panel,"转动配平轮可改变安定面安装角",19.,668.,366.,37.,14,C.MUTED)

func set_aids(enabled:bool)->void:
    clean=not enabled
    if not enabled:
        set_panel(false)
        all_touches.clear()
        input.clear_held()
    above.visible=enabled
    apps.assistance(enabled)
    queue_redraw()

func set_panel(enable:bool)->void:
    panel_open=enable
    above.visible=not clean or panel_open
    panel.visible=enable
    input.trigger_touch=false
    if enable:
        input.touching=false
        all_touches.clear()
    queue_redraw()

func pause(value:bool)->void:
    paused=value
    aids.visible=not paused
    apps.visible=not paused
    apps.cancel()
    apps.layout()
    if pause_sheet!=null:
        interest=pause_sheet.interest
        remove_child(pause_sheet)
        pause_sheet.queue_free()
        pause_sheet=null
    if not paused:return
    pause_sheet=PAUSE_VIEW.new()
    C.full(self,pause_sheet)
    pause_sheet.action.connect(command.emit)
    pause_sheet.history=history
    pause_sheet.interest=interest
    pause_sheet.open(map,mission,settings,network,scene)

func touch(e:InputEvent)->bool:
    if not on_glass or paused or clean or panel_open:return false
    if e is InputEventScreenTouch:
        if e.pressed:
            if lever_rect.grow(10.).has_point(e.position):
                all_touches[e.index]="power"
            elif pad_center.distance_to(e.position)<160.:
                all_touches[e.index]="stick"
            elif Rect2(size.x-381.,size.y-77.,338.,61.).has_point(e.position):
                all_touches[e.index]="rudder"
        elif all_touches.has(e.index):
            if all_touches[e.index]=="stick":
                input.touching=false
                input.touch_stick=Vector2.ZERO
            if all_touches[e.index]=="rudder":input.yaw_touch=0.
            all_touches.erase(e.index)
            return true
    if (e is InputEventScreenTouch or e is InputEventScreenDrag) and all_touches.has(e.index):
        match all_touches[e.index]:
            "power":input.throttle=clampf(1.-(e.position.y-lever_rect.position.y)/lever_rect.size.y,0.,1.)
            "stick":
                input.touching=true
                input.touch_stick=((e.position-pad_center)/119.).limit_length()
            "rudder":input.yaw_touch=clampf((e.position.x-pad_center.x)/142.,-1.,1.)
        return true
    return false

func announce(message:String,seconds:=3.) -> void:
    aids.announce(message,C.PALE,seconds)

func sync(packet:Dictionary,dt:float) -> void:
    history.record(packet)
    if not history.refused.is_empty():
        announce(OPERATIONS.refusal(history.refused))
        history.refused={}
    if is_instance_valid(scene):aids.sync(packet,scene,settings)
    state=packet.state
    p=packet.own
    if paused and pause_sheet!=null:pause_sheet.sync(packet)
    objective=int(packet.objective)
    controls_owned=packet.get("controlled",true)
    apps.sync()
    var g:bool=(camera.inside() or settings.get("all_vision",false)) and (state.blackout>.005 or state.redout>.005)
    blackout.visible=g
    if g:
        material_shade.set_shader_parameter("black",float(state.blackout))
        material_shade.set_shader_parameter("red",float(state.redout))
    cockpit_refresh-=dt
    if cockpit_refresh<=0. and (panel_open or on_glass):
        cockpit_refresh=.071
        for i in nav.size():
            var current:=int(state.mode)==i%7+1
            var key:=int(current)
            var b:Button=nav[i]
            if b.get_meta("phase",-1)!=key:
                b.set_meta("phase",key)
                C.skin(b,"active" if current else "dark" if b.get_parent()==above else "default")
            b.disabled=i%7==4 and state.id=="F-20"
        var active:={"radar":state.radar,"arm":state.armed,"gear":state.gearDown,"power":state.battery,
            "parking":state.parking,"canopy":p.canopy>.5,"level":state.level,"assist":state.get("assistActive",false),
            "flaps":state.flaps>.3,"airbrake":state.airbrake,"lock":state.locked,"gyro":input.gyro,
            "engine1":_side_running("engine1"),"engine2":_side_running("engine2")}
        if buttons.has("wipe0"):
            var screen:Dictionary=state.get("windscreen",{})
            var speed:=int(screen.get("wipers",-1))
            for n in 3:
                var code:="wipe"+str(n)
                active[code]=speed==n
                buttons[code].disabled=speed<0
            active.window_heat=screen.get("heat",false)
            active.landing_lights=state.get("landingLights",false)
            active.taxi_lights=state.get("taxiLights",false)
            active.panel_lights=state.get("backlight",false)
            active.nav_lights=p.get("lamps",false)
            panel.get_node("StabilizerAngle").text="%+.2f°"%rad_to_deg(float(p.get("tailIncidence",0.)))
        for key in active:
            if not buttons.has(key):continue
            var btn:Button=buttons[key]
            var flag:=int(active[key])
            if btn.get_meta("phase",-1)!=flag:
                btn.set_meta("phase",flag)
                C.skin(btn,"active" if flag==1 else "default")
        var id:=str(p.get("id",mission.get("aircraft","")))
        if buttons.engine1.get_meta("layout_id","")!=id:
            for i in 2:
                var item:Button=buttons["engine"+str(i+1)]
                var name_:=preload("res://aircraft_inventory.gd").switch_name(id,i)
                item.set_meta("layout_id",id)
                item.text=name_
                item.visible=not name_.is_empty()
                item.tooltip_text=name_
        buttons.engine2.disabled=state.engines.size()<2
    queue_redraw()

func _side_running(key:String)->bool:
    return OPERATIONS.engine_group(key,state.engines.size()).any(func(i):return state.engines[i].run)

func _text(t:String,at:Vector2,px:=16,color:=C.INK,weight:=2,align:=0) -> void:
    t=C.UI.text(t)
    var font:=C.font(weight)
    var width:=font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    draw_string(font,at-Vector2(width*.5*align,0.),t,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _line(a:Vector2,b:Vector2,c:Color,w:=1.)->void:draw_line(a,b,c,w,true)

func _touch_controls()->void:
    draw_rect(lever_rect,C.FLOATING)
    var y:=lever_rect.end.y-lever_rect.size.y*input.throttle
    _line(Vector2(77.,lever_rect.position.y+6),Vector2(77.,lever_rect.end.y-5.),C.RULE,6.)
    _line(Vector2(77.,lever_rect.end.y-6),Vector2(77.,y),C.BLUE,6.)
    _line(Vector2(38.,lerpf(lever_rect.end.y,lever_rect.position.y,.84)),
        Vector2(118.,lerpf(lever_rect.end.y,lever_rect.position.y,.84)),C.WARN,2.)
    draw_rect(Rect2(42.,y-8.,72.,16.),C.PALE)
    _text("THR %02d"%roundi(input.throttle*100.),Vector2(37.,lever_rect.position.y-12),18)
    draw_circle(pad_center,116.,Color(C.BASE,.59))
    draw_arc(pad_center,116.,0.,TAU,64,C.MUTED,2.,true)
    var stick:=input.touch_stick if input.touching else Vector2(state.axes[0],state.axes[1])
    draw_circle(pad_center+stick*107.,32.,Color(C.BLUE,.6))
    draw_arc(pad_center+stick*107.,31.,0.,TAU,32,C.INK,2.,true)
    _line(pad_center+Vector2(-153.,140.),pad_center+Vector2(153.,140.),C.FLOATING,28.)
    draw_circle(pad_center+Vector2(input.yaw_touch*138.,140.),16.,C.PALE)

func _hold_ring(fill:float)->void:
    var o:=size*.5
    var tint:=C.WARN
    draw_circle(o,48.,C.FLOATING)
    draw_arc(o,42.,0.,TAU,96,C.RULE,4.,true)
    draw_arc(o,42.,-PI*.5,-PI*.5+TAU*fill,96,tint,5.,true)
    draw_string(C.font(2),o+Vector2(-40,13),str(ceili(3.*(1.-fill))),HORIZONTAL_ALIGNMENT_CENTER,80.,35,C.INK)
    # A pilot, bucket seat and upward escape arrow, below the ring.
    var b:=o+Vector2(0.,76.)
    draw_circle(b,23.,C.FLOATING)
    draw_polyline(PackedVector2Array([b+Vector2(-14,-6),b+Vector2(-9,9),b+Vector2(6,9)]),C.INK,2.6,true)
    draw_circle(b+Vector2(-5,-6),3.,C.INK)
    draw_polyline(PackedVector2Array([b+Vector2(-5,-2),b+Vector2(-2,4),b+Vector2(7,4),b+Vector2(10,11)]),C.INK,2.4,true)
    draw_line(b+Vector2(8,0),b+Vector2(8,-14),tint,2.5,true)
    draw_polyline(PackedVector2Array([b+Vector2(3,-9),b+Vector2(8,-14),b+Vector2(13,-9)]),tint,2.3,true)

func _draw()->void:
    if state.is_empty():return
    if input.hold_fill>0. and not paused:_hold_ring(input.hold_fill)
    if int(p.end)==6:return
    if clean:return
    if on_glass and not panel_open:_touch_controls()
