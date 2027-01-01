# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
const TAPE=preload("res://flight_tape.gd")
const HISTORY=preload("res://flight_history.gd")
const C=preload("res://carbon.gd")
const SPEED:=[1./64.,.0625,.125,.25,.5,1.,2.,4.]
signal ask
signal closed
var tape:TAPE
var scene:Node
var playing:=true
var slider:HSlider
var play:Button
var stamp:Label
var info:Label
var notices:Label
var trial_note:=""
const SHORTCUTS:="空格 播放    ← → 逐帧或长按    Shift + P 自由镜头    H 隐藏    Esc 退出"
const FREE_KEYS:="WASD 移动    Q / E 升降    拖动转向    滚轮调速    Shift 加速    Ctrl 慢移"
var free_button:Button
var scrub_direction:=0
var scrub_elapsed:=0.
var scrub_debt:=0.
var scrub_mouse:=false
var stepping:=false
var speed:=1.
var cursor:=-1
var time_pos:=0.
var drag:=false
var shortcuts:Dictionary={}
var selection_pending:=false
const KEYS=preload("res://hardware.gd")
var frame:Dictionary={}
var message:=""
var until:=-1
var ticks:PackedInt64Array

var hz_rate:=120.
const TRACE=preload("res://replay_trace.gd")
const OBSERVER=preload("res://observer.gd")
var plot:TRACE
var metric:=0
var by_tick:=false
var fixed:=false
var body_lock:=false
var panel_mode:=0
var body_button:Button
var original:Dictionary={}
var mode_buttons:Array[Button]=[]
var jump:LineEdit
var sensor_data:=PackedVector4Array()
var chart_data:=PackedVector4Array()
var events:Array=[]
var next_seq:=-1
var clock_mode:Button
var camera_lock:Button
var event_cursor:=-1
var inspection:=preload("res://inspect_menu.gd").new()
var held_code:=0
var previous_mode:=0

func _model(which:int)->void:
    scene.inspect_mode=which
    if not frame.is_empty():scene.present(frame,0.,"",false)


func open(source:TAPE,flight:Node,first:bool=false)->void:
    scene=flight
    previous_mode=scene.inspect_mode
    C.full(self,inspection)
    inspection.z_index=1950
    inspection.setup("模型显示",preload("res://rig.gd").MODES,["color-palette","cube","grid","temperature","windy","layers","pressure"])
    inspection.choice=previous_mode
    inspection.changed.connect(_model)
    tape=source
    trial_note=preload("res://trial_stores.gd").replay_note(tape.header)
    hz_rate=maxf(30.,float(tape.header.get("hz",TAPE.HZ)))
    ticks=tape.ticks
    if tape.overview.size()==ticks.size():
        chart_data=tape.overview
        sensor_data=tape.sensor_history
        events=tape.marks
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    scene.reset_camera()
    var config:Dictionary=tape.header.get("config",{})
    var encounter:bool=config.get("testPair",false) or int(config.get("sandbox",0))>1
    scene.switch(2 if int(config.get("sandbox",0))>0 else 1)
    if encounter and not ticks.is_empty():
        var initial:Dictionary=tape.result(0).get("frame",{})
        if not initial.is_empty():scene.camera.frame_trial(initial)
    scene.pause(false)
    scene.sound.reset()
    build()
    resized.connect(build)
    seek(0 if first else tape.at_tick(ticks[-1]-int(round(15.*hz_rate))))

