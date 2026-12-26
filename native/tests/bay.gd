# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const STUDIO=preload("res://bay.gd")
var stage:=STUDIO.new()
var sim:RefCounted
var data:=ProjectSettings.globalize_path("res://../data")
var output:=ProjectSettings.globalize_path("res://../build/pictures/")
var charts:Dictionary
var failed:=false

func _initialize()->void:
    DirAccess.make_dir_recursive_absolute(output)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(data):quit(1);return
    charts=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    root.add_child(stage)
    stage.resize_for(Vector2(1360.,773.))
    call_deferred("run")

func check(ok:bool,why:String)->void:
    if not ok:failed=true;push_error(why)

func snap(s:String)->void:
    for j in 3:await RenderingServer.frame_post_draw
    stage.get_texture().get_image().save_png(output+stage.subject+"-studio-"+s+".png")

func run()->void:
    var keys:=OS.get_cmdline_user_args()
    if keys.is_empty():keys=PackedStringArray(["F-20","MiG-29A","F-5E"])
    for model in keys:
        var config:={"aircraft":model}
        var ok:=stage.inspect(sim,config,model,0,charts[model],"plan")
        if not ok:check(false,"cannot host "+model);continue
        await snap("three")
        var c:Dictionary=stage.frame.own
        check(c.id==model and c.rails[1].size()==66,"wrong simulated airframe")
        for i in 50:
            stage.tick(1./60.,{"roll":.81,"pitch":.75,"yaw":-.72},[["flaps",1.],["airbrake",1.]] if i==0 else [],Vector2.ZERO,0.)
        var pose:Dictionary=stage.frame.own
        print(model," servos ",pose.servos,"  controls ",pose.surfaces)
        check(float(pose.servos[0][1])>.19 and pose.servos[1][1]<-.19,"differential aileron travel")
        check(float(pose.servos[0][3])<-.125 and pose.servos[0][4]<-.16,"pitch or yaw")
        check(pose.servos[1][0]>.04 and pose.surfaces[5]>.3,"flaps and speed brake")
        stage.azimuth=-2.93
        stage.elevation=.234
        stage.tick(.05,{},[],Vector2.ZERO,0.)
        await snap("check")
        for i in 120:stage.tick(1./60.,{},[],Vector2.ZERO,0.)
        check(absf(stage.frame.own.servos[0][1])<.01,"aileron does not center")
        if not OS.get_cmdline_user_args().has("--skip-details"):
            for cam in [3,4,5]:
                stage.inspect(sim,config,model,cam,charts[model],"hangar")
                await snap(str(cam))
    stage.suspend(true)
    stage.queue_free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
