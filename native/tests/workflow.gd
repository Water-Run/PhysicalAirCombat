# SPDX-License-Identifier: GPL-3.0-or-later
# In-process smoke route for production nodes, never auto-run for players.
extends Node
var app:Node
var folder:=""
var prefix:=""
var mobile:=false

func ensure(ok:bool,why:String)->bool:
    if not ok:
        push_error("Workflow check failed  "+why)
        get_tree().quit(2)
    return ok

func grab(key:String,n:int=14) -> void:
    for i in n:
        await RenderingServer.frame_post_draw
    var image:=get_viewport().get_texture().get_image()
    var path:=folder+"/"+prefix+key+".png"
    ensure(image.save_png(path)==OK,"write capture")
    print("QA ",key,"  ",image.get_size(),"  mode ",app.mode,"  ",app.frame.get("tick",0),
        "  FPS ",Engine.get_frames_per_second())

func run(subject:Node) -> void:
    app=subject
    mobile=app.arguments.has("--mobile")
    prefix="m-" if mobile else ""
    folder=ProjectSettings.globalize_path("res://../build/qa-native") if OS.has_feature("editor") else ProjectSettings.globalize_path("user://qa-native")
    DirAccess.make_dir_recursive_absolute(folder)
    var ui_routes:=["--interface-qa","--interface-flight-qa","--reader-qa","--equipment-qa","--firebird-ui-qa","--idf-ui-qa","--finback-ui-qa","--pilot-qa","--tank-qa","--landing-qa","--names-qa","--framing-qa","--modal-ui-qa","--rules-qa"]
    if ui_routes.any(func(flag):return flag in app.arguments):
        await preload("res://tests/interface.gd").new().run(self)
        return
    if ["--plan-clock-qa","--stand-light-qa","--component-maps-qa","--maker-marks-qa","--trial-fits-qa","--armament-qa"].any(func(flag):return flag in app.arguments):
        await preload("res://tests/plan_pages.gd").new().run(self)
        return
    if "--condensation-qa" in app.arguments:
        await preload("res://tests/condensation_replay.gd").new().run(self)
        return
    if "--engine-bench-qa" in app.arguments:
        await preload("res://tests/engine_bench.gd").new().run(self)
        return
    if "--combat-qa" in app.arguments:
        await _combat()
        return
    if "--planner-switch-qa" in app.arguments:
        await _planner_switch()
        return
    if "--livery-plan-qa" in app.arguments:
        await _paint_check()
        return
    if "--ui-batch-qa" in app.arguments:
        await _ui_batch_qa()
        return
    if "--flight-language-qa" in app.arguments:
        await _locale_flight()
        return
    if "--ui-language-qa" in app.arguments:
        await _language_sweep()
        return
    if "--mission-roster-qa" in app.arguments:
        await _roster_test()
        return
    if "--airport-catalog-qa" in app.arguments:
        await _airport_catalog()
        return
    if "--manual-journey-qa" in app.arguments:
        await _manual_journey()
        return
    if "--agent-reading-qa" in app.arguments:
        await _agent_reading()
        return
    if "--stand-modes-qa" in app.arguments:
        await _stand_modes()
        return
    if "--settings-pages-qa" in app.arguments:
        await _settings_pages()
        return
    if "--presentation-qa" in app.arguments:
        await _presentation()
        return
    for token in app.arguments:
        if token.begins_with("--route-rate="):
            await _route_rate(token.get_slice("=",1))
            return
    if app.arguments.has("--night-qa"):
        await _night_check()
        return
    if app.arguments.has("--heading-qa"):
        await _heading_drag()
        return
    if "--airborne-map-qa" in app.arguments:
        await _airborne_map_starts()
        return
    if app.arguments.has("--start-profile-qa"):
        await _start_profiles()
        return
    if app.arguments.has("--delivery-qa"):
        await _delivery()
        return
    if app.arguments.has("--overlay-flight-qa"):
        await _command_flight()
        return
    if app.arguments.has("--records-qa"):
        var records:Node=preload("res://tests/records_shelf.gd").new()
        add_child(records)
        await records.run(self)
        return
    if app.arguments.has("--replay-desk-qa"):
        var desk:Node=preload("res://tests/replay_desk.gd").new()
        add_child(desk)
        await desk.run(self)
        return
    if app.arguments.has("--overlay-qa"):
        await _overlays()
        return
    if app.arguments.has("--flight-view-qa"):
        await _inspect_test()
        return
    if app.arguments.has("--chart-qa"):
        await _satellite()
        return
    if app.arguments.has("--tour-qa"):
        await _tour_test()
        return
    if app.arguments.has("--wiki-qa"):
        await _wiki()
        return
    if app.arguments.has("--library-qa"):
        await _trial_library()
        return
    if app.arguments.has("--switch-qa"):
        await _switch_fields()
        return
    if app.arguments.has("--offshore-qa"):
        await _offshore()
        return
    if app.arguments.has("--guide-qa"):
        await _guide_check()
        return
    if app.arguments.has("--eagle-qa"):
        await _eagle()
        return
    if app.arguments.has("--exhibits-qa"):
        await _exhibits()
        return
    if app.arguments.has("--missions-qa"):
        await _missions()
        return
    if app.arguments.has("--airfields-qa"):
        await _airfields()
        return
    for flag in app.arguments:
        if flag.begins_with("--weather-qa="):
            var p:=str(flag).get_slice("=",1).split(",")
            await _storm(int(p[0]),int(p[1]) if p.size()>1 else 20)
            return
        if flag.begins_with("--trial-qa="):
            await _trial(int(flag.get_slice("=",1)))
            return
    if not app.quick:
        await grab("home",29)
        if app.arguments.has("--home-only"):
            app._quit()
            return
        app._confirm_exit()
        await grab("quit-modal",5)
        if not ensure(app.get_viewport().gui_get_focus_owner()==app.exit_dialog.get_node("Modal/Cancel"),"default quit focus"):return
        app._cancel_exit()
        app.preferences.palette=1
        app.home.redraw_page()
        app._configure_inputs()
        await grab("bindings-light",6)
        app.binding_sheet._finish()
        app.preferences.palette=0
        app.home.redraw_page()
        app._configure_inputs()
        await grab("bindings",6)
        app.binding_sheet._tab(1)
        await grab("calibration",7)
        app.binding_sheet._finish()
        app.home._navigate(6)
        await grab("config")
        var value:float=app.selection.fuel
        app.home.fuel_kg.text="119"
        app.home.fuel_kg.text_changed.emit("119")
        var ratio:=119./float(app.home.charts[app.home.model].fuel_capacity_kg)
        ensure(app.home.fuel_caption.text.contains("%.1f %%"%(ratio*100.)) and app.home.fuel_kg.text=="119","live kg edit")
        app.home._commit_kg("1031.5")
        ensure(absf(app.selection.fuel*app.home.charts[app.home.model].fuel_capacity_kg-1031.5)<.00001,"fuel mass snapped")
        app.home._set_fuel(value*app.home.charts[app.home.model].fuel_capacity_kg,true)
        app.preferences.stats_mode=2
        app.home.redraw_page()
        await grab("performance")
        var card:Control=app.home.performance
        ensure(Rect2(Vector2.ZERO,card.size).encloses(card.get_node("Collapse").get_rect()),"performance action overflow")
        app.home._select_model("J-7G")
        await grab("j7-loadout")
        for i in range(4):
            var item:OptionButton=app.home.page.get_node("station_"+str(i))
            var store:=14 if i<2 else 13
            if not ensure(item.get_item_metadata(item.selected)==store and item.text==preload("res://designations.gd").store_title(store) and
                    app.bay.frame.own.mounts[i][0]==store,"J7 preset hidden in station "+str(i)):return
        app.preferences.stats_mode=1
        app.home._select_model("MiG-29A")
        app.home._fit_station(4,4)
        if not ensure(app.selection.stations==[7,7,5,5,4,4],"paired stores"):return
        app.home._template(true)
        app.home._preset(3)
        ensure(app.bay.frame.own.mounts[0][0]==0,"empty rack")
        app.home._template(false)
        ensure(app.bay.frame.own.mounts[4][0]==4,"restore outer store")
        await grab("stations")
        for index in 4:
            app.preferences.backdrop=index
            app.home.redraw_page()
            app._preview(app.home.model,app.home.display)
            app.bay.tick(0.,{},[],Vector2(0.,-920.),0.)
            if index<2:ensure(app.bay.camera.position.y>app.bay.platform.position.y,"camera crossed apron")
            else:ensure(app.bay.camera.position.y<-1.,"no belly view")
            await grab("background-"+str(index),6)
        app.bay.reset_view()
        app.home._inspection(5)
        await grab("cutaway")
        app.home._inspection(0)
        app.home._preset(0)
        app.home._navigate(0)
        app.selection.weather=2
        app.selection.hour=22.5
        app.home.plan_changed.emit("weather")
        ensure(app.preview_air.weather==2 and app.home.time_of_day==22.5,"plan preview")
        await grab("plan-night",18)
        app.selection.hour=16.5
        app.selection.weather=1
        app.home.plan_changed.emit("hour")
        app.home._navigate(5)
        await grab("scenarios")
        var flight_plan:Dictionary=app.selection.duplicate(true)
        app.home._navigate(9)
        var editor=app.home.page.get_node("Sandbox")
        await grab("sandbox")
        editor._apply(5)
        await grab("sandbox-ring")
        ensure(app.selection==flight_plan,"sandbox edited live selection")
        ensure(app.home.trial.sandbox==4 and editor.panel.get_node("LaunchTrial").disabled==false,"trial conditions")
        app.home._navigate(8)
        await grab("manual-missiles")
        var index_view=app.home.shelf
        ensure(index_view.position.x==0. and app.home.reader.position.x>0.,"directory belongs at left")
        index_view.scroll.scroll_vertical=270
        await get_tree().process_frame
        var prior_offset:=int(index_view.scroll.scroll_vertical)
        index_view.items["load/13"].pressed.emit()
        await get_tree().process_frame
        ensure(app.home.shelf==index_view and index_view.scroll.scroll_vertical==prior_offset,"directory jumped on click")
        index_view.toggle.pressed.emit()
        ensure(app.home.shelf.compact and app.home.entry=="load/13","collapse changed selection")
        app.home.shelf.toggle.pressed.emit()
        await get_tree().process_frame
        await get_tree().process_frame
        ensure(app.home.shelf.scroll.scroll_vertical==prior_offset,"directory jumped after expand")
        for query in ["mig29","MiG-29A","米格29","米格-29 9.12","支点-A"]:
            app.home.shelf.query.text=query
            app.home.shelf.render()
            if not ensure(app.home.shelf.first=="air/MiG-29A","model number search "+query+" returned "+app.home.shelf.first):return
        app.home._pick_entry("air/MiG-29A")
        await grab("manual-air")
        app.home._pick_entry("map/0")
        await grab("manual-map")
        app.home._pick_entry("load/3")
        await grab("manual-9m")
        app.home.page.find_child("内构",true,false).pressed.emit()
        await grab("manual-core")
        app.home._pick_entry("start")
        app.home._navigate(2)
        app.home._select_model("F-5A")
        await grab("freedom")
        app.home._select_model("J-7G")
        await grab("j7g")
        var previous_backdrop:int=app.preferences.backdrop
        app.preferences.backdrop=1
        app.home._select_model("B737-800")
        var initial_fuel:float=app.selection.fuel
        var selector:=app.home.page.get_node("ExhibitFuel") as OptionButton
        var empty:=0.
        for index in [1,5]:
            selector.select(index)
            selector.item_selected.emit(index)
            if not ensure(app.bay.idle<.5,"stand remained asleep on load change"):return
            for tick_ in 73:app.bay.tick(.08,{},[],Vector2.ZERO,0.)
            await grab("b737-empty" if index==1 else "b737",6)
            if not ensure(app.selection.fuel==initial_fuel,"stand changed flight-plan fuel"):return
            var state:Dictionary=app.bay.frame.state
            if not ensure(absf(state.fuel-(0. if index==1 else 20894.))<1.,"stand fuel selector"):return
            var y:float=app.bay.frame.own.rails[0][61]
            if index==1:empty=y
            elif not ensure(y<empty-500.,"full wing did not sag"):return
            if not ensure(app.home.page.get_node("WingOffsets").text.contains("mm"),"missing deflection readout"):return
        selector.select(0)
        selector.item_selected.emit(0)
        app.preferences.backdrop=previous_backdrop
        app.home._select_model("MiG-29A")
        app.home._select_view(1)
        await grab("hangar",20)
        app.home._navigate(3)
        await grab("settings")
        app.home.shelf.query.text="黑视"
        app.home.shelf.render()
        ensure(app.home.shelf.first=="crew:all_vision","deep setting search blackout")
        app.home._pick_entry(app.home.shelf.first)
        ensure(app.home.focused_setting=="all_vision","focus setting highlight")
        app.home.shelf.query.text="物理模拟频率"
        app.home.shelf.render()
        ensure(app.home.shelf.first!="physics:physicsHz","retired clock editor")
        app.home.shelf.query.text="航迹"
        app.home.shelf.render()
        ensure(app.home.shelf.first=="labels/0:only_tracks","deep setting search tracks")
        app.home.shelf.query.text="DSH"
        app.home.shelf.render()
        ensure(app.home.shelf.first=="mcp:mcp_mode","deep setting search DSH console")
        app.home._pick_entry(app.home.shelf.first)
        if not ensure(app.home.focused_setting=="mcp_mode","DSH search opened wrong control"):return
        app.home.searches[3]=""
        app.home.focused_setting=""
        app.home._pick_entry("agent")
        await grab("llm-settings")
        app.preferences.palette=1
        app.home.redraw_page()
        await grab("llm-settings-light")
        app.preferences.palette=0
        app.home.redraw_page()
        app.home._pick_entry("media")
        await grab("media")
        app.home._pick_entry("view")
        var solar=preload("res://ephemeris.gd")
        ensure(not solar.daylight_now(26.,119.,1798311000.),"night appearance")
        ensure(solar.daylight_now(26.,119.,1798344000.),"noon appearance")
        app.home.flight_options=true
        app.home.redraw_page()
        await grab("physics")
        ensure(not app.home.config.has("serviceLife"),"design life leaked to editable settings")
        ensure(app.home.charts["MiG-29A"].service.hours==2500,"wrong design life")
        app.home.flight_options=false
        app.home.appearance_open=true
        app.home.redraw_page()
        await grab("appearance")
        app.preferences.accent=1
        app._save_settings()
        app.preferences.palette=1
        app.home.redraw_page()
        await grab("appearance-light")
        app.preferences.accent=0
        app._save_settings()
        app.home.appearance_open=false
        app.preferences.palette=1
        app.home.redraw_page()
        await grab("settings-light")
        app.preferences.palette=0
        app.preferences.labels=true
        app.preferences.edges=true
        app.preferences.feedback=true
        app.home._navigate(7)
        await grab("aids")
        app.home.label_page=2
        app.home.redraw_page()
        await grab("information")
        app.preferences.labels=false
        app.preferences.edges=false
        app.preferences.feedback=false
        app.home._navigate(4)
        await grab("help")
        app.home._navigate(1)
        await grab("network")
        app.home._navigate(0)
        app._open_agent()
        await app._attach_viewport_screenshot()
        await grab("agent-home",10)
        ensure(is_instance_valid(app.agent_panel) and app.agent_panel.visible and app.agent_panel.pending_images.size()==1,"agent home panel + screenshot")
        app.agent_panel.pending_images.clear()
        app.close_agent_panel()
        app.home._select_model("MiG-29A")
        app.selection.scenario=4
        app.home.primary.pressed.emit()
    for i in 4000:
        if app.mode==app.State.LOCAL:break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL,"mission start"):return
    while is_instance_valid(app.cover):await get_tree().process_frame
    await grab("flying",43)
    if not ensure(app.frame.tick>5,"simulation ticks"):return
    ensure(app.hud.clean and not app.hud.above.visible,"overlay visible on entry")
    app.driver.button("mirrors")
    await grab("mirrors",9)
    app.driver.button("mirrors")
    app._command("axes")
    app._command("panel")
    await grab("controls")
    app.hud.set_panel(false)
    app._command("camera",2.)
    await grab("orbit",34)
    # Isolate distance culling from the simulated motion. No physics state
    # is changed. The normal frame will place the peer back on its course.
    if not app.frame.peers.is_empty():
        var peer:Dictionary=app.frame.peers[0].duplicate(true)
        peer.position[2]=float(app.frame.own.position[2])+1100.
        var rig=app.flight._airplane(peer,{},app.frame.state.time)
        if not ensure(rig.position.distance_to(app.flight.ownship.position)>480.,"peer still close"):return
        var old_target:int=app.flight.target
        app.flight.target=int(peer.slot)
        app.flight._airplane(peer,{},app.frame.state.time)
        if not ensure(rig.active_field,"observed peer lost skin field"):return
        app.flight.target=old_target
        peer.damage=[{"id":0,"health":.9998,"openedM2":.01,"detached":false,"fire":0.}]
        app.flight._airplane(peer,{},app.frame.state.time)
        if not ensure(rig.active_field,"damaged peer lost skin field"):return
        rig.restore_structure()
        app.flight._airplane(app.frame.peers[0],{},app.frame.state.time)
    app._command("toggle_labels")
    app._command("fps")
    await grab("monitor-labels",121)
    var aid=app.hud.aids
    ensure(app.monitor.low>0.,"1% Low did not fill")
    ensure(aid.silhouettes.size()>0,"no projected aircraft bounds")
    var own:Variant=aid.last_positions.get("air"+str(int(app.frame.slot)))
    if ensure(own!=null,"missing own label"):
        for rect in aid.occupied:
            if rect.position==own[0]:
                ensure(aid._overlap(rect)==0.,"label overlaps plane")
                ensure(not app.monitor.get_global_rect().intersects(rect),"label under performance panel")
    print("QA meter ",app.monitor.fps," low ",app.monitor.low," boxes ",aid.silhouettes," tags ",aid.occupied)
    app.monitor.collapse()
    await grab("monitor-folded",4)
    app._command("fps")
    app._command("toggle_labels")
    app._command("view_strip")
    await grab("strip",7)
    ensure(app.hud.strip.visible,"current view strip setting")
    app._command("camera",5.)
    await grab("cinema",15)
    ensure(not app.hud.strip.visible,"strip leaked across views")
    app._command("shot_next")
    await grab("cinema-next",7)
    app._command("view_next",2.)
    var subject_id=app.flight.observer.current
    ensure(subject_id!="own","entity cycle")
    app._command("view_prev",2.)
    ensure(app.flight.observer.current=="own","entity previous")
    app._command("view_last",2.)
    ensure(app.flight.observer.current==subject_id,"entity recall")
    app._command("view_list",1.)
    await grab("subjects",6)
    app.flight.observer.close_list()
    app._command("camera",2.)
    ensure(app.flight.observer.current=="own","return pilot")
    app._command("photo")
    var photo_start=app.flight.observer.anchor.duplicate()
    app.flight.observer.held[KEY_W]=true
    await grab("roaming",8)
    ensure(app.flight.observer.anchor!=photo_start,"photography movement")
    app._command("photo")
    for mode in [6,7,8,9,10,11,2]:
        app._command("camera",mode)
        await get_tree().process_frame
        ensure(app.flight.camera.view==mode,"view "+str(mode))
    app._command("map")
    await grab("chart")
    app._command("map")
    app._command("pause")
    var tick=app.frame.tick
    await grab("paused")
    var plate=app.hud.pause_sheet
    plate._layer(1)
    plate.display.zoom_at(.39,plate.display.size*.5)
    await grab("pause-ortho")
    plate._layer(5)
    if not await _routes_loaded(plate.display):return
    await grab("pause-transport",7)
    ensure(not plate.display.rail_map.cells.is_empty(),"rail map index missing")
    plate._choose(2)
    plate._change(1)
    ensure(plate.detail==-1 and plate.detail_choice.selected==0,"airframe must open as a whole")
    await grab("pause-airframe",12)
    plate._choose(3)
    ensure(plate.profiles.size()>=2+app.frame.own.motors.size(),"missing fitted engine profiles")
    await grab("pause-power")
    plate._choose(6)
    plate._select_part(1000)
    ensure(plate.detail==1000 and plate.parts[1000].has("high"),"crew unavailable")
    await grab("pause-crew")
    plate._choose(2)
    plate._select_part(-1)
    var inspect_tick=app.frame.tick
    plate.model_view.pick(plate.model_view.size*.5)
    ensure(plate.model_view.candidates.size()>0,"3D component ray")
    plate._select_part(7)
    await grab("pause-engine")
    plate._change(4)
    await grab("pause-combat")
    ensure(is_instance_valid(plate.battle),"combat overview missing")
    plate._change(5)
    await grab("pause-plots")
    app._command("replay")
    if not ensure(app.mode==app.State.REPLAY,"result replay did not open"):return
    var viewer=app.playback
    viewer.playing=false
    viewer.seek(viewer.ticks.size()-1)
    ensure(viewer.frame.tick==tick and viewer.frame.own==app.frame.own,"last recorded aircraft state diverged")
    if not ensure(viewer.sensor_data.size()==viewer.ticks.size(),"missing instrument tape"):return
    if not ensure(not app.frame.state.get("storeMeter",{}).is_empty(),"missing selected instrument"):return
    if not ensure(viewer.frame.state.storeMeter==app.frame.state.storeMeter,"live and recorded meter differ"):return
    var end_meter:Dictionary=viewer.frame.state.storeMeter.duplicate()
    viewer.seek(1)
    viewer.seek(viewer.ticks.size()-1)
    if not ensure(viewer.frame.state.storeMeter==end_meter,"meter changed after rewind"):return
    viewer.metric=4
    viewer.build()
    await grab("replay-instrument",5)
    var toggle:=InputEventKey.new()
    toggle.pressed=true
    for j in [3,5,6,7,8,9,10,11,2,1,0]:
        toggle.keycode=KEY_F1+j
        var expected:int=[0,2,1,3,4,6,5,7,8,9,10,11][j]
        if not ensure(viewer.control(toggle) and app.flight.camera.view==expected,"replay camera F"+str(j+1)):return
    toggle.keycode=KEY_F2
    toggle.shift_pressed=true
    if not ensure(viewer.control(toggle) and app.flight.observer.current!="own","missing replay companion"):return
    viewer.advance(-1)
    if not ensure(app.flight.observer.current!="own","replay step lost companion"):return
    toggle.keycode=KEY_P
    if not ensure(viewer.control(toggle) and app.flight.observer.photo,"no replay photography"):return
    var fixed_tick:int=viewer.cursor
    var old_eye:Array=app.flight.observer.anchor.duplicate()
    app.flight.observer.held[KEY_W]=true
    await grab("replay-photography",4)
    app.flight.observer.held.clear()
    if not ensure(app.flight.observer.anchor!=old_eye and viewer.cursor==fixed_tick,"photo motion advanced tape"):return
    viewer.control(toggle)
    viewer.seek(viewer.ticks.size()-1)
    viewer.metric=0
    viewer.build()
    ensure(viewer.frame.recorded_fields[0]==app.runtime.skin_field(0),"recorded skin field diverged")
    viewer.advance(-1)
    ensure(viewer.frame.tick==tick-1,"missed a physics step")
    ensure(viewer.chart_data.size()==viewer.ticks.size(),"trace skipped input frames")
    viewer._pin()
    var pin:Array=app.flight.replay_anchor.duplicate()
    viewer._units()
    viewer._submit("12.5")
    ensure(viewer.ticks[viewer.cursor]<=12.5 and is_equal_approx(viewer.time_pos,12.5),"fractional tick seek")
    ensure(pin==app.flight.replay_anchor,"pinned camera moved")
    viewer._units()
    viewer._submit("0:00.1")
    ensure(absf(viewer.frame.tick-viewer.hz_rate*.1)<=1.,"time seek")
    viewer._pin()
    viewer.seek(viewer.ticks.size()-2)
    await grab("instant-replay")
    app._end_replay()
    ensure(app.mode==app.State.PAUSE and app.frame.tick==tick,"playback moved live solver")
    plate._change(3)
    await grab("pause-weather")
    ensure(plate.display.layer_index==4 and is_instance_valid(plate.display.weather_view),"weather chart")
    ensure(inspect_tick==app.frame.tick,"inspector changed simulation time")
    plate._choose(0)
    plate._change(0)
    plate._quick()
    await grab("pause-settings")
    plate._quick()
    app._open_agent()
    await app._attach_viewport_screenshot()
    await grab("agent-pause",10)
    ensure(is_instance_valid(app.agent_panel) and app.agent_panel.visible and app.agent_panel.context_tag=="pause" and app.agent_panel.pending_images.size()==1,"agent pause panel + screenshot")
    app.agent_panel.pending_images.clear()
    app.close_agent_panel()
    ensure(app.frame.tick==tick,"pause advanced simulation")
    app._command("help")
    await grab("pause-help")
    app._guide()
    app._command("restart")
    for i in 4000:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await get_tree().process_frame
    await grab("restart",41)
    ensure(app.mode==app.State.LOCAL,"mission restart")
    app._command("exit")
    await grab("back",20)
    ensure(app.mode==app.State.MENU,"return to plan")
    ensure(app.driver.flight_active==false,"return left pilot control active")
    print("QA route complete, errors ",app.error_count," audio delivered ",app.flight.sound.delivered," late blocks ",app.flight.sound.late_blocks," peak ",app.flight.sound.peak)
    app._quit(0 if app.error_count==0 else 1)

