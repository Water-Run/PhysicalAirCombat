# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/movement.gd"
## Exercise the actual Avon phases, exterior gauges, hood stays and caster.
var gauges:=0
var fans:=0
var jack_travel:=Vector2(100.,0.)
var biggest_squash:=0.

func request(msg:Dictionary)->Dictionary:
    var result:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(msg,"",false,true)))
    check(result.get("ok",false),result.get("error","test stand rejected data"))
    return result

func examine(packet:Dictionary)->void:
    var p:Dictionary=packet.own
    var rig:RIG=stage.rig
    rig.load_field(sim.skin_field(0))
    rig.pose(p,packet.state.time,packet.state)
    frames+=1
    var covers:=0
    var jacks:=0
    var rotors:=[0,0]
    var wheels:=[0,0,0]
    for item in rig.actuators:
        var node:Node3D=item.node
        check(node.global_transform.is_finite(),"invalid pose "+item.label)
        match item.label:
            "engine gauge":
                var binding:Dictionary=node.get_meta("motion")
                var motor:Array=p.motors[item.engine]
                var expected:float=[motor[0]*100.,motor[11],motor[5]*.0022046226,
                    sqrt(2.*p.qbar/1.225)*1.943844,p.position[2]/304.8,
                    Vector2(p.velocity[0],p.velocity[2]).length()*1.943844][int(binding.kind)]
                var angle:=PI*.75*(1.-2.*clampf(expected/float(binding.full),0.,1.))
                check(absf(node.rotation.z-angle)<.0001,"instrument pointer mismatch")
                gauges+=1
            "front fan":
                var phase:float=p.motors[item.engine][14]
                check(Vector3(cos(phase),sin(phase),0.).distance_to(node.basis.x)<.0001,"shaft lost rotation")
                rotors[item.engine]+=1
                fans+=1
            "hood stay":
                var joint:Dictionary=node.get_meta("motion")
                var parent:Transform3D=node.get_parent().global_transform
                var lower:=RIG.vec(joint.foot)
                var upper:=parent*RIG.vec(joint.eye)
                var length:=upper.distance_to(lower)
                jack_travel.x=minf(jack_travel.x,length)
                jack_travel.y=maxf(jack_travel.y,length)
                check(length>maxf(joint.sleeve_m,joint.piston_m)+.012 and
                    length<joint.sleeve_m+joint.piston_m-.025,"stay outside overlap")
                check(node.global_position.distance_to(lower if joint.sleeve else upper)<.0001,"floating canopy linkage")
                check(node.global_basis.y.dot(upper.direction_to(lower))>.9999,"unseated stay")
                jacks+=1
            "wheel":
                var k:int=node.get_meta("leg")
                var motion_:Array=p.strutMotion[k]
                if motion_.size()==4:
                    var squash:float=motion_[1]/motion_[3]
                    biggest_squash=maxf(biggest_squash,squash)
                    check(absf(node.basis.determinant()-(1.-squash))<.0001,"rolling radius failed to follow load")
                wheels[k]+=1
            "hinged door":covers+=1
    check(rotors==[7,7] and wheels==[1,1,1] and covers==5 and jacks==4,"missing actuator")

func run()->void:
    model="Lightning-F6"
    var cfg:={"aircraft":model,"scenario":0,"loadout":3,"weather":0,"physicsHz":480,"assist":false,
        "assistLevel":0,"runway":2,"seed":728,"fuel":.75}
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if not stage.inspect(sim,cfg,model,0,profiles[model],"plan"):quit(3);return
    check(stage.rig.flight_deck==null,"AI seat should not present a player deck")
    examine(request({"op":"stand","config":cfg,"steps":1}))
    for i in 172:
        var value:=1 if i<76 or (i>=118 and i<131) else 0
        examine(request({"op":"stand","steps":18,"buttons":[["gear",value],["canopy",value],
            ["airbrake",value],["landing_lights",1]],"axes":{"pitch":sin(i*.231),"yaw":cos(i*.188),"roll":sin(i*.094)}}))
    for bank in [-.75,0.,.75]:
        var setup:=cfg.duplicate()
        setup.merge({"sandbox":1,"testHeight":4.06,"testSpeed":96.,"testSink":.4,
            "testPitch":3.6,"testBank":bank,"testGear":true})
        request({"op":"start","config":setup})
        for i in 48:
            var sample_:Dictionary=request({"op":"frame","steps":16})
            check(sample_.own.end==0,"landing lost airframe")
            examine(sample_)
    check(biggest_squash>.01 and jack_travel.y-jack_travel.x>.05,"no load or hood motion")
    check(gauges==9*frames and fans==14*frames,"incomplete cockpit or rotor pass")
    print(model," ",frames," samples ",gauges," gauges ",fans," shaft positions, stays ",jack_travel," m, tyre deflection ",biggest_squash)
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
