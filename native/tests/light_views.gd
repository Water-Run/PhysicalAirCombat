# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/land.gd"
## Light reflected from the ground on what stands above it. Each place gives
## a picture, GPU time and the light on three faces of a grey box. The label
## "before" uses the open sea below, which is the look without ground light.
##   godot --path native -s res://tests/light_views.gd -- 2 <label> [place ... | shore]
## Position, metres above the ground or sea, course, pitch, local hour.
const PLACES:={
    "noon":[26.0700,119.3130,260.,185.,-16.,12.05],
    "noon-sunlit":[26.0700,119.3130,260.,5.,-16.,12.05],
    "noon-forest":[25.9425,119.2610,180.,22.,-14.,12.05],
    "noon-fields":[23.5600,116.5500,160.,185.,-14.,12.05],
    "noon-shore":[25.9050,119.7250,120.,270.,-10.,12.05],
    "noon-runway":[25.9100,119.6500,90.,27.,-12.,12.05],
    "noon-peak":[23.4700,120.9570,260.,185.,-14.,12.05],
    "afternoon":[26.0700,119.3130,260.,238.,-16.,15.],
    "sunset":[26.0700,119.3130,260.,268.,-12.,17.75],
    "sea":[24.9000,119.9500,60.,238.,-6.,15.],
    "night":[26.0700,119.3130,260.,150.,-16.,22.],
}
var box:=MeshInstance3D.new()
var plain:=false

func step(at:Array,moment:float,probe:=false)->void:
    geo.set_origin(at)
    air.urban_glow=land.urban_light(geo)
    if not plain:air.ground_below=land.ground_below(geo)
    air.sync(geo,moment)
    if probe:
        # Linear, dimmed four times, so that eight bits resolve the light.
        air.environment.tonemap_mode=Environment.TONE_MAPPER_LINEAR
        air.environment.tonemap_exposure=.25
        air.environment.glow_enabled=false
    land.sync(geo,moment,air.parameters)
    port.sync(geo,air.parameters)
    city.sync(geo,air.parameters)
    await RenderingServer.frame_post_draw

func light(at:Array,moment:float,toward:Vector3)->Color:
    # Face of the box whose normal is `toward`, seen square on.
    box.position=Vector3.ZERO
    box.basis=Basis.looking_at(-toward if absf(toward.y)<.9 else Vector3.FORWARD,Vector3.UP)
    camera.position=toward*14.
    camera.basis=Basis.looking_at(-toward,Vector3.UP if absf(toward.y)<.9 else Vector3.FORWARD)
    camera.fov=20.
    for i in 14:await step(at,moment,true)
    var im:=scene.get_texture().get_image()
    var sum:=Color(0.,0.,0.)
    for y in range(-20,21,4):
        for x in range(-20,21,4):
            sum+=im.get_pixel(im.get_width()/2+x,im.get_height()/2+y).srgb_to_linear()
    return sum/121.*8.

func show_light(label:String,c:Color)->String:
    return "%s rgb %.3f %.3f %.3f Y %.3f b/r %.2f"%[label,c.r,c.g,c.b,.2126*c.r+.7152*c.g+.0722*c.b,c.b/maxf(1e-4,c.r)]

