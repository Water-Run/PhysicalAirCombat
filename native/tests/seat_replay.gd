# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Reopen an actual native recording, seek in both directions, then rerun
## the identical inputs. Include aircraft retained for tape compatibility.
const TAPE=preload("res://flight_tape.gd")
const CASES=["J-12","Lightning-F6","J-7G","F-15C","MiG-29A","B737-800","H-6N","B-52H",
    "Su-15TM","F-20","J-8I","F-CK-1A","Mirage-2000-5","J-10A"]
const SAMPLES=95
const HZ=540

func sample(f:Dictionary)->Array:
    return [f.own.escape,f.state.crew,f.state.mass]

func check(sim:RefCounted,model:String)->bool:
    var cfg={"scenario":0,"aircraft":model,"sandbox":1,"testHeight":750.,"testSpeed":77.17,
        "testSink":0.,"testPitch":0.,"weather":0,"physicsHz":HZ,"assist":false,"loadout":3,"fuel":.5}
    var tape=TAPE.new()
    if not tape.begin(cfg,"offline-check",false,"user://seat-validation","",HZ):return false
    var kept:=[]
    for i in SAMPLES:
        var cmd:Dictionary
        if i==0:cmd={"op":"start","config":cfg}
        elif i<4:cmd={"op":"frame","steps":1,"buttons":[["eject",1.]]}
        else:cmd={"op":"frame","steps":18}
        var text:String=sim.exchange(JSON.stringify(cmd,"",false,true))
        var f:Dictionary=JSON.parse_string(text)
        if not f.get("ok",false):
            tape.finish()
            return false
        tape.capture(f,text,sim,cmd)
        kept.push_back(sample(f))
    tape.finish()
    if not tape.error.is_empty() or not tape.load_index(tape.path) or tape.index.size()!=kept.size():return false
    for i in [94,5,41,20,0,44,92,94]:
        var row=tape.result(i)
        if row.is_empty() or sample(row.frame)!=kept[i]:
            push_error("%s seek %d"%[model,i])
            return false
    var fresh:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":tape.rerun_config()},"",false,true)))
    for i in tape.index.size():
        var row=tape.result(i)
        if row.is_empty():return false
        if i>0:fresh=TAPE.rerun_step(sim,row)
        if not fresh.get("ok",false) or sample(fresh)!=kept[i]:
            push_error("%s input rerun %d"%[model,i])
            return false
    if model=="B737-800":return not fresh.own.escape.launched and not fresh.own.escape.available
    return fresh.own.escape.launched and fresh.own.escape.released

func _initialize()->void:
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(ProjectSettings.globalize_path("res://../data")):
        quit(2)
        return
    for model in CASES:
        if not check(sim,model):
            push_error("seat sequence failed for "+model)
            sim.close()
            quit(1)
            return
    sim.close()
    print(CASES.size()," aircraft, ",CASES.size()*SAMPLES," seat replay samples")
    quit(0)