# Capture a reproducible, non-personal trial. Start through the same buttons
# as a player and use the saved result stream for every camera frame.
# Measure the visible flight and the recorder together. Use the monotonic
# wall clock, including any stalls that were too long for a process delta.
func _settings_pages()->void:
    var h=app.home
    h._navigate(3)
    var groups:=[]
    for row in h.PREFS:
        if row[1] not in groups:groups.append(row[1])
        if row[0]=="inputs":continue
        h._pick_entry(row[0])
        await grab("prefs-"+row[0],5)
        if row[0]=="about" and not OS.has_feature("editor"):
            var code:=FileAccess.get_file_as_string(OS.get_executable_path().get_base_dir().path_join("commit.txt")).strip_edges()
            if not ensure(code.length()==40 and h.reader.find_child("Revision",true,false).text==code,"about source mismatch"):return
            if not ensure(h.reader.find_child("Build291L",true,false).text.length()==19 and h.reader.find_child("Build291R",true,false).text.length()==19,"build timestamps missing"):return
            print("ABOUT ",code)
        if row[0]=="labels":continue
        if not ensure(h.section==3 and h._active_settings()==row[0],"setting detail "+str(row)):return
    if not ensure(groups==["界面","控制","视听","模拟","智能体","通用"],"settings groups"):return
    h._navigate(0)
    var plan:Dictionary=await app.dsh.commands.line("Set-FlightPlan -Scenario 0 -Aircraft F-15C -Latitude 25.986286 -Longitude 119.377978 -StartHeading 125 -HeightPreset cruise -SpeedPreset cruise")
    if not ensure(plan.ok,"map profile  "+str(plan)):return
    h.primary.pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover) and app.frame.tick>40:break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL,"local dump"):return
    app._toggle_pause()
    var mark:int=app.frame.tick
    await grab("prefs-dump",4)
    var pause=app.hud.pause_sheet
    if not ensure(pause.find_child("重新开始",true,false).get_meta("variant")=="restart" and pause.find_child("退出飞行",true,false).get_meta("variant")=="leave","pause action colors"):return
    var retry:Button=pause.find_child("重新开始",true,false)
    var leave:Button=pause.find_child("退出飞行",true,false)
    if not ensure(retry.position.y<leave.position.y and retry.position.x==leave.position.x and retry.size.x==leave.size.x and leave.position.y<pause.size.y*.7,"pause action rows"):return
    var previous_palette=app.preferences.palette
    app.preferences.palette=1
    app._save_settings()
    pause.build()
    await grab("pause-light-actions",4)
    app.preferences.palette=previous_palette
    app._save_settings()
    pause.build()
    if not ensure(pause.find_child("DumpFlight",true,false)==null and pause.find_child("调试面板",true,false)!=null,"pause rail"):return
    pause._quick()
    await get_tree().process_frame
    if not ensure(pause.find_child("DumpFlight",true,false)!=null and pause.find_child("继续飞行",true,false)==null,"standalone dump settings"):return
    pause._quick()
    var result:Dictionary=await app.dsh.commands.line("Export-FlightDump")
    if not ensure(result.ok,"export latest "+str(result)):return
    var copy=preload("res://flight_tape.gd").new()
    var path:=ProjectSettings.globalize_path("user://exports/"+str(result.path))
    if not ensure(copy.load_index(path),"cannot read exported flight"):return
    var start=copy.rerun_config().airStart
    if not ensure(start.seaLevel and absf(start.longitude-119.377978)<.00001 and start.heading==125. and int(copy.ticks[-1])==mark,"lost map config or frame"):return
    copy.finish()
    app._toggle_pause()
    for i in 6:await get_tree().process_frame
    if not ensure(app.tape.running and app.frame.tick>mark,"export stopped live recorder"):return
    print("SETTINGS COMPLETE 6 groups ",h.PREFS.size()," entries, dump ",mark," continued ",app.frame.tick)
    app._quit()

func _presentation()->void:
    var editor=app.home
    var bus=app.dsh.commands
    var hz:=Engine.physics_ticks_per_second
    if not ensure(Engine.max_fps==0 and DisplayServer.window_get_vsync_mode()==DisplayServer.VSYNC_DISABLED,"default timing"):return
    editor._navigate(3)
    editor._pick_entry("media")
    await grab("timing-default",6)
    var field=editor.find_child("FrameLimit",true,false)
    if not ensure(field!=null and field.selected==0,"missing frame limit"):return
    field.item_selected.emit(editor.FRAME_LIMITS.find(120))
    await get_tree().process_frame
    if not ensure(Engine.max_fps==120 and not app.preferences.vsync,"limit applies immediately"):return
    var sync=editor.find_child("VSync",true,false)
    sync.item_selected.emit(1)
    await grab("timing-sync",6)
    if not ensure(Engine.max_fps==120 and app.preferences.vsync and DisplayServer.window_get_vsync_mode()==DisplayServer.VSYNC_ENABLED,"independent sync"):return
    var test_config:=ConfigFile.new()
    var path:="user://qa-window-timing.ini"
    if not ensure(app._write_options(path)==OK and test_config.load(path)==OK,"settings round trip"):return
    var restored=app._read_options(test_config)
    if not ensure(restored.frame_limit==120 and restored.vsync,"settings were not preserved"):return
    var unlimit:Dictionary=await bus.line('Set-Settings -Changes {"frame_limit":0,"vsync":false}')
    if not ensure(unlimit.ok and Engine.max_fps==0 and DisplayServer.window_get_vsync_mode()==DisplayServer.VSYNC_DISABLED and Engine.physics_ticks_per_second==hz,"unable to uncap"):return
    editor._navigate(0)
    app.home.primary.pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL and Engine.max_fps==0,"cap on flight start"):return
    var fixed_rate:=int(app.frame.hz)
    app._toggle_pause()
    var sheet=app.hud.pause_sheet
    sheet._quick()
    await grab("pause-timing",5)
    var cards=sheet.live_sheet
    if not ensure(cards.controls_count>=58,"incomplete live settings"):return
    cards.search.text="帧率"
    cards.search.text_changed.emit("帧率")
    if not ensure(cards.controls_count==1,"search filter"):return
    var pin_card:Control=cards.list.get_child(0)
    var pin_button:Button=pin_card.get_node("Pin")
    var beside:Rect2=pin_card.get_node("FrameLimit").get_global_rect()
    if not ensure(pin_button.modulate.a==0.,"pin shown without hover or focus"):return
    pin_button.grab_focus()
    await grab("pin-focus",3)
    if not ensure(pin_button.modulate.a==1. and pin_card.get_node("FrameLimit").get_global_rect()==beside,"pin moved its neighbour"):return
    cards.list.get_child(0).get_node("Pin").pressed.emit()
    await grab("pause-pinned",4)
    if not ensure(app.preferences.flight_pins=="frame_limit","pin save"):return
    cards.search.text=""
    cards.search.text_changed.emit("")
    if not ensure(cards.list.get_child(0).name=="Setting_frame_limit","pinned order"):return
    var p=sheet.find_child("FrameLimit",true,false)
    if not ensure(p!=null,"quick timing missing"):return
    p.item_selected.emit(editor.FRAME_LIMITS.find(90))
    await get_tree().process_frame
    if not ensure(Engine.max_fps==90 and int(app.frame.hz)==fixed_rate,"pause rate"):return
    await bus.line('Set-Settings -Changes {"frame_limit":0}')
    if not ensure(Engine.max_fps==0,"resume limit reset"):return
    print("TIMING COMPLETE default free, 120 + VSync, roundtrip, uncapped flight, pause 90, physics ",fixed_rate)
    app._quit()

func _route_rate(route:String)->void:
    var flights:={"urban":["F-15C",0,0,14.3,25.986286,119.377978,780.,152.],
        "cruise":["B737-800",0,1,9.25,23.412,120.943,10500.,231.],
        "rain":["B737-800",0,4,17.1,26.113,119.236,1080.,147.],
        "formation":["F-15C",4,1,15.,0.,0.,0.,0.]}
    if not ensure(flights.has(route),"unknown measurement route"):return
    var choice:Array=flights[route]
    var config:={"aircraft":choice[0],"scenario":choice[1],"runway":0,
        "weather":choice[2],"hour":choice[3],"seed":7218,"weatherSeed":1208,"loadout":3}
    if choice[1]==0:
        config.startPreset="map"
        config.startPoint={"latitude":choice[4],"longitude":choice[5],"height":choice[6],
            "heading":318.,"speed":choice[7],"seaLevel":route=="cruise"}
    app.home._select_model(choice[0])
    app.selection.merge(config,true)
    app.home.primary.pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL,"rate route unavailable"):return
    app._command("camera",0. if route in ["rain","cruise"] else 2.)
    for i in 36:await get_tree().process_frame
    var seconds:=14
    for arg in app.arguments:
        if arg.begins_with("--rate-qa="):seconds=clampi(int(arg.get_slice("=",1)),3,60)
    print("WINDOW cap ",Engine.max_fps," vsync ",DisplayServer.window_get_vsync_mode())
    print("ROUTE ",route," ",app.frame.own.id," ",app.frame.own.position," weather ",app.selection.weather,
        " camera ",app.flight.camera.view," quality ",app.preferences.quality," scale ",app.preferences.resolution,
        " Hz ",app.frame.hz," viewport ",get_viewport().size)
    await _rate_sample(int(app.frame.hz),seconds)

func _rate_sample(hz:int,seconds:int)->void:
    var samples:=PackedFloat64Array()
    var steps:=PackedFloat64Array()
    var start:=Time.get_ticks_usec()
    var tick:=int(app.frame.tick)
    var previous:=start
    var interval:=start
    var mark:=tick
    var slow:=0
    while Time.get_ticks_usec()-start<seconds*1000000:
        await get_tree().process_frame
        if not ensure(app.mode==app.State.LOCAL and app.tape.running,"rate run ended early"):return
        var now:=Time.get_ticks_usec()
        samples.append((now-previous)*.001)
        steps.append(app.step_cost_us)
        previous=now
        if now-interval>=1000000:
            var rate:=(int(app.frame.tick)-mark)*1e6/((now-interval)*hz)
            if rate<.98:slow+=1
            print("RATE window ",snappedf(rate,.001)," tick ",app.frame.tick," steps (us) ",roundi(app.step_cost_us))
            mark=int(app.frame.tick)
            interval=now
    var end:=int(app.frame.tick)
    var elapsed:=(previous-start)*1e-6
    app._toggle_pause()
    app.tape.sync_writer()
    samples.sort()
    steps.sort()
    var p95:=floori((samples.size()-1)*.95)
    print("RATE total ",snappedf((end-tick)/(hz*elapsed),.0001)," FPS ",snappedf(samples.size()/elapsed,.1),
        " p95_ms ",snappedf(samples[p95],.01)," p95_step_us ",roundi(steps[p95])," slow_windows ",slow,
        " queue ",app.tape.peak_pending," flush_ms ",(Time.get_ticks_usec()-previous)*.001," samples ",app.tape.overview.size()," end ",end)
    if not ensure(app.tape.error.is_empty() and app.tape.overview.size()==end+1,"recorder gaps"):return
    app._quit()

func _trial(which:int)->void:
    if not ensure(which>=0 and which<preload("res://sandbox.gd").PRESETS.size(),"unknown trial"):return
    for arg in app.arguments:
        if arg.begins_with("--ui-language="):
            app.preferences.language=arg.trim_prefix("--ui-language=")
            app._save_settings()
            app.home.redraw_page()
    var craft:="J-7G" if which in [1,4,5] else "F-20"
    app.home._select_model(craft)
    app.selection.loadout=3
    app.selection.erase("stations")
    app.selection.hour=11.
    app.home._navigate(9)
    var editor=app.home.page.get_node("Sandbox")
    editor._apply(which)
    editor._value("testFuel",0. if "--dry-trial" in app.arguments else 75.)
    print("TRIAL fuel ",editor.draft.testFuel)
    editor._value("trialSpeed",1.)
    for opt in app.arguments:
        if opt.begins_with("--trial-model="):
            var model:String=opt.substr(14)
            if not ensure(model in editor.aircraft,"model absent in sandbox"):return
            editor._value("aircraft",model)
            editor._build()
    if not ensure(int(editor.draft.physicsHz)==540,"sandbox clock drift"):return
    if which==3:
        if "--gsh-qa" in app.arguments:
            var choice:=editor.settings.get_node("TrialGun") as OptionButton
            choice.select(16)
            choice.item_selected.emit(16)
            var round_kind:=editor.settings.get_node("TrialRoundKind") as OptionButton
            var previous_speed:float=editor.draft.testRelative
            for key in [1,2,3,0]:
                round_kind.select(key)
                round_kind.item_selected.emit(key)
                if not ensure(editor.path.roundKind==(3 if key==0 else key) and
                        editor.draft.testRelative==previous_speed,"round controls changed relative speed"):return
            editor.settings.get_node("UseMuzzleSpeed").pressed.emit()
            if not ensure(editor.draft.testRelative==editor.guns[16].speedMps,"gun reference speed"):return
            await get_tree().process_frame
            var scroller:=editor.settings.get_parent() as ScrollContainer
            scroller.scroll_vertical=roundi(choice.position.y)-65
            await grab("trial-gsh-choice",6)
        var air_toggle:=editor.panel.get_node("TrialAtmosphere") as Button
        if not ensure(air_toggle.button_pressed and editor.path.airDrag and
                      editor.path.samples!=editor.path.baseline,"missing physical path"):return
        await grab("trial-airflow",5)
        var previous:Dictionary=editor.path.duplicate(true)
        air_toggle.pressed.emit()
        if not ensure(editor.path.samples==previous.baseline and editor.path.marker==previous.marker,
                      "gravity baseline drift"):return
        if "--trial-rehearsal-qa" not in app.arguments:air_toggle.pressed.emit()
    if "--trial-rehearsal-qa" in app.arguments:
        var toggle:Button=editor.panel.get_node("Rehearsal")
        if not ensure(toggle.button_pressed and editor.path.get("rehearsed",false),"missing rehearsal"):return
        editor.number_boxes.testRange.value=300.
        var marker:Vector3=editor.relative_marker
        var velocity:Array=editor.path.velocity.duplicate()
        editor.scrub.value=1.
        if not ensure(editor.other.position.distance_to(marker)<.001,"end of path drift"):return
        editor.scrub.value=.8
        toggle.pressed.emit()
        if not ensure(not editor.conditions().testRunIn and not editor.path.has("samples"),"linear trial"):return
        toggle.pressed.emit()
        if not ensure(editor.conditions().testRunIn and editor.path.velocity==velocity and
                editor.relative_marker.distance_to(marker)<.001,"changed nominal setup"):return
        editor.side_view=true
        editor._place_pair()
        await grab("trial-rehearsal-profile",8)
        editor.side_view=false
        editor._place_pair()
        await grab("trial-rehearsal-plan",8)
        print("PREVIEW REHEARSAL ",editor.draft.aircraft," ",editor.path.samples.size()," points, time ",editor.path.duration)
    await grab("trial-%d"%which,8)
    editor.panel.get_node("LaunchTrial").pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL,"sandbox did not open"):return
    if not ensure(app.flight.camera.view==2,"trial did not start in F2 orbit"):return
    var hz:=int(app.frame.hz)
    for arg in app.arguments:
        if arg.begins_with("--rate-qa="):
            await _rate_sample(hz,clampi(int(arg.get_slice("=",1)),3,60))
            return
    var last:=ceili(hz*(3.7 if which<3 else 1.8))
    for i in 2000:
        if app.frame.tick>=last:break
        await get_tree().process_frame
    if not ensure(app.frame.tick>=last,"trial not advancing"):return
    app._toggle_pause()
    await grab("trial-%d-inspect"%which,6)
    var plate=app.hud.pause_sheet
    plate._change(5)
    await grab("trial-%d-report"%which,4)
    if which in [3,4,5]:
        var observation:Dictionary=JSON.parse_string(app.runtime.exchange('{"op":"observe"}'))
        var replica=preload("res://rig.gd").new()
        var full:PackedFloat32Array=app.runtime.skin_field(int(observation.slot))
        replica.skeleton=ImageTexture.create_from_image(Image.create_empty(64,64,false,Image.FORMAT_RGBAF))
        replica._remote_openings(observation.own.damage)
        var matched:=true
        var counted:=0
        for idx in 24:
            var n:=int(full[4*(idx*64+27)+3])
            if n==0:continue
            counted+=n
            if replica.last_lattice.is_empty():
                matched=false
                break
            for j in range(4*n):
                var offset:=4*((idx+36)*64+50)+j
                matched=matched and absf(replica.last_lattice[offset]-full[offset])<.00011
        replica._remote_openings([])
        matched=matched and replica.remote_cuts.is_empty() and replica.last_lattice.is_empty()
        replica.free()
        if not ensure(matched and counted>0,"room openings differ from local sheet damage"):return
        print("TRIAL remote openings ",counted)
        plate._change(4)
        if "--gsh-qa" in app.arguments:
            var inspected:=0
            for item in plate.battle.find_children("*","Label",true,false):
                if not item.has_meta("combat_receipt"):continue
                var ink:=item as Label
                var chars:=ink.get_theme_font("font").get_string_size(ink.text,HORIZONTAL_ALIGNMENT_LEFT,-1,
                    ink.get_theme_font_size("font_size"))
                if not ensure(chars.x<=ink.size.x,"truncated contact row"):return
                inspected+=1
            if not ensure(inspected>0,"no readable gun receipt"):return
        await grab("trial-%d-received"%which,4)
    if which>=3:
        var sheets:=0
        for part in app.frame.own.damage:
            if part.get("openedM2",0.)>0.:
                sheets+=1
                print("TRIAL sheet ",part.id," area ",part.openedM2," local ",part.health)
        print("TRIAL opened ",sheets," integrity ",app.frame.state.integrity)
    app._command("replay")
    if not ensure(app.mode==app.State.REPLAY,"trial tape did not open"):return
    var viewer=app.playback
    viewer.playing=false
    var rate_menu:OptionButton=viewer.get_node("PlaybackRate")
    var previous_rate:=rate_menu.selected
    if not ensure(rate_menu.get_item_text(0)=="1/64 ×" and rate_menu.get_item_text(previous_rate)=="1 ×","replay rate labels"):return
    rate_menu.select(0)
    rate_menu.item_selected.emit(0)
    if not ensure(viewer.speed==1./64.,"replay slowest rate"):return
    rate_menu.select(previous_rate)
    rate_menu.item_selected.emit(previous_rate)
    if not ensure(viewer.speed==1.,"replay rate restore"):return
    if app.run_config.get("testPair",false) or app.run_config.sandbox>1:
        if not ensure(app.flight.camera.view==2,"lost approach camera"):return
    var pause_tick=viewer.frame.tick
    var key_mode:=InputEventKey.new()
    key_mode.keycode=KEY_SLASH
    key_mode.pressed=true
    viewer.control(key_mode)
    key_mode.pressed=false
    viewer.control(key_mode)
    if not ensure(app.flight.ownship.mode==6,"replay first tap must show material stress"):return
    if not ensure(viewer.frame.tick==pause_tick,"replay model key moved paused tick"):return
    key_mode.pressed=true
    viewer.control(key_mode)
    key_mode.pressed=false
    viewer.control(key_mode)
    if not ensure(app.flight.ownship.mode==0,"replay model double tap"):return
    key_mode.pressed=true
    viewer.control(key_mode)
    viewer.inspection.update(Time.get_ticks_msec()+500,true)
    if not ensure(viewer.inspection.opened,"replay model selector"):return
    viewer.inspection.select(5)
    key_mode.pressed=false
    viewer.control(key_mode)
    viewer.seek(0)
    if not ensure(app.flight.ownship.mode==5,"replay seek lost inspection"):return
    viewer.inspection.select(0)
    if not ensure(viewer.ticks.size()==viewer.chart_data.size(),"missing trial plot"):return
    var strike:=-1
    var ledger:=false
    for row in viewer.events:
        var ev:Dictionary=row[1]
        if ev.key in ["direct","proximity"] and ev.get("workJ",0.)>0.:
            var shares:=0.
            for contact in ev.get("received",[]):shares+=float(contact.workJ)
            if not ensure(absf(shares-ev.workJ)<.75,"event work split differs after replay"):return
            var received:=preload("res://flight_history.gd").receipt(ev,app.frame)
            if not ensure(not received.is_empty(),"lost contact metadata during replay"):return
            print("RECEIVED ",received.model," ",received.summary," J ",shares)
            if "--gsh-qa" in app.arguments:
                if not ensure(ev.gun==16 and ev.roundKind==3 and ev.has("shellJ"),"round metadata missing"):return
                print("GSH CONTACT ",received.lines)
                if ev.has("reserveJ"):
                    if not ensure(ev.exitJ==0. and not ev.has("backJ") and ev.rimJ<=ev.thermalJ,
                                  "replay duplicated an outgoing round or heat"):return
            ledger=true
        if strike<0 and ev.key in ["impact","scrape","structure","water","collision","bridge","touchdown","direct","proximity","inert_contact","ricochet","inert_exit"]:strike=int(row[0])
        if ev.key not in ["part_impact","shedding"]:print("TRIAL ",ev.key," at ",ev.tick+ev.get("fraction",0.)," part ",ev.part)
    if which in [3,4,5] and not ensure(ledger,"missing work in contact preset"):return
    if which>=7 and strike<0:strike=viewer.ticks.size()/2
    if not ensure(strike>=0,"expected a contact for preset "+str(which)):return
    viewer.seek(strike)
    if which==3 and "--metal-qa" in app.arguments:
        var index:=strike
        # Seek to a recorded emission, never create one for the picture.
        while index<viewer.ticks.size() and (viewer.frame.get("metal",[]).is_empty() or
                not is_instance_valid(app.flight.metal) or not app.flight.metal.visible):
            index+=1
            if index<viewer.ticks.size():viewer.seek(index)
        if not ensure(index<viewer.ticks.size(),"no luminous contact in recorded frames"):return
        var marks:Array=viewer.frame.metal.duplicate(true)
        for key in app.flight.metal.offsets:
            var cut:Array=app.flight.metal.offsets[key]
            var shift:=Vector3(cut[2]).length()
            print("Paint offset m ",shift)
            if "--gsh-qa" in app.arguments and app.frame.own.id=="F-20" and int(key)==16*int(marks[0][0]):
                if not ensure(shift<=float(marks[0][6])*.0005,"glint more than a bore radius from the facing"):return
        var frame_buffer:PackedFloat32Array=app.flight.metal.records.slice(0,app.flight.metal.count*16)
        viewer.seek(0)
        if not ensure(not app.flight.metal.visible,"residual contact before firing"):return
        viewer.seek(index)
        if not ensure(viewer.frame.metal==marks and
                  app.flight.metal.records.slice(0,app.flight.metal.count*16)==frame_buffer,"seek changed impact"):return
        viewer.visible=false
        var face:Array=marks[0]
        var geo=app.flight.geo
        var centre:Vector3=geo.local(face[2])+preload("res://rig.gd").vec(face[3])*float(face[1])
        var normal:Vector3=preload("res://rig.gd").vec(face[4]).normalized()
        var transverse:=normal.cross(Vector3.UP if absf(normal.y)<.9 else Vector3.RIGHT).normalized()
        var rig_basis:Basis=app.flight.ownship.basis
        var old_pose:Transform3D=app.flight.camera.transform
        for i in 3:
            var offset:Vector3=[normal*3.45+transverse*1.45+rig_basis.y*.8,
                    normal*2.5-transverse*2.6+rig_basis.y*.5,normal*1.85+rig_basis.y*2.65][i]
            app.flight.camera.look_at_from_position(centre+offset,centre)
            viewer._pin()
            await grab("round-contact-"+str(i),4)
            if i==2 and "--gsh-qa" in app.arguments:
                app.flight.metal.hide()
                await grab("round-contact-no-glints",3)
                var fx=app.flight.fx
                var sheets:bool=fx.fragments_batch.visible
                var dust:bool=fx.sprite_node.visible
                fx.fragments_batch.hide()
                await grab("round-contact-no-sheet",3)
                fx.fragments_batch.visible=sheets
                fx.sprite_node.hide()
                await grab("round-contact-no-dust",3)
                fx.sprite_node.visible=dust
                print("CONTACT LAYERS bodies ",viewer.frame.objects.size()," loose ",viewer.frame.debris.size(),
                    " sheets ",fx.breakup_field.visible_instance_count," sprites ",fx.sprites.visible_instance_count)
                app.flight.fx.hide()
                await grab("round-contact-skin",3)
                app.flight.fx.show()
                app.flight.metal.show()
                print("RECORDED LIGHTS ",marks.size(),"  current triangles ",app.flight.metal.count)
            viewer._pin()
        for ms in [13,40,115]:
            var pos:=index
            while pos+1<viewer.ticks.size() and (viewer.ticks[pos]-viewer.ticks[index])*1000<hz*ms:pos+=1
            viewer.seek(pos)
            var step_centre:Vector3=centre+preload("res://rig.gd").vec(face[3])*float(viewer.ticks[pos]-viewer.ticks[index])/float(hz)
            app.flight.camera.look_at_from_position(step_centre+normal*3.5+transverse*1.2+rig_basis.y*.8,step_centre)
            viewer._pin()
            await grab("round-after-"+str(ms),4)
            viewer._pin()
        viewer.visible=true
        app.flight.camera.transform=old_pose
        viewer.seek(strike)
    viewer._units()
    app.flight.camera.pan(Vector2(228.,-18.))
    viewer.seek(strike)
    viewer._pin()
    viewer._panel(1)
    if not ensure(viewer.camera_lock.visible and not viewer.plot.visible,"compact replay"):return
    viewer._panel(2)
    if not ensure(not viewer.camera_lock.visible and not viewer.play.visible,"hidden replay"):return
    viewer._panel(0)
    var saved:Array=app.flight.replay_anchor.duplicate()
    viewer.advance(1)
    if not ensure(saved==app.flight.replay_anchor,"trial camera moved"):return
    await grab("trial-%d-event"%which,4)
    viewer._pin()
    viewer._follow()
    var relative:Transform3D=app.flight.follow_transform
    viewer.advance(1)
    if not ensure(relative.is_equal_approx(app.flight.follow_transform),"lost follow transform"):return
    viewer._follow()
    if which<3:
        var motion:=Vector3(viewer.frame.own.velocity[0],0.,viewer.frame.own.velocity[2]).normalized()
        var right:=motion.cross(Vector3.UP)
        var centre:Vector3=app.flight.ownship.position+motion*14.-Vector3.UP*float(viewer.frame.state.agl)*.5
        var eye:=centre+right*41.+Vector3.UP*9.-motion*7.
        app.flight.camera.look_at_from_position(eye,centre)
        viewer._pin()
    var inspect:bool="--step-qa" in app.arguments
    if inspect and which<3:
        viewer._pin()
        var travel:=Vector3(viewer.frame.own.velocity[0],0.,viewer.frame.own.velocity[2]).normalized()
        var focus:Vector3=app.flight.ownship.position+travel*11.65-Vector3.UP*float(viewer.frame.state.agl)*.55
        app.flight.camera.fov=48.
        app.flight.camera.look_at_from_position(focus+travel.cross(Vector3.UP)*32.5+Vector3.UP*6.-travel*2.,focus)
        viewer._pin()
    if inspect and which>=3:
        var target:Vector3=Vector3.ZERO
        for part in viewer.frame.own.damage:
            if part.has("breach") and part.get("openedM2",0.)>0.:
                target=Vector3(part.breach[0],part.breach[1],part.breach[2])
                break
        var rig=app.flight.ownship
        var at:Vector3=rig.global_transform*target
        var eye:Vector3=rig.global_transform*(target+Vector3(-3.,4.,1.))
        app.flight.camera.look_at_from_position(eye,at)
        viewer._follow()
    var first:=maxi(0,strike-roundi(hz*(.05 if inspect else .24)))
    viewer.seek(first)
    var name_suffix:="" if viewer.frame.own.id==craft else "-"+str(viewer.frame.own.id)
    var dir:=folder+("/step-" if inspect else "/trial-")+str(which)+name_suffix+("-dry" if "--dry-trial" in app.arguments else "")+"/"
    DirAccess.make_dir_recursive_absolute(dir)
    viewer.visible=false
    var count:=0
    var until:=mini(viewer.ticks.size(),strike+roundi(hz*(.65 if which<3 else .32)))
    var step:=maxi(1,roundi(hz/72.)) if which<3 else 1
    if "--sample-qa" in app.arguments:
        step=maxi(1,roundi(hz/48.))
        dir=dir.trim_suffix("/")+"-sample/"
        DirAccess.make_dir_recursive_absolute(dir)
    if inspect:
        until=mini(viewer.ticks.size(),strike+roundi(hz*.23))
        step=1
    for i in range(first,until,step):
        if i>first:viewer._show(i,false)
        var sites:PackedFloat64Array=viewer.frame.get("burnSites",PackedFloat64Array())
        if not ensure(sites.size()==10*int(viewer.frame.get("siteCount",0)),"lost replay burn site"):return
        var pieces:PackedFloat32Array=viewer.frame.get("shards",PackedFloat32Array())
        var reported:=0
        for cloud in viewer.frame.wreckage:reported+=int(cloud.count)
        if not ensure(pieces.size()==16*reported,"incomplete fragment stream"):return
        if not pieces.is_empty():
            if not ensure(app.flight.fx.fragments_batch.position.is_equal_approx(app.flight.ownship.position),"fragment origin drifted from recording aircraft"):return
        await RenderingServer.frame_post_draw
        if not ensure(get_viewport().get_texture().get_image().save_png(dir+"%04d.png"%count)==OK,"trial frame"):return
        count+=1
    viewer.visible=true
    if which<3:
        for row in viewer.events:
            if row[1].key not in ["breakup","water_breakup"]:continue
            viewer.seek(mini(int(row[0])+1,viewer.ticks.size()-1))
            if int(viewer.frame.own.end)!=6:continue
            if not ensure(not is_finite(viewer.chart_data[viewer.cursor].w),"retired airspeed still plotted"):return
            if not ensure(viewer.info.text.begins_with("残件") or viewer.info.text.begins_with("仅余碎片"),"inactive airframe readout"):return
            await grab("trial-%d-survivor"%which,5)
            break
    app._end_replay()
    app._command("exit")
    await grab("trial-%d-return"%which,10)
    ensure(app.home.section==9,"trial back did not return to editor")
    print("TRIAL COMPLETE ",which," frames ",count," hz ",hz," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _storm(preset:int,seed_id:int)->void:
    var folder_name:="storm-%d-%d"%[preset,seed_id]
    app.home._select_model("MiG-29A")
    app.selection.merge({"weather":preset,"weatherSeed":seed_id,"scenario":0,"hour":15.8,"loadout":3},true)
    app._start()
    for i in 4000:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL,"weather start"):return
    app.flight.switch(1)
    await grab(folder_name+"-orbit",29)
    app.flight.switch(0)
    await grab(folder_name+"-nose",20)
    app._toggle_pause()
    var air=app.flight.air
    var sample:Dictionary=app.frame.state.atmosphere
    var tick:=int(app.frame.tick)
    print("STORM ",preset," ",seed_id," base ",sample.base," top ",sample.top," nearest ",air.local_base," ",air.local_top," cover ",sample.cover," ",air.local_cover," rain ",sample.rain)
    if not ensure(absf(sample.base-air.local_base)<2. and absf(sample.top-air.local_top)<6. and absf(sample.cover-air.local_cover)<.002,"weather mismatch"):return
    var sheet=app.hud.pause_sheet
    sheet._change(3)
    sheet.display.span=236000.
    sheet.display.sync(app.frame)
    await grab(folder_name+"-map",15)
    sheet.weather_switch.select(1)
    sheet.weather_switch.item_selected.emit(1)
    await grab(folder_name+"-tops",5)
    sheet.weather_switch.select(2)
    sheet.weather_switch.item_selected.emit(2)
    await grab(folder_name+"-rain",5)
    app._replay()
    if not ensure(app.tape.header.config.get("weatherSeed",-1)==seed_id,"missing weather seed on disk"):return
    air.setup(app.tape.header.config)
    var viewer=app.playback
    viewer.playing=false
    viewer.seek(viewer.tape.at_tick(tick))
    if not ensure(viewer.frame.state.atmosphere==sample and absf(sample.base-air.local_base)<2.,"weather tape drift"):return
    viewer.seek(0)
    if not ensure(absf(viewer.frame.state.atmosphere.top-air.local_top)<6.,"weather rewind drift"):return
    print("WEATHER COMPLETE ",preset," seed ",seed_id)
    app._end_replay()
    app._quit(0 if app.error_count==0 else 1)

