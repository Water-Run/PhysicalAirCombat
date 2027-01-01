# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Where the time of one display frame goes during an ordinary local flight:
## frame interval, simulator and recorder, scene update, all scripts and
## canvas callbacks together, drawing on the main thread with the render
## submission inside it, and GPU. What is left of the interval lies between
## the end of drawing and the next frame. Opens the game itself with the
## default plan.
##   BUDGET_AIRCRAFT  type to fly, B737-800 by default
##   BUDGET_PLAN      further plan entries as a JSON object
##   BUDGET_SECONDS   length of the measurement, 12 by default
##   BUDGET_SETTLE_MS warm-up, 5000 by default, 0 includes early impacts
##   BUDGET_VIEW      camera view passed to the scene, -1 keeps the default
##   BUDGET_HOLD      seconds to keep flying after the figures, for a profiler
##   BUDGET_OUT       optional picture at the end
##   BUDGET_CSV       optional per-frame measurements written after sampling
##   BUDGET_LIGHT     1 leaves the render server alone. With a render thread
##                    every question to it waits for the picture in progress.
const REG=preload("res://components/registry.gd")
var rows:Array[PackedFloat64Array]=[]
const NAMES:=["interval","simulate","wait","present","scripts","draw","submit","gpu","ratio",
    "overlap","worker","commit","ahead"]
const DETAILS:=["shown_tick","draw_calls","draw_compiles","video_MiB","trails","trail_surfaces"]
var began:=0
var drawing:=0
var scripts_us:=0
var draw_us:=0

func _initialize()->void:run()

func _until(test:Callable,seconds:float)->bool:
    var limit:=Time.get_ticks_msec()+int(seconds*1000.)
    while Time.get_ticks_msec()<limit:
        if test.call():return true
        await process_frame
    return false

func _viewports(node:Node,found:Array)->void:
    if node is Viewport:found.append(node.get_viewport_rid())
    for child in node.get_children():_viewports(child,found)

func _selectors(options:Dictionary,defaults:Dictionary)->bool:
    # JSON.parse_string turns the nested formation selectors into floats too.
    for key in options:
        if options[key] is float and (defaults.get(key) is int or key in [
                "sandbox","scenario","physicsHz","loadout","seed","weatherSeed","weather","assistLevel",
                "runway","team","control","centerTank","livery"]):
            if options[key]!=floorf(options[key]):
                push_error("Non-integral plan option "+str(key))
                return false
            options[key]=int(options[key])
    return true

