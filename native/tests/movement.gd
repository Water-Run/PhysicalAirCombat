# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run after baking. Exercise every actuator registered by the native rig.
## In addition to numerical invariants retain the shaded poses for review:
## shader deformation cannot be inferred from node transforms alone.
const STUDIO=preload("res://bay.gd")
const RIG=preload("res://rig.gd")
var stage:=STUDIO.new()
var data:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/motion/")
var sim:RefCounted
var failed:=false
var model:String
var frames:=0
var motion:FileAccess
var kinds:Dictionary={}
var max_slip:=0.

func _initialize()->void:
    DirAccess.make_dir_recursive_absolute(folder)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(data):quit(2);return
    root.add_child(stage)
    stage.size=Vector2i(1040,650)
    call_deferred("run")

func check(ok:bool,what:String)->void:
    if ok:return
    if not failed:push_error(model+" "+what)
    failed=true

func sample(packet:Dictionary)->void:
    var rig:RIG=stage.rig
    rig.load_field(sim.skin_field(0))
    rig.pose(packet.own,packet.tick/120.,packet.state)
    frames+=1
    var transforms:Dictionary={}
    for action in rig.actuators:
        var n:Node3D=action.node
        kinds[action.label]=true
        var m:Transform3D=n.global_transform
        var a:=m.basis.x
        var b:=m.basis.y
        var c:=m.basis.z
        transforms[str(n.name).get_slice("_",0).substr(1).to_int()]=[a.x,a.y,a.z,b.x,b.y,b.z,c.x,c.y,c.z,m.origin.x,m.origin.y,m.origin.z]
        check(n.global_transform.is_finite(),"invalid pose "+str(action.label))
        if action.label=="rudder":
            var axis:Array=n.get_meta("bearing",[])
            check(axis.size()==3,"missing upper bearing")
            if axis.size()!=3:continue
            var end:=Vector3(axis[0],axis[1],axis[2])
            var slip:float=(n.transform*end).distance_to(action.base*end)
            max_slip=maxf(max_slip,slip)
            check(slip<.00015,"upper bearing slip")
        if action.label=="variable nozzle":
            check(n.transform.origin.distance_to(action.base.origin)<.0001 and n.scale.is_equal_approx(Vector3.ONE),"unseated nozzle")
        if action.label=="runway lens" and n.visible:
            check(packet.own.gear>.99,"exposed lamp before downlock")

    motion.store_line(JSON.stringify({"matrices":transforms,"gear":packet.own.gear,"nz":packet.state.nz,"frame":frames}))

func shot(tag:String,eye:Vector3,aim:Vector3)->void:
    stage.camera.set_perspective(35.,.016,170.)
    stage.camera.look_at_from_position(eye,aim)
    stage.repaint()
    for i in 3:await RenderingServer.frame_post_draw
    check(stage.get_texture().get_image().save_png(folder+model+"-"+tag+".png")==OK,"save "+tag)

func run()->void:
    stage.choose_backdrop(2)
    var models:=OS.get_cmdline_user_args()
    if models.is_empty():models=PackedStringArray(["F-20","MiG-29A","F-5A"])
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    for id in models:
        model=id
        kinds.clear()
        max_slip=0.
        frames=0
        motion=FileAccess.open(folder+model+".jsonl",FileAccess.WRITE)
        if not stage.inspect(sim,{"loadout":0},model,0,profiles[model],"plan"):quit(3);return
        var tail:=Vector3(0.,1.,4.6)
        var face:=Vector3(.8,-.18,-2.25)
        var yaw:=0.
        var range_:=Vector2(1.,1.)
        for k in 109:
            var commands:=[]
            if k==0:commands=[["gear",1.],["flaps",1.],["canopy",1.],["landing_lights",1.],["airbrake",1.]]
            if k==54:commands=[["gear",0.],["flaps",0.],["canopy",0.],["airbrake",0.]]
            var axes:={"yaw":1. if k<54 else -1.,"pitch":cos(k*.065),"roll":sin(k*.071)}
            var t:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","axes":axes,"buttons":commands,"steps":14})))
            check(t.get("ok",false),"stand rejected")
            for motor in t.own.motors:motor[1]=k/108.
            sample(t)
            yaw=maxf(yaw,absf(t.own.servos[0][4]))
            if k in [0,10,18,27,48,69,88,108]:
                await shot("gear-%03d"%k,Vector3(5.8,-6.2,-5.7),Vector3(0.,-.51,-1.5))
            if k in [0,43,103]:
                await shot("fin-%03d"%k,tail+Vector3(6.,.8,4.2),tail)
                await shot("exhaust-%03d"%k,Vector3(0.,.23,10.5),Vector3(0.,-.15,4.7))
            if k in [0,36,108]:await shot("inlet-%03d"%k,face+Vector3(2.36,-.55,-4.95),face)
        check(yaw>.045,"pedal test did not move the rudder")
        for label in ["rudder","stabilator","gear swing","wheel","flap","aileron","variable nozzle"]:
            check(kinds.has(label),"actuator missing "+label)
        for sign_ in [-1.,1.]:
            var f:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":{"aircraft":model,"scenario":0,"weather":0,"assist":false,"assistLevel":0}})))
            if not f.get("ok",false):
                check(model=="F-5A","cannot fly test case")
                break
            for k in 20:
                f=JSON.parse_string(sim.exchange(JSON.stringify({"op":"frame","steps":10,"axes":{"pitch":sign_*.85,"roll":.21,"yaw":.46,"throttle":.88}})))
                sample(f)
                range_.x=minf(range_.x,f.state.nz)
                range_.y=maxf(range_.y,f.state.nz)
                if k in [6,14]:
                    await shot(("pull" if sign_>0. else "push")+str(k),Vector3(8.,-4.,11.),Vector3.ZERO)
        motion.close()
        print(model," poses ",frames," joints ",kinds.keys()," rudder ",yaw," g ",range_," bearing slip m ",max_slip)
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
