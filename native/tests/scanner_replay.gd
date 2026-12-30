# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/firebird_tape.gd"
## A stopped head retains its last physical angle even on a reverse
## seek and on an external model without an instrument packet.
const SUBJECT:="MiG-29A"

func inspect_heads(frame:Dictionary,field:PackedFloat32Array)->bool:
    rig.load_field(field)
    rig.pose(frame.own,frame.state.time)
    var seen:={}
    var angles:Array=frame.own.sensorAngles
    if not require(angles==[frame.state.scanAngle,frame.state.irstAngle],"peer and instrument angles differ"):return false
    for item in rig.actuators:
        if item.label not in ["antenna","tracking head"]:continue
        var target:float=angles[0 if item.label=="antenna" else 1]
        if not require(absf(item.node.rotation.y+deg_to_rad(target))<.00001,"wrong head transform "+item.label):return false
        seen[item.label]=true
    return require(seen.size()==2,"incomplete sensor model "+str(seen))

func exercise()->void:
    if not require(rig.open(SUBJECT,false),"missing external model"):return
    var cfg={"scenario":0,"aircraft":SUBJECT,"sandbox":1,"testHeight":2000.,
        "testPower":.6,"testSpeed":150.,"weather":0,"physicsHz":540,"loadout":3}
    if not require(tape.begin(cfg,"offline-check",false,"user://scanner-validation","",540),tape.error):return
    var inputs:=[
        {"op":"start","config":cfg},
        {"op":"frame","steps":54},
        {"op":"frame","steps":18,"buttons":[["radar",0.]]},
        {"op":"frame","steps":90},
        {"op":"frame","steps":16,"buttons":[["irst",0.]]},
        {"op":"frame","steps":32,"buttons":[["radar",1.]]},
        {"op":"frame","steps":29,"buttons":[["irst",1.]]}]
    var kept:=[]
    var drive:=[[true,true],[true,true],[false,true],[false,true],
        [false,false],[true,false],[true,true]]
    for msg in inputs:
        var packet:String=sim.exchange(JSON.stringify(msg,"",false,true))
        var f:Dictionary=JSON.parse_string(packet)
        if not require(f.get("ok",false),str(f.get("error","runtime rejection"))):return
        if not require([f.state.radarDrive,f.state.infraredDrive]==drive[kept.size()],"motor status"):return
        tape.capture(f,packet,sim,msg)
        if not inspect_heads(f,sim.skin_field(0)):return
        kept.append(f.own.sensorAngles)
    if not require(kept[1][0]==kept[3][0] and kept[1][1]!=kept[3][1] and
            kept[3][1]==kept[5][1] and kept[4][0]!=kept[5][0],"independent switches"):return
    tape.finish()
    if not require(tape.error.is_empty() and tape.load_index(tape.path),"cannot reopen recording"):return
    for i in [6,2,4,0,3,1,5]:
        var row:=tape.result(i)
        if not require(row.frame.own.sensorAngles==kept[i],"angle changed after seek"):return
        if not inspect_heads(row.frame,row.frame.recorded_fields[0]):return
    request({"op":"start","config":tape.rerun_config()})
    for i in range(1,inputs.size()):
        var fresh:=TAPE.rerun_step(sim,tape.result(i))
        if not require(fresh.get("ok",false) and fresh.own.sensorAngles==kept[i],"rerun angles"):return
    # Legacy records have a single shared angle in their instrument data.
    var old:Dictionary=tape.result(3).frame.duplicate(true)
    old.own.erase("sensorAngles")
    rig.pose(old.own,old.state.time,{"powered":true,"radar":true,"irst":true,"scanAngle":17.})
    for item in rig.actuators:
        if item.label in ["antenna","tracking head"]:
            var target:=17. if item.label=="antenna" else 11.9
            if not require(absf(item.node.rotation.y+deg_to_rad(target))<.00001,"legacy angle"):return
    print("Two independent scanner drives, seven poses, reverse seeks and legacy telemetry verified")