func _airfields()->void:
    var plan:Dictionary=app.selection.duplicate(true)
    if mobile:
        app.preferences.palette=1
        get_window().content_scale_size=Vector2i(1300,740)
    await get_tree().process_frame
    app.home._navigate(4)
    var tab_right:=0.
    for child in app.home.page.get_children():
        if child is Button and child.position.y==0. and child.size.y==63.:
            if not ensure(child.position.x>=tab_right-.1,"overlapping top navigation"):return
            tab_right=child.position.x+child.size.x
    for i in app.fields.size():
        var f:Dictionary=app.fields[i]
        app.home._pick_entry("map/"+str(i))
        await get_tree().process_frame
        var pane=app.home.reader.get_node("AirfieldGuide")
        var tag:="field-"+str(f.id)+"-"+str(f.end)
        if not ensure(pane.picture.texture!=null and pane.chart.packet.selected_runway==i,"missing airport "+tag):return
        if not ensure(pane.model_picture.texture!=null and pane.model_picture.size.x>pane.picture.size.x and pane.model_picture.get_rect().end.x<=pane.picture.position.x and not pane.chart.visible,"airport model must lead "+tag):return
        await grab(tag,3)
        for label in pane.body.get_children():
            if label.has_meta("body_copy"):
                print("BODY ",tag," ",label.get_line_count()," / ",label.get_visible_line_count()," h ",label.size.y)
                if not ensure(label.get_line_count()<=label.get_visible_line_count(),tag+" clipped paragraph"):return
        if preload("res://airfield_guide.gd").photos.has(f.id+"-apron"):
            if not ensure(pane.body.get_node("ApronView").texture!=null,"missing apron "+tag):return
            pane.body.get_node("ApronViewZoom").pressed.emit()
            if not ensure(pane.full_photo.visible and pane.selected_media==f.id+"-apron","apron zoom "+tag):return
            await grab(tag+"-apron",3)
            if not ensure(pane.step_back() and pane.readout.visible,"apron return "+tag):return
        if i in [0,4,9] or f.id=="XMAA":
            pane.body.get_node("AirportModelZoom").pressed.emit()
            if not ensure(pane.full_photo.visible,"model did not expand"):return
            pane._display(0)
            pane.body.get_node("AirportSatelliteZoom").pressed.emit()
            await grab(tag+"-photo",3)
            pane._display(0)
            pane.readout.get_node("ViewChart").pressed.emit()
            await grab(tag+"-map",3)
            pane.layer_buttons[0].pressed.emit()
            if not ensure(pane.chart.layer_index==0,"terrain toggle"):return
            pane._display(0)
            pane.layer_buttons[0].pressed.emit()
            if not ensure(pane.chart.layer_index==1,"aerial toggle"):return
        if str(f.end)=="05R" and f.id=="RCTP":
            pane.body.get_node("Runway05L").pressed.emit()
            await get_tree().process_frame
            if not ensure(app.home.entry=="map/8","neighbouring runway not selected"):return
    if not ensure(app.selection==plan,"viewing an airport changed the flight plan"):return
    print("AIRFIELD COMPLETE ",app.fields.size()," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _missions()->void:
    if mobile:
        app.preferences.palette=1
        get_window().content_scale_size=Vector2i(1300,740)
    await get_tree().process_frame
    var before:Dictionary=app.selection.duplicate(true)
    app.home._navigate(5)
    var lib=app.home.page.get_node("MissionLibrary")
    await grab("missions",6)
    if not ensure(lib.filters.models==[before.aircraft] and lib.filters.bases==[before.runway],"mission defaults"):return
    lib.body.get_node("AircraftFilter").pressed.emit()
    lib._all("models",false)
    # Two airliners without a seat for the player are the negative control.
    lib.body.find_child("PickA340-313",true,false).pressed.emit()
    lib.body.get_node("ShowTasks").pressed.emit()
    await grab("missions-closed",3)
    if not ensure(lib.primary.disabled and lib.choices.is_empty(),"AI-only pilot"):return
    lib._choose("models")
    lib._toggle("models","A340-313")
    lib._toggle("models","B737-800")
    if not ensure(not "B737-800" in lib.pilots and lib.choices.is_empty(),"AI airliner offered to the player"):return
    lib._toggle("models","F-15C")
    if not ensure("F-15C" in lib.pilots and not lib.choices.is_empty(),"F-15C has no playable missions"):return
    lib._toggle("models","F-15C")
    for id in ["J-7G","F-20","MiG-29A","F-5A"]:lib._toggle("models",id)
    await grab("missions-fleet",3)
    lib.body.get_node("AirportFilter").pressed.emit()
    lib.body.find_child("Pick9",true,false).pressed.emit()
    await grab("missions-airports",3)
    lib.body.get_node("ShowTasks").pressed.emit()
    lib.body.get_node("Filter1").pressed.emit()
    await grab("missions-formation",3)
    if not ensure(lib.choices.any(func(row):return row.wingman=="B737-800" or row.opponent=="B737-800"),"no airliner formation"):return
    lib._change_group(2)
    var match_:int=lib.choices.find_custom(func(row):
        var ids:=[row.aircraft,row.opponent,row.wingman,row.opposingWingman]
        return row.aircraft=="J-7G" and row.runway==9 and ids.all(func(k):return ids.count(k)==1))
    if not ensure(match_>=0,"no mixed team"):return
    lib._page(match_/lib.limit)
    lib.body.get_node("Mission"+str(match_)).pressed.emit()
    if not ensure(before==app.selection,"filter modified active plan"):return
    var desired:Dictionary=lib.draft()
    if not ensure(not desired.has("stations"),"stale custom loadout"):return
    lib.save_path=folder+"/mission-test.ini"
    lib._store(1)
    await grab("missions-mixed",3)
    lib.saved.clear()
    if not ensure(lib.saved.load(lib.save_path)==OK,"test plan missing"):return
    lib._load(1)
    await grab("missions-plan",6)
    for k in ["aircraft","opponent","opposingWingman","wingman","runway","scenario"]:
        if not ensure(desired[k]==app.selection[k],"mismatch restoring "+k):return
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if not ensure(sim.open(app.data_root),"mission runtime"):return
    var start:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":app._normalize(app.selection)})))
    if not ensure(start.ok,"mission start"):return
    var actual:Dictionary=JSON.parse_string(sim.exchange('{"op":"observe","director":true}'))
    if not ensure(actual.own.id==desired.aircraft and actual.peers.size()==3,"missing formation member"):return
    var others:=[desired.wingman,desired.opponent,desired.opposingWingman]
    for i in 3:
        if not ensure(actual.peers[i].id==others[i] and int(actual.peers[i].team)==(0 if i==0 else 1),"wrong team"):return
    sim.close()
    print("MISSION COMPLETE ",desired.aircraft," ",others," runway ",desired.runway," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _exhibits()->void:
    const SHOP=preload("res://store_manual.gd")
    const BENCH=preload("res://detector_lab.gd")
    var before:Dictionary=app.selection.duplicate(true)
    if mobile:
        app.preferences.palette=1
        get_window().content_scale_size=Vector2i(1300,740)
    await get_tree().process_frame
    app.home._navigate(4)
    for code in SHOP.TYPES:
        app.home._pick_entry("load/"+str(code))
        await get_tree().process_frame
        var exhibit=app.home.reader.get_node("StoreManual")
        if not ensure(exhibit.specimen.has_meta("extent") and exhibit.camera.size>0.,"unframed exhibit"):return
        if not ensure(exhibit.titles.count("演示")==1,"missing or duplicated demo "+str(code)):return
        if not exhibit.lab.enabled:
            exhibit.show_section(exhibit.titles.find("演示"))
            var orbit:=exhibit.panel.get_node("ExhibitOrbit") as HSlider
            orbit.value=90.
            if not ensure(is_equal_approx(exhibit.yaw,PI*.5) and exhibit.plate==null,"inert exhibit demo "+str(code)):return
            exhibit.show_section(0)
        await grab("overview-"+str(code),2)
        if code in [32,33,34]:
            if not ensure(not exhibit.lab.enabled and exhibit.plate==null and "展品说明" in exhibit.titles,
                "ground test item missing its static exhibit"):return
            exhibit.show_section(exhibit.titles.find("展品说明"))
        elif code==36:
            # Red Top is a non-launchable Lightning exhibit. The live
            # detector controls would be misleading for a display store.
            var fits:int=exhibit.titles.find("适用机型")
            if not ensure(not exhibit.lab.enabled and exhibit.plate==null and "演示" in exhibit.titles and
                    fits>=0 and exhibit.sections[fits][1].size()==1 and exhibit.sections[fits][1][0][3]=="air/Lightning-F6" and
                    exhibit.sections[0][1][4][3]=="air/Lightning-F6","missing Lightning display or active detector"):return
            exhibit.show_section(fits)
        elif code in [8,9] or code in preload("res://designations.gd").TANK_TYPES:
            if not ensure(not exhibit.lab.enabled and exhibit.plate==null,"sensor on inert exhibit"):return
            if code in preload("res://designations.gd").TANK_TYPES:
                if not ensure("充填" in exhibit.titles,"missing tank mass table for "+str(code)):return
                exhibit.tabs[exhibit.titles.find("充填")].pressed.emit()
                var core:Node=exhibit.specimen.get_node("FunctionalGroups")
                for percent in [0,1,25,50,75,99,100,36]:
                    exhibit.tank_slider.value=percent
                    var h:float=core.fuel_level
                    var f:=(acos(-h)+h*sqrt(1.-h*h))/PI
                    var expected:float=app.home.store_dry[code]+percent*.01*app.home.store_capacity[code]
                    if not ensure(absf(f-percent*.01)<.00001 and exhibit.tank_total.text=="%.1f kg"%expected,
                            "tank volume or mass drift for "+str(code)):return
                core.set_fuel_fraction(.36,1.,.5)
                if not ensure(core.transferring and core.leaking,"missing tank flow state"):return
                exhibit.controls[0].pressed.emit()
                exhibit.controls[1].pressed.emit()
                if not ensure(not core.transferring and not core.leaking and is_equal_approx(core.fuel_fill,.36),"tank state leaked"):return
                var saved:Dictionary=exhibit.save_reader()
                exhibit.show_section(0)
                exhibit.fuel_fraction=.9
                exhibit.restore_reader(saved)
                if not ensure(exhibit.tank_slider.value==36.,"tank history did not restore"):return
        else:
            exhibit.show_section(1)
            if not ensure(exhibit.plate!=null and exhibit.plate.lab==exhibit.lab,"inactive exhibit graph"):return
            var slow:=BENCH.new(code)
            var fast:=BENCH.new(code)
            for i in 90:slow.advance(1./30.)
            for i in 1080:fast.advance(1./360.)
            if not ensure(slow.trace==fast.trace and slow.element==fast.element and slow.phase==fast.phase,"step-dependent graph"):return
            if not ensure(absf(fast.balance_error())<.00001 and absf(fast.energy+fast.joules_used-240.)<.000001,"bench energy drift"):return
            if not ensure(fast.radar()==(code in [6,7,16,26,30,35,37,38,42]),"wrong sensor family"):return
            if fast.radar():
                if not ensure(fast.phase==0. and fast.transmitted>0.,"unexpected radar wheel"):return
            elif fast.imaging():
                if not ensure(fast.phase==0. and fast.transmitted>0. and fast.bands.is_empty(),"imager must sample without a rotating mask"):return
            else:
                var open:=0
                for entry in fast.trace:
                    if entry.x>0.:open+=1
                if not ensure(open>0 and open<fast.trace.size(),"static mask"):return
            slow.illuminated=false
            slow.advance(1.)
            if not ensure(slow.transmitted==0. and slow.signal_level<.00001,"occluded source received"):return
            var remaining:=slow.energy
            slow.power=false
            slow.advance(.5)
            if not ensure(slow.energy==remaining,"battery drained with power removed"):return
            if fast.cooling>0:
                var natural:=BENCH.new(code)
                natural.cooler=false
                natural.advance(3.)
                if not ensure(natural.element>fast.element and natural.energy>fast.energy,"cooling has no cost"):return
            exhibit._reset()
            exhibit.lab.advance(3.)
            exhibit._pause()
            var angle:float=exhibit.lab.phase
            exhibit._process(.4)
            if not ensure(exhibit.lab.phase==angle,"bench pause ignored"):return
            exhibit._pause()
        await grab("exhibit-"+str(code),4)
        if exhibit.lab.enabled:
            var motor_tab:int=exhibit.titles.find("动力")
            if not ensure(motor_tab>=0,"missing motor bench "+str(code)):return
            exhibit.show_section(motor_tab)
            if not ensure(exhibit.curve.rows.size()>2,"empty motor curve "+str(code)):return
            if not ensure(exhibit.motor_summary.get_rect().end.y<=exhibit.motor_toggle.position.y,"motor control overlaps remaining mass"):return
            var normal:Array=exhibit.curve.rows
            exhibit.motor_slider.value=exhibit.motor_slider.max_value
            if not ensure(exhibit.curve.cursor==normal.size()-1 and normal.back()[2]==0. and normal.back()[4]<normal[0][4],"spent mass "+str(code)):return
            exhibit.motor_toggle.pressed.emit()
            if not ensure(exhibit.curve.rows.back()[4]==normal[0][4] and exhibit.curve.rows[1][1]==0.,"failed motor consumed inventory"):return
            exhibit.motor_toggle.pressed.emit()
            exhibit.motor_slider.value=roundf(.58*exhibit.motor_slider.max_value)
            if not ensure(exhibit.curve.rows==normal,"different curve after reset"):return
            if code in [3,38,39]:await grab("motor-"+str(code),4)
        var payload_tab:int=exhibit.titles.find("战斗部")
        if not ensure((payload_tab>=0)==app.home.trial_stores.entries.has(int(code)),"unexpected payload tab "+str(code)):return
        if payload_tab>=0:
            exhibit.show_section(payload_tab)
            var board=exhibit.payload_board
            if not ensure(board!=null and board.record.get("ok",false),"missing payload samples"):return
            if code in [7,14,26,35]:
                await grab("payload-"+str(code),4)
                board.move_to(Vector2(1.7,0.))
                board.select(1)
                await grab("payload-cross-"+str(code),4)
                board.reset()
        if code in [2,5,7,15,8,16,26,29,30,31,35,37,38,39,40,41,42,43] or code in preload("res://designations.gd").TANK_TYPES:
            exhibit.get_node("内构").pressed.emit()
            await grab("exhibit-core-"+str(code),3)
        exhibit.show_section(exhibit.tabs.size()-1)
        await get_tree().process_frame
        if not ensure(not exhibit.history.is_empty(),"missing exhibit background"):return
        if exhibit.lab.enabled:
            exhibit._process(.4)
            exhibit.show_section(1)
            exhibit._power()
            if not ensure(not exhibit.lab.power,"switch did not reconnect after tab change"):return
    if not ensure(app.selection==before,"bench mutated live plan"):return
    print("EXHIBIT COMPLETE ",SHOP.TYPES.size()," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _eagle()->void:
    await get_tree().process_frame
    if not ensure("F-15C" in app.home.aircraft_options,"Eagle seat missing"):return
    app.home._select_model("F-15C")
    app.selection.scenario=4
    app.selection.weather=0
    app.selection.hour=11.25
    if not ensure("J-12" in app.models and "J-12" in app.home.aircraft_options,"Nanchang seat missing"):return
    if not ensure("F-5A" in app.models and "F-5A" not in app.home.aircraft_options,"missing AI-only companion"):return
    app.selection.wingman="J-12"
    app.selection.opponent="J-7G"
    app.home.redraw_page()
    await grab("eagle-plan",14)
    app.home._navigate(6)
    await grab("eagle-loadout",8)
    app.home._navigate(0)
    app.home.primary.pressed.emit()
    for i in 3200:
        if app.mode==app.State.LOCAL:break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL,"Eagle did not start"):return
    while is_instance_valid(app.cover):await get_tree().process_frame
    var rig=app.flight.ownship
    if not ensure(rig.id=="F-15C" and rig.flight_deck!=null,"missing Eagle cockpit"):return
    if not ensure(app.frame.own.motors.size()==2 and app.frame.state.engines.size()==2,"Eagle engine count"):return
    app._command("camera",0.)
    await grab("eagle-flight",20)
    app._command("camera",4.)
    await grab("eagle-panel",10)
    app._command("camera",1.)
    app.flight.camera.pan(Vector2(-364.,-45.))
    await grab("eagle-formation",12)
    var other:String=app.selection.wingman
    var partner:int=-1
    for peer in app.frame.peers:
        if peer.id==other:partner=int(peer.slot)
    if not ensure(partner>=0,"missing companion"):return
    app.flight.observer.choose(app.flight,1,"a"+str(partner))
    app.flight.camera.pan(Vector2(260.,-86.))
    await grab("eagle-companion",20)
    app._command("camera",4.)
    app.driver.button("engine1")
    var begin:int=app.frame.tick
    for i in 500:
        if app.frame.tick>=begin+1080:break
        await get_tree().process_frame
    if not ensure(not app.frame.state.engines[0].run and app.frame.state.engines[1].run,"independent switch"):return
    var rpm:={}
    for needle in rig.flight_deck.needles:
        if needle.dial.key in ["rpm0","rpm1"]:rpm[needle.dial.key]=needle.angle
    if not ensure(rpm.size()==2 and absf(rpm.rpm0-rpm.rpm1)>.015,"coupled shaft indications"):return
    await grab("eagle-left-off",8)
    app._toggle_pause()
    var tick:int=app.frame.tick
    var motor:Array=app.frame.own.motors.duplicate(true)
    app._command("replay")
    if not ensure(app.mode==app.State.REPLAY,"Eagle tape failed"):return
    var viewer=app.playback
    viewer.playing=false
    viewer.seek(viewer.ticks.size()-1)
    if not ensure(viewer.frame.own.motors==motor and viewer.frame.tick==tick,"Eagle motor replay drift"):return
    viewer.seek(1)
    if not ensure(viewer.frame.state.engines[0].run,"shutdown leaked backwards"):return
    await grab("eagle-replay",9)
    print("EAGLE COMPLETE ",other," rpm ",rpm," errors ",app.error_count)
    app._end_replay()
    app._quit(0 if app.error_count==0 else 1)

func _guide_check()->void:
    app.home._navigate(4)
    for model in app.home.catalog:
        app.home._pick_entry("air/"+model)
        var guide=app.home.reader.get_node("AircraftGuide")
        var stage=app.home.reader.find_child("GuideStage",true,false)
        if not ensure(stage!=null and stage.rig.mode==app.home.guide_display,"guide display did not persist"):return
        guide.get_node("Display0").pressed.emit()
        var archived:bool=preload("res://wiki_history.gd").AIR.has(model)
        var table:bool=preload("res://performance.gd").maps.has(app.home.charts[model].engines[0].id)
        if not ensure(guide.tabs.size()>=6 and "历史" not in guide.titles and (not guide.history.is_empty())==archived and "传感器" in guide.titles and ("试算" in guide.titles)==table
            and "接地" in guide.titles and guide.sections[0][1].size()==6,"missing aircraft guide "+model):return
        if model in app.home.aircraft_options:
            if not ensure(guide.sections[4][1].size()==(3 if model=="B737-800" else 6),"incorrect seat data for "+model):return
        for i in guide.tabs.size():
            guide.tabs[i].pressed.emit()
            if not ensure(guide.current==i,"inactive aircraft tabs"):return
            await RenderingServer.frame_post_draw
            if i==0 or model=="F-15C":await grab("guide-"+model+"-"+str(i),5)
            if guide.titles[i]=="试算":
                var q0:String=guide.lab_readings[0].text
                var mass0:float=guide.performance.mass
                guide.lab_sliders.speed.value=250.
                if not ensure(q0!=guide.lab_readings[0].text and mass0==guide.performance.mass,"speed/pressure coupling"):return
                var q1:String=guide.lab_readings[0].text
                guide.lab_sliders.fuel.value=32.
                if not ensure(guide.performance.mass<mass0 and q1==guide.lab_readings[0].text,"fuel changed dynamic pressure"):return
            if i==0:
                # Read the actual viewport, not just the requested orbit.
                var pixels:Image=stage.get_texture().get_image()
                var silhouette:=pixels.get_used_rect()
                if not ensure(silhouette.size.x>pixels.get_width()*.38 and silhouette.size.x>silhouette.size.y*1.35,
                        "unsettled or head-on opening view "+model):return
        if model in app.home.aircraft_options:
            if not ensure(guide.interior and not guide.get_node("Display5").visible,"cockpit display leak "+model):return
            guide.show_section(0)
        if not ensure(guide.get_node("Display5").is_visible_in_tree(),"cutaway inaccessible "+model):return
        guide.get_node("Display5").pressed.emit()
        if not ensure(stage.rig.mode==5,"guide cutaway switch"):return
        guide.show_section(0)
        await grab("guide-"+model+"-core",4)
        if model=="J-7G":
            guide.get_node("Display0").pressed.emit()
            for view in [["side",-PI*.5,.0],["under",-.956,-.59],["front",-.37,-.18]]:
                guide.yaw=view[1]
                guide.tilt=view[2]
                guide._position()
                await grab("guide-J-7G-"+view[0],5)
            guide.get_node("Display5").pressed.emit()
        print("Guide verified ",model)
    app._quit(0 if app.error_count==0 else 1)

func _offshore()->void:
    var plan:float=app.selection.hour
    app.preferences.backdrop=2
    app.home._navigate(6)
    app.home._select_model("F-15C")
    await grab("offshore-start")
    var bar=app.home.page.find_child("SkyTime",true,false)
    if not ensure(bar!=null and app.bay.lighting!=null,"sky controls unavailable"):return
    for t in [721,1000,1040,1320,120]:
        app.bay.reset_view()
        bar.value=t
        await grab("offshore-"+str(t),18)
        if not ensure(absf(app.bay.lighting.current_hour-t/60.)<.0001 and app.selection.hour==plan,"clock leaked into plan"):return
        var btn=app.home.page.find_child("SkyLook",true,false)
        if not btn.disabled:
            btn.pressed.emit()
            await grab("light-"+str(t),13)
    for backdrop in [0,3]:
        app.bay.choose_backdrop(backdrop)
        if not ensure(not app.bay.lighting.visible and app.bay.studio.environment==app.bay._sky,"lingering sky"):return
    app._quit(0 if app.error_count==0 else 1)

func _switch_fields()->void:
    app.home._navigate(0)
    var previous=app.flight.get_instance_id()
    var first:int=app.selection.runway
    for i in [8,6,4,1,2,9,first]:
        app.selection.runway=i
        var start:=Time.get_ticks_msec()
        app._plan_changed("runway")
        if not ensure(app.field_wait,"change not queued"):return
        var worst:=0
        var frames:=0
        if i==8 or i==6:
            await get_tree().process_frame
            continue
        if i==4:await grab("field-loading",2)
        while app.field_wait and Time.get_ticks_msec()-start<30000:
            var then:=Time.get_ticks_msec()
            await get_tree().process_frame
            frames+=1
            worst=maxi(worst,Time.get_ticks_msec()-then)
        if not ensure(not app.field_wait and app.flight.get_instance_id()==previous,"rebuilt scene or timed out"):return
        if not ensure(app.flight.config.runway==i and app.flight.camera.runway==app.fields[i] and app.flight.ground.field==app.fields[i],"wrong airport"):return
        var active:=0
        for j in app.flight.airports.size():
            if app.flight.airports[j].active:
                active+=1
                if not ensure(i==j,"stale airport lights"):return
        if not ensure(active==1 and app.flight.ground.worker==null,"wrong airport count or stale worker"):return
        print("Field ",i," elapsed ms ",Time.get_ticks_msec()-start," worst ms ",worst," frames ",frames)
    await grab("field-switched")
    app._quit(0 if app.error_count==0 else 1)

func _drag_course(dialog,angle:float)->void:
    var at:Vector2=dialog._point()
    var down:=InputEventMouseButton.new()
    down.pressed=true
    down.button_index=MOUSE_BUTTON_LEFT
    down.position=at+dialog._axis()*dialog.ARROW_LENGTH
    dialog.chart._gui_input(down)
    var drag:=InputEventMouseMotion.new()
    drag.button_mask=MOUSE_BUTTON_MASK_LEFT
    drag.position=at+Vector2(sin(deg_to_rad(angle)),-cos(deg_to_rad(angle)))*105.
    drag.relative=drag.position-down.position
    dialog.chart._gui_input(drag)
    down.pressed=false
    down.position=drag.position
    dialog.chart._gui_input(down)

func _heading_drag()->void:
    var bus=app.dsh.commands
    var result:Dictionary=await bus.line("Set-FlightPlan -Aircraft F-15C -Scenario 0 -Latitude 26.13270 -Longitude 119.16438 -StartHeight 650 -StartSpeed 153 -StartHeading 80")
    if not ensure(result.ok,"low cruise user position"):return
    app.home.page.get_node("MapStart").pressed.emit()
    await grab("heading-initial",5)
    var dialog=app.home.get_node("StartPointMap")
    if not ensure(not dialog.blocked,"safe valley should be available"):return
    var before:Dictionary=app.selection.startPoint.duplicate(true)
    for angle in [90.,180.,270.,359.99,0.,38.]:
        _drag_course(dialog,angle)
        if not ensure(absf(dialog.draft.heading-angle)<.011 and absf(dialog.fields.heading.value-angle)<.011,"heading north wrap"):return
        if not ensure(dialog.draft.latitude==before.latitude and dialog.draft.longitude==before.longitude and dialog.chart.offset==Vector2.ZERO,"heading moved geolocation"):return
    var scroll:=InputEventMouseMotion.new()
    scroll.position=Vector2(90.,80.);scroll.relative=Vector2(30.,21.);scroll.button_mask=MOUSE_BUTTON_MASK_LEFT
    # U908 permits either mouse button to pan empty map space. A
    # completed drag must not silently pick a new start on release.
    var left:=InputEventMouseButton.new()
    left.button_index=MOUSE_BUTTON_LEFT
    left.pressed=true
    left.position=scroll.position-scroll.relative
    dialog.chart._gui_input(left)
    dialog.chart._gui_input(scroll)
    left.position=scroll.position
    left.pressed=false
    dialog.chart._gui_input(left)
    if not ensure(dialog.chart.offset==scroll.relative and dialog.draft.latitude==before.latitude and
            dialog.draft.longitude==before.longitude and dialog.draft.heading==38.,"left drag changed course or start"):return
    dialog.chart.recenter()
    if not ensure(dialog.chart.offset==Vector2.ZERO,"map did not recenter after left drag"):return
    var mouse:=InputEventMouseButton.new()
    mouse.button_index=MOUSE_BUTTON_RIGHT
    mouse.pressed=true
    mouse.position=dialog._point()+dialog._axis()*dialog.ARROW_LENGTH
    dialog.chart._gui_input(mouse)
    scroll.position=mouse.position+scroll.relative
    scroll.button_mask=MOUSE_BUTTON_MASK_RIGHT
    dialog.chart._gui_input(scroll)
    mouse.position=scroll.position
    mouse.pressed=false
    dialog.chart._gui_input(mouse)
    if not ensure(dialog.chart.offset==scroll.relative and dialog.draft.heading==38. and dialog.draft.latitude==before.latitude and dialog.draft.longitude==before.longitude,"right drag over arrow must only pan"):return
    mouse.button_index=MOUSE_BUTTON_LEFT
    mouse.position=dialog._point()+Vector2(-96.,-60.)
    var target=dialog.chart.location_at(mouse.position)
    mouse.pressed=true
    mouse.double_click=true
    dialog.chart._gui_input(mouse)
    mouse.pressed=false
    dialog.chart._gui_input(mouse)
    if not ensure(dialog.chart.offset==scroll.relative and dialog.draft.latitude==target[0] and dialog.draft.longitude==target[1] and dialog.draft.heading==38.,"left click did not pick independently of pan"):return
    var swipe:=InputEventScreenDrag.new()
    swipe.position=Vector2(60.,75.)
    swipe.relative=Vector2(10.,7.)
    dialog.chart._gui_input(swipe)
    if not ensure(dialog.chart.offset==scroll.relative+swipe.relative,"touch pan blocked"):return
    dialog.close()
    await get_tree().process_frame
    if not ensure(app.selection.startPoint==before,"cancel changed existing plan"):return
    var ridge:Dictionary=await bus.line("Set-FlightPlan -Latitude 23.412 -Longitude 120.943 -StartHeight 600 -StartSpeed 170 -StartHeading 230")
    if not ensure(ridge.ok,"safe direction on ridge"):return
    app.home.page.get_node("MapStart").pressed.emit()
    await get_tree().process_frame
    dialog=app.home.get_node("StartPointMap")
    dialog.chart.span=44000.
    dialog.chart.refresh()
    _drag_course(dialog,27.)
    await grab("heading-danger",5)
    if not ensure(dialog.blocked and dialog.confirm.disabled and dialog.raise_button.visible and dialog.draft.height==600.,"unsafe start not blocked"):return
    dialog.accept()
    if not ensure(dialog.is_visible_in_tree() and app.selection.startPoint.heading==230.,"unsafe applied"):return
    _drag_course(dialog,230.)
    await grab("heading-clear",4)
    if not ensure(not dialog.confirm.disabled and not dialog.blocked and dialog.draft.height==600.,"failed to clear after turn"):return
    _drag_course(dialog,27.)
    dialog.raise_button.pressed.emit()
    if not ensure(not dialog.blocked and dialog.draft.height>=1746. and not dialog.confirm.disabled,"suggested altitude still unsafe"):return
    await grab("heading-raised",4)
    dialog.accept()
    if not ensure(app.selection.startPoint.heading==27. and app.selection.startPoint.height>1700.,"corrected position not applied"):return
    print("HEADING COMPLETE cardinal turns, panning, cancel, blocked ridge, turn away, suggested altitude ",app.selection.startPoint.height)
    app._quit()

func _routes_loaded(chart:Control)->bool:
    var until:=Time.get_ticks_msec()+12500
    while not chart.transport_ready() and Time.get_ticks_msec()<until:
        await get_tree().process_frame
    if not ensure(chart.transport_ready(),"transport load timeout"):return false
    for data in [chart.rail_map,chart.road_map,chart.public_map]:
        if not ensure(not data.cells.is_empty() and not data.pages.is_empty(),"empty network"):return false
    return true

func _start_profiles()->void:
    var commands=app.dsh.commands
    var editor=app.home
    var scene:Dictionary=await commands.line("Set-FlightPlan -Aircraft F-15C -Scenario 0")
    if not ensure(scene.ok,"cannot open free flight"):return
    var pick:=editor.page.get_node("StartPreset") as OptionButton
    if not ensure(pick.item_count==4 and pick.selected==0,"free flight preset count"):return
    pick.select(3)
    pick.item_selected.emit(3)
    await grab("start-high",7)
    if not ensure(app.selection.get("startPreset")=="high","UI and agent preset mismatch"):return
    var menu:=editor.page.get_node("Scenario") as OptionButton
    menu.item_selected.emit(2)
    if not ensure(int(app.selection.scenario)==2 and not editor.page.has_node("StartPreset") and
            not app.selection.has("startPreset"),"air choice leaked into ground start"):return
    var wrong:Dictionary=await commands.line("Set-FlightPlan -StartPreset high")
    if not ensure(not wrong.ok and app.selection.scenario==2,"accepted incompatible preset"):return
    var sim:RefCounted=ClassDB.instantiate("FlightRuntime")
    if not ensure(sim.open(app.data_root),"native start unavailable"):return
    var count:=0
    var start_here:Dictionary=await commands.line("Set-FlightPlan -Scenario 0 -Runway 2")
    if not ensure(start_here.ok,"airport reference"):return
    editor.page.get_node("MapStart").pressed.emit()
    await grab("site-map",8)
    var dialog=editor.get_node("StartPointMap")
    if not ensure(dialog.loaded and dialog.chart.size.x>0.,"position selector hidden"):return
    var layers=preload("res://chart_overlays.gd")
    if not ensure(not layers.flags.places and not layers.flags.stations,"names should start off"):return
    dialog.get_node("Layer").select(3)
    dialog.get_node("Layer").item_selected.emit(3)
    if not await _routes_loaded(dialog.chart):return
    if not ensure(dialog.chart.layer_index==5 and dialog.chart.LAYERS[5]=="交通" and
            not dialog.chart.road_map.cells.is_empty() and not dialog.chart.rail_map.cells.is_empty() and
            not dialog.chart.public_map.cells.is_empty(),"incomplete transport view"):return
    await grab("transport-clean",5)
    dialog.chart._select_option(dialog.chart.layer_keys.find("places"))
    if not ensure(layers.flags.places and not layers.flags.stations,"independent towns toggle"):return
    if not await _routes_loaded(dialog.chart):return
    await grab("transport-places",5)
    dialog.get_node("Layer").select(0)
    dialog.get_node("Layer").item_selected.emit(0)
    await grab("terrain-places",3)
    if not ensure(dialog.chart.overlay.visible_labels>0,"place names on terrain"):return
    var restored:Dictionary=await commands.line("Set-ChartLayers -Places false -Stations false")
    if not ensure(restored.ok and not layers.flags.places,"chart command"):return
    var target:Vector2=dialog.chart.size*Vector2(.43,.67)
    for down in [true,false]:
        var e:=InputEventMouseButton.new()
        e.pressed=down;e.button_index=MOUSE_BUTTON_LEFT;e.position=target
        dialog.point_event(e)
    dialog.get_node("Cruise").pressed.emit()
    if not ensure(dialog.draft.height==10973. and dialog.draft.get("seaLevel",false) and dialog.draft.speed>245.,"paired cruise shortcut"):return
    for k in dialog.fields:dialog.fields[k].apply()
    if not ensure(dialog.draft.height==10973. and dialog.draft.speed==251. and dialog.draft.get("speedPreset")=="cruise","immediate apply lost precision"):return
    await grab("site-cruise",4)
    dialog._preset(2,"speed")
    if not ensure(dialog.draft.height==10973. and dialog.draft.speed==153.,"independent speed choice"):return
    dialog._preset(0,"height")
    dialog.fields.heading.value=59.
    dialog.fields.height.value=1450.
    if not ensure(dialog.speed_factor==preload("res://airspeed_units.gd").KNOTS,"F-15 speed units"):return
    dialog.fields.speed.value=350.
    if not ensure(absf(dialog.draft.speed-350.*1852./3600.)<.00001,"knots conversion"):return
    await grab("site-picked",6)
    var chosen:Dictionary=dialog.draft.duplicate()
    dialog.accept()
    if not ensure(app.selection.get("startPoint",{})==chosen,"map not retained "+str(chosen)+" "+str(app.selection)):return
    var anchored:=editor.page.get_node("StartPreset") as OptionButton
    anchored.item_selected.emit(2)
    if not ensure(app.selection.startPoint.latitude==chosen.latitude and app.selection.startPoint.longitude==chosen.longitude and
            app.selection.startPoint.height==4800. and app.selection.startPoint.heading==chosen.heading,"preset moved map point"):return
    var reference:=editor.page.get_node("StartLocation") as OptionButton
    if not ensure(reference.allow_reselect and reference.self_modulate.r<1.,"reference field missing"):return
    reference.item_selected.emit(int(app.selection.runway))
    if not ensure(not app.selection.has("startPoint") and app.selection.startPreset=="medium","airport did not restore"):return
    editor._apply_departure(chosen)
    var wrong_site:Dictionary=await commands.line("Set-FlightPlan -Latitude 91 -Longitude 120")
    if not ensure(not wrong_site.ok and app.selection.startPoint==chosen,"invalid position accepted"):return
    var highland:Dictionary=await commands.line("Set-FlightPlan -Latitude 23.412 -Longitude 120.943 -StartHeight 600 -StartSpeed 170 -StartHeading 27")
    if not ensure(not highland.ok and app.selection.startPoint==chosen,"accepted unsafe mountain position"):return
    var opposite:Dictionary=await commands.line("Set-FlightPlan -Latitude 23.412 -Longitude 120.943 -StartHeight 600 -StartSpeed 170 -StartHeading 230")
    if not ensure(opposite.ok and app.preview_point[2]<3000.,"safe reverse bearing was changed"):return
    var via_cruise:Dictionary=await commands.line("Set-FlightPlan -HeightPreset cruise -SpeedPreset cruise")
    if not ensure(via_cruise.ok and absf(app.preview_point[2]-10973.)<1.,"command cruise above mountainous terrain"):return
    var change_model:Dictionary=await commands.line("Set-FlightPlan -Aircraft J-12")
    var fitted:Vector2=preload("res://start_profile.gd").cruise("J-12")
    if not ensure(change_model.ok and fitted!=preload("res://start_profile.gd").cruise("F-15C") and absf(app.selection.startPoint.height-fitted.x)<1. and
        absf(app.selection.startPoint.speed-fitted.y)<2.,"aircraft change did not update cruise  "+str(app.selection.startPoint)+str(fitted)):return
    await commands.line("Set-FlightPlan -Aircraft F-15C")
    for task in [0,3,4,8]:
        for key in preload("res://start_profile.gd").choices(task):
            var args:Dictionary={"scenario":task,"startPreset":key}
            if key=="map":args.merge({"latitude":23.412,"longitude":120.943,"startHeight":1800.,"startSpeed":170.,"startHeading":27.})
            var result:Dictionary=await commands.dispatch("update_flight_plan",args,"agent")
            if not ensure(result.ok,"preset selection "+str(key)):return
            var cfg:Dictionary=app._normalize(app.selection)
            preload("res://start_profile.gd").apply(app.selection,cfg)
            var packet:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":cfg})))
            if not ensure(packet.ok and not packet.state.wow,"start rejected "+str(key)):return
            var site:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"departure","config":cfg})))
            if not ensure(site.ok and absf(site.position[2]-packet.state.altitude)<4. and
                    absf(site.speed-packet.state.tas)<3. and
                    absf(packet.own.position[0]-site.position[0])<.0001 and absf(packet.own.position[1]-site.position[1])<.0001,
                    "native origin mismatch "+str([key,site,packet.own.position])):return
            if key=="standard" and not ensure(not cfg.has("airStart"),"default conditions overridden"):return
            if task==3 and not ensure(site.along< -3000. and absf(site.heading-packet.state.heading)<1. and packet.own.gear>.95,"approach geometry"):return
            if key=="map" and not ensure(packet.state.agl>1200.,"map start failed to clear the ridge"):return
            count+=1
    sim.close()
    var short_final:Dictionary=await commands.dispatch("update_flight_plan",{"scenario":3,"runway":2,"startPreset":"standard"},"agent")
    if not ensure(short_final.ok and app.preview_point[0]<25.885 and absf(app.preview_heading-26.99)<.1,"Changle 03 preview origin"):return
    await grab("changle-final",26)
    var choice:Dictionary=await commands.line("Set-FlightPlan -Scenario 0 -StartPreset high")
    if not ensure(choice.ok,"high cruise command"):return
    editor.primary.pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL and app.frame.state.altitude>10000. and app.frame.state.tas>200.,
        "actual high cruise launch"):return
    if not ensure(app.tape.rerun_config().airStart==app.run_config.airStart,"air start lost on tape"):return
    await grab("start-high-flight",5)
    print("START PROFILES COMPLETE ",count," cases ",app.frame.state.altitude," m ",app.frame.state.tas," m/s")
    app._quit(0 if app.error_count==0 else 1)

