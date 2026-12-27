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
    if not sim.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    var count:=0
    for plane in request({"op":"info"}).aircraft:
        if not ResourceLoader.exists("res://generated/"+plane.id+".pit.scn") or plane.id=="F-5E":continue
        for ctrl in [false,true]:
            var initial:=request({"op":"start","config":{"aircraft":plane.id,"scenario":0,"physicsHz":720}})
            check(initial.own.escape.available,"missing seat "+plane.id)
            input.start(initial.state)
            input.hotas.active=true
            for i in 3:
                var key:=InputEventKey.new()
                key.keycode=KEY_E if ctrl else KEY_J
                key.ctrl_pressed=ctrl
                key.pressed=true
                input.key_event(key)
                check(not input.hotas.down("right"),"escape sent roll")
                key.pressed=false
                input.key_event(key)
            for i in 3:
                var buttons:=input.drain()
                check(buttons.size()==1 and buttons[0][0]=="eject","wrong action")
                var frame:=request({"op":"frame","buttons":buttons,"steps":1})
                check(frame.own.escape.presses==(i+1)%3,"wrong trigger count")
            var seat:=request({"op":"frame","steps":214}).own.escape as Dictionary
            check(seat.launched and float(seat.get("boost",0.))>0.,"seat launch/rocket")
            var end:=request({"op":"frame","steps":1200}).own.escape as Dictionary
            check(end.released and end.boost==0.,"seat release")
            count+=1
    check(count>=8,"missing flyable aircraft")
    print("Ejection controls ",count," verified at 720 Hz")
    sim.close()
    quit(1 if failed else 0)
