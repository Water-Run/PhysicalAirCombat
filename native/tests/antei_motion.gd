# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/trident_motion.gd"
## Native observational check. No scripted propeller angle, wheel position
## or animation clock is substituted for a simulator value.
var phases:=0
var blade_samples:=0
var pointers:=0
var peak_bend:=0.
var rudder_samples:=0
var grip_samples:=0
var lights:=0
var max_phase_error:=0.
var max_pitch_error:=0.
var wheel_peaks:=PackedFloat64Array([0.,0.,0.,0.,0.,0.,0.])

func airliner_id()->String:
    return "An-22"

func elevator_length()->float:
    return (11.226-2.316)*Vector3(1.,-.0015,.01355).length()

func verify_rotors(p:Dictionary)->void:
    var hubs:={}
    var blades:={}
    var gauges:=0
    for action in stage.rig.actuators:
        var node:Node3D=action.node
        var e:int=action.engine
        var rear:=int(action.slot)==1
        var label:String=action.label
        var key:=2*e+int(rear)
        if label=="propeller":
            var encoded:float=p.motors[e][10]
            var angle:=PI*.25-encoded if rear else encoded
            var delta:=node.basis.x.distance_to(Vector3(cos(angle),sin(angle),0.))
            max_phase_error=maxf(max_phase_error,delta)
            check(delta<.000015,"coaxial hub phase drift")
            check(not hubs.has(key),"duplicate hub")
            hubs[key]=node
            phases+=1
        if label=="blade pitch":
            var angle:=deg_to_rad(float(p.motors[e][9]))*(-1. if rear else 1.)
            var delta:=node.basis.y.distance_to(Vector3(0.,cos(angle),sin(angle)))
            max_pitch_error=maxf(max_pitch_error,delta)
            check(delta<.000015,"governor pitch drift")
            check(hubs.get(key)==node.get_parent().get_parent(),"pitch bearing attached to the wrong drive")
            blades[key]=int(blades.get(key,0))+1
            blade_samples+=1
        if label=="engine gauge":
            gauges+=1
            var fit:Dictionary=node.get_meta("motion")
            var reading:=0.
            match int(fit.kind):
                1:reading=p.motors[e][11]
                6:reading=p.motors[e][8]
                7:reading=p.motors[e][5]
                8:reading=sqrt(maxf(0.,2.*float(p.qbar)/1.225))*3.6
                9:reading=p.position[2]
            var angle:=lerpf(.75*PI,-.75*PI,clampf(reading/float(fit.full),0.,1.))
            check(absf(wrapf(node.rotation.z-angle,-PI,PI))<.0001,"dial differs from telemetry")
    check(hubs.size()==8 and blades.size()==8,"missing AV-90 rows")
    for k in blades:check(blades[k]==4,"wrong blade count")
    if hubs.size()==8:
        for k in 4:
            var front:Node3D=hubs[k*2]
            var aft:Node3D=hubs[k*2+1]
            check(absf(front.global_position.distance_to(aft.global_position)-.69)<.0001,"axial gap")
    check(gauges==20,"missing load, speed or altitude dials")
    pointers+=gauges

func sample(packet:Dictionary,phase:="travel")->void:
    super.sample(packet,phase)
    var p:Dictionary=packet.own
    check(p.motors.size()==4 and p.legs.size()==7 and p.legSteer.size()==7,"missing support or drive")
    verify_rotors(p)
    var wheels:={}
    var yokes:={}
    var palms:=[]
    for action in stage.rig.actuators:
        var node:Node3D=action.node
        if action.label=="wheel":
            var k:=int(node.get_meta("leg"))
            check(not wheels.has(k) and k>=0 and k<7,"duplicate wheel axis")
            wheels[k]=true
        elif action.label=="rudder":
            check(node.get_parent().position.distance_to(stage.rig._tail_bend(p,int(action.side)).origin)<.0001,"tailplane and fin flex differ")
            rudder_samples+=1
        elif action.label=="linked yoke":
            yokes[action.slot]=node
        elif action.label=="yoke grip":
            if int(node.get_meta("motion").segment)==2:palms.append(node)
        elif action.label=="runway lens" and node.visible:lights+=1
    check(yokes.size()==2 and palms.size()==4,"missing cockpit links")
    for hand in palms:
        var support:Dictionary=hand.get_meta("motion")
        var target:Vector3=yokes[int(support.station)].to_global(RIG.vec(support.grip))
        check(hand.global_position.distance_to(target)<.00015,"hand lost yoke")
        grip_samples+=1
    check(wheels.size()==7,"missing double wheels")
    for i in 2:peak_bend=maxf(peak_bend,absf(p.flex[i][0]))
    for k in 7:wheel_peaks[k]=maxf(wheel_peaks[k],packet.state.gearLoad[k])

