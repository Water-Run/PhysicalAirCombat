# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const FLIGHT = preload("res://flight_scene.gd")
const HUD = preload("res://hud.gd")
var data:=ProjectSettings.globalize_path("res://../data")
var base:=ProjectSettings.globalize_path("res://../build/pictures/")
var stage:SubViewport
var scene:FLIGHT
var graphics:Control
var hud:=HUD.new()
var sim:RefCounted
var frame:Dictionary
var packet:String
var model:="F-20"
var quality:=2

func _initialize()->void:
    print("Native sortie ",RenderingServer.get_video_adapter_name())
    var args:=OS.get_cmdline_user_args()
    if args.size()>0:model=args[0]
    if args.size()>1:quality=int(args[1])
    DirAccess.make_dir_recursive_absolute(base)
    stage=SubViewport.new()
    stage.size=Vector2i(1600,900)
    stage.own_world_3d=true
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(stage)
    graphics=Control.new()
    graphics.size=stage.size
    graphics.mouse_filter=Control.MOUSE_FILTER_IGNORE
    stage.add_child(graphics)
    hud.attach(graphics)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(data):
        quit(1)
        return
    call_deferred("run")

func step(steps:int=2,axes:Dictionary={},buttons:Array=[]) -> void:
    var request:={"op":"frame","steps":steps,"buttons":buttons}
    if not axes.is_empty():request["axes"]=axes
    packet=sim.exchange(JSON.stringify(request))
    frame=JSON.parse_string(packet)
    assert(frame.ok)
    scene.present(frame,steps/120.,packet)
    hud.sync(scene.camera,frame.own,frame.state,Vector2(stage.size),true)

func snap(label:String,camera_index:int,axes:Dictionary={},steps:=2)->void:
    scene.switch(camera_index)
    var t:=0
    for i in 30:
        step(steps,axes)
        await RenderingServer.frame_post_draw
        if i==12:t=Time.get_ticks_usec()
    var ms:=(Time.get_ticks_usec()-t)/17000.
    stage.get_texture().get_image().save_png(base+model+"-"+label+".png")
    print(label,"  frame ms ",snappedf(ms,.01),"  tick ",frame.tick," agl ",frame.state.agl,
        "  MACH ",frame.state.mach,"  axes ",frame.state.axes," deck ",frame.state.volts,"V   ",
        RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)," draws")

func start(scenario:int)->void:
    var config:={"aircraft":model,"scenario":scenario,"runway":0,"weather":1,"hour":15.8}
    packet=sim.exchange(JSON.stringify({"op":"start","config":config}))
    frame=JSON.parse_string(packet)
    if scene==null:
        scene=FLIGHT.new()
        stage.add_child(scene)
        if not scene.open(data,frame,config,{"quality":quality}):
            push_error("setup failed")
            quit(1)
            return
    else:
        scene.air.setup(config)
        scene.sound.reset()
        scene.ownship.broken.clear()
    print("Starting ",model,"  scenario ",scenario)

func run() -> void:
    start(1)
    await snap("cold",0)
    step(120*26,{},[["start",1],["flaps",.5]])
    await snap("powered",0)
    step(360,{"throttle":1.0},[["parking",0]])
    await snap("taxi",2,{"throttle":1.0})
    start(4)
    await snap("flight",0)
    await snap("group",1)
    await snap("profile",2)
    await snap("deck",4)
    await snap("bank",0,{"roll":.4,"pitch":.55},4)
    packet=sim.exchange('{"op":"fault","part":3,"severity":1.97}')
    await snap("break",1,{"throttle":.74},2)
    scene.close()
    sim.close()
    await process_frame
    quit()
