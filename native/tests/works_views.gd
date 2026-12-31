# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Industrial blocks from the approaches and from close by: pictures, GPU
## time, and how much of the frame flickers while flying past.
##   -s res://tests/works_views.gd -- <quality> <label> [place ...]
## Position, metres above the ground, course, pitch, local hour.
const PLACES:={
    "changle21":[25.9720,119.6830,160.,207.,-7.,15.],
    "changle03":[25.8300,119.5660,200.,27.,-9.,15.],
    "changbei":[28.7300,115.8180,200.,30.,-11.,15.],
    "xiamen":[24.5850,117.9770,200.,30.,-11.,15.],
    "inland":[28.3290,114.8930,200.,30.,-11.,15.],
    "street":[25.9590,119.6740,45.,207.,-7.,15.],
}

func aim(at:Array,moment:float)->void:
    geo.set_origin(at)
    camera.position=Vector3.ZERO
    air.sync(geo,moment)
    land.sync(geo,moment,air.parameters)
    port.sync(geo,air.parameters)
    city.sync(geo,air.parameters)
    await RenderingServer.frame_post_draw

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var stamp:String="works" if cli.size()<2 else cli[1]
    if not stamp.is_valid_filename():quit(2);return
    scene.use_taa=true
    var rid:=scene.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(rid,true)
    var names:Array=PLACES.keys() if cli.size()<3 else Array(cli.slice(2))
    for key in names:
        if not PLACES.has(key):push_error("Unknown place "+str(key));quit(2);return
        var v:Array=PLACES[key]
        var at:=[v[0],v[1],maxf(0.,land.provider.elevation(v[0],v[1]))+v[2]]
        geo.set_origin(at)
        air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":v[5],"wind_east":4.,"wind_north":-2.})
        camera.rotation_degrees=Vector3(v[4],-v[3],0.)
        camera.fov=54.
        var ok:=land.prepare_position(at)
        for _k in 900:
            if ok!=0:break
            await process_frame
            ok=land.prepare_position(at)
        if ok<=0:push_error("Pages missing at "+str(key));quit(3);return
        for i in 45:await aim(at,i/60.)
        var path:=ProjectSettings.globalize_path("res://../build/pictures/works/%s-%s.png"%[stamp,key])
        DirAccess.make_dir_recursive_absolute(path.get_base_dir())
        if scene.get_texture().get_image().save_png(path)!=OK:quit(4);return
        var gpu:=PackedFloat64Array()
        for i in 180:
            await aim(at,.75+i/60.)
            gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
        gpu.sort()
        # Twenty frames at 80 m/s. A pixel flickers when it leaves its level
        # and comes back in the next frame. Close by, a window passing over a
        # pixel does the same, so ground more than 5 degrees below the horizon
        # is counted apart.
        var course:=deg_to_rad(v[3])
        var parallel:=111320.*cos(deg_to_rad(v[0]))
        var frames:Array[PackedByteArray]=[]
        for n in 20:
            var s:=n*80./60.
            await aim([at[0]+cos(course)*s/110790.,at[1]+sin(course)*s/parallel,at[2]],3.75+n/60.)
            var im:=scene.get_texture().get_image()
            im.convert(Image.FORMAT_L8)
            frames.append(im.get_data())
        var size_:=scene.get_texture().get_size()
        var near_from:=int(size_.x)*int(size_.y*.5*(1.+tan(deg_to_rad(5.+v[4]))/tan(deg_to_rad(27.))))
        var horizon:=int(size_.x)*int(size_.y*.5*(1.+tan(deg_to_rad(v[4]))/tan(deg_to_rad(27.))))
        var far_:=0.
        var near_:=0.
        for n in range(9,19):
            var a:=frames[n-1]
            var b:=frames[n]
            var c:=frames[n+1]
            for i in range(horizon,b.size(),3):
                var p:=b[i]-a[i]
                var q:=b[i]-c[i]
                if (p>14 and q>14) or (p<-14 and q<-14):
                    if i<near_from:far_+=1.
                    else:near_+=1.
        print("%s %s gpu ms p50 %.2f p95 %.2f flicker beyond %d m %.3f%% closer %.3f%%"%[stamp,key,gpu[90],gpu[171],
            v[2]/tan(deg_to_rad(5.)),far_*30./(near_from-horizon),near_*30./(frames[0].size()-near_from)])
    quit()
