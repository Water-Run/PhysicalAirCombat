# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run headless with exported models and a FlightRuntime extension.
const EDIT=preload("res://sandbox.gd")
const TAPE=preload("res://flight_tape.gd")
const HOME=preload("res://home.gd")
const PAUSE=preload("res://pause_sheet.gd")
var data:String
var fleet:Dictionary
var fields:Array
var checked:=0

func _initialize()->void:
    call_deferred("_run")

func editor(plan:Dictionary,draft:Dictionary)->EDIT:
    var page:=EDIT.new()
    root.add_child(page)
    page.size=Vector2(1280,736)
    page.data_root=data
    page.atlas_image=ImageTexture.create_from_image(Image.create(901,601,false,Image.FORMAT_RF))
    page.pilots=["F-15C"]
    page.environment.plan=plan.duplicate(true)
    page.setup(draft,["F-15C"],fields,fleet,false)
    return page

func verify(ok:bool,what:String)->bool:
    checked+=1
    if not ok:
        push_error("Trial environment: "+what)
        quit(2)
    return ok

func _run()->void:
    var args:=OS.get_cmdline_user_args()
    data=args[0] if not args.is_empty() else ProjectSettings.globalize_path("res://../data")
    fleet=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    fields=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    var point:={"latitude":25.65,"longitude":119.15,"heading":37.25,"height":4800.,"speed":190.}
    var plan:={"aircraft":"F-15C","scenario":0,"runway":0,"airStart":point,"weather":3,"hour":7.25,
        "seed":37,"weatherSeed":91,"cover":.78,"rain":.4,"humidity":85.,"wind_east":5.,"wind_north":-4.,
        "pressure_msl":993.,"temperature":18.,"loadout":3,"fuel":.65,"day":205}
    var original:=plan.duplicate(true)
    var draft:=plan.duplicate(true)
    draft.merge({"testFuel":65.,"trialSpeed":.25})
    var page:=editor(plan,draft)
    var cfg:=page.conditions()
    if not verify(cfg.has("airStart") and cfg.airStart.heading==point.heading and not cfg.airStart.has("height"),"trial pose independence"):return
    if not verify(cfg.weather==3 and cfg.temperature==18. and cfg.weatherSeed==91 and cfg.hour==7.25,"initial observed conditions"):return
    if not verify(not page.panel.get_node("LaunchTrial").disabled and absf(page.initial.state.agl-cfg.testHeight)<.1 and absf(page.initial.own.angles[2]-point.heading)<.02,"native low AGL map entry"):return
    page._apply(38)
    cfg=page.conditions()
    if not verify(page.environment.weather_locked and not cfg.has("temperature") and not cfg.has("rain") and not cfg.has("cover"),"dedicated weather clears observations"):return
    page._apply(17)
    if not verify(not page.conditions().has("airStart") and absf(page.initial.own.position[0]-24.)<.0001 and not page.environment.reason.is_empty(),"water fallback"):return
    var water:={"latitude":24.1,"longitude":120.,"heading":91.75}
    if not verify(page.configure({"changes":{"airStart":water}}).ok and absf(page.initial.own.position[0]-24.1)<.0001,"water point"):return
    if not verify(not page.configure({"changes":{"airStart":point}}).ok,"reject land for water trial"):return
    page._apply(23)
    cfg=page.conditions()
    if not verify(cfg.has("wind_east") and cfg.weather==3 and cfg.airStart.heading==point.heading,"ordinary conditions restored"):return
    if not verify(page.initial.peers.size()==1 and absf(page.initial.peers[0].angles[2]-217.25)<.1,"pair bearing"):return
    page._phase(4,false)
    if not verify(page.location_button.disabled and not page.conditions().has("airStart") and page.conditions().has("testFinalDistanceM"),"final on runway"):return
    page._phase(0,false)
    if not verify(page.conditions().has("airStart"),"return to map after final"):return
    page._apply(7)
    var edit:=page.configure({"changes":{"testPitch":5.2,"testFuel":68.}})
    if not verify(edit.ok and plan==original,"draft isolation"):return
    page.free()
    plan.erase("airStart")
    plan.startPreset="map"
    plan.startPoint=point.duplicate()
    plan.startPoint.heading=178.
    plan.hour=9.5
    plan.runway=2
    plan.weather=1
    for k in EDIT.ENVIRONMENT.OBSERVATIONS:plan.erase(k)
    page=editor(plan,draft)
    cfg=page.conditions()
    if not verify(cfg.airStart.heading==178. and cfg.weather==1 and cfg.hour==9.5 and cfg.runway==2 and not cfg.has("wind_east"),"reopen follows plan without stale measurements"):return
    if not verify(cfg.testPitch==5.2 and draft.testFuel==68.,"reopen keeps dedicated controls"):return
    if not verify(page.configure({"changes":{"weather":2,"hour":21.25,"runway":4}}).ok,"local overrides"):return
    page.free()
    plan.runway=6
    plan.hour=12.
    plan.weather=4
    page=editor(plan,draft)
    cfg=page.conditions()
    if not verify(cfg.runway==4 and not cfg.has("airStart") and cfg.weather==2 and cfg.hour==21.25,"locked overrides after re-entry"):return
    page._follow_plan()
    if not verify(page.conditions().airStart.heading==178. and draft.runway==6 and draft.hour==12. and draft.weather==4,"restore follow"):return
    page.location_button.pressed.emit()
    var picker:Control=page.get_node("StartPointMap")
    if not verify(picker.fields.size()==1 and picker.fields.has("heading") and not picker.confirm.disabled,"trial map controls"):return
    var at:Vector2=picker._point()+Vector2(-40.,5.)
    for down in [true,false]:
        var click:=InputEventMouseButton.new()
        click.button_index=MOUSE_BUTTON_LEFT
        click.position=at
        click.pressed=down
        picker.point_event(click)
    picker.fields.heading.value=53.75
    picker.fields.heading.get_line_edit().text="53.75"
    picker.refresh()
    var selected:Dictionary=picker.draft.duplicate()
    if not verify(selected.longitude!=point.longitude and not picker.blocked,"map click accepted"):return
    picker.confirm.pressed.emit()
    cfg=page.conditions()
    if not verify(is_equal_approx(cfg.airStart.longitude,selected.longitude) and is_equal_approx(cfg.airStart.heading,53.75) and absf(page.initial.own.position[1]-selected.longitude)<.00001,"picker changed live pose"):
        print("Picker differences ",cfg.airStart.longitude-selected.longitude," / ",cfg.airStart.heading-53.75," / ",page.initial.own.position[1]-selected.longitude)
        return
    var clock:LineEdit=page.settings.get_node("TrialClock")
    clock.text="23:17:06"
    clock.focus_exited.emit()
    if not verify(roundi(draft.hour*3600.)==83826,"clock entry"):return
    clock.text="24:07"
    clock.focus_exited.emit()
    if not verify(clock.text=="23:17:06","bad clock rejected"):return
    page._apply(3)
    cfg=page.conditions()
    if not verify(page.path.get("rehearsed",false) and cfg.testRunIn,"map rehearsal"):return
    var result:Dictionary=JSON.parse_string(page.runtime.exchange(JSON.stringify({"op":"start","config":cfg})))
    if not verify(result.get("ok",false) and result.own.position==page.initial.own.position and result.own.angles==page.initial.own.angles,"preview equals launch"):return
    var tape:=TAPE.new()
    if not verify(tape.begin(cfg,"qa",false,"user://trial-tests","",540),"archive header"):return
    var file:=FileAccess.open(tape.path,FileAccess.READ)
    file.get_32()
    var saved:Dictionary=JSON.parse_string(file.get_pascal_string())
    file.close()
    tape.finish()
    tape.header=saved
    var replay:=tape.rerun_config()
    if not verify(replay.testRunIn==true and absf(replay.airStart.longitude-cfg.airStart.longitude)<1.e-10 and is_equal_approx(replay.hour,cfg.hour) and replay.weatherSeed==cfg.weatherSeed,"replay configuration"):return
    var again:Dictionary=JSON.parse_string(page.runtime.exchange(JSON.stringify({"op":"start","config":replay})))
    if not verify(again.get("ok",false) and again.own.position==result.own.position and again.objects==result.objects,"rerun geometry"):return
    page.free()
    print("Native trial environment OK: ",checked," checks")
    quit(0)
