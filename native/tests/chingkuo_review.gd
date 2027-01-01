# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/movement.gd"
## Repeatable production A-series poses under the normal flight runtime.
const SWEEP=preload("res://tests/gear_sweep.gd")
const ID:="F-CK-1A"
const FULL:=[28,28,31,31,29,29,30,30]
const AIM:=Vector3(0.,.545,-1.364)
const PILOT:=Vector3(0.,.636,-3.677)

func call_sim(q:Dictionary)->Dictionary:
    var f:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(q)))
    check(f.get("ok",false),str(f.get("error","bad response")))
    return f

func place(f:Dictionary)->void:
    stage.rig.restore_structure()
    stage.rig.load_field(sim.skin_field(0))
    stage.rig.pose(f.own,float(f.state.time),f.state)
    stage.repaint()

func take(tag:String,eye:Vector3,aim:Vector3,fov:=39.,width:=0.,up:=Vector3.UP)->void:
    var cam:=stage.camera
    if width>0.:cam.set_orthogonal(width*stage.size.y/stage.size.x,.019,98.)
    else:cam.set_perspective(fov,.013,132.)
    cam.look_at_from_position(eye,aim,up)
    cam.force_update_transform()
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    for i in 5:await RenderingServer.frame_post_draw
    var image:=stage.get_texture().get_image()
    check(image.save_png(folder+tag+".png")==OK,"cannot save "+tag)
    print("IDF ",tag," ",image.get_size())

func outside(initial:Dictionary)->void:
    var down:=SWEEP.seek(sim,ID,initial,1.)
    check(down.own.legs.min()>.999,"no downlock")
    place(down)
    await take("park",AIM+Vector3(21,0,0),AIM,39.,15.23)
    await take("nose-gear",Vector3(-1.842,-1.143,-5.611),Vector3(0.,-1.013,-4.639),34.)
    await take("main-gear",Vector3(2.483,-1.069,-1.571),Vector3(.961,-.833,.189),41.)
    await take("windshield",Vector3(-2.88,.893,-5.762),PILOT+Vector3(0.,-.224,-.087),38.)
    for i in 55:
        down=call_sim({"op":"stand","steps":12,"buttons":[["canopy",1],["airbrake",1],["gear",1]]})
        if down.own.canopy>.998:break
    check(down.own.canopy>.99 and down.own.legs.min()>.99,"open canopy")
    place(down)
    await take("hood-open",Vector3(3.625,1.257,-5.522),Vector3(0.,1.025,-3.411),42.)
    await take("brakes",Vector3(-3.02,1.214,6.877),Vector3(-.988,.123,4.864),41.)
    for i in 55:
        down=call_sim({"op":"stand","steps":12,"buttons":[["canopy",0],["airbrake",0],["gear",1]]})
        if down.own.canopy<.001:break
    var half:=SWEEP.seek(sim,ID,down,.5)
    place(half)
    await take("half",Vector3(2.776,-3.113,-1.632),Vector3(.344,-.434,.208),46.)
    var stowed:=SWEEP.seek(sim,ID,half,0.)
    check(stowed.own.legs.max()<.001 and stowed.own.canopy<.001,"clean configuration")
    place(stowed)
    await take("profile",AIM+Vector3(21,0,0),AIM,39.,15.23)
    await take("port",AIM+Vector3(-21,0,0),AIM,39.,15.23)
    await take("front",Vector3(0.,.72,-22.),Vector3(0.,.72,0.),39.,10.42)
    await take("rear",Vector3(0.,.72,22.),Vector3(0.,.72,0.),39.,10.42)
    await take("top",Vector3(0.,25.,-1.364),Vector3(0.,0.,-1.364),39.,16.67,Vector3.BACK)
    await take("bottom",Vector3(0.,-25.,-1.364),Vector3(0.,0.,-1.364),39.,16.67,Vector3.FORWARD)
    await take("inlet",Vector3(1.678,-.461,-4.485),Vector3(.907,-.12,-2.086),34.)
    await take("jet-pipes",Vector3(.093,.119,8.33),Vector3(0.,.114,5.15),36.)
    await take("carrier",Vector3(.05,-4.715,.143),Vector3(0.,-.593,.107),39.,6.,Vector3.FORWARD)
    await take("pass",Vector3(11.953,3.223,-13.556),Vector3(0.,.165,-2.622),31.)
    stage.rig.inspect(5)
    await take("core",Vector3(10.348,4.431,-7.649),Vector3(0.,.231,-1.741),41.)
    stage.rig.inspect(0)
    var armed:={"aircraft":ID,"stations":FULL,"fuel":.61,"externalFuel":.75}
    var loaded:=call_sim({"op":"stand","config":armed,"parked":true})
    check(loaded.own.mounts.size()==8 and absf(loaded.own.externalFuelKg-1233.585)<.001,"eight carriers")
    place(loaded)
    await take("loaded",Vector3(5.36,-.667,-15.513),Vector3(0.,.127,-2.468),32.)
    await take("belly",Vector3(-6.507,-7.148,-8.833),Vector3(0.,-.195,-1.807),41.)
    await take("tanks",Vector3(21.,.427,-1.36),Vector3(0.,.427,-1.36),39.,15.23)

