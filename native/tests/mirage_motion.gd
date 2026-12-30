# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/movement.gd"
## Compare a live flight with the same samples replayed in reverse.
## This pass checks each span station and the two physical intake cones.
var role_count:=PackedInt32Array([0,0,0])
var frames_saved:Array=[]
var spin_count:=0
var nose_loaded:=false
var reach:=0.
var peak:=0.
var stay_range:=Vector2(INF,0.)
var worst:=0.
var raised:=0.

func request(data_:Dictionary)->Dictionary:
    var result:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(data_,"",false,true)))
    check(result.get("ok",false),result.get("error","flight sample rejected"))
    return result

func evaluate(packet:Dictionary,backward:=false)->Array:
    var rig:RIG=stage.rig
    var p:Dictionary=packet.own
    if not backward:rig.load_field(sim.skin_field(0))
    rig.pose(p,packet.state.time,packet.state)
    check(rig.rails_live,"missing wing beam")
    check(p.motors.size()==1 and p.intake.size()==2,"power and intake counts")
    check(p.servos.size()==2 and p.servos[0][3]==0. and p.servos[1][3]==0.,"unmodelled tail drive")
    frames+=1
    var fingerprint:=[]
    for side in 2:
        var channels:={}
        for item in rig.wing_surfaces[side]:
            var k:int=item[1]
            channels[k]=true
            var actual:Vector3=item[0].get_instance_shader_parameter("modal")
            var expected:float=p.servos[side][k]
            check(absf(actual.x-expected)<.00001,"surface did not receive its servo")
            fingerprint.append(actual)
            role_count[k]+=1
        check(channels.size()==3,"missing elevon or slat")
        for i in 11:
            for k in 6:
                var at:=4*(i+11*(2*side+k/3))+k%3
                var offset:float=rig.displacements[at]
                var expected:float=p.rails[side][6*i+k]*.0001
                worst=maxf(worst,absf(offset-expected))
                peak=maxf(peak,absf(offset))
    var inlets:={}
    var links:=0
    var wheels:=0
    var fan:=0
    for action in rig.actuators:
        var n:Node3D=action.node
        match action.label:
            "intake cone":
                var slot:=0 if action.side<0 else 1
                var shift:float=action.base.origin.z-n.position.z
                var expected:float=p.intake[slot][0]*action.extension
                check(absf(shift-expected)<.00001,"cone position independent of intake")
                inlets[slot]=true
                reach=maxf(reach,shift)
                fingerprint.append(shift)
            "front fan":
                var phase:float=p.motors[0][14]
                check(n.basis.x.distance_to(Vector3(cos(phase),sin(phase),0.))<.0001,"phase drift")
                fan+=1
                spin_count+=1
                fingerprint.append(n.transform)
            "hood stay":
                var joint:Dictionary=n.get_meta("motion")
                var frame:Transform3D=rig.global_transform.affine_inverse()*n.get_parent().global_transform
                var low:=RIG.vec(joint.foot)
                var high:=frame*RIG.vec(joint.eye)
                var span:=low.distance_to(high)
                var end:=rig.global_transform.affine_inverse()*n.global_transform
                check(span>maxf(joint.piston_m,joint.sleeve_m)+.012,"stay bottomed")
                check(span<joint.piston_m+joint.sleeve_m-.025,"stay came apart")
                check(end.origin.distance_to(low if joint.sleeve else high)<.0001,"floating stay")
                check(end.basis.y.dot(high.direction_to(low))>.9999,"stay axis")
                stay_range.x=minf(stay_range.x,span)
                stay_range.y=maxf(stay_range.y,span)
                links+=1
                fingerprint.append(n.transform)
            "wheel":
                var index:int=n.get_meta("leg")
                var tyre:Array=p.strutMotion[index]
                if tyre.size()==4:
                    var squash:float=tyre[1]/tyre[3]
                    check(absf(n.basis.determinant()-(1.-squash))<.0001,"tyre volume pose changed")
                    if index==0 and squash>.01:nose_loaded=true
                wheels+=1
                fingerprint.append(n.transform)
            "dorsal brake":
                raised=maxf(raised,n.basis.get_rotation_quaternion().get_angle())
            "stabilator":
                check(false,"horizontal stabilizer on a tailless model")
    check(fan==7 and inlets.size()==2 and wheels==3 and links==4,"incomplete linkage")
    return fingerprint

func remember(result:Dictionary)->void:
    var present:=evaluate(result)
    if frames%7==0:frames_saved.append([result,present])

func run()->void:
    model="Mirage-2000-5"
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var cfg:={"aircraft":model,"weather":0,"loadout":3,"scenario":0,"runway":2,"physicsHz":480,
        "fuel":.75,"assist":false,"assistLevel":0,"seed":2046}
    if not stage.inspect(sim,cfg,model,0,profiles[model],"plan"):quit(3);return
    remember(request({"op":"stand","config":cfg,"steps":4}))
    for j in 171:
        var high:=1. if j<91 else 0.
        var command:={"op":"stand","steps":11,"axes":{"roll":cos(.168*j),"pitch":sin(.094*j),"yaw":sin(.109*j)},
            "buttons":[["flaps",high],["gear",high],["canopy",high],["airbrake",high]]}
        remember(request(command))
    for p_ in [{"testHeight":6000.,"testSpeed":350.,"testPitch":.84,"testGear":false,"testSink":0.},
        {"testHeight":4.06,"testSpeed":96.,"testPitch":3.6,"testGear":true,"testSink":.4}]:
        var flight:=cfg.duplicate()
        flight.sandbox=1
        flight.merge(p_)
        remember(request({"op":"start","config":flight}))
        for j in 57:
            var f:=request({"op":"frame","steps":16})
            check(f.own.end==0,"lost airframe in reference flight")
            remember(f)
    var direct:=frames
    frames_saved.reverse()
    for row in frames_saved:
        var replay:=evaluate(row[0],true)
        check(replay==row[1],"same state produced a different pose after rewind")
    check(reach>.006 and nose_loaded and peak>.002 and raised>.5,"missing motion under load")
    check(worst<.00001,"span displacement mismatch")
    check(stay_range.y-stay_range.x>.19,"hood stay did not extend")
    print(model," live ",direct," rewound ",frames-direct," pose transfers ",role_count,
        " rotor samples ",spin_count," peak m ",peak," intake m ",reach," error m ",worst,
        " stay span ",stay_range)
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