func _trial_library()->void:
    if mobile:
        get_window().content_scale_size=Vector2i(1300,740)
        await get_tree().process_frame
    var original:Dictionary=app.selection.duplicate(true)
    app.home.page.get_node("tab_9").pressed.emit()
    var editor=app.home.page.get_node("Sandbox")
    var runtime=ClassDB.instantiate("FlightRuntime")
    if not ensure(runtime.open(app.data_root),"test library runtime"):return
    var listing:Dictionary=await app.dsh.commands.line("Get-Trials -Query 机体撞地")
    if not ensure(listing.get("ok",false) and listing.count>=15,"missing impact presets"):return
    var configured:Dictionary=await app.dsh.commands.line('Set-Trial -Aircraft B737-800 -Preset 53 -Changes {"testHeight":20,"testPitch":14}')
    if not ensure(configured.get("ok",false) and configured.ready and editor.draft.aircraft=="B737-800" and
            editor.draft.testPitch==14. and editor.draft.testHeight==20.,"command did not update editor"):return
    var prior:Dictionary=editor.draft.duplicate(true)
    var invalid:Dictionary=await app.dsh.commands.dispatch("set_trial",{"changes":{"testSpeed":30.,"testSink":40.}},"agent")
    if not ensure(not invalid.ok and editor.draft==prior,"invalid trial must not mutate draft"):return
    editor.panel.get_node("trial_2").pressed.emit()
    var readback:Dictionary=await app.dsh.commands.line("Get-Trials -Query 机鼻撞地")
    if not ensure(readback.current.preset==2 and readback.current.values.testHeight==63.,"trial command and UI differ"):return
    await grab("test-impact-menu",8)
    editor._value("aircraft",original.aircraft)
    var seen:={}
    for group in editor.GROUPS:
        for i in group[1]:
            if not ensure(not seen.has(i),"duplicate trial"):return
            seen[i]=true
            editor._apply(i)
            if not ensure(not editor.panel.get_node("LaunchTrial").disabled,"invalid initial state "+str(i)):return
            var area:Rect2=editor.panel.get_node("trial_"+str(i)).get_global_rect()
            if not ensure(not area.intersects(editor.preview.get_global_rect()),"trial controls overlap "+str(i)):return
            var cfg:Dictionary=editor.conditions()
            var caption:Label=editor.summary
            var pixels:=caption.get_theme_font("font").get_string_size(caption.text,HORIZONTAL_ALIGNMENT_LEFT,-1,caption.get_theme_font_size("font_size")).x
            if not ensure(pixels<=caption.size.x,"truncated trial summary "+str(i)):return
            var result=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"start","config":cfg})))
            if not ensure(result!=null and result.get("ok",false),"cannot start "+str(i)+" "+str(result).left(100)):return
            var preview:Dictionary=editor.studio.rig.last_pose
            for key in ["gear","legs","mechanism","compression","motors","intake","mounts","angles"]:
                if not ensure(preview[key]==result.own[key],"trial pose "+str(i)+" diverged for "+key):return
            if not ensure(preview.gear==float(cfg.testGear) and editor.studio.frame.state.engines[0].run!=cfg.testCold,"configuration not applied"):return
            if cfg.testSea and not ensure(absf(result.own.position[0]-24.)<.0001,"sea location"):return
            if cfg.testPair and not ensure(result.peers.size()==1,"second body absent"):return
            if cfg.testPair:
                if not ensure(editor.other.last_pose.angles==result.peers[0].angles and editor.other.last_pose.mechanism==result.peers[0].mechanism,"peer pose mismatch"):return
                if not ensure(editor.other.id==cfg.testPeer,"different object in preview"):return
                if not ensure(result.peers[0].id==cfg.testPeer,"different object in trial"):return
            if cfg.sandbox>1:
                if not ensure(result.objects.size()==1 and int(result.objects[0].type)==int(editor.path.model),"wrong trial object"):return
            if i==group[1][0] or i in [5,6,41,42,44,45]:await grab("test-page-"+str(i),5)
            else:await get_tree().process_frame
            if i==7:
                var image:Image=editor.studio.get_texture().get_image()
                var footprint:=image.get_used_rect()
                if not ensure(footprint.size.x>image.get_width()*.25 and footprint.size.x>footprint.size.y*1.4,"unsettled landing preview"):return
    if not ensure(seen.size()==editor.PRESETS.size() and app.selection==original,"missing trial or changed plan"):return
    print("Independent trials ",seen.size()," groups ",editor.GROUPS.size()," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _wiki()->void:
    app.home._navigate(4)
    var h=app.home
    for query in ["副翼","升降舵","APG-63","ACES II","WP13F","K-36DM","mig29","歼七","F-14","B737-800"]:
        h.shelf.query.text=query
        h.shelf.render()
        print("Manual hit ",query," -> ",h.shelf.first)
        if not ensure(not h.shelf.first.is_empty(),"no match "+query):return
    h.shelf.query.text=""
    h.shelf.render()
    var seen:={}
    for id in h.wiki.articles:
        h._pick_entry("wiki/"+id)
        var article=h.reader.get_node("WikiPage")
        if article.has_method("bind_model"):
            var family:String=id.get_slice("-",0)
            for button in article.controls:
                if button.text.is_empty():continue
                var font_width:=preload("res://carbon.gd").font(0).get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x
                if not ensure(button.size.x>font_width+59.,"truncated equipment control"):return
            seen[family]=int(seen.get(family,0))+1
            if not ensure(article.specimen.parts>20 and article.tabs.size()>=4 and article.history.size()>=2,"incomplete exhibit "+id):return
            if not ensure(article.sections[0][1].size()>=6 and article.camera.size>0.,"missing exhibit values"):return
            if id in ["seat-Lightning-F6","seat-J-12","seat-F-15C"]:
                var time_label:String=article.sections[0][1][2][2]
                var powered:bool=id=="seat-F-15C"
                if not ensure(time_label.ends_with(" s")==powered and ("助推筒" in str(article.specimen.labels))==powered,
                        "seat booster display disagrees with seat model "+id):return
            await grab("device-"+id,4)
            var origin:Transform3D=article.camera.transform
            var drag:=InputEventMouseMotion.new()
            drag.button_mask=MOUSE_BUTTON_MASK_LEFT
            drag.relative=Vector2(110.,-39.)
            article._input_model(drag)
            var wheel:=InputEventMouseButton.new()
            wheel.button_index=MOUSE_BUTTON_WHEEL_UP
            wheel.pressed=true
            article._input_model(wheel)
            if not ensure(article.scale_view<1. and not article.camera.transform.is_equal_approx(origin),"exhibit orbit failed "+id):return
            article.get_node("ResetView").pressed.emit()
            if not ensure(article.camera.transform.is_equal_approx(origin) and article.scale_view==1.,"exhibit reset "+id):return
            article.get_node("内构").pressed.emit()
            if not ensure(not article.specimen.cover.visible,"cover still visible "+id):return
            await grab("core-"+id,3)
            for i in article.tabs.size():
                article.show_section(i)
                await get_tree().process_frame
                for text in article.heights:
                    if not ensure(text.get_visible_line_count()>=text.get_line_count(),"clipped model tab "+id):return
                if article.titles[i]=="扫描":
                    for sign_ in [-1.,1.]:
                        article.radar_control.value=sign_*article.scanner.sweep
                        if not ensure(absf(rad_to_deg(article.scanner.moving.rotation.y)+sign_*article.scanner.sweep)<.01,"scanner travel"):return
                        await grab("scan-"+id+("-left" if sign_<0. else "-right"),2)
                    article.sweep_button.pressed.emit()
                    article._process(.12)
                    if not ensure(absf(article.radar_control.value)<article.scanner.sweep,"stalled scanner"):return
                if article.titles[i]=="试验":await grab("bench-"+id,3)
            article.get_node("外观").pressed.emit()
            if not ensure(article.specimen.cover.visible,"model shell not restored "+id):return
            continue
        var fig=article.find_child("DiagramPosition",true,false)
        if fig!=null:fig.value=.32
        await get_tree().process_frame
        for label in article.heights:
            if not ensure(label.get_visible_line_count()>=label.get_line_count(),"clipped article "+id):return
        if id=="spoileron":
            await grab("wiki-spoileron",4)
            article.find_child("Sweep",true,false).pressed.emit()
            await grab("wiki-swept",3)
        if id in ["aileron","elevator","thrust","seat-F-15C","radar","ditching","aoa"]:
            await grab("wiki-"+str(id),3)
    var engine_ids:={}
    for plane in h.catalog:
        var engine_id:String=h.charts[plane].engines[0].id
        if engine_id in preload("res://engine_exhibit.gd").FORMS:engine_ids[engine_id]=true
    var scanners:=0
    var seats:=0
    for plane in h.catalog:
        if plane in preload("res://scanner_exhibit.gd").FINISHES:scanners+=1
        if h.wiki.articles.has("seat-"+plane):seats+=1
        if plane in h.aircraft_options:
            var related:Dictionary=h.wiki.equipment.get(plane,{})
            if plane=="J-12" and not ensure(not related.has(3),"unfitted J-12 scanner"):return
            if plane=="B737-800" and not ensure(not related.has(4) and related.get(3)=="weatherRadar","incorrect airliner equipment"):return
            for kind in ([2,4] if plane=="J-12" else [2,3] if plane=="B737-800" else [2,3,4]):
                if not ensure(related.has(kind) and h.wiki.articles.has(related[kind]),"absent cockpit device "+plane+" / "+str(kind)):return
    if not ensure(seen.get("engine",0)==engine_ids.size() and seen.get("seat",0)==seats and seen.get("sensor",0)==scanners,"missing equipment exhibit"):return
    h._pick_entry("air/F-15C")
    var specs=h.reader.get_node("AircraftGuide")
    specs.show_section(2)
    specs.get_node("Display5").pressed.emit()
    specs.yaw=.96
    specs.scale_view=.71
    specs._position()
    var original:Transform3D=specs.camera.transform
    await grab("wiki-source",7)
    if not ensure(specs.links.has(2),"missing engine link"):return
    specs.follow.emit("wiki/"+specs.links[2])
    if not ensure(h.entry=="wiki/engine-F100-PW-220","link did not open"):return
    h.reader.get_node("WikiPage").follow.emit("back")
    if not ensure(h.entry=="air/F-15C" and h.reader.get_node("AircraftGuide").current==2,"return link failed"):return
    specs=h.reader.get_node("AircraftGuide")
    if not ensure(specs.stage.rig.mode==5 and specs.camera.transform.is_equal_approx(original) and specs.scale_view==.71,"lost model pose on return"):return
    h._pick_entry("start")
    await get_tree().process_frame
    print("Wiki articles ",h.wiki.articles.size()," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _tour_test()->void:
    var before:Dictionary=app.selection.duplicate(true)
    app.home._navigate(9)
    if not ensure(app.home.page.find_child("MapTour",true,false)==null,"duplicate tour button"):return
    app.home._navigate(0)
    if not app.home.expanded_map:app.home.page.get_node("MapPicker").pressed.emit()
    await grab("tour-map",6)
    app.home.page.get_node("MapTour").pressed.emit()
    var view=app.tour
    if not ensure(app.mode==app.State.TOUR and not app.home.visible,"tour start"):return
    var ratios:=[]
    for k in [0,KEY_CTRL,KEY_SHIFT,KEY_ALT]:
        view.clear()
        view.keys[KEY_W]=true
        if k!=0:view.keys[k]=true
        view.advance(.05)
        ratios.append(view.motion.length())
    if not ensure(ratios[1]<ratios[0] and ratios[0]<ratios[2] and ratios[2]<ratios[3],"speed modes"):return
    view.clear()
    for k in [KEY_A,KEY_D,KEY_Q,KEY_E,KEY_S]:
        var press:=InputEventKey.new()
        press.keycode=k
        press.pressed=true
        view.receive(press)
        view.advance(.042)
        var v:Vector3=view.motion
        if not ensure(v.length()>80. and (k!=KEY_Q or v.y<0.) and (k!=KEY_E or v.y>0.),"tour movement"):return
        press.pressed=false
        view.receive(press)
    for pitch in [-1.55,.63]:
        view.pitch=pitch
        for pair in [[KEY_S,Vector3.BACK],[KEY_W,Vector3.FORWARD],[KEY_D,Vector3.RIGHT],[KEY_A,Vector3.LEFT],[KEY_Q,Vector3.DOWN],[KEY_E,Vector3.UP]]:
            view.clear()
            view.keys[pair[0]]=true
            view.advance(.01)
            var direction:Vector3=pair[1]
            if pair[0] not in [KEY_Q,KEY_E]:direction=app.flight.camera.basis*direction
            if not ensure(direction.dot(view.motion.normalized())>.999,"tour view axes"):return
    view.clear()
    var click:=InputEventMouseButton.new()
    click.button_index=MOUSE_BUTTON_RIGHT
    click.pressed=true
    app._input(click)
    click.pressed=false
    app._input(click)
    var drag:=InputEventMouseMotion.new()
    drag.relative=Vector2(30.,14.)
    var old_yaw:float=view.yaw
    app._input(drag)
    if not ensure(app.free_look and view.yaw!=old_yaw,"tour click capture"):return
    var unlock:=InputEventKey.new()
    unlock.keycode=KEY_ESCAPE
    unlock.pressed=true
    app._input(unlock)
    if not ensure(not app.free_look and app.mode==app.State.TOUR,"tour unlock"):return
    click.pressed=true
    app._input(click)
    app._input(drag)
    click.pressed=false
    app._input(click)
    if not ensure(not app.free_look and app.right_start<0,"tour drag release"):return
    view.go_to(app.fields.size())
    for i in 360:
        if app.flight.ground.worker==null:break
        await get_tree().process_frame
    await grab("tour-island",30)
    if not ensure(not app.flight.ownship.visible,"aircraft in tour"):return
    var escape:=InputEventKey.new()
    escape.keycode=KEY_ESCAPE
    escape.pressed=true
    view.receive(escape)
    if not ensure(app.mode==app.State.MENU and app.home.section==0 and app.home.expanded_map and app.selection==before,"tour state leaked"):return
    app.home._navigate(0)
    await grab("tour-exit",14)
    if not ensure(app.flight.ownship.visible,"plane missing after tour"):return
    var panel=app.command_console
    panel.show_console()
    await get_tree().process_frame
    panel.command.text="Set-"
    panel.command.caret_column=4
    panel._changed(panel.command.text)
    if not ensure(panel.sheet.size==app.command_page.body.size and app.command_page.shell.size==get_viewport().get_visible_rect().size and panel.picks[0].visible and panel.picks[0].position.y<panel.command.position.y,"console completion geometry"):return
    await grab("console-hints",3)
    panel.command.text="Set-Fl"
    panel.command.caret_column=6
    panel._complete(false)
    if not ensure(panel.command.text.begins_with("Set-Flight"),"command completion"):return
    await panel._submit("Get-Help Set-FlightPlan")
    await grab("console-help",5)
    panel.hide_console()
    print("TOUR COMPLETE ",ratios," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _satellite()->void:
    app.home._navigate(4)
    app.home._pick_entry("map/0")
    await grab("satellite-inset",4)
    var gui=app.home.reader.get_node("AirfieldGuide")
    gui._display(2)
    var chart=gui.chart
    chart.layer(1)
    if not ensure(chart.chart.get_shader_parameter("has_region"),"regional satellite missing"):return
    for key in ["overview","strait","coast","near"]:
        var ll:Vector2={"overview":Vector2(120.,25.),"strait":Vector2(119.8,24.75),"coast":Vector2(119.6,26.),"near":Vector2(119.3,26.)}[key]
        chart.span={"overview":945000.,"strait":492000.,"coast":134000.,"near":20000.}[key]
        var delta:Vector3=chart.geo.delta(ll.y,ll.x,0.,false)
        chart.offset=-Vector2(delta.x,delta.z)*chart.size.y/chart.span
        chart.refresh()
        await grab("satellite-"+key,6)
    app._quit(0 if app.error_count==0 else 1)

func _inspect_test()->void:
    app.home._select_model("F-15C")
    app.selection.scenario=0
    app.selection.hour=13.
    app.selection.weather=0
    app.selection.loadout=0
    app.selection.erase("stations")
    app.selection.aircraft="F-15C"
    app.home.primary.pressed.emit()
    for i in 3200:
        if app.mode==app.State.LOCAL:break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL and int(app.frame.hz)==540,"new sortie clock"):return
    for pair in [[KEY_COMMA,.5],[KEY_COMMA,.25],[KEY_COMMA,.125],[KEY_COMMA,.0625],[KEY_COMMA,.03125],[KEY_COMMA,.03125],
        [KEY_PERIOD,.0625],[KEY_PERIOD,.125],[KEY_PERIOD,.25],[KEY_PERIOD,.5],[KEY_PERIOD,1.],[KEY_PERIOD,2.],[KEY_PERIOD,2.]]:
        var adjust:=InputEventKey.new()
        adjust.keycode=pair[0]
        adjust.pressed=true
        app._input(adjust)
        adjust.pressed=false
        app._input(adjust)
        if not ensure(app.runtime_speed==pair[1] and app.frame.hz==540,"live speed keys"):return
    var console_tick:int=app.frame.tick
    app.command_console.show_console()
    await app.command_console._submit("Set-SimRate 0.125")
    for _step in 3:await get_tree().process_frame
    if not ensure(app.frame.tick==console_tick and app.runtime_speed==.125,"terminal did not freeze solver"):return
    app.command_console.hide_console()
    app.flight.switch(2)
    # Hold the same frame and apply one physical pointer displacement.
    var orbit=[]
    var cam=app.flight.camera
    for factor in [.03125,1.,2.]:
        cam.azimuth=0.
        cam.elevation=0.
        app.flight.present_camera(app.frame,.016,0.,true)
        cam.pan(Vector2(63.,19.))
        app.flight.present_camera(app.frame,.016,.016*factor)
        orbit.append(cam.smooth_head)
    if not ensure(orbit[0].is_equal_approx(orbit[1]) and orbit[0].is_equal_approx(orbit[2]),"camera follows time scale"):return
    var menu=app.inspection_menu
    var apps=app.hud.apps
    var tab:=InputEventKey.new()
    tab.keycode=KEY_TAB
    for n in range(9,-1,-1):
        tab.pressed=true
        app._input(tab)
        var digit:=InputEventKey.new()
        digit.keycode=KEY_0+n
        digit.pressed=true
        var throttle:float=app.driver.throttle
        app._input(digit)
        digit.pressed=false
        app._input(digit)
        tab.pressed=false
        app._input(tab)
        apps.advance_gestures(Time.get_ticks_msec())
        if not ensure(apps.active==n and app.driver.throttle==throttle and not app.driver.hotas.down("inspection"),"Tab digit leak"):return
    tab.pressed=true
    app._input(tab)
    tab.pressed=false
    app._input(tab)
    apps.advance_gestures(Time.get_ticks_msec())
    if not ensure(apps.active==1,"single panel tap"):return
    apps.picker.press(apps.picker.last+40)
    apps.picker.update(apps.picker.last+80,false)
    if not ensure(apps.active==0,"double panel tap"):return
    # Real down/echo/up route for both selectors, including echo before
    # the hold threshold and after a pointer has chosen a row.
    for trigger in [KEY_TAB,KEY_SLASH]:
        var menu_key:=InputEventKey.new()
        menu_key.keycode=trigger
        menu_key.physical_keycode=trigger
        menu_key.pressed=true
        app._input(menu_key)
        var active_picker=apps.picker if trigger==KEY_TAB else apps.inspection
        var began:int=active_picker.start
        if not ensure(began>=0,"selector press did not reach active picker"):return
        menu_key.echo=true
        app._input(menu_key)
        active_picker.update(began+419,true)
        if not ensure(not active_picker.opened,"selector early open"):return
        active_picker.update(began+420,true)
        if not ensure(active_picker.opened,"selector hold failed to open"):return
        var wanted:int=active_picker.order[2]
        active_picker.buttons[wanted].mouse_entered.emit()
        for _i in 23:app._input(menu_key)
        active_picker.update(began+5700,true)
        if not ensure(active_picker.opened and active_picker.selected==2,"held key moved the hovered choice"):return
        menu_key.pressed=false
        menu_key.echo=false
        app._input(menu_key)
        apps.advance_gestures(began+5800)
        if not ensure(not active_picker.opened and active_picker.choice==wanted,"release lost the hovered row"):return
        active_picker.select(0)
        active_picker.press(began+9000)
        active_picker.update(began+9500,true)
        active_picker._highlight(3)
        var leave:=InputEventKey.new()
        leave.keycode=KEY_ESCAPE
        leave.pressed=true
        if not ensure(active_picker.opened and active_picker.receive(leave),"selector ignored Escape"):return
        active_picker.update(began+9600,false)
        if not ensure(not active_picker.opened and active_picker.choice==0,"Escape changed the choice"):return
    var opening:=Time.get_ticks_msec()
    apps.picker.press(opening)
    apps.picker.update(opening+500,true)
    if not ensure(apps.picker.opened,"panel hold"):return
    await grab("inspectmode-profiles",5)
    apps.picker.select(8)
    await grab("inspectmode-instruments",6)
    apps.edit()
    await grab("inspectmode-edit",4)
    apps.move("axes",Vector2(472.,388.))
    apps.resize_widget("axes",1.15)
    apps.toggle("position_info")
    var place:Vector2=apps.applets.axes.position
    apps.editor._change(1)
    await grab("inspectmode-bindings",3)
    apps.editor._finish()
    apps.activate(1)
    if not ensure(not apps.applets.axes.visible,"widget leaked across presets"):return
    apps.activate(8)
    if not ensure(apps.applets.axes.position.is_equal_approx(place) and apps.applets.axes.scale.x>1.1,"widget layout lost"):return
    apps.activate(0)
    var key:=InputEventKey.new()
    key.keycode=KEY_SLASH
    key.pressed=true
    app._input(key)
    if not ensure(app.driver.hotas.down("inspection") and menu.start>=0,"inspection action not bound"):return
    key.pressed=false
    app._input(key)
    menu.update(menu.start+50,false)
    if not ensure(menu.choice==6 and app.flight.ownship.mode==6,"first tap must show material stress"):return
    var t:int=menu.last
    menu.press(t+70)
    menu.update(t+120,false)
    if not ensure(menu.choice==0,"double tap failed"):return
    menu.press(t+600)
    menu.update(t+1100,true)
    if not ensure(menu.opened,"hold did not open display menu"):return
    await grab("inspectmode-menu",5)
    for n in [1,3,4,5,6,0]:
        menu.buttons[n].pressed.emit()
        await grab("inspectmode-"+str(n),4)
        if not ensure(app.flight.ownship.mode==n,"inspection changed in flight"):return
        var preview=app.flight.ownship.load_view
        if n in [4,6] and not ensure(is_instance_valid(preview) and preview.visible and preview.samples>2,"no physical load samples"):return
        if n in [0,3,5] and is_instance_valid(preview) and not ensure(not preview.visible,"load overlay leaked"):return
        var count:=0
        for actuator in app.flight.ownship.actuators:
            if actuator.label!="store" or actuator.node.get_child_count()==0:continue
            var model:Node3D=actuator.node.get_child(0)
            if not ensure(model.get_meta("diagnostic_mode",0)==n,"store display not synchronized"):return
            if not ensure(not model.get_meta("shells",[]).is_empty(),"no store shell"):return
            if n==4:
                var field:Vector4=model.get_meta("shells")[0].get_instance_shader_parameter("store_field")
                if not ensure(field.x==4. and field.z>0. and absf(field.z-app.flight.current_qbar)<.2,"store pressure field"):return
            count+=1
        if not ensure(count>=2,"missing mounted store samples"):return
    app._toggle_pause()
    await grab("inspectmode-pause",3)
    app._guide()
    if not ensure(app.guide.matches>=app.driver.hotas.buttons.size(),"partial controls guide"):return
    for q in ["Shift+F2","弹射","配平","回放","Tab"]:
        app.guide.query.text=q
        app.guide.refresh()
        if not ensure(app.guide.matches>0,"missing control "+q):return
    await grab("inspectmode-search",4)
    app._guide()
    app._toggle_pause()
    app.runtime_speed=1.
    for _pull in 3:
        app.driver.order("eject",1.)
        app._local(.009)
    for _wait in 240:
        # The view follows with the picture after the one that reports the launch.
        if app.frame.own.escape.get("launched",false) and app.flight.observer.current=="pilot0":break
        await get_tree().process_frame
    var observer=app.flight.observer
    if not ensure(observer.current=="pilot0" and app.frame.own.escape.get("launched",false),"ejection did not select pilot"):return
    await grab("inspectmode-pilot",5)
    var next_view:=InputEventKey.new()
    next_view.keycode=KEY_F2
    next_view.shift_pressed=true
    next_view.pressed=true
    app._input(next_view)
    next_view.pressed=false
    app._input(next_view)
    if not ensure(observer.current=="own" and app.flight.camera.view==2,"Shift+F2 did not return to hull"):return
    await grab("inspectmode-original",6)
    app._menu()
    await get_tree().process_frame
    print("FLIGHT MODES COMPLETE errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _key(code:Key,alt:=false,repeat:=false,physical:=false)->void:
    var e:=InputEventKey.new()
    if physical:e.physical_keycode=code
    else:e.keycode=code
    e.alt_pressed=alt
    e.echo=repeat
    e.pressed=true
    get_viewport().push_input(e,true)
    await get_tree().process_frame
    e=e.duplicate()
    e.pressed=false
    e.echo=false
    get_viewport().push_input(e,true)
    await get_tree().process_frame

func _press_surface(button:Button)->void:
    # The same local pointer path used by Godot touch-to-mouse emulation.
    for down in [true,false]:
        var click:=InputEventMouseButton.new()
        click.button_index=MOUSE_BUTTON_LEFT
        click.position=button.get_global_rect().get_center()
        click.global_position=click.position
        click.pressed=down
        get_viewport().push_input(click,true)
        await get_tree().process_frame

func _capture_during_switch(result:Dictionary)->void:
    var frame_:Image=await app.capture_agent_screenshot()
    result.finished=true
    result.blocked=frame_==null

func _command_flight()->void:
    app.home._select_model("F-15C")
    app.selection.merge({"aircraft":"F-15C","scenario":0,"weather":0,"hour":13.},true)
    app.home.primary.pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL,"flight unavailable"):return
    for i in 25:await get_tree().process_frame
    var manager=app.hud.apps
    var commands=app.dsh.commands
    var preset:Dictionary=await commands.line("Set-FlightPanel -Panel 1 -Preset speed")
    if not ensure(preset.get("ok",false) and manager.active==1,"speed preset "+str(preset.get("error"))):return
    var change:Dictionary=await commands.dispatch("set_flight_panel",{"item":"meter_c","source":"ground","unit":"knots"},"agent")
    if not ensure(change.ok and change.items.meter_c.unit=="knots","agent gauge selection"):return
    var rejected:Dictionary=await commands.line("Set-FlightPanel -Item meter_c -Unit kg -X 0.1")
    var check:Dictionary=await commands.line("Get-FlightPanel -Item meter_c")
    if not ensure(not rejected.ok and check.ok and check.items.meter_c.anchor[0]==1. and check.items.meter_c.unit=="knots","bad gauge patch mutated layout"):return
    var metric:=preload("res://flight_gauge.gd").measure("ground","kmh",{},{"velocity":[3.,12.,4.]},1)
    if not ensure(is_equal_approx(metric[1],18.),"ground speed used vertical velocity"):return
    await grab("gauges-speed",7)
    var loads:Dictionary=await commands.line("Set-FlightPanel -Panel 9 -Preset loads")
    if not ensure(loads.ok,"loads preset"):return
    await grab("gauges-loads",6)
    manager.edit()
    manager.editor._focus("meter_a")
    await grab("gauges-options",5)
    var style=manager.editor.rail.find_child("Meter_style",true,false)
    if not ensure(style!=null,"meter style selector"):return
    style.item_selected.emit(1)
    var ui:Dictionary=await commands.line("Get-FlightPanel -Item meter_a")
    if not ensure(ui.ok and ui.items.meter_a.style=="digital","UI did not dispatch typed settings"):return
    manager.editor._finish()
    manager.activate(0)
    await get_tree().process_frame
    var tick:int=app.frame.tick
    await _key(KEY_QUOTELEFT,true)
    var page=app.command_page
    var console=app.command_console
    if not ensure(console.visible and app.frame.tick==tick,"solver changed on console entry"):return
    await console._submit("Get-SimRate")
    await _press_surface(page.agent_tab)
    await grab("overlay-local-agent",5)
    if not ensure(app.frame.tick==tick and page.current_agent and not console.visible,"tab advanced local flight"):return
    await _press_surface(page.console_tab)
    await grab("overlay-local-console",4)
    if not ensure(app.frame.tick==tick and console.visible,"console changed physical frame"):return
    await _key(KEY_ESCAPE)
    for i in 6:await get_tree().process_frame
    if not ensure(not page.opened and app.mode==app.State.LOCAL and app.frame.tick>tick,"return to live flight"):return
    await _key(KEY_QUOTELEFT)
    if not ensure(page.opened and app.mode==app.State.PAUSE,"direct agent pause"):return
    tick=app.frame.tick
    await _key(KEY_QUOTELEFT,true)
    await _key(KEY_ESCAPE)
    if not ensure(not page.opened and app.mode==app.State.PAUSE and app.frame.tick==tick,"pause return"):return
    app._command("replay")
    if not ensure(app.mode==app.State.REPLAY and app.playback.ticks.size()>2,"replay unavailable"):return
    var viewer=app.playback
    viewer.playing=false
    viewer.seek(0)
    var held:=InputEventKey.new()
    held.keycode=KEY_RIGHT
    held.pressed=true
    viewer.control(held)
    if not ensure(viewer.cursor==1,"right tap did not step once"):return
    for i in 12:viewer._repeat(.05)
    var held_at:int=viewer.cursor
    held.pressed=false
    viewer.control(held)
    viewer._repeat(.1)
    if not ensure(held_at>1 and viewer.cursor==held_at and not viewer.playing,"repeat/release"):return
    held.keycode=KEY_LEFT
    held.pressed=true
    viewer.control(held)
    held.pressed=false
    viewer.control(held)
    if not ensure(viewer.cursor==held_at-1,"reverse step"):return
    var start_pose:Transform3D=app.flight.camera.global_transform
    var start_fov:float=app.flight.camera.fov
    viewer.get_node("FreeCamera").pressed.emit()
    if not ensure(app.flight.observer.photo and app.flight.camera.global_position.distance_to(start_pose.origin)<.05 and
            app.flight.camera.global_basis.is_equal_approx(start_pose.basis) and absf(start_fov-app.flight.camera.fov)<.01,"free camera jumped"):return
    held.keycode=KEY_W
    held.pressed=true
    viewer.control(held)
    viewer._process(.1)
    held.pressed=false
    viewer.control(held)
    if not ensure(viewer.cursor==held_at-1 and app.flight.camera.global_position.distance_to(start_pose.origin)>1.,"paused camera did not move"):return
    await grab("replay-free",4)
    viewer.get_node("FreeCamera").pressed.emit()
    if not ensure(not app.flight.observer.photo,"free camera did not release"):return
    viewer.seek(0)
    await _key(KEY_QUOTELEFT,true)
    var frame_id:int=viewer.cursor
    await _key(KEY_QUOTELEFT)
    await grab("overlay-replay",7)
    if not ensure(page.current_agent and app.agent_panel.context_tag=="replay" and viewer.cursor==frame_id and not viewer.is_processing(),"replay changed on switch"):return
    await _key(KEY_ESCAPE)
    if not ensure(not page.opened and not viewer.playing and viewer.is_processing() and app.frame.tick==tick,"wrong paused replay return"):return
    viewer.seek(0)
    viewer.playing=true
    app.command_console.show_console()
    await _press_surface(page.agent_tab)
    await _press_surface(page.console_tab)
    if not ensure(viewer.cursor==0 and not viewer.is_processing(),"running replay not held"):return
    await _press_surface(page.leave)
    if not ensure(viewer.is_processing() and not page.opened,"running replay not restored"):return
    viewer.playing=false
    viewer.seek(0)
    app._open_agent()
    await _key(KEY_QUOTELEFT,true)
    await _key(KEY_QUOTELEFT)
    app.agent_panel._open_link("pac://replay/0")
    if not ensure(not page.opened and viewer.cursor==0 and not viewer.playing and app.frame.tick==tick,"agent replay link"):return
    app._end_replay()
    print("Command page local clock and replay checks passed, frozen frame ",tick)
    app._quit(0 if app.error_count==0 else 1)

func _overlays()->void:
    if mobile:app.get_window().content_scale_size=Vector2i(1300,740)
    if app.arguments.has("--narrow"):app.get_window().content_scale_size=Vector2i(720,400)
    app.preferences.palette=1 if app.arguments.has("--light") else 0
    app.preferences.accent=3 if app.arguments.has("--light") else 0
    app.home._navigate(4)
    app.home._pick_entry("air/MiG-29A")
    await get_tree().process_frame
    var console=app.command_console
    await _key(KEY_QUOTELEFT,false,false,true)
    if not ensure(is_instance_valid(app.agent_panel) and app.agent_panel.visible and not console.visible,"grave to agent"):return
    var agent=app.agent_panel
    var page=app.command_page
    if not ensure(page.opened and page.current_agent and page.agent_tab.position.x<page.console_tab.position.x,"command page tabs"):return
    if not ensure(page.shell.size==app.get_viewport().get_visible_rect().size and agent.size==page.body.size and agent._panel.size==agent.size,"full-screen agent"):return
    await grab("overlay-agent",4)
    agent._input.text="保留提问"
    agent._input.set_caret_column(2)
    await _key(KEY_QUOTELEFT,false,true)
    if not ensure(agent.visible and agent._input.text=="保留提问","agent repeat"):return
    if agent.size.x>=1030.:
        if not ensure(agent.has_node("AgentContent/Conversations"),"missing persistent conversation list"):return
        agent._toggle_history()
        if not ensure(not agent.has_node("AgentContent/Conversations"),"cannot collapse wide conversation list"):return
    agent._toggle_history()
    await _key(KEY_ESCAPE)
    if not ensure(agent.visible and not agent.history_open,"agent nested history"):return
    agent._input.grab_focus()
    await _key(KEY_QUOTELEFT,true)
    if not ensure(console.visible and console.command.has_focus() and not agent.visible and not page.current_agent,"Alt+grave to console"):return
    if not ensure(console.sheet.size==page.body.size,"full-screen console"):return
    if not ensure(not app.dsh.tools.capture_allowed(),"agent capture should be blocked while console is open"):return
    console.command.text="Set"
    console.command.caret_column=3
    console._changed("Set")
    for i in 9:await _key(KEY_DOWN)
    print("Arrow completion ",console.cursor,"  ",console.first_pick,"  ",console.command.text)
    if not ensure(console.cursor==9 and console.command.text=="Set" and console.first_pick>0,"arrow completion did not scroll"):return
    await grab("console-navigation",4)
    await _key(KEY_ESCAPE)
    for i in 2:
        var instruction:="Get-Screenshot -Label hangar"+str(i)
        console.command.text=instruction
        console.command.caret_column=instruction.length()
        await console._submit(instruction)
        var last:Array=console.output_rows.back()
        if not ensure(last.size()==3 and last[2].has("attachmentId"),"console image missing "+str(last).left(160)):return
    await grab("console-captures",4)
    console.transcript.meta_clicked.emit(console.output_rows.back()[2])
    if not ensure(console.viewer.visible,"image did not open"):return
    await grab("console-full-image",4)
    await _key(KEY_ESCAPE)
    if not ensure(console.visible and not console.viewer.visible,"closing image closed console"):return
    await console._submit("Clear")
    if not ensure(console.output_rows.size()==2 and console.history[-1]=="Clear","typed clear and history"):return
    console.command.text="Get-Help Get-Aircraft"
    console.command.caret_column=console.command.text.length()
    console._changed(console.command.text)
    await _press_surface(console.execute)
    if not ensure(console.history.has("Get-Help Get-Aircraft") and console.command.text.is_empty(),"run command button"):return
    console.command.text="Get-"
    console.command.caret_column=4
    console._changed("Get-")
    await grab("overlay-console",4)
    agent._on_dsh_event("tool/approval_required",{"name":"workflow_check","reason":"测量焦点和确认状态","arguments":{}})
    await get_tree().process_frame
    if not ensure(console.visible and not agent.visible and console.command.has_focus() and page.approval,"pending approval stole focus"):return
    await _press_surface(page.agent_tab)
    if not ensure(not agent.pending_approval.is_empty() and not console.visible,"lost approval on tab change"):return
    agent._on_dsh_event("tool/result",{})
    await get_tree().process_frame
    if not ensure(not page.approval and not console.visible,"stale approval after result"):return
    var capture:={"finished":false,"blocked":false}
    _capture_during_switch(capture)
    page.console_tab.pressed.emit()
    for i in 4:await RenderingServer.frame_post_draw
    if not ensure(capture.finished and capture.blocked and console.visible and not agent.visible,"late screenshot or focus restored after switch"):return
    console.command.text="Get-Help"
    console.command.caret_column=4
    for i in 110:console._out("DSH %03d   查看记录"%i)
    await get_tree().process_frame
    await RenderingServer.frame_post_draw
    var console_bar:VScrollBar=console.transcript.get_v_scroll_bar()
    console_bar.value=192.
    var y:=console_bar.value
    await _press_surface(page.agent_tab)
    if not ensure(agent.visible and not console.visible and agent._input.has_focus() and agent._input.text=="保留提问" and agent._input.get_caret_column()==2,"restore agent and caret"):return
    agent._toggle_history()
    await grab("overlay-history",4)
    page.console_tab.pressed.emit()
    await get_tree().process_frame
    await RenderingServer.frame_post_draw
    print("SHELL caret ",console.command.caret_column," scroll ",y," -> ",console_bar.value)
    if not ensure(console.visible and not agent.visible and console.command.text=="Get-Help" and console.command.caret_column==4 and absf(console_bar.value-y)<2.,"restore shell scroll, command and caret"):return
    await _key(KEY_QUOTELEFT)
    if not ensure(agent.visible and agent.history_open and not console.visible,"history drawer lost on switch"):return
    await _key(KEY_ESCAPE)
    if not ensure(agent.visible and not agent.history_open,"drawer back"):return
    await _key(KEY_QUOTELEFT,true)
    console.command.text="Get-"
    console.command.caret_column=4
    console._changed("Get-")
    await _key(KEY_TAB)
    if not ensure(console.cursor>=0,"completion not active"):return
    await _key(KEY_ESCAPE)
    if not ensure(console.visible and console.cursor==-1,"cancel completion before leaving"):return
    console.pending=console.command.text
    console.confirm.show()
    console._layout()
    page.agent_tab.pressed.emit()
    await get_tree().process_frame
    page.console_tab.pressed.emit()
    await get_tree().process_frame
    if not ensure(console.confirm.visible and console.pending==console.command.text,"confirmation lost on tab change"):return
    await _key(KEY_ESCAPE)
    if not ensure(console.visible and not console.confirm.visible and console.pending.is_empty(),"drop confirmation"):return
    app._confirm_exit()
    if not ensure(is_instance_valid(app.exit_dialog) and console.sheet.is_ancestor_of(app.exit_dialog),"exit dialog under console"):return
    if not ensure(app.exit_dialog.get_node("Modal/Cancel").text=="取消" and
            app.exit_dialog.get_node("Modal/Confirm").text=="退出模拟器","ambiguous exit labels"):return
    await grab("overlay-quit",4)
    app.exit_dialog.get_node("Modal/Cancel").pressed.emit()
    await get_tree().process_frame
    if not ensure(not is_instance_valid(app.exit_dialog) and console.visible,"cancel button changed page"):return
    app._confirm_exit()
    await _key(KEY_ESCAPE)
    if not ensure(not is_instance_valid(app.exit_dialog) and console.visible,"cancel exit before console"):return
    await _key(KEY_ESCAPE)
    if not ensure(not console.visible and not page.opened and not agent.visible and app.mode==app.State.MENU and app.home.section==4,"keep manual page"):return
    await _key(KEY_QUOTELEFT)
    if not ensure(agent.visible and agent._input.has_focus() and agent._input.text=="保留提问","reopen draft"):return
    await _key(KEY_ESCAPE)
    await _key(KEY_QUOTELEFT,true,false,true)
    if not ensure(console.visible,"physical Alt+grave"):return
    app._notification(NOTIFICATION_WM_GO_BACK_REQUEST)
    if not ensure(not console.visible and app.home.section==4,"system back on console"):return
    await _key(KEY_QUOTELEFT,true)
    await _key(KEY_QUOTELEFT,true)
    if not ensure(not console.visible and app.home.section==4,"console toggle"):return
    await _key(KEY_QUOTELEFT)
    await _key(KEY_QUOTELEFT)
    if not ensure(not agent.visible and app.home.section==4,"agent toggle"):return
    print("Overlay hotkeys, confirmation, nested layers, focus and back passed")
    app._quit()

# The release candidate must match the reviewed roster even in a workspace
# that also holds prototypes. Test the mounted PCK, not just source files.
func _delivery()->void:
    const PILOTS:=["F-20","MiG-29A","F-15C","J-7G","J-10A","F-CK-1A","J-12"]
    const COMPANIONS:=["F-5A","Trident-1E","Tu-154","A340-313","An-22","H-6N","B-52H","Lightning-F6","Su-15TM","J-8I","Mirage-2000-5","B737-800"]
    const ALBUM=preload("res://flight_album.gd")
    const N=preload("res://designations.gd")
    var version:String=ProjectSettings.get_setting("application/config/version","")
    for arg in app.arguments:
        if arg.begins_with("--release=") and not ensure(version==arg.get_slice("=",1),"wrong build "+version):return
    var models:Array=PILOTS+COMPANIONS
    var installed:Array=Array(app.models)
    var seats:Array=Array(app.home.aircraft_options)
    if not ensure(installed.size()==models.size() and models.all(func(id):return id in installed),
            "unexpected roster "+str(installed)):return
    if not ensure(seats.size()==PILOTS.size() and PILOTS.all(func(id):return id in seats),
            "unexpected pilot seats "+str(seats)):return
    var accepted:={}
    # Historical identity retained solely for playing old tapes.
    for id in models+["F-5E"]:
        accepted[id+".scn"]=true
        accepted[id+".plan.res"]=true
        if id in PILOTS:accepted[id+".pit.scn"]=true
    const PAINT=preload("res://liveries.gd")
    for id in PAINT.TITLES:
        if not ensure(id in models,"livery without a model "+id):return
        for i in range(1,PAINT.TITLES[id].size()):
            var resource:=PAINT.path(id,i)
            if not ensure(ResourceLoader.exists(resource),"missing livery "+resource):return
            accepted[resource.get_file()]=true
    for k in range(2,N.STORES.size()):
        var file:="store-%d.scn"%k
        accepted[file]=true
        var store:=ResourceLoader.load("res://generated/"+file) as PackedScene
        if not ensure(store!=null and store.get_state().get_node_count()>1,"missing attachment "+file):return
    var directory:=DirAccess.open("res://generated")
    if not ensure(directory!=null,"missing model directory"):return
    for file in directory.get_files():
        var path:=file.trim_suffix(".remap")
        if path.get_extension() in ["scn","res"] and not ensure(accepted.has(path),"unreviewed asset "+path):return
    const COMPONENTS=preload("res://component_photos.gd")
    const STORIES=preload("res://equipment_stories.gd")
    for key in COMPONENTS.DATA:
        var plate:Dictionary=COMPONENTS.DATA[key]
        if not ensure(ResourceLoader.exists(plate.path) and not plate.credit.is_empty() and
                plate.license_url.begins_with("https://") and plate.source.begins_with("https://"),"component licence "+key):return
    for aircraft in models:
        var id:String=app.home.charts[aircraft].engines[0].id
        var sample:=AudioStreamOggVorbis.load_from_file(str(app.data_root).path_join("engine-samples").path_join(id+".ogg"))
        if not ensure(sample!=null and absf(sample.get_length()-9.)<.08 and STORIES.ITEMS.has("engine-"+id),"engine sample "+id):return
    for code in range(2,N.STORES.size()):
        if code not in N.TANK_TYPES and not ensure(STORIES.ITEMS.has("store-"+str(code)),"store history "+str(code)):return
    var photos:={}
    for p in ALBUM.PHOTOS:
        var file:="res://gallery/"+str(p.id)+".webp"
        if not ensure(ResourceLoader.exists(file,"Texture2D"),"missing photograph "+file):return
        if not p.subject.begins_with("air:"):continue
        var craft:String=p.subject.substr(4)
        if not ensure(craft in installed,"gallery mentions unavailable model "+craft):return
        if not photos.has(craft):photos[craft]={}
        photos[craft][p.scene]=true
    await get_tree().process_frame
    app.home._navigate(2)
    for id in models:
        var reference:Dictionary=preload("res://aircraft_photos.gd").DATA.get(id,{})
        if not ensure(not reference.is_empty() and ResourceLoader.exists(reference.get("path",""),"Texture2D")
                and not reference.get("credit","").is_empty() and not reference.get("license","").is_empty(),
                "aircraft photo or attribution missing "+id):return
        if not ensure(photos.get(id,{}).size()>=4,"missing independent scenes for "+id):return
        if not ensure(ResourceLoader.exists("res://generated/"+id+".plan.res"),"missing plan "+id):return
        if id in seats:
            var trials_expected:=0 if id=="B737-800" else 5
            if not ensure(app.home.wiki.trials.get(id,[]).size()==trials_expected,"incorrect seat trials "+id):return
        app.home._select_model(id)
        for i in 4:await RenderingServer.frame_post_draw
        var rig=app.bay.rig
        if not ensure(is_instance_valid(rig) and rig.id==id and app.bay.frame.own.id==id,"wrong rendered model "+id):return
        if not ensure((rig.flight_deck!=null)==(id in seats),"cockpit mismatch "+id):return
        if not ensure(app.bay.frame.own.motors.size()==app.home.charts[id].engine_count,"missing engine "+id):return
        if not ensure(not rig.actuators.is_empty() and rig.parts.size()>=16,"no rig "+id):return
        # A detached strut must never carry a rigid block representing
        # the entire forward wheel bay. Check the exported, instantiated rig.
        var fore_leg:Node3D=rig.parts[13]
        if not ensure(fore_leg!=null,"missing forward gear "+id):return
        for accessory in fore_leg.find_children("*","Node3D",true,false):
            if not ensure(not accessory.get_meta("label","") in ["nose wheel well","bay lining","gear bay","wheel well"],
                    "forward liner moves with the strut "+id):return
        print("Checked ",id,"  seat ",id in seats,"  joints ",rig.actuators.size(),"  scenes ",photos[id].size())
        if "--show-fleet" in app.arguments:await grab("delivery-"+id,3)
    print("DELIVERY COMPLETE  version ",version,"  models ",installed.size(),"  pilots ",seats.size(),
        "  stores ",N.STORES.size()-2,"  photos ",ALBUM.PHOTOS.size(),"  errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _night_check()->void:
    var h=app.home
    if not ensure(app.selection.aircraft=="MiG-29A" and h.model=="MiG-29A","initial aircraft mismatch"):return
    await grab("night-default",6)
    for reviewed in ["H-6N","B-52H","Lightning-F6","Su-15TM","J-8I","Mirage-2000-5","B737-800"]:
        if not ensure(reviewed in app.models and reviewed not in h.aircraft_options,"unexpected pilot seat "+reviewed):return
        h._select_model(reviewed)
        if not ensure(app.selection.aircraft=="MiG-29A" and h.model=="MiG-29A","AI-only plan "+reviewed):return
    if not ensure("F-CK-1A" in h.aircraft_options,"missing Ching-kuo seat"):return
    for model in h.aircraft_options:
        if not ensure(model in app.models,"missing airframe "+model):return
        var asset=preload("res://rig.gd").new()
        add_child(asset)
        if not ensure(asset.open(model,true) and asset.flight_deck!=null,"pilot failed "+model):return
        print("DECK OK ",model," ",asset.flight_deck.get_child_count())
        asset.free()
    if not ensure(h.aircraft_options.size()==7,"wrong player count"):return
    h._navigate(1)
    if not ensure(app.menu_audio.selected=="lobby","lobby music"):return
    h._navigate(0)
    h._select_model("MiG-29A")
    await grab("night-home",6)
    var fleet_card=h.page.get_node("FlightCover")
    if not ensure(fleet_card.has_node("AircraftStrip") and fleet_card.has_node("ManageFleet"),"shelf missing"):return
    if not ensure(h.page.has_node("LocalClock") and h.page.has_node("DayTime"),"clock missing"):return
    app.selection.scenario=0
    h.primary.pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover) and app.frame.tick>40:break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL and app.frame.own.id=="MiG-29A","MiG-29A failed to start"):return
    app._command("camera",0.)
    await grab("night-pilot",12)
    if not ensure(app.flight.camera.inside(),"no F1"):return
    if not ensure(app.frame.state.engines.size()==2 and app.frame.own.end==0,"engine count or flight"):return
    app._command("camera",2.)
    await grab("night-exterior",10)
    app._toggle_pause()
    await grab("night-pause",3)
    var sheet=app.hud.pause_sheet
    var previous_tick:int=app.frame.tick
    sheet._change(2)
    await grab("night-network-0",3)
    if not ensure(sheet.networks.details.size()==16,"incomplete systems diagram"):return
    sheet._change(1)
    await grab("night-mass",3)
    app._command("paused_photo")
    var start=app.flight.camera.position
    app.flight.observer.held[KEY_W]=true
    await grab("night-free",5)
    if not ensure(app.frame.tick==previous_tick and app.flight.camera.position.distance_to(start)>.01,"frozen photo translation"):return
    var back:=InputEventKey.new()
    back.keycode=KEY_ESCAPE
    back.pressed=true
    app._input(back)
    if not ensure(app.paused_view.is_empty() and app.mode==app.State.PAUSE and app.hud.visible,"back from frozen photo"):return
    app._open_agent()
    await grab("night-assistant",4)
    var resume=app.agent_panel.find_child("ReturnToScene",true,false)
    if not ensure(resume!=null,"return to flight missing"):return
    resume.pressed.emit()
    if not ensure(app.mode==app.State.LOCAL and not app.command_page.opened,"resume from assistant"):return
    var escape:=InputEventKey.new()
    escape.keycode=KEY_ESCAPE
    escape.shift_pressed=true
    escape.pressed=true
    var paused_tick:int=app.frame.tick
    app._input(escape)
    var move_cam:=InputEventKey.new()
    move_cam.keycode=KEY_F1
    move_cam.pressed=true
    app._input(move_cam)
    await grab("night-clean-paused",6)
    if not ensure(app.mode==app.State.PAUSE and app.frame.tick==paused_tick and not app.hud.visible and app.flight.camera.view==0,"uncluttered pause changed simulation"):return
    app._input(escape)
    if not ensure(app.mode==app.State.LOCAL and app.hud.visible and app.frame.tick==paused_tick,"uncluttered resume"):return
    escape.shift_pressed=false
    escape.alt_pressed=true
    app._input(escape)
    await grab("night-alt-menu",5)
    if not ensure(app.mode==app.State.MENU and app.home.visible,"Alt+Esc to menu"):return
    print("NIGHT COMPLETE · freeze and return ",paused_tick)
    app._quit()

func _stand_modes()->void:
    var h=app.home
    h._navigate(0)
    h._select_model("F-CK-1A")
    for i in 320:
        await get_tree().process_frame
        if is_instance_valid(app.flight) and is_instance_valid(app.flight.ownship) and app.frame.get("own",{}).get("id","")=="F-CK-1A":break
    await grab("stand-initial",12)
    var bar:Control=h.page.get_node("FlightCover")
    if not ensure(bar.display_buttons.keys()==[0,5,6,4],"unexpected home view buttons"):return
    for mode in [5,6,4,0]:
        var button:Button=bar.get_node("DisplayMode"+str(mode))
        button.pressed.emit()
        await grab("stand-"+str(mode),8)
        var rig=app.flight.ownship
        if not ensure(rig.mode==mode and app.flight.inspect_mode==mode and bar.display_mode==mode and h.preview_display==mode,"preview display out of sync"):return
        if mode in [4,6] and not ensure(rig.active_field,"stand mode missing loads"):return
    print("STAND MODES OK")
    app._quit(0 if app.error_count==0 else 1)

func _agent_reading()->void:
    if not ensure(app.dsh.qa_mode,"agent fixture is not isolated"):return
    var service=app.dsh
    var cfg:Dictionary=service.config.duplicate(true)
    cfg.merge({"provider":"custom","base_url":"http://127.0.0.1:1","model":"离线界面验证","api_key":"qa-only","supports_vision":true},true)
    service.update_config(cfg,false)
    var sessions=service.session
    var a:=""
    var b:=""
    var scope:=preload("res://dsh/dsh_config.gd").service_scope(cfg)
    for title in ["座舱仪表与机外读数","检查起落架收放","机场与进近方向","回放的时间刻度","飞行计划与油量","航图图层为什么不同"]:
        var sid:String=sessions.create_session(title)
        if b=="":b=sid
        a=sid
        sessions.bind_service(scope,{})
        sessions.append_event("user/message",{"content":[{"type":"text","text":title+"？"}]})
        sessions.append_event("assistant/message",{"text":"打开航图，选择交通底图。公路、铁路和公交可以分开显示。"})
    for i in 8:
        sessions.append_event("user/message",{"content":[{"type":"text","text":"第 %d 段的路线怎么查看？"%(i+1)}]})
        sessions.append_event("assistant/message",{"text":"可以把航图缩放到城市一级，再按需要选择图层。\n\n- 看山脉和河谷时选地形。\n- 看车站和道路时选交通。"})
    sessions.append_event("user/message",{"content":[{"type":"text","text":"地名可以跟随语言切换吗？"}]})
    sessions.append_event("assistant/message",{"text":"可以。在 **设置 → 界面 → 语言与命名** 里切换。\n\n| 显示地区本地语言名称 | 厦门 | 台北 |\n| --- | --- | --- |\n| 关闭，界面选简体 | 厦门市 | 台北市 |\n| 开启 | 厦门市 | 臺北市 |\n\n这项设置只影响地名。机型和厂商名称有独立选项。"})
    await _key(KEY_QUOTELEFT)
    var panel=app.agent_panel
    await grab("agent-read-tail",12)
    var bar:VScrollBar=panel._scroll.get_v_scroll_bar()
    if not ensure(bar.max_value>bar.page and bar.value+bar.page>=bar.max_value-4.,"first open did not follow to bottom"):return
    panel._input.text="这里还有哪些铁路？"
    panel._input.set_caret_column(4)
    bar.value=214.
    var anchor:float=bar.value
    sessions.append_event("assistant/message",{"text":"交通图的图例随已选线路变化。"})
    panel._on_dsh_event("assistant/message",{})
    await grab("agent-read-paused",7)
    if not ensure(absf(panel._scroll.scroll_vertical-anchor)<3. and panel._latest.visible,"new message changed old reading position"):return
    panel._visit_session(b)
    for i in 6:await get_tree().process_frame
    if not ensure(panel._input.text=="" and sessions.session_id==b,"draft moved to another conversation"):return
    panel._input.text="另一份草稿"
    panel._visit_session(a)
    for i in 7:await get_tree().process_frame
    if not ensure(panel._input.text=="这里还有哪些铁路？" and panel._input.get_caret_column()==4 and absf(panel._scroll.scroll_vertical-anchor)<3.,"return did not restore draft/position"):return
    panel._jump_to_end()
    for i in 3:await get_tree().process_frame
    bar=panel._scroll.get_v_scroll_bar()
    if not ensure(bar.value+bar.page>=bar.max_value-4. and not panel._latest.visible,"jump latest"):return
    if not panel.has_node("AgentContent/Conversations"):panel._toggle_history()
    var search:LineEdit=panel.get_node("AgentContent/Conversations/ConversationSearch")
    search.text="机场"
    search.text_changed.emit("机场")
    await grab("agent-search",5)
    if not ensure(panel._sidebar_rows.get_child_count()>0 and panel._sidebar_rows.get_child_count()<sessions.list_sessions(0).size(),"session search"):return
    print("AGENT READING COMPLETE")
    app._quit(0 if app.error_count==0 else 1)

func _locale_flight()->void:
    var h=app.home
    var language:="en"
    for arg in app.arguments:
        if arg.begins_with("--ui-language="):language=arg.trim_prefix("--ui-language=")
    var file:="user://test-ui-language.cfg"
    if "--load-locale" in app.arguments:
        var ini:=ConfigFile.new()
        if not ensure(ini.load(file)==OK and app._read_options(ini).language==language,"saved UI language missing"):return
        app.preferences.language=app._read_options(ini).language
    else:app.preferences.language=language
    app.preferences.merge({"palette":0,"accent":0,"labels":true,"local_place_names":false},true)
    app._save_settings()
    if not ensure(app._write_options(file)==OK,"language persistence failed"):return
    h._select_model("F-15C")
    app.selection.merge({"aircraft":"F-15C","scenario":0,"weather":0,"hour":14.},true)
    h.primary.pressed.emit()
    for i in 3200:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover) and app.frame.tick>46:break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL and app.frame.hz==540,"language flight"):return
    app.flight.switch(2)
    var calls=app.dsh.commands
    for k in ["readings","motors","aero_info","axes","sim_rate"]:
        var result:Dictionary=await calls.dispatch("set_flight_panel",{"item":k,"enabled":true},"ui")
        if not ensure(result.get("ok",false),"Panel unavailable "+k+" "+str(result.get("error",""))):return
    await grab("ui-"+language+"-flight",13)
    var gear:=InputEventKey.new()
    gear.keycode=KEY_G
    gear.pressed=true
    app._input(gear)
    gear.pressed=false
    app._input(gear)
    await grab("ui-"+language+"-gear",6)
    var tick:int=app.frame.tick
    var console=app.command_console
    console.show_console()
    console.command.text="Set"
    console.command.caret_column=3
    console._changed("Set")
    await grab("ui-"+language+"-console",6)
    if not ensure(console.offered.size()>8 and tick==int(app.frame.tick),"console focus or matches"):return
    var before:String=console.command.text
    for i in 8:
        var key:=InputEventKey.new()
        key.keycode=KEY_DOWN
        key.pressed=true
        console.receive(key)
    if not ensure(before==console.command.text and console.cursor==8,"arrow key modified command"):return
    await grab("ui-"+language+"-console-more",3)
    console.hide_console()
    app._toggle_pause()
    await grab("ui-"+language+"-pause",6)
    var sheet=app.hud.pause_sheet
    sheet._layer(5)
    if not await _routes_loaded(sheet.display):return
    await grab("ui-"+language+"-transport",8)
    for idx in [1,3,4,5]:
        sheet._change(idx)
        await grab("ui-"+language+"-sheet-"+str(idx),4)
    app._replay()
    await grab("ui-"+language+"-playback",13)
    if not ensure(app.mode==app.State.REPLAY,"flight tape"):return
    app._end_replay()
    print("LOCALIZED FLIGHT COMPLETE ",language," tick ",tick)
    app._quit(0 if app.error_count==0 else 1)