func build()->void:
    for child in get_children():
        if child==inspection:continue
        remove_child(child)
        child.queue_free()
    original.clear()
    mode_buttons.clear()
    var x:=maxf(20.,(size.x-1232.)*.5)
    var y:=size.y-282.
    var w:=size.x-2.*x
    C.divider(self,x,y,w,261.,C.FLOATING)
    C.divider(self,x,y,w,3.,C.BLUE)
    var title_width:=clampf(ceilf(C.font(1).get_string_size(tr("飞行回放"),HORIZONTAL_ALIGNMENT_LEFT,-1,21).x)+6.,97.,154.)
    C.label(self,"飞行回放",x+19.,y+9.,title_width,37.,21,C.INK,1)
    stamp=C.label(self,"",x+title_width+35.,y+9.,400.-title_width,37.,16,C.PALE,2)
    info=C.label(self,"",x+441.,y+9.,w-802.,37.,15,C.INK,2)
    mode_buttons.append(C.button(self,"收起",x+w-344.,y+7.,88.,39.,_cycle_panel,"ghost","chevron--down",15))
    mode_buttons.append(C.button(self,"隐藏",x+w-251.,y+7.,88.,39.,_panel.bind(2),"ghost","view",15))
    mode_buttons[0].tooltip_text="收起或展开回放面板  ·  Tab"
    mode_buttons[1].tooltip_text="隐藏或显示回放面板  ·  H"
    C.button(self,"退出回放",x+w-155.,y+7.,145.,39.,closed.emit,"ghost","close",16)
    plot=TRACE.new()
    plot.ticks=ticks
    plot.hz=hz_rate
    plot.aircraft_id=str(tape.header.get("config",{}).get("aircraft",""))
    plot.samples=chart_data
    plot.sensors=sensor_data
    plot.marks=events
    plot.tick_mode=by_tick
    plot.select(metric)
    plot.mouse_default_cursor_shape=Control.CURSOR_CROSS
    plot.mouse_exited.connect(func():plot.hover=-1;plot.queue_redraw())
    plot.requested.connect(func(i):playing=false;seek(i))
    C.place(self,plot,x+14.,y+50.,w-28.,90.)
    slider=HSlider.new()
    slider.min_value=ticks[0]
    slider.max_value=maxi(ticks[0]+1,ticks[-1])
    slider.step=1
    slider.set_value_no_signal(ticks[maxi(cursor,0)])
    C.place(self,slider,x+78.,y+141.,w-103.,18.)
    slider.value_changed.connect(func(v):playing=false;seek(tape.at_tick(roundi(v))))
    C.field(self,TRACE.TITLES,metric,x+14.,y+165.,166.,38.,func(i):metric=i;plot.select(i))
    clock_mode=C.button(self,"物理步" if by_tick else "时间",x+186.,y+165.,93.,38.,_units,"default","",15)
    jump=LineEdit.new()
    jump.name="TimeOrTick"
    jump.placeholder_text="Tick + 小数" if by_tick else "分:秒 或秒数"
    jump.text_submitted.connect(_submit)
    jump.add_theme_stylebox_override("normal",C.rect(C.LAYER,9.,1,C.MUTED))
    C.place(self,jump,x+285.,y+165.,170.,38.)
    C.button(self,"跳转",x+460.,y+165.,79.,38.,func():_submit(jump.text),"default","",15)
    C.button(self,"上一事件",x+547.,y+165.,108.,38.,_event_step.bind(-1),"default","",15)
    C.button(self,"下一事件",x+660.,y+165.,108.,38.,_event_step.bind(1),"default","",15)
    camera_lock=C.button(self,"解除固定" if fixed else "固定机位",x+w-160.,y+165.,146.,38.,_pin,"selected" if fixed else "default","camera",15)
    body_button=C.button(self,"解除跟机" if body_lock else "固定跟机",x+w-315.,y+165.,147.,38.,_follow,
        "selected" if body_lock else "default","plane",15)
    body_button.tooltip_text="锁定机体相对角度和距离  ·  Shift + F"
    camera_lock.tooltip_text="锁定地理位置和镜头朝向  ·  F"
    y+=138.
    play=C.button(self,"暂停" if playing else "播放",x+14.,y+73.,78.,41.,toggle,"primary","",16)
    for dir in [-1,1]:
        var step_button:=C.button(self,"− 1 帧" if dir<0 else "+ 1 帧",x+(96. if dir<0 else 183.),y+73.,83.,41.,Callable(),"default","",15)
        step_button.name="StepBack" if dir<0 else "StepForward"
        step_button.tooltip_text="点按走一帧，长按连续浏览，松开即停"
        step_button.button_down.connect(_begin_scrub.bind(dir,true))
        step_button.button_up.connect(_release_scrub.bind(dir,true))
    var rates:=SPEED.map(func(rate:float):return "1/%d ×"%roundi(1./rate) if rate<1. else "%d ×"%int(rate))
    C.field(self,rates,SPEED.find(speed),x+276.,y+73.,121.,41.,
        func(i):speed=SPEED[i]).name="PlaybackRate"
    free_button=C.button(self,"自由镜头",x+406.,y+73.,131.,41.,_free_camera,"default","camera",15)
    free_button.name="FreeCamera"
    free_button.tooltip_text="从当前镜头开始飞行  ·  Shift + P\n"+FREE_KEYS
    notices=C.label(self,"",x+552.,y+72.,maxf(50.,w-707.),43.,15,C.MUTED)
    notices.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    notices.mouse_filter=MOUSE_FILTER_PASS
    notices.tooltip_text=SHORTCUTS
    if not trial_note.is_empty():
        notices.mouse_filter=MOUSE_FILTER_PASS
        notices.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        notices.tooltip_text=trial_note+"\n"+SHORTCUTS
    var assistant:=C.button(self,"问这一帧",x+w-145.,y+74.,131.,38.,ask.emit,"ghost","connection-signal",15)
    assistant.tooltip_text="暂停并询问飞行智能体  ·  反引号  `"
    for child in get_children():
        if child!=inspection:original[child]=[child.position,child.size]
    _panel(panel_mode)
    _camera_labels()
    if not frame.is_empty():_readout()

