# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Frames of a ditching for the project page. Run with a window, never headless:
##   godot --path native -s res://tests/ditching_clip.gd -- OUT AIRCRAFT LIVERY SPEED SINK PITCH SECONDS [HEIGHT]
## It writes numbered pictures and readings.csv. tools/clip.py joins them.
const SCENE=preload("res://flight_scene.gd")
const RATE:=540
const STEPS:=36 # 15 pictures a second

var runtime:RefCounted
var stage:SubViewport
var active:=SCENE.new()

func _initialize()->void:
    runtime=ClassDB.instantiate("FlightRuntime")
    var data:=ProjectSettings.globalize_path("res://../data")
    if runtime==null or not runtime.open(data):quit(1);return
    stage=SubViewport.new()
    stage.size=Vector2i(1000,562)
    stage.own_world_3d=true
    stage.msaa_3d=Viewport.MSAA_4X
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(stage)
    stage.add_child(active)
    call_deferred("_record",data)

func _record(data:String)->void:
    var args:=OS.get_cmdline_user_args()
    var folder:=args[0]
    DirAccess.make_dir_recursive_absolute(folder)
    var config:={"aircraft":args[1],"livery":int(args[2]),"scenario":0,"runway":0,"loadout":3,"weather":0,
        "assist":false,"assistLevel":0,"hour":15.5,"physicsHz":RATE,"fuel":.35,
        "sandbox":1,"testSea":true,"testHeight":float(args[7]) if args.size()>7 else 5.,"testSpeed":float(args[3]),"testSink":float(args[4]),
        "testPitch":float(args[5]),"testFlaps":1.,"testPower":0.,"testGear":false}
    var packet:String=runtime.exchange(JSON.stringify({"op":"start","config":config}))
    var frame:Dictionary=JSON.parse_string(packet)
    if not frame.get("ok",false):push_error("start failed "+packet.left(300));quit(1);return
    if not active.open(data,frame,config,{"quality":2}):quit(2);return
    active.physical=runtime
    active.reset_camera()
    active.switch(2)
    var table:=FileAccess.open(folder.path_join("readings.csv"),FileAccess.WRITE)
    table.store_line("frame,seconds,tas_mps,pitch_deg,bank_deg,peak_pa,flooded_l,integrity,end")
    # Let terrain, sea and textures arrive before the first picture.
    for i in 90:
        active.present(frame,0.,packet)
        _look(frame)
        await RenderingServer.frame_post_draw
    var held:=float(args[5])
    var trim:=.4
    for k in int(float(args[6])*RATE/STEPS)+1:
        if k>0:
            # The pilot holds the attitude with the elevator.
            var off:=held-float(frame.state.get("pitch",held))
            trim=clampf(trim+off*.3*STEPS/RATE,-1.,1.)
            var stick:=clampf(trim+off*.2,-1.,1.)
            packet=runtime.exchange(JSON.stringify({"op":"frame","steps":STEPS,
                "axes":{"pitch":stick,"roll":0.,"yaw":0.,"throttle":0.,"source":2}}))
            frame=JSON.parse_string(packet)
            active.present(frame,float(STEPS)/RATE,packet)
        _look(frame)
        await RenderingServer.frame_post_draw
        stage.get_texture().get_image().save_png(folder.path_join("%04d.png"%k))
        var s:Dictionary=frame.state
        table.store_line("%d,%.3f,%.2f,%.2f,%.2f,%.0f,%.1f,%.4f,%s"%[k,float(k*STEPS)/RATE,s.get("tas",0.),
            s.get("pitch",0.),s.get("roll",0.),frame.own.get("waterPeakPa",0.),s.get("floodedLitres",0.),
            s.get("integrity",0.),str(frame.own.get("end",0))])
    table.close()
    active.close()
    runtime.close()
    await create_timer(.3,true,false,true).timeout
    quit(0)

# Abeam and a little ahead, level with the aircraft's own track.
func _look(frame:Dictionary)->void:
    var v:=Vector3(frame.own.velocity[0],0.,frame.own.velocity[2])
    if v.length()>3. or not has_meta("way"):set_meta("way",v.normalized())
    var way:Vector3=get_meta("way")
    var at:Vector3=active.ownship.position
    var eye:=at-way.cross(Vector3.UP)*46.+way*14.+Vector3.UP*13.
    active.camera.look_at_from_position(eye,at+Vector3.UP*.5)
