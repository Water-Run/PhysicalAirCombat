# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/airframe_review.gd"
## The same lenses for the nose and both main supports on all aircraft.
func check_bays()->void:
    var legs:Array=JSON.parse_string(FileAccess.get_file_as_string(path+"/gear/"+model+".json")).legs
    cfg.loadout=3
    cfg.scenario=2
    if not feed({"op":"start","config":cfg}):return
    refresh()
    for index in mini(3,legs.size()):
        var leg:Dictionary=legs[index]
        var target:=Vector3(leg.axle[0],leg.pivot[1],leg.axle[2])
        var length:=1.6
        if leg.has("door") and leg.door.has("hinge"):
            var door:Dictionary=leg.door
            target=Vector3(door.hinge[0],door.hinge[1],door.hinge[2])
            length=maxf(door.length,door.width)
        var d:=maxf(2.4,length*1.68)
        var side:=1. if index==2 else -1.
        await shot(["nose","left","right"][index],target+Vector3.DOWN*length*.135,Vector3(side,-.08 if index==0 else -.355,.28)*d,31.)
        if index==0:await shot("chin",target,Vector3(.54,-.64,-.97)*d,33.)
    if not feed({"op":"stand","config":cfg,"steps":4}):return
    if not carry(0.):return
    var nose=legs[0].get("door",{})
    if not nose.is_empty():
        var point:=Vector3(nose.hinge[0],nose.hinge[1],nose.hinge[2])
        await shot("shut",point,Vector3(-.43,-1.,-.15)*maxf(2.8,nose.length*2.),36.)

func run(models:PackedStringArray)->void:
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    var runways:Array=JSON.parse_string(FileAccess.get_file_as_string(path+"/airfields.json"))
    var airfield:=-1
    for i in runways.size():
        if runways[i].id=="RCBS" and runways[i].end=="06":airfield=i
    if airfield<0:
        quit(5)
        return
    bay.resize_for(Vector2(1360,850))
    bay.choose_backdrop(2)
    bay.component_lighting()
    for id in models:
        if id.begins_with("--"):continue
        model=id
        chart=profiles[id]
        cfg={"aircraft":id,"scenario":0,"runway":airfield,"fuel":.75,"loadout":0,"physicsHz":540,
            "weather":0,"assist":false,"assistLevel":0,"seed":1516}
        if not bay.inspect(sim,cfg,model,0,chart,"guide"):
            failed=true
            break
        bay.studio.environment.tonemap_exposure=.672
        await check_bays()
    logbook.close()
    bay.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
