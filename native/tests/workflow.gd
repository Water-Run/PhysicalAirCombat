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
        app.home._navigate(5)
        await grab("scenarios")
        app.home._navigate(2)
        app.home._select_model("MiG-29A")
        app.home._select_view(1)
        await grab("hangar",20)
        app.home._navigate(3)
        await grab("settings")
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
    app._command("map")
    await grab("chart")
    app._command("map")
    app._command("pause")
    var tick=app.frame.tick
    await grab("paused")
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