func shore(stamp:String)->void:
    # Inbound over the beach at 250 m/s and 120 m, with the box ahead. The
    # shade on the box must change without jumps.
    var from:=[25.905,119.725,120.]
    geo.set_origin(from)
    air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":15.,"wind_east":4.,"wind_north":-2.})
    var ok:=land.prepare_position(from)
    for _k in 900:
        if ok!=0:break
        await process_frame
        ok=land.prepare_position(from)
    if ok<=0:push_error("Pages missing");quit(3);return
    box.visible=true
    var last:=-1.
    var largest:=0.
    var first:=0.
    var row:=PackedStringArray()
    for i in 60*52:
        var t:=i/60.
        var at:=[from[0],from[1]-250.*t/100200.,120.]
        await step(at,t,true)
        var side:=Vector3(air.sun_direction.x,0.,air.sun_direction.z).normalized()
        box.position=Vector3.ZERO
        box.basis=Basis.looking_at(side,Vector3.UP)
        camera.position=-side*14.
        camera.basis=Basis.looking_at(side,Vector3.UP)
        camera.fov=20.
        if i<40 or i%3!=0:continue
        var im:=scene.get_texture().get_image()
        var c:=Color(0.,0.,0.)
        for y in range(-20,21,8):
            for x in range(-20,21,8):c+=im.get_pixel(im.get_width()/2+x,im.get_height()/2+y).srgb_to_linear()
        var level:=(.2126*c.r+.7152*c.g+.0722*c.b)/36.*8.
        if last>0.:largest=maxf(largest,absf(level/last-1.))
        else:first=level
        last=level
        if i%240==0:row.append("%.1fkm land %.2f Y %.3f b/r %.2f"%[250.*t/1000.,air.ground_below.a,level,c.b/c.r])
    print("%s shore first %.3f last %.3f largest change in 0.05 s %.2f%%"%[stamp,first,last,largest*100.])
    print("  ","\n   ".join(row))

func run()->void:
    var cli:=OS.get_cmdline_user_args()
    var stamp:String="light" if cli.size()<2 else cli[1]
    if not stamp.is_valid_filename():quit(2);return
    plain=stamp=="before"
    var cube:=BoxMesh.new()
    cube.size=Vector3.ONE*6.
    var grey:=StandardMaterial3D.new()
    grey.albedo_color=Color(.5,.5,.5).linear_to_srgb()
    grey.roughness=1.
    grey.metallic_specular=0.
    box.mesh=cube
    box.material_override=grey
    box.visible=false
    scene.add_child(box)
    var rid:=scene.get_viewport_rid()
    RenderingServer.viewport_set_measure_render_time(rid,true)
    var folder:=ProjectSettings.globalize_path("res://../build/pictures/light/")
    DirAccess.make_dir_recursive_absolute(folder)
    var mapper:=air.environment.tonemap_mode
    var glow:=air.environment.glow_enabled
    if cli.has("shore"):await shore(stamp);quit();return
    var names:Array=PLACES.keys() if cli.size()<3 else Array(cli.slice(2))
    for key in names:
        if not PLACES.has(key):push_error("Unknown place "+str(key));quit(2);return
        var v:Array=PLACES[key]
        var at:=[v[0],v[1],maxf(0.,land.provider.elevation(v[0],v[1]))+v[2]]
        geo.set_origin(at)
        air.setup({"weather":0,"weatherSeed":20,"day":20706,"hour":v[5],"wind_east":4.,"wind_north":-2.})
        var ok:=land.prepare_position(at)
        for _k in 900:
            if ok!=0:break
            await process_frame
            ok=land.prepare_position(at)
        if ok<=0:push_error("Pages missing at "+str(key));quit(3);return
        camera.position=Vector3.ZERO
        camera.rotation_degrees=Vector3(v[4],-v[3],0.)
        camera.fov=54.
        var gpu:=PackedFloat64Array()
        for i in 220:
            await step(at,i/60.)
            if i>=60:gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
        gpu.sort()
        if scene.get_texture().get_image().save_png(folder+"%s-%s.png"%[stamp,key])!=OK:quit(4);return
        var side:=Vector3(air.sun_direction.x,0.,air.sun_direction.z).normalized()
        if key=="night":side=Vector3(0.,0.,-1.)
        box.visible=true
        var shade:=await light(at,220./60.,-side)
        var bright:=await light(at,220./60.,side)
        var level:=await light(at,220./60.,Vector3.UP)
        box.visible=false
        air.environment.tonemap_mode=mapper
        air.environment.glow_enabled=glow
        print("%s %s land %.2f gpu ms p50 %.2f p95 %.2f sun %.1f deg | %s | %s | %s"%[stamp,key,air.ground_below.a,gpu[80],gpu[152],
            rad_to_deg(asin(air.sun_direction.y)),show_light("shade",shade),show_light("sunlit",bright),show_light("top",level)])
    quit()
