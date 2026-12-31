# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise actual moving flight geometry, camera and native sound input.
const SCENE=preload("res://flight_scene.gd")
var data:=ProjectSettings.globalize_path("res://../data")
var output:=ProjectSettings.globalize_path("res://../build/pictures/")
var runtime:RefCounted
var stage:SubViewport
var active:=SCENE.new()
var failed:=false

func _initialize()->void:
    DirAccess.make_dir_recursive_absolute(output)
    runtime=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(data):quit(1);return
    stage=SubViewport.new()
    stage.size=Vector2i(1280,720)
    stage.own_world_3d=true
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(stage)
    stage.add_child(active)
    call_deferred("_test")

func _run(key:String,velocity:float,rh:float,view:int)->Dictionary:
    var config:={"aircraft":"F-20","scenario":0,"runway":0,"loadout":3,"weather":0,
        "assist":false,"assistLevel":0,"hour":14.5,"humidity":rh,"physicsHz":360,
        "sandbox":1,"testHeight":1100.,"testSpeed":velocity,"testSink":0.,
        "testPitch":6. if view==2 else 1.}
    var packet:String=runtime.exchange(JSON.stringify({"op":"start","config":config}))
    var frame:Dictionary=JSON.parse_string(packet)
    if not frame.ok:push_error("start failed");quit(1);return {}
    if not active.setup_ok:
        if not active.open(data,frame,config,{"quality":1}):quit(2);return {}
        active.physical=runtime
    active.reset_camera()
    active.sound.reset()
    active.switch(view)
    if view==2:active.camera.pan(Vector2(285.,-62.))
    var first:=-1.
    var wet:=0
    var closest:=INF
    var actual:=0.
    var c:=0.
    var distance:=0.
    var count:=0
    var previous:=0
    var path:=[]
    for i in (60 if view==2 else 236):
        packet=runtime.exchange(JSON.stringify({"op":"frame","steps":6,"axes":{"pitch":0.,"throttle":.92,"source":2}}))
        frame=JSON.parse_string(packet)
        active.present(frame,1./60.,packet)
        var eye:Vector3=active.camera.position-active.ownship.position
        path.append(frame.own.position)
        if i==0:distance=eye.length()
        if eye.length()<closest:
            closest=eye.length()
            actual=frame.state.tas
            c=frame.state.soundMps
        var status:Dictionary=active.sound.mixer.metrics()
        count+=maxi(0,int(status.booms)-previous)
        previous=int(status.booms)
        if count>0 and first<0.:first=frame.tick/360.
        wet=maxi(wet,frame.state.vapor.size())
        await RenderingServer.frame_post_draw
        if i==44 and view==2 or i==184 and view==3:
            stage.get_texture().get_image().save_png(output+"air-"+key+".png")
    print("PASSAGE ",key," sound speed ",c," speed ",actual," first ",first," s  booms ",count,
        " start m ",distance," closest m ",closest," humidity ",frame.state.humidity," wet strips ",wet)
    return {"paths":path,"wet":wet,"booms":count}

# Extinction of the transonic cloud as drawn [1/m].
func _cloud()->float:
    return float(active.fx.mist_mat.get_shader_parameter("extinction")) if active.fx.mist.visible else 0.

func _test()->void:
    var dry:=await _run("dry",177.,12.,2)
    var wet:=await _run("wet",177.,99.,2)
    await _run("mach-dry",352.,6.,2)
    var dry_water:=float(_cloud())
    await _run("mach-wet",352.,98.,2)
    var wet_water:=float(_cloud())
    print("Expansion water dry/wet ",dry_water," / ",wet_water)
    if dry_water>.001 or wet_water<=.01:
        push_error("pressure front humidity response");failed=true
    var quiet:=await _run("sub",212.,58.,3)
    var fast:=await _run("fast",425.,58.,3)
    if dry.paths!=wet.paths or dry.wet!=0 or wet.wet<=0:
        push_error("moisture comparison");failed=true
    if quiet.booms!=0 or fast.booms!=1:
        push_error("flyby shock comparison");failed=true
    active.close()
    runtime.close()
    await create_timer(.3,true,false,true).timeout
    quit(2 if failed else 0)
