# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Light of the sky on a matt sphere on the way down through a layer of cloud,
## in every kind of weather, by day, at dusk and by the moon. Neither the sun nor
## fog takes part. Two stops are one hundredth of the layer apart.
## "climb" then goes up through the top at 100 m/s and 60 frames a second, with
## the sky refreshed as in the game, and "views" keeps pictures with the clouds.
## "origin" compares the light of one place when the origin of the scene lies in
## it and when it lies 360 m away, as it may in the game.
##   godot --path native -s res://tests/cloud_top_light.gd -- [LABEL] [climb] [views] [origin]
## Pictures go to build/pictures/cloud_top/LABEL.
const ATM=preload("res://atmosphere.gd")
const GEO=preload("res://geo.gd")
const KINDS=preload("res://weather_kinds.gd")
## Largest accepted change of one side as a part of the light on the whole
## sphere: between two stops, and in one frame of the climb.
const STOP_LIMIT:=.1
const FRAME_LIMIT:=.06
const ORIGIN_LIMIT:=.01
# Hour and day. The last is a clear night with a high full moon.
const SKIES:=[[10.5,20813],[17.2,20813],[22.,20722]]
var scene:=SubViewport.new()
var air:=ATM.new()
var geo:=GEO.new()
var eye:=GEO.new()
var camera:=Camera3D.new()
var ball:=MeshInstance3D.new()
var folder:=ProjectSettings.globalize_path("res://../build/pictures/cloud_top/")
var curve:=PackedFloat32Array()

func _initialize()->void:
    scene.size=Vector2i(160,160)
    scene.own_world_3d=true
    scene.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(scene)
    scene.add_child(air)
    scene.add_child(camera)
    scene.add_child(ball)
    var round_:=SphereMesh.new()
    round_.radius=5.
    round_.height=10.
    ball.mesh=round_
    var paint:=StandardMaterial3D.new()
    paint.albedo_color=Color(.72,.72,.72)
    paint.roughness=1.
    paint.metallic_specular=0.
    ball.material_override=paint
    camera.far=200000.
    camera.current=true
    for i in 256:curve.append(Color(i/255.,0.,0.).srgb_to_linear().r)
    if not air.open(ProjectSettings.globalize_path("res://../data"),2):
        quit(1)
        return
    # Wooded land, as terrain.gd reports it.
    air.ground_below=Color(.045,.062,.034,1.)
    call_deferred("run")

func _place(at:Array)->void:
    eye.set_origin(at)
    geo.anchor_cell(at)
    camera.position=geo.local(at,false)
    ball.position=camera.position+camera.basis*Vector3(0.,0.,-40.)

func _draw(seconds:float,frames:int,alone:bool)->void:
    for i in frames:
        air.sync(geo,seconds,eye)
        if alone:
            air.sun.light_energy=0.
            air.environment.volumetric_fog_density=0.
        await RenderingServer.frame_post_draw

## Linear light of the upper, the lower and the whole of the sphere.
func _light()->Vector3:
    var image:=scene.get_texture().get_image()
    image.convert(Image.FORMAT_RGB8)
    var raw:=image.get_data()
    var w:=image.get_width()
    var sums:=PackedFloat64Array([0.,0.,0.])
    var reach:=int(w*.30)
    for part in 3:
        var n:=0
        var centre:int=w/2+[-reach/2,reach/2,0][part]
        var half:int=reach/4 if part<2 else reach/2
        for y in range(centre-half,centre+half):
            for x in range(w/2-reach/2,w/2+reach/2):
                var k:=(y*w+x)*3
                sums[part]+=.2126*curve[raw[k]]+.7152*curve[raw[k+1]]+.0722*curve[raw[k+2]]
                n+=1
        sums[part]/=n
    return Vector3(sums[0],sums[1],sums[2])

