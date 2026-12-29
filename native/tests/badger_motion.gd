# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/trident_motion.gd"
## Paired engine, wheel and cockpit checks on the H-6N flying model.
var checked_bogies:=0
var link_gap:=0.
var bearing_shift:=0.

func check_wing_pods(packet:Dictionary)->void:
    # Re-evaluate the material station independently of the rig. The
    # fairing, stops and loaded wheel leg must have a single support.
    var n:=0
    var station:float=5.*(4.885-1.24)/(11.722-1.24)
    var chord:float=(1.3092+2.565)/(3.716+2.565)
    var first:=floori(station)
    for item in stage.rig.actuators:
        var info:Dictionary=item.node.get_meta("motion",{})
        if not info.has("wing_pin"):continue
        var rail:Array=packet.own.rails[0 if info.wing_pin[0]<0 else 1]
        var expected:=Vector3.ZERO
        for k in 3:
            var index:=first*6+k
            var a:=lerpf(rail[index],rail[index+3],chord)
            var b:=lerpf(rail[index+6],rail[index+9],chord)
            expected[k]=lerpf(a,b,station-first)*.0001
        bearing_shift=maxf(bearing_shift,expected.length())
        check((item.node.position-item.base.origin).distance_to(expected)<.00002,"wheel bearing load transfer")
        n+=1
    check(n==6,"wheel bay carrier count")

func elevator_length()->float:
    var rib:=Vector3(1.,.03029,.722)
    return (6.762-1.116)*rib.length()

func sample(packet:Dictionary,phase:="travel")->void:
    super.sample(packet,phase)
    check_wing_pods(packet)
    check(stage.rig.rails_live,"wing field missing")
    for side in 2:
        var channels:={}
        for item in stage.rig.wing_surfaces[side]:channels[int(item[1])]=true
        check(channels.has(0) and channels.has(1) and not channels.has(2),"fixed leading edge moved")
        for axis in 3:
            for station in 11:
                for edge in 2:
                    var idx:=(station+11*(2*side+edge))*4+axis
                    var actual:float=stage.rig.displacements[idx]
                    var expected:float=packet.own.rails[side][6*station+3*edge+axis]*.0001
                    check(absf(actual-expected)<.00001,"wing displacement transfer")
    var pins:={}
    for item in stage.rig.actuators:
        if item.label=="torque link":
            var link:Dictionary=item.node.get_meta("motion")
            var joint:Vector3=item.node.to_global(Vector3(0.,link.role*item.extension,0.))
            if pins.has(item.part):
                link_gap=maxf(link_gap,joint.distance_to(pins[item.part]))
            else:pins[item.part]=joint
        if item.label!="bogie hinge":continue
        var leg:int=item.part-13
        var k:Array=packet.own.mechanism[leg]
        check(leg in [1,2] and k.size()==8,"bogie protocol")
        check(absf(item.node.rotation.x-float(k[7]))<.00001,"wrong beam angle")
        var total:=float(k[0])+float(k[7])
        if packet.own.legs[leg]<.001:check(absf(total+PI)<.001,"inverted stowage")
        if packet.own.legs[leg]>.999:check(absf(total)<.001,"unlevel extended bogie")
        var centres:Array[Vector3]=[]
        for child in item.node.get_children():
            if child.get_meta("label","")=="wheel":centres.append(child.global_position)
        check(centres.size()==2,"wheel row count")
        if centres.size()==2:check(absf(centres[0].distance_to(centres[1])-1.265)<.0001,"bogie distortion")
        checked_bogies+=1
    check(pins.size()==2 and link_gap<.00010,"main torque link pin separated")

func plate(packet:Dictionary)->Dictionary:
    var deck=stage.rig.flight_deck
    deck.pose(packet.state,packet.own)
    var t:={}
    for item in deck.moving:
        if not t.has(item.label):t[item.label]=[]
        t[item.label].append(item.node.transform)
    return t

func deck_motion(config:Dictionary)->void:
    stage.rig.inside(true)
    var deck=stage.rig.flight_deck
    check(deck.metric and deck.instrument.chinese and deck.instrument.paired_metric,"paired metric deck")
    check(deck.displays.size()==12 and deck.needles.size()==8,"six live pages and two alert strips")
    request({"op":"start","config":config})
    var idle:=request({"op":"frame","steps":12,"buttons":[["gear",0],["flaps",0]]})
    var rest:=plate(idle)
    var input:=request({"op":"frame","steps":28,"axes":{"pitch":.73,"roll":.81,
        "yaw":.71,"throttle":.99,"brake_left":.81},"buttons":[["gear",1],["flaps",1]]})
    var moved:=plate(input)
    for key in ["control wheel","control column","rudder pedal","throttle lever","undercarriage lever","flap selector"]:
        check(rest.has(key),"missing pilot control "+key)
        if not rest.has(key):continue
        check(not rest[key][0].is_equal_approx(moved[key][0]),"stationary "+key)
        if key in ["control column","control wheel"]:
            check(moved[key].size()==2 and moved[key][0].is_equal_approx(moved[key][1]),"station disagreement "+key)
        if key=="rudder pedal":
            check(moved[key].size()==4 and moved[key][0].basis.get_euler().x<moved[key][1].basis.get_euler().x,
                "independent left toe pressure")
    var replay:=plate(idle)
    for key in rest:
        for j in rest[key].size():check(rest[key][j].is_equal_approx(replay[key][j]),"control rewind "+key)
    print("Deck ",deck.displays.size()," surfaces, ",deck.needles.size()," needles, ",deck.moving.size()," moving controls")
    stage.rig.inside(false)

