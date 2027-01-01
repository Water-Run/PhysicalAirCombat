# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run with --headless after baking the fleet. The ordinary path uses real
## catalogue rows, meshes, native trial previews, archived results and inputs.
const C=preload("res://carbon.gd")
const N=preload("res://designations.gd")
const EDITOR=preload("res://sandbox.gd")
const STORES=preload("res://trial_stores.gd")
const MANUAL=preload("res://store_manual.gd")
const TAPE=preload("res://flight_tape.gd")
var lib:RefCounted
var stores:=STORES.new()
var checks:=0
var failed:=0
var sent:Dictionary={}
var data:=ProjectSettings.globalize_path("res://../data")
var profiles:Dictionary
var fields:Array

func _initialize()->void:
    call_deferred("_run")

func check(good:bool,reason:String)->bool:
    checks+=1
    if not good:
        failed+=1
        push_error("Trial selector: "+reason)
    return good

func _new_editor(book:STORES,config:Dictionary)->EDITOR:
    var page:=EDITOR.new()
    page.data_root=data
    page.stores=book
    page.pilots=["F-20"]
    root.add_child(page)
    page.theme=C.theme()
    page.size=Vector2(1344,722)
    page.run_trial.connect(func(actual:Dictionary): sent=actual)
    page.setup(config,["F-20"],fields,profiles,false)
    return page

func _choose(menu:OptionButton,code:int)->bool:
    for i in menu.item_count:
        if menu.get_item_metadata(i)!=code:continue
        menu.select(i)
        menu.item_selected.emit(i)
        return true
    return check(false,"choice not found %d"%code)

func _select_route(page:EDITOR,preset:int,contact:bool,kind:String)->void:
    page._apply(preset)
    var menu:OptionButton=page.settings.get_node("TrialType")
    var codes:=[]
    for i in menu.item_count:
        var id:=int(menu.get_item_metadata(i))
        codes.append(id)
        var actual:String=stores.entries[id].kind
        check(kind=="any" or (contact and actual in ["fragment","rod"]) or
              (not contact and actual==kind),"mixed family "+str(id))
        var text:=menu.get_item_text(i)
        check(text.begins_with(N.store_title(id)),"untranslated entry "+str(id))
        if contact or kind=="any":
            check(text.ends_with(STORES.LABELS[actual]),"missing mixed-mode category")
    var expected:=[]
    for id in stores.entries:
        var item:Dictionary=stores.entries[id]
        if kind!="any" and (item.kind=="unknown" or (not contact and item.kind!=kind)):continue
        expected.append(id)
    if not check(codes==expected,"picker omissions "+str(preset)):return
    var default_id:=stores.preferred(int(EDITOR.PRESETS[preset][1]),contact)
    check(menu.get_item_metadata(menu.selected)==default_id,"group default "+str(preset))
    for code:int in codes:
        if not _choose(menu,code):return
        var row:Dictionary=stores.entries[code]
        var config:=page.conditions()
        var actual_mode:=5 if kind=="any" else 3 if row.kind=="fragment" else 4
        check(config.testWeapon==code and config.sandbox==actual_mode and config.testContact==contact,
            "wrong config "+str(config))
        if not check(not page.panel.get_node("LaunchTrial").disabled,"blocked "+str(code)+" "+page.summary.text):return
        check(page.preview.visible and int(page.path.model)==code and page.other_id=="store-%d"%code,
            "wrong preview "+str(code))
        check(page.initial.objects.size()==1 and int(page.initial.objects[0].type)==code,"wrong native model "+str(code))
        check(page.settings.get_node("TrialFamily").text.contains(row.family),"family display")
        check(page.summary.text.contains(N.store_title(code)) and
            page.summary.text.contains(STORES.effect(actual_mode,contact)),"summary")
        sent.clear()
        page.panel.get_node("LaunchTrial").pressed.emit()
        if not check(sent==config,"command mismatch "+str(code)):return
        var first:Dictionary=JSON.parse_string(lib.exchange(JSON.stringify({"op":"start","config":sent})))
        if not check(first.get("ok",false) and first.objects.size()==1 and int(first.objects[0].type)==code,
                "runtime mismatch "+str(code)):return
        if preset==6:
            _inert_trial(config)
            if code==default_id:
                var miss:=config.duplicate(true)
                miss.testVertical=.55
                _inert_trial(miss,false)
    page.panel.get_node("RestoreTrial").pressed.emit()
    check(page.conditions().testWeapon==default_id,"reset did not restore preset "+str(preset))