static func _step(a:Vector3,b:Vector3)->float:
    var worst:=0.
    for k in 3:worst=maxf(worst,absf(a[k]-b[k])/maxf(.0004,maxf(a.z,b.z)))
    return worst

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    folder+=(cli[0] if cli.size() else "new")+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    var good:=true
    for kind in range(1,KINDS.NAMES.size()):
        for sky_:Array in SKIES:
            air.setup({"weather":kind,"weatherSeed":20,"runway":0,"hour":sky_[0],"day":sky_[1],"wind_east":0.,"wind_north":0.})
            # The thickest cover near the field.
            var spot:=[26.,119.36]
            var most:=-1.
            for i in 21:
                for j in 21:
                    var column:Dictionary=air.local_column(119.+.04*j,25.6+.04*i)
                    if column.cover>most and column.top-column.base>250.:
                        most=column.cover
                        spot=[25.6+.04*i,119.+.04*j]
            var layer:Dictionary=air.local_column(spot[1],spot[0])
            var slab:float=layer.top-layer.base
            camera.rotation=Vector3.ZERO
            camera.fov=22.
            scene.size=Vector2i(160,160)
            air.shell.visible=false
            # Every stop has to have its own sky at once.
            air.environment.sky.process_mode=Sky.PROCESS_MODE_REALTIME
            var past:=Vector3.ZERO
            var worst:=0.
            var where:=0.
            var ends:=[Vector3.ZERO,Vector3.ZERO]
            for n in range(0,131):
                var height:float=layer.top+slab*(.1-.01*n)
                if height<60.:break
                _place(spot+[height])
                air.last_reflection=-99.
                await _draw(0.,8 if n==0 else 3,true)
                var now:=_light()
                if n==0:ends[0]=now
                ends[1]=now
                if n>0 and _step(past,now)>worst:
                    worst=_step(past,now)
                    where=height
                past=now
            good=good and worst<=STOP_LIMIT
            print("%s %04.1f h  cover %.2f, layer %.0f to %.0f m  light %.4f to %.4f, largest step %.1f%% at %.0f m  %s"%[
                KINDS.NAMES[kind],sky_[0],most,layer.base,layer.top,ends[0].z,ends[1].z,100.*worst,where,"ok" if worst<=STOP_LIMIT else "ABOVE LIMIT"])
            air.environment.sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
            if "origin" in cli:
                air.environment.sky.process_mode=Sky.PROCESS_MODE_REALTIME
                worst=0.
                var place:=[]
                for n in 24:
                    # Below, in and above the layer, 3 km apart.
                    var at:=[spot[0]+.027*(n%5-2),spot[1]+.03*(n/5-2),maxf(60.,layer.base+slab*[-.1,.3,.7][n%3])]
                    var pair:Array[Vector3]=[]
                    for shift:float in [0.,360.]:
                        _place(at)
                        if shift==0.:geo.set_origin(at)
                        else:geo.set_origin([at[0]+shift*.7071/geo.north_scale,at[1]+shift*.7071/geo.east_scale,at[2]])
                        camera.position=geo.local(at,false)
                        ball.position=camera.position+camera.basis*Vector3(0.,0.,-40.)
                        air.last_reflection=-99.
                        await _draw(0.,4,true)
                        pair.append(_light())
                    if _step(pair[0],pair[1])>worst:
                        worst=_step(pair[0],pair[1])
                        place=at
                good=good and worst<=ORIGIN_LIMIT
                print("    origin 360 m away: largest change %.1f%% at %s  %s"%[100.*worst,place,"ok" if worst<=ORIGIN_LIMIT else "ABOVE LIMIT"])
                air.environment.sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
            if "climb" in cli:
                air.last_reflection=-99.
                var start:float=layer.top-.35*slab
                _place(spot+[start])
                await _draw(0.,40,true)
                past=_light()
                worst=0.
                var frames:=int(.5*slab/100.*60.)
                var times:=PackedFloat64Array()
                for n in frames:
                    var began:=Time.get_ticks_usec()
                    _place(spot+[start+n*100./60.])
                    await _draw(n/60.,1,true)
                    times.append((Time.get_ticks_usec()-began)/1000.)
                    var now:=_light()
                    if _step(past,now)>worst:
                        worst=_step(past,now)
                        where=start+n*100./60.
                    past=now
                good=good and worst<=FRAME_LIMIT
                times.sort()
                print("    climb at 100 m/s: largest change in one frame %.1f%% at %.0f m  %s, frame %.2f ms, 95 %% below %.2f"%[
                    100.*worst,where,"ok" if worst<=FRAME_LIMIT else "ABOVE LIMIT",times[times.size()/2],times[int(times.size()*.95)]])
            if "views" in cli:
                air.shell.visible=true
                scene.size=Vector2i(960,540)
                camera.fov=58.
                for part:float in [1.06,.97,.9,.5,-.08]:
                    var height:float=maxf(80.,layer.base+slab*part)
                    _place(spot+[height])
                    ball.position=camera.position+Vector3(0.,-2.,-22.)
                    air.last_reflection=-99.
                    for i in 40:await _draw(i/60.,1,false)
                    scene.get_texture().get_image().save_png(folder+"%d-%02.0f-%03.0f.png"%[kind,sky_[0],100.*part+10.])
    print("cloud top light ","ok" if good else "FAILED")
    quit(0 if good else 1)