func replay(cfg:Dictionary)->void:
    var initial:=request({"op":"start","config":cfg})
    if not tape.begin(cfg,"antei validation",false,"user://antei-validation","",int(initial.hz)):
        check(false,"open tape")
        return
    var prior:=initial
    for j in 32:
        if j==7:
            var command:={"op":"fault","part":16,"severity":1.52}
            var response:=request(command)
            check(response.tick==prior.tick,"fault advanced clock")
            tape.accepted_input(command,int(response.tick))
        var message:={"op":"frame","steps":16,"archive":true}
        var encoded:String=sim.exchange(JSON.stringify(message))
        prior=JSON.parse_string(encoded)
        tape.capture(prior,encoded,sim,message)
    tape.finish()
    if not tape.error.is_empty() or not tape.load_index(tape.path) or tape.ticks.size()!=32:
        check(false,"incomplete tape")
        return
    for j in [31,0,7,6,22,11,31]:
        var frame:Dictionary=tape.result(j).frame
        check(frame.own.motors.size()==4 and frame.state.crew.size()==6,"lost engine or seat on seek")
        check((frame.own.motors[2][6]<.98)==(j>=7),"outer engine history")
        stage.rig.restore_structure()
        stage.rig.load_field(frame.recorded_fields[0])
        stage.rig.pose(frame.own,frame.state.time,frame.state)
        verify_rotors(frame.own)
    check(request({"op":"observe"}).tick==prior.tick,"seek advanced clock")
    request({"op":"start","config":tape.rerun_config()})
    for i in 32:
        var stored:=tape.result(i)
        var rerun:=TAPE.rerun_step(sim,stored,true)
        for key in ["state","own","members","debris","tick"]:
            check(rerun[key]==stored.frame[key],"rerun differs at "+str(i)+" "+str(key))
        check(sim.skin_field(0)==stored.frame.recorded_fields[0],"rerun damage field")
    print(model," tape 32 frames, 7 seeks, 32 input reruns")
    tape.finish()

func propeller_history(cfg:Dictionary)->void:
    var impact:=cfg.duplicate()
    impact.merge({"sandbox":1,"testHeight":26.,"testSpeed":142.,"testSink":23.,
        "testPitch":-13.,"testBank":46.,"testGear":false,"testPower":.485})
    impact.runway=0
    var p:=request({"op":"start","config":impact})
    var previous:Dictionary
    var samples:=[]
    var first:=-1
    var changed:=0
    for i in 380:
        previous=p
        p=request({"op":"frame","steps":1})
        var motor:Array=p.own.motors[3]
        if first<0 and motor.size()>16:
            first=int(p.tick)
            samples.append(previous.own)
            samples.append(p.own)
        if first>=0 and int(p.tick)>=first+15:
            samples.append(p.own)
            break
    if samples.size()!=3:
        check(false,"no rotor contact")
        return
    for j in [0,1,2,0,2]:
        var own:Dictionary=samples[j]
        var motor:Array=own.motors[3]
        stage.rig.restore_structure()
        stage.rig.pose(own,0.,{})
        var missing:=0
        var count:=0
        for entry in stage.rig.actuators:
            if entry.label!="blade pitch" or int(entry.engine)!=3:continue
            var pin:Node3D=entry.node
            var which:=int(pin.get_meta("motion").blade)
            var radius:=0. if j==0 else float(motor[16][which])
            if j>0 and radius<3.09:missing+=1
            var material:ShaderMaterial=pin.get_child(0).get_surface_override_material(0)
            var current:Variant=material.get_shader_parameter("blade_tip")
            check(absf(float(current if current!=null else 0.)-radius)<.0001,"radius on seek")
            count+=1
        check(count==8 and (missing==0 if j==0 else missing>0),"blade order during seek")
        if j==2:changed=missing
        for k in 3:check(own.motors[k].size()<=16,"rotor cut propagated to unrelated drive")
    print(model," first rotor contact ",first,", reduced radii after 15 steps ",changed)

