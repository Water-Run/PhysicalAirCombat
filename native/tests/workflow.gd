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
    if not app.quick:
        await grab("home",29)
        if app.arguments.has("--home-only"):
            app._quit()
            return
        app._configure_inputs()
        await grab("bindings",6)
        app.binding_sheet._tab(1)
        await grab("calibration",7)
        app.binding_sheet._finish()
        app.home._navigate(6)
        await grab("config")
        var value:float=app.selection.fuel
        app.home._commit_kg("1031.5")
        ensure(absf(app.selection.fuel*app.home.charts[app.home.model].fuel_capacity_kg-1031.5)<.00001,"fuel mass snapped")
        app.home._set_fuel(value*app.home.charts[app.home.model].fuel_capacity_kg,true)
        app.preferences.stats_mode=2
        app.home.redraw_page()
        await grab("performance")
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
        app.home._navigate(8)
        await grab("manual-missiles")
        app.home.shelf.query.text="mig29"
        app.home.shelf.render()
        ensure(app.home.shelf.first=="air/MiG-29A","model number search")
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
        app.home._select_model("MiG-29A")
        app.home._select_view(1)
        await grab("hangar",20)
        app.home._navigate(3)
        await grab("settings")
        app.home.shelf.query.text="黑视"
        app.home.shelf.render()
        ensure(app.home.shelf.first=="view:all_vision","deep setting search blackout")
        app.home._pick_entry(app.home.shelf.first)
        ensure(app.home.focused_setting=="all_vision","focus setting highlight")
        app.home.shelf.query.text="航迹"
        app.home.shelf.render()
        ensure(app.home.shelf.first=="labels/0:only_tracks","deep setting search tracks")
        app.home.searches[3]=""
        app.home.focused_setting=""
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
    plate._change(3)
    await grab("pause-combat")
    ensure(is_instance_valid(plate.battle),"combat overview missing")
    plate._change(4)
    await grab("pause-plots")
    app._command("replay")
    if not ensure(app.mode==app.State.REPLAY,"result replay did not open"):return
    var viewer=app.playback
    viewer.playing=false
    viewer.seek(viewer.ticks.size()-1)
    ensure(viewer.frame.tick==tick and viewer.frame.own==app.frame.own,"last recorded aircraft state diverged")
    ensure(viewer.frame.recorded_fields[0]==app.runtime.skin_field(0),"recorded skin field diverged")
    viewer.advance(-1)
    ensure(viewer.frame.tick==tick-1,"missed a physics step")
    await grab("instant-replay")
    app._end_replay()
    ensure(app.mode==app.State.PAUSE and app.frame.tick==tick,"playback moved live solver")
    plate._change(2)
    await grab("pause-weather")
    ensure(plate.display.layer_index==4 and is_instance_valid(plate.display.weather_view),"weather chart")
    ensure(inspect_tick==app.frame.tick,"inspector changed simulation time")
    plate._choose(0)
    plate._change(0)
    plate._quick()
    await grab("pause-settings")
    plate._quick()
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