func _language_sweep()->void:
    # This runs only on the isolated QA profile. Inspect captions, never
    # the contents of user text inputs or connection parameters.
    var h=app.home
    var plan:Dictionary=app.selection.duplicate(true)
    if mobile:get_window().content_scale_size=Vector2i(1300,740)
    var key:="en"
    for arg in app.arguments:
        if arg.begins_with("--ui-language="):key=arg.trim_prefix("--ui-language=")
    app.preferences.merge({"palette":0,"accent":0,"language":key,"naming":2,
        "domestic_aliases":true,"localized_names":true,"local_place_names":false},true)
    app._save_settings()
    h.redraw_page()
    var language:=preload("res://designations.gd").language(key)
    var character:=RegEx.new()
    character.compile("[一-龥]")
    var report:={}
    var shots:=[]
    for id in ["start","loadout","missions","roster","test","network","parts","handbook","interior","engine","sensor","seat","bench","airport","language","view","appearance","controls","sound","media","physics","crew","environment","labels"]:
        match id:
            "start":h._navigate(0)
            "loadout":h._navigate(6)
            "missions":h._navigate(5)
            "roster":h._roster()
            "test":h._navigate(9)
            "network":h._navigate(1)
            "parts":h._navigate(2)
            "handbook":
                h._navigate(4)
                h._pick_entry("air/F-15C")
            "interior":
                var page=h.reader.get_node("AircraftGuide")
                if not ensure(page.interior_index>=0,"missing flight deck"):return
                page.tabs[page.interior_index].pressed.emit()
            "engine":h._pick_entry("wiki/engine-RD-33")
            "sensor":
                h._pick_entry("wiki/sensor-F-15C")
                var scanner=h.reader.get_node("WikiPage")
                scanner.show_section(scanner.titles.find("扫描"))
                if not ensure(is_instance_valid(scanner.radar_control),"missing scanner"):return
            "seat":
                h._pick_entry("wiki/seat-Lightning-F6")
                var chair=h.reader.get_node("WikiPage")
                if not ensure(chair.sections[0][1][2][2]==preload("res://handbook.gd").words("无","無","None"),
                        "ballistic seat with boost"):return
            "bench":
                var chair=h.reader.get_node("WikiPage")
                if not ensure(chair.test_rows.size()==5 and "试验" in chair.titles,"incomplete seat data"):return
                chair.show_section(chair.titles.find("试验"))
            "airport":h._pick_entry("map/4")
            _:
                h._navigate(3)
                h._pick_entry(id)
        await grab("ui-"+key+"-"+id,4)
        shots.append(id)
        var left:={}
        var inspect:Node=h.get_node("MissionEditor") if id=="roster" else h.page
        for child in inspect.find_children("*","Control",true,false):
            if not child.is_visible_in_tree() or not (child is Button or child is Label):continue
            var caption:String=child.text
            if caption.is_empty():continue
            var translated:String=child.tr(caption)
            if child is Label and str(child.name).begins_with("Spec"):
                var measured:float=child.get_theme_font("font").get_string_size(translated,HORIZONTAL_ALIGNMENT_LEFT,-1,child.get_theme_font_size("font_size")).x
                if not ensure(measured<=child.size.x+1.,"clipped "+language+" "+id+" "+translated):return
            if character.search(translated)!=null and caption.length()<150:left[caption]=translated
        report[id]=left
        if id=="roster":
            h.get_node("MissionEditor")._leave()
            await get_tree().process_frame
    var out:=FileAccess.open(folder+"/"+prefix+"ui-"+key+"-untranslated.json",FileAccess.WRITE)
    out.store_string(JSON.stringify(report,"  "))
    out.close()
    if not ensure(app.selection==plan,"language route changed plan"):return
    if not ensure(preload("res://ui_language.gd").language==language,"UI language mismatch"):return
    print("LANGUAGE ROUTE COMPLETE ",language," pages ",shots.size()," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)

func _roster_test()->void:
    var h=app.home
    var old:Dictionary=app.selection.duplicate(true)
    if mobile:get_window().content_scale_size=Vector2i(1300,740)
    h._navigate(5)
    await grab("mission-library",3)
    var library=h.page.get_node("MissionLibrary")
    library.body.get_node("Roster").pressed.emit()
    await grab("mission-first",4)
    var edit=h.get_node("MissionEditor")
    if not ensure(edit.preview.size()==edit.plan.participants.size() and not edit.primary.disabled,"missing initial roster"):return
    var observer:bool="--observer" in app.arguments
    edit._mode(2)
    await get_tree().process_frame
    edit._model(edit._available(0).find("F-15C"),edit._available(0))
    await grab("mission-flight",4)
    edit._select(1)
    await get_tree().process_frame
    edit._model(edit._available(1).find("MiG-29A"),edit._available(1))
    edit._fuel(64.)
    edit._team(1)
    await grab("mission-opponent",4)
    edit._duplicate_member()
    await grab("mission-three",3)
    edit._fit(3)
    edit._fuel(52.5)
    edit._add_member()
    await grab("mission-four",5)
    if not ensure(edit.plan.participants[1].loadout!=edit.plan.participants[2].loadout and is_equal_approx(edit.plan.participants[1].fuel,.64),"duplicate changed original"):return
    edit._select(0)
    await grab("mission-player",3)
    var station=edit.panel.get_node("Station0")
    station.item_selected.emit(0)
    await grab("mission-station",4)
    if not ensure(edit.plan.participants[0].has("stations") and edit.plan.participants[0].stations[0]==0,"single station not applied"):return
    edit._select(3)
    edit._tab(1)
    await grab("mission-placement",4)
    for key in ["rightM","upM","trailM"]:
        edit.plan.participants[3][key]=0.
    edit._build()
    edit.primary.pressed.emit()
    await grab("mission-overlap",5)
    if not ensure(app.mode==app.State.MENU and not edit.busy and "重叠" in edit.alert.text,"overlap escaped editor "+edit.alert.text):return
    edit._offset(-750.,"rightM")
    edit._offset(-65.,"upM")
    edit._offset(420.,"trailM")
    edit._offset(188.,"speedMps")
    edit._build()
    if observer:edit._swap_control()
    await grab("mission-valid",4)
    edit.body.get_node("SetMap").pressed.emit()
    await grab("mission-map",5)
    var m=edit.get_node("StartPointMap")
    m.draft={"latitude":23.75,"longitude":114.69,"heading":110.,"height":3300.,"speed":170.}
    m.refresh()
    m.accept()
    await grab("mission-map-ready",4)
    if not ensure(edit.plan.has("airStart") and not edit.primary.disabled,"mission point not applied"):return
    edit._select_slot(5)
    edit.draft_title="河源四机观战" if observer else "河源四机"
    edit._save_slot()
    if edit.restore_confirm=="save":edit._save_slot()
    var saved:Dictionary=edit.plan.duplicate(true)
    edit._remove_member()
    await get_tree().process_frame
    edit._restore_slot()
    if edit.restore_confirm=="read":edit._restore_slot()
    await grab("mission-restored",5)
    if not ensure(edit.plan==saved and app.selection==old,"slot round trip changed plan"):return
    for i in 4:edit._add_member()
    await grab("mission-eight",6)
    if not ensure(edit.plan.participants.size()==8 and edit.preview.size()==8,"8 slots not accepted"):return
    edit._restore_slot()
    if edit.restore_confirm=="read":edit._restore_slot()
    edit._tab(0)
    await grab("mission-ready",4)
    edit.primary.pressed.emit()
    for i in 3200:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover) and app.frame.tick>12:break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL and not app.error_count and app.tape.running,"custom launch failed"):return
    if not ensure(app.frame.allAI==observer and app.run_config.participants==saved.participants,"participants changed on launch"):return
    if observer:
        if not ensure(app.frame.peers.size()==3,"incomplete AI observation"):return
        var follow=app.hud.get_node("WatchSeat")
        await grab("mission-viewer",10)
        follow.select(2)
        follow.item_selected.emit(2)
        await grab("mission-follow",12)
        if not ensure(app.flight.observer.current=="a2","cannot follow slot"):return
    else:
        if not ensure(app.frame.own.control==0 and not app.hud.has_node("WatchSeat"),"wrong player seat"):return
        await grab("mission-join",10)
    var tape=preload("res://flight_tape.gd").new()
    var path:String=app.tape.path
    app._toggle_pause()
    app.tape.finish()
    if not ensure(tape.load_index(path),"roster recording unreadable"):return
    var replay:=tape.rerun_config()
    if not ensure(replay.participants==saved.participants and replay.participants[0].stations[0] is int and replay.airStart.latitude==saved.airStart.latitude,"member rerun config lost"):return
    var trial:RefCounted=ClassDB.instantiate("FlightRuntime")
    if not ensure(trial.open(app.data_root),"replay trial unavailable"):return
    var first:Dictionary=JSON.parse_string(trial.exchange(JSON.stringify({"op":"start","config":replay,"director":true},"",false,true)))
    if not ensure(first.ok and first.peers.size()==3 and first.allAI==observer,"archived roster did not rerun"):return
    if not ensure(app.selection==old,"custom mission leaked into flight plan"):return
    trial.close()
    print("LOCAL ROSTER COMPLETE observer ",observer,"  saved ",saved.participants.size(),"  recorded ",tape.ticks.size())
    app._quit(0 if app.error_count==0 else 1)

