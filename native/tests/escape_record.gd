# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const TAPE=preload("res://flight_tape.gd")
const DISPLAY=preload("res://flight_scene.gd")
const LOG=preload("res://flight_history.gd")
var sim:RefCounted
var world:=DISPLAY.new()
var record:=TAPE.new()
var failed:=false
var output:=ProjectSettings.globalize_path("res://../build/pictures/")
var path:=ProjectSettings.globalize_path("res://../data")
var env:={"aircraft":"MiG-29A","runway":0,"scenario":0,"weather":0,
    "assist":false,"fuel":.4,"hour":11.5,"seed":2818,"environmentRate":3.,"wearMode":0}
var actor:Dictionary
var dump:String
var check_fields:=PackedFloat32Array()
var check_frame:Dictionary={}

func check(ok:bool,why:String)->void:
    if not ok:
        push_error(why)
        failed=true

func _initialize()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(path):quit(2);return
    root.add_child(world)
    call_deferred("run")

func sample(cmd:Dictionary)->Dictionary:
    var packet:String=sim.exchange(JSON.stringify(cmd))
    var frame:Dictionary=JSON.parse_string(packet)
    if not frame.get("ok",false):
        push_error(packet)
        quit(1)
        return {}
    record.capture(frame,packet,sim,cmd)
    return frame

func capture(label_:String)->void:
    for i in 9:await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png(output+"rescue-"+label_+".png")

func run()->void:
    DirAccess.make_dir_recursive_absolute(output)
    check(LOG.stamp(2.)=="00:00:02" and LOG.stamp(3723.)=="01:02:03","duration formatting")
    check(LOG.event_stamp({"tick":1})=="00:00:00.008","millisecond rounding")
    var cfg:=env.duplicate()
    cfg["password"]="not-for-records"
    check(record.begin(cfg,"tests",false,"user://qa-dumps","ejection"),"write dump")
    dump=record.path
    var first:=sample({"op":"start","archive":true,"config":env})
    if not world.open(path,first,env,{"quality":1}):quit(3);return
    world.physical=sim
    world.switch(1)
    var journal:=[]
    for n in range(1,451):
        var cmd:={"op":"frame","steps":1,"archive":true}
        if n in [4,24,49]:cmd["buttons"]=[["eject",1]]
        if n==1:cmd["axes"]={"throttle":.53,"source":2}
        actor=sample(cmd)
        for e in actor.events:journal.append(e.key)
        if n==46:check(int(actor.own.escape.presses)==2 and not actor.own.escape.launched,"premature escape")
        if n in [10,64,96,201,449]:
            world.present(actor,.01,"",false)
            if n==96:
                check_fields=sim.skin_field(0)
                check_frame=actor.duplicate(true)
            await capture(str(n))
    check(journal.has("canopy_release") and journal.has("eject") and journal.has("seat_release") and journal.has("parachute"),"missing rescue events")
    check(int(actor.own.escape.phase)==5 and actor.state.crew[0].ejected,"descent")
    check(absf(actor.state.environmentTime-11.25)<.0001,"independent environment time")
    record.finish()
    sim.close()
    world.physical=null
    check(record.load_index(dump) and record.ticks.size()==451,"tape length")
    check(not record.header.config.has("password"),"credential leak")
    var at:Dictionary=record.result(96)
    check(at.frame.own==check_frame.own and at.frame.members==check_frame.members,"state changed")
    check(at.frame.recorded_fields[0]==check_fields,"skin field changed")
    world.reset_effects()
    world.present(at.frame,.01,at.packet,false)
    await capture("rewind")
    var truncated:=dump+".partial"
    var test:=FileAccess.open(truncated,FileAccess.WRITE)
    var source:=FileAccess.open(dump,FileAccess.READ)
    test.store_buffer(source.get_buffer(source.get_length()-14))
    test.close()
    source.close()
    check(record.load_index(truncated) and record.ticks.size()==450,"truncated tail recovery")
    print("QA escape and replay  ",journal," frames 451  bytes ",record.bytes_written," errors ",int(failed))
    world.close()
    quit(int(failed))
