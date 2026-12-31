# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/gear_sweep.gd"
## Gear cycle in real flight. The stand moves all legs together. In the air
## every leg has its own jack, so the nose and main legs arrive at different
## times and doors have to follow their own leg. Lowers and raises the gear in
## level flight and writes <model>-transit.jsonl for tools/crossing.py plus
## <model>-transit.csv with time, speed, supply and travel of every leg.
## <model>-straight.jsonl holds the same frames without wing bending. Pylons and
## adapters follow the bent wing as nodes, its skin bends in the shader, and
## crossing.py sees only nodes. tools/transit_contacts.py compares the two.
## godot --path native -s res://tests/gear_transit.gd -- <ID>... [--shots seconds] [--speed m/s]
## Without --shots it runs headless.
var every:=0.
var speed:=105.
var stills:=0
var straight:FileAccess

func still(label:String,eye:Vector3,aim:Vector3)->void:
    stage.camera.set_perspective(35.,.016,170.)
    stage.camera.look_at_from_position(eye,aim)
    stage.repaint()
    for i in 3:await RenderingServer.frame_post_draw
    if stage.get_texture().get_image().save_png(folder+model+"-transit-"+label+".png")!=OK:push_error("save "+label)
    stills+=1

## The same frame twice: with the wing straight, then as flown. The flown pose
## comes last, so the pictures show it.
func record(packet:Dictionary)->bool:
    var flown:=motion
    var own:Dictionary=packet.own
    var rigid:=packet.duplicate()
    rigid.own=own.duplicate()
    rigid.own.erase("rails")
    motion=straight
    var ok:=sample(rigid)
    frames-=1
    motion=flown
    return ok and sample(packet)

func run()->void:
    var models:=PackedStringArray()
    var args:=OS.get_cmdline_user_args()
    var i:=0
    while i<args.size():
        if args[i]=="--shots":every=float(args[i+1]);i+=1
        elif args[i]=="--speed":speed=float(args[i+1]);i+=1
        else:models.append(args[i])
        i+=1
    stage.choose_backdrop(2)
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    for id in models:
        model=id
        if not profiles.has(model) or not stage.inspect(sim,{"loadout":0},model,0,profiles[model],"plan"):quit(3);return
        var air:RefCounted=ClassDB.instantiate("FlightRuntime")
        if not air.open(data):quit(2);return
        var contact:Array=profiles[model].contact_m
        var middle:=Vector3(0.,-.4*float(contact[0]),.5*(float(contact[1])+float(contact[2])))
        var reach:=float(contact[2])-float(contact[1])
        var main:=Vector3(float(contact[3]),-.5*float(contact[0]),float(contact[2]))
        var config:={"aircraft":model,"loadout":0,"scenario":0,"weather":0,"physicsHz":120}
        var trial:=config.merged({"sandbox":1,"testHeight":1500.,"testSpeed":speed,"testPower":.6,"testPitch":3.})
        config.airStart={"height":1500.,"speed":speed}
        var start:Dictionary=JSON.parse_string(air.exchange(JSON.stringify({"op":"start","config":config})))
        # Nobody works the gear lever of a type without a player seat. It flies
        # ten seconds with the gear up, for pylons, intakes and wing bending.
        var steps:=[1.,0.]
        var limit:=45.
        if not start.get("ok",false):
            steps=[-1.]
            limit=10.
            start=JSON.parse_string(air.exchange(JSON.stringify({"op":"start","config":trial})))
        if not start.get("ok",false):push_error(str(start.get("error","")));quit(4);return
        motion=FileAccess.open(folder+model+"-transit.jsonl",FileAccess.WRITE)
        straight=FileAccess.open(folder+model+"-straight.jsonl",FileAccess.WRITE)
        var log:=FileAccess.open(folder+model+"-transit.csv",FileAccess.WRITE)
        log.store_line("command,seconds,cas_mps,gear,legs")
        frames=0;stills=0
        var spread:=0.
        for command in steps:
            var clock:=0.
            var next:=0.
            var done:=false
            while clock<limit and not done:
                var request:={"op":"frame","steps":2,"axes":{"throttle":.6}}
                if clock==0. and command>=0.:request.buttons=[["gear",command]]
                var t:Dictionary=JSON.parse_string(air.exchange(JSON.stringify(request)))
                if not t.get("ok",false):push_error(str(t.get("error","")));quit(4);return
                clock+=2./120.
                var legs:Array=t.own.legs
                spread=maxf(spread,float(legs.max())-float(legs.min()))
                done=command>=0. and (legs.min()>=1. if command>0. else legs.max()<=0.)
                if not record(t):quit(4);return
                log.store_line("%d,%.4f,%.2f,%.5f,%s"%[int(command),clock,float(t.state.get("cas",t.state.get("casMps",0.))),float(t.own.gear)," ".join(legs.map(func(x):return "%.5f"%float(x)))])
                if every>0. and (clock>=next or done):
                    next+=every
                    var stem:="%s-%04d"%["down" if command>0. else "up",int(round(clock*100.))]
                    await still(stem+"-below",middle+Vector3(reach*.55,-reach*1.05,-reach*.55),middle)
                    await still(stem+"-main",main+Vector3(2.6,-1.5,-3.2),main)
            if command<0.:
                print(model," gear not cycled, flown ","%.2f"%clock," s")
                continue
            print(model," ","down" if command>0. else "up"," ","%.2f"%clock," s, complete ",done)
            if not done:quit(5);return
        motion.close();straight.close();log.close()
        print(model," transit samples ",frames," largest gap between legs ","%.3f"%spread," stills ",stills)
        air.close()
    stage.free()
    sim.close()
    await process_frame
    quit(0)
