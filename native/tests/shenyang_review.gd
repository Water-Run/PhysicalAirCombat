# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Direction, clearance and instrument tests for the J-8I. Run under its
## registered AI classification using stand and isolated trial operations.
const ID:="J-8I"
const STAGE=preload("res://bay.gd")
const SWEEP=preload("res://tests/gear_sweep.gd")
var bay:=STAGE.new()
var engine:RefCounted
var path:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/shenyang")
var failed:=false
var lamp:OmniLight3D

func _initialize()->void:
    call_deferred("_run")

func _check(ok:bool,why:String)->void:
    if not ok:
        failed=true
        push_error(why)

func _call(query:Dictionary)->Dictionary:
    var packet:Dictionary=JSON.parse_string(engine.exchange(JSON.stringify(query)))
    _check(packet.get("ok",false),"flight operation failed "+str(packet.get("error","")))
    return packet

func _paint(f:Dictionary)->void:
    bay.rig.restore_structure()
    bay.rig.load_field(engine.skin_field(0))
    bay.rig.pose(f.own,float(f.state.time),f.state)
    bay.repaint()

func _take(name:String,eye:Vector3,at:Vector3,width:=0.,fov:=36.,up:=Vector3.UP)->void:
    var cam:=bay.camera
    if width>0.:cam.set_orthogonal(width*bay.size.y/bay.size.x,.02,125.)
    else:cam.set_perspective(fov,.012,118.)
    cam.look_at_from_position(eye,at,up)
    cam.force_update_transform()
    bay.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    for i in 5:await RenderingServer.frame_post_draw
    var pic:=bay.get_texture().get_image()
    _check(pic.save_png(folder+"/"+name+".png")==OK,"failed capture "+name)
    print("Shenyang ",name," ",pic.get_size())

func _outside(f:Dictionary)->void:
    bay.rig.inside(false)
    _paint(f)
    const CENTRE:=Vector3(0.,.711,-1.16)
    await _take("park",CENTRE+Vector3(31.,0.,0.),CENTRE,23.)
    await _take("nose-quarter",Vector3(-8.91,-1.35,-18.111),Vector3(0.,0.,-3.222),0.,42.)
    await _take("tail-quarter",Vector3(-5.924,.789,14.165),Vector3(0.,.64,4.753),0.,48.)
    await _take("nose",Vector3(-1.16,-.274,-11.302),Vector3(0.,0.,-9.327),0.,42.)
    await _take("wheels",Vector3(4.488,-1.394,-2.633),Vector3(1.293,-.849,1.265),0.,38.)
    await _take("canopy",Vector3(3.691,1.71,-7.935),Vector3(0.,.676,-6.367),0.,36.)
    var half:=SWEEP.seek(engine,ID,f,.5)
    _paint(half)
    await _take("doors-half",Vector3(2.773,-4.238,3.559),Vector3(.42,-.303,1.23),0.,48.)
    var clean:=SWEEP.seek(engine,ID,half,0.)
    _paint(clean)
    _check(clean.own.legs.max()<.001,"wheel not stowed")
    await _take("side",CENTRE+Vector3(31.,0.,0.),CENTRE,23.)
    await _take("port",CENTRE+Vector3(-31.,0.,0.),CENTRE,23.)
    await _take("front",Vector3(0.,1.14,-32.),Vector3(0.,1.14,0.),10.42)
    await _take("rear",Vector3(0.,1.14,32.),Vector3(0.,1.14,0.),10.42)
    await _take("roof",Vector3(0.,31.,-1.16),Vector3(0.,0.,-1.16),23.,36.,Vector3.BACK)
    await _take("underside",Vector3(0.,-31.,-1.16),Vector3(0.,0.,-1.16),23.,36.,Vector3.FORWARD)
    await _take("seals",Vector3(0.,-4.071,1.151),Vector3(0.,-.181,1.221),0.,45.,Vector3.FORWARD)
    await _take("aft",Vector3(.067,.238,10.944),Vector3(0.,.206,6.775),0.,35.)
    await _take("cruise",Vector3(13.916,4.567,-18.236),Vector3(.0,.23,-3.124),0.,32.)
    bay.rig.inspect(5)
    await _take("frames",Vector3(-17.225,6.873,-9.692),Vector3(0.,.3,-1.16),0.,39.)
    bay.rig.inspect(0)

