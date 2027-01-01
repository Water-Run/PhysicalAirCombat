# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## UI/service contract independent of the external meshes. Run with
## --headless -s res://tests/loadout_ui.gd -- --qa in an isolated profile.
const HOME=preload("res://home.gd")
const FIT=preload("res://loadout.gd")
const C=preload("res://carbon.gd")
var h:=HOME.new()
var sim:RefCounted
var failed:=false

func _check(ok:bool,message:String)->bool:
    if not ok:
        failed=true
        push_error(message)
    return ok

func _pick(name:String,id:Variant)->bool:
    var field:=h.page.get_node_or_null(name) as OptionButton
    if not _check(field!=null and not field.disabled,"selector unavailable "+name):return false
    for index in field.item_count:
        if field.get_item_metadata(index)==id:
            field.select(index)
            field.item_selected.emit(index)
            return true
    return _check(false,"value %s absent from %s"%[id,name])

func _belt_layout(data:Dictionary)->void:
    var prior:=C.UI.language
    var sample:=data.duplicate(true)
    sample.guns[1].belt=3
    for tag in ["zh_CN","zh_TW"]+C.UI.DATA.LANGUAGES:
        C.UI.install(tag)
        for width in [320.,405.]:
            var body:=Control.new()
            root.add_child(body)
            var needed:=FIT.belt_fields(body,sample,0.,0.,width,func(_kind,_slot):pass)
            for i in sample.guns.size():
                var field:=body.get_node("GunBelt"+str(i)) as OptionButton
                var available:=field.size.x-field.get_theme_stylebox("normal").get_minimum_size().x-\
                    field.get_theme_icon("arrow").get_width()-field.get_theme_constant("h_separation")
                var face:=field.get_theme_font("font")
                var rendered:=C.UI.text(field.text)
                var measured:=face.get_string_size(rendered,HORIZONTAL_ALIGNMENT_LEFT,-1,field.get_theme_font_size("font_size"))
                _check(measured.x<=available,"round choice clipped in %s at %d"%[tag,width])
            var info:=body.get_node("BeltInventory") as Label
            var font:=info.get_theme_font("font")
            var px:=info.get_theme_font_size("font_size")
            for line in info.text.split("\n"):
                var ink:=font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,px)
                _check(ink.x<=info.size.x,"ammunition totals clipped in %s at %d"%[tag,width])
            var note:=body.get_child(-1) as Label
            _check(note.position.y>=info.position.y+info.size.y and
                   needed>=note.position.y+note.get_minimum_size().y,
                   "belt explanation clipped in %s at %d"%[tag,width])
            body.free()
    C.UI.install(prior)

func _belts()->void:
    if not _check(h.page.has_node("GunTab"),"missing gun tab"):return
    var original:=h._stores_for(h.config)
    h.page.get_node("GunTab").pressed.emit()
    for i in 2:
        var pick:=h.page.find_child("GunBelt"+str(i),true,false) as OptionButton
        if not _check(pick!=null and pick.item_count==4 and pick.selected==0,"missing belt choice"):return
        pick.select(3-i)
        pick.item_selected.emit(3-i)
    if not _check(h.config.get("gunBelts")==[3,2],"independent feeds coupled"):return
    var inventory:=h.page.find_child("BeltInventory",true,false) as Label
    if not _check(inventory!=null and "560" in inventory.text and "57.12 kg" in inventory.text,"belt inventory"):return
    var modified:=h._stores_for(h.config)
    if not _check(modified.stations==original.stations and modified.mass==original.mass,"belt changed rails"):return
    h._template(true)
    h._preset(0)
    if not _check(h.config.get("gunBelts")==[3,2],"rail preset cleared magazine"):return
    h._select_model("J-10A")
    if not _check(not h.config.has("gunBelts"),"gun configuration followed new aircraft"):return
    h._select_model("F-20")
    h._template(false)
    if not _check(h.config.get("gunBelts")==[3,2],"template lost magazine"):return
    var tape:=preload("res://flight_tape.gd").new()
    if not _check(tape.begin(h.config,"feed-test",false,"user://feed-qa","",120),"cannot record gun type"):return
    var raw:String=sim.exchange(JSON.stringify({"op":"start","config":h.config,"archive":true}))
    var first:Dictionary=JSON.parse_string(raw)
    tape.capture(first,raw,sim,{"op":"start","config":h.config})
    tape.finish()
    var viewer:=preload("res://flight_tape.gd").new()
    if not _check(viewer.load_index(tape.template+".acr"),"cannot read belt snapshot"):return
    var rerun:=viewer.rerun_config()
    if not _check(rerun.get("gunBelts")==[3,2] and typeof(rerun.gunBelts[0])==TYPE_INT,"replay belt types"):return
    var snapshot:Dictionary=viewer.result(0).frame
    if not _check(snapshot.state.combat.feeds[1].roundKind==2,"wrong feed on tape"):return
    viewer.finish()
    for i in 2:
        var field:=h.page.find_child("GunBelt"+str(i),true,false) as OptionButton
        field.select(0)
        field.item_selected.emit(0)
    if not _check(not h.config.has("gunBelts"),"default did not clear overrides"):return
    h.page.get_node("StationTab").pressed.emit()
    h._preset(3)
    print("Independent feed choices, templates and ACR playback passed")

func _initialize()->void:
    call_deferred("_run")

