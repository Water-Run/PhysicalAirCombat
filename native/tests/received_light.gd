# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## The light of a place on the ground must not depend on where the aircraft is.
## The camera stays above one place. Only the aircraft, whose height and clouds
## decide over sun and sky of the whole scene, climbs through the layer or flies
## past small clouds. No air lies between, and the exposure stays the same.
## With the aircraft at the ground in clear weather, both must agree. Under clouds every
## place in the picture has its own, kilometres from the aircraft. sky_faces.gd compares
## the two at one and the same place.
##   godot --path native -s res://tests/received_light.gd -- QUALITY LABEL [SITE] [--fault]
## "--fault" gives all surfaces the light at the aircraft and has to fail.
## Pictures go to build/pictures/received_light/LABEL.
## Latitude, longitude, height above the ground, course and pitch.
const VIEWS:={
    "town":[26.0790,119.2980,420.,20.,-38.],
    "field":[25.9235,119.6560,300.,31.,-32.],
    "coast":[25.9700,119.7000,900.,100.,-40.],
    "hills":[26.1120,119.4050,700.,95.,-45.],
    "bridge":[26.0440,119.3140,260.,150.,-35.],
}
const KINDS:=preload("res://weather_kinds.gd")
# Hour and day. The last is a clear night with a high full moon.
const SKIES:=[[12.,20813],[17.2,20813],[22.,20722]]
## Largest accepted ratio of the light of one part of the picture, less one.
const LIMIT:=.08
## The same against the light at the aircraft, at the ground in clear weather.
const GROUND:=.12
const ACROSS:=6
const DOWN:=4
var eye:=GEO.new()
var folder:String
var fault:=false
var plain:=false # light at the aircraft for all
var curve:=PackedFloat32Array()

func _show(frames:int)->void:
    for i in frames:
        air.sync(geo,0.,eye)
        air.environment.tonemap_exposure=.95 if air.day>.5 else 2.6
        air.environment.volumetric_fog_enabled=false
        air.parameters.extinction=0.
        if fault or plain:
            RenderingServer.global_shader_parameter_set("air_path",Vector4.ZERO)
        land.sync(geo,0.,air.parameters)
        port.sync(geo,air.parameters)
        city.sync(geo,air.parameters)
        await RenderingServer.frame_post_draw

## Linear light of each part of the picture.
func _parts()->PackedFloat64Array:
    var image:=scene.get_texture().get_image()
    image.convert(Image.FORMAT_RGB8)
    var raw:=image.get_data()
    var w:=image.get_width()
    var h:=image.get_height()
    var out:=PackedFloat64Array()
    for row in DOWN:
        for column in ACROSS:
            var sum:=0.
            var n:=0
            for y in range(row*h/DOWN,(row+1)*h/DOWN,3):
                for x in range(column*w/ACROSS,(column+1)*w/ACROSS,3):
                    var k:=(y*w+x)*3
                    sum+=.2126*curve[raw[k]]+.7152*curve[raw[k+1]]+.0722*curve[raw[k+2]]
                    n+=1
            out.append(sum/n)
    return out

func _line(site:String,kind:int,sky_:Array,layer:Dictionary,worst:float,where:Array,passed:bool)->String:
    return "%s %s %04.1f h  layer %.0f to %.0f m, cover %.2f  largest change %.1f%% %s  %s"%[site,KINDS.NAMES[kind],sky_[0],
        layer.base,layer.top,layer.cover,100.*worst,
        "" if where.is_empty() else "%.0f m away at %.0f m, part %d, %.4f to %.4f"%where,"ok" if passed else "ABOVE LIMIT"]

