# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/movement.gd"
## Record the changing inlet, flow, brakes, pilot controls, steering and
## suspension. All samples come from the same loaded native simulation.
const TAPE=preload("res://flight_tape.gd")
const TYPE:="Su-15TM"
var tape:=TAPE.new()
var ramp_slip:=0.
var slider_slip:=0.
var brake_slip:=0.
var smallest_stroke:=INF
var longest_stroke:=0.
var intake_max:=Vector2.ZERO
var travel_max:=Vector3.ZERO
var crest:=Vector2(1.,1.)
var main_force:=[.0,.0,.0]
var duct_samples:=0
var ram_samples:=0

func send(payload:Dictionary)->Dictionary:
    var result:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(payload,"",false,true)))
    check(result.get("ok",false),str(result.get("error","missing native reply")))
    return result

func observe_joints(p:Dictionary)->void:
    var panels:={}
    var hinges:={}
    var strokes:=0
    var lamps:=0
    var nozzles:=0
    var index:=0
    var swing:=0
    var high:=0
    var low:=0
    for a in stage.rig.actuators:
        var obj:Node3D=a.node
        var meta:Dictionary=obj.get_meta("motion",{})
        var engine:int=a.engine
        match a.label:
            "intake ramp":
                panels[engine*3+int(a.slot)]=obj
                intake_max.x=maxf(intake_max.x,p.intake[engine][0])
            "inlet cowl":
                var angle:float=p.intake[engine][3][0]
                check(absf(obj.rotation.z+angle*a.side)<.0001,"auxiliary flap")
                intake_max.y=maxf(intake_max.y,angle)
            "canopy hinge":
                var rest:Transform3D=a.base
                var step:=RIG.vec(meta.release_guide)*float(p.canopy)
                slider_slip=maxf(slider_slip,obj.position.distance_to(rest.origin+step))
                check(obj.basis.is_equal_approx(rest.basis),"sliding hood rotated")
            "dorsal brake":
                var moved:float=a.extension*p.surfaces[5]
                var expected:Basis=Basis(a.axis,-moved)*a.base.basis
                check(expected.is_equal_approx(obj.basis),"speedbrake hinge")
                var fixed:Transform3D=a.base
                for off in [-.117,.117]:
                    var v:Vector3=a.axis*off
                    brake_slip=maxf(brake_slip,(obj.transform*v).distance_to(fixed*v))
                hinges[obj.get_parent()]=obj
                travel_max.x=maxf(travel_max.x,moved)
            "brake piston":
                var base:=RIG.vec(meta.base)
                var panel:Node3D=hinges.get(obj.get_parent())
                check(panel!=null,"missing brake carrier")
                if panel==null:continue
                var eye:Vector3=panel.transform*RIG.vec(meta.eye)
                var gap:=eye.distance_to(base)
                smallest_stroke=minf(smallest_stroke,gap)
                longest_stroke=maxf(longest_stroke,gap)
                check(gap>meta.minLength and gap<meta.maxLength,"brake rod overlap")
                check(eye.distance_to(obj.position)<.0001,"brake rod offset")
                strokes+=1
                ram_samples+=1
            "landing lamp":
                travel_max.y=maxf(travel_max.y,float(p.lampAngle))
                var fitted:Basis=a.base.basis*Basis(Vector3.RIGHT,float(p.lampAngle))
                check(fitted.is_equal_approx(obj.basis),"headlamp hinge drift at constant extension")
                lamps+=1
            "variable nozzle":
                nozzles+=1
            "front fan":
                var shaft:=int(meta.shaft)
                var phi:float=p.coreAngles[engine] if shaft==2 else p.motors[engine][14]
                check(absf(wrapf(obj.rotation.z-phi,-PI,PI))<.0001,"compressor phase")
                if shaft==2:high+=1
                else:low+=1
            "wheel":
                index+=1
            "stabilator":
                var value:float=p.servos[0 if a.side<0 else 1][3]
                var bend:Transform3D=stage.rig._tail_bend(p,int(a.side))
                var expected:Basis=bend.basis*Basis(a.axis,value)*a.base.basis
                check(obj.basis.is_equal_approx(expected),"tailplane roll / pitch mismatch")
                check(obj.position.distance_to(bend*a.base.origin)<.0001,"tailplane displacement")
                swing+=1
    check(panels.size()==6 and hinges.size()==4 and strokes==4 and lamps==2 and nozzles==2,"mechanism counts")
    check(index==3 and swing==2,"support and tailplane counts")
    check(low==8 and high==12,"paired compressor and turbine stages")
    if panels.size()!=6:return
    for side in 2:
        var entry:Node3D=panels[side*3]
        var lengths:Array=entry.get_meta("motion").lengths
        for joint in 2:
            var inlet:Node3D=panels[side*3+joint]
            var next:Node3D=panels[side*3+joint+1]
            var delta:=inlet.to_global(Vector3.BACK*float(lengths[joint])).distance_to(next.global_position)
            ramp_slip=maxf(ramp_slip,delta)
            duct_samples+=1
        var branch:Dictionary=p.flapJets[side]
        travel_max.z=maxf(travel_max.z,branch.kgS)
        check(branch.valve>=0. and branch.valve<=1. and branch.kgS>=0. and branch.fraction<=.04601,"bleed range")

func sample(packet:Dictionary,phase:="travel")->void:
    super.sample(packet,phase)
    observe_joints(packet.own)
    for j in 3:main_force[j]=maxf(main_force[j],packet.state.gearLoad[j])
    if phase=="flight":
        crest.x=minf(crest.x,packet.state.nz)
        crest.y=maxf(crest.y,packet.state.nz)