func _record(config:Dictionary,legacy:bool)->void:
    var trace:=TAPE.new()
    var recorded:Dictionary={} if legacy else stores.snapshot(config)
    # Old sessions could contain a preset label inconsistent with the
    # missile. Playback must show the recorded objects without a new start.
    var archived:=config.duplicate(true)
    if legacy:archived.sandbox=4 if config.sandbox==3 else 3
    if not check(trace.begin(archived,"selector-check",false,"user://trial-selector","",480,recorded),
                 "open tape"):return
    var raw:String=lib.exchange(JSON.stringify({"op":"start","config":config,"archive":true}))
    var first:Dictionary=JSON.parse_string(raw)
    trace.capture(first,raw,lib,{"op":"start","config":config})
    trace.finish()
    var viewer:=TAPE.new()
    if not check(viewer.load_index(trace.template+".acr"),"read tape"):return
    var copy:=viewer.rerun_config()
    var saved:Dictionary=viewer.result(0).frame
    check(saved.own.id==first.own.id and saved.objects==first.objects,"first packet changed")
    check(copy.sandbox==archived.sandbox and copy.testWeapon==config.testWeapon and
        copy.testContact==config.testContact and not copy.has("trialStore"),"rerun parameters changed")
    var note:=STORES.replay_note(viewer.header)
    check(note.contains(N.store_title(config.testWeapon)),"model missing in playback")
    if legacy:check(note.contains("未记录"),"legacy replay inferred new equipment data")
    else:check(note.contains(recorded.family) and note.contains(STORES.mass(recorded)),"missing archived fields")
    viewer.finish()

func _inert_trial(config:Dictionary,expected:=true)->void:
    var packet:Dictionary=JSON.parse_string(lib.exchange(JSON.stringify({"op":"start","config":config})))
    if not check(packet.get("ok",false),"inert start"):return
    var contact:=false
    for i in 20:
        packet=JSON.parse_string(lib.exchange('{"op":"frame","steps":24}'))
        if not check(packet.get("ok",false),"inert step"):return
        for event in packet.events:
            check(event.key not in ["direct","proximity"],"unexpected detonation of an inert item")
            if event.key in ["inert_contact","inert_exit","ricochet"]:contact=true
    check(contact==expected,"inert contact mismatch for %d at vertical offset %.2f"%[config.testWeapon,config.testVertical])

func _native_matrix(page:EDITOR)->void:
    page._apply(45)
    var allowed:=0
    var rejects:=0
    for code in stores.entries:
        for trial in [[3,false],[4,false],[3,true],[4,true],[5,false]]:
            var cfg:=page.conditions()
            cfg.testWeapon=code
            cfg.sandbox=trial[0]
            cfg.testContact=trial[1]
            var valid:=stores.matches(cfg)
            for op in ["trial_path","start"]:
                var res:Dictionary=JSON.parse_string(lib.exchange(JSON.stringify({"op":op,"config":cfg})))
                check(bool(res.get("ok",false))==valid,"%s family check %s %s"%[op,code,trial])
            if valid:allowed+=1
            else:rejects+=1
    print("Trial matrix ",allowed," accepted, ",rejects," blocked")

func _missing_id(page:EDITOR)->void:
    var draft:=page.draft.duplicate(true)
    var fragment:=stores.preferred(STORES.FRAGMENT,false)
    draft.testWeapon=stores.preferred(STORES.ROD,false)
    var blocked:=_new_editor(stores,draft)
    var choices:OptionButton=blocked.settings.get_node("TrialType")
    check(not blocked.preview.visible and not choices.disabled and choices.selected<0,"changed family auto-selected")
    sent.clear()
    blocked.panel.get_node("LaunchTrial").pressed.emit()
    check(sent.is_empty(),"obsolete weapon passed to runtime")
    _choose(choices,fragment)
    check(blocked.preview.visible and blocked.conditions().testWeapon==fragment,"valid replacement not accepted")
    # A stale pose cache must be revalidated before dispatch.
    blocked.path.model=-1
    blocked.panel.get_node("LaunchTrial").pressed.emit()
    check(sent.is_empty(),"stale trajectory sent to runtime")
    blocked.panel.get_node("LaunchTrial").pressed.emit()
    check(sent.get("testWeapon")==fragment,"model did not recover")
    blocked.free()

