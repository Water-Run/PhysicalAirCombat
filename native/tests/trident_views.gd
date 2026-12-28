# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## HS.121 1E visual proof. The headless checks run separately.
const MOTION=preload("res://tests/gear_sweep.gd")
const MODEL="Trident-1E"
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    return JSON.parse_string(simulator.exchange(JSON.stringify(msg)))

func pose(packet:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(packet.own,packet.state.time,packet.state)

func shoot()->void:
    if DisplayServer.get_name()=="headless":
        push_error("Trident capture requires a graphics device")
        quit(2)
        return
    var tag:="trident" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open(MODEL,false):quit(3);return
    var config:={"aircraft":MODEL,"loadout":3,"weather":0,"scenario":0,"assist":false,"assistLevel":0,
        "physicsHz":480,"seed":2131}
    var packet:=request({"op":"stand","config":config,"steps":2})
    if not packet.get("ok",false):quit(4);return
    pose(packet)
    var centre:=Vector3(0.,.48,-.41965)
    light.directional_shadow_max_distance=70.
    for sign_ in [-1.,1.]:
        await snap("side-"+("left" if sign_<0. else "right"),centre+Vector3(sign_*44.,0.,0.),centre,34.,22.77)
    await snap("front",Vector3(0.,.43,-46.),centre,34.,19.6)
    await snap("rear",Vector3(0.,.43,46.),centre,34.,19.6)
    await snap("top",centre+Vector3(0.,58.,0.),centre,34.,37.85)
    await snap("bottom",centre+Vector3(0.,-58.,0.),centre,34.,37.85)
    await snap("overview",Vector3(-33.,10.27,-33.),Vector3(0.,.24,-.89),28.)
    await snap("rear-quarter",Vector3(32.,11.,37.),Vector3(0.,.82,.773),31.)
    await snap("belly",Vector3(-22.,-12.9,17.88),Vector3(-.119,-.64,1.266),42.)
    await snap("gear-up",Vector3(-3.82,-7.06,-2.886),Vector3(0.,-1.236,1.549),37.)
    await snap("radome",Vector3(-7.476,2.361,-20.873),Vector3(0.,.06,-14.99),33.)
    await snap("windscreen",Vector3(.074,2.918,-22.12),Vector3(0.,.08,-14.796),29.)
    await snap("windows",Vector3(-8.182,1.137,-10.426),Vector3(-1.787,.219,-8.95),38.)
    await snap("fin",Vector3(-11.812,3.255,9.62),Vector3(0.,2.664,10.773),34.)
    await snap("tail",Vector3(-8.18,7.046,19.825),Vector3(0.,2.987,11.4),41.)
    await snap("intake-centre",Vector3(-.115,2.483,1.122),Vector3(0.,2.041,6.261),22.)
    await snap("intake-side",Vector3(-3.526,-.122,3.467),Vector3(-2.677,-.496,6.42),39.)
    await snap("exhausts",Vector3(.033,.774,20.816),Vector3(0.,0.,10.696),34.)
    for t in [0.,.06,.12,.24,.37,.50,.63,.76,.88,.94,1.]:
        packet=MOTION.seek(simulator,MODEL,packet,t)
        if packet.is_empty():quit(5);return
        pose(packet)
        var label:="%03d"%roundi(100*t)
        await snap("nose-"+label,Vector3(-.125,-4.142,-15.877),Vector3(.197,-1.777,-11.801),35.)
        await snap("main-"+label,Vector3(-4.512,-4.756,-1.523),Vector3(-1.68,-1.918,1.621),39.)
        await snap("below-"+label,Vector3(0.,-11.,1.603),Vector3(0.,-.643,1.603),31.,5.227)
        await snap("row-"+label,Vector3(0.,-3.458,8.57),Vector3(0.,-1.935,1.613),40.)
    for i in 18:
        packet=request({"op":"stand","buttons":[["flaps",1],["airbrake",1]],
            "axes":{"roll":.63,"pitch":.89,"yaw":-.86},"steps":38})
        if i in [1,4,17]:
            pose(packet)
            await snap("lift-dump-"+str(i),Vector3(-14.934,4.843,9.68),Vector3(-6.979,-.526,2.26),38.)
            await snap("rudder-"+str(i),Vector3(-9.764,10.516,23.554),Vector3(0.,3.987,13.557),34.)
    for fuel in [0.,.75,1.]:
        var parked:=config.duplicate()
        parked.fuel=fuel
        packet=request({"op":"stand","config":parked,"parked":true,"steps":48})
        for i in 23:packet=request({"op":"stand","steps":48})
        pose(packet)
        var mark:="%03d"%roundi(fuel*100.)
        await snap("oleo-"+mark,Vector3(-4.527,-2.891,-1.899),Vector3(-2.915,-2.189,1.609),34.)
        if is_equal_approx(fuel,.75):
            await snap("side-down",centre+Vector3(-40.,0.,0.),centre,34.,22.77)
            await snap("side-2131",centre+Vector3(40.,0.,0.),centre,34.,22.77)
            await snap("rollout",Vector3(-47.,4.901,-8.115),Vector3(0.,.258,-.681),30.)
            await snap("port-cabin",Vector3(-18.87,2.194,-9.877),Vector3(-1.316,.281,-6.731),29.)
            await snap("rear-engine-row",Vector3(-.261,-.461,25.217),Vector3(0.,.381,11.335),26.)
            await snap("offset",Vector3(0.,-.93,-26.),Vector3(0.,-.794,-10.988),19.)
            await snap("row-down",Vector3(-2.98,-2.69,-2.566),Vector3(-2.915,-2.409,1.61),31.)
    rig.inspect(5)
    await snap("inside",Vector3(-40.,6.141,-10.278),Vector3(0.,.312,-.869),31.)
    await snap("power",Vector3(-13.36,2.443,6.443),Vector3(0.,.28,9.527),33.)
    rig.inspect(0)
    var trial:=config.duplicate()
    trial.merge({"sandbox":1,"testHeight":1900.,"testSpeed":147.})
    for attitude in [-4.,5.]:
        trial.testPitch=attitude
        request({"op":"start","config":trial})
        for i in 16:
            packet=request({"op":"frame","steps":16})
            if i in [2,8,15]:
                pose(packet)
                var caption:="unload" if attitude<0. else "lift"
                print(caption," ",i," g=",packet.state.nz," tip=",packet.own.rails[0][-5]*.0001)
                await snap(caption+"-"+str(i),Vector3(.311,.014,-48.),Vector3(0.,.253,-.126),31.)
                if i==8:
                    await snap("elevator-"+caption,Vector3(-7.528,5.713,19.145),Vector3(-3.003,4.372,14.59),30.)
    trial.testPitch=1.
    request({"op":"start","config":trial})
    for k in 3:
        if k:request({"op":"fault","part":7 if k==1 else 16,"severity":1.37})
        packet=request({"op":"frame","steps":96})
        pose(packet)
        await snap("mount-"+str(k),Vector3(-9.613,2.951,15.444),Vector3(-1.37,.106,9.388),42.)
    rig.free()
    simulator.close()
    quit()