func twin_sequence(config:Dictionary)->void:
    var first:=request({"op":"start","config":config})
    if not tape.begin(config,"badger-check",false,"user://route-validation","",int(first.hz)):
        check(false,"open tape")
        return
    var prior:=first
    for i in 30:
        if i in [8,19]:
            var fault:={"op":"fault","part":7 if i==8 else 8,"severity":1.37}
            var reply:=request(fault)
            check(reply.tick==prior.tick,"injected fault advanced time")
            tape.accepted_input(fault,int(reply.tick))
        var message:={"op":"frame","steps":12,"archive":true,"axes":{"roll":sin(.18*i)*.73}}
        # Use the same float precision as the recorder on every control
        # sample. A rounded stick input would change the first moving tick.
        var encoded:String=sim.exchange(JSON.stringify(message,"",false,true))
        prior=JSON.parse_string(encoded)
        tape.capture(prior,encoded,sim,message)
    tape.finish()
    if not tape.error.is_empty() or not tape.load_index(tape.path) or tape.ticks.size()!=30:
        check(false,"missing twin-engine tape")
        return
    for i in [29,0,8,7,19,18,11,29]:
        var frame:Dictionary=tape.result(i).frame
        check(frame.own.motors.size()==2,"missing engine channel")
        check((frame.own.motors[0][6]<.95)==(i>=8),"left fault timing")
        check((frame.own.motors[1][6]<.95)==(i>=19),"right fault timing")
        stage.rig.restore_structure()
        stage.rig.load_field(frame.recorded_fields[0])
        stage.rig.pose(frame.own,frame.state.time,frame.state)
        plate(frame)
    check(request({"op":"observe"}).tick==prior.tick,"seek moved time")
    request({"op":"start","config":tape.rerun_config()})
    for i in 30:
        var row:=tape.result(i)
        var played:=TAPE.rerun_step(sim,row,true)
        for key in ["state","own","members","debris","tick"]:
            check(played[key]==row.frame[key],"playback "+str(i)+" "+str(key))
        check(sim.skin_field(0)==row.frame.recorded_fields[0],"material field mismatch")
    tape.finish()
    print("Replay 30 frames, 8 seeks across both independent engine disturbances")

func run()->void:
    model="H-6N"
    stage.choose_backdrop(2)
    var cfg:={"aircraft":model,"weather":0,"scenario":0,"loadout":3,"assist":false,
        "assistLevel":0,"physicsHz":480,"seed":55334}
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if not stage.inspect(sim,cfg,model,0,profiles[model],"plan"):quit(3);return
    var seats:Array=request({"op":"info"}).aircraft.filter(func(a):return a.id==model)
    check(seats.size()==1 and seats[0].player and int(seats[0].modes)==1,"navigation seat")
    if stage.rig.flight_deck==null:push_error("No deck");quit(3);return
    motion=FileAccess.open(folder+model+".jsonl",FileAccess.WRITE)
    var controls:=Vector3.ZERO
    for i in 270:
        var events:=[]
        if i==0:events=[["gear",1],["flaps",1],["landing_lights",1]]
        if i==135:events=[["gear",0],["flaps",0],["landing_lights",0]]
        var q:=request({"op":"stand","steps":15,"axes":{"pitch":sin(i*.068),
            "roll":cos(i*.064),"yaw":cos(i*.091)},"buttons":events})
        sample(q)
        controls.x=maxf(controls.x,absf(q.own.servos[0][3]))
        controls.y=maxf(controls.y,absf(q.own.servos[0][4]))
        controls.z=maxf(controls.z,absf(q.own.servos[0][0]))
    check(controls.x>.12 and controls.y>.12 and controls.z>.10,"insufficient control motion")
    var neutral:=request({"op":"stand","config":cfg,"steps":2})
    sample(neutral,"clean")
    var stroke:=-1.
    for fuel in [0.,.75,1.]:
        var loaded:=cfg.duplicate()
        loaded.fuel=fuel
        var parked:=request({"op":"stand","config":loaded,"parked":true,"steps":48})
        for j in 23:parked=request({"op":"stand","steps":48})
        sample(parked,"parked")
        check(parked.own.compression[1]>stroke,"unresponsive suspension")
        stroke=parked.own.compression[1]
        print("Parked fuel ",fuel," stroke ",stroke)
    var trial:=cfg.duplicate()
    trial.merge({"sandbox":1,"testHeight":1850.,"testSpeed":172.})
    var g:=Vector2(1.,1.)
    for attitude in [-5.,6.]:
        trial.testPitch=attitude
        request({"op":"start","config":trial})
        for j in 32:
            var q:=request({"op":"frame","steps":8})
            check(not q.state.destroyed and q.own.motors.size()==2,"flight integrity")
            sample(q,"flight")
            g.x=minf(g.x,q.state.nz);g.y=maxf(g.y,q.state.nz)
    check(g.x<.45 and g.y>1.52,"no load reversal")
    check(bearing_shift>.01,"wheel pod did not respond to lift")
    print("Wheel bearing travel ",bearing_shift," m")
    motion.close()
    check(DirAccess.copy_absolute(folder+model+".jsonl",folder+model+"-controls.jsonl")==OK,"controls trace")
    for kind in ["rudder","stabilator","flap","aileron","front fan","gear swing","oleo","wheel",
                 "bogie hinge","forward leaf","hinged door","runway lens"]:
        check(kinds.has(kind),"missing "+kind)
    check(elevator_samples==2*frames and checked_bogies==2*frames,"incomplete linkage sample")
    trial.testPitch=1.
    deck_motion(trial)
    twin_sequence(trial)
    print(model," ",frames," poses g ",g," elevator ",elevator_slip," rudder ",max_slip," torque pin ",link_gap)
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
