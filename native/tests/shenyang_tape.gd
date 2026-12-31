# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/firebird_tape.gd"
## Reuse the flight recorder, runtime lifecycle and pose reader. This AI
## trial changes one inlet and the centre carrier with separate test faults.
const AIRFRAME:="J-8I"
const SAMPLES:=49
const LEFT_INLET:=11
const DETACH:=29

func exercise()->void:
    preload("res://tests/every_seat.gd").unlock()
    if not require(rig.open(AIRFRAME,true),"cannot load "+AIRFRAME):return
    var cfg:={"aircraft":AIRFRAME,"scenario":0,"sandbox":1,"testHeight":1500.,"testSpeed":35.,
        "testPitch":1.,"testGear":false,"testCold":false,"testSink":0.,"weather":0,
        "weatherSeed":20,"seed":82,"physicsHz":480,"fuel":.575,"loadout":0,
        "centerTank":27,"externalFuel":.75}
    var last:=request({"op":"start","config":cfg})
    if not require(tape.begin(cfg,"offline-check",false,"user://shenyang-validation","",int(last.hz)),tape.error):return
    var poses:=[]
    for i in SAMPLES:
        if i in [LEFT_INLET,DETACH]:
            var fault:={"op":"fault","part":7 if i==LEFT_INLET else 30,"severity":2.}
            var receipt:=request(fault)
            require(int(last.tick)==int(receipt.tick),"damage changed time")
            tape.accepted_input(fault,int(receipt.tick))
        var message:={"op":"frame","steps":8,"archive":true}
        var text:String=sim.exchange(JSON.stringify(message,"",false,true))
        var f:Dictionary=JSON.parse_string(text)
        if not require(f.get("ok",false),"frame "+str(i)):return
        if i==DETACH-1:
            require(f.own.intake[0][0]<f.own.intake[1][0],"no independent intake response")
        if i==DETACH:
            var pieces:Array=f.debris.filter(func(item):return int(item.part)==30)
            if not require(pieces.size()==1,"expected one detached support"):return
            var tank:Dictionary=pieces[0]
            require(tank.store==27 and tank.station==6,"lost tank identity")
            require(absf(last.own.externalFuelKg-tank.fuelKg)<.08,"fuel at separation")
            var delta:float=last.state.mass-f.state.mass-(last.state.fuel-f.state.fuel)
            require(absf(delta-tank.mass)<.08,"mass at separation")
            print("J-8I detached ",tank.mass," kg including ",tank.fuelKg," kg fuel, airframe debit ",delta)
        tape.capture(f,text,sim,message)
        poses.append(bind_pose(f,sim.skin_field(0)))
        last=f
    tape.finish()
    if not require(tape.error.is_empty() and tape.load_index(tape.path) and tape.ticks.size()==SAMPLES,
            "incomplete recording "+tape.error):return
    var seeks:=[SAMPLES-1,0,LEFT_INLET+1,LEFT_INLET-1,LEFT_INLET,DETACH,DETACH-1,DETACH+1,SAMPLES-1]
    for i in seeks:
        var entry:=tape.result(i)
        if not require(not entry.is_empty(),"failed seek "+str(i)):return
        var f:Dictionary=entry.frame
        require(entry.before.size()==int(i in [LEFT_INLET,DETACH]),"wrong event order")
        inspect(f,f.recorded_fields[0],poses[i])
        require(rig.parts[30].visible==(i<DETACH),"carrier visibility at "+str(i))
        require(f.own.centerTank==(27 if i<DETACH else 0),"wrong tank at "+str(i))
        require((f.own.externalFuelKg>0.)==(i<DETACH),"wrong external fuel at "+str(i))
    require(request({"op":"observe"}).tick==last.tick,"seek advanced the runtime")
    request({"op":"start","config":tape.rerun_config()})
    for i in SAMPLES:
        var entry:=tape.result(i)
        var fresh:=TAPE.rerun_step(sim,entry,true)
        if not require(fresh.get("ok",false),"rerun "+str(i)):return
        for key in ["tick","own","state","members","debris"]:
            if not require(fresh[key]==entry.frame[key],"rerun difference %s / %d"%[key,i]):return
        require(sim.skin_field(0)==entry.frame.recorded_fields[0],"skin field "+str(i))
    print("J-8I ",SAMPLES," samples, ",poses[0].size()," transforms, ",seeks.size(),
        " seeks, ",last.tick," ticks across engine damage and centre support loss")
