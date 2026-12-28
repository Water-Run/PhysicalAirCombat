# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Fixed view and travel audit for the J-10A. The base studio supplies
## lighting and a real offscreen rendering viewport. No screenshot is
## accepted from the headless dummy renderer.
const MOTION=preload("res://tests/gear_sweep.gd")
var flight:Dictionary
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    return JSON.parse_string(simulator.exchange(JSON.stringify(msg)))

func pose(sample:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(sample.own,sample.state.time,sample.state)

func shoot()->void:
    if DisplayServer.get_name()=="headless":
        push_error("Capture requires a dedicated graphics device")
        quit(2)
        return
    var tag:="firebird" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open("J-10A",true):quit(3);return
    var cfg:={"aircraft":"J-10A","weather":0,"scenario":0,"loadout":3,"assist":false,"assistLevel":0}
    var packet:=request({"op":"stand","config":cfg,"steps":2})
    if not packet.get("ok",false):quit(4);return
    pose(packet)
    var centre:=Vector3(0.,.42,-1.0269)
    await snap("side-left",centre+Vector3(-23.,0.,0.),centre,34.,10.74)
    await snap("side-right",centre+Vector3(23.,0.,0.),centre,34.,10.74)
    await snap("top",centre+Vector3(0.,26.,0.),centre,34.,17.72)
    await snap("bottom",centre+Vector3(0.,-25.,0.),centre,34.,17.72)
    await snap("front",Vector3(0.,.908,-21.),Vector3(0.,.908,0.),34.,6.38)
    await snap("rear",Vector3(0.,.908,20.),Vector3(0.,.908,0.),34.,6.38)
    await snap("overview",Vector3(-14.,5.72,-15.1),Vector3(0.,.1,-.94),32.)
    await snap("rear-quarter",Vector3(13.,3.27,15.8),Vector3(0.,.485,-.72),32.)
    await snap("belly-quarter",centre+Vector3(-23.,-9.42,6.19),centre,34.,11.86)
    await snap("root-clean",Vector3(-4.883,-2.763,-.889),Vector3(-.783,-.441,.17),30.)
    await snap("nose",Vector3(-5.53,1.43,-9.06),Vector3(0.,.367,-5.58),37.)
    await snap("hood",Vector3(-4.44,1.74,-4.83),Vector3(0.,.805,-4.912),30.)
    await snap("inlet",Vector3(-.52,-1.219,-7.768),Vector3(0.,-.439,-5.056),25.)
    await snap("exhaust",Vector3(.011,.24,8.684),Vector3(0.,.086,5.691),35.)
    await snap("tail",Vector3(-2.665,-1.83,9.69),Vector3(0.,.153,4.864),37.)
    for fraction in [0.,.12,.26,.40,.54,.68,.82,1.]:
        packet=MOTION.seek(simulator,"J-10A",packet,fraction)
        if packet.is_empty():quit(5);return
        pose(packet)
        var label:="%03d"%roundi(100*fraction)
        await snap("gear-main-"+label,Vector3(3.21,-2.82,-1.36),Vector3(.733,-.663,-.116),39.)
        await snap("gear-below-"+label,Vector3(.005,-3.95,-.09),Vector3(.005,-.295,-.09),31.,3.24)
        await snap("gear-nose-"+label,Vector3(-2.418,-1.793,-4.468),Vector3(0.,-.815,-3.475),39.)
    await snap("gear-down",centre+Vector3(-21.,0.,0.),centre,34.,10.74)
    for i in 17:
        packet=request({"op":"stand","buttons":[["airbrake",1.],["canopy",1.],["flaps",1.]],"steps":48})
        if i in [3,8,16]:
            pose(packet)
            await snap("brakes-%02d"%i,Vector3(-2.93,2.129,7.26),Vector3(0.,.411,4.416),35.)
            await snap("hood-open-%02d"%i,Vector3(-4.815,1.72,-6.035),Vector3(0.,1.24,-4.88),44.)
            await snap("brakes-below-%02d"%i,Vector3(-1.375,-2.737,7.336),Vector3(-.146,-.537,4.466),33.)
    rig.inspect(5)
    await snap("inside",Vector3(-15.167,2.194,-4.773),Vector3(0.,.146,-.877),36.)
    rig.inspect(0)
    for fuel in [0.,.75,1.]:
        var parked:=cfg.duplicate()
        parked.fuel=fuel
        var standing:=request({"op":"stand","config":parked,"parked":true,"steps":48})
        for i in 23:standing=request({"op":"stand","steps":48})
        if not standing.get("ok",false):quit(6);return
        pose(standing)
        print("Parked ",fuel," stroke ",standing.own.compression)
        var mark:="%03d"%roundi(fuel*100.)
        await snap("suspension-main-"+mark,Vector3(2.84,-1.554,-1.298),Vector3(1.407,-1.041,.758),38.)
        await snap("suspension-nose-"+mark,Vector3(-1.674,-1.125,-4.799),Vector3(0.,-1.153,-3.802),42.)
        if is_equal_approx(fuel,.75):
            await snap("rollout-right",centre+Vector3(28.,1.134,.847),centre,34.,10.74)
    var taxi:=cfg.duplicate()
    taxi.scenario=2
    request({"op":"start","config":taxi})
    for sign_ in [-1.,1.]:
        var rolling:=request({"op":"frame","steps":288,"buttons":[["parking",0]],
            "axes":{"yaw":sign_*.8,"throttle":.10}})
        if not rolling.state.wow or sign_*float(rolling.own.noseSteer)<.28:quit(7);return
        pose(rolling)
        print("Taxi steering ",sign_," rad ",rolling.own.noseSteer)
        await snap("steering-"+("left" if sign_<0. else "right"),Vector3(-.018,-1.552,-6.092),
            Vector3(0.,-1.239,-3.786),36.)
    for sign_ in [-1.,1.]:
        flight=request({"op":"start","config":cfg})
        if not flight.get("ok",false):quit(6);return
        for k in 18:
            flight=request({"op":"frame","steps":16,"axes":{"pitch":sign_*.715,"roll":.14,"yaw":.12,"throttle":.86}})
            if k in [4,11,17]:
                pose(flight)
                var name_:="pull" if sign_>0 else "push"
                print(name_," frame ",k," nz=",flight.state.nz," foreplane=",flight.own.servos[0][3])
                await snap(name_+"-%02d"%k,Vector3(-13.4,-2.05,-7.286),Vector3(0.,0.,-1.67),36.)
                await snap(name_+"-wing-%02d"%k,Vector3(-6.35,.583,6.978),Vector3(-2.103,-.355,1.738),35.)
    flight=request({"op":"start","config":cfg})
    flight=request({"op":"frame","steps":120,"axes":{"pitch":.55,"throttle":.8}})
    for k in 5:
        if k in [1,3]:flight=request({"op":"fault","part":9,"severity":2.})
        if k in [2,4]:flight=request({"op":"frame","steps":60,"axes":{"pitch":.55,"throttle":.8}})
        pose(flight)
        print("Foreplane trial ",k," mass ",flight.state.mass," kg, fragments ",flight.debris.size())
        await snap("foreplane-damage-"+str(k),Vector3(-4.599,2.598,-5.557),Vector3(-1.051,.411,-2.993),35.)
    rig.restore_structure()
    var eye:=rig.eye
    rig.inside(true)
    rig.asset.visible=false
    camera.cull_mask=1|4
    light.directional_shadow_max_distance=3.
    light.rotation_degrees=Vector3(-61.,-21.,0.)
    var fill:=OmniLight3D.new()
    fill.light_cull_mask=4
    fill.omni_range=2.
    fill.light_energy=.16
    fill.position=eye+Vector3(0.,-.13,-.071)
    stage.add_child(fill)
    flight=request({"op":"start","config":cfg})
    flight=request({"op":"frame","buttons":[["panel_lights",1]],"steps":128})
    pose(flight)
    rig.flight_deck.pose(flight.state,flight.own)
    await snap("pilot",eye,eye+Vector3(0.,-.149,-1.),58.)
    await snap("panel",eye,eye+Vector3(0.,-.404,-.655),48.)
    for side in [-1.,1.]:
        await snap("console-"+("left" if side<0. else "right"),eye+Vector3(0,.007,.08),eye+Vector3(side*.351,-.596,-.177),67.)
    await snap("pedals",eye+Vector3(0.,-.062,.09),eye+Vector3(0.,-.687,-.328),69.)
    rig.free()
    simulator.close()
    quit()
