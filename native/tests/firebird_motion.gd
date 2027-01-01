# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/movement.gd"
## Use real rig transforms on a hydraulic stand and in unassisted flight.
## The dedicated rendering script records the same stations visually.
const SWEEP=preload("res://tests/gear_sweep.gd")
var lowest:=1.
var highest:=0.
var flights:=0
var wings:FileAccess
var journal_error:=0.
var journal_count:=0

func measured(t:Dictionary,phase:="travel")->void:
    sample(t,phase)
    for action in stage.rig.actuators:
        if action.label!="stabilator":continue
        var arm:Node3D=action.node
        var rest:Transform3D=action.base
        var bend:Transform3D=stage.rig._tail_bend(t.own,int(action.side))
        var rest_pin:=rest.origin
        var angle:=float(t.own.servos[0 if action.side<0 else 1][3])
        check(arm.get_parent().get_meta("carries_elevator",false),"unsupported foreplane")
        check(arm.basis.is_equal_approx(Basis(action.axis,angle)*rest.basis),"foreplane angle")
        for end in [-.015,.053]:
            var pin:Vector3=action.axis*end
            journal_error=maxf(journal_error,(arm.global_transform*pin).distance_to(bend*(rest_pin+pin)))
        check(journal_error<.0001,"foreplane bearing slip")
        journal_count+=1
    check(stage.rig.rails_live,"no wing deformation field")
    for side in 2:
        var channels:={}
        for binding in stage.rig.wing_surfaces[side]:
            channels[int(binding[1])]=true
        check(channels.has(0) and channels.has(1) and channels.has(2),"unbound wing actuator")
        for station in 11:
            for edge in 2:
                for axis in 3:
                    var expected:float=t.own.rails[side][station*6+3*edge+axis]*.0001
                    var index:=(station+11*(2*side+edge))*4+axis
                    check(absf(stage.rig.displacements[index]-expected)<.00001,"rail transfer")
    wings.store_line(JSON.stringify({"frame":frames,"phase":phase,"nz":t.state.nz,
        "servos":t.own.servos,"rails":t.own.rails,"loads":t.own.loads,"intake":t.own.intake,
        "brakes":t.own.surfaces[5]}))

func capture(t:Dictionary)->bool:
    if t.is_empty():return false
    sample(t,"clean" if float(t.own.gear)<=.0005 else "travel")
    lowest=minf(lowest,t.own.gear)
    highest=maxf(highest,t.own.gear)
    return not failed

func request(payload:Dictionary)->Dictionary:
    var result:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(payload)))
    check(result.get("ok",false),str(result.get("error","bad response")))
    return result

func panel_state(t:Dictionary)->Dictionary:
    var cockpit=stage.rig.flight_deck
    cockpit.pose(t.state,t.own)
    var state:={}
    for item in cockpit.moving:
        var id:String=item.label
        if id=="rudder pedal":id+="L" if item.base.origin.x<0. else "R"
        state[id]=item.node.transform
    return state

func check_deck(cfg:Dictionary)->void:
    stage.rig.inside(true)
    var deck=stage.rig.flight_deck
    check(deck.metric and deck.instrument.chinese,"metric display")
    check(deck.displays.size()>=4 and deck.needles.size()>=4 and deck.collimator!=null,"cockpit instrument binding")
    request({"op":"start","config":cfg})
    var start:=request({"op":"frame","steps":8,"buttons":[["panel_lights",0],["nav_lights",0],["flaps",0]]})
    var rest:=panel_state(start)
    var input:=request({"op":"frame","steps":12,"axes":{"throttle":.955,"brake_left":.86},
        "buttons":[["trim",.76],["roll_trim",-.55],["yaw_trim",.67],["panel_lights",1],["nav_lights",1],["flaps",1]]})
    var changed:=panel_state(input)
    for label in ["stick pivot","trim hat","roll trim","pitch trim","yaw trim","rudder pedalL","rudder pedalR",
              "flap selector","throttle lever","switch backlight","switch navigationLights"]:
        check(changed.has(label) and not changed[label].is_equal_approx(rest[label]),"stationary control "+label)
    check(changed["rudder pedalL"].basis.get_euler().x<changed["rudder pedalR"].basis.get_euler().x,"toe brake side")
    var rewound:=panel_state(start)
    for label in rest:
        check(rewound[label].is_equal_approx(rest[label]),"rewind "+label)
    print("Cockpit ",deck.displays.size()," surfaces ",deck.needles.size()," needles ",rest.size()," controls")
    stage.rig.inside(false)

