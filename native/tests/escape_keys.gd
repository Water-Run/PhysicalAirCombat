# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const DEVICE=preload("res://input.gd")
var failed:=false
var sim:RefCounted

func request(params:Dictionary)->Dictionary:
    var state:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(params)))
    if not state.get("ok",false):
        failed=true
        push_error(str(state.get("error","unknown request")))
    return state

func check(ok:bool,note:String)->void:
    if not ok:
        failed=true
        push_error(note)

func _initialize()->void:
    call_deferred("_run")

func _run()->void:
    var input:=DEVICE.new()
    root.add_child(input)
    sim=ClassDB.instantiate("FlightRuntime")
    var data:=ProjectSettings.globalize_path("res://../data")
    if sim==null or not sim.open(data):quit(2);return
    var count:=0
    var info:=request({"op":"info"})
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var inventory:=preload("res://aircraft_inventory.gd").scan(info.aircraft,profiles,data)
    for plane in info.aircraft:
        if plane.id not in inventory.pilots:continue
        var fitted:=str(profiles[plane.id].get("role","")) not in ["liner","transport"]
        var ballistic:bool=plane.id in ["J-12","Lightning-F6"]
        for ctrl in [false,true]:
            var initial:=request({"op":"start","config":{"aircraft":plane.id,"scenario":0,"physicsHz":480}})
            check(initial.own.escape.available==fitted,"incorrect seat fit "+plane.id)
            input.start(initial.state)
            input.hotas.active=true
            var key:=InputEventKey.new()
            key.keycode=KEY_E if ctrl else KEY_J
            key.ctrl_pressed=ctrl
            if ctrl:
                for i in 3:
                    key.pressed=true
                    input.key_event(key)
                    check(not input.hotas.down("right") and input.hold_fill==0.,"chord leaked")
                    key.pressed=false
                    input.key_event(key)
                    var buttons:=input.drain()
                    check(buttons.size()==1 and buttons[0][0]=="eject","wrong action")
                    var frame:=request({"op":"frame","buttons":buttons,"steps":1})
                    check(frame.own.escape.presses==((i+1)%3 if fitted else 0),"wrong trigger count")
            else:
                for cancel in ["release","lost focus",""]:
                    key.pressed=true
                    input.key_event(key)
                    var start:=input.hold_start
                    check(start>=0,"did not start countdown")
                    input.advance_escape_hold(start+2999,true)
                    check(input.hold_fill>.99 and input.hold_fill<1. and input.drain().is_empty(),"premature launch")
                    if cancel=="release":
                        key.pressed=false
                        input.key_event(key)
                    input.advance_escape_hold(start+3000,cancel!="lost focus")
                    var buttons:=input.drain()
                    if cancel!="":
                        check(buttons.is_empty() and input.hold_fill==0.,"hold not cancelled")
                    else:
                        check(buttons.size()==1 and buttons[0][0]=="eject_hold" and input.hold_fill==1.,"hold action")
                        input.advance_escape_hold(start+5000,true)
                        check(input.drain().is_empty(),"held key repeated")
                        request({"op":"frame","buttons":buttons,"steps":1})
                    key.pressed=false
                    input.key_event(key)
                    input.advance_escape_hold(start+6000,true)
            var seat:=request({"op":"frame","steps":143}).own.escape as Dictionary
            var end:=request({"op":"frame","steps":800}).own.escape as Dictionary
            if fitted:
                check(seat.launched and seat.hoodAway and seat.has("boost"),"seat never left rail "+plane.id)
                if ballistic:
                    check(float(seat.boost)==0.,"ballistic seat reported rocket thrust "+plane.id)
                else:
                    check(float(seat.boost)>0.,"missing sustained thrust "+plane.id)
                check(end.released and end.boost==0.,"seat release "+plane.id)
            else:
                check(not seat.ready and not seat.launched and not end.launched and not end.hoodAway,
                      "ordinary seat received a launch sequence "+plane.id)
            count+=1
    check(count>0 and count==2*inventory.pilots.size(),"missing flyable aircraft")
    print("Ejection controls ",count," verified at 480 Hz")
    sim.close()
    quit(1 if failed else 0)
