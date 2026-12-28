# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the live selectors, local preset file and ACR input reruns.
## Usage: godot --headless --path native -s res://tests/air_exercises.gd
const HOME=preload("res://home.gd")
const TASK=preload("res://mission_types.gd")
const LIBRARY=preload("res://mission_library.gd")
const TAPE=preload("res://flight_tape.gd")
const OVERLAY=preload("res://overlay.gd")
const LABELS=preload("res://designations.gd")
const INVENTORY=preload("res://aircraft_inventory.gd")
var data:=ProjectSettings.globalize_path("res://../data")
var folder:="user://qa-missions-"+str(OS.get_process_id())+"-"+str(Time.get_ticks_usec())
var sim:RefCounted
var fleet:Dictionary
var profiles:Dictionary
var fields:Array
var saved_plan:Dictionary
var errors:=0
var counts:=0

func _initialize()->void:
    call_deferred("run")

func check(ok:bool,detail:String)->void:
    counts+=1
    if not ok:
        errors+=1
        push_error(detail)

func config(scenario:int)->Dictionary:
    return {"aircraft":"F-20","opponent":"J-8I","wingman":"F-5A","opposingWingman":"F-CK-1A",
        "runway":0,"players":1,"scenario":scenario,"weather":0,"hour":10.,"fuel":.73,
        "loadout":0,"assistLevel":2,"physicsHz":120,"pilotTolerance":1.,"seed":72}

func on_apply(plan:Dictionary)->void:
    saved_plan=plan

func selectors(id:int)->void:
    var home:=HOME.new()
    root.add_child(home)
    home.theme=HOME.C.theme()
    home.size=Vector2(1400,800)
    home.page=Control.new()
    home.add_child(home.page)
    home.side=910.
    home.width_=490.
    home.config=config(id)
    home.model=home.config.aircraft
    home.fields=fields
    home.charts=profiles
    home.catalog=fleet.models
    home.aircraft_options=fleet.pilots
    if id in TASK.EXERCISES:
        home.config.opponent="B737-800"
        home.config.wingman="Tu-154"
    home._flight()
    var choose:=home.page.get_node("Scenario") as OptionButton
    check(choose.selected==id and choose.item_count==12,"missing task "+str(id))
    check(choose.get_item_text(id)==TASK.name_for(id),"plan locale")
    for role in TASK.roles(id):
        var option:=home.page.get_node("Scenario"+str(role).capitalize()) as OptionButton
        check(option!=null and option.selected>=0,"missing role "+role)
        if option==null:continue
        var pool:=TASK.participants(id,fleet.models,profiles)
        check(option.item_count==pool.size() and pool[option.selected]==home.config[role],"stale role "+role)
        if id in TASK.EXERCISES:check("Tu-154" not in pool and "A340-313" not in pool,"liner selectable")
        option.item_selected.emit(pool.size()-1)
        check(home.config[role]==pool.back(),"selection not applied "+role)
    choose.item_selected.emit(0)
    check(home.config.scenario==0,"switch back to free flight")
    home.free()

