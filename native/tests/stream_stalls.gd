# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Longest time the main thread spends on scenery while the map pages change.
## A steady flight crosses page and shard seams, then a jump loads a new area.
##   godot --path native -s res://tests/stream_stalls.gd -- 2 <label> [metres per second]
## Start, course in degrees, seconds.
const ROUTES:={
    "zhangzhou-xiamen":[24.55,117.62,85.,25.],
    "quanzhou-north":[24.82,118.60,12.,25.],
    "taipei-west":[25.04,121.62,272.,25.],
    "fuzhou-south":[26.22,119.32,184.,25.],
}
const JUMPS:=[[24.15,120.65],[28.68,115.88],[22.63,120.31],[23.35,116.70],[27.99,120.69],[22.55,114.06],[25.27,121.50],[24.48,118.09]]
const PARTS:=["ground","city","airport"]
var moment:=0.

func step(at:Array)->Array:
    geo.set_origin(at)
    air.urban_glow=land.urban_light(geo)
    air.sync(geo,15.)
    var t0:=Time.get_ticks_usec()
    land.sync(geo,moment,air.parameters)
    var t1:=Time.get_ticks_usec()
    city.sync(geo,air.parameters)
    var t2:=Time.get_ticks_usec()
    port.sync(geo,air.parameters)
    var t3:=Time.get_ticks_usec()
    await RenderingServer.frame_post_draw
    return [(t1-t0)*.001,(t2-t1)*.001,(t3-t2)*.001,(t3-t0)*.001]

func summary(label:String,rows:Array,frames:Array)->void:
    var all:=rows.map(func(r):return r[3])
    all.sort()
    frames.sort()
    var top:=[0.,0.,0.]
    for r in rows:for i in 3:top[i]=maxf(top[i],r[i])
    print("%s sync ms p50 %.2f p99 %.2f longest %.2f (ground %.2f city %.2f airport %.2f) over 4 ms %d of %d | frame ms p50 %.2f p99 %.2f longest %.2f"%[
        label,all[all.size()/2],all[int(all.size()*.99)],all.back(),top[0],top[1],top[2],all.filter(func(v):return v>4.).size(),all.size(),
        frames[frames.size()/2],frames[int(frames.size()*.99)],frames.back()])

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var stamp:String="stalls" if cli.size()<2 else cli[1]
    var speed:=900. if cli.size()<3 else float(cli[2])
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    Engine.max_fps=60
    air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":15.,"wind_east":4.,"wind_north":-2.})
    camera.fov=60.
    for key in ROUTES:
        var r:Array=ROUTES[key]
        camera.position=Vector3.ZERO
        camera.rotation_degrees=Vector3(-14.,-r[2],0.)
        var height:=500.
        for i in 240:await step([r[0],r[1],height])
        var rows:=[]
        var frames:=[]
        var start:=Time.get_ticks_usec()
        var last:=start
        while last-start<r[3]*1e6:
            var way:=speed*(last-start)*1e-6
            moment=(last-start)*1e-6
            var at:=[r[0]+way*cos(deg_to_rad(r[2]))/110790.,r[1]+way*sin(deg_to_rad(r[2]))/(111320.*cos(deg_to_rad(r[0]))),height]
            rows.append(await step(at))
            var now:=Time.get_ticks_usec()
            frames.append((now-last)*.001)
            last=now
        summary(stamp+" "+key,rows,frames)
    var leaps:=[]
    var gaps:=[]
    for spot in JUMPS:
        var last:=Time.get_ticks_usec()
        for i in 300:
            leaps.append(await step([spot[0],spot[1],600.]))
            var now:=Time.get_ticks_usec()
            gaps.append((now-last)*.001)
            last=now
    summary(stamp+" jumps",leaps,gaps)
    quit()