func _positions(f:Dictionary)->Dictionary:
    var map:={}
    var cabin=bay.rig.flight_deck
    cabin.pose(f.state,f.own)
    for motion in cabin.moving:
        var name:String=motion.label
        if name=="throttle lever":name+=str(motion.engine)
        if name=="rudder pedal":name+="R" if motion.base.origin.x>0. else "L"
        map[name]=motion.node.transform
    return map

func _flight_readouts(packet:Dictionary)->void:
    var deck=bay.rig.flight_deck
    var state:Dictionary=packet.state.duplicate()
    state.merge(packet.state.get("indicated",{}),true)
    _check(deck.symbology.chinese and deck.symbology.mig,"non-metric flight display")
    var scales:={"ias":float(state.cas)*3.6/100.,"alt":float(state.altitude)/100.,
        "vsi":float(state.climb)/10.,"fuel":float(state.fuel)/100.,"mach":float(state.mach)*10.}
    for i in 2:
        scales["oil"+str(i)]=float(state.engines[i].oil)*.6894757
        scales["rpm"+str(i)]=float(state.engines[i].n2)
        scales["egt"+str(i)]=float(state.engines[i].egt)/100.
    for hand in deck.needles:
        var name:String=hand.dial.key
        if not scales.has(name):continue
        var shown:float=deck.value(hand.dial,state,packet.own,hand.minor)
        _check(is_equal_approx(shown,float(scales[name])),"scale "+name)
        scales.erase(name)
    _check(scales.is_empty(),"missing gauge "+str(scales.keys()))
    print("Shenyang cockpit indications ",snappedf(float(state.cas)*3.6,.1)," km/h, ",snappedf(float(state.altitude),.1)," m")

func _inlet_trials()->void:
    var cfg:={"aircraft":ID,"sandbox":1,"testHeight":1500.,"testGear":false,"testPitch":1.,"testSink":0.,
        "weather":0,"loadout":0,"centerTank":27,"externalFuel":.75,"fuel":.575,"physicsHz":480,
        "weatherSeed":20,"seed":82}
    var series:=[]
    for trial in ["slow","fast","cold"]:
        cfg.testSpeed=180. if trial=="fast" else 35.
        cfg.testCold=trial=="cold"
        var start:=_call({"op":"start","config":cfg})
        var pose:=start
        for i in 24:pose=_call({"op":"frame","steps":12})
        _paint(pose)
        var measured:=[-1.,-1.]
        for a in bay.rig.actuators:
            if a.label!="inlet cowl":continue
            var side:float=-1. if int(a.engine)==0 else 1.
            var turn:float=-side*a.node.rotation.z
            measured[a.engine]=turn
            _check(absf(turn-float(pose.own.intake[a.engine][3][0]))<.001,"inlet hinge "+trial+str(a.engine))
            var tip:Vector3=a.node.transform*Vector3(0.,-.292,0.)
            _check(side*(tip.x-a.base.origin.x)<.0001,"inlet opened outwards "+trial)
        var transfer:float=start.own.externalFuelKg-pose.own.externalFuelKg
        var debit:float=start.state.mass-pose.state.mass
        var fuel:float=start.state.fuel+transfer-pose.state.fuel
        _check(absf(debit-fuel)<.025,"inner and external inventory "+trial)
        _check(is_zero_approx(transfer) if cfg.testCold else transfer>0.,"pressure transfer "+trial)
        print("Shenyang ",trial," inlet radians ",measured," transfer kg ",transfer," burn kg ",debit)
        series.append(measured)
        await _take("cowl-"+trial,Vector3(1.33,-.251,-4.488),Vector3(.74,.051,-3.876),0.,37.)
    for i in 2:
        _check(series[0][i]>series[1][i] and series[0][i]>series[2][i] and minf(series[1][i],series[2][i])>=0.,
            "auxiliary intake response "+str(i))