func _cycle_panel()->void:
    _panel(1 if panel_mode==0 else 0)

func _panel(value:int)->void:
    panel_mode=value
    drag=false
    if jump.has_focus():jump.release_focus()
    for widget in original:
        var at:Vector2=original[widget][0]
        var h:Vector2=original[widget][1]
        widget.position=at
        widget.size=h
        widget.visible=value==0
        if value==1:
            if h.y>200.:
                widget.position.y+=154.
                widget.size.y-=154.
                widget.show()
            elif at.y<size.y-232.:
                widget.position.y+=154.
                widget.show()
            elif at.y>size.y-87.:
                widget.show()
        if value==2 and widget.has_focus():widget.release_focus()
    mode_buttons[0].text="展开" if value==1 else "收起"
    if value==1:
        camera_lock.position=Vector2(mode_buttons[0].position.x-155.,mode_buttons[0].position.y)
        camera_lock.show()
        info.size.x=maxf(0.,camera_lock.position.x-info.position.x-5.)

func _camera_labels()->void:
    if not is_instance_valid(free_button):return
    var flying:bool=scene.observer.photo
    free_button.text="退出自由" if flying else "自由镜头"
    C.skin(free_button,"selected" if flying else "default")
    if flying:
        notices.text=FREE_KEYS
        notices.tooltip_text=FREE_KEYS
    else:
        notices.tooltip_text=trial_note+"\n"+SHORTCUTS if not trial_note.is_empty() else SHORTCUTS
        if not frame.is_empty() and notices.text==FREE_KEYS:notices.text=trial_note if not trial_note.is_empty() else SHORTCUTS

func _free_camera()->void:
    if frame.is_empty():return
    stop_scrub()
    if fixed:_pin()
    if body_lock:_follow()
    scene.observer.toggle(scene,true)
    drag=false
    scene.present(frame,0.,"",false,0.)
    _camera_labels()

func _follow()->void:
    if scene.observer.photo:
        scene.observer.reset()
        _camera_labels()
    if fixed:_pin()
    if scene.camera.inside():
        scene.switch(1)
        scene.present(frame,0.,"",false)
    body_lock=not body_lock
    scene.lock_airframe(body_lock)
    body_button.text="解除跟机" if body_lock else "固定跟机"
    C.skin(body_button,"selected" if body_lock else "default")

func toggle()->void:
    stop_scrub()
    if not playing and cursor==ticks.size()-1:seek(0)
    playing=not playing
    scene.pause(not playing)
    if playing and cursor>=0 and not scene.sound.active:
        scene.sound.prime_clock(speed)
        var row:=tape.result(cursor)
        if not row.is_empty():
            scene.sound.submit(row.packet,scene.camera.position-scene.ownship.position,scene.camera.basis.x,
                scene.camera.receiver_velocity,scene.camera.inside(),scene.precipitation.eye_rain,scene.precipitation.eye_surface_m)
    play.text="暂停" if playing else "播放"

