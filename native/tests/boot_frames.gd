# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Times every frame from process start to the menu and names the loading step
## it fell in. Run it with an empty profile to see a first start:
##
##   HOME=$(mktemp -d) godot --path native -s res://tests/boot_frames.gd -- --offline
##
## The still image on screen lasts as long as the longest frame.
const LONG:=100
var draw_start:=0

func _initialize()->void:watch()

func watch()->void:
    change_scene_to_file("res://main.tscn")
    var last:=Time.get_ticks_usec()
    RenderingServer.frame_pre_draw.connect(func():draw_start=Time.get_ticks_usec())
    var worst:=0.
    var steps:={}
    while Time.get_ticks_msec()<120000:
        await RenderingServer.frame_post_draw
        var now:=Time.get_ticks_usec()
        var ms:=(now-last)*.001
        last=now
        var main:=current_scene
        var stage:="none"
        if main!=null and "cover" in main and is_instance_valid(main.cover):stage="%d %s"%[main.cover.stage,main.cover.status]
        steps[stage]=float(steps.get(stage,0.))+ms
        worst=maxf(worst,ms)
        if ms>LONG:print("Boot frame %7.0f ms, drawing %5.0f, at %6.2f s  %s"%[ms,(now-draw_start)*.001,now*1e-6,stage])
        if main!=null and "mode" in main and main.mode==main.State.MENU and not is_instance_valid(main.cover):break
    for stage in steps:print("Boot step  %7.0f ms  %s"%[steps[stage],stage])
    print("Boot total %.2f s, longest frame %.0f ms, pipelines %d"%[Time.get_ticks_msec()*.001,worst,
        RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE)
        +RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW)
        +RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION)])
    quit()