func replay(cfg:Dictionary)->void:
    var first:=send({"op":"start","config":cfg})
    if not tape.begin(cfg,"flagon trial",false,"user://su15-validation","",int(first.hz)):check(false,"open tape");return
    for j in 48:
        var buttons:=[]
        if j==4:buttons=[["airbrake",1.]]
        if j==12:buttons=[["engine1",0.]]
        if j==24:buttons=[["gear",0.],["flaps",0.]]
        if j==41:buttons=[["airbrake",0.]]
        var cmd:={"op":"frame","steps":24,"archive":true,
            "axes":{"pitch":.034,"throttle":.675,"roll":.07*sin(j*.14)},"buttons":buttons}
        var encoded:String=sim.exchange(JSON.stringify(cmd,"",false,true))
        var row:Dictionary=JSON.parse_string(encoded)
        tape.capture(row,encoded,sim,cmd)
        sample(row,"isolation")
    tape.finish()
    if not tape.error.is_empty() or not tape.load_index(tape.path) or tape.ticks.size()!=48:
        check(false,"incomplete input file");return
    var before:Dictionary=send({"op":"observe"})
    for index in [47,0,11,12,34,26,4,47]:
        var row:Dictionary=tape.result(index).frame
        check(row.state.engines[0].run==(index<12),"engine command during seek")
        if index>=12:check(float(row.own.flapJets[0].kgS)<.000001,"unpowered duct on seek")
        stage.rig.restore_structure()
        stage.rig.load_field(row.recorded_fields[0])
        stage.rig.pose(row.own,row.state.time,row.state)
        observe_joints(row.own)
    check(send({"op":"observe"}).tick==before.tick,"replay advanced the live clock")
    send({"op":"start","config":tape.rerun_config()})
    for j in 48:
        var saved=tape.result(j)
        var again:=TAPE.rerun_step(sim,saved,true)
        for key in ["tick","state","own","members","debris"]:
            check(again.get(key)==saved.frame.get(key),"input rerun at %d / %s"%[j,key])
        check(sim.skin_field(0)==saved.frame.recorded_fields[0],"rerun stress field")
    tape.finish()
    print(TYPE," tape 48 frames, 8 seeks, 48 complete input reruns")

func run()->void:
    model=TYPE
    var cfg:={"aircraft":model,"runway":2,"scenario":0,"loadout":3,"fuel":.75,
        "physicsHz":480,"assist":false,"assistLevel":0,"weather":0,"seed":1516}
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if not stage.inspect(sim,cfg,model,0,profiles[model],"plan"):quit(3);return
    check(stage.rig.flight_deck!=null,"missing cockpit")
    motion=FileAccess.open(folder+model+".jsonl",FileAccess.WRITE)
    var f:=send({"op":"stand","config":cfg,"steps":2})
    sample(f,"clean")
    for k in 187:
        var gear:=1. if k<87 else 0.
        var move:=[["gear",gear],["airbrake",gear],["flaps",gear],["canopy",gear],["landing_lights",gear]] if k==0 or k==87 else []
        var axes:={"roll":sin(k*.093),"pitch":cos(k*.139),"yaw":1. if k<87 else -1.}
        sample(send({"op":"stand","steps":11,"axes":axes,"buttons":move}))
    for fuel in [.15,.75,1.]:
        var park:=cfg.duplicate()
        park.fuel=fuel
        f=send({"op":"stand","config":park,"parked":true,"steps":32})
        for j in 10:f=send({"op":"stand","steps":48})
        sample(f,"parked")
    for angle in [-7.,9.6]:
        var case:=cfg.duplicate()
        case.merge({"sandbox":1,"testHeight":4000.,"testSpeed":186.,"testPitch":angle})
        send({"op":"start","config":case})
        var sign_:float=signf(angle)
        for j in 38:
            var a:={"pitch":sign_*.31,"roll":.197,"yaw":.12,"throttle":.672}
            sample(send({"op":"frame","steps":10,"axes":a}),"flight")
    for bank in [.0,.74,-.74]:
        var arrival:=cfg.duplicate()
        arrival.merge({"sandbox":1,"testHeight":4.,"testSpeed":86.,"testPitch":3.8,
            "testSink":1.2,"testGear":true,"testPower":.47,"testBank":bank})
        send({"op":"start","config":arrival})
        for j in 45:sample(send({"op":"frame","steps":16}),"landing")
    var high:=cfg.duplicate()
    high.merge({"sandbox":1,"testHeight":11750.,"testSpeed":465.,"testPitch":1.5,"testPower":.93})
    send({"op":"start","config":high})
    for j in 36:sample(send({"op":"frame","steps":24,"axes":{"throttle":.811}}),"high")
    var low:=cfg.duplicate()
    low.merge({"sandbox":1,"testHeight":1690.,"testSpeed":108.,"testPitch":7.31,
        "testPower":.714,"testFlaps":1.,"testGear":true})
    replay(low)
    motion.close()
    check(ramp_slip<.00012 and slider_slip<.00012 and brake_slip<.00012,"mechanism closure")
    check(crest.x<0. and crest.y>1.45,"missing ascent or reversal")
    check(intake_max.x>.26 and intake_max.y>.027,"ram or auxiliary intake untested")
    check(travel_max.x>.831 and travel_max.y>1.215 and travel_max.z>.22,"unreached travel")
    print(TYPE," ",frames," poses, inlet ",duct_samples," brake ",ram_samples,
        " strokes ",Vector2(smallest_stroke,longest_stroke)," m, maximum inlet ",intake_max,
        " brake / lamp / bleed ",travel_max," g ",crest," wheel N ",main_force)
    print("Bearing / ramp / sliding hood / brake errors m ",max_slip," / ",ramp_slip," / ",slider_slip," / ",brake_slip)
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
