# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## One engine on a stand. The dials set the test cell and the ear. The
## simulator runs that engine's own flight model, and the flight mixer turns
## the solved state into sound. No recording is played or changed in pitch.
const C=preload("res://carbon.gd")
const BOOK=preload("res://handbook.gd")
const SOUND=preload("res://sound.gd")
signal closed
const FADE:=.09
var runtime:RefCounted
var player:SOUND
var reply:Dictionary={}
var playing:=false
var fade:=0.
var level:=.75
var dials:Dictionary={}
var readings:Dictionary={}
var play_button:Button
var reset_button:Button
var close_button:Button
var sheet:Control
var rows:Control
var note:Label
var quick_play:Button
var quick_speed:HSlider
var speed_text:Label
var quick_readings:Dictionary={}
var meters:Dictionary={}

func setup(simulator:RefCounted,root:String,aircraft:String,title:String,volume:float)->bool:
    name="EngineAudition"
    runtime=simulator
    level=volume
    mouse_filter=MOUSE_FILTER_STOP
    reply=_ask({"aircraft":aircraft})
    if not reply.get("ok",false) or float(reply.limit)<=float(reply.idle):return false
    player=SOUND.new()
    player.name="EngineVoice"
    if not player.open(root):
        player.free()
        return false
    # Let a short gain ramp finish even when switching to a different article
    # removes the whole page in one frame. The mixer receives no more packets.
    get_tree().root.add_child(player)
    _build(title)
    return true

func _ask(request:Dictionary)->Dictionary:
    request["op"]="engine_bench"
    var data:Variant=JSON.parse_string(runtime.exchange(JSON.stringify(request,"",false,true)))
    return data if data is Dictionary else {}

func _build(title:String)->void:
    C.divider(self,0.,0.,size.x,size.y,Color("06090cc8")).name="Scrim"
    var spec:Array=[["speed","转速 N2",reply.idle,reply.limit,.1,lerpf(reply.idle,reply.limit,.6)]]
    if reply.augmented:spec.append(["reheat","加力",0.,100.,1.,0.])
    if float(reply.ceiling)>0.:spec.append(["altitude","气压高度",0.,reply.ceiling,50.,0.])
    spec.append(["warm","气温偏差",-40.,40.,1.,0.])
    spec.append(["mach","来流马赫数",reply.leastMach,reply.mostMach,.01,reply.leastMach])
    if not reply.shaft:spec.append(["recovery","进气总压",60.,100.,1.,100.])
    spec.append(["azimuth","听音方位",0.,180.,1.,60.])
    spec.append(["range","听音距离",10.,300.,1.,25.])
    var wide:=minf(size.x-32.,900.)
    var columns:=6 if wide>=760. else 3
    var gauge_h:=62.*ceilf(6./columns)
    var note_h:=52. if wide>=700. else 84.
    var fixed:=64.+gauge_h+16.+note_h+76.
    var row_h:=clampf((size.y-24.-fixed)/spec.size(),36.,46.)
    var tall:=minf(size.y-24.,fixed+row_h*spec.size())
    sheet=Control.new()
    sheet.name="Sheet"
    C.place(self,sheet,floorf((size.x-wide)*.5),floorf((size.y-tall)*.5),wide,tall)
    C.divider(sheet,0.,0.,wide,tall,C.PANEL)
    C.divider(sheet,0.,0.,wide,3.,C.BLUE)
    var pad:=24. if wide>=560. else 14.
    var inner:=wide-pad*2.
    C.label(sheet,"发动机试听",pad,5.,inner-54.,24.,14,C.PALE,1).name="Path"
    var heading:=C.label(sheet,title,pad,29.,inner-54.,33.,BOOK.point_size(title,C.font(1),inner-54.,22,14),C.INK,1)
    heading.name="Title"
    close_button=C.button(sheet,"",wide-pad-40.,12.,40.,40.,close,"secondary","close",16)
    close_button.name="Close"
    close_button.tooltip_text="关闭"
    var gauges:=[["thrust","推力"],["fuel","燃油流量"],["egt","排气温度"],["n1","N1"],["n2","N2"],
        ["blade","桨距"] if reply.shaft else ["nozzle","喷口开度"]]
    for i in gauges.size():
        var w:=inner/columns
        var x:=pad+w*(i%columns)
        var y:=66.+62.*floorf(float(i)/columns)
        var caption:=C.label(sheet,gauges[i][1],x,y,w-10.,20.,BOOK.point_size(gauges[i][1],C.font(),w-10.,13,10),C.MUTED)
        caption.name="Caption_"+str(gauges[i][0])
        var value:=C.label(sheet,"",x,y+20.,w-6.,31.,19,C.INK,2)
        value.name="Reading_"+str(gauges[i][0])
        readings[gauges[i][0]]=value
    C.divider(sheet,pad,66.+gauge_h-2.,inner)
    var scroll:=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    scroll.follow_focus=true
    C.place(sheet,scroll,pad,64.+gauge_h+10.,inner,tall-fixed)
    rows=Control.new()
    rows.name="Dials"
    rows.custom_minimum_size=Vector2(inner-(12. if row_h*spec.size()>tall-fixed+1. else 0.),row_h*spec.size())
    scroll.add_child(rows)
    var width:=rows.custom_minimum_size.x
    var name_w:=clampf(width*.27,minf(118.,width*.35),190.)
    var value_w:=clampf(width*.16,68.,112.)
    for i in spec.size():
        var item:Array=spec[i]
        var y:=row_h*i
        var caption:=C.label(rows,item[1],0.,y,name_w-8.,row_h,BOOK.point_size(item[1],C.font(),name_w-8.,16,11),C.INK)
        caption.name="Dial_"+str(item[0])
        var slider:=HSlider.new()
        slider.name="Slider_"+str(item[0])
        slider.min_value=float(item[2])
        slider.max_value=float(item[3])
        slider.step=item[4]
        slider.exp_edit=item[0]=="range"
        slider.value=float(item[5])
        slider.focus_mode=FOCUS_ALL
        slider.accessibility_name=C.UI.text(item[1])
        C.place(rows,slider,name_w,y+(row_h-28.)*.5,width-name_w-value_w-10.,28.)
        var shown:=C.label(rows,"",width-value_w,y,value_w,row_h,16,C.PALE,2)
        shown.name="Value_"+str(item[0])
        shown.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        dials[item[0]]={"slider":slider,"value":shown,"initial":slider.value}
        slider.value_changed.connect(func(_v:float):_show_dials())
    var foot:=tall-66.-note_h-10.
    C.divider(sheet,pad,foot,inner)
    note=C.label(sheet,"单台发动机固定在试车台上，转速、推力和声音由模拟器实时求解。方位 0° 在进气口正前，180° 在正后。",pad,foot+6.,inner,note_h,14 if wide>=700. else 12,C.MUTED)
    note.name="Note"
    note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    var half:=minf(190.,floorf((inner-8.)*.5))
    play_button=C.button(sheet,"播放",pad,tall-60.,half,44.,toggle,"primary","play--filled",16)
    play_button.name="Play"
    reset_button=C.button(sheet,"恢复默认",pad+half+8.,tall-60.,half,44.,restore,"secondary","renew",16)
    reset_button.name="Reset"
    # The page below stays visible but out of the tab order.
    close_button.focus_previous=close_button.get_path_to(reset_button)
    reset_button.focus_next=reset_button.get_path_to(close_button)
    _show_dials()
    _show_engine()

