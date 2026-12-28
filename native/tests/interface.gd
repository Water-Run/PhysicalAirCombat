# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## --qa --offline --interface-qa. Exercise real nodes after both synchronous
## and deferred page construction. All choices stay in the QA profile.
const C=preload("res://carbon.gd")
const N=preload("res://designations.gd")
var qa:Node
var app:Node
var h:Control

func _contrast(a:Color,b:Color)->float:
    var x:=a.srgb_to_linear().get_luminance()+.05
    var y:=b.srgb_to_linear().get_luminance()+.05
    return maxf(x,y)/minf(x,y)

func _button(b:Button)->bool:
    for state in ["normal","hover","pressed","disabled"]:
        var style:=b.get_theme_stylebox(state) as StyleBoxFlat
        if not qa.ensure(style!=null,"missing button style "+b.name):return false
        var ink:=b.get_theme_color("font_color" if state=="normal" else "font_"+state+"_color")
        var ratio:=_contrast(ink,C.PANEL.blend(style.bg_color))
        if not qa.ensure(ratio>=(3. if state=="disabled" else 4.5),"contrast %s %s %.2f"%[b.name,state,ratio]):return false
    return true

func _shot(tag:String,frames:=4)->void:
    await qa.grab(("light-" if C.LIGHT else "dark-")+tag,frames)

