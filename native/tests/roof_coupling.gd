# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Test the real native render packet at the LOD transition. The optional
## viewport test compares the old roof style with the new shared drop.
const WALL=preload("res://shaders/building.gdshader")
var atlas=ClassDB.instantiate("FlightAtlas")
var count:=0
var worst:=0.
var failed:=false

func _initialize()->void:
    call_deferred("run")

func packet(h:float,finish:float,base:float,with_roof:=true)->PackedFloat32Array:
    var row:=PackedFloat32Array([0.,0.,base,23.,h,13.,.0,finish,.733,1.])
    return atlas.city_batch(row,with_roof,"test_rooftop",0,1,PackedInt32Array())

func sweep()->void:
    if packet(34.,0.,18.).size()!=20 or packet(42.,0.,18.,false).size()!=20:
        failed=true
    for code in [-1.,0.,1.,2.]:
        for height in [34.125,38.75,51.,68.3,87.5,151.]:
            for base in [2.35,94.3,711.]:
                var item:=packet(height,code,base)
                # Estimated works carry their own code, 2.25.
                var expected:=2.25 if code==2. else float(code)
                if item.size()!=40 or item[19]!=expected or item[39]>=-34.:
                    failed=true
                    return
                if item[37]<2.38 or item[37]>2.40 or item[17]!=-item[39]:
                    failed=true
                    return
                if item[3]!=item[23] or item[11]!=item[31]:
                    failed=true
                    return
                for radius in [6450.,12500.,22700.]:
                    for step in 101:
                        var d:=float(radius)*(.79+.21*step*.01)
                        var blend:=smoothstep(float(radius)*.79,radius,d)
                        var ceiling:float=item[7]+.5*item[5]-blend*(item[17]+8.)
                        var foot:float=item[27]-.5*item[25]-blend*(-item[39]+8.)
                        var err:=absf(foot-ceiling+.065)
                        if err>.0002:failed=true
                        worst=maxf(worst,err)
                        count+=1

func gaps(img:Image)->int:
    var empty:=0
    var widest:=0
    var reached:=false
    for y in range(img.get_height()):
        var p:=img.get_pixel(img.get_width()/2,y)
        if p.r>.55 and p.g<.24 and p.b>.55:
            if reached:empty+=1
        else:
            reached=true
            widest=maxi(widest,empty)
            empty=0
    return widest if reached else 999

func contrast()->void:
    var stage:=SubViewport.new()
    stage.size=Vector2i(640,480)
    stage.own_world_3d=true
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(stage)
    var camera:=Camera3D.new()
    camera.fov=48.
    camera.environment=Environment.new()
    camera.environment.background_mode=Environment.BG_COLOR
    camera.environment.background_color=Color(1.,0.,1.)
    camera.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    camera.environment.ambient_light_color=Color.WHITE
    camera.environment.ambient_light_energy=.9
    stage.add_child(camera)
    camera.current=true
    var material:=ShaderMaterial.new()
    material.shader=WALL
    material.set_shader_parameter("grain",ImageTexture.create_from_image(
        Image.create_empty(4,4,false,Image.FORMAT_RGBA8)))
    material.set_shader_parameter("extinction",0.)
    material.set_shader_parameter("fade_start",100.)
    material.set_shader_parameter("fade_end",150.)
    var surface:=MultiMesh.new()
    surface.transform_format=MultiMesh.TRANSFORM_3D
    surface.use_colors=true
    surface.use_custom_data=true
    surface.mesh=BoxMesh.new()
    surface.instance_count=2
    var instance:=MultiMeshInstance3D.new()
    instance.multimesh=surface
    instance.material_override=material
    stage.add_child(instance)
    var before:=0
    var after:=0
    for old in [true,false]:
        var row:=packet(68.3,1.,94.3)
        if old:row[39]=5.
        surface.buffer=row
        for t in [.0,.18,.25,.33,.42]:
            var distance:=100.+50.*float(t)
            var drop:=smoothstep(100.,150.,distance)*(row[17]+8.)
            camera.position=Vector3(0.,94.3+68.3-drop-6.,distance)
            for _frame in 5:await RenderingServer.frame_post_draw
            var image:=stage.get_texture().get_image()
            var gap:=gaps(image)
            if old:before=maxi(before,gap)
            else:after=maxi(after,gap)
            if t==.33 and "save" in OS.get_cmdline_user_args():
                var stem:="old" if old else "coupled"
                image.save_png(ProjectSettings.globalize_path("res://../build/pictures/roof-"+stem+".png"))
    print("Visible gap in pixels before ",before," after ",after)
    if before<4 or after>1:failed=true
    stage.free()

func run()->void:
    if atlas==null:quit(2);return
    sweep()
    if not failed and "render" in OS.get_cmdline_user_args():
        await contrast()
    print("Roof transition samples ",count," worst contact delta ",worst," failed ",failed)
    quit(1 if failed else 0)
