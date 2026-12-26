# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const TAPE=preload("res://flight_tape.gd")
const HISTORY=preload("res://flight_history.gd")
const C=preload("res://carbon.gd")
const SPEED:=[.0625,.125,.25,.5,1.,2.,4.]
signal closed
var tape:TAPE
var scene:Node
var playing:=true
var slider:HSlider
var play:Button
var stamp:Label
var info:Label
var notices:Label
var speed:=1.
var cursor:=-1
var time_pos:=0.
var drag:=false
var frame:Dictionary={}
var message:=""
var until:=-1
var ticks:PackedInt64Array

func open(source:TAPE,flight:Node,first:bool=false)->void:
    scene=flight
    tape=source
    ticks=tape.ticks
    mouse_filter=Control.MOUSE_FILTER_IGNORE
    scene.reset_camera()
    scene.switch(1)
    scene.pause(false)
    scene.sound.reset()
    build()
    resized.connect(build)
    seek(0 if first else tape.at_tick(ticks[-1]-15*TAPE.HZ))

func build()->void:
    for child in get_children():
        remove_child(child)
        child.queue_free()
    var x:=maxf(20.,(size.x-1232.)*.5)
    var y:=size.y-149.
    var w:=size.x-2.*x
    C.divider(self,x,y,w,122.,Color("10161ef5"))
    C.divider(self,x,y,w,3.,C.BLUE)
    C.label(self,"飞行回放",x+19.,y+9.,132.,37.,21,C.INK,1)
    stamp=C.label(self,"",x+137.,y+9.,284.,37.,16,C.PALE,2)
    info=C.label(self,"",x+441.,y+9.,w-580.,37.,16,C.INK,2)
    C.button(self,"退出回放",x+w-155.,y+7.,145.,39.,closed.emit,"ghost","close",16)
    slider=HSlider.new()
    slider.min_value=0
    slider.max_value=maxi(1,ticks.size()-1)
    slider.step=1
    slider.set_value_no_signal(maxi(cursor,0))
    C.place(self,slider,x+20.,y+49.,w-40.,18.)
    slider.value_changed.connect(func(v):playing=false;seek(roundi(v)))
    play=C.button(self,"暂停" if playing else "播放",x+14.,y+73.,78.,41.,toggle,"primary","",16)
    C.button(self,"− 1 帧",x+96.,y+73.,83.,41.,advance.bind(-1),"default","",15)
    C.button(self,"+ 1 帧",x+183.,y+73.,83.,41.,advance.bind(1),"default","",15)
    C.field(self,["1/16 ×","1/8 ×","1/4 ×","1/2 ×","1 ×","2 ×","4 ×"],SPEED.find(speed),
        x+276.,y+73.,121.,41.,func(i):speed=SPEED[i])
    notices=C.label(self,"",x+419.,y+72.,w-431.,43.,16,C.MUTED)
    if not frame.is_empty():_readout()

func toggle()->void:
    if not playing and cursor==ticks.size()-1:seek(0)
    playing=not playing
    play.text="暂停" if playing else "播放"

func advance(step:int)->void:
    playing=false
    seek(clampi(cursor+step,0,ticks.size()-1))

func _readout()->void:
    var s:Dictionary=frame.state
    stamp.text=HISTORY.event_stamp({"tick":frame.tick})+" / "+HISTORY.event_stamp({"tick":ticks[-1]})
    info.text="%d km/h     %d m     %+.2f g     %.1f %%"%[roundi(3.6*s.tas),roundi(s.altitude),s.nz,100.*s.get("integrity",1.)]
    notices.text=message if int(frame.tick)<=until else "空格播放或暂停    左右逐帧    拖动环视    滚轮缩放    Esc 退出"
    play.text="暂停" if playing else "播放"
    slider.set_value_no_signal(cursor)

func seek(i:int)->void:
    time_pos=float(ticks[i])
    _show(i,true)

func _show(i:int,jump:bool)->void:
    var row:=tape.result(i)
    if row.is_empty():
        playing=false
        notices.text="记录不完整，已停在最后一个有效帧"
        return
    var delta:=0.
    if jump:
        until=-1
        scene.reset_camera()
        scene.reset_effects()
        scene.sound.reset()
    elif cursor>=0:
        delta=(ticks[i]-ticks[cursor])/float(TAPE.HZ)
        # Include every event crossed at fast forward or a low draw rate.
        var events:Array=[]
        for j in range(cursor+1,i):events.append_array(tape.result(j).get("frame",{}).get("events",[]))
        if not events.is_empty():
            events.append_array(row.frame.events)
            row.frame.events=events
            var copy:Dictionary=row.frame.duplicate()
            copy.erase("recorded_fields")
            copy.erase("shards")
            row.packet=JSON.stringify(copy,"",false,true)
    cursor=i
    frame=row.frame
    if not frame.events.is_empty():
        var event:Dictionary=frame.events.back()
        message=HISTORY.event_stamp(event)+"    "+str(HISTORY.EVENTS.get(event.key,event.key))
        if frame.events.size()>1:message+="    共 %d 条事件"%frame.events.size()
        until=int(frame.tick)+180
    scene.present(frame,delta,row.packet,not jump and playing)
    scene.pause(not playing)
    _readout()

func _process(dt:float)->void:
    if not playing or cursor<0:return
    time_pos+=minf(dt,.15)*TAPE.HZ*speed
    var next:=tape.at_tick(floori(time_pos))
    if next>cursor:_show(next,false)
    if cursor==ticks.size()-1:
        playing=false
        scene.pause(true)
        _readout()

func control(e:InputEvent)->bool:
    if e is InputEventKey and e.pressed and not e.echo:
        match e.keycode:
            KEY_ESCAPE:closed.emit()
            KEY_SPACE:toggle();scene.pause(not playing)
            KEY_LEFT:advance(-1)
            KEY_RIGHT:advance(1)
            KEY_HOME:seek(0)
            KEY_END:seek(ticks.size()-1)
            KEY_F1,KEY_F2,KEY_F3,KEY_F4,KEY_F5:
                scene.switch(e.keycode-KEY_F1)
                scene.present(frame,0.,"",false)
            _:return false
        return true
    if e is InputEventMouseButton:
        if not e.pressed:drag=false
        if e.position.y>size.y-154.:return false
        if e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT]:
            drag=e.pressed
        elif e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            scene.camera.zoom(-1. if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.)
            scene.present(frame,.01,"",false)
        return true
    if drag and e is InputEventMouseMotion:
        scene.camera.pan(e.relative)
        scene.present(frame,.01,"",false)
        return true
    return false