func presets(id:int)->void:
    var plan:=config(id)
    var original:=plan.duplicate(true)
    var library:=LIBRARY.new()
    root.add_child(library)
    library.theme=HOME.C.theme()
    library.size=Vector2(1300.,740.)
    library.save_path=folder.path_join(LABELS.locale+"-"+str(id)+".ini")
    library.apply_plan.connect(on_apply)
    library.setup(plan,{},fleet.pilots,fleet.models,fields,TASK.names(),835.,false,profiles)
    library._change_group(3)
    check(library.selected.scenario==id,"wrong group")
    check(library.body.get_node("MissionBrief").text==TASK.brief(id),"brief locale")
    check(library.body.get_node("MissionOwn").text.contains("+")==(id==TASK.FORMATION_BVR),"ally count")
    check(library.body.get_node("MissionOpposing").text.contains("+")==(id==TASK.FORMATION_BVR),"opponent count")
    var kinds:={}
    for entry in library.choices:
        kinds[entry.scenario]=true
        for role in TASK.roles(entry.scenario):
            check(profiles[entry[role]].role!="liner","airliner in exercise "+str(entry))
    check(kinds.size()==4 and kinds.has_all([8,9,10,11]),"exercise filter")
    var slot:=id%3
    library._store(slot)
    library.saved.clear()
    check(library.saved.load(library.save_path)==OK,"preset file")
    saved_plan={}
    library._load(slot)
    check(saved_plan.get("scenario")==id and saved_plan.get("opponent")=="J-8I","loaded mission")
    if id==TASK.FORMATION_BVR:
        check(saved_plan.wingman=="F-5A" and saved_plan.opposingWingman=="F-CK-1A","independent wingmen")
        var invalid:=saved_plan.duplicate()
        invalid.erase("opposingWingman")
        check(not library._available(invalid),"missing fourth participant")
        invalid.scenario=5
        check(library._available(invalid),"legacy intercept plan")
    check(plan==original,"editing a draft mutated the current flight")
    library.body.get_node("Filter5").pressed.emit()
    check(not library.choices.is_empty() and library.choices.all(func(row):return row.scenario in [9,10]),"BVR filter")
    library.body.get_node("Filter6").pressed.emit()
    check(not library.choices.is_empty() and library.choices.all(func(row):return row.scenario==11),"ACM filter")
    library.body.get_node("Filter2").pressed.emit()
    check(library.choices.all(func(row):return row.scenario==5 and row.has("opposingWingman")),"intercept filter")
    library.body.get_node("Filter1").pressed.emit()
    check(library.choices.any(func(row):return row.wingman=="B737-800" or row.opponent=="B737-800"),"civil formation")
    library.free()

func replay(id:int)->void:
    var plan:=config(id)
    plan.physicsHz=480
    var tape:=TAPE.new()
    var start:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":plan})))
    check(start.ok and start.tick==0,"mission start")
    if not tape.begin(plan,"check",false,folder,"",plan.physicsHz):
        check(false,tape.error)
        return
    var command:={"op":"frame","steps":12,"archive":true,"axes":{"roll":.12,"pitch":.07,"throttle":.58}}
    for i in 4:
        var text:String=sim.exchange(JSON.stringify(command,"",false,true))
        var frame:Dictionary=JSON.parse_string(text)
        tape.capture(frame,text,sim,command)
    tape.finish()
    if not tape.load_index(tape.path):
        check(false,tape.error)
        return
    var restored:=tape.rerun_config()
    check(restored.scenario==id and restored.physicsHz==480 and restored.opponent=="J-8I" and restored.opposingWingman=="F-CK-1A","ACR roles")
    var restarted:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":restored})))
    check(restarted.ok and restarted.peers==start.peers,"initial poses changed")
    for i in 4:
        var row:=tape.result(i)
        var solved:=TAPE.rerun_step(sim,row,true)
        check(solved.ok and solved.own.position==row.frame.own.position and solved.own.angles==row.frame.own.angles,
            "rerun drift at "+str(i))
        check(solved.peers==row.frame.peers,"changed peer frame "+str(i))
    if id==TASK.DUEL:
        tape.header.config.erase("duelLayout")
        var old:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":tape.rerun_config()})))
        check(old.ok and old.peers[0].position!=start.peers[0].position,"legacy start spacing")
    tape.finish()

func run()->void:
    if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))!=OK:quit(2);return
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):quit(2);return
    profiles=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    fields=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    fleet=INVENTORY.scan(info.aircraft,profiles,data)
    var wiki:=preload("res://wiki_catalog.gd").new()
    wiki.build(profiles,fleet.models)
    for language in ["zh_CN","zh_TW","en"]:
        LABELS.configure({"language":language})
        check(wiki.rows().any(func(row):return row[0]=="wiki/airExercises" and row[3].contains("BVR") and row[3].contains("ACM")),
            "missing handbook exercise")
        check(wiki.title_for("airExercises")==TASK.text("空中对抗场景","空中對抗場景","Air exercises"),"manual locale")
        for id in [8,9,10,11]:
            check(TASK.resolve_name(TASK.name_for(id))==id and not OVERLAY.briefing(id).is_empty(),"name or HUD")
            selectors(id)
            presets(id)
            await process_frame
    for id in [8,9,10,11]:replay(id)
    sim.close()
    print("air exercises ",counts," checks, ",errors," failures")
    quit(1 if errors else 0)
