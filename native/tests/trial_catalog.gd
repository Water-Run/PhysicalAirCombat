# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const PAGE=preload("res://sandbox.gd")
const STORE=preload("res://trial_stores.gd")
const C=preload("res://carbon.gd")
var errors:=0

func _initialize()->void:
    call_deferred("run")

func check(ok:bool,reason:String)->void:
    if not ok:
        push_error(reason)
        errors+=1

func run()->void:
    var path:=ProjectSettings.globalize_path("res://../data")
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(path):quit(2);return
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var page:=PAGE.new()
    page.data_root=path
    page.stores=STORE.new()
    page.stores.install(info.trialStores)
    page.pilots=["F-20"]
    root.add_child(page)
    page.theme=C.theme()
    page.size=Vector2(1312,685)
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(path+"/airfields.json"))
    page.setup({"aircraft":"B737-800","runway":0,"loadout":3,"testFuel":75.,"trialSpeed":.25,"hour":14.},
        ["F-20","J-7G","B737-800","H-6N","MiG-29A"],fields,fleet,false)
    var done:={}
    for group in PAGE.GROUPS:
        for id in group[1]:
            check(not done.has(id),"duplicate trial %d"%id)
            var status:=page.configure({"preset":id})
            check(status.ok,"invalid preset %d  %s"%[id,status.get("error","")])
            if not status.ok:continue
            var config:=page.conditions()
            check(page.panel.get_node("trial_"+str(id)).get_rect().end.y<page.preview.position.y,"covered trial %d"%id)
            var launched:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":config})))
            check(launched.get("ok",false),"cannot launch %d"%id)
            if not launched.get("ok",false):continue
            var initial:Dictionary=page.initial
            check(initial.own.angles==launched.own.angles and initial.own.mechanism==launched.own.mechanism and
                initial.state.tas==launched.state.tas,"trial preview drift "+str(id))
            if id in [46,47]:
                check(config.fuel==(.18 if id==46 else 1.),"fuel control pair")
            if id in [49,50]:
                check(config.testBank==(-9. if id==49 else 9.) and config.fuel==.75,"crosswind pair or fuel leak")
            done[id]=true
            await process_frame
    check(done.size()==PAGE.PRESETS.size(),"catalogue count")
    var cannon_id:=PAGE.PRESETS.find_custom(func(p):return p[1]==2)
    var result:=page.configure({"preset":cannon_id,"changes":{"testGun":3}})
    check(result.ok and page.conditions().get("testGun",-1)==3,"trial gun not retained")
    var selector:=page.settings.get_node("TrialGun") as OptionButton
    check(selector!=null and selector.selected==3 and selector.item_count==info.guns.size(),"gun picker incomplete")
    if selector:
        selector.select(5)
        selector.item_selected.emit(5)
        check(page.initial.objects[0].gun==5 and page.conditions().testGun==5,"projectile did not change with selector")
    var malformed:=page.configure({"changes":{"testGun":info.guns.size()}})
    check(not malformed.ok and page.conditions().testGun==5,"bad gun changed trial")
    var setup:=page.configure({"changes":{"testGun":16,"testRoundKind":0,"testRelative":412.}})
    check(setup.ok and page.path.roundKind==3 and page.initial.objects[0].roundKind==3,"feed default")
    var kind:=page.settings.get_node("TrialRoundKind") as OptionButton
    for mode in [1,2,3,0]:
        kind.select(mode)
        kind.item_selected.emit(mode)
        var resolved:=3 if mode==0 else int(mode)
        check(page.initial.objects[0].roundKind==resolved and page.path.roundKind==resolved,"trial round divergence")
        check(page.conditions().testRelative==412.,"changing ammunition changed speed")
    page.settings.get_node("UseMuzzleSpeed").pressed.emit()
    check(page.conditions().testRelative==info.guns[16].speedMps,"muzzle shortcut")
    for value in [-1,4,2.5,true,"2"]:
        check(not page.configure({"changes":{"testRoundKind":value}}).ok,"invalid round accepted")
    check(not page.configure({"preset":4,"changes":{"testRoundKind":2}}).ok,"round leaked to missile test")
    var before:=page.draft.duplicate(true)
    var bad:=page.configure({"preset":53,"changes":{"testSink":45.,"testSpeed":32.}})
    check(not bad.ok and page.draft==before,"partial trial edit")
    page.free()
    sim.close()
    print("Independent trial starts ",done.size()," groups ",PAGE.GROUPS.size()," errors ",errors)
    quit(1 if errors else 0)