func _manual(id:int)->void:
    var page:=MANUAL.new()
    root.add_child(page)
    page.size=Vector2(1050,840)
    var row:Dictionary=stores.entries[id]
    page.setup(MANUAL.TYPES.find(id),[],false,{},[],[],row,lib)
    var first:Array=page.sections[0]
    check(first[2].contains(row.family) and first[2].contains(STORES.source_note(row)),
        "handbook data "+str(id))
    check(first[1].any(func(cell:Array):return cell[1]=="战斗部总质量" and cell[2]==STORES.mass(row)),
        "handbook mass "+str(id))
    check(page.titles[1]==("展品说明" if id in [32,33,34] else "演示"),"moved exhibit")
    check(page.titles.count("演示")==1,"missing demo "+str(id))
    if id in [32,33,34]:
        page.show_section(page.titles.find("演示"))
        check(page.panel.has_node("ExhibitOrbit") and page.plate==null and not page.lab.enabled,"ground exhibit should only demonstrate geometry")
    var tab:=page.titles.find("战斗部")
    if not check(tab>1 and tab<page.titles.find("适用机型"),"missing payload display"):
        page.free()
        return
    page.show_section(tab)
    var panel:=page.payload_board
    if not check(panel!=null and panel.record.get("ok",false) and not panel.shapes.is_empty(),"payload samples "+str(id)):
        page.free()
        return
    var initial:=panel.record.duplicate(true)
    if row.kind=="unknown":
        check(panel.modes[0].disabled and panel.modes[1].disabled and initial.outcome=="inert","unverified burst")
    else:
        check(initial.outcome=="proximity" and initial.contactWorkJ==0. and initial.burstWorkJ>0.,"proximity "+str(id))
        check(initial.has("arc")==(row.kind=="rod"),"displayed false rod ring")
        check(initial.separated and initial.casing.size()==2 and page.cut_parts.size()==2,"unowned shell")
        check(page.cut_parts[0].visible and page.cut_parts[1].visible and not page.specimen.visible,"whole body duplicated")
        var left:float=initial.casing[0][3]
        var right:float=initial.casing[1][3]
        var z0:float=page.cut_parts[0].position.z
        var z1:float=page.cut_parts[1].position.z
        check(absf(z0*left+z1*right)<.0001 and z1>z0,"unbalanced exploded view")
        page.expand_shell.pressed.emit()
        check(absf(page.cut_parts[0].position.z)<absf(z0),"inspection gap did not close")
        page.expand_shell.pressed.emit()
        panel.clock_slider.value=.21
        check(page.specimen.visible and not page.cut_parts[0].visible,"split before contact")
        panel.clock_slider.value=.99
        check(panel.elapsed_ms()>0. and not page.specimen.visible,"missing split after release")
        panel.altitude.pressed.emit()
        check(panel.record.airJ<initial.airJ and panel.record.sourceJ==initial.sourceJ,"altitude changed source")
        panel.reset()
        check(panel.record==initial,"altitude did not reset")
        panel.modes[1].pressed.emit()
        check(panel.record.outcome=="direct" and panel.record.contactWorkJ>0.,"direct mode")
    panel.modes[2].pressed.emit()
    check(panel.record.outcome=="inert" and panel.record.sourceJ==0.,"inert mode")
    check(page.specimen.visible and not page.expand_shell.visible,"inert body left in pieces")
    panel.move_to(Vector2(0.,12.))
    check(panel.record.outcome=="miss" and panel.totals.is_empty(),"retained contacts after miss")
    panel.reset()
    check(panel.record==initial,"payload did not reset")
    panel.toggle()
    panel._process(.8)
    panel.toggle()
    var time:float=panel.state.phase
    panel._process(1.)
    check(time>0. and time==panel.state.phase,"payload not paused")
    var saved:=page.save_reader()
    page.show_section(0)
    page.restore_reader(saved)
    check(page.payload_board.state.phase==time and page.payload_board.state.paused,"payload history reset")
    page.free()

