# SPDX-License-Identifier: GPL-3.0-or-later
# Aircraft studio. Use a real rendering device and a dedicated offscreen
# viewport, independent of the primary monitor's resolution or window state.
extends SceneTree

var stage: SubViewport
var camera: Camera3D
var light: DirectionalLight3D
var subject: Node3D
var base: String
var models: PackedStringArray
var studio: WorldEnvironment
const RIG = preload("res://rig.gd")
var simulator: RefCounted

func _initialize() -> void:
    base=ProjectSettings.globalize_path("res://../build/pictures/")
    DirAccess.make_dir_recursive_absolute(base)
    print("Device ",RenderingServer.get_current_rendering_method(),"  ",RenderingServer.get_video_adapter_name())
    models=OS.get_cmdline_user_args()
    if models.is_empty():
        models=PackedStringArray(["F-20","MiG-29A","F-5A"])
    stage=SubViewport.new()
    stage.size=Vector2i(1520,924)
    stage.own_world_3d=true
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    stage.msaa_3d=Viewport.MSAA_4X
    stage.screen_space_aa=Viewport.SCREEN_SPACE_AA_FXAA
    root.add_child(stage)
    var env:=Environment.new()
    env.background_mode=Environment.BG_SKY
    env.sky=Sky.new()
    var sky:=ProceduralSkyMaterial.new()
    sky.sky_top_color=Color("4288c8")
    sky.sky_horizon_color=Color("d5e1e7")
    sky.ground_horizon_color=Color("abbec9")
    sky.ground_bottom_color=Color("637383")
    env.sky.sky_material=sky
    env.ambient_light_source=Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_energy=1.1
    env.tonemap_mode=Environment.TONE_MAPPER_ACES
    env.tonemap_exposure=.865
    env.ssao_enabled=true
    env.ssao_radius=.55
    env.ssao_intensity=1.36
    env.ssao_detail=1.11
    studio=WorldEnvironment.new()
    studio.environment=env
    stage.add_child(studio)
    light=DirectionalLight3D.new()
    light.light_energy=1.47
    light.light_color=Color("fff2d9")
    light.shadow_enabled=true
    light.directional_shadow_max_distance=40.
    light.shadow_bias=.012
    light.shadow_normal_bias=1.2
    light.rotation_degrees=Vector3(-43,-141,8)
    stage.add_child(light)
    var bounce := DirectionalLight3D.new()
    bounce.rotation_degrees=Vector3(-9,38,0)
    bounce.light_energy=.411
    bounce.light_color=Color("fff0dd")
    stage.add_child(bounce)
    camera=Camera3D.new()
    camera.near=.021
    camera.far=160.
    stage.add_child(camera)
    camera.current=true
    call_deferred("shoot")

func snap(name_: String,eye: Vector3,aim: Vector3,fov:=37.,span:=0.) -> void:
    if span>0.:
        camera.set_orthogonal(span,.021,160.)
    else:
        camera.set_perspective(fov,.021,160.)
    camera.look_at_from_position(eye,aim,Vector3.FORWARD if absf((aim-eye).normalized().y)>.98 else Vector3.UP)
    for i in range(6):
        await RenderingServer.frame_post_draw
    var frame:=stage.get_texture().get_image()
    if frame.save_png(base+name_+".png")!=OK:
        push_error("Cannot save "+name_)
    print("View ",name_)

func shoot() -> void:
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):
        push_error("Cannot load flight model")
        quit(1)
        return
    for id in models:
        var model:=id.trim_suffix(".pit")
        var interior:=id.ends_with(".pit")
        var pilot:=model not in ["F-5E","F-5A","J-12","B737-800"]
        var rig:=RIG.new()
        stage.add_child(rig)
        rig.open(model,interior)
        subject=rig
        if pilot:
            simulator.exchange(JSON.stringify({"op":"start","config":{"aircraft":model,"scenario":0,"weather":0}}))
            var sample:Dictionary=JSON.parse_string(simulator.exchange('{"op":"frame","steps":235}'))
            if interior:
                rig.inside(true)
                rig.position=-rig.eye
                rig.asset.visible=false
            rig.pose(sample.own,sample.state.time,sample.state)
        elif model in ["F-5A","J-12","B737-800"]:
            var cfg:={"op":"stand","config":{"aircraft":model,"scenario":0,"loadout":0},"steps":1}
            var aircraft:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(cfg)))
            if not aircraft.get("ok",false) or (model=="F-5A" and int(aircraft.own.mounts[2][0])!=10):
                push_error("Cannot pose static aircraft "+model)
                quit(2)
                return
            rig.pose(aircraft.own,0.,aircraft.state)
        if interior:
            light.directional_shadow_max_distance=3.
            light.rotation_degrees=Vector3(-61,-21,0)
            await snap(id+"-eye",Vector3.ZERO,Vector3(0,-.149,-1.),58.)
            await snap(id+"-panel",Vector3(0,-.071,-.062),Vector3(0,-.404,-.655),48.)
            for side in [-1,1]:
                await snap(id+"-console-"+("L" if side<0 else "R"),Vector3(0,.007,.08),Vector3(side*.351,-.596,-.177),67.)
            await snap(id+"-pedals",Vector3(0,-.062,.09),Vector3(0,-.687,-.328),69.)
        else:
            var mig:=id=="MiG-29A"
            var center:=Vector3(0,0,-2.01 if mig else -1.15)
            var height:=12.25 if mig else 9.44
            light.directional_shadow_max_distance=40.
            light.rotation_degrees=Vector3(-43,-123,6)
            if mig:
                await snap(id+"-tailpipes",Vector3(.0,-.554,9.71),Vector3(0,-.446,4.9),24.)
                await snap(id+"-pylons",Vector3(-5.556,-2.129,-2.81),Vector3(-3.83,-.456,.794),38.)
                await snap(id+"-rails",Vector3(-3.708,-5.71,1.06),Vector3(-3.708,-.45,1.06),37.,4.762)
                rig.inspect(5)
                await snap(id+"-members",center+Vector3(-13.4,5.38,-12.)*1.24,center,32.)
                rig.inspect(0)
            await snap(id+"-three",center+Vector3(-13.4,5.38,-12.)*(1.24 if mig else 1.0),center,32.)
            await snap(id+"-side",center+Vector3(-21,0,0),center,34.,height)
            await snap(id+"-top",center+Vector3(0,23,0),center,34.,height*1.59)
            await snap(id+"-front",center+Vector3(0,0,-21.),center,34.,height*.64)
        subject.free()
    simulator.close()
    quit()
