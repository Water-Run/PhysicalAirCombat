# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/trident_motion.gd"
## Dedicated validation of all eight shafts and the six wheel supports.
var fan_count:=0
var max_bend:=0.
var rolling_panels:=0
var max_lamp:=0
var largest_reaction:=PackedFloat64Array([0.,0.,0.,0.,0.,0.])

func airliner_id()->String:
    return "B-52H"

func elevator_length()->float:
    return (9.5-.91)*Vector3(1.,-.02015,.161).length()

func sample(packet:Dictionary,phase:="travel")->void:
    super.sample(packet,phase)
    var p:Dictionary=packet.own
    check(p.motors.size()==8 and p.legs.size()==6 and p.legSteer.size()==6,"wrong channel counts")
    var rotors:={}
    var wheels:={}
    var extended:=0
    for item in stage.rig.actuators:
        var node:Node3D=item.node
        if item.label=="front fan":
            var index:int=item.engine
            check(not rotors.has(index) and index>=0 and index<8,"bad fan index")
            rotors[index]=true
            var marker:=Vector3(cos(p.motors[index][14]),sin(p.motors[index][14]),0)
            check(node.basis.x.distance_to(marker)<.00012,"fan lost shaft phase")
            fan_count+=1
        elif item.label=="wheel":
            var k:=int(node.get_meta("leg"))
            check(not wheels.has(k) and k>=0 and k<6,"wheel index")
            wheels[k]=true
        elif item.label=="roll spoiler":
            var deflection:float=node.transform.basis.get_rotation_quaternion().get_angle()
            if deflection>.04:extended+=1
        elif item.label=="runway lens" and node.visible:
            max_lamp+=1
    check(rotors.size()==8 and wheels.size()==6,"missing shafts or supports")
    rolling_panels=maxi(rolling_panels,extended)
    for side in 2:
        max_bend=maxf(max_bend,absf(p.flex[side][0]))
    for j in 6:
        largest_reaction[j]=maxf(largest_reaction[j],packet.state.gearLoad[j])

func run()->void:
    model=airliner_id()
    var cfg:={"aircraft":model,"weather":0,"loadout":3,"fuel":.75,"assist":false,"assistLevel":0,
        "scenario":0,"physicsHz":480,"seed":6024,"runway":2}
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if not stage.inspect(sim,cfg,model,0,profiles[model],"plan"):quit(3);return
    var deck:=stage.rig.flight_deck
    check(deck!=null and deck.strato_panel and not deck.visible,"missing or duplicated TF33 deck")
    check(deck.sweeps.size()==2 and deck.glazing.size()==1,"windshield installation")
    var available:Array=request({"op":"info"}).aircraft.filter(func(a):return a.id==model)
    check(available.size()==1 and available[0].player==profiles[model].player,"profile registration")
    motion=FileAccess.open(folder+model+".jsonl",FileAccess.WRITE)
    var start:=request({"op":"stand","config":cfg,"steps":2})
    sample(start,"clean")
    for i in 245:
        var commands:=[]
        if i==0:commands=[["gear",1],["flaps",1],["landing_lights",1]]
        if i==116:commands=[["gear",0],["flaps",0]]
        var q:=request({"op":"stand","steps":17,"buttons":commands,
            "axes":{"pitch":sin(i*.097),"roll":cos(i*.073),"yaw":sin(i*.059)}})
        sample(q)
    var reset:=request({"op":"stand","config":cfg,"steps":2})
    sample(reset,"clean")
    for fuel in [.05,.75,1.]:
        var setup:=cfg.duplicate()
        setup.fuel=fuel
        var parked:=request({"op":"stand","config":setup,"parked":true,"steps":48})
        for j in 8:parked=request({"op":"stand","steps":48})
        sample(parked,"parked")
    for bank in [0.,.75,-.75]:
        var approach:=cfg.duplicate()
        approach.merge({"sandbox":1,"testHeight":4.1,"testSpeed":77.,"testSink":1.2,
            "testPitch":1.2,"testBank":bank,"testGear":true})
        request({"op":"start","config":approach})
        for i in 33:
            var result:=request({"op":"frame","steps":16})
            check(result.own.end==0,"mild touchdown lost fuselage")
            sample(result,"landing")
    motion.close()
    check(fan_count==8*frames and elevator_samples==2*frames,"incomplete engine or elevator tracking")
    check(max_lamp>0 and rolling_panels>0 and max_bend>.05,"missing light, roll or bending response")
    for reaction in largest_reaction:check(reaction>0.,"unloaded wheel in touchdown series")
    print(model," ",frames," samples, ",fan_count," shafts, ",rolling_panels,
        " spoiler panels, bend ",max_bend," m, reactions ",largest_reaction," N")
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
