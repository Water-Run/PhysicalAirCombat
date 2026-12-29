# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Native examination stand. Use a fresh tag for each independent bake.
const MOTION=preload("res://tests/gear_sweep.gd")
const MODEL:="An-22"
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    var packet:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(msg)))
    if not packet.get("ok",false):push_error("An-22 missing simulator packet");quit(4)
    return packet

func pose(packet:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(packet.own,packet.state.time,packet.state)

func shoot()->void:
    if DisplayServer.get_name()=="headless":quit(2);return
    var tag:="antei" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open(MODEL,false):quit(3);return
    var cfg:={"aircraft":MODEL,"loadout":3,"fuel":.75,"assist":false,"weather":0,"seed":9307}
    var f:=request({"op":"stand","config":cfg,"steps":16})
    pose(f)
    light.directional_shadow_max_distance=128.
    studio.environment.tonemap_exposure=.735
    var center:=Vector3(0.,1.467,5.88)
    await snap("an22-port",Vector3(-91.,1.467,5.88),center,32.,38.8)
    await snap("an22-head-on",Vector3(0.,1.467,-82.),center,32.,42.79)
    await snap("an22-quarter",Vector3(-53.5,15.3,-70.7),Vector3(.0,1.61,3.59),27.2)
    await snap("an22-rear",Vector3(42.,18.36,78.43),Vector3(.4,2.18,7.321),27.)
    await snap("an22-deck",Vector3(-6.59,3.81,-26.397),Vector3(.0,.632,-19.371),38.3)
    await snap("an22-navigator",Vector3(-3.202,-1.621,-25.52),Vector3(0.,-.557,-21.576),38.)
    await snap("an22-av90",Vector3(-14.97,.426,-17.823),Vector3(-10.284,1.766,-4.52),35.)
    await snap("an22-clearance",Vector3(-5.157,-1.552,-11.53),Vector3(-5.22,-.55,-5.485),34.)
    await snap("an22-twin-tail",Vector3(-18.635,7.346,39.195),Vector3(-4.714,3.369,28.244),35.1)
    await snap("an22-starboard",Vector3(91.,1.467,5.88),center,32.,38.8)
    await snap("an22-top",Vector3(.0,84.,5.88),center,32.,61.69)
    await snap("an22-under",Vector3(.0,-84.,5.88),center,32.,61.69)
    await snap("an22-exhaust",Vector3(-9.041,-2.48,8.8),Vector3(-9.451,1.9,-1.32),35.)
    var samples:=[0.,.5,1.] if models.has("quick") else [0.,.046,.097,.153,.259,.384,.5,.662,.748,.841,.915,1.]
    for t in samples:
        if absf(f.own.gear-t)>.001:f=MOTION.seek(simulator,MODEL,f,t)
        if f.is_empty():quit(5);return
        pose(f)
        var suffix:="%03d"%roundi(t*100.)
        await snap("an22-nlg-"+suffix,Vector3(-4.137,-5.926,-18.561),Vector3(.0,-2.276,-14.561),39.)
        await snap("an22-mlg-"+suffix,Vector3(-12.214,-6.631,-1.594),Vector3(-3.769,-2.592,1.116),39.)
        await snap("an22-bays-"+suffix,Vector3(.034,-12.83,1.053),Vector3(0.,-2.252,1.14),47.)
    await snap("an22-approach",Vector3(-66.84,-5.24,-45.052),Vector3(.0,.85,5.21),26.8)
    f=request({"op":"stand","config":cfg,"parked":true,"steps":35})
    pose(f)
    await snap("an22-apron",Vector3(-25.922,-2.349,-62.293),Vector3(1.751,1.322,1.118),33.)
    await snap("an22-propeller",Vector3(-9.017,1.541,-10.444),Vector3(-6.938,1.785,-5.618),40.)
    await snap("an22-cockpit",Vector3(-.053,1.747,-18.137),Vector3(.0,1.249,-19.594),64.)
    await snap("an22-map-station",Vector3(.331,-.003,-20.626),Vector3(-.29,-.269,-21.953),59.)
    for i in 16:f=request({"op":"stand","steps":44,"axes":{"roll":1.,"pitch":.81,"yaw":.71},"buttons":[["flaps",1]]})
    pose(f)
    await snap("an22-slots",Vector3(-15.357,8.217,10.434),Vector3(-10.901,1.87,4.11),38.)
    await snap("an22-rudders",Vector3(12.567,4.674,37.921),Vector3(6.934,3.012,29.555),49.)
    await snap("an22-freight",Vector3(-.291,.089,8.991),Vector3(.11,.0,-11.361),54.9)
    await snap("an22-yokes",Vector3(-.036,1.747,-18.329),Vector3(.0,1.249,-19.594),71.)
    rig.inspect(5)
    await snap("an22-systems",Vector3(-29.649,12.461,-33.57),Vector3(-1.35,1.,-6.081),43.6)
    await snap("an22-engine-core",Vector3(-13.186,3.973,-5.341),Vector3(-6.931,1.76,-2.343),39.)
    await snap("an22-frames",Vector3(-1.71,.313,8.991),Vector3(.11,.0,-11.361),54.9)
    rig.free()
    simulator.close()
    quit()
