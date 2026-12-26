# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const DRIVER=preload("res://input.gd")
const CAMERA=preload("res://camera.gd")
const WINDOW=Color("10151deb")
const MODES:=["导航","搜索","垂扫","轴向","头瞄","导引","对地"]
const WEAPON:=["空","机炮","AIM-9L","AIM-9M","R-60","R-73","AIM-7","R-27","训练吊舱","练习弹"]
const STAGES:=["停止","起动","点火","运行","减速","故障"]
const REASON:=["","检查电源","油门未在慢车","供油中断","发动机损伤","启动超时","等待启动机"]
const BRIEF:=["","接通电源启动发动机，起飞后收轮","解除驻车，起飞并收轮","进近着陆并减速脱离",
    "保持编队","完成空中拦截","到达训练区并命中标志","控制受损飞机返航","完成双机对抗"]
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
var axes:=false
var on_glass:=false
var network:=false
var controls_owned:=true
var objective:=0
var pause_sheet:Control
var all_touches:Dictionary={}
var pad_center:=Vector2.ZERO
var lever_rect:=Rect2()
var last_msg:=""
var timeout:=.0
var overlay_id:=0
var material_shade:ShaderMaterial
var blackout:ColorRect
var cockpit_refresh:=0.
var strip:=preload("res://flight_strip.gd").new()

func open(driver:DRIVER,config:Dictionary,prefs:Dictionary,cam:CAMERA,remote:bool)->void:
    input=driver
    settings=prefs
    network=remote
    mission=config
    camera=cam
    theme=C.theme()
    axes=settings.axes
    on_glass=settings.touch or OS.has_feature("mobile")
    clean=not bool(settings.touch)
    add_child(strip)
    strip.mouse_filter=Control.MOUSE_FILTER_IGNORE
    strip.visible=false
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
        ["view","camera_next","切换视角    F1 – F5"],["map","map","地图    F10"]]
    for i in controls.size():
        var values:Array=controls[i]
        var btn:=C.button(above,"",right-(i+1)*55.,top,50.,47.,_dispatch.bind(values[1]),"dark",values[0])
        btn.tooltip_text=values[2]
        btn.focus_mode=Control.FOCUS_NONE
    if on_glass:
        for i in 7:
            var b:=C.button(above,"%d  %s"%[i+1,MODES[i]],size.x*.5-333.+i*96.,size.y-68.,94.,55.,
                input.order.bind("mode",i+1),"dark","",17)
            b.focus_mode=Control.FOCUS_NONE
            nav.append(b)
        for r in [["gear","起落架"],["flaps","襟翼"],["parking","驻车"],["brake","轮刹"],["center","回中"]]:
            var index:=["gear","flaps","parking","brake","center"].find(r[0])
            var btn:=C.button(above,r[1],148.,size.y-330.+index*58.,104.,51.,_dispatch.bind(r[0]),"dark","",19)
            btn.focus_mode=Control.FOCUS_NONE
        var fire:=C.button(above,"发射",size.x-339.,size.y-325.,92.,67.,Callable(),"danger","",18)
        fire.button_down.connect(func():input.trigger_touch=true)
        fire.button_up.connect(func():input.trigger_touch=false)
        fire.focus_mode=Control.FOCUS_NONE
    panel=Control.new()
    C.place(above,panel,size.x-428.,83.,404.,762.)
    _build_panel()
    panel.visible=panel_open
    above.visible=not clean or panel_open
    queue_redraw()

