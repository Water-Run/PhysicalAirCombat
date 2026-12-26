# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const TAPE=preload("res://flight_tape.gd")
const VIEW=preload("res://inspection.gd")
const PILOT=preload("res://pilot_status.gd")
const SCENE=preload("res://flight_scene.gd")
var tape:=TAPE.new()
var world:=SCENE.new()
var record:Dictionary
var output:=ProjectSettings.globalize_path("res://../local/diagnostics/")
var problems:=0

func test(ok:bool,why:String)->void:
    if not ok:
        push_error(why)
        problems+=1

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()<2 or not tape.load_index(args[0]):
        quit(2)
        return
    DirAccess.make_dir_recursive_absolute(output)
    record=tape.result(tape.at_tick(int(args[1])))
    root.add_child(world)
    call_deferred("run")

func run()->void:
    var f:Dictionary=record.frame
    var parts:=VIEW.group_data(f,f.members)
    var overall:=VIEW.overall(f,parts)
    test(overall.get("verdict","")=="失控","flight capability")
    test(SCENE.cockpit_available(f.own,f.state),"intact pilot excluded")
    test(world.open(ProjectSettings.globalize_path("res://../data"),f,tape.header.config,{"quality":1}),"open failed")
    world.present(f,0.,"",false)
    world.observer.choose(world,0,"own")
    world.present(f,.01,"",false)
    test(world.camera.inside() and world.ownship.in_pit,"F1 denied")
    for i in 8:await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png(output+"damaged-F1.png")
    world.hide()
    var view:=VIEW.new()
    root.add_child(view)
    view.size=root.get_visible_rect().size
    view.open(f,parts,f.recorded_fields[0],-1)
    for i in 7:await RenderingServer.frame_post_draw
    test(view.reference_stage!=null,"no uninstalled mask")
    root.get_texture().get_image().save_png(output+"damaged-outline.png")
    var crew:Dictionary=f.state.crew[0]
    test(PILOT.inactive(crew) and PILOT.amount(crew)==0.,"disabled crew meter")
    test(PILOT.amount({"tolerance":1.,"reserve":0.,"blackout":.93,"incapacitated":true})==1.,"blackout indication")
    print("restored tick ",f.tick," integrity ",f.state.integrity," state ",overall," errors ",problems)
    world.close()
    quit(problems)