func run()->void:
    for i in 256:curve.append(Color(i/255.,0.,0.).srgb_to_linear().r)
    var cli:=OS.get_cmdline_user_args()
    fault="--fault" in cli
    folder=base+"received_light/"+(cli[1] if cli.size()>1 else "new")+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    # Earlier frames would still show in the first stop.
    scene.use_taa=false
    scene.size=Vector2i(1200,800)
    camera.fov=46.
    air.shell.visible=false
    air.clouds_enabled=true
    var good:=true
    for site:String in VIEWS:
        if cli.size()>2 and not cli[2].begins_with("--") and cli[2]!=site:continue
        var view:Array=VIEWS[site]
        var at:=[view[0],view[1],0.]
        at[2]=maxf(0.,land.provider.elevation(at[0],at[1]))+view[2]
        geo.set_origin(at)
        camera.position=Vector3.ZERO
        camera.rotation_degrees=Vector3(view[4],-view[3],0.)
        for kind in KINDS.NAMES.size():
            for sky_:Array in SKIES:
                air.setup({"weather":kind,"weatherSeed":20,"runway":0,"hour":sky_[0],"day":sky_[1],"wind_east":0.,"wind_north":0.})
                air.shell.visible=false
                air.environment.sky.process_mode=Sky.PROCESS_MODE_REALTIME
                eye.set_origin(at)
                await _show(70 if kind==0 and sky_==SKIES[0] else 12)
                # The sea of this weather is worked out behind the picture. Without
                # its foam the first stop would be darker than all others.
                land.settle_sea()
                await _show(4)
                var layer:Dictionary=air.local_column(at[1],at[0])
                var slab:float=layer.top-layer.base
                # Up through the layer, then level past the clouds.
                var stops:=[[0.,at[2]]]
                for part:float in [-.1,.1,.3,.5,.7,.9,1.05]:stops.append([0.,maxf(at[2],layer.base+slab*part)])
                stops.append([0.,maxf(8000.,layer.top+1500.)])
                stops.append([0.,14000.])
                for i in 6:stops.append([2000.*(i+1),maxf(at[2],layer.base*.6)])
                # Square to the sun, which the engine has in one place for all.
                var along:=Vector2(-air.sun_direction.z,air.sun_direction.x).normalized()
                var first:PackedFloat64Array
                var worst:=0.
                var where:=[]
                for stop:Array in stops:
                    eye.set_origin([at[0]-stop[0]*along.y/geo.north_scale,at[1]+stop[0]*along.x/geo.east_scale,stop[1]])
                    air.last_reflection=-99.
                    await _show(4)
                    var now:=_parts()
                    if first.is_empty():first=now
                    for k in now.size():
                        var change:=maxf(now[k],first[k])/maxf(.0015,minf(now[k],first[k]))-1.
                        if maxf(now[k],first[k])>.0015 and change>worst:
                            worst=change
                            where=[stop[0],stop[1],k,first[k],now[k]]
                    if stop==stops[0] or stop==stops[8]:
                        scene.get_texture().get_image().save_png(folder+"%s-%d-%02.0f-%s.png"%[site,kind,floorf(sky_[0]),"ground" if stop==stops[0] else "above"])
                if kind>0:
                    print(_line(site,kind,sky_,layer,worst,where,worst<=LIMIT))
                    good=good and worst<=LIMIT
                    continue
                # The dome of the game is filtered in another way, over several frames.
                air.environment.sky.process_mode=Sky.PROCESS_MODE_INCREMENTAL
                eye.set_origin([at[0],at[1],at[2]-view[2]+2.])
                air.last_reflection=-99.
                await _show(24)
                var here:=_parts()
                plain=true
                await _show(6)
                plain=false
                var engine:=_parts()
                var low:=0.
                var high:=0.
                for k in here.size():
                    if maxf(here[k],engine[k])<=.0015:continue
                    var change:=here[k]/maxf(.0015,engine[k])-1.
                    low=minf(low,change)
                    high=maxf(high,change)
                print("    at the ground: %+.1f%% to %+.1f%% of the light at the aircraft"%[100.*low,100.*high])
                var passed:=worst<=LIMIT and maxf(high,-low)<=GROUND
                good=good and passed
                print(_line(site,kind,sky_,layer,worst,where,passed))
    print("received light ","ok" if good else "FAILED")
    quit(0 if good else 1)