func run()->void:
    REG.follow_choices()
    change_scene_to_file("res://main.tscn")
    await process_frame
    await process_frame
    var game=current_scene
    if not await _until(func():return game.mode==game.State.MENU,90.):
        push_error("menu did not open")
        quit(2)
        return
    var plan:Dictionary=game.selection.duplicate(true)
    var type:=OS.get_environment("BUDGET_AIRCRAFT")
    plan.aircraft=type if not type.is_empty() else "B737-800"
    var wish:=OS.get_environment("BUDGET_PLAN")
    var extra:Variant=null if wish.is_empty() else JSON.parse_string(wish)
    if not wish.is_empty() and not extra is Dictionary:
        push_error("BUDGET_PLAN must be a JSON object")
        quit(2)
        return
    if extra is Dictionary:
        if not _selectors(extra,plan):
            quit(2)
            return
        for member in extra.get("participants",[]):
            if not member is Dictionary or not _selectors(member,{}):
                push_error("Invalid formation member")
                quit(2)
                return
        plan.merge(extra,true)
    game.run_config=game._normalize(plan)
    game._start(true)
    if game.mode!=game.State.OPENING:
        push_error("Flight plan was rejected")
        quit(2)
        return
    if not await _until(func():return game.mode==game.State.LOCAL,120.):
        push_error("flight did not start")
        quit(2)
        return
    if int(game.frame.hz)!=int(plan.get("physicsHz",540)):
        push_error("Requested clock does not match the live simulation")
        quit(2)
        return
    if plan.has("participants") and 1+game.frame.peers.size()!=plan.participants.size():
        push_error("Unexpected formation size")
        quit(2)
        return
    print("BUDGET actors ",1+game.frame.peers.size()," quality ",game.preferences.quality,
        " scale ",root.scaling_3d_scale," vsync ",DisplayServer.window_get_vsync_mode()," cap ",Engine.max_fps)
    var view:=OS.get_environment("BUDGET_VIEW")
    if view.is_valid_int() and int(view)>=0:game.flight.switch(int(view))
    # Streaming and shader preparation belong to the opening, not to flight.
    var delay:=OS.get_environment("BUDGET_SETTLE_MS")
    var settle:=Time.get_ticks_msec()+(maxi(0,int(delay)) if delay.is_valid_int() else 5000)
    while Time.get_ticks_msec()<settle:await process_frame
    var targets:=[]
    _viewports(root,targets)
    var light:=OS.get_environment("BUDGET_LIGHT")=="1"
    if light:targets=[]
    for rid in targets:RenderingServer.viewport_set_measure_render_time(rid,true)
    var length:=float(OS.get_environment("BUDGET_SECONDS"))
    if length<=0.:length=12.
    process_frame.connect(func()->void:began=Time.get_ticks_usec())
    RenderingServer.frame_pre_draw.connect(func()->void:
        drawing=Time.get_ticks_usec()
        scripts_us=drawing-began)
    RenderingServer.frame_post_draw.connect(func()->void:draw_us=Time.get_ticks_usec()-drawing)
    await process_frame
    await process_frame
    print("BUDGET start pid ",OS.get_process_id())
    var from:=Time.get_ticks_usec()
    var last:=from
    # frame_post_draw may have committed the next packet. Only the ticks
    # already presented count towards the speed seen by the pilot.
    var tick:=int(game.frame.tick)-int(game.ahead)
    var start_tick:=tick
    var peak_video:=0.
    var peak_surfaces:=0
    var compiles:=0
    var previous:=0 if light else RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW)
    while Time.get_ticks_usec()-from<length*1.e6:
        await process_frame
        var now:=Time.get_ticks_usec()
        var gpu:=0.
        var submit:=0. if light else RenderingServer.get_frame_setup_time_cpu()
        for rid in targets:
            gpu+=RenderingServer.viewport_get_measured_render_time_gpu(rid)
            submit+=RenderingServer.viewport_get_measured_render_time_cpu(rid)
        var shown:=int(game.frame.tick)-int(game.ahead)
        var done:=shown-tick
        tick=shown
        var calls:=0 if light else RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
        var compiled:=0 if light else RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW)
        var video:=0. if light else RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)/1048576.
        peak_video=maxf(peak_video,video)
        compiles+=compiled-previous
        var surfaces:int=game.flight.fx.ribbons.get_surface_count()
        peak_surfaces=maxi(peak_surfaces,surfaces)
        rows.append(PackedFloat64Array([(now-last)*.001,game.spent.simulate*.001,game.spent.get("wait",0)*.001,game.spent.present*.001,scripts_us*.001,draw_us*.001,submit,gpu,
            done/float(game.frame.hz)/maxf(1.e-6,(now-last)*1.e-6),game.spent.overlap*.001,
            game.spent.worker*.001,game.spent.commit*.001,game.ahead,shown,calls,compiled-previous,video,
            game.flight.fx.tracks.size(),surfaces]))
        previous=compiled
        last=now
    var realtime:=(tick-start_tick)*1.e6/(float(game.frame.hz)*maxi(1,last-from))
    var line:="BUDGET %s %dx%d frames %d ticks %d..%d realtime %.3f"%[plan.aircraft,root.size.x,root.size.y,rows.size(),start_tick,tick,realtime]
    line+=" peak_pending %d peak_trail_surfaces %d"%[game.tape.peak_pending,peak_surfaces]
    if light:line+=" renderer measurements off"
    else:line+=" peak_video_MiB %.2f draw_compiles %d"%[peak_video,compiles]
    for i in NAMES.size():
        if light and NAMES[i] in ["gpu","submit"]:continue
        var column:=[]
        var total:=0.
        for row in rows:
            column.append(row[i])
            total+=row[i]
        column.sort()
        if i==0:
            var slow:=maxi(1,ceili(.01*rows.size()))
            var tail:=0.
            var stalls:=0
            var stalled_ms:=0.
            for n in slow:tail+=column[-n-1]
            for ms in column:
                if ms>1000./30.:
                    stalls+=1
                    stalled_ms+=ms
            line+=" hz %d fps %.2f low1 %.2f over33 %d stalled_ms %.2f max_ms %.2f"%[
                game.frame.hz,1000.*rows.size()/total,1000.*slow/tail,stalls,stalled_ms,column.back()]
        line+=" | %s mean %.2f p50 %.2f p95 %.2f p99 %.2f"%[NAMES[i],total/rows.size(),column[ceili(rows.size()*.5)-1],
            column[ceili(rows.size()*.95)-1],column[ceili(rows.size()*.99)-1]]
    print(line)
    var csv:=OS.get_environment("BUDGET_CSV")
    if not csv.is_empty():
        var file:=FileAccess.open(csv,FileAccess.WRITE)
        if not file:
            push_error("Cannot write BUDGET_CSV")
            quit(2)
            return
        file.store_csv_line(PackedStringArray(NAMES+DETAILS))
        for row in rows:
            var values:=PackedStringArray()
            for value in row:values.append(str(value))
            file.store_csv_line(values)
        file.close()
    # A sampling profiler stops the process again and again. Give it time of
    # its own, after the figures above.
    var hold:=Time.get_ticks_msec()+int(1000.*float(OS.get_environment("BUDGET_HOLD")))
    while Time.get_ticks_msec()<hold:await process_frame
    var out:=OS.get_environment("BUDGET_OUT")
    if not out.is_empty():
        await RenderingServer.frame_post_draw
        root.get_texture().get_image().save_png(out)
    game.tape.finish()
    quit(0)
