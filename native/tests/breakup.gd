# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const FLIGHT=preload("res://flight_scene.gd")
var root_path:=ProjectSettings.globalize_path("res://../data")
var output:=ProjectSettings.globalize_path("res://../build/pictures/")
var sim:RefCounted
var scene:=FLIGHT.new()
var stage:=SubViewport.new()
var model:="F-20"
var msg:=""
var f:Dictionary
var fail:=false
var anchor:Transform3D
var frozen:=false

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()>0:model=args[0]
    DirAccess.make_dir_recursive_absolute(output)
    stage.size=Vector2i(1600,900)
    stage.own_world_3d=true
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(stage)
    stage.add_child(scene)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(root_path):quit(1);return
    call_deferred("run")

func check(value:bool,note:String)->void:
    if not value:
        push_error(note)
        fail=true

func sample(ticks:int,view:=true)->void:
    var setting:=-.28 if float(f.state.pitch)>-56. else 0.
    msg=sim.exchange(JSON.stringify({"op":"frame","steps":ticks,"axes":{"pitch":setting,"throttle":.89,"source":2}}))
    f=JSON.parse_string(msg)
    check(f.ok,"frame rejected")
    if not view:return
    if int(f.own.end)==6:f.shards=sim.fragments(0)
    scene.present(f,ticks/120.,msg)
    if int(f.own.end)==6:
        if not frozen:
            anchor=scene.camera.transform
            frozen=true
            check(f.shards.size()>1600,"empty instance stream")
            check(not scene.ownship.visible,"invisible parent not removed")
            print("Breakup at ",f.tick,"  work ",f.own.crush," kJ/kg  shards ",f.shards.size()/16,"  eye ",scene.camera.position)
        else:
            check(anchor.is_equal_approx(scene.camera.transform),"camera moved after impact")
            check(scene.camera.receiver_velocity==Vector3.ZERO,"observer followed debris")

func snap(label:String)->void:
    var name:=output+model+"-impact-"+label+".png"
    stage.get_texture().get_image().save_png(name)
    print("Captured ",label,"  AGL ",f.state.agl,"  tick ",f.tick)

func run()->void:
    var config:={"aircraft":model,"scenario":0,"runway":0,"assist":false,"weather":0,"hour":15.1,"fuel":.71}
    msg=sim.exchange(JSON.stringify({"op":"start","config":config}))
    f=JSON.parse_string(msg)
    if not scene.open(root_path,f,config,{"quality":2}):
        quit(1)
        return
    scene.switch(1)
    for i in 180:
        sample(12,i>134)
        if i>134:await RenderingServer.frame_post_draw
        if int(f.own.end)==6:break
    check(frozen,"no catastrophic impact")
    if frozen:
        scene.switch(4)
        var site:=scene.camera.accident_target
        scene.camera.pan(Vector2(220,130))
        scene.camera.zoom(-1.)
        scene.camera.inspect_site(scene.geo,f.state.agl)
        check(not anchor.is_equal_approx(scene.camera.transform),"inspection orbit ignored")
        check(scene.camera.accident_target.is_equal_approx(site),"inspection moved origin")
        scene.camera.recenter()
        for k in 173:
            sample(2 if k<48 else 5)
            await RenderingServer.frame_post_draw
            if k in [3,15,38,64,109,169]:snap("%03d"%k)
    scene.close()
    sim.close()
    await create_timer(.21,true,false,true).timeout
    quit(2 if fail else 0)
