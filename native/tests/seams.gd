# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const STUDIO=preload("res://bay.gd")
var stage:=STUDIO.new()
var sim:RefCounted
var data:=ProjectSettings.globalize_path("res://../data")
var output:=ProjectSettings.globalize_path("res://../build/pictures/")
var frame:Dictionary
var model:="MiG-29A"

func _initialize()->void:
    DirAccess.make_dir_recursive_absolute(output)
    root.add_child(stage)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(data):quit(1);return
    call_deferred("run")

func snap(label:String,from:Vector3,at:Vector3)->void:
    stage.camera.set_perspective(31.,.03,450.)
    stage.camera.look_at_from_position(from,at,Vector3.UP)
    stage.platform.hide()
    stage.repaint()
    for j in 4:await RenderingServer.frame_post_draw
    stage.get_texture().get_image().save_png(output+model+"-edge-"+label+".png")

func run()->void:
    var keys:=OS.get_cmdline_user_args()
    if keys.size():model=keys[0]
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    stage.resize_for(Vector2(1456.,876.))
    if not stage.inspect(sim,{"loadout":3},model,0,profiles[model],"plan"):quit(1);return
    for item in stage.rig.wing_surfaces[1]:
        var n:MeshInstance3D=item[0]
        var mat:ShaderMaterial=n.get_surface_override_material(0)
        var rest:Projection=mat.get_shader_parameter("reference")
        if (Vector3(rest.w.x,rest.w.y,rest.w.z)-n.global_position).length()>.0001:
            push_error("Wrong surface origin for "+n.name)
            quit(2)
            return
        print(n.name," carrier ",item[1]," rest ",mat.get_shader_parameter("reference")," local frame ",n.global_transform,
            " spar ",mat.get_shader_parameter("spar")," hinge ",mat.get_shader_parameter("hinge_u")," profile ",mat.get_shader_parameter("ribs"))
    var from:=Vector3(8.3,-2.2,-2.51)
    var center:=Vector3(3.57,0.,.42)
    await snap("park",from,center)
    for j in 160:
        stage.tick(1./60.,{"roll":-.2,"pitch":.3},[["flaps",1.]] if j==0 else [],Vector2.ZERO,0.)
    print("stand servos ",stage.frame.own.servos)
    await snap("idle",from,center)
    var runway=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":{"aircraft":model,"scenario":2,"weather":0}})))
    for i in 8:
        runway=JSON.parse_string(sim.exchange(JSON.stringify({"op":"frame","steps":90,"axes":{"throttle":1.},"buttons":[["parking",0]]})))
    stage.rig.pose(runway.own,runway.tick/120.)
    print("RUNWAY  wheel load ",runway.state.wow,"  gear ",runway.own.gear," flap ",runway.own.surfaces[4]," broken ",runway.state.broken)
    await snap("rotation",Vector3(-23.,3.,12.1),Vector3(0.,0.,-1.1))
    var result=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":{"aircraft":model,"weather":0}})))
    for t in 17:
        result=JSON.parse_string(sim.exchange(JSON.stringify({"op":"frame","steps":12,"axes":{"pitch":.8,"roll":.22,"throttle":.85}})))
    print("HIGH G ",result.state.nz," AoA ",result.state.alpha," links ",result.state.broken," servos ",result.own.servos," bend ",result.own.flex," rails ",result.own.rails[1])
    stage.rig.pose(result.own,result.tick/120.)
    await snap("pull",from,center)
    await snap("g",Vector3(11.2,-2.13,7.6),Vector3(3.,0.,.65))
    await snap("top",Vector3(6.65,7.8,-3.2),Vector3(3.,0.,.5))
    stage.queue_free()
    sim.close()
    await process_frame
    quit()