func check_escape(cfg:Dictionary)->void:
    var first:=request({"op":"start","config":cfg})
    var packet:=first
    for i in 3:
        packet=request({"op":"frame","buttons":[["eject",1]],"steps":30})
    var lifted:=false
    var clear:=false
    var handles:=0
    for i in 60:
        packet=request({"op":"frame","steps":4})
        var escape:Dictionary=packet.own.escape
        stage.rig.pose(packet.own,packet.state.time,packet.state)
        if escape.hoodAway and not escape.launched:clear=true
        if escape.launched:lifted=true
        for item in stage.rig.actuators:
            if item.label not in ["canopy hinge","ejection seat","crew member"]:continue
            var away:bool=escape.hoodAway if item.label=="canopy hinge" else escape.launched
            check(item.node.visible!=away,"escape visibility "+item.label)
            handles+=1
    check(handles==180 and clear and lifted,"canopy and seat sequence")
    stage.rig.pose(first.own,first.state.time,first.state)
    for item in stage.rig.actuators:
        if item.label in ["canopy hinge","ejection seat","crew member"]:
            check(item.node.visible,"missing after escape rewind "+item.label)
    print("Escape hood clear before launch, seat and pilot restored")

func run()->void:
    stage.choose_backdrop(2)
    model="J-10A"
    var cfg:={"aircraft":model,"loadout":3,"assist":false,"assistLevel":0,"scenario":0,"weather":0}
    var charts:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if not stage.inspect(sim,cfg,model,0,charts[model],"plan"):quit(3);return
    check(is_equal_approx(stage.rig.flight_deck.instrument.metric_fuel_scale_kg,
        float(charts[model].fuel_capacity_kg)),"fuel scale")
    motion=FileAccess.open(folder+model+"-sweep.jsonl",FileAccess.WRITE)
    var t:Dictionary=stage.frame
    capture(t)
    t=SWEEP.seek(sim,model,t,1.,capture)
    if t.is_empty():quit(4);return
    t=SWEEP.seek(sim,model,t,0.,capture)
    if t.is_empty():quit(4);return
    motion.close()
    print("Gear travel ",frames," samples ",lowest," to ",highest)
    check(lowest<=.0005 and highest>=.9995,"gear range")
    frames=0
    motion=FileAccess.open(folder+model+".jsonl",FileAccess.WRITE)
    wings=FileAccess.open(folder+model+"-wings.jsonl",FileAccess.WRITE)
    var maximum_canard:=0.
    var maximum_yaw:=0.
    for k in 204:
        var buttons:=[]
        if k==0:buttons=[["gear",1],["canopy",1],["airbrake",1],["flaps",1],["landing_lights",1]]
        if k==101:buttons=[["gear",0],["canopy",0],["airbrake",0],["flaps",0]]
        t=request({"op":"stand","axes":{"pitch":sin(k*.068),"roll":cos(k*.047),"yaw":cos(k*.072)},
            "buttons":buttons,"steps":14})
        maximum_canard=maxf(maximum_canard,absf(t.own.servos[0][3]))
        maximum_yaw=maxf(maximum_yaw,absf(t.own.servos[0][4]))
        measured(t)
    check(maximum_canard>.08 and maximum_yaw>.08,"inactive canard or rudder")
    t=request({"op":"stand","axes":{"pitch":0.,"roll":0.,"yaw":0.},"steps":48})
    measured(t,"clean")
    var range_g:=Vector2(1.,1.)
    for sign_ in [-1.,1.]:
        var state:=request({"op":"start","config":cfg})
        for k in 32:
            state=request({"op":"frame","steps":12,"axes":{"pitch":sign_*.75,"roll":.16,"yaw":.185,"throttle":.86}})
            measured(state,"flight")
            range_g.x=minf(range_g.x,state.state.nz)
            range_g.y=maxf(range_g.y,state.state.nz)
            flights+=1
    # The free hydraulic stand carries no wheel contact feedback. Check
    # steering with a running engine on a real surface in the ground FDM.
    var taxi:=cfg.duplicate()
    taxi.scenario=2
    request({"op":"start","config":taxi})
    for sign_ in [-1.,1.]:
        for k in 24:
            t=request({"op":"frame","steps":12,"buttons":[["parking",0]],
                "axes":{"yaw":sign_*.8,"throttle":.10}})
            check(t.state.wow and minf(t.own.compression[1],t.own.compression[2])>.03,"unloaded main wheel")
            measured(t,"taxi")
        check(sign_*float(t.own.noseSteer)>.28 and absf(t.own.wheel[0])>.003,"inactive nose steering")
    motion.close()
    wings.close()
    check(DirAccess.copy_absolute(folder+model+".jsonl",folder+model+"-controls.jsonl")==OK,"actuator trace")
    check(range_g.x<.4 and range_g.y>1.7,"loaded flight did not diverge")
    for name_ in ["rudder","stabilator","gear swing","wheel","flap","aileron","leading edge","canopy hinge",
                  "dorsal brake","brake cylinder","brake piston","variable nozzle","inlet cowl","front fan","runway lens"]:
        check(kinds.has(name_),"missing "+name_)
    check_deck(cfg)
    check_escape(cfg)
    check(journal_count==frames*2,"missing foreplane bearing samples")
    print("Foreplane journals ",journal_count," peak loaded slip m ",journal_error)
    print("J-10A ",frames," poses, ",flights," loaded, nz ",range_g," foreplane ",maximum_canard,
          " rudder ",maximum_yaw," bearing slip m ",max_slip," actuators ",kinds.keys())
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