func _run()->void:
    lib=ClassDB.instantiate("FlightRuntime")
    if lib==null or not lib.open(data):quit(2);return
    profiles=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    fields=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    var info:Dictionary=JSON.parse_string(lib.exchange('{"op":"info"}'))
    var rows:Array=info.get("trialStores",[])
    stores.install(rows,info.guns)
    if not check(not stores.entries.is_empty(),"native catalogue unavailable"):
        lib.close()
        quit(2)
        return
    check(stores.entries.size()==rows.size(),"missing model assets or invalid ID")
    for row in stores.entries.values():
        if row.massKg<=0.:check(STORES.mass(row)=="未核实" and not row.massVerified,"unverified mass shown as zero")
        check(not row.source.is_empty(),"missing catalogue source")
        if row.kind=="unknown":
            check(not row.id in stores.choices(3,true) and not row.id in stores.choices(4,true),
                "unknown classification accepted for detonation")
    for kind in ["fragment","rod"]:
        var defaults:=rows.filter(func(row):return row.kind==kind and row.default)
        if not check(defaults.size()==1,"missing or duplicate default "+kind):quit(2);return
        check(stores.preferred(3 if kind=="fragment" else 4,false)==int(defaults[0].id),"default metadata")
    var config:={"aircraft":"F-20","scenario":0,"runway":0,"loadout":3,"testFuel":75.,"trialSpeed":.25,"hour":12.}
    var page:=_new_editor(stores,config)
    _native_matrix(page)
    for r in [[4,false,"fragment"],[14,false,"fragment"],[5,false,"rod"],[15,false,"rod"],
              [45,true,"contact"],[6,false,"any"],[16,false,"any"]]:
        _select_route(page,r[0],r[1],r[2])
        await process_frame
    page._apply(45)
    _choose(page.settings.get_node("TrialType"),stores.preferred(STORES.ROD,false))
    var contact:=page.conditions()
    _record(contact,false)
    page.free()
    page=_new_editor(stores,config)
    check(page.conditions()==contact and page.conditions().sandbox==4,"contact mode changed on return")
    page._apply(4)
    _missing_id(page)
    _record(page.conditions(),false)
    _record(page.conditions(),true)
    var previous:=page.conditions()
    page.free()
    for locale in N.LOCALES:
        N.configure({"language":locale,"naming":2})
        page=_new_editor(stores,config)
        var picker:OptionButton=page.settings.get_node("TrialType")
        check(page.conditions()==previous and picker.get_item_text(picker.selected)==N.store_title(previous.testWeapon),
            "page or language change lost selection")
        page.free()
    N.configure({"language":"zh_CN"})
    var unavailable:=STORES.new()
    unavailable.install([null,{},{"id":-1},{"id":1.5},rows[0],rows[0]])
    check(unavailable.entries.is_empty(),"invalid or conflicting catalogue")
    unavailable.install([])
    page=_new_editor(unavailable,config.duplicate(true))
    var button:Button=page.panel.get_node("LaunchTrial")
    check(button.disabled and not page.preview.visible and page.settings.get_node("TrialType").disabled,
        "empty catalogue fallback")
    sent.clear()
    button.pressed.emit()
    check(sent.is_empty(),"blocked model dispatched")
    page._apply(3)
    check(not page.panel.get_node("LaunchTrial").disabled and not page.conditions().has("testWeapon"),
        "gun trial depends on missile catalogue")
    page.free()
    for id in stores.entries:_manual(id)
    _gun_tapes()
    await process_frame
    lib.close()
    print("Trial selector ",stores.entries.size()," records, ",checks," checks, ",failed," failures")
    quit(0 if failed==0 else 1)

func _gun_tapes()->void:
    for g in [0,3,5,9,16]:
        var config:={"aircraft":"B737-800","sandbox":2,"testGun":g,"testRoundCount":3,"testRelative":325.,"testRange":60.}
        if g>0:config["testGunAir"]=g==5
        if g==9:config["testRoundKind"]=2
        if g==16:config["testRoundKind"]=0
        var saved:=stores.snapshot(config)
        var trace:=TAPE.new()
        if not check(trace.begin(config,"gun-check",false,"user://trial-selector","",480,saved),"gun tape"):continue
        var raw:String=lib.exchange(JSON.stringify({"op":"start","config":config,"archive":true}))
        var first:Dictionary=JSON.parse_string(raw)
        trace.capture(first,raw,lib,{"op":"start","config":config})
        trace.finish()
        var viewer:=TAPE.new()
        if not check(viewer.load_index(trace.template+".acr"),"read gun tape"):continue
        check(viewer.header.get("trialGun",{}).get("gun")==g,"lost gun identity")
        check(STORES.replay_note(viewer.header).contains(saved.name),"gun label not recorded")
        check(viewer.rerun_config().testGun==g and viewer.result(0).frame.objects==first.objects,"gun rerun")
        check(viewer.rerun_config().get("testGunAir")==config.get("testGunAir") and
              first.objects[0].airDrag==(g==5),"air motion changed on gun rerun")
        check(STORES.replay_note({"config":config})=="","filled absent gun from current catalogue")
        check(viewer.rerun_config().testRoundKind==first.objects[0].roundKind,"lost ammunition on rerun")
        check(STORES.replay_note(viewer.header).contains(STORES.round_name(int(first.objects[0].roundKind))),"missing round label")
        viewer.header.config.erase("testRoundKind")
        viewer.header.trialGun.erase("roundKind")
        check(viewer.rerun_config().testRoundKind==1,"legacy input changed projectile")
        viewer.finish()