func stop_scrub()->void:
    scrub_direction=0
    scrub_elapsed=0.
    scrub_debt=0.
    scrub_mouse=false

func _release_scrub(dir:int,mouse:bool)->void:
    if dir==scrub_direction and mouse==scrub_mouse:stop_scrub()

func _begin_scrub(dir:int,mouse:=false)->void:
    if ticks.is_empty() or cursor<0:return
    stop_scrub()
    scrub_direction=dir
    scrub_mouse=mouse
    advance(dir)

func _repeat(dt:float)->void:
    if scrub_direction==0:return
    if jump.has_focus() or inspection.opened or is_instance_valid(scene.observer.menu):
        stop_scrub()
        return
    scrub_elapsed+=dt
    if scrub_elapsed<.275:return
    # Start precisely, then accelerate toward one second of footage per
    # wall second. Decode at most one target frame for every display frame.
    var rate:=lerpf(15.,maxf(15.,hz_rate),smoothstep(.55,2.25,scrub_elapsed))
    scrub_debt+=minf(dt,.1)*rate
    var count:=floori(scrub_debt)
    if count==0:return
    scrub_debt-=count
    advance(count*scrub_direction)
    if cursor==0 or cursor==ticks.size()-1:stop_scrub()

func advance(step:int)->void:
    if ticks.is_empty():return
    playing=false
    var target:=clampi(cursor+step,0,ticks.size()-1)
    stepping=true
    seek(target)
    stepping=false