func dashboard(panel:Control,width:float)->float:
    mouse_filter=MOUSE_FILTER_IGNORE
    get_node("Scrim").hide()
    sheet.hide()
    var compact:=width<622.
    var half:=minf(150.,floorf((width-8.)*.5))
    quick_play=C.button(panel,"播放",20.,9.,half,39.,toggle,"primary","play--filled",15)
    quick_play.name="PlayEngine"
    C.button(panel,BOOK.words("试车设置","試車設定","Test settings"),28.+half,9.,half,39.,_expand,
        "secondary","settings--adjust",15).name="EngineSettings"
    var x:=20. if compact else 42.+2.*half
    var y:=53. if compact else 9.
    C.label(panel,"N2",x,y,32.,39.,15,C.MUTED)
    quick_speed=HSlider.new()
    quick_speed.name="EngineTarget"
    quick_speed.accessibility_name=C.UI.text("转速 N2")
    dials.speed.slider.share(quick_speed)
    C.place(panel,quick_speed,x+35.,y+4.,width-x-91.,31.)
    speed_text=C.label(panel,"",width-57.,y,77.,39.,15,C.PALE,2)
    speed_text.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    var columns:=2 if compact else 4
    var w:=width/columns
    var top:=y+49.
    var metrics:=[["n1","N1"],["n2","N2"],["thrust","推力"],["fuel","燃油流量"]]
    for i in metrics.size():
        var id:String=metrics[i][0]
        x=20.+w*(i%columns)
        y=top+floorf(float(i)/columns)*68.
        C.label(panel,metrics[i][1],x,y,w-9.,21.,13,C.MUTED)
        quick_readings[id]=C.label(panel,"",x,y+21.,w-10.,31.,18,C.INK,2)
        if id in ["n1","n2"]:
            var track:=C.divider(panel,x,y+54.,w-15.,4.,C.RULE)
            meters[id]=C.divider(track,0.,0.,0.,4.,C.PALE if i==1 else C.TEAL)
    _show_dials()
    _show_engine()
    return y+72.

func _expand()->void:
    mouse_filter=MOUSE_FILTER_STOP
    get_node("Scrim").show()
    sheet.show()
    play_button.grab_focus()

func amount(key:String)->float:
    return dials[key].slider.value if dials.has(key) else {"recovery":100.}.get(key,0.)