func run(workflow:Node)->void:
    qa=workflow
    app=qa.app
    h=app.home
    if "--interface-flight-qa" in app.arguments:
        await _flight_route()
        return
    var source:Dictionary=app.selection.duplicate(true)
    var saved:Dictionary=app.preferences.duplicate(true)
    app.preferences.language="zh_CN"
    for day in [true,false]:
        app.preferences.palette=1 if day else 0
        app.preferences.accent=4 if day else 1
        app._save_settings()
        if not qa.ensure(not app.command_console.visible,"console visible before opening"):return
        h.redraw_page()
        h._navigate(0)
        if not qa.ensure(C.LIGHT==day and C.BLUE==C.ACCENTS[app.preferences.accent],"active color scheme"):return
        if not qa.ensure(_contrast(C.PALE,C.PANEL)>4.5 and _contrast(C.MUTED,C.PANEL)>4.5,"text contrast"):return
        var picker:Button=h.page.get_node("MapPicker")
        if not qa.ensure(picker.icon_alignment==HORIZONTAL_ALIGNMENT_CENTER,"map icon alignment"):return
        if not _button(picker) or not _button(h.primary):return
        await _shot("home",12)
        picker.pressed.emit()
        await _shot("map-picker")
        h.page.get_node("MapPicker").pressed.emit()
        h._navigate(9)
        var trial=h.page.get_node("Sandbox")
        if not _button(trial.panel.get_node("group_0")) or not _button(trial.panel.get_node("group_1")):return
        await _shot("sandbox",7)
        if not qa.ensure(trial.studio.rig.last_pose.gear>.99 and trial.studio.rig.last_pose.legs.min()>.99,"preview gear not deployed"):return
        var mechanism:Array=trial.studio.rig.last_pose.mechanism
        var gear:OptionButton=trial.settings.get_node("TrialGear")
        if not qa.ensure(gear.selected==1 and gear.text=="放下" and trial.conditions().testGear,"gear selector does not match landing preset"):return
        gear.select(0)
        gear.item_selected.emit(0)
        if not qa.ensure(gear.text=="收起" and not trial.conditions().testGear,"gear selector does not match launch config"):return
        if not qa.ensure(trial.studio.rig.last_pose.gear<.01 and trial.studio.rig.last_pose.legs.max()<.01 and trial.studio.rig.last_pose.mechanism!=mechanism,"gear switch left stale legs or doors"):return
        await _shot("sandbox-up")
        var engine:OptionButton=trial.settings.get_node("TrialEngine")
        engine.select(1)
        engine.item_selected.emit(1)
        if not qa.ensure(engine.text=="关闭" and trial.conditions().testCold,"engine selector does not match launch config"):return
        if not qa.ensure(not trial.studio.frame.state.engines[0].run,"engine switch left preview hot"):return
        await _shot("sandbox-cold")
        trial._apply(41)
        await _shot("sandbox-pair",6)
        trial._apply(7)
        h._navigate(4)
        for key in ["air/MiG-29A","wiki/engine-F100-PW-220","wiki/aileron","load/10","map/0"]:
            h._pick_entry(key)
            await _shot(key.replace("/","-"),6)
            if key=="load/10":
                h.reader.get_node("StoreManual").show_section(1)
                await _shot("store-bench",8)
        if not qa.ensure(source==app.selection,"handbook or trial changed plan"):return
        h._navigate(3)
        h._pick_entry("language")
        await _shot("names")
        if not qa.ensure(N.title("MiG-29A")=="米格-29 9.12 支点-A" and N.title("J-10A")=="歼-10A 猛龙","localized names"):return
        h.reader.get_node("DomesticAliases").pressed.emit()
        if not qa.ensure(N.title("J-10A")=="歼-10A 火鸟","NATO selection"):return
        h.reader.get_node("DomesticAliases").pressed.emit()
        h._pick_entry("appearance")
        await _shot("appearance")
        var choice:int=app.preferences.accent
        for index in C.ACCENTS.size():
            h.reader.find_child("Accent_"+str(index),true,false).pressed.emit()
            if not qa.ensure(C.BLUE==C.ACCENTS[index] and C.LIGHT==day,"accent selection lost"):return
            if not _button(h.primary) or not _button(h.shelf.items["appearance"]):return
            if not qa.ensure(_contrast(C.PALE,C.PANEL)>4.5 and _contrast(C.PALE,C.TINT)>4.5,"accent text contrast "+str(index)):return
        h.reader.find_child("Accent_"+str(choice),true,false).pressed.emit()
        for key in ["view","media","physics","agent"]:
            h._pick_entry(key)
            await _shot("settings-"+key)
        for page in [1,2,6,5]:
            h._navigate(page)
            await _shot(["","network","hangar","","","missions","loadout"][page],6)
        h._navigate(0)
        app._configure_inputs()
        await _shot("bindings")
        app.binding_sheet._finish()
        await app.get_tree().process_frame
        app._open_agent()
        await _shot("agent")
        app.close_agent_panel()
        app.command_console.show_console()
        app.command_console.command.text="Find-Manual -Query 机型"
        await _shot("console")
        app.command_console.hide_console()
        app._confirm_exit()
        await _shot("exit")
        app._cancel_exit()
        if not qa.ensure(source==app.selection,"menu walkthrough changed plan"):return
    app.preferences.merge(saved,true)
    app._save_settings()
    print("INTERFACE COMPLETE  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _flight_route()->void:
    app.preferences.language="zh_CN"
    app.preferences.palette=1
    app.preferences.accent=3
    app._save_settings()
    h._select_model("MiG-29A")
    app.selection.scenario=4
    h.primary.pressed.emit()
    for i in 4000:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await app.get_tree().process_frame
    if not qa.ensure(app.mode==app.State.LOCAL and not is_instance_valid(app.cover),"mission failed to open"):return
    app._command("camera",2.)
    app._command("view_strip")
    app._command("toggle_labels")
    app._command("panel")
    await _shot("flight",20)
    for entry in app.hud.aids.last_positions.values():
        if entry[1]!=app.hud.aids.cycle:continue
        for rect in app.hud.aids.occupied:
            if rect.position!=entry[0]:continue
            for node in app.hud.above.get_children():
                if node is Control and node.visible and not qa.ensure(not node.get_global_rect().intersects(rect),"flight marker behind controls"):return
    app.hud.set_panel(false)
    app._command("view_list",1.)
    await _shot("observer")
    app.flight.observer.close_list()
    app._command("map")
    await _shot("chart")
    app._command("map")
    app._command("pause")
    var tick:int=app.frame.tick
    var plate=app.hud.pause_sheet
    for n in 5:
        plate._change(n)
        await _shot("pause-"+str(n),7)
    plate._quick()
    await _shot("pause-quick")
    plate._quick()
    app._guide()
    await _shot("control-guide")
    app._guide()
    app._open_agent()
    await _shot("pause-agent")
    app.close_agent_panel()
    app._open_llm_modal()
    await _shot("pause-llm")
    app._close_llm_modal()
    app._command("replay")
    if not qa.ensure(app.mode==app.State.REPLAY,"could not open replay"):return
    app.playback.playing=false
    app.playback.seek(app.playback.ticks.size()-1)
    await _shot("replay",8)
    if not qa.ensure(app.playback.frame.tick==tick and app.frame.tick==tick,"replay changed source tick"):return
    app._end_replay()
    print("FLIGHT INTERFACE COMPLETE  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)
