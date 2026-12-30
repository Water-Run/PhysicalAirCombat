# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/firebird_tape.gd"
## A new camera or a seek may load the free assembly before ever seeing
## the connected gear. Compare that path against continuous playback.
const FX=preload("res://effects.gd")
var subject:="J-8I"
var effects:=FX.new()
var live:Node3D

func sample(frame:Dictionary,field:PackedFloat32Array,continuous:=false)->Array:
    rig.restore_structure()
    rig.load_field(field)
    rig.pose(frame.own,frame.state.time,frame.state)
    var result:=[]
    for part in frame.debris:
        if int(part.part)!=14:continue
        var group:=live if continuous and live!=null else effects._part(part,{0:rig})
        if continuous:live=group
        effects._update_piece(group,part)
        for node in group.find_children("*","Node3D",true,false):
            var tag:String=node.get_meta("label","")
            if tag in ["gear swing","oleo","hinged door","wheel","inner leaf","forward leaf"]:
                result.append([tag,node.transform])
        if continuous:continue
        # The test creates and destroys an assembly synchronously within a
        # single draw frame. Keep its private material resources through
        # instance teardown, just as the renderer does on a regular frame.
        var materials:=[]
        for mesh in group.find_children("*","MeshInstance3D",true,false):
            if mesh.mesh:
                for n in mesh.mesh.get_surface_count():materials.append(mesh.get_active_material(n))
        effects.remove_child(group)
        group.free()
    return result

func check_case(mode:String)->void:
    var rolling:=mode=="rolling"
    var cfg:={"aircraft":subject,"scenario":0,"weather":0,"loadout":3,"sandbox":1,
        "testHeight":.2 if rolling else 1500.,"testSpeed":72. if rolling else 140.,
        "testSink":.65 if rolling else 0.,"testPitch":2.,"testGear":mode=="down",
        "testTouchdown":rolling,"physicsHz":540 if rolling else 120,"assist":false,"assistLevel":0}
    if not require(tape.begin(cfg,"offline-check",false,"user://gear-validation","",cfg.physicsHz),tape.error):return
    var animation:=[]
    var initial:=[]
    var last:={}
    var gates=2 if mode in ["moving","rolling"] else 1
    for k in gates+8:
        if k==gates:
            var fault:={"op":"fault","part":14,"severity":2.}
            var event:=request(fault)
            tape.accepted_input(fault,int(event.tick))
        var msg:Dictionary={"op":"start","config":cfg} if k==0 else {"op":"frame","steps":1}
        if k==1 and gates==2:
            msg.steps=176 if rolling else 160
            if not rolling:msg.buttons=[["gear",1]]
        var encoded:String=sim.exchange(JSON.stringify(msg,"",false,true))
        var f:Dictionary=JSON.parse_string(encoded)
        if not require(f.get("ok",false),str(f.get("error","frame"))):return
        tape.capture(f,encoded,sim,msg)
        var pose:=sample(f,sim.skin_field(0),true)
        if k<gates:continue
        if pose.is_empty():continue
        var link:Dictionary=f.own.releasedGear[0]
        if subject=="Su-15TM" and not require(link.rails.size()==66,"missing frozen bay rails"):return
        if not require(f.own.legs[1]==0. and f.state.gearLoad[1]==0.,"parent retained a reaction"):return
        if mode=="moving":
            if not require(link.travel>.1 and link.travel<.9,"lost mid-stroke state"):return
        else:
            if not require(link.travel==(0. if mode=="up" else 1.),"wrong released position"):return
        var swing:=false
        var wheel:=false
        for item in pose:
            swing=swing or item[0]=="gear swing"
            wheel=wheel or item[0]=="wheel"
        if not require(swing and wheel,"incomplete free assembly"):return
        if initial.is_empty():initial=pose
        animation.append([k,pose])
        last=f
    tape.finish()
    live=null
    if not require(animation.size()>=5 and tape.error.is_empty() and tape.load_index(tape.path),"release tape"):return
    if rolling:
        var turned:=false
        for n in initial.size():
            if initial[n][0]=="wheel" and not initial[n][1].is_equal_approx(animation.back()[1][n][1]):turned=true
        if not require(turned,"released axle stopped with parent telemetry"):return
    var wrong:=cfg.duplicate()
    wrong.testTouchdown=false
    wrong.testGear=mode=="up"
    wrong.testHeight=1500.
    # Repopulate the scene with an inconsistent previous pose before
    # each seek, so a stale transform cannot make the comparison pass.
    animation.reverse()
    for row in animation:
        var reset:=request({"op":"start","config":wrong})
        sample(reset,sim.skin_field(0))
        var f:Dictionary=tape.result(row[0]).frame
        var current:=sample(f,f.recorded_fields[0])
        if not require(current.size()==row[1].size(),"changed assembly on seek"):return
        for n in current.size():
            if not require(current[n][0]==row[1][n][0] and current[n][1].is_equal_approx(row[1][n][1]),
                    "stale "+str(current[n][0])+" on "+mode+" seek"):return
    request({"op":"start","config":tape.rerun_config()})
    for i in range(1,gates+8):
        var row:=tape.result(i)
        var rerun:=TAPE.rerun_step(sim,row)
        if not require(rerun.get("ok",false) and rerun.own==row.frame.own and rerun.debris==row.frame.debris,
                "gear rerun "+mode+" tick "+str(i)):return
    var legacy:Dictionary=last.duplicate(true)
    legacy.own.erase("releasedGear")
    for part in legacy.debris:part.erase("wheelTurn")
    require(not sample(legacy,sim.skin_field(0)).is_empty(),"legacy assembly")
    print(subject," ",mode," poses ",animation.size()," transforms ",initial.size()," linked travel ",last.own.releasedGear[0].travel)

func exercise()->void:
    var args:=OS.get_cmdline_user_args()
    if not args.is_empty():subject=args[0]
    if not require(rig.open(subject,false),"missing airframe"):return
    root.add_child(effects)
    effects.open(null,1)
    for mode in ["up","down","moving","rolling"]:
        if mode=="rolling" and subject!="J-8I":continue
        check_case(mode)
        if failed:break
    effects.free()
