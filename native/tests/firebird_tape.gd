# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Record a fresh offline session, seek across a structural fault without
## advancing the solver, then replay its archived inputs with the same clock.
const TAPE=preload("res://flight_tape.gd")
const RIG=preload("res://rig.gd")
const MODEL="J-10A"
const COUNT=39
const DAMAGE=13
const RELOAD=DAMAGE+8
var sim:RefCounted
var tape:=TAPE.new()
var rig:=RIG.new()
var failed:=false

func _initialize()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    root.add_child(rig)
    call_deferred("run")

func require(ok:bool,what:String)->bool:
    if not ok:
        push_error(what)
        failed=true
    return ok

func request(msg:Dictionary)->Dictionary:
    var reply:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(msg,"",false,true)))
    require(reply.get("ok",false),str(reply.get("error","failed response")))
    return reply

func bind_pose(frame:Dictionary,field:PackedFloat32Array)->Dictionary:
    rig.restore_structure()
    rig.load_field(field)
    rig.pose(frame.own,frame.state.time,frame.state)
    rig.flight_deck.pose(frame.state,frame.own)
    var result:={}
    for item in rig.actuators:
        result[item.node.get_path()]=item.node.global_transform
    for item in rig.flight_deck.moving:
        result[item.node.get_path()]=item.node.global_transform
    return result

func inspect(frame:Dictionary,field:PackedFloat32Array,expected:Dictionary)->void:
    var result:=bind_pose(frame,field)
    require(result.size()==expected.size(),"lost control on seek")
    for key in expected:
        if not require(result.has(key) and result[key].is_equal_approx(expected[key]),"pose mismatch "+str(key)):return

func exercise()->void:
    preload("res://tests/every_seat.gd").unlock()
    if not require(rig.open(MODEL,true),"cannot load "+MODEL):return
    var cfg:={"aircraft":MODEL,"scenario":0,"weather":0,"assist":false,"assistLevel":0,
             "loadout":3,"seed":26369,"physicsHz":480}
    var initial:=request({"op":"start","config":cfg})
    if not require(tape.begin(cfg,"offline-check",false,"user://route-validation","",int(initial.hz)),tape.error):return
    var poses:=[]
    var previous:=initial
    for i in COUNT:
        if i in [DAMAGE,RELOAD]:
            var fault:={"op":"fault","part":9,"severity":2.}
            var event:=request(fault)
            require(int(previous.tick)==int(event.tick),"fault advanced the clock")
            tape.accepted_input(fault,int(event.tick))
        var message:={"op":"frame","steps":8,"archive":true,"axes":{"pitch":.41*cos(.087*i),
            "roll":-.14*sin(.211*i),"yaw":.071,"throttle":.85}}
        if i==3:message.buttons=[["panel_lights",1],["airbrake",1],["gear",1],["flaps",1]]
        if i==24:message.buttons=[["panel_lights",0],["airbrake",0],["gear",0],["flaps",0]]
        var text:String=sim.exchange(JSON.stringify(message,"",false,true))
        var frame:Dictionary=JSON.parse_string(text)
        if not require(frame.get("ok",false),"capture failed"):return
        tape.capture(frame,text,sim,message)
        poses.append(bind_pose(frame,sim.skin_field(0)))
        previous=frame
    tape.finish()
    if not require(tape.error.is_empty() and tape.load_index(tape.path) and tape.ticks.size()==COUNT,
            "incomplete offline recording "+tape.error):return
    var final_tick:int=previous.tick
    for i in [COUNT-1,0,DAMAGE+1,DAMAGE-1,DAMAGE,RELOAD,RELOAD-1,COUNT-1]:
        var row:=tape.result(i)
        if not require(not row.is_empty(),"empty record %d"%i):return
        var frame:Dictionary=row.frame
        require(row.before.size()==int(i in [DAMAGE,RELOAD]),"wrong fault boundary")
        require(frame.own.damage.is_empty()==(i<DAMAGE),"wrong structural state at %d"%i)
        inspect(frame,frame.recorded_fields[0],poses[i])
        var separated:bool=frame.debris.any(func(part):return int(part.part)==9)
        require(rig.parts[9].visible!=separated,"foreplane visibility not restored by seek")
        if i==COUNT-1:require(separated,"test did not reach separation")
    require(int(request({"op":"observe"}).tick)==final_tick,"seeking changed live clock")
    request({"op":"start","config":tape.rerun_config()})
    for i in COUNT:
        var row:=tape.result(i)
        var fresh:=TAPE.rerun_step(sim,row,true)
        if not require(fresh.get("ok",false),"rerun failed at %d"%i):return
        for key in ["tick","own","members","state","debris"]:
            if not require(fresh[key]==row.frame[key],"first replay difference %s / %d"%[key,i]):return
        require(sim.skin_field(0)==row.frame.recorded_fields[0],"structure field changed at %d"%i)
    print(MODEL," recorded ",COUNT," frames, ",poses[0].size()," transforms, 8 seeks, ",
          final_tick," physics ticks, exact control replay across foreplane separation")

func run()->void:
    exercise()
    tape.finish()
    rig.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