func _setting()->Dictionary:
    return {"speed":clampf(inverse_lerp(reply.idle,reply.limit,amount("speed")),0.,1.),"reheat":amount("reheat")*.01,
        "altitude":amount("altitude"),"warm":amount("warm"),"mach":amount("mach"),"recovery":amount("recovery")*.01}

func _show_dials()->void:
    var text:={"speed":"%.1f %%"%amount("speed"),"reheat":"%.0f %%"%amount("reheat"),"altitude":"%.0f m"%amount("altitude"),
        "warm":"%+.0f °C"%amount("warm") if amount("warm")!=0. else "0 °C","mach":"%.2f"%amount("mach"),
        "recovery":"%.0f %%"%amount("recovery"),"azimuth":"%.0f°"%amount("azimuth"),"range":"%.0f m"%amount("range")}
    for key in dials:dials[key].value.text=text[key]
    if is_instance_valid(speed_text):speed_text.text=text.speed
    if dials.has("reheat"):
        # Same interlock as the throttle quadrant.
        var ready:bool=dials.speed.slider.value>=dials.speed.slider.max_value-.06
        var wet:HSlider=dials.reheat.slider
        wet.editable=ready
        wet.modulate.a=1. if ready else .42
        wet.tooltip_text="" if ready else "先把转速推到最大"
        if not ready and wet.value>0.:wet.value=0.

func _show_engine()->void:
    var motor:Array=reply.own.motors[0]
    readings.thrust.text="%.1f kN"%(motor[7]*.001)
    readings.fuel.text="%.0f kg/h"%motor[5]
    readings.egt.text="%.0f °C"%motor[11]
    readings.n1.text="%.1f %%"%(motor[0]*100.)
    readings.n2.text="%.1f %%"%(motor[3]*100.)
    if reply.shaft:readings.blade.text="%.1f°"%motor[9]
    else:readings.nozzle.text="%.0f %%"%(motor[1]*100.)
    for key in readings:
        var line:Label=readings[key]
        line.add_theme_font_size_override("font_size",BOOK.point_size(line.text,C.font(2),line.size.x,19,12))
    for key in quick_readings:
        var value:Label=quick_readings[key]
        value.text=readings[key].text
        value.add_theme_font_size_override("font_size",BOOK.point_size(value.text,C.font(2),value.size.x,18,12))
    for key in meters:
        var meter:Control=meters[key]
        meter.size.x=meter.get_parent().size.x*clampf(motor[0 if key=="n1" else 3],0.,1.)

func _advance(seconds:float)->void:
    var request:=_setting()
    request["seconds"]=seconds
    var next:=_ask(request)
    if not next.get("ok",false):
        stop()
        return
    reply=next
    _show_engine()
    if not playing and fade<=0.:return
    var angle:=deg_to_rad(amount("azimuth"))
    var way:=Vector3(sin(angle),0.,-cos(angle))
    player.submit(JSON.stringify(reply,"",false,true),Vector3(reply.mount[0],reply.mount[1],reply.mount[2])+way*amount("range"),
        Vector3(cos(angle),0.,sin(angle)),Vector3.ZERO,false)

func play()->void:
    if playing or player==null:return
    get_tree().call_group("engine_audition_release","stop")
    playing=true
    if not is_in_group("engine_audition"):add_to_group("engine_audition")
    _show_state()

func stop()->void:
    if not playing:return
    playing=false
    _show_state()

func toggle()->void:
    if playing:stop()
    else:play()

func _show_state()->void:
    if play_button==null:return
    play_button.text="停止" if playing else "播放"
    play_button.icon=C.icon("pause" if playing else "play--filled")
    if is_instance_valid(quick_play):
        quick_play.text=play_button.text
        quick_play.icon=play_button.icon

func restore()->void:
    for key in dials:dials[key].slider.value=dials[key].initial

func silence()->void:
    playing=false
    fade=0.
    if is_in_group("engine_audition"):remove_from_group("engine_audition")
    if is_instance_valid(player):player.reset()

func release()->void:
    playing=false
    fade=0.
    if is_in_group("engine_audition"):remove_from_group("engine_audition")
    if not is_instance_valid(player):return
    if player.playing and player.is_inside_tree():
        player.add_to_group("engine_audition_release")
        var tail:=player.create_tween()
        tail.tween_property(player,"volume_linear",0.,FADE)
        tail.tween_callback(player.queue_free)
    else:player.queue_free()
    player=null
    set_process(false)

func close()->void:
    release()
    closed.emit()
    queue_free()

func _exit_tree()->void:
    release()

func _input(event:InputEvent)->void:
    if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.keycode!=KEY_ESCAPE:return
    get_viewport().set_input_as_handled()
    if not event.echo:close()

func _process(delta:float)->void:
    if playing and not is_visible_in_tree():stop()
    var target:=1. if playing else 0.
    fade=move_toward(fade,target,delta/FADE)
    if fade<=0.:
        if is_in_group("engine_audition"):silence()
        return
    player.set_level(level*fade)
    # Keep the rotor turning through the short release after a stop.
    _advance(minf(delta,.1))
