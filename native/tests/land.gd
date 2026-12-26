# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const SKY=preload("res://atmosphere.gd")
const FIELD=preload("res://terrain.gd")
const GEO=preload("res://geo.gd")
var data:=ProjectSettings.globalize_path("res://../data")
var base:=ProjectSettings.globalize_path("res://../build/pictures/")
var scene:SubViewport
var camera:Camera3D
var air:=SKY.new()
var land:=FIELD.new()
var geo:=GEO.new()
var city:=preload("res://city.gd").new()
var port:=preload("res://airfield.gd").new()
var airport:Dictionary

func _initialize() -> void:
    DirAccess.make_dir_recursive_absolute(base)
    print("Renderer ",RenderingServer.get_current_rendering_method(),"  ",RenderingServer.get_video_adapter_name())
    scene=SubViewport.new()
    scene.size=Vector2i(1536,864)
    scene.own_world_3d=true
    scene.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    scene.use_taa=true
    root.add_child(scene)
    scene.add_child(air)
    scene.add_child(land)
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
    airport=fields[0]
    geo.set_origin(GEO.field_location(airport,144.,0.,1.41))
    var quality:=2
    if not OS.get_cmdline_user_args().is_empty():
        quality=int(OS.get_cmdline_user_args()[0])
    if not air.open(data,quality) or not land.setup(data,geo,airport,air.surface,air.weather_map,quality==0):
        push_error("Failed to load Earth")
        quit(1)
        return
    scene.add_child(city)
    if not city.open(data,air.surface,quality==0,land):
        push_error("Cannot load city")
        quit(1)
        return
    scene.add_child(port)
    port.open(airport,air.surface,true,1)
    camera=Camera3D.new()
    camera.near=.039
    camera.far=410000.
    scene.add_child(camera)
    camera.current=true
    call_deferred("run")

func photo(key_:String,point:Array,azimuth:float,pitch:float,forecast:int=1,hour:float=15.1) -> void:
    geo.set_origin(point)
    air.setup({"weather":forecast,"hour":hour})
    camera.rotation_degrees=Vector3(pitch,-azimuth,0)
    camera.fov=54.
    var t0:=0
    for i in 29:
        var seconds:=i/60.
        air.sync(geo,seconds)
        land.sync(geo,seconds,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        if i==10:
            t0=Time.get_ticks_usec()
    var ms:=(Time.get_ticks_usec()-t0)/18000.
    var frame:=scene.get_texture().get_image()
    frame.save_png(base+key_+".png")
    print(key_," frames ms ",snappedf(ms,.01)," draws ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))

func run() -> void:
    if OS.get_cmdline_user_args().has("lighting"):
        await photo("night-overhead",[26.044,119.311,9600.],-4.,-81.,0,21.)
        await photo("night-middle",[26.014,119.311,3100.],-4.,-55.,0,21.)
        await photo("night-river",[26.03,119.297,760.],10.,-19.,0,21.)
        await photo("mountain-roads",[25.878,118.933,2350.],18.,-68.,0,10.)
        quit()
        return
    if OS.get_cmdline_user_args().has("roads"):
        await photo("viaduct",[26.05186,119.29661,54.],132.,-19.,0,15.2)
        await photo("crossing",[26.04969,119.29728,69.],121.,-18.,1,14.8)
        await photo("bridge-under",[26.04887,119.29773,17.],96.,-2.,0,9.)
        await photo("yongtai",[25.8568,118.9233,644.],22.,-15.,1,15.6)
        await photo("county",[25.8729,118.928,264.],97.,-21.,0,11.)
        quit()
        return
    await photo("river",[26.028,119.286,596.],40.,-17.,1,16.7)
    await photo("east",GEO.field_location(airport,2300.,0.,2050.),78.,-12.)
    await photo("cloud",[26.02,119.312,3793.],263.,0.,1,17.32)
    await photo("stratus",[26.033,119.353,1280.],-5.,-19.,2)
    await photo("city",[26.,119.307,950.],-6.,-48.,0,14.)
    await photo("sea",[25.812,119.798,684.],94.,-9.,1,7.8)
    await photo("approach",GEO.field_location(airport,-870.,5.,72.),80.,-4.)
    await photo("runup",GEO.field_location(airport,150.,0.,2.12),80.,-6.)
    await photo("dark",GEO.field_location(airport,-2100.,15.,120.),80.,-3.,1,20.8)
    await photo("threshold",GEO.field_location(airport,42.,0.,2.43),80.,-.8)
    quit()
