# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Independent generated sortie. Write only to the anonymous test profile.
## No scene, audio driver playback, or existing recordings are involved.
const TAPE=preload("res://flight_tape.gd")
const RATE:=480
const STEP:=8
const FRAMES:=144

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    var high:=args.size()==2 and args[0]=="B737-800" and args[1]=="--height39"
    if DisplayServer.get_name()!="headless" or OS.get_environment("PAC_SOUND_TEST")!="isolated" or (args.size()!=1 and not high):
        quit(2)
        return
    var runtime:RefCounted=ClassDB.instantiate("FlightRuntime")
    if not runtime.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    var ok:=record(runtime,args[0],high)
    runtime.close()
    quit(0 if ok else 3)

static func present(file:FileAccess,frame:Dictionary,packet:String,events:Array)->void:
    if frame.events.size()==events.size():
        file.store_line(packet)
        return
    var audio:=frame.duplicate()
    for key in ["recorded_fields","shards","burnSites"]:audio.erase(key)
    audio.events=events.duplicate()
    file.store_line(JSON.stringify(audio,"",false,true))

func record(runtime:RefCounted,model:String,high:bool)->bool:
    var contact:=model=="B737-800"
    var drop:=model=="F-15C"
    var wet_impact:=false
    var config:={"aircraft":model,"runway":0,"scenario":0,"weather":0 if contact else 3,
        "assist":false,"assistLevel":0,"physicsHz":RATE,"loadout":3,"fuel":.75,"hour":11.,
        "sandbox":1,"testHeight":26. if contact else 1700.,"testSpeed":142. if contact else 119.,
        "testSink":23. if contact else 0.,"testBank":46. if contact else 0.,"testPitch":-13. if contact else 2.}
    if high:
        config.testHeight=39.
        config.hour=10.16
    if drop:
        config.merge({"centerTank":17,"externalFuel":.5,"weather":0,
            "testHeight":12.,"testSpeed":126.,"testPitch":4.},true)
    var raw:String=runtime.exchange(JSON.stringify({"op":"start","config":config,"archive":true}))
    var data:Dictionary=JSON.parse_string(raw)
    if not data.get("ok",false):return false
    var tape:=TAPE.new()
    var folder:="user://acoustic-fixture"
    if not tape.begin(config,"acoustic",false,folder,"",RATE):return false
    var live:=FileAccess.open(folder+"/live.txt",FileAccess.WRITE)
    tape.capture(data,raw,runtime,{"op":"start"})
    live.store_line(raw)
    var events:=[]
    for tick in range(1,FRAMES*STEP+1):
        var req:={"op":"frame","steps":1,"archive":true,"packedDebris":true}
        if drop:
            if tick==32:req["buttons"]=[["jettison_tanks",1]]
        elif not contact:
            if tick==32:req["buttons"]=[["gear",1],["flaps",.5]]
            if tick==128:req["axes"]={"roll":.4,"throttle":.68}
            if tick==432:req["axes"]={"roll":-.34,"throttle":.34}
            if tick==672:req["buttons"]=[["engine1",0]]
        raw=runtime.exchange(JSON.stringify(req,"",false,true))
        data=JSON.parse_string(raw)
        if not data.get("ok",false) or int(data.tick)!=tick:
            tape.finish()
            return false
        if data.has("siteCount"):data["burnSites"]=runtime.burn_sites()
        if drop:
            for e in data.events:
                if e.key=="part_impact" and e.weapon==17 and e.get("resonator",{}).get("liquidKg",0.)>0.:
                    wet_impact=true
        tape.capture(data,raw,runtime,req)
        events.append_array(data.events)
        if tick%STEP==0:
            present(live,data,raw,events)
            events.clear()
    tape.finish()
    live.close()
    if not tape.error.is_empty() or (drop and not wet_impact):return false
    # Use a fresh reader. No in-memory event index from the writer survives.
    var playback:=TAPE.new()
    if not playback.load_index(tape.template+".acr") or playback.ticks.size()!=FRAMES*STEP+1:return false
    var replay:=FileAccess.open(folder+"/replay.txt",FileAccess.WRITE)
    for i in playback.ticks.size():
        var row:=playback.result(i)
        if row.is_empty() or int(row.frame.tick)!=i:return false
        events.append_array(row.frame.events)
        if i%STEP==0:
            present(replay,row.frame,row.packet,events)
            events.clear()
    playback.finish()
    replay.close()
    print("Acoustic tape ",model," height_m=",config.testHeight," steps=",FRAMES*STEP,
        " updates=",FRAMES," events=",tape.event_count)
    return true
