# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Same ground, weather and camera on both revisions. A displaced eye tests
## the fixed replay / distant orbit case without moving the aircraft.
## godot --path native -s res://tests/city_lens.gd -- 2 before
const SHOTS:={
    "wide":[[26.003,119.315,1060.],0.,-10.,60.,15.,Vector3.ZERO],
    "long":[[26.003,119.315,1060.],0.,-6.,12.,15.,Vector3.ZERO],
    "above":[[26.055,119.305,10900.],0.,-79.,56.,14.,Vector3.ZERO],
    "tower":[[26.003,119.315,1060.],0.,-10.,31.,20.5,Vector3(0.,0.,-7750.)],
    "harbour":[[24.423,118.018,865.],39.,-7.,17.,16.,Vector3.ZERO],
    "xiamen":[[24.510,118.093,10200.],46.,-62.,32.,14.3,Vector3.ZERO],
    "fuzhou":[[25.926,119.304,10400.],10.,-48.,27.,15.,Vector3.ZERO],
    "approach":[[24.493,118.043,563.],52.,-3.8,19.,19.5,Vector3.ZERO]
}

func pending()->int:
    var n:=city.arriving()+city.index_tasks.size()+city.indexes.size()
    if city.loader!=null:n+=city.loader.queue.size()
    for zone in city.districts.values():
        if zone.visible:n+=zone.need.size()+zone.pending_blocks.size()
    return n

func run()->void:
    var args:=OS.get_cmdline_user_args()
    var label:="lens" if args.size()<2 else args[1]
    if not label.is_valid_filename():quit(2);return
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps=0
    var rid:=scene.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(rid,true)
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    var arrival:=preload("res://airfield.gd").new()
    scene.add_child(arrival)
    arrival.open(fields[1],air.surface,false)
    for key in SHOTS:
        if args.size()>2 and key not in args.slice(2):continue
        var shot:Array=SHOTS[key]
        geo.set_origin(shot[0])
        air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":shot[4],"wind_east":4.,"wind_north":-2.})
        camera.rotation_degrees=Vector3(shot[2],-shot[1],0.)
        camera.position=shot[5]
        camera.fov=shot[3]
        var ready:=land.prepare_position(shot[0])
        for i in 900:
            if ready!=0:break
            await process_frame
            ready=land.prepare_position(shot[0])
        if ready<=0:push_error("Missing terrain");quit(3);return
        var stable:=0
        var frames:=[]
        var gpu:=[]
        var cpu:=[]
        var last:=Time.get_ticks_usec()
        var warm:=0
        for i in 960:
            air.sync(geo,15.)
            land.sync(geo,15.,air.parameters)
            for airport_ in [port,arrival]:
                airport_.sync(geo,air.parameters,land,camera.position,geo.geo(camera.position,false))
            var start:=Time.get_ticks_usec()
            city.sync(geo,air.parameters)
            var sync_us:=Time.get_ticks_usec()-start
            await RenderingServer.frame_post_draw
            var now:=Time.get_ticks_usec()
            if stable<24:
                stable=stable+1 if pending()==0 and not city.indexing else 0
                warm=i+1
            else:
                frames.append(float(now-last)*.001)
                cpu.append(float(sync_us)*.001)
                gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
            last=now
            if frames.size()>=90:break
        if frames.size()<90 or (city.loader!=null and city.loader.failures>0):
            push_error("City did not settle "+key);quit(4);return
        if (key in ["xiamen","approach"] and not arrival.visible) or (key=="fuzhou" and not port.visible):
            push_error("Missing runway "+key);quit(6);return
        var dst:String=base+label+"-"+key+".png"
        if scene.get_texture().get_image().save_png(dst)!=OK:quit(5);return
        frames.sort()
        gpu.sort()
        cpu.sort()
        print("LENS ",key," warm ",warm," frame_ms ",frames[44]," p95 ",frames[85],
            " gpu_ms ",gpu[44]," city_cpu_ms ",cpu[44]," draws ",
            RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
            " primitives ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
    quit()