func _build_panel()->void:
    C.divider(panel,0.,0.,404.,756.,Color("15171bf6"))
    C.label(panel,"控制面板",22,15,271,39,23,C.INK,1)
    C.button(panel,"",340.,8.,53.,48.,_dispatch.bind("panel"),"ghost","close").focus_mode=Control.FOCUS_NONE
    C.divider(panel,0,64,404,1)
    C.label(panel,"主模式",22,72,330,31,15,C.MUTED)
    for i in 7:
        var item:=C.button(panel,"%d  %s"%[i+1,MODES[i]],19.+(i%4)*92.,109.+(i/4)*49.,90.,47.,
            input.order.bind("mode",i+1),"default","",16)
        item.focus_mode=Control.FOCUS_NONE
        nav.append(item)
    _key_button("回中","center",295.,158.,90.,47.)
    var sections:=[
        ["动力与地面", [["电源","power"],["启动","start"],["停车","stop"],
            ["左发","engine1"],["右发","engine2"],["座舱盖","canopy"],
            ["驻车","parking"],["起落架","gear"],["襟翼","flaps"]]],
        ["飞行与航电", [["键鼠辅助","assist"],["平飞","level"],["减速板","airbrake"],
            ["雷达","radar"],["航迹","track"],["锁定","lock"],
            ["挂载","store"],["总保险","arm"],["热焰弹","flare"],
            ["导航点","waypoint"],["返航","home"],["箔条","chaff"]]]]
    var y:=219.
    for group in sections:
        C.label(panel,group[0],22,y,320,29,15,C.MUTED)
        y+=35.
        for i in group[1].size():
            var item:Array=group[1][i]
            _key_button(item[0],item[1],19.+123.*(i%3),y+49.*(i/3),121.,47.)
        y+=49.*ceilf(group[1].size()/3.)+11.
    _key_button("陀螺仪","gyro",19.,y,121.,51.)
    _key_button("抛挂","jettison",142.,y,121.,51.)
    var fire:=_key_button("按住发射","fire",265.,y,121.,51.,"danger")
    fire.button_down.connect(func():input.trigger_touch=true)
    fire.button_up.connect(func():input.trigger_touch=false)

func set_aids(enabled:bool)->void:
    clean=not enabled
    if not enabled:
        set_panel(false)
        all_touches.clear()
        input.clear_held()
    above.visible=enabled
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
    if pause_sheet!=null:
        remove_child(pause_sheet)
        pause_sheet.queue_free()
        pause_sheet=null
    if not paused:return
    pause_sheet=Control.new()
    C.full(self,pause_sheet)
    pause_sheet.mouse_filter=Control.MOUSE_FILTER_STOP
    C.divider(pause_sheet,0,0,size.x,size.y,Color("040609aa"))
    var x:=size.x*.5-250.
    var y:=size.y*.5-217.
    C.divider(pause_sheet,x,y,500.,434.,C.PANEL)
    C.label(pause_sheet,"飞行暂停" if not network else "联机菜单",x+32,y+21,385,48,30,C.INK,1)
    C.label(pause_sheet,("房间仍在运行" if network else "模拟时间已冻结")+"   /   "+str(state.get("id","")),
        x+33,y+78,430,34,17,C.MUTED)
    C.button(pause_sheet,"外设与按键",x+288.,y+71.,180.,48.,command.emit.bind("configure_inputs",1.),"ghost","settings--adjust",16)
    var names:=["继续飞行","重新开始","操纵指南","返回主菜单"]
    for i in names.size():
        var b:=C.button(pause_sheet,names[i],x,y+154.+70.*i,500.,68.,
            command.emit.bind(["pause","restart","help","exit"][i],1.),
            "primary" if i==0 else "default",["play--filled","renew","keyboard","arrow--left"][i],20)
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        if i==1 and network:b.disabled=true
        if i==0:b.grab_focus()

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
    last_msg=message
    timeout=seconds

func sync(packet:Dictionary,dt:float) -> void:
    state=packet.state
    p=packet.own
    strip.visible=(int(settings.get("view_strip",0)) & (1<<camera.view))!=0 and int(p.end)!=6 and not paused
    if strip.visible:
        strip.position=Vector2(0.,size.y-(147. if on_glass and not clean else 70.))
        strip.size=Vector2(size.x,70.)
        strip.assign(state,p,camera.view,mission.hour,int(settings.get("units",0)))
    objective=int(packet.objective)
    controls_owned=packet.get("controlled",true)
    var g:bool=(camera.inside() or settings.get("all_vision",false)) and (state.blackout>.005 or state.redout>.005)
    blackout.visible=g
    if g:
        material_shade.set_shader_parameter("black",float(state.blackout))
        material_shade.set_shader_parameter("red",float(state.redout))
    timeout=maxf(0.,timeout-dt)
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
            "engine1":state.engines[0].run,"engine2":state.engines.size()>1 and state.engines[1].run}
        for key in active:
            var btn:Button=buttons[key]
            var flag:=int(active[key])
            if btn.get_meta("phase",-1)!=flag:
                btn.set_meta("phase",flag)
                C.skin(btn,"active" if flag==1 else "default")
        buttons.engine2.disabled=state.engines.size()<2
    queue_redraw()