func _airport_catalog()->void:
    var h=app.home
    var plan:Dictionary=app.selection.duplicate(true)
    h._navigate(4)
    await get_tree().process_frame
    var seen:={}
    for key in h.book.rows:
        if key.begins_with("map/"):
            var item:Dictionary=app.fields[int(key.get_slice("/",1))]
            if not ensure(not seen.has(item.id),"duplicate airport "+str(item.id)):return
            seen[item.id]=key
    var guide=preload("res://airfield_guide.gd")
    if not ensure(seen.size()==81 and guide.references.size()==59,"missing airport records"):return
    var links=preload("res://dsh/scene_context.gd")
    for key in guide.references:
        var entry:="site/"+str(key)
        if not ensure(entry in h.book.rows and not links.manual_link(app,entry).is_empty(),"lost reference "+entry):return
    for pair in [["晋江机场","ZSQZ"],["赤鱲角","VHHH"],["馬公機場","RCQC"],["Xiang'an","XMAA"],["中正國際機場","RCTP"]]:
        h.shelf.query.text=pair[0]
        h.shelf.render()
        if not ensure(h.shelf.items.has(seen[pair[1]]),"alias "+pair[0]):return
    h.shelf.query.text="启德"
    h.shelf.render()
    if not ensure(h.shelf.first.begins_with("site/"),"missing historical record"):return
    var record:String=h.shelf.first
    h.shelf.items[record].pressed.emit()
    await grab("book-kaitak",4)
    var pane=h.reader.get_node("AirfieldGuide")
    if not ensure(pane.reference_only and not pane.chart_installed,"historical record promoted to a runway"):return
    h._pick_entry(seen["ZSQZ"])
    await get_tree().process_frame
    h.manual_back()
    await get_tree().process_frame
    if not ensure(h.entry==record and plan==app.selection and h.shelf.query.text=="启德","reference back navigation"):return
    print("AIRPORT CATALOG COMPLETE ",seen.size()," + ",guide.references.size())
    app._quit(0 if app.error_count==0 else 1)