func _readout()->void:
    var s:Dictionary=frame.state
    stamp.text=HISTORY.event_stamp({"tick":frame.tick},hz_rate)+" / "+HISTORY.event_stamp({"tick":ticks[-1]},hz_rate)
    var piece:Dictionary={}
    if scene.observer.current.begins_with("d"):
        for d in frame.debris:
            if scene.observer.current=="d"+str(int(d.serial)):
                piece=d
                break
    elif scene.observer.current=="own":
        piece=OBSERVER.survivor(frame)
    if not piece.is_empty():
        var v:Array=piece.velocity
        var speed:=Vector3(v[0],v[1],v[2]).length()
        info.text="残件 #%d   速率 %s   %.1f kg"%[int(piece.serial),SPD.format_speed(speed,frame.own.id),piece.mass]
    elif int(frame.own.end)==6:
        info.text="仅余碎片    整机仪表已停止"
    else:
        var opened:=0.
        for part in frame.own.damage:
            if not part.detached:opened+=float(part.get("openedM2",0.))
        info.text="%s   %d m   %+.2f g   %.1f %%"%[SPD.format_speed(s.tas,frame.own.id),roundi(s.altitude),s.nz,100.*s.get("integrity",1.)]
        if opened>0.:
            var cut:="破口 "+HISTORY.area(opened)
            var support:="承载 %.2f%%"%(100.*s.get("integrity",1.))
            var whole:="%s   %d m   %s   %s"%[SPD.format_speed(s.tas,frame.own.id),roundi(s.altitude),support,cut]
            if C.font(2).get_string_size(whole,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x>info.size.x:
                whole="%s   %s   %s"%[SPD.format_speed(s.tas,frame.own.id),support,cut]
            if C.font(2).get_string_size(whole,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x>info.size.x:
                whole=support+"  "+cut
            info.text=whole
    notices.text=message if int(frame.tick)<=until else (SHORTCUTS if trial_note.is_empty() else trial_note)
    if scene.observer.photo:notices.text=FREE_KEYS
    play.text="暂停" if playing else "播放"
    if by_tick:stamp.text="Tick %d / %d  ·  %d Hz"%[ticks[cursor],ticks[-1],int(hz_rate)]
    slider.set_value_no_signal(ticks[cursor])
    plot.cursor=cursor
    plot.queue_redraw()

func _units()->void:
    by_tick=not by_tick
    plot.tick_mode=by_tick
    clock_mode.text="物理步" if by_tick else "时间"
    jump.placeholder_text="Tick + 小数" if by_tick else "分:秒 或秒数"
    jump.clear()
    _readout()

func _pin()->void:
    if scene.observer.photo:
        scene.observer.reset()
        _camera_labels()
    if body_lock:_follow()
    if not fixed and scene.camera.inside():
        scene.switch(1)
        scene.present(frame,0.,"",false)
    fixed=not fixed
    scene.pin_replay(fixed)
    camera_lock.text="解除固定" if fixed else "固定机位"
    C.skin(camera_lock,"selected" if fixed else "default")

func _submit(raw:String)->void:
    var values:=raw.strip_edges().split(":")
    if values.size()>3 or (by_tick and values.size()!=1):return
    var value:=0.
    for part in values:
        if not part.is_valid_float() or not is_finite(part.to_float()) or part.to_float()<0.:return
        value=value*60.+part.to_float()
    var t:=clampf(value if by_tick else value*hz_rate,ticks[0],ticks[-1])
    playing=false
    jump.release_focus()
    seek(tape.at_tick(floori(t)))
    time_pos=t
    notices.text="定位  %.4f Tick   ·   显示已记录的第 %d 步"%[t,ticks[cursor]]

func _event_step(dir:int)->void:
    if events.is_empty():return
    var k:=event_cursor+dir
    if event_cursor<0:
        k=0 if dir>0 else events.size()-1
        while k>=0 and k<events.size() and (int(events[k][0])-cursor)*dir<=0:k+=dir
    if k<0 or k>=events.size():return
    var ev:Dictionary=events[k][1]
    playing=false
    seek(int(events[k][0]))
    event_cursor=k
    time_pos=ev.tick+ev.get("fraction",0.)
    notices.text="%s   ·   %.4f Tick   ·   %s"%[HISTORY.event_stamp(ev,hz_rate),time_pos,HISTORY.replay_note(ev,frame)]

func seek(i:int)->void:
    event_cursor=-1
    i=clampi(i,0,ticks.size()-1)
    time_pos=float(ticks[i])
    _show(i,true)

# Earlier records from which the wakes in record i were shed. The times lie
# on a fixed grid, so stepping along the tape reads about one new record.
var wake_rows:Dictionary={}
func _wake(i:int)->Array:
    var wanted:Dictionary={}
    var near:=0.
    for band in scene.VFX.RECALL:
        var gap:float=maxf(1.,band[1]*hz_rate)
        for k in range(ceili((ticks[i]-band[0]*hz_rate)/gap),ceili((ticks[i]-near*hz_rate)/gap)):
            if k*gap<ticks[0]:continue
            var j:=tape.at_tick(floori(k*gap))
            if j<i:wanted[j]=true
        near=band[0]
    # The sparse wake grid can skip a sub-frame flash. Read that exact
    # source record as well, including its air pressure and wind.
    var k:=events.bsearch_custom([i],func(a,b):return a[0]<b[0])-1
    while k>=0 and ticks[events[k][0]]>=ticks[i]-2.4*hz_rate:
        var event:Dictionary=events[k][1]
        if event.get("sourceJ",0.)>0. or event.key=="surface" or (event.key=="gun" and ticks[i]-ticks[events[k][0]]<=.2*hz_rate):
            wanted[events[k][0]]=true
        k-=1
    for j in wake_rows.keys():
        if not wanted.has(j):wake_rows.erase(j)
    var order:=wanted.keys()
    order.sort()
    var out:=[]
    for j in order:
        if not wake_rows.has(j):
            var past:Dictionary=tape.result(j).get("frame",{})
            if past.is_empty():continue
            wake_rows[j]={"time":float(past.tick)/maxf(30.,float(past.get("hz",120.))),
                "hz":past.get("hz",120.),"state":past.state,"own":past.own,"events":past.get("events",[]),
                "objects":past.get("objects",[]).filter(func(o):return o.has("jet") and o.power>0.)}
        out.append(wake_rows[j])
    return out

func _show(i:int,jump:bool,wall:float=0.)->void:
    var row:=tape.result(i)
    if row.is_empty():
        playing=false
        scene.pause(true)
        notices.text="记录不完整，已停在最后一个有效帧"
        return
    var delta:=0.
    if jump:
        until=-1
        if not stepping and not fixed and not body_lock and not scene.observer.photo:
            if scene.observer.current=="own":scene.reset_camera()
            else:scene.camera.force_sync=true
        scene.reset_effects()
        scene.fx.recall(_wake(i),scene.geo,scene.ownship)
        scene.sound.reset()
        scene.sound.prime_clock(speed)
    elif cursor>=0:
        delta=(ticks[i]-ticks[cursor])/hz_rate
        # Include every event crossed at fast forward or a low draw rate.
        var crossed:Array=[]
        if chart_data.size()>=i:
            var j:=events.bsearch_custom([cursor+1],func(a,b):return a[0]<b[0])
            while j<events.size() and events[j][0]<i:
                crossed.append(events[j][1])
                j+=1
        else:
            for j in range(cursor+1,i):crossed.append_array(tape.result(j).get("frame",{}).get("events",[]))
        if not crossed.is_empty():
            crossed.append_array(row.frame.events)
            row.frame.events=crossed
            var copy:Dictionary=row.frame.duplicate()
            copy.erase("recorded_fields")
            copy.erase("shards")
            copy.erase("burnSites")
            row.packet=JSON.stringify(copy,"",false,true)
    cursor=i
    frame=row.frame
    if not frame.events.is_empty():
        var event:Dictionary=frame.events.back()
        message=HISTORY.event_stamp(event,hz_rate)+"    "+HISTORY.replay_note(event,frame)
        if frame.events.size()>1:message+="    共 %d 条事件"%frame.events.size()
        until=int(frame.tick)+int(round(1.5*hz_rate))
    # The photographer moves in wall time, independently of tape speed.
    scene.present(frame,0. if scene.observer.photo else delta,row.packet,playing,wall)
    scene.pause(not playing)
    _readout()

func _process(dt:float)->void:
    inspection.update(Time.get_ticks_msec(),held_code!=0)
    # Legacy result tapes have no in-memory overview. Decode in bounded
    # batches on idle frames, keeping arbitrary seeks available immediately.
    if chart_data.size()<ticks.size():
        var deadline:=Time.get_ticks_usec()+2300
        while chart_data.size()<ticks.size() and Time.get_ticks_usec()<deadline:
            var i:=chart_data.size()
            var item:=tape.result(i)
            if item.is_empty():
                chart_data.append(Vector4(NAN,NAN,NAN,NAN))
                sensor_data.append(Vector4(0.,0.,0.,-1.))
                continue
            var s:Dictionary=item.frame.state
            chart_data.append(TAPE.flight_sample(item.frame))
            sensor_data.append(preload("res://store_meter.gd").channels_at(s))
            for ev in item.frame.events:
                if ev.seq>next_seq:
                    events.append([i,ev])
                    next_seq=int(ev.seq)
        if chart_data.size()==ticks.size() or Engine.get_process_frames()%12==0:
            plot.samples=chart_data
            plot.sensors=sensor_data
            plot.select(metric)
    if cursor>=0:
        if selection_pending and not is_instance_valid(scene.observer.menu):
            selection_pending=false
            scene.present(frame,0.,"",false)
    if cursor<0:return
    _repeat(dt)
    if playing:
        # Advance on the tape clock even when no new keyframe is due,
        # while the free camera keeps its own unscaled input time.
        var elapsed:=minf(dt,.15)*speed
        scene.sound.advance_clock(elapsed,dt,speed,hz_rate)
        time_pos+=elapsed*hz_rate
    var next:=tape.at_tick(floori(time_pos)) if playing else cursor
    if next<=cursor:
        if scene.observer.photo:scene.present(frame,0.,"",false,dt)
        else:
            scene.present_camera(frame,dt)
            # The cloud integration texture lives in camera space. A
            # paused clock freezes advection, not orientation or zoom.
            scene.air.sync(scene.geo,frame.state.get("environmentTime",float(frame.tick)/hz_rate),scene.tracked)
    if not playing:return
    if next>cursor:
        event_cursor=-1
        _show(next,false,dt)
    if cursor==ticks.size()-1:
        playing=false
        scene.pause(true)
        _readout()

func _camera_key(e:InputEventKey)->bool:
    var token:=KEYS._sample_key(e)
    if token.is_empty():return false
    var named:String=shortcuts.get(token,"")
    var key:=token.get_slice("+",token.get_slice_count("+")-1)
    var action:String=named if not named.is_empty() else shortcuts.get(key,"")
    if action=="photo" and named==action:
        _free_camera()
        return true
    elif action.begins_with("camera") and action.substr(6).is_valid_int():
        var view:=int(action.substr(6))
        if fixed:_pin()
        if body_lock:_follow()
        if not named.is_empty():
            scene.observer.choose(scene,view,"own")
        elif e.ctrl_pressed and e.shift_pressed:
            scene.observer.open_list(scene,self,view)
            selection_pending=true
            return true
        else:
            scene.observer.cycle(scene,view,2 if e.alt_pressed else -1 if e.ctrl_pressed else 1)
    else:return false
    scene.present(frame,0.,"",false)
    _camera_labels()
    return true

func cancel_navigation()->void:
    stop_scrub()
    drag=false
    if is_instance_valid(scene) and scene.observer.photo:scene.observer.held.clear()

func _notification(what:int)->void:
    if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT:cancel_navigation()

func control(e:InputEvent)->bool:
    if e is InputEventKey and not e.pressed and e.keycode in [KEY_LEFT,KEY_RIGHT]:
        var dir:=-1 if e.keycode==KEY_LEFT else 1
        if not scrub_mouse and dir==scrub_direction:
            stop_scrub()
            return true
    if is_instance_valid(scene.observer.menu):
        if e is InputEventKey and e.keycode==KEY_ESCAPE:
            scene.observer.close_list()
            return true
        return false
    if is_instance_valid(jump) and jump.has_focus() and e is InputEventKey:
        if e.keycode==KEY_ESCAPE:jump.release_focus();return true
        return false
    if inspection.receive(e):return true
    if e is InputEventKey:
        var code:=int(e.physical_keycode if e.physical_keycode else e.keycode)
        if not e.pressed and held_code!=0 and code==held_code:
            held_code=0
            inspection.update(Time.get_ticks_msec(),false)
            return true
        if e.pressed and shortcuts.get(KEYS._sample_key(e),"")=="inspection":
            if not e.echo:
                held_code=code
                inspection.press(Time.get_ticks_msec())
            return true
    if inspection.opened:return e is InputEventKey
    if e is InputEventKey and e.pressed and e.keycode in [KEY_LEFT,KEY_RIGHT]:
        if not e.echo:_begin_scrub(-1 if e.keycode==KEY_LEFT else 1)
        return true
    if scene.observer.photo:
        if e is InputEventMouse and panel_mode<2 and e.position.y>size.y-(286. if panel_mode==0 else 132.):return false
        if scene.observer.input(e):return true
    if e is InputEventKey and e.pressed and not e.echo:
        match e.keycode:
            KEY_ESCAPE:closed.emit()
            KEY_SPACE:toggle();scene.pause(not playing)
            KEY_F:
                if e.shift_pressed:_follow()
                else:_pin()
            KEY_TAB:_cycle_panel()
            KEY_H:_panel(0 if panel_mode==2 else 2)
            KEY_HOME:seek(0)
            KEY_END:seek(ticks.size()-1)
            _:return _camera_key(e)
        return true
    if e is InputEventMouseButton:
        if not e.pressed:drag=false
        if (panel_mode<2 and e.position.y>size.y-(286. if panel_mode==0 else 132.)) or fixed or body_lock:return false
        if e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]:
            drag=e.pressed
        elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            scene.camera.zoom(-1. if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.)
            scene.present_camera(frame,0.)
        return true
    if drag and e is InputEventMouseMotion:
        scene.camera.pan(e.relative)
        scene.present_camera(frame,0.)
        return true
    return false
