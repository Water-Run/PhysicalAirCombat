# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/firebird_tape.gd"
## Retain the clocks, carrier state and flight-deck positions through
## three different events: loss of support, normal release and wing damage.
const AIRFRAME:="F-CK-1A"
const SAMPLES:=52
const BREAK_RACK:=12
const DROP_TANKS:=21
const BREAK_WING:=30
const STORES:=[28,28,31,31,29,29,30,30]

func exercise()->void:
    preload("res://tests/every_seat.gd").unlock()
    if not require(rig.open(AIRFRAME,true),"cannot open "+AIRFRAME):return
    var cfg:={"aircraft":AIRFRAME,"scenario":0,"weather":0,"seed":82,"weatherSeed":20,
        "physicsHz":480,"fuel":.65,"assist":false,"stations":STORES,"externalFuel":.75}
    var previous:=request({"op":"start","config":cfg})
    if not require(tape.begin(cfg,"offline-check",false,"user://idf-validation","",int(previous.hz)),tape.error):return
    var poses:=[]
    for i in SAMPLES:
        var release_slot:=0 if i==BREAK_RACK else 1 if i==DROP_TANKS else -1
        if i in [BREAK_RACK,BREAK_WING]:
            var fault:={"op":"fault","part":24 if i==BREAK_RACK else 6,"severity":2.}
            var event:=request(fault)
            require(event.tick==previous.tick,"fault advanced the clock")
            tape.accepted_input(fault,int(event.tick))
        var command:={"op":"frame","steps":8,"archive":true,"axes":{"pitch":.18,"roll":.22,"throttle":.81}}
        if i==DROP_TANKS:command.buttons=[["jettison_tanks",1]]
        var text:String=sim.exchange(JSON.stringify(command,"",false,true))
        var f:Dictionary=JSON.parse_string(text)
        if not require(f.get("ok",false),"capture failed at "+str(i)):return
        if release_slot>=0:
            var pieces:Array=f.debris.filter(func(d):return d.get("station",-1)==release_slot and d.get("store",0)==28)
            if not require(pieces.size()==1,"lost external tank "+str(i)):return
            var tank:Dictionary=pieces.front()
            require(tank.part==(24 if i==BREAK_RACK else -1),"rack ownership at release")
            require(absf(tank.fuelKg-previous.own.mounts[release_slot][8])<.12,"liquid at separation")
            var debit:float=previous.state.mass-f.state.mass-previous.state.fuel+f.state.fuel
            require(absf(tank.mass-debit)<.15,"mass debit "+str(i))
            print("IDF station ",release_slot," piece mass ",tank.mass," fuel ",tank.fuelKg," host debit ",debit)
        if i==BREAK_WING:
            for part in [6,27,29]:
                require(f.debris.any(func(d):return d.part==part),"lost load path "+str(part))
            require(f.own.mounts[6][0]==30 and f.own.mounts[7][0]==30,"body rails moved with broken wing")
        tape.capture(f,text,sim,command)
        poses.append(bind_pose(f,sim.skin_field(0)))
        previous=f
    tape.finish()
    if not require(tape.error.is_empty() and tape.load_index(tape.path) and tape.ticks.size()==SAMPLES,
            "missing recording "+tape.error):return
    var seeks:=[SAMPLES-1,0,BREAK_RACK,BREAK_RACK-1,DROP_TANKS,DROP_TANKS-1,BREAK_WING,BREAK_WING-1,SAMPLES-1]
    for i in seeks:
        var entry:=tape.result(i)
        if not require(not entry.is_empty(),"missing sample "+str(i)):return
        var f:Dictionary=entry.frame
        inspect(f,f.recorded_fields[0],poses[i])
        require(rig.parts[6].visible==(i<BREAK_WING),"outer wing state "+str(i))
        require(rig.parts[24].visible==(i<BREAK_RACK),"rack state "+str(i))
        require((f.own.externalFuelKg>0.)==(i<DROP_TANKS),"remaining attached fuel "+str(i))
        require(f.debris.size()==(0 if i<BREAK_RACK else 1 if i<DROP_TANKS else 2 if i<BREAK_WING else 5),
            "debris count "+str(i))
    require(request({"op":"observe"}).tick==previous.tick,"rewind advanced simulation")
    var restored:=tape.rerun_config()
    require(restored.stations==STORES and restored.externalFuel==.75,"configuration changed on replay")
    request({"op":"start","config":restored})
    for i in SAMPLES:
        var entry:=tape.result(i)
        var fresh:=TAPE.rerun_step(sim,entry,true)
        if not require(fresh.get("ok",false),"rerun failed at "+str(i)):return
        for key in ["tick","own","state","members","debris"]:
            if not require(fresh[key]==entry.frame[key],"different %s / %d"%[key,i]):return
        require(sim.skin_field(0)==entry.frame.recorded_fields[0],"skin displacement "+str(i))
    print("IDF ",SAMPLES," samples, ",poses[0].size()," transforms, ",seeks.size(),
        " seeks, ",previous.tick," steps across support failure, tank release and outboard wing loss")