func _manual_journey()->void:
    var h=app.home
    app.preferences.language="zh_CN"
    app.preferences.localized_names=true
    app.preferences.palette=0
    app.preferences.accent=0
    app.preferences.volume=.05
    app.preferences.bgm=0.
    app._save_settings()
    var plan:Dictionary=app.selection.duplicate(true)
    h._navigate(4)
    await get_tree().process_frame
    h._pick_entry("air/J-7G")
    await grab("book-j7",10)
    var page=h.reader.get_node("AircraftGuide")
    if not ensure("歼" in page.get_node("ArticleTitle").text and "Chengdu" not in page.get_node("ArticleTitle").text,"J7 language"):return
    if not ensure(page.interior_index>=0 and page.has_node("ModelView/GestureHint"),"no interior access"):return
    if not ensure(page.hint_plate.mouse_filter==Control.MOUSE_FILTER_IGNORE and page.hint_plate.position.y>page.model_view.size.y*.65,"gesture help overlaps actions"):return
    page._snap(2)
    page._zoom(.86)
    var anchor:Vector3=Vector3(page.yaw,page.tilt,page.scale_view)
    page.tabs[page.interior_index].pressed.emit()
    await grab("book-j7-interior",8)
    if not ensure(page.stage.camera.inside() and page.interior and not page.controls[0].visible,"outside camera remained"):return
    page._snap(2)
    page._zoom(.85)
    await grab("book-j7-instruments",5)
    page._reset_view()
    page.tabs[0].pressed.emit()
    if not ensure(not page.interior and anchor.is_equal_approx(Vector3(page.yaw,page.tilt,page.scale_view)),"lost exterior framing"):return
    h._pick_entry("air/F-15C")
    page=h.reader.get_node("AircraftGuide")
    page.return_book.pressed.emit()
    await grab("book-eagle-history",5)
    var reader=page.article
    var second=reader.find_child("PeriodPhoto0View",true,false)
    if not ensure(second!=null,"missing inline photograph"):return
    reader.scroll.scroll_vertical=490
    await grab("book-eagle-period",5)
    var scroll_y:int=reader.scroll.scroll_vertical
    second.pressed.emit()
    await grab("book-eagle-detail",3)
    if not ensure(reader.close_photo() and reader.scroll.scroll_vertical==scroll_y,"photo back changed reading position"):return
    h._pick_entry("wiki/engine-RD-33")
    page=h.reader.get_node("WikiPage")
    if not ensure(is_instance_valid(page.audition),"missing engine sound"):return
    page.audition.pressed.emit()
    if not ensure(not page.bench.playing,"unexpected engine autoplay"):return
    page.bench.quick_play.pressed.emit()
    await grab("book-engine-audio",9)
    if not ensure(page.bench.playing and page.bench.player.playing,"playback unavailable"):return
    page.bench.close()
    if not ensure(get_tree().get_first_node_in_group("engine_audition")==null,"stop failed"):return
    page.return_book.pressed.emit()
    await grab("book-engine-history",4)
    if not ensure(page.article.find_child("ReferencePhoto",true,false)!=null,"engine history"):return
    h._pick_entry("load/11")
    page=h.reader.get_node("StoreManual")
    await grab("book-r3s",6)
    page.return_book.pressed.emit()
    await grab("book-r3s-history",5)
    if not ensure(page.article.find_child("ReferencePhoto",true,false)!=null and get_tree().get_first_node_in_group("engine_audition")==null,"store history or sound"):return
    h._pick_entry("air/An-22")
    page=h.reader.get_node("AircraftGuide")
    if not ensure(page.interior_index==-1,"AI model showed a pilot tab"):return
    if not ensure(plan==app.selection,"handbook changed sortie"):return
    print("HANDBOOK JOURNEY COMPLETE")
    app._quit(0 if app.error_count==0 else 1)

