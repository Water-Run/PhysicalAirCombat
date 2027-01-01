# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## godot --path native -s res://tests/optics_views.gd -- 2 LABEL [view[@seed] ...]
## Fixed UTC+8 date, weather column and pose. Time the main viewport and
## the active cloud integrator separately. Frame intervals exclude PNG I/O.
const UPSCALE=preload("res://upscaling.gd")
const VIEWS:={
    # Weather, UTC+8 hour, altitude, centre, vertical field of view.
    "noon":[0,12.,780.,"land",48.],
    "sunset":[0,16.94,680.,"sun",37.],
    "gaps":[1,15.75,490.,"sun",54.],
    "top":[1,16.85,5450.,"sun",48.],
    "rain":[4,15.9,350.,"bow",55.],
    "shower":[4,14.5,160.,"bow",49.],
    "low":[1,16.38,520.,"sun",46.],
    "night":[1,21.3,940.,"moon",32.],
    "moon":[0,21.3,1500.,"moon",3.2],
    "moonrise":[1,21.3,720.,"east",48.],
    "harbour":[1,21.3,220.,"east",58.],
    "mist":[4,21.3,240.,"east",54.],
    "moonlit":[1,22.5,4500.,"east",60.],
    "crescent":[1,21.3,720.,"east",48.,20805],
    "moonless":[1,21.3,720.,"east",48.,20796],
    "urban":[0,21.3,420.,"east",49.,20796],
    "ceiling":[2,21.3,420.,"east",49.,20796],
    "inland":[0,21.3,800.,"inland",49.,20796],
    "offshore":[0,21.3,800.,"offshore",49.,20796],
    "coast_cloud":[2,21.3,800.,"inland",49.,20796],
    "ocean_cloud":[2,21.3,800.,"offshore",49.,20796],
    "scale":[1,15.,1120.,"land",52.]
}

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var label:=cli[1] if cli.size()>=2 else "optics"
    if not label.is_valid_filename():quit(2);return
    base+="optics/"+label+"/"
    DirAccess.make_dir_recursive_absolute(base)
    scene.size=Vector2i(1280,720)
    var rid:=scene.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(rid,true)
    for buffer in air.maps:RenderingServer.viewport_set_measure_render_time(buffer.get_viewport_rid(),true)
    var names:=VIEWS.keys() if cli.size()<3 else Array(cli.slice(2))
    for entry:String in names:
        var key:=entry.get_slice("@",0)
        var seed_value:=int(entry.get_slice("@",1)) if entry.contains("@") else 20
        if not VIEWS.has(key):quit(2);return
        var row:Array=VIEWS[key]
        var at:=[26.07,119.31,row[2]]
        if row[3] in ["inland","offshore"]:at=[25.89,119.77,row[2]]
        geo.set_origin(at)
        var ok:=land.prepare_position(at)
        for i in 900:
            if ok!=0:break
            await process_frame
            ok=land.prepare_position(at)
        if ok<=0:push_error("Missing terrain");quit(3);return
        air.city_lighting(land,geo)
        air.ground_below=land.ground_below(geo)
        air.setup({"weather":row[0],"weatherSeed":seed_value,"day":row[5] if row.size()>5 else 20813,"hour":row[1],"runway":0})
        air.sync(geo,0.)
        var target:Vector3=air.sun_direction
        match row[3]:
            "moon":target=air.moon_direction
            "east":target=Vector3(.934,.02,-.21)
            "inland":target=Vector3(-.94,.075,-.34)
            "offshore":target=Vector3(.94,.075,.34)
            "land":target=Vector3(.91,-.24,.42)
            "bow":
                target=-target
                target=target.rotated(target.cross(Vector3.UP).normalized(),deg_to_rad(41.))
        camera.fov=row[4]
        camera.basis=Basis.looking_at(target,Vector3.UP)
        print(entry," direction ",target," cover ",air.local_cover," rain ",air.local_rain)
        var modes:=[[1.,0],[.67,0],[.67,1],[.67,2],[1.,2]] if key=="scale" else [[1.,0]]
        for mode in modes:
            UPSCALE.apply(scene,{"resolution":mode[0],"upscaler":mode[1],"taa":true},air.fidelity)
            var timing:Array[float]=[]
            var clouds:Array[float]=[]
            var elapsed:Array[float]=[]
            var last:=Time.get_ticks_usec()
            var frames:=148 if key=="scale" else 42
            for i in frames:
                var time:=i/60.
                air.sync(geo,time)
                land.sync(geo,time,air.parameters)
                port.sync(geo,air.parameters)
                city.sync(geo,air.parameters)
                await RenderingServer.frame_post_draw
                var now:=Time.get_ticks_usec()
                if i>=28:
                    timing.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
                    var solver:=air.maps[1-air.buf].get_viewport_rid()
                    clouds.append(RenderingServer.viewport_get_measured_render_time_gpu(solver) if air.preset!=0 else 0.)
                    elapsed.append((now-last)*.001)
                last=now
            timing.sort()
            clouds.sort()
            elapsed.sort()
            var name_:=entry if key!="scale" else "%s-%d-%d"%[entry,roundi(mode[0]*100.),mode[1]]
            var frame:=scene.get_texture().get_image()
            if frame==null or frame.get_size()!=scene.size or frame.save_png(base+name_+".png")!=OK:
                quit(4);return
            var mid:=timing.size()/2
            var tail:=floori(.95*timing.size())
            print("%s GPU %.3f/%.3f clouds %.3f/%.3f interval %.3f/%.3f mode %d TAA %s"%[
                name_,timing[mid],timing[tail],clouds[mid],clouds[tail],elapsed[mid],elapsed[tail],scene.scaling_3d_mode,scene.use_taa])
    quit()
