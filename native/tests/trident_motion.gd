# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/movement.gd"
## The 1E is an AI-only airframe. Load reversals use controlled initial
## conditions and the normal integrator without exposing a new pilot seat.
const TAPE=preload("res://flight_tape.gd")
var tape:=TAPE.new()
var elevator_slip:=0.
var elevator_samples:=0

func airliner_id()->String:
    return "Trident-1E"

func elevator_length()->float:
    return 6.609

func sample(packet:Dictionary,phase:="travel")->void:
    super.sample(packet,phase)
    for item in stage.rig.actuators:
        if item.label!="stabilator":continue
        var parent:Node3D=item.node.get_parent()
        check(parent.get_meta("carries_elevator",false),"missing high-tail carrier")
        check(parent.transform.origin.distance_to(stage.rig._tail_bend(packet.own,int(item.side)).origin)<.00001,"untransferred tail mode")
        var pivot:Transform3D=parent.global_transform*item.base
        for point in [Vector3.ZERO,item.axis*elevator_length()]:
            var delta:float=(pivot*point).distance_to(item.node.global_transform*point)
            elevator_slip=maxf(elevator_slip,delta)
            check(delta<.00015,"elevator left its bearing")
        elevator_samples+=1

func request(payload:Dictionary)->Dictionary:
    var reply:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(payload,"",false,true)))
    check(reply.get("ok",false),reply.get("error","bad response"))
    return reply

func sequence(config:Dictionary)->void:
    var initial:=request({"op":"start","config":config})
    if not tape.begin(config,"offline-check",false,"user://route-validation","",int(initial.hz)):
        check(false,"open tape")
        return
    var prior:=initial
    for k in 26:
        if k==8 or k==16:
            var command:={"op":"fault","part":7 if k==8 else 16,"severity":1.37}
            var response:=request(command)
            check(response.tick==prior.tick,"bench disturbance advanced the clock")
            tape.accepted_input(command,int(response.tick))
        var message:={"op":"frame","steps":12,"archive":true}
        var encoded:String=sim.exchange(JSON.stringify(message))
        prior=JSON.parse_string(encoded)
        tape.capture(prior,encoded,sim,message)
    tape.finish()
    if not tape.error.is_empty() or not tape.load_index(tape.path) or tape.ticks.size()!=26:
        check(false,"incomplete trijet tape")
        return
    for i in [25,0,8,7,16,15,25]:
        var frame:Dictionary=tape.result(i).frame
        check(frame.own.motors.size()==3,"lost engine on seek")
        check((frame.own.motors[0][6]<.95)==(i>=8),"port fan history")
        check((frame.own.motors[2][6]<.95)==(i>=16),"centre fan history")
        stage.rig.restore_structure()
        stage.rig.load_field(frame.recorded_fields[0])
        stage.rig.pose(frame.own,frame.state.time,frame.state)
        check(stage.rig.parts[7].visible and stage.rig.parts[16].visible,"partial damage hid entire pod")
    check(request({"op":"observe"}).tick==prior.tick,"seek advanced time")
    request({"op":"start","config":tape.rerun_config()})
    for i in 26:
        var stored:=tape.result(i)
        var result:=TAPE.rerun_step(sim,stored,true)
        for key in ["state","own","members","debris","tick"]:
            check(result[key]==stored.frame[key],"first divergence "+str(i)+" "+str(key))
        check(sim.skin_field(0)==stored.frame.recorded_fields[0],"damage field on replay")
    print(model," replay 26 frames, 7 seeks across port / centre engine faults")
    tape.finish()

func run()->void:
    model=airliner_id()
    stage.choose_backdrop(2)
    var config:={"aircraft":model,"weather":0,"scenario":0,"loadout":3,"assist":false,
        "assistLevel":0,"physicsHz":480,"seed":2131}
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if not stage.inspect(sim,config,model,0,profiles[model],"plan"):quit(3);return
    var registration:Array=request({"op":"info"}).aircraft.filter(func(a):return a.id==model)
    check(registration.size()==1 and not registration[0].player and int(registration[0].modes)==0,"AI-only catalogue")
    check(stage.rig.parts[16]!=null,"third engine geometry")
    motion=FileAccess.open(folder+model+".jsonl",FileAccess.WRITE)
    var controls:=Vector3.ZERO
    for k in 270:
        var buttons:=[]
        if k==0:buttons=[["gear",1],["flaps",1],["landing_lights",1],["airbrake",1]]
        if k==135:buttons=[["gear",0],["flaps",0],["airbrake",0]]
        var packet:=request({"op":"stand","steps":15,"axes":{"pitch":sin(k*.08),"roll":cos(k*.047),
            "yaw":cos(k*.078)},"buttons":buttons})
        sample(packet)
        check(packet.own.motors.size()==3,"only two fan speed channels")
        controls.x=maxf(controls.x,absf(packet.own.servos[0][3]))
        controls.y=maxf(controls.y,absf(packet.own.servos[0][4]))
        controls.z=maxf(controls.z,absf(packet.own.surfaces[5]))
    check(controls.x>.1 and controls.y>.1 and controls.z>.98,"incomplete tail/spoiler travel")
    var bare:=request({"op":"stand","config":config,"steps":2})
    sample(bare,"clean")
    var stroke:=-1.
    for fuel in [0.,.75,1.]:
        var parked:=config.duplicate()
        parked.fuel=fuel
        var standing:=request({"op":"stand","config":parked,"parked":true,"steps":48})
        for j in 23:standing=request({"op":"stand","steps":48})
        sample(standing,"parked")
        check(standing.own.compression[1]>stroke,"fuel-independent oleo")
        stroke=standing.own.compression[1]
        print("Parked fraction ",fuel," compression ",stroke)
    var range_g:=Vector2(1.,1.)
    var trial:=config.duplicate()
    trial.merge({"sandbox":1,"testHeight":1900.,"testSpeed":147.})
    for attitude in [-4.,5.]:
        trial.testPitch=attitude
        request({"op":"start","config":trial})
        for k in 32:
            var state:=request({"op":"frame","steps":8})
            sample(state,"flight")
            check(state.own.id==model and state.own.motors.size()==3 and not state.state.destroyed,"flight integrity")
            range_g.x=minf(range_g.x,state.state.nz)
            range_g.y=maxf(range_g.y,state.state.nz)
    check(range_g.x<.45 and range_g.y>1.43,"no load reversal")
    motion.close()
    check(DirAccess.copy_absolute(folder+model+".jsonl",folder+model+"-controls.jsonl")==OK,"trace")
    for label in ["rudder","stabilator","flap","aileron","leading edge","dorsal brake","front fan",
             "gear swing","oleo","wheel","forward leaf","hinged door","runway lens"]:
        check(kinds.has(label),"missing "+label)
    check(kinds.has("inner leaf" if model=="Trident-1E" else "bogie hinge"),"missing carrier linkage")
    trial.testPitch=1.
    sequence(trial)
    check(elevator_samples==2*frames,"incomplete elevator sweep")
    print(model," ",frames," poses, g ",range_g," maximum rudder bearing slip ",max_slip,
        " m, elevator ",elevator_slip," m")
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