func _run()->void:
    engine=ClassDB.instantiate("FlightRuntime")
    if engine==null or not engine.open(path):
        quit(2)
        return
    DirAccess.make_dir_recursive_absolute(folder)
    root.add_child(bay)
    bay.size=Vector2i(1440,900)
    bay.choose_backdrop(2)
    bay.component_lighting()
    bay.studio.environment.tonemap_exposure=.681
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    if not bay.inspect(engine,{"loadout":3,"fuel":.75},ID,0,fleet[ID],"guide"):
        quit(3)
        return
    _check(bay.frame.own.id==ID and bay.frame.own.motors.size()==2,"wrong model or engine count")
    var gear:=SWEEP.seek(engine,ID,bay.frame,1.)
    if not "--pit" in OS.get_cmdline_user_args():
        await _outside(gear)
        var config:={"aircraft":ID,"loadout":0,"centerTank":27,"externalFuel":.75,"fuel":.5}
        var fit:=_call({"op":"loadout","config":config})
        _check(fit.centerTank==27 and fit.stations==[12.,12.,12.,12.,0.,0.],"incompatible J-8I rails")
        _check(absf(fit.mass[0]+fit.mass[1]-833.)<.001,"external mass")
        var wet:=_call({"op":"stand","config":config,"parked":true})
        _check(wet.own.mounts.size()==7 and wet.own.centerTank==27 and absf(wet.own.externalFuelKg-474.)<.01,
            "tank missing from stand")
        _paint(wet)
        await _take("loaded",Vector3(21.,.394,-1.16),Vector3(0.,.394,-1.16),23.)
        await _take("loaded-quarter",Vector3(10.,-4.74,-18.011),Vector3(0.,-.287,-3.39),0.,37.)
        await _take("loaded-belly",Vector3(-.012,-13.66,.187),Vector3(0.,-.659,.191),0.,47.,Vector3.FORWARD)
        bay.rig.inspect(5)
        _paint(wet)
        _check(bay.rig.parts[30]!=null and bay.rig.parts[30].visible,"centre support hidden")
        await _take("wet-core",Vector3(-6.32,-2.824,-3.786),Vector3(0.,-.828,.25),0.,43.)
        bay.rig.inspect(0)
        var raised:=wet
        for i in 80:
            raised=_call({"op":"stand","steps":12,"buttons":[["canopy",1]]})
            if raised.own.canopy>.997:break
        print("Shenyang open hood ",raised.own.canopy," legs ",raised.own.legs)
        _check(raised.own.canopy>.97 and raised.own.legs.min()>.99,"parked hood state")
        _paint(raised)
        await _take("loaded-open",Vector3(21.,.394,-1.16),Vector3(0.,.394,-1.16),23.)
        await _take("rim-open",Vector3(3.691,1.71,-7.935),Vector3(0.,.998,-6.367),0.,36.)
    var profile:={"aircraft":ID,"scenario":0,"sandbox":1,"testHeight":2100.,"testSpeed":194.,
        "testGear":false,"testPitch":3.,"testSink":0.,"weather":0,"loadout":3,"assist":false,
        "assistLevel":0,"fuel":.75,"physicsHz":480,"weatherSeed":2026,"seed":82}
    var body:=_call({"op":"start","config":profile})
    if failed:quit(2);return
    _check(body.hz==480 and body.own.motors.size()==2,"trial frequency or engines")
    if is_instance_valid(bay.rig.flight_deck):
        bay.rig.inside(true)
        lamp=OmniLight3D.new()
        lamp.light_cull_mask=4
        lamp.omni_range=2.
        lamp.light_energy=.16
        lamp.omni_attenuation=1.22
        lamp.light_color=Color("fff8ec")
        bay.add_child(lamp)
        var eye:=bay.rig.eye
        lamp.position=eye+Vector3(0.,-.16,-.1)
        bay.camera.cull_mask=1|4
        var airborne:=_call({"op":"frame","steps":8})
        _paint(airborne)
        _flight_readouts(airborne)
        var before:=_call({"op":"stand","config":{"aircraft":ID,"loadout":3},"steps":8,
            "buttons":[["panel_lights",0],["nav_lights",0],["flaps",0]]})
        await _take("pit-eye",eye,eye+Vector3(0,-.18,-1.),0.,62.)
        await _take("pit-board",eye,eye+Vector3(0.,-.457,-.644),0.,49.)
        var cabin=bay.rig.flight_deck
        _check(cabin.finback_panel and cabin.metric and cabin.instrument.chinese,"cockpit language or scale")
        _check(cabin.needles.size()>=16 and cabin.displays.size()==3,"missing instruments")
        var neutral:=_positions(before)
        var changed:=_call({"op":"stand","steps":12,"axes":{"pitch":.67,"roll":-.32,"yaw":.61},
            "buttons":[["trim",.52],["roll_trim",-.46],["yaw_trim",.67],["panel_lights",1],["nav_lights",1],["flaps",1]]})
        # The maintenance stand locks its throttle. Exercise the two
        # levers and toe inputs as a labelled display fixture only.
        var fixture:=changed.duplicate(true)
        fixture.state.engines[0].lever=.25
        fixture.state.engines[1].lever=.84
        fixture.state.pedal=[.77,.0]
        var active:=_positions(fixture)
        for name in ["stick pivot","trim hat","pitch trim","roll trim","yaw trim","rudder pedalL","rudder pedalR",
                "switch navigationLights","switch backlight","flap selector","throttle lever0","throttle lever1"]:
            _check(active.has(name) and not active[name].is_equal_approx(neutral[name]),"stationary "+name)
        _check(active["rudder pedalL"].basis.get_euler().x<active["rudder pedalR"].basis.get_euler().x,"toe brake fixture")
        _check(active["throttle lever0"].basis.get_euler().x>active["throttle lever1"].basis.get_euler().x,"throttle split")
        await _take("pit-controls",eye,eye+Vector3(0.,-.597,-.412),0.,60.)
        await _take("pit-throttles",eye,eye+Vector3(-.346,-.615,-.157),0.,57.)
        await _take("pit-starboard",eye,eye+Vector3(.398,-.579,-.083),0.,59.)
        var reset:=_positions(before)
        for key in neutral:_check(reset[key].is_equal_approx(neutral[key]),"rewind "+key)
        print("Shenyang cockpit ",cabin.needles.size()," gauge hands, ",cabin.displays.size()," scope apertures, ",active.size()," controls")
        bay.rig.inside(false)
        lamp.queue_free()
    else:_check(false,"cockpit missing")
    if not "--pit" in OS.get_cmdline_user_args():await _inlet_trials()
    var loads:=[]
    for sign_ in [-1.,1.]:
        # AI trials accept initial conditions, not manual pilot axes.
        # Alter only initial incidence and read the signed load at the
        # corresponding step, without changing the seat's classification.
        profile.testPitch=sign_*8.
        _call({"op":"start","config":profile})
        var peak:=0.
        var moment:=0.
        var packet:Dictionary
        for i in 3:packet=_call({"op":"frame","steps":12})
        peak=float(packet.state.nz)
        moment=float(packet.state.sectionLoads[0])
        _paint(packet)
        await _take("pull" if sign_>0. else "push",Vector3(12.6,-5.082,-17.847),Vector3(0.,.23,-2.374),0.,35.)
        loads.append([peak,moment])
    print("Shenyang initial pitch -8 / +8 deg at tick 36 [nz, root Nm] ",loads)
    _check(loads[0][0]<0. and loads[1][0]>0. and loads[0][1]*loads[1][1]<0.,"load or bending sign")
    bay.free()
    engine.close()
    await process_frame
    quit(1 if failed else 0)
