# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Keep the same camera, lighting and page warm-up for each comparison.
## The sample includes streaming, offscreen rendering and postprocessing.
var failed:=false

func road_image(key_:String,point:Array,azimuth:float,pitch:float,forecast:int=1,hour:float=15.1) -> void:
    geo.set_origin(point)
    air.setup({"weather":forecast,"hour":hour})
    camera.rotation_degrees=Vector3(pitch,-azimuth,0)
    camera.fov=54.
    var dt:=PackedFloat64Array()
    var t0:=0
    for i in 180:
        var seconds:=i/60.
        air.sync(geo,seconds)
        land.sync(geo,seconds,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        var now:=Time.get_ticks_usec()
        if i>=140:dt.append((now-t0)/1000.)
        t0=now
    dt.sort()
    var ms:=0.
    for sample in dt:ms+=sample/dt.size()
    var nr:=0
    var nv:=0
    for zone in city.districts.values():
        for page in zone.pages:
            if page.network and page.node!=null:
                nr+=1
                if page.node.visible:
                    nv+=1
                    if page.node.visibility_range_end>0.:
                        push_error("Road has a second slant-distance gate")
                        failed=true
    if nr<1 or nv<1:
        push_error("Missing roads in "+key_)
        failed=true
    print(key_," loaded ",nr," visible ",nv," p95 ms ",dt[37])
    var frame:=scene.get_texture().get_image()
    if frame.save_png(base+key_+".png")!=OK:failed=true
    print(key_," frames ms ",snappedf(ms,.01)," draws ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))


func run()->void:
    var tag:="roads-low" if OS.get_cmdline_user_args().has("0") else "roads"
    await road_image(tag+"-fuzhou",[26.022,119.297,13400.],18.,-79.,0,13.)
    await road_image(tag+"-yongtai",[25.878,118.933,7600.],18.,-68.,0,10.)
    await road_image(tag+"-xiamen",[24.488,118.042,10600.],4.,-57.,0,13.)
    await road_image(tag+"-taiwan",[25.069,121.473,10240.],-142.,-60.,0,13.)
    await road_image(tag+"-bridge",[26.05186,119.29661,54.],132.,-19.,0,15.2)
    quit(2 if failed else 0)