func _run()->void:
    if not "--qa" in OS.get_cmdline_user_args():
        push_error("Run the loadout test with -- --qa")
        quit(2)
        return
    var data:=ProjectSettings.globalize_path("res://../data")
    sim=ClassDB.instantiate("FlightRuntime")
    if not _check(sim!=null and sim.open(data),"runtime unavailable"):
        quit(2)
        return
    h.runtime=sim
    h.bay=preload("res://bay.gd").new()
    root.add_child(h.bay)
    root.add_child(h)
    h.charts=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    preload("res://performance.gd").install(data)
    var registry:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    var inventory:=HOME.INVENTORY.scan(registry.aircraft,h.charts,data)
    h.config={"aircraft":"F-20","loadout":3,"fuel":.5,"scenario":0,"runway":0}
    h.preferences={"palette":1,"accent":0,"naming":2,"mirror":true,"stats_mode":1,"backdrop":0}
    h.catalog=inventory.models
    h.aircraft_options=inventory.pilots
    h.theme=C.theme()
    h.section=6
    h.ready_ui=true
    h.size=Vector2(1600,900)
    h.model=h.config.aircraft
    h.redraw_page()
    _belts()
    _belt_layout(h._stores_for(h.config))
    var old:=[6,6,3,3,6,6]
    var migrated:=FIT.saved_stations("F-15C",old)
    _check(migrated==[0,0,3,3,6,6,6,6] and old==[6,6,3,3,6,6],"six-slot template mutation")
    _check(FIT.saved_stations("J-8I",[12,12,0,0,0,0])==[43,43,0,0,0,0],"legacy PL-2B fit")
    _check(FIT.saved_stations("J-12",[12,12,0,0,0,0])==[12,12,0,0,0,0],"migrated the early PL-2")
    _check(FIT.saved_stations("F-15C",[6,6,3,3,6,6,37,38])==[37,38,3,3,6,6,6,6],"Sparrow exchange lost a store")
    _check(FIT.saved_stations("F-20",old)==old,"legacy migration changed another aircraft")
    for row in [["F-15C",17,17],["MiG-29A",18,0],["J-7G",21,22],["F-20",19,19],["J-10A",24,25]]:
        if row[0] not in h.aircraft_options:continue
        if not _pick("LoadoutAircraft",row[0]):break
        var id:String=row[0]
        if not _check(h.model==id and h.config.aircraft==id and FIT.KEYS.all(func(key):return not h.config.has(key)),"carried stores to "+id):break
        if not _check(h.page.has_node("TankTab"),"missing tank tab "+id):break
        if not h.tank_page:h.page.get_node("TankTab").pressed.emit()
        if not _check(not h.external_percent.editable,"empty tank slider enabled"):break
        if not _pick("CenterTank",row[1]):break
        var before:Dictionary=h._stores_for(h.config)
        if not _check(before.centerTank==row[1] and h.external_value.editable,"centre selection "+id):break
        if row[2]>0:
            if not _pick("WingTank0",row[2]):break
            if not _check(h.page.get_node("WingTank1").disabled,"linked right selector "+id):break
        var full:Dictionary=h._stores_for(h.config)
        var a:=FIT.summary(full)
        var drag:=float(full.get("storesCd",-1.))
        if not _check(drag>0. and is_equal_approx(h.performance.estimate.stores_drag(),drag),"missing drag "+id):break
        if not _check(a.tanks==(3 if row[2] else 1) and is_equal_approx(a.capacity,a.fuel),"wrong mounted capacity "+id):break
        if id=="F-15C" and not _check(full.stations==before.stations and full.wingTanks==[17,17],"independent wing tanks changed rails"):break
        h.external_value.value=75.
        var loaded:Dictionary=h._stores_for(h.config)
        var b:=FIT.summary(loaded)
        if not _check(absf((a.total-b.total)-a.capacity*.25)<.01 and is_equal_approx(h.external_percent.value,75.),"fuel mass delta "+id):break
        if not _check(absf(h.performance.total-(h.charts[id].mass_empty_equipped_kg+h.charts[id].fuel_capacity_kg*.5+b.total))<.01,"double counted external fuel "+id):break
        if not _check(h.load_total.text=="%.1f kg"%b.total and h.load_balance.text.contains("%.1f kg"%b.fuel),"displayed mass "+id):break
        var ratios:=h.config.duplicate(true)
        h._template(true)
        h._preset(3)
        if not _check(FIT.KEYS.all(func(key):return not h.config.has(key)),"preset retained tank "+id):break
        h._template(false)
        var restored:=h._stores_for(h.config)
        if not _check(restored.centerTank==row[1] and restored.wingTanks==loaded.wingTanks and restored.stations==loaded.stations and restored.externalFuel==.75,"template roundtrip "+id):break
        var malformed:=h.config.duplicate(true)
        malformed.centerTank=18 if id=="F-15C" else 17
        if not _check(not FIT.matches(malformed,h._stores_for(malformed)),"foreign tank admitted "+id):break
        h.external_percent.value=0.
        var empty_fit:=h._stores_for(h.config)
        var bare:=FIT.summary(empty_fit)
        if not _check(is_equal_approx(drag,empty_fit.storesCd) and is_equal_approx(drag,h.performance.estimate.stores_drag()),"tank shape changed with filling "+id):break
        if not _check(absf(b.total-bare.total-b.fuel)<.01 and bare.fuel==0. and bare.dry==b.dry,"dry tank mass "+id):break
        if id=="J-10A" and not _check(absf(b.fuel-2370.)<.01,"J-10A tank capacity"):break
        var start:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":ratios})))
        if not _check(start.get("ok",false) and absf(start.own.externalFuelKg-b.fuel)<.02,"flight mismatch "+id):break
        if not _check(absf(start.own.storesCd-drag)<.000001,"preview and flight drag differ "+id):break
        print("Tank verified ",id,"  stores Cd ",drag,"  full kg ",a.total,"  75% kg ",b.total,"  dry kg ",bare.total,"  external fuel ",start.own.externalFuelKg)
        await process_frame
    h.bay.queue_free()
    h.queue_free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
