# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The first minute of a flight, second by second: display rate, longest
## frame, GPU time, time simulated and the pipelines still being compiled. Run it with an
## empty profile to see what a new player gets, then again for a warm one.
##   FIRST_AIRCRAFT  type to fly, MiG-29A by default
##   FIRST_SECONDS   length of the record, 40 by default
const REG=preload("res://components/registry.gd")
const KINDS:=[Performance.PIPELINE_COMPILATIONS_CANVAS,Performance.PIPELINE_COMPILATIONS_MESH,
    Performance.PIPELINE_COMPILATIONS_SURFACE,Performance.PIPELINE_COMPILATIONS_DRAW,
    Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]

func _initialize()->void:run()

func _until(test:Callable,seconds:float)->bool:
    var limit:=Time.get_ticks_msec()+int(seconds*1000.)
    while Time.get_ticks_msec()<limit:
        if test.call():return true
        await process_frame
    return false

func _counts()->Array:return KINDS.map(func(k):return int(Performance.get_monitor(k)))

func run()->void:
    REG.follow_choices()
    var opened:=Time.get_ticks_msec()
    change_scene_to_file("res://main.tscn")
    await process_frame
    await process_frame
    var game=current_scene
    if not await _until(func():return game.mode==game.State.MENU,120.):
        push_error("menu did not open")
        quit(2)
        return
    print("FIRST menu after %.1f s, pipelines %s"%[(Time.get_ticks_msec()-opened)*.001,_counts()])
    var plan:Dictionary=game.selection.duplicate(true)
    var type:=OS.get_environment("FIRST_AIRCRAFT")
    plan.aircraft=type if not type.is_empty() else "MiG-29A"
    game.run_config=game._normalize(plan)
    var asked:=Time.get_ticks_msec()
    game._start(true)
    if not await _until(func():return game.mode==game.State.LOCAL and not is_instance_valid(game.cover),180.):
        push_error("flight did not start")
        quit(2)
        return
    print("FIRST flight after %.1f s, pipelines %s"%[(Time.get_ticks_msec()-asked)*.001,_counts()])
    RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
    var length:=float(OS.get_environment("FIRST_SECONDS"))
    if length<=0.:length=40.
    for second in int(length):
        # Look around, so that both views meet their materials.
        if second==int(length*.5):game.flight.switch(2)
        var before:=_counts()
        var from:=Time.get_ticks_usec()
        var last:=from
        var frames:=0
        var longest:=0
        var gpu:=0.
        var tick:=int(game.frame.tick)
        while last-from<1000000:
            await process_frame
            var now:=Time.get_ticks_usec()
            longest=maxi(longest,now-last)
            last=now
            frames+=1
            gpu+=RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
        var after:=_counts()
        var made:=[]
        for i in KINDS.size():made.append(after[i]-before[i])
        print("FIRST second %d frames %.0f longest %.0f ms gpu %.1f ms simulated %.2f s compiled %s"%[second,
            frames*1.e6/(last-from),longest*.001,gpu/frames,(int(game.frame.tick)-tick)/float(game.frame.hz),made])
    game.tape.finish()
    quit(0)
