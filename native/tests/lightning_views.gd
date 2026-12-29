# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Validate each pocket and its owner under actuator reversal.
const MOTION=preload("res://tests/gear_sweep.gd")
const MODEL="Lightning-F6"
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    var p:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(msg)))
    if not p.get("ok",false):push_error("Lightning-F6 missing flight result");quit(4)
    return p

func pose(p:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(p.own,p.state.time,p.state)

func shoot()->void:
    if DisplayServer.get_name()=="headless":quit(2);return
    var tag:="lightning" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open(MODEL,false):quit(3);return
    var cfg:={"aircraft":MODEL,"loadout":3,"fuel":.75,"assist":false,"weather":0,"seed":728}
    var f:=request({"op":"stand","config":cfg,"steps":16})
    pose(f)

    var centre:=Vector3(0.,.939,-.488)
    await snap("left",Vector3(-31.,.939,-.488),centre,34.,11.05)
    await snap("right",Vector3(31.,.939,-.488),centre,34.,11.05)
    await snap("top",Vector3(0.,26.,-.488),centre,34.,17.91)
    await snap("bottom",Vector3(0.,-26.,-.488),centre,34.,17.91)
    await snap("front",Vector3(0.,.939,-32.1),centre,34.,7.346)
    await snap("overview",Vector3(-11.17,5.13,-14.37),Vector3(.087,.62,-.745),31.7)
    await snap("rear",Vector3(8.47,5.13,18.43),Vector3(.04,.53,.813),26.4)
    await snap("hood",Vector3(-2.544,1.888,-5.359),Vector3(0.,.99,-4.249),36.3)
    await snap("glass",Vector3(1.31,1.613,-3.489),Vector3(0.,1.08,-4.074),28.)
    await snap("instruments",Vector3(.232,1.148,-4.178),Vector3(.043,.872,-4.586),52.4)
    await snap("lip",Vector3(-1.129,.193,-9.226),Vector3(-.085,.027,-6.739),34.4)
    await snap("exhaust",Vector3(1.344,.19,10.952),Vector3(.054,.013,7.095),33.1)
    await snap("tail",Vector3(-7.814,1.881,9.725),Vector3(-.213,1.14,5.532),37.)
    var samples:=[0.,.5,1.] if models.has("quick") else [0.,.018,.052,.099,.137,.255,.37,.46,.57,.66,.77,.91,1.]
    for t in samples:
        f=MOTION.seek(simulator,MODEL,f,t)
        if f.is_empty():quit(5);return
        pose(f)
        var suffix:="%03d"%roundi(t*100.)
        await snap("front-bay-"+suffix,Vector3(2.659,-3.705,-6.941),Vector3(.01,-1.21,-5.309),39.6)
        await snap("main-bay-"+suffix,Vector3(4.012,-5.611,4.664),Vector3(2.556,-.947,1.529),41.)
        if not models.has("quick"):
            await snap("port-leg-"+suffix,Vector3(-4.031,-2.999,-1.769),Vector3(-2.625,-.936,1.505),45.)
    await snap("landing",Vector3(-9.3,-3.3,-17.616),Vector3(0.,.279,-.917),24.8)
    f=request({"op":"stand","config":cfg,"parked":true,"steps":35})
    pose(f)
    await snap("parked",Vector3(15.12,-1.18,-19.357),Vector3(0.,.421,-.655),23.3)
    for i in 20:
        f=request({"op":"stand","steps":44,"axes":{"roll":1.,"pitch":.81,"yaw":.71},"buttons":[["flaps",1],["airbrake",1],["canopy",1]]})
    pose(f)
    await snap("brakes",Vector3(2.694,1.712,7.211),Vector3(.265,.332,4.969),42.)
    await snap("cap",Vector3(-3.54,2.771,-5.331),Vector3(-.076,1.393,-4.012),39.)
    await snap("plan",Vector3(-5.513,9.771,5.532),Vector3(.01,-.031,1.013),49.)
    rig.free()
    simulator.close()
    quit()
