# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## What the player sees between two pictures of an ordinary flight. The scene,
## camera and instruments receive the packets of the game at the cadence of a
## display. Points of the aircraft are projected to the screen, so that a
## shake of the camera, of the airframe and of a reading stay apart.
## Arguments: type, weather, assistance level, display rate. The table goes to
## build/pictures and is read by "tools/shake.py picture".
const FLIGHT=preload("res://flight_scene.gd")
const CASES:={
    "level":[],
    "pull":[[1.,{"pitch":.25}],[2.,{}]],
    "trim":[[1.,{},[["trim",.094]]],[3.,{},[["trim",.0]]]],
    "pedal":[[1.,{"yaw":.4}],[2.,{}]],
    "turn":[[1.,{"roll":.3}],[2.,{}],[3.,{"pitch":.12}]],
}
var sim:RefCounted
var data:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/")
var view:=SubViewport.new()

func _initialize()->void:
    DirAccess.make_dir_recursive_absolute(folder)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(data):quit(2);return
    view.size=Vector2i(1920,1080)
    view.own_world_3d=true
    view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(view)
    preload("res://tests/every_seat.gd").unlock()
    call_deferred("_run")

func _request(payload:Dictionary)->Dictionary:
    var f:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(payload)))
    if not f.get("ok",false):push_error(str(f.get("error","invalid packet")));quit(3)
    return f

func _run()->void:
    var args:=OS.get_cmdline_user_args()
    var model:=args[0] if args.size()>0 else "B737-800"
    var weather:=int(args[1]) if args.size()>1 else 0
    var law:=int(args[2]) if args.size()>2 else 2
    var rate:=float(args[3]) if args.size()>3 else 60.
    var heavy:=model in ["B737-800","B-52H","H-6N"]
    var out:=FileAccess.open(folder+"shake-%s-%d-%d.csv"%[model,weather,law],FileAccess.WRITE)
    var header:PackedStringArray=["case","view","t"]
    for n in ["nose_x","nose_y","left_x","left_y","right_x","right_y","tail_x","tail_y","world_x","world_y","eye_x","eye_y","eye_z",
            "fov","pitch","roll","ind_cas","ind_alt","ind_pitch","ind_roll","ind_vs","nz","elevator","incidence","flex_l","tail_flex","stab_root","stab_tip"]:header.append(n)
    out.store_csv_line(header)
    for shown in ["level","pull","trim","pedal","turn"]:
        for watch in [0,1,2,6]:
            var cfg:={"aircraft":model,"scenario":0,"weather":weather,"loadout":0,"assist":law>0,"assistLevel":law,"physicsHz":540,"fuel":.6,
                "airborne":{"height":8000. if heavy else 5000.,"speed":215. if heavy else 230.},"seed":72}
            var f:=_request({"op":"start","config":cfg})
            var scene:=FLIGHT.new()
            view.add_child(scene)
            if not scene.open(data,f,cfg,{"quality":0,"taa":false,"volume":0.,"view":watch,"head_motion":true}):quit(4);return
            scene.switch(watch)
            var events:Array=CASES[shown]
            var index:=0
            var axes:Dictionary={"pitch":0.,"roll":0.,"yaw":0.,"throttle":f.state.get("throttle",.6)}
            var hold:Dictionary=axes.duplicate()
            var due:=0.
            var tick:=0
            for i in int(14.*rate):
                due+=540./rate
                var steps:=int(due)
                due-=steps
                var buttons:Array=[]
                while index<events.size() and i/rate>=float(events[index][0]):
                    hold=axes.duplicate()
                    hold.merge(events[index][1],true)
                    if events[index].size()>2:buttons.append_array(events[index][2])
                    index+=1
                f=_request({"op":"frame","steps":steps,"axes":hold,"buttons":buttons})
                scene.present(f,steps/540.,"",false,1./rate)
                tick+=steps
                var rig:Node3D=scene.ownship
                var box:Array=rig.asset.get_meta("extent",[[-10,-2,-15],[10,3,15]])
                var row:PackedStringArray=[shown,str(watch),str(tick/540.)]
                var eye:Transform3D=scene.camera.global_transform
                var focal:=540./tan(deg_to_rad(scene.camera.fov*.5))
                var bend:float=f.own.flex[0][0]
                # Root rib and tip of the visible left tailplane, and how far
                # each stands from its unloaded place in the body frame.
                var stab:=[Vector3(0,box[1][1],box[1][2]),Vector3(0,box[1][1],box[1][2])]
                var rise:=[0.,0.]
                var rib:Array=rig.TAIL_PROFILES.root_rib(model)
                if not rib.is_empty():
                    var tail:Node3D=rig.parts[9]
                    for k in 2:
                        var at:=Vector3(-rib[0]-k*rib[2],rib[1],tail.position.z)
                        stab[k]=tail.transform*at
                        rise[k]=stab[k].y-at.y
                for point in [Vector3(0,0,box[0][2]),Vector3(box[0][0],bend,2.),Vector3(box[1][0],float(f.own.flex[1][0]),2.),stab[1]]:
                    var p:Vector3=eye.affine_inverse()*(rig.global_transform*point)
                    if p.z<-.05:row.append_array([str(p.x/-p.z*focal),str(p.y/-p.z*focal)])
                    else:row.append_array(["nan","nan"])
                var euler:=eye.basis.get_euler()
                row.append_array([str(euler.y*focal),str(euler.x*focal)])
                var local:Vector3=rig.global_transform.affine_inverse()*eye.origin
                row.append_array([str(local.x),str(local.y),str(local.z),str(scene.camera.fov)])
                var d:Dictionary=f.state.get("indicated",{})
                row.append_array([str(f.own.angles[1]),str(f.own.angles[0]),str(d.get("cas",0)),str(d.get("altitude",0)),str(d.get("pitch",0)),str(d.get("roll",0)),
                    str(d.get("climb",d.get("vs",0))),str(f.state.nz),str(f.own.servos[0][3]),str(f.own.get("tailIncidence",0)),str(bend),str(f.own.tailFlex)])
                row.append_array([str(rise[0]),str(rise[1])])
                out.store_csv_line(row)
                if i%60==0:await process_frame
            scene.close()
            view.remove_child(scene)
            scene.free()
            print(shown," ",watch)
    out.close()
    sim.close()
    quit(0)