func _ui_batch_qa()->void:
    var h=app.home
    var C=preload("res://carbon.gd")
    var RIG=preload("res://rig.gd")
    var paint=preload("res://liveries.gd")
    var LABELS=preload("res://designations.gd")
    var ARTICLE=preload("res://handbook_model.gd")
    var coord_fmt := func(p:Array)->String:
        var lat:=float(p[0])
        var lon:=float(p[1])
        return "%s %.4f°  %s %.4f°"%["N" if lat>=0. else "S",absf(lat),"E" if lon>=0. else "W",absf(lon)]
    var check_summary := func(tag:String)->bool:
        var s:=h.page.get_node_or_null("OriginSummary") as Label
        if not ensure(s!=null,"summary missing "+tag):return false
        var expected:String=coord_fmt.call(app.preview_point)
        if not ensure(expected in s.text,"summary coords "+tag+" got "+s.text+" expected "+expected):return false
        var r:Dictionary=app.fields[int(app.selection.runway)]
        if not ensure(str(r.end) in s.text,"runway end in summary "+tag+" "+s.text):return false
        if not ensure(s.text.contains(C.UI.text(h.forecast)),"weather in summary "+tag):return false
        if not ensure(s.position.x>=0. and s.position.x+s.size.x<=h.side+1.,"summary beyond left pane "+tag):return false
        if is_instance_valid(h.performance) and h.performance.visible:
            if not ensure(not s.get_rect().intersects(h.performance.get_rect()),"summary overlaps performance "+tag):return false
        return true

    # U1142: Wiki keeps its own four modes; start page and flight selectors stay unchanged.
    h._navigate(4)
    h._pick_entry("air/F-15C")
    await grab("u-batch-wiki-open",4)
    var guide=h.reader.get_node("AircraftGuide")
    var expected_modes:=[0,5,1,2]
    var expected_titles:=["标准","透明结构","白模","几何面"]
    if not ensure(guide.controls.size()==4,"wiki mode count"):return
    for i in 4:
        var b:Button=guide.controls[i]
        if not ensure(b.name=="Display"+str(expected_modes[i]),"wiki mode name "+b.name):return
        if not ensure(b.tooltip_text==ARTICLE.term(expected_titles[i]),"wiki tooltip "+b.tooltip_text):return
        if i>0 and not ensure(b.position.x>=guide.controls[i-1].position.x+guide.controls[i-1].size.x,"wiki mode overlap"):return
        guide.get_node("Display"+str(expected_modes[i])).pressed.emit()
        if not ensure(guide.mode==i and guide.stage.rig.mode==expected_modes[i] and h.guide_display==expected_modes[i],"wiki display switch "+str(i)):return
    if not ensure(guide.get_node_or_null("Display6")==null and guide.get_node_or_null("Display4")==null,"wiki kept removed modes"):return
    guide.controls[3].pressed.emit()
    h._wiki_follow("wiki/fuel")
    h._wiki_follow("back")
    guide=h.reader.get_node("AircraftGuide")
    if not ensure(guide.mode==3 and guide.stage.rig.mode==2 and h.guide_display==2,"wiki back lost geometry mode"):return
    await grab("u-batch-wiki-geometry",5)
    h._wiki_follow("air/J-7G")
    guide=h.reader.get_node("AircraftGuide")
    if not ensure(guide.controls.size()==4 and guide.controls[1].name=="Display5","related guide buttons"):return
    h._wiki_follow("back")
    guide=h.reader.get_node("AircraftGuide")
    if not ensure(guide.stage.rig.mode==2,"related roundtrip lost display"):return
    guide.get_node("Display0").pressed.emit()
    if not ensure(guide.stage.rig.mode==0,"wiki reset to standard failed"):return
    h._navigate(0)
    # Let the two retired Wiki viewports leave the scene tree before
    # opening the hangar. Exercise rapid in-hangar swaps below.
    await app.get_tree().process_frame
    if not ensure(RIG.STATIC_MODES==[0,5,6,4],"STATIC_MODES mutated"):return
    var cover=h.page.get_node_or_null("FlightCover")
    if cover!=null and not ensure(cover.display_buttons.keys()==[0,5,6,4],"home cover modes changed"):return

    # U1148: hangar row has seven single-row mode icons independent of Wiki.
    h._navigate(2)
    h._select_model("F-15C")
    for i in 4:await app.get_tree().process_frame
    var row_y:=-1.
    var prev_right:=-1.
    for m in RIG.HANGAR_MODES:
        var b:=h.page.get_node_or_null("ModelMode"+str(m)) as Button
        if not ensure(b!=null and b.icon!=null and b.text.is_empty(),"hangar icon "+str(m)):return
        if not ensure(b.tooltip_text==RIG.MODES[m] and b.accessibility_name==RIG.MODES[m],"hangar tooltip "+str(m)):return
        var rect:=b.get_rect()
        if not ensure(prev_right<=rect.position.x+.01 and rect.end.y<=h.primary.position.y,"hangar row spacing "+str(m)):return
        prev_right=rect.end.x
        if row_y<0.:row_y=rect.position.y
        elif not ensure(is_equal_approx(row_y,rect.position.y),"hangar row not single line"):return
        b.pressed.emit()
        if not ensure(h.inspection==m,"hangar inspection state "+str(m)):return
        if app.bay.awake and is_instance_valid(app.bay.rig):
            if not ensure(app.bay.rig.mode==m,"bay rig did not switch mode "+str(m)):return
    await grab("u-batch-hangar-icons",6)
    h._inspection(0)
    var saved_home_size:Vector2=h.size
    h.size=Vector2(1120.,700.)
    h.redraw_page()
    for i in 7:
        var b:=h.page.get_node_or_null("ModelMode"+str(i)) as Button
        if not ensure(b!=null and b.position.x>=0. and b.get_rect().end.x<=h.primary.get_rect().end.x,"narrow hangar icon "+str(i)):return
        if i>0 and not ensure(not b.get_rect().intersects(h.page.get_node("ModelMode"+str(i-1)).get_rect()),"narrow hangar icon overlap"):return
    h.size=saved_home_size
    h.redraw_page()

    # U1144: left aircraft, right livery; single-livery dropdown stays present with one item.
    h._navigate(6)
    h._select_model("MiG-29A")
    var lv:OptionButton=h.page.get_node_or_null("AirframeLivery")
    var ac:OptionButton=h.page.get_node_or_null("LoadoutAircraft")
    if not ensure(lv!=null and ac!=null,"configure selectors missing"):return
    var header_row:=func()->Array:
        var items:=[]
        for child in h.page.get_children():
            if child is Control and is_equal_approx((child as Control).position.y,81.) and (child as Control).size.x>2.:
                items.append(child)
        return items
    var header_clean := func(tag:String)->bool:
        var items:Array=header_row.call()
        for i in items.size():
            for j in range(i+1,items.size()):
                if not ensure(not (items[i] as Control).get_rect().intersects((items[j] as Control).get_rect()),"header row overlap "+tag+" "+items[i].get_class()+" "+str((items[i] as Control).get_rect())+" vs "+str((items[j] as Control).get_rect())):return false
        return true
    if not ensure(ac.position.x<lv.position.x,"aircraft/livery order"):return
    if not header_clean.call("zh"):return
    if not ensure(ac.item_count==h.aircraft_options.size(),"AI-only aircraft leaked into LoadoutAircraft"):return
    for i in ac.item_count:
        if not ensure(ac.get_item_metadata(i) in h.aircraft_options,"non-pilot option in LoadoutAircraft"):return
    # Simulate installing just the stock model and no optional sheets.
    var single_id:="F-20"
    var entry:=preload("res://components/registry.gd").entry("aircraft",single_id)
    var packs:Dictionary=entry.manifest.roles.liveries
    entry.manifest.roles.liveries={}
    h._select_model(single_id)
    lv=h.page.get_node("AirframeLivery")
    ac=h.page.get_node("LoadoutAircraft")
    if not ensure(lv.item_count==1 and not lv.disabled and lv.selected==paint.active(single_id,h.preferences),"single livery state"):return
    if not ensure(ac.position.x<lv.position.x and not ac.get_rect().intersects(lv.get_rect()),"single livery left/right order"):return
    lv.get_popup().popup()
    await app.get_tree().process_frame
    var popup_ok:bool=lv.get_popup().item_count==1 and lv.get_popup().visible
    lv.get_popup().hide()
    if not ensure(popup_ok,"single livery popup not openable with one item"):return
    await grab("u-batch-single-livery",5)
    entry.manifest.roles.liveries=packs
    h._select_model("MiG-29A")
    lv=h.page.get_node("AirframeLivery")
    if not ensure(lv.item_count==paint.TITLES["MiG-29A"].size(),"MiG liveries expected"):return
    lv.item_selected.emit(1)
    h._template(true)
    lv.item_selected.emit(0)
    h._template(false)
    if not ensure(paint.active("MiG-29A",h.preferences)==1 and h.page.get_node("AirframeLivery").selected==1,"template livery restore"):return
    h._select_model(single_id)
    h._select_model("MiG-29A")
    if not ensure(h.page.get_node("AirframeLivery").selected==1 and int(app._normalize(app.selection).livery)==1,"per-model livery memory"):return
    h._set_livery(0)
    await grab("u-batch-livery-layout",4)
    h._select_model("F-15C")
    h._preset(0)
    var eagle_fit:Dictionary=h._stores_for(h.config)
    var eagle_expected:=[38,38,3,3,38,38,38,38]
    var eagle_stations:Array=eagle_fit.get("stations",[])
    if not ensure(eagle_stations==eagle_expected,"F-15C standard loadout stations "+str(eagle_stations)):return
    var st0:OptionButton=h.page.get_node_or_null("station_0")
    var st2:OptionButton=h.page.get_node_or_null("station_2")
    if not ensure(st0!=null and st2!=null and st0.text.contains("AIM-120C-5") and st2.text.contains("AIM-9M"),"specific subtype labels missing: "+(st0.text if st0!=null else "null")+" / "+(st2.text if st2!=null else "null")):return
    if not ensure(LABELS.STORES[16]=="AIM-120A","STORES label missing AIM-120A subtype"):return
    var eagle_total:float=float(eagle_fit.mass[0])+float(eagle_fit.mass[1])
    if not ensure(h.page.get_node("ExternalMass").text=="%.1f kg"%eagle_total and eagle_total>0.,"F-15C loadout mass summary"):return
    await grab("u-batch-eagle-standard",5)
    h._navigate(4)
    h._pick_entry("load/16")
    var manual=h.reader.find_child("StoreManual",true,false)
    if not ensure(manual!=null,"AIM-120A store manual missing"):return
    var title_label:=manual.get_node_or_null("ArticleTitle") as Label
    if not ensure(title_label!=null and title_label.text.contains("AIM-120A"),"manual title missing AIM-120A subtype"):return
    var found_ref_len:=false
    var found_span:=false
    for lbl in manual.find_children("*","Label",true,false):
        if "3.66" in (lbl as Label).text:found_ref_len=true
        if "0.635" in (lbl as Label).text:found_span=true
    if not ensure(found_ref_len and found_span,"manual lacks AIM-120A reference numbers"):return
    await grab("u-batch-amraam-manual",6)
    manual.scroll.scroll_vertical=20000
    await grab("u-batch-amraam-manual-detail",5)
    manual.scroll.scroll_vertical=0
    h._navigate(0)

    # U1147: start summary shows actual start coordinates on runway, map pick and cancel.
    h._navigate(0)
    for i in 200:
        if not app.field_wait:break
        await app.get_tree().process_frame
    await grab("u-batch-origin-runway",6)
    if not check_summary.call("initial"):return
    var base_runway:=int(app.selection.runway)
    var next_runway:=base_runway
    for i in app.fields.size():
        var j:int=(base_runway+1+i)%int(app.fields.size())
        if str(app.fields[j].end)!=str(app.fields[base_runway].end) and int(j)!=base_runway:
            next_runway=j
            break
    h._set_location_choice(next_runway,[],"standard")
    for i in 3:await app.get_tree().process_frame
    if not check_summary.call("runway-switch"):return
    if not ensure(h.origin_point.size()>=2 and is_equal_approx(float(h.origin_point[0]),float(app.preview_point[0])),"origin_point stale on runway"):return
    var target_lat:float=minf(25.1234,float(app.fields[next_runway].lat)+2.5)
    var target_lon:float=float(app.fields[next_runway].lon)+1.75
    await h._apply_departure({"latitude":target_lat,"longitude":target_lon,"height":1800.,"heading":95.,"speed":220.})
    for i in 4:await app.get_tree().process_frame
    if not ensure(str(app.selection.get("startPreset",""))=="map","map point preset not applied"):return
    if not ensure(absf(float(app.preview_point[0])-target_lat)<.01 and absf(float(app.preview_point[1])-target_lon)<.01,"map departure point mismatch "+str(app.preview_point)):return
    if not check_summary.call("map-pick"):return
    for i in 4:await app.get_tree().process_frame
    for i in 200:
        if not app.field_wait:break
        await app.get_tree().process_frame
    await grab("u-batch-origin-map",5)
    h._set_location_choice(next_runway,[],"standard")
    for i in 3:await app.get_tree().process_frame
    if not ensure(app.selection.get("startPreset","standard")!="map" and not app.selection.has("startPoint"),"map selection not cancelled"):return
    if not check_summary.call("map-cancel"):return
    var map_coord_text:String=coord_fmt.call([target_lat,target_lon])
    if not ensure(not (map_coord_text in h.page.get_node("OriginSummary").text),"cancelled map point still shown"):return
    app.preferences.language="en"
    LABELS.configure(app.preferences)
    h.redraw_page()
    if not check_summary.call("english"):return
    await grab("u-batch-origin-en",5)
    app.preferences.language="ru"
    LABELS.configure(app.preferences)
    h.redraw_page()
    if not check_summary.call("russian"):return
    h._navigate(2)
    for i in 7:
        var mb:=h.page.get_node_or_null("ModelMode"+str(i)) as Button
        if not ensure(mb!=null,"russian hangar icon "+str(i)):return
        if i>0 and not ensure(not mb.get_rect().intersects(h.page.get_node("ModelMode"+str(i-1)).get_rect()),"russian icon overlap"):return
    h._navigate(6)
    var rlv:OptionButton=h.page.get_node("AirframeLivery")
    var rac:OptionButton=h.page.get_node("LoadoutAircraft")
    if not ensure(not rac.get_rect().intersects(rlv.get_rect()),"russian livery selectors overlap"):return
    if not header_clean.call("ru"):return
    await grab("u-batch-livery-ru",5)
    app.preferences.language="zh_CN"
    LABELS.configure(app.preferences)
    h.redraw_page()
    h._navigate(0)
    if not check_summary.call("restored-zh"):return
    print("UI BATCH QA COMPLETE")
    app._quit(0 if app.error_count==0 else 1)

func _paint_check()->void:
    var home=app.home
    var paint=preload("res://liveries.gd")
    home._navigate(6)
    home._select_model("MiG-29A")
    await grab("mig-liveries",8)
    var field:OptionButton=home.page.get_node("AirframeLivery")
    var expected:int=paint.choices("MiG-29A").size()
    if not ensure(field.item_count==expected and expected==7,"MiG liveries unavailable (bake packs first)"):return
    var last:=expected-1
    var before_paint:Dictionary=app.bay.frame
    field.select(last)
    field.item_selected.emit(last)
    if not ensure(is_same(app.bay.frame,before_paint),"paint restarted the stand"):return
    await grab("mig-livery-last",9)
    if not ensure(app.bay.rig.livery==last and paint.active("MiG-29A",app.preferences)==last,"MiG preview mismatch"):return
    home._template(true)
    field.item_selected.emit(0)
    home._template(false)
    if not ensure(app.bay.rig.livery==last,"template lost paint"):return
    home._navigate(2)
    home._select_model("B737-800")
    var ai:OptionButton=home.page.get_node("AirframeLivery")
    if not ensure(ai.item_count==6,"missing VIP liveries"):return
    ai.select(5)
    ai.item_selected.emit(5)
    await grab("vip-catalogue",7)
    if not ensure(app.bay.rig.livery==5 and home.config.aircraft=="MiG-29A" and int(home.config.livery)==last,"AI selection changed pilot"):return
    home._navigate(6)
    home._select_model("F-20")
    if not ensure(app.bay.rig.livery==paint.active("F-20",home.preferences) and home.page.get_node("AirframeLivery").item_count==3,"paint leaked to other model"):return
    home._select_model("MiG-29A")
    if not ensure(app.bay.rig.livery==last and home.page.get_node("AirframeLivery").selected==last,"model memory"):return
    home._select_model("MiG-29A")
    var path:="user://qa-paints.ini"
    var settings:=ConfigFile.new()
    if not ensure(app._write_options(path)==OK and settings.load(path)==OK and app._read_options(settings).liveries["MiG-29A"]==last,"paint save"):return
    home._navigate(0)
    await grab("mig-livery-in-plan",23)
    if not ensure(app.flight.ownship.livery==last,"live preview lost skin"):return
    var draft:Dictionary=app._normalize(app.selection)
    var raw:String=app.runtime.exchange(JSON.stringify({"op":"start","config":draft}))
    var first:Dictionary=JSON.parse_string(raw)
    if not ensure(first.get("ok",false) and first.own.livery==last,"snapshot paint"):return
    var tape=preload("res://flight_tape.gd").new()
    if not ensure(tape.begin(draft,"test",false,"user://qa-paint-tapes"),"recording start"):return
    tape.capture(first,raw,app.runtime,{})
    tape.finish()
    if not ensure(tape.load_index(tape.path) and tape.result(0).frame.own.livery==last,"recorded snapshot"):return
    home._select_model("F-20")
    var replay:Dictionary=app._normalize(tape.rerun_config(),true)
    if not ensure(paint.selected({"id":"B737-800"},replay)==5 and paint.selected({"id":"B737-800","livery":2},replay)==2,"AI tape selection"):return
    if not ensure(replay.get("livery",0)==last,"rerun changed livery"):return
    var legacy:Dictionary=app._normalize({"aircraft":"MiG-29A"},true)
    if not ensure(legacy.livery==0 and paint.selected({"id":"B737-800"},legacy)==0,"legacy recording inherited paint"):return
    home._select_model("MiG-29A")
    home._set_livery(0)
    print("PAINT PLAN COMPLETE")
    app._quit(0 if app.error_count==0 else 1)

func _planner_switch()->void:
    app.preferences.live_weather=false
    app.live_weather=false
    app.selection.merge({"scenario":0,"startPreset":"high","runway":0,"weather":1,"hour":16.5},true)
    app.home._select_model("F-15C")
    app._plan_changed("startPreset")
    app.home.preview_display=5
    app._preview_display(5)
    var cam=app.flight.camera
    cam.azimuth=-2.10
    cam.elevation=.37
    cam.force_sync=true
    await grab("plan-xray",24)
    print("PLANNER FX ",app.frame.state.get("contrails",[])," sources ",app.flight.fx.tracks.keys()," display ",app.flight.ownship.mode," altitude ",app.frame.own.position[2])
    if not ensure(not app.flight.fx.visible and app.flight.fx.tracks.is_empty(),"stationary view left wake trails"):return
    for id in ["J-10A","F-15C","J-10A","F-15C","F-20","J-10A","F-15C"]:
        var begin:=Time.get_ticks_usec()
        app.home._select_model(id)
        var after:=Time.get_ticks_usec()
        await RenderingServer.frame_post_draw
        var drawn:=Time.get_ticks_usec()
        if not ensure(app.flight.ownship.id==id and app.flight.ownship.mode==5,"preview mismatch "+id):return
        print("PLANNER SWITCH ",id," cpu_ms ",(after-begin)/1000.," frame_ms ",(drawn-begin)/1000.)
        for k in 3:await RenderingServer.frame_post_draw
    if not ensure(app.flight._display_pool.size()<=2,"unbounded preview cache"):return
    print("PLANNER SWITCH COMPLETE")
    app._quit()

func _airborne_map_starts()->void:
    var h=app.home
    var picks:=0
    for scenario in [0,1,2,3,4,5,6,7,8,9,10,11]:
        var plan:Dictionary=await app.dsh.commands.line("Set-FlightPlan -Aircraft F-15C -Scenario "+str(scenario))
        if not ensure(plan.get("ok",false),"scenario missing "+str(scenario)+" "+str(plan.get("error",""))):return
        if not ensure(h.page.has_node("MapStart")==(scenario not in [1,2,3]),"map control "+str(scenario)):return
        if scenario in [1,2,3]:continue
        h.page.get_node("MapStart").pressed.emit()
        await get_tree().process_frame
        var chooser=h.get_node("StartPointMap")
        chooser.draft.latitude=25.65
        chooser.draft.longitude=119.15
        chooser.fields.heading.value=37.
        chooser.fields.height.value=4800.
        for key in ["height","heading"]:
            chooser.fields[key].get_line_edit().text=str(chooser.fields[key].value)
        chooser.refresh()
        if not ensure(not chooser.blocked,"start rejected "+str(scenario)+" "+chooser.summary.text):return
        if scenario==8:await grab("duel-origin-map",6)
        chooser.accept()
        print("MAP PICK ",scenario," key ",app.selection.get("startPreset","unset")," point ",app.selection.get("startPoint",{}))
        await get_tree().process_frame
        if not ensure(app.selection.get("startPreset")=="map" and absf(app.selection.startPoint.latitude-25.65)<.000001 and
                absf(app.selection.startPoint.heading-37.)<.001,"lost picked position "+str(scenario)):return
        if scenario==8:await grab("duel-origin-applied",7)
        picks+=1
    print("AIRBORNE MAP COMPLETE ",picks," chosen, 3 runway only")
    app._quit()


func _combat()->void:
    var h=app.home
    h._navigate(0)
    h._select_model("MiG-29A")
    app.selection.scenario=8
    app.selection.opponent="F-20"
    app.selection.loadout=0
    app.selection.weather=0
    app.selection.hour=11.5
    h.primary.pressed.emit()
    for step in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover) and app.frame.tick>40:break
        await get_tree().process_frame
    if not ensure(app.mode==app.State.LOCAL,"combat sortie launch"):return
    var apps=app.hud.apps
    var legacy:=ConfigFile.new()
    var old:Dictionary=apps._initial(10)
    old.title="old approach"
    old.items.motors.anchor=Vector2(.73,.82)
    legacy.set_value("panels","2",old)
    apps._restore_panels(legacy,true)
    if not ensure(apps.titles[10]==old.title and apps.panels[10].items.motors.anchor==Vector2(.73,.82) and
            apps.titles[2]=="战斗","previous layout lost"):return
    var tab:=InputEventKey.new()
    tab.keycode=KEY_TAB
    tab.pressed=true
    app._input(tab)
    var digit:=InputEventKey.new()
    digit.keycode=KEY_2
    digit.pressed=true
    var throttle:float=app.driver.throttle
    var previous:int=app.frame.state.mode
    app._input(digit)
    digit.pressed=false
    app._input(digit)
    tab.pressed=false
    app._input(tab)
    apps.advance_gestures(Time.get_ticks_msec())
    await grab("combat-safe",8)
    var stores=apps.applets.combat_stores
    var tracks=apps.applets.combat_tracks
    if not ensure(apps.active==2 and app.driver.throttle==throttle and int(app.frame.state.mode)==previous and
            stores.visible and tracks.visible and not stores.get_global_rect().intersects(tracks.get_global_rect()),"Tab+2 placement or key leak"):return
    var health=apps.applets.combat_health
    if not ensure(health.visible and not apps.applets.view_strip.visible and not tracks.get_global_rect().intersects(health.get_global_rect()),"damage layout or bottom strip"):return
    var attitude=apps.applets.attitude
    if not ensure(attitude.visible and attitude.valid and not stores.get_global_rect().intersects(attitude.get_global_rect()),"attitude placement"):return
    for roll in [0.,90.,180.,-90.]:
        if not ensure(attitude.normal(roll).is_equal_approx(Vector2.DOWN.rotated(-deg_to_rad(roll))),"attitude roll"):return
    if not ensure(stores.inhibit=="safe" and stores.number>0 and not app.frame.state.armed,"master safe on loaded aircraft"):return
    app.driver.order("mode",2)
    app.driver.order("arm",1)
    app.driver.order("lock",1)
    await grab("combat-acquire",5)
    for k in 380:
        if app.frame.state.locked and stores.inhibit=="":break
        await get_tree().process_frame
    await grab("combat-track",3)
    print("COMBAT OBSERVE ",app.frame.state.mode," selected ",stores.selected," rails ",stores.number,
        " tracks ",app.frame.state.tracks.size()," lock ",tracks.active_lock," release ",stores.inhibit)
    if not ensure(app.frame.state.armed and stores.inhibit!="safe" and
            tracks.active_lock==(app.frame.state.locked and not tracks.contact.is_empty()),"stale fire gate"):return
    app.driver.order("arm",0)
    app.driver.order("lock",0)
    await grab("combat-reset",6)
    if not ensure(stores.inhibit=="safe" and not tracks.active_lock,"stale armed or locked flag"):return
    apps.activate(10)
    await grab("combat-legacy",6)
    if not ensure(apps.active==10 and apps.applets.landing_info.visible and not stores.visible,"legacy landing not selectable"):return
    apps.activate(2)
    apps.picker.press(0)
    apps.picker.update(510,true)
    await grab("combat-menu",4)
    apps.picker.cancel()
    print("COMBAT COMPLETE ",app.frame.own.id," errors ",app.error_count)
    app._quit(0 if app.error_count==0 else 1)
