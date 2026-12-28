# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the real installed inventory, aircraft guide and simulation.
## No graphic driver or saved pilot profile is required.
const ID:="A340-313"
const INVENTORY=preload("res://aircraft_inventory.gd")
const NAMES=preload("res://designations.gd")
const GUIDE=preload("res://aircraft_guide.gd")
const WIKI=preload("res://wiki_catalog.gd")
const HISTORY=preload("res://wiki_history.gd")
const GALLERY=preload("res://flight_gallery.gd")
const MISSIONS=preload("res://mission_library.gd")
const BAY=preload("res://bay.gd")
var sim:RefCounted
var errors:=0

func _initialize()->void:
    call_deferred("run")

func check(ok:bool,detail:String)->void:
    if not ok:
        errors+=1
        push_error(detail)

func run()->void:
    var data:=ProjectSettings.globalize_path("res://../data")
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim or not sim.open(data):
        quit(2)
        return
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var fleet:=INVENTORY.scan(info.aircraft,profiles,data)
    check(ID in fleet.models and ID not in fleet.pilots,"A340 inventory must be AI only")
    check(ResourceLoader.exists("res://generated/"+ID+".plan.res"),"Missing plan view")
    var names:=[]
    for language in ["zh-CN","zh-TW","en"]:
        NAMES.configure({"language":language,"localized_names":true})
        names.append(NAMES.full_name(ID))
    check(names==["空中客车 A340-313","空中巴士 A340-313","Airbus A340-313"],"A340 names "+str(names))
    NAMES.configure({"language":"zh-CN"})
    var wiki:=WIKI.new()
    wiki.build(profiles,[ID])
    check(ID in HISTORY.AIR and GUIDE.description(ID,profiles[ID])[2].contains("12"),"Model-specific guide")
    var equipment:Dictionary=wiki.equipment[ID]
    check(equipment[2]=="engine-CFM56-5C4" and equipment[3]=="weatherRadar","Engine and weather links")
    check(wiki.articles[equipment[2]].get("model","")=="engine","Missing CFM56-5C4 exhibit")
    var bay:=BAY.new()
    root.add_child(bay)
    bay.size=Vector2i(1024,640)
    for place in ["hangar","plan","guide"]:
        check(bay.inspect(sim,{"loadout":3},ID,0,profiles[ID],place),"Missing "+place)
        check(bay.frame.own.id==ID and bay.frame.own.legs.size()==4 and bay.frame.own.motors.size()==4,"Model replaced on "+place)
        check(bay.rig.parts.size()>35 and bay.rig.parts[35]!=null,"Missing centre part on "+place)
    bay.free()
    var guide:=GUIDE.new()
    root.add_child(guide)
    guide.size=Vector2(1280.,740.)
    guide.setup(ID,profiles[ID],sim,false,equipment,true,0,{},[],data)
    check(is_instance_valid(guide.stage.rig) and guide.stage.frame.own.id==ID,"Aircraft guide preview")
    guide.free()
    var library:=MISSIONS.new()
    library.profiles=profiles
    library.fleet=["F-20",ID]
    library.pilots=["F-20"]
    library.fields=[{}]
    library.filters={"models":["F-20",ID],"bases":[0],"group":0,"page":0,"picked":{}}
    library._candidates()
    var formation:Dictionary={}
    for mission in library.choices:
        check(mission.aircraft!=ID,"A340 offered as a pilot seat")
        if mission.scenario==4 and mission.get("wingman","")==ID:formation=mission.duplicate()
        if mission.scenario in [5,8]:check(mission.get("opponent","")!=ID,"Combat generator selected a passenger liner")
    library.free()
    if formation.is_empty():
        push_error("Missing AI formation")
        quit(3)
        return
    var packet:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":formation})))
    check(packet.get("ok",false),"Formation rejected")
    packet=JSON.parse_string(sim.exchange('{"op":"frame","steps":8}'))
    var found:=0
    for peer in packet.get("peers",[]):
        if peer.id!=ID:continue
        found+=1
        check(peer.motors.size()==4 and peer.legs.size()==4 and peer.strutMotion.size()==4,"Four-engine AI/gear data")
    check(found==1 and GALLERY.subjects(packet,{}).has("air:"+ID),"Gallery did not recognize the AI aircraft")
    var refused:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":{"aircraft":ID,"scenario":0}})))
    check(not refused.get("ok",false),"Unimplemented pilot seat exposed")
    print(ID," names ",names," cabin/guide/equipment/formation peers ",found," errors ",errors)
    sim.close()
    await process_frame
    quit(0 if errors==0 else 1)