func read_controls(f:Dictionary)->Dictionary:
    var result:={}
    var deck=stage.rig.flight_deck
    deck.pose(f.state,f.own)
    for action in deck.moving:
        var label:String=action.label
        if label=="rudder pedal":label+="-L" if action.base.origin.x<0. else "-R"
        if label=="throttle lever":label+=str(action.engine)
        result[label]=deck.global_transform.affine_inverse()*action.node.global_transform
    return result

func cockpit()->void:
    var rig=stage.rig
    if not is_instance_valid(rig.flight_deck):
        check(false,"missing cockpit")
        return
    var deck=rig.flight_deck
    var start:=call_sim({"op":"start","config":{"aircraft":ID,"scenario":0,"physicsHz":480,
        "assist":false,"weather":0,"seed":82,"loadout":0}})
    check(start.hz==480 and start.state.engines.size()==2,"trial clock or engine count")
    var standby:=call_sim({"op":"frame","steps":8,"buttons":[["panel_lights",0],["nav_lights",0],["flaps",0]]})
    rig.inside(true)
    stage.camera.cull_mask=1|4
    var lamp:=OmniLight3D.new()
    lamp.light_cull_mask=4
    lamp.omni_range=2.
    lamp.light_energy=.163
    lamp.omni_attenuation=1.23
    lamp.light_color=Color("fff8ed")
    lamp.position=rig.eye+Vector3(0.,-.16,-.079)
    stage.add_child(lamp)
    check(rig.eye.is_equal_approx(PILOT) and deck.chingkuo_panel and not deck.metric,"pilot datum or scales")
    check(deck.needles.size()>=12 and deck.displays.size()==4,"instrument count")
    check(deck.auxiliary_windows.size()==4,"independent standby horizon, flow windows and caution matrix")
    check(standby.state.get("standbyGyro",{}).get("mounted",false),"standby instrument disconnected")
    check(deck.leg_lamps.size()==3,"main and nose locking indications are separate")
    var circuits=preload("res://idf_instruments.gd")
    var readings:Dictionary=circuits.sources(standby.state,standby.own)
    check(readings.size()==27 and not readings.CABIN,"spurious cabin alarm or incomplete legends")
    var loss:Dictionary=standby.state.duplicate(true)
    loss.pressure[0]=0.
    loss.pressure[1]=1.
    loss.electrical["drive"]=[0.,1.]
    loss.tanks[2].wallKgS=.8
    var alive:Dictionary=circuits.sources(loss,standby.own)
    check(alive["L GEN"] and not alive["R GEN"] and alive["HYD A"] and not alive["HYD B"] and alive.LEAK,"independent faults")
    check(circuits.flow_lb_h({"flow":100.})==220,"flow windows must read pounds per hour")
    place(standby)
    var neutral:=read_controls(standby)
    check(neutral["stick pivot"].origin.x>.2 and neutral["throttle lever0"].origin.x<-.2,"side controls")
    await take("eye",PILOT,PILOT+Vector3(0.,-.187,-1.),60.)
    await take("panel",PILOT,PILOT+Vector3(0.,-.437,-.672),49.)
    var changed:=call_sim({"op":"frame","steps":12,"buttons":[["trim",.82],["roll_trim",-.65],["yaw_trim",.71],
        ["panel_lights",1],["nav_lights",1],["flaps",1],["gear",1]],
        "axes":{"pitch":.73,"roll":-.42,"yaw":.62,"throttle":.82,"split":.53,"brake_left":.88}})
    place(changed)
    var state:=read_controls(changed)
    for action in ["stick pivot","trim hat","pitch trim","roll trim","yaw trim","rudder pedal-L","rudder pedal-R",
            "throttle lever0","throttle lever1","flap selector","switch backlight","switch navigationLights"]:
        check(state.has(action) and not state[action].is_equal_approx(neutral[action]),"no motion "+action)
    check(state["rudder pedal-L"].basis.get_euler().x<state["rudder pedal-R"].basis.get_euler().x,"left toe")
    check(state["throttle lever0"].basis.get_euler().x>state["throttle lever1"].basis.get_euler().x,"split thrust")
    await take("stick",PILOT,PILOT+Vector3(.341,-.413,-.301),46.)
    await take("throttle",PILOT,PILOT+Vector3(-.34,-.39,-.166),59.)
    await take("pedals",PILOT,PILOT+Vector3(0.,-.687,-.433),58.)
    var replay:=read_controls(standby)
    for key in neutral:check(neutral[key].is_equal_approx(replay[key]),"seek "+key)
    print("IDF cockpit ",deck.needles.size()," needles, ",deck.displays.size()," display surfaces, ",neutral.size()," controls")
    lamp.queue_free()
    rig.inside(false)

func run()->void:
    model=ID
    folder=ProjectSettings.globalize_path("res://../build/pictures/chingkuo/")
    DirAccess.make_dir_recursive_absolute(folder)
    stage.size=Vector2i(1440,900)
    stage.choose_backdrop(2)
    stage.component_lighting()
    stage.studio.environment.tonemap_exposure=.672
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if not stage.inspect(sim,{"loadout":3,"fuel":.6},ID,0,fleet[ID],"guide"):
        quit(2)
        return
    if not "--pit" in OS.get_cmdline_user_args():await outside(stage.frame)
    await cockpit()
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
