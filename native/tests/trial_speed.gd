# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Verify real controls against the SI launch contract with and without overrides.
const PAGE=preload("res://sandbox.gd")
const SPD=preload("res://airspeed_units.gd")
const C=preload("res://carbon.gd")
var page:=PAGE.new()
var failures:=0
var count:=0
var launch:Dictionary={}

func _initialize()->void:
    call_deferred("run")

func check(ok:bool,why:String)->void:
    count+=1
    if not ok:
        push_error(why)
        failures+=1

func enter(key:String,typed:String,expected:float)->void:
    var box:SpinBox=page.number_boxes[key]
    box.get_line_edit().text=typed
    box.apply()
    check(absf(page.conditions()[key]-expected)<1.e-6,key+" entered "+typed+" got "+str(page.draft[key]))

func run()->void:
    var path:=ProjectSettings.globalize_path("res://../data")
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(path):quit(2);return
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(path+"/airfields.json"))
    page.stores.install(info.trialStores)
    page.data_root=path
    root.add_child(page)
    page.theme=C.theme()
    page.size=Vector2(1312,685)
    page.run_trial.connect(func(cfg):launch=cfg)
    page.setup({"scenario":0,"aircraft":"B737-800","runway":0,"loadout":3,"testFuel":75.,"trialSpeed":.25,"hour":14.},
        ["J-7G","B737-800"],fields,fleet,false)
    var pair:=page.configure({"preset":23,"changes":{"testSpeed":149.413234,"testPeer":"J-7G","testPeerSpeed":179.859238}})
    check(pair.ok and not pair.values.has("testRelative") and "kt" in pair.status and "km/h" in pair.status,"mixed units in paired caption")
    var original:=page.conditions()
    for mode in [0,1,2,1,2,0]:
        SPD.preference=mode
        page._refresh()
        for key in ["testSpeed","testPeerSpeed"]:
            var box:SpinBox=page.number_boxes[key]
            var id:String=original.aircraft if key=="testSpeed" else original.testPeer
            check(page.speed_labels[key].text.ends_with(SPD.unit(id)),key+" title")
            check(absf(box.value-original[key]*SPD.factor(id))<.0051,key+" conversion")
            check(absf(box.get_line_edit().text.to_float()-box.value)<.00001,key+" edit buffer")
            box.apply()
        check(page.conditions()==original,"unit change altered SI conditions")
    enter("testSpeed","360",185.2)
    enter("testPeerSpeed","720",200.)
    enter("testSink","-0.25",-.25)
    enter("testPeerSink","1.5",1.5)
    page._start()
    check(launch==page.conditions() and absf(launch.testSpeed-185.2)<1.e-6,"launch altered typed speeds")
    page._value("aircraft","J-7G")
    page._value("testPeer","B737-800")
    check(page.speed_labels.testSpeed.text.ends_with("km/h") and page.speed_labels.testPeerSpeed.text.ends_with("kt"),"aircraft switch")
    check(absf(page.number_boxes.testSpeed.value-666.72)<1.e-6,"switch drift")
    enter("testPeerSpeed","0",25.)
    enter("testPeerSpeed","10000",470.)
    var relative:=page.configure({"aircraft":"B737-800","preset":4,"changes":{"testRelative":321.12345}})
    check(relative.ok and relative.values.testRelative==321.12345,"SI relative entry")
    enter("testRelative","540",277.8)
    SPD.preference=1
    page._refresh()
    check(absf(page.number_boxes.testRelative.value-1000.08)<1.e-6,"relative override")
    enter("testRelative","1080",300.)
    SPD.preference=0
    check_auxiliary(fleet,fields)
    check_landing()
    page.free()
    sim.close()
    print("Trial speed checks ",count," failures ",failures)
    quit(1 if failures else 0)

func check_auxiliary(fleet:Dictionary,fields:Array)->void:
    for id in ["B737-800","J-7G"]:
        var tips:=preload("res://flight_tips.gd").new()
        tips.populate({},[fields[0]],id)
        for title in ["风向练习","转弯练习","回放读数"]:
            check(SPD.unit(id) in tips.groups[title][0],title+" "+id)
        var card:=preload("res://performance_card.gd").new()
        root.add_child(card)
        card.size=Vector2(440.,600.)
        card.configure(fleet[id],0.,.5,2,0.,-1.,id)
        var picker:OptionButton=card.get_node("SampleSpeed")
        check(picker.get_item_text(2)==SPD.format_speed(200.,id),"performance selector "+id)
        picker.item_selected.emit(4)
        check(card.sample_speed==300.,"performance SI "+id)
        card.free()
        var guide:=preload("res://aircraft_guide.gd").new()
        root.add_child(guide)
        guide.panel=Control.new()
        guide.add_child(guide.panel)
        guide.span=900.
        guide.story_code=id
        guide.performance.setup(fleet[id],0.)
        guide._compute_panel()
        var initial_q:String=guide.lab_readings[0].text
        guide.lab_sliders.speed.value=250.
        check(guide.lab_values.speed==250. and guide.lab_readings[0].text!=initial_q,"manual dynamic pressure "+id)
        check(has_label(guide.panel,SPD.format_speed(250.,id)),"manual slider "+id)
        guide.free()

func has_label(view:Control,expected:String)->bool:
    for item in view.get_children():
        if item is Label and item.text==expected:return true
    return false

func check_landing()->void:
    var lab:=preload("res://landing_lab.gd").new()
    root.add_child(lab)
    lab.size=Vector2(900.,200.)
    var record:=lab.initial()
    lab.open(page.studio,page.data_root,record)
    var id:String=page.studio.rig.id
    check(has_label(lab,SPD.format_speed(76.,id)),"landing default")
    lab.sliders.speed.value=88.
    lab.sliders.sink.value=2.5
    check(has_label(lab,SPD.format_speed(88.,id)) and has_label(lab,"2.5 m/s"),"landing slider display")
    check(record.draft.speed==88. and record.draft.sink==2.5,"landing SI")
    lab.free()