func _text(t:String,at:Vector2,px:=16,color:=C.INK,weight:=2,align:=0) -> void:
    var font:=C.font(weight)
    var width:=font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    draw_string(font,at-Vector2(width*.5*align,0.),t,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _line(a:Vector2,b:Vector2,c:Color,w:=1.)->void:draw_line(a,b,c,w,true)

func _gauge(v:Vector2)->void:
    var frame:=Rect2(v,Vector2(231.,176.))
    draw_rect(frame,WINDOW)
    draw_rect(Rect2(v,Vector2(3.,176.)),C.PALE)
    _text("操纵轴",v+Vector2(16,26),16,C.INK,1)
    draw_circle(v+Vector2(99.,21.),4.,C.PALE)
    _text("输入",v+Vector2(108.,26.),14,C.MUTED,0)
    draw_arc(v+Vector2(161.,21.),4.,0.,TAU,16,C.INK,1.3,true)
    _text("舵面",v+Vector2(171.,26.),14,C.MUTED,0)
    var center_:=v+Vector2(73.,97.)
    draw_rect(Rect2(center_-Vector2(50.,50.),Vector2(100.,100.)),Color("3c4655"),false,1.)
    for i in 5:
        var f:=(i-2)*25.
        _line(center_+Vector2(f,-4),center_+Vector2(f,4),C.MUTED)
        _line(center_+Vector2(-4,f),center_+Vector2(4,f),C.MUTED)
    _line(center_+Vector2(-50.,0),center_+Vector2(50.,0),C.RULE)
    _line(center_+Vector2(0,-50.),center_+Vector2(0,50.),C.RULE)
    var commanded:=Vector2(state.axes[0],state.axes[1])*49.
    var position_:=Vector2(p.surfaces[1],p.surfaces[2])*49.
    draw_circle(center_+commanded,4.1,C.PALE)
    draw_arc(center_+position_,7.,0,TAU,28,C.INK,1.6,true)
    _line(center_+Vector2(-50,62),center_+Vector2(50,62),C.RULE,3.)
    var rudder:=center_+Vector2(49.*p.surfaces[3],62)
    _line(rudder-Vector2(0,5),rudder+Vector2(0,5),C.INK,2.)
    draw_circle(center_+Vector2(49.*state.axes[2],62.),3.2,C.PALE)
    _text("THR",v+Vector2(155.,63.),14,C.MUTED)
    _text("%3d%%"%roundi(state.throttle*100.),v+Vector2(145.,87.),18,C.INK)
    _text("BRK",v+Vector2(155.,122.),14,C.MUTED)
    _text("%3d%%"%roundi(state.brake*100.),v+Vector2(145.,146.),18,C.INK)
    for i in 2:
        var level:float=state.throttle if i==0 else state.brake
        var at:=v+Vector2(147.,97.+57.*i)
        draw_rect(Rect2(at,Vector2(60.,4.)),C.RULE)
        draw_rect(Rect2(at,Vector2(level*60.,4.)),C.PALE if i==0 else C.WARN)

func _touch_controls()->void:
    draw_rect(lever_rect,WINDOW)
    var y:=lever_rect.end.y-lever_rect.size.y*input.throttle
    _line(Vector2(77.,lever_rect.position.y+6),Vector2(77.,lever_rect.end.y-5.),C.RULE,6.)
    _line(Vector2(77.,lever_rect.end.y-6),Vector2(77.,y),C.BLUE,6.)
    _line(Vector2(38.,lerpf(lever_rect.end.y,lever_rect.position.y,.84)),
        Vector2(118.,lerpf(lever_rect.end.y,lever_rect.position.y,.84)),C.WARN,2.)
    draw_rect(Rect2(42.,y-8.,72.,16.),C.PALE)
    _text("THR %02d"%roundi(input.throttle*100.),Vector2(37.,lever_rect.position.y-12),18)
    draw_circle(pad_center,116.,Color("11191e70"))
    draw_arc(pad_center,116.,0.,TAU,64,Color("f4f4f488"),2.,true)
    var stick:=input.touch_stick if input.touching else Vector2(state.axes[0],state.axes[1])
    draw_circle(pad_center+stick*107.,32.,Color("0f62fe99"))
    draw_arc(pad_center+stick*107.,31.,0.,TAU,32,Color("ffffffac"),2.,true)
    _line(pad_center+Vector2(-153.,140.),pad_center+Vector2(153.,140.),WINDOW,28.)
    draw_circle(pad_center+Vector2(input.yaw_touch*138.,140.),16.,C.PALE)

func _avionics() -> void:
    var s:=state
    var amber:bool=not s.powered or s.stalls or s.overload or s.lowFuel
    var y:=28.
    var rows:=[]
    if s.wow and not s.powered:rows.append(["冷舱    Home 自动启动",C.WARN])
    elif s.wow and s.parking:rows.append(["驻车制动    H 释放",C.WARN])
    var i:=0
    for motor in s.engines:
        i+=1
        if motor.fire>.017:
            rows.append(["%d  发动机火警    Ctrl + %d"%[i,i],C.DANGER])
        if int(motor.stage) in [1,2,4,5] or int(motor.inhibit)!=0:
            var stage:String=STAGES[int(motor.stage)]
            var blocked:String=REASON[int(motor.inhibit)]
            rows.append(["%d  %s   N2 %d%%   %s"%[i,stage,motor.n2,blocked],C.WARN if blocked else C.INK])
    if not s.wow and p.gear>.03:
        rows.append(["起落架   %d%%"%roundi(p.gear*100),C.INK])
    if s.stalls:rows.append(["失速警告",C.DANGER])
    if s.lowFuel:rows.append(["剩余燃油偏低",C.WARN])
    if s.overload:rows.append(["过载警告",C.DANGER])
    if s.level:rows.append(["保持平飞",C.PALE])
    if network:rows.append(["联机  /  已接管" if controls_owned else "联机  /  观察",C.GOOD if controls_owned else C.PALE])
    if p.end!=0:
        rows=[[["","失去控制","入水","已弹射","超出地景","飞行计算异常","机体解体"][int(p.end)]+"    Esc 返回菜单",C.DANGER]]
    elif objective==1:rows.append(["训练目标已达成",C.GOOD])
    if not camera.inside() and not strip.visible:
        var left:=Vector2(26.,y)
        draw_rect(Rect2(left,Vector2(306,118)),WINDOW)
        _text("%s   /   %s"%[p.id,CAMERA.NAMES[camera.view]],left+Vector2(16,28),17,C.INK,2)
        _text("IAS  %4d km/h    %+.1f G"%[s.cas*3.6,s.nz],left+Vector2(16,55),17)
        _text("ALT  %4d m    M %.2f"%[s.altitude,s.mach],left+Vector2(16,80),17)
        _text("HDG  %03d°     %s   %s"%[s.heading,MODES[int(s.mode)-1],WEAPON[int(s.weapon)]],left+Vector2(16,104),16,C.PALE)
        y+=127.
    for row in rows:
        var width:=C.font(0).get_string_size(row[0],HORIZONTAL_ALIGNMENT_LEFT,-1,17).x+43.
        draw_rect(Rect2(26,y,width,39.),WINDOW)
        draw_rect(Rect2(26,y,3.,39.),row[1])
        _text(row[0],Vector2(43.,y+26.),17,row[1],0)
        y+=43.
    if timeout>.01 and not last_msg.is_empty():
        var w:=C.font(0).get_string_size(last_msg,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+43.
        draw_rect(Rect2(size.x*.5-w*.5,23.,w,45.),WINDOW)
        _text(last_msg,Vector2(size.x*.5,53.),18,C.WARN if amber else C.INK,0,1)
    if (not camera.inside() or panel_open or on_glass) and not strip.visible:
        var mode:String=MODES[int(s.mode)-1]
        var text:="%s    /    %s   %s"%[mode,WEAPON[int(s.weapon)],"ARM" if s.armed else "SAFE"]
        var d:=Vector2(size.x-291.,size.y-61.) if not panel_open else Vector2(size.x-709.,size.y-61.)
        if not on_glass:
            draw_rect(Rect2(d,Vector2(265.,38.)),WINDOW)
            _text(text,d+Vector2(16.,26.),16,C.WARN if s.armed else C.INK)

func _draw()->void:
    if state.is_empty():return
    if int(p.end)==6:return
    if axes and (not on_glass or clean):_gauge(Vector2(25.,size.y-(275. if strip.visible else 202.)))
    if clean:return
    if on_glass and not panel_open:_touch_controls()
    _avionics()
