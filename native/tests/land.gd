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
    var params:=OS.get_cmdline_user_args()
    if params.has("bay"):
        var selected:="ZSAM"
        if params.size()>2:selected=params[2]
        for item in fields:
            if item.id==selected:
                airport=item
                break
        if airport.id!=selected:
            push_error("Missing requested field "+selected)
            quit(1)
            return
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

func _sequence(tag:String,elevation:float,move:bool,shade:bool,mode:String)->void:
    # Hold the world-space view still while the floating origin moves,
    # or move over a ground plane by exactly two pixels/frame.
    var folder:=base+tag+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    var mark:=[26.009,119.315,elevation]
    if OS.get_cmdline_user_args().has("boundary"):
        mark[1]=119.+(69.5*512.-30.)/100120.
    geo.set_origin(mark)
    var angle:=-90. if move else -32.
    camera.rotation_degrees=Vector3(angle,0. if move else -81.,0.)
    camera.fov=49.
    air.setup({"weather":0,"hour":16.5,"day":20813})
    air.sun.shadow_enabled=shade
    var step:=2.*elevation*tan(deg_to_rad(camera.fov*.5))/scene.size.y
    for i in range(-48,24):
        var dx:=maxi(i,0)*(step*2. if move else 3.15)
        var point:=[mark[0],mark[1]+dx/geo.east_scale,elevation]
        var watch:=GEO.new()
        watch.set_origin(point)
        if mode=="legacy":geo.set_origin(point)
        else:geo.anchor_cell(point)
        camera.position=geo.local(point if move else mark,false)
        air.sync(geo,0.,watch)
        land.sync(geo,0.,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw
        if i>=0:
            var capture:=scene.get_texture().get_image()
            if capture.save_png(folder+"%03d.png"%i)!=OK:quit(2);return
    print(tag," view ",camera.rotation_degrees," shadow ",shade," m/pixel ",step)

func _deck_registration(point:Array)->bool:
    geo.set_origin(point)
    air.setup({"weather":0,"hour":13.})
    air.sync(geo,0.)
    city.decks.sync(geo,air.parameters)
    var offset:=0.
    var checked:=0
    var factor:float=city.decks.material.get_shader_parameter("convergence")
    for batch in city.decks.get_children():
        var raw:PackedVector3Array=batch.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
        for i in range(0,raw.size(),32):
            var b:=raw[i]
            var lat:=26.057-b.z/110788.866478
            var lon:=119.31+b.x/100069.349705
            var ref:=geo.delta(lat,lon,b.y,false)
            if ref.length()>21000.:continue
            var drawn:Vector3=batch.global_transform*b
            drawn.x+=drawn.x*drawn.z*factor
            offset=maxf(offset,ref.distance_to(drawn))
            checked+=1
    print("Bridge registration ",point," samples ",checked," max m ",offset)
    return checked>20 and offset<.15

func run() -> void:
    var parameters:=OS.get_cmdline_user_args()
    if parameters.has("gulangyu"):
        for test in [[24.452,118.070,2500.],[26.02,119.31,1800.],[24.872,118.58,300.]]:
            if not _deck_registration(test):
                push_error("Bridge registration failed")
                quit(1)
                return
        # One unchanged .11 viewpoint plus a vertical and a night pass.
        await photo("ferry-south",[24.4385,118.0600,716.],13.,-33.,0,15.5)
        await photo("ferry-strait",[24.452,118.070,2840.],0.,-89.9,0,13.2)
        await photo("ferry-night",[24.4500,118.051,735.],57.,-16.,0,21.9)
        await photo("ferry-east",[24.449,118.066,456.],105.,-14.,0,15.1)
        quit()
        return
    if parameters.has("shadows"):
        if parameters.size()<3:quit(2);return
        var key:=parameters[2]
        var method:="standard" if parameters.size()<4 else parameters[3]
        if not key.is_valid_filename() or key in ["..","."]:quit(2);return
        scene.size=Vector2i(1000,564)
        if method not in ["standard","legacy","taa"]:quit(2);return
        scene.use_taa=method=="taa"
        for moving in [false,true]:
            for shade in [false,true]:
                var suffix:=("-flight" if moving else "-drift")+("-on" if shade else "-off")
                await _sequence(key+suffix,631. if moving else 1041.,moving,shade,method)
        quit()
        return
    if parameters.has("bay"):
        var approach:=GEO.field_location(airport,-1050.,0.,115.)
        var prefix:="bay-"+str(airport.id)
        await photo(prefix,approach,airport.heading,-4.6,0,11.5)
        var other:=GEO.field_location(airport,airport.length+1050.,0.,115.)
        await photo(prefix+"-opposite",other,airport.heading+180.,-4.6,0,11.5)
        if airport.id=="ZSAM":
            await photo("bay-island",[24.4385,118.0600,716.],13.,-33.,0,15.5)
            await photo("bay-harbor",[24.4500,118.051,264.],57.,-16.,0,11.9)
            await photo("bay-harbor-night",[24.4500,118.051,735.],57.,-16.,0,21.9)
            await photo("bay-rail",[24.6400,118.07082,213.],-116.,-26.,0,15.)
            await photo("bay-strait",[24.4684,118.2437,709.],139.,-17.,0,14.)
        elif airport.id=="RCBS":
            await photo("bay-kinmen",[24.4193,118.304,407.],42.,-28.,0,12.5)
        elif airport.id=="ZSQZ":
            await photo("bay-river",[24.8886,118.5706,695.],31.,-22.,0,10.8)
        if land.regions.size()<32 or land.city_glow==null or city.districts.is_empty():
            push_error("Missing district, lights or geometry")
            quit(2)
            return
        print("Districts ",land.regions.size()," near ",city.districts.keys())
        quit()
        return
    if parameters.has("rail"):
        await photo("rail-eye",[26.040993,119.3649,11.55],127.,-7.8,0,15.)
        await photo("rail-viaduct",[26.058363,119.36640,25.1],-10.,-16.,0,13.)
        await photo("rail-under",[26.058263,119.36677,10.1],-76.,4.,0,13.)
        await photo("rail-urban",[26.058363,119.36640,252.],-9.,-37.,0,15.3)
        await photo("rail-platform",[25.98758,119.3862,152.],-19.,-51.,0,15.)
        await photo("rail-concourse",[25.987593,119.386237,17.8],-20.,-9.,0,15.)
        await photo("rail-north",[26.11648,119.31689,55.],114.,-23.,0,15.)
        await photo("rail-east",[25.35264,119.0574,109.],-156.,-33.,0,15.)
        await photo("rail-xm",[24.6400,118.07082,74.],-116.,-19.,0,15.)
        print("Railway pages ",city.railway.loaded.size()," instances ",city.railway.instances)
        quit(0 if city.railway.instances>0 else 2)
        return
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
