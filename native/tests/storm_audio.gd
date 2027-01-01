# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Compare the live weather packet, the geometry submitted by the renderer
## and the acoustic paths accepted by the native extension.
const GEO=preload("res://geo.gd")
const CAMERA=preload("res://camera.gd")
const AIR=preload("res://atmosphere.gd")
const RAIN=preload("res://precipitation.gd")
var failed:=false

func check(ok:bool,reason:String)->void:
    if not ok:
        failed=true
        push_error(reason)

func _initialize()->void:
    call_deferred("run")

func run()->void:
    var data:=ProjectSettings.globalize_path("res://../data")
    var runtime:RefCounted=ClassDB.instantiate("FlightRuntime")
    var sound:RefCounted=ClassDB.instantiate("FlightSound")
    var geo:=GEO.new()
    var eye:=CAMERA.new()
    var air:=AIR.new()
    var rain:=RAIN.new()
    root.add_child(air)
    root.add_child(eye)
    root.add_child(rain)
    if not runtime.open(data) or not sound.open(data) or not air.open(data,0,true):
        quit(1)
        return
    var config:={"aircraft":"F-20","scenario":0,"runway":0,"weather":4,"seed":3,
        "environmentRate":60.,"physicsHz":120,"sandbox":1,"testHeight":1400.,"testSpeed":121.}
    air.setup(config)
    var packet:String=runtime.exchange(JSON.stringify({"op":"start","config":config}))
    var frame:Dictionary=JSON.parse_string(packet)
    check(frame.get("ok",false),"storm start failed")
    for i in 180:
        packet=runtime.exchange(JSON.stringify({"op":"frame","steps":2}))
        frame=JSON.parse_string(packet)
        if not frame.get("lightning",[]).is_empty():break
    if frame.get("lightning",[]).is_empty():
        push_error("no live channel")
        quit(1)
        return
    geo.set_origin(frame.own.position)
    air.weather_time=frame.state.environmentTime
    var flash:Dictionary=frame.lightning[0]
    var expected:=0
    for bolt in frame.lightning:
        check(bolt.get("excitation",0.)>0.,"missing excitation")
        expected+=bolt.channel.size()-1
    eye.view=1
    eye.position=geo.local(flash.channel[13])+Vector3(140.,0.,0.)
    rain.update_weather(frame,geo,eye,air)
    check(rain.bolts.visible and rain.flash.visible,"visible discharge lacked a light source")
    for i in 2:
        check(sound.submit(packet,eye.position,eye.basis.x,Vector3.ZERO,false,false,rain.eye_rain,
            rain.eye_surface_m),"sound rejected lightning")
    var status:Dictionary=sound.metrics()
    check(status.thunderSources==expected and status.thunderArrivals==0,"lightning missing, repeated or early")
    print("visible spans ",expected," received at flash ",status.thunderArrivals)
    # Look straight down the actual convective column at a flat test surface.
    rain.surface=func(_lat:float,_lon:float)->float:return 0.
    var top:Array=flash.channel[0]
    for height in [2.,18000.]:
        eye.position=geo.local([top[0],top[1],height])
        rain.update_weather(frame,geo,eye,air)
        check(sound.submit(packet,eye.position,eye.basis.x,Vector3.ZERO,false,false,rain.eye_rain,
            rain.eye_surface_m),"sound rejected rain")
        status=sound.metrics()
        var wet:bool=height<30.
        check(rain.active==wet and rain.crowns.visible==wet and (status.rainSurface>0.)==wet,
            "rain streaks, splash geometry and near-field sound diverged")
        print("height ",height," rain ",rain.eye_rain," mm/h, incident ",status.rainSurface," W/m2")
    rain.free()
    eye.free()
    air.free()
    quit(1 if failed else 0)
