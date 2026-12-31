# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Clouds of every kind of weather: the chart of the whole map, then the sky
## below, among and above them at the same place. The chart and the views read
## one grid. Pictures go to build/pictures/clouds.
## godot --path native -s res://tests/cloud_views.gd -- [LABEL] [SEED ...]
const ATM=preload("res://atmosphere.gd")
const GEO=preload("res://geo.gd")
const VIEWS:=[["low",450.,8.],["high",5200.,-16.],["top",11800.,-34.]]
var scene:=SubViewport.new()
var chart:=SubViewport.new()
var air:=ATM.new()
var geo:=GEO.new()
var camera:=Camera3D.new()
var paint:=ShaderMaterial.new()
var folder:=ProjectSettings.globalize_path("res://../build/pictures/clouds/")

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    DirAccess.make_dir_recursive_absolute(folder)
    scene.size=Vector2i(960,540)
    scene.own_world_3d=true
    chart.size=Vector2i(900,660)
    for view:SubViewport in [scene,chart]:
        view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
        root.add_child(view)
    scene.add_child(air)
    scene.add_child(camera)
    camera.far=200000.
    camera.current=true
    if not air.open(ProjectSettings.globalize_path("res://../data"),2):
        quit(1)
        return
    var sheet:=ColorRect.new()
    sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    chart.add_child(sheet)
    paint.shader=preload("res://shaders/weather_chart.gdshader")
    sheet.material=paint
    paint.set_shader_parameter("climate",air.weather_map)
    paint.set_shader_parameter("volume",air.volume)
    var seeds:=args.slice(1) if args.size()>1 else PackedStringArray(["20"])
    call_deferred("run",args[0] if args.size() else "new",seeds)

func run(label:String,seeds:PackedStringArray)->void:
    for seed_ in seeds:
        for k in range(1,6):
            air.setup({"weather":k,"seed":int(seed_),"runway":0,"hour":10.5,"day":20813})
            for view in VIEWS:
                geo.set_origin([26.0,119.36,view[1]])
                camera.rotation_degrees=Vector3(view[2],-130.,0.)
                for i in 40:
                    air.sync(geo,i/60.)
                    await RenderingServer.frame_post_draw
                scene.get_texture().get_image().save_png(folder+"%s-%d-%s-%s.png"%[label,k,seed_,view[0]])
            var span:=1100000.
            var values:={"span":Vector2(span*chart.size.x/chart.size.y,span),"translation":Vector2.ZERO,
                "weather_uv":air.local_column(117.4,25.).uv,"cloud_floor":air.base_height,"cloud_top":air.top_height,
                "cloud_cover":air.weather_cover,"coverage_scale":air.cloud_scale,"wet":k>=3,"humidity":air.wave,"clock_s":1.}
            for key in values:paint.set_shader_parameter(key,values[key])
            for i in 3:await RenderingServer.frame_post_draw
            chart.get_texture().get_image().save_png(folder+"%s-%d-%s-chart.png"%[label,k,seed_])
    print("clouds: ",seeds.size()*20," pictures")
    quit()
