# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const ATM=preload("res://atmosphere.gd")
const GEO=preload("res://geo.gd")
var scene:=SubViewport.new()
var air:=ATM.new()
var geo:=GEO.new()
var camera:=Camera3D.new()
var baseline:=false
func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    baseline="baseline" in args
    scene.size=Vector2i(1920,1080)
    if "large" in args:scene.size=Vector2i(3200,1800)
    scene.own_world_3d=true
    scene.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(scene)
    scene.add_child(air)
    scene.add_child(camera)
    camera.current=true
    if not air.open(ProjectSettings.globalize_path("res://../data"),2):
        quit(1)
        return
    air.adaptive=not baseline
    for vp in [scene,air.maps[0],air.maps[1]]:
        RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(),true)
    print("Cloud test ",RenderingServer.get_video_adapter_name()," ",scene.size," baseline=",baseline)
    call_deferred("run")
func run()->void:
    for k in [1,2,3,4,5]:
        var cost:Array=[]
        var actual:Array=[]
        var t0:=Time.get_ticks_usec()
        var primary:Array=[]
        air.setup({"weather":k,"hour":16.5,"day":20813})
        for i in 148:
            var t:=i/60.
            geo.set_origin([26.0,119.36+t*.0014,[0.,1060.,3110.,1870.,3690.,12800.][k]])
            camera.rotation=Vector3([0.,.202,-.38,.01,.08,-.68][k],.227*t,0.)
            air.sync(geo,t)
            await RenderingServer.frame_post_draw
            if i>=36:
                var av:=RenderingServer.viewport_get_measured_render_time_gpu(air.maps[0].get_viewport_rid())
                var bv:=RenderingServer.viewport_get_measured_render_time_gpu(air.maps[1].get_viewport_rid())
                cost.append(maxf(av,bv))
                actual.append((Time.get_ticks_usec()-t0)*.001)
                primary.append(RenderingServer.viewport_get_measured_render_time_gpu(scene.get_viewport_rid()))
            t0=Time.get_ticks_usec()
            if i==119:
                scene.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../build/pictures/cloud-%d-%s.png"%[k,"base" if baseline else "next"]))
        actual.sort()
        cost.sort()
        primary.sort()
        print("preset=",k," grid=",air.world_size," GPU p50=",cost[56]," p95=",cost[106]," main=",primary[56]," elapsed=",actual[56],"/",actual[106])
    quit()