func run()->void:
    model=airliner_id()
    var cfg:={"aircraft":model,"weather":0,"loadout":3,"fuel":.75,"assist":false,"assistLevel":0,
        "scenario":0,"physicsHz":480,"seed":9307,"runway":2}
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if not stage.inspect(sim,cfg,model,0,profiles[model],"plan"):quit(3);return
    check(stage.rig.flight_deck==null,"AI airframe registered a pilot deck")
    var available:Array=request({"op":"info"}).aircraft.filter(func(a):return a.id==model)
    check(available.size()==1 and not available[0].player,"registration")
    motion=FileAccess.open(folder+model+".jsonl",FileAccess.WRITE)
    var start:=request({"op":"stand","config":cfg,"steps":2})
    sample(start,"clean")
    var stops:=Vector3.ZERO
    for j in 210:
        var cmd:=[]
        if j==0:cmd=[["gear",1],["flaps",1],["landing_lights",1]]
        if j==104:cmd=[["gear",0],["flaps",0]]
        var p:=request({"op":"stand","steps":15,"buttons":cmd,
            "axes":{"pitch":sin(j*.091),"roll":cos(j*.079),"yaw":sin(j*.062)}})
        sample(p)
        stops.x=maxf(stops.x,absf(p.own.servos[0][0]))
        stops.y=maxf(stops.y,absf(p.own.servos[0][1]))
        stops.z=maxf(stops.z,absf(p.own.servos[0][4]))
    check(stops.x>.58 and stops.y>.1 and stops.z>.1,"missing flap or control authority")
    sample(request({"op":"stand","config":cfg,"steps":2}),"clean")
    var last:=-1.
    for fuel in [.05,.75,1.]:
        var setup:=cfg.duplicate()
        setup.fuel=fuel
        var parked:=request({"op":"stand","config":setup,"parked":true,"steps":48})
        for j in 12:parked=request({"op":"stand","steps":48})
        sample(parked,"parked")
        check(parked.own.compression[1]>last,"static stroke insensitive to fuel")
        last=parked.own.compression[1]
    for bank in [0.,.75,-.75]:
        var approach:=cfg.duplicate()
        approach.merge({"sandbox":1,"testHeight":5.275,"testSpeed":77.,"testSink":1.2,
            "testPitch":1.2,"testBank":bank,"testGear":true})
        request({"op":"start","config":approach})
        for j in 39:
            var result:=request({"op":"frame","steps":16})
            check(result.own.end==0,"mild touchdown damage")
            sample(result,"landing")
    var trial:=cfg.duplicate()
    trial.merge({"sandbox":1,"testHeight":4250.,"testSpeed":154.,"testPitch":2.5})
    var loads:=Vector2(1.,1.)
    for angle in [-4.,6.]:
        trial.testPitch=angle
        request({"op":"start","config":trial})
        for j in 22:
            var result:=request({"op":"frame","steps":10})
            sample(result,"flight")
            loads.x=minf(loads.x,result.state.nz)
            loads.y=maxf(loads.y,result.state.nz)
    motion.close()
    check(loads.x<.1 and loads.y>1.36,"insufficient reversal")
    check(phases==8*frames and blade_samples==32*frames and rudder_samples==4*frames and grip_samples==4*frames and
        elevator_samples==2*frames,"missing mechanism samples")
    check(lights>0 and peak_bend>.04,"lamp or elastic travel missing")
    for force in wheel_peaks:check(force>0.,"missing tyre reaction")
    print(model," poses ",frames," rows ",phases," pitch ",blade_samples," dials ",pointers,
        " grips ",grip_samples," hinges ",rudder_samples," bearing ",max_slip," phase ",max_phase_error,
        " pitch error ",max_pitch_error," bend ",peak_bend," m, controls ",stops," g ",loads," load ",wheel_peaks)
    trial.testPitch=2.5
    replay(trial)
    propeller_history(cfg)
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
