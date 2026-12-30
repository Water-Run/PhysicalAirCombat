# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Validate each pocket and its owner under actuator reversal.
const MOTION=preload("res://tests/gear_sweep.gd")
const MODEL="Mirage-2000-5"
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    var p:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(msg)))
    if not p.get("ok",false):push_error("Mirage-2000-5 missing flight result");quit(4)
    return p

func pose(p:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(p.own,p.state.time,p.state)

func shoot()->void:
    if DisplayServer.get_name()=="headless":quit(2);return
    var tag:="mirage" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open(MODEL,false):quit(3);return
    var cfg:={"aircraft":MODEL,"loadout":3,"fuel":.75,"assist":false,"weather":0,"seed":2046}
    var f:=request({"op":"stand","config":cfg,"steps":16})
    pose(f)


    var centre:=Vector3(0.,.946,-.857)
    await snap("left",Vector3(-26.,.946,-.857),centre,34.,9.539)
    await snap("right",Vector3(26.,.946,-.857),centre,34.,9.539)
    await snap("top",Vector3(0.,26.,-.857),centre,34.,15.308)
    await snap("bottom",Vector3(0.,-26.,-.857),centre,34.,15.308)
    await snap("front",Vector3(0.,.946,-29.),centre,34.,6.56)
    await snap("overview",Vector3(-12.439,4.17,-14.483),Vector3(.053,.279,-1.176),28.61)
    await snap("rear",Vector3(10.257,4.611,14.891),Vector3(0.,.353,-.281),26.7)
    await snap("hood",Vector3(-2.943,1.362,-5.626),Vector3(-.07,.23,-4.364),33.)
    await snap("glass",Vector3(1.727,1.122,-3.153),Vector3(0.,.42,-4.201),30.)
    await snap("lip",Vector3(-2.773,-.139,-6.143),Vector3(-.594,-.093,-3.189),27.1)
    await snap("exhaust",Vector3(.738,.448,8.845),Vector3(.03,-.071,5.782),28.6)
    await snap("tail",Vector3(-6.012,1.833,7.296),Vector3(-.241,1.121,3.831),36.1)
    var samples:=[0.,.5,1.] if models.has("quick") else [0.,.018,.052,.099,.137,.255,.37,.46,.57,.66,.77,.91,1.]
    for t in samples:
        f=MOTION.seek(simulator,MODEL,f,t)
        if f.is_empty():quit(5);return
        pose(f)
        var suffix:="%03d"%roundi(t*100.)
        await snap("front-bay-"+suffix,Vector3(2.861,-3.491,-5.297),Vector3(.008,-1.109,-3.643),38.2)
        await snap("main-bay-"+suffix,Vector3(2.93,-4.29,2.976),Vector3(1.124,-1.179,.888),38.3)
        if not models.has("quick"):
            await snap("port-leg-"+suffix,Vector3(-4.44,-2.783,-1.684),Vector3(-1.425,-1.117,.788),39.1)
    await snap("landing",Vector3(-11.189,-3.813,-16.913),Vector3(.039,.169,-1.075),22.24)
    f=request({"op":"stand","config":cfg,"parked":true,"steps":35})
    pose(f)
    await snap("parked",Vector3(14.471,-.314,-16.99),Vector3(0.,.219,-.901),22.3)
    for i in 20:
        f=request({"op":"stand","steps":44,"axes":{"roll":1.,"pitch":.81,"yaw":.71},"buttons":[["flaps",1],["airbrake",1],["canopy",1]]})
    pose(f)
    await snap("brakes",Vector3(3.678,1.703,1.132),Vector3(1.65,-.571,0.),38.)
    await snap("cap",Vector3(-3.358,2.277,-5.471),Vector3(-.065,.443,-4.031),35.)
    await snap("plan",Vector3(-4.071,6.413,7.331),Vector3(.01,-.002,1.399),54.)
    cfg.loadout=0
    f=request({"op":"stand","config":cfg,"steps":5})
    pose(f)
    await snap("stations",Vector3(-4.212,-9.887,-3.716),Vector3(-.077,-.873,.541),49.1)
    await snap("fittings",Vector3(4.217,-2.786,-3.493),Vector3(.597,-.924,-1.154),29.4)
    f=MOTION.seek(simulator,MODEL,f,1.)
    if f.is_empty():quit(5);return
    pose(f)
    await snap("arrival-kit",Vector3(4.828,-4.283,5.336),Vector3(-.163,-1.091,.154),42.5)
    # The standard four are on the fuselage. Exercise the outboard
    # carrier meshes separately, including the mixed display set.
    for preset in ["clean","training","six"]:
        var test:=cfg.duplicate(true)
        test.loadout=3 if preset=="clean" else 2
        if preset=="six":test.stations=[9,8,35,35,35,35]
        f=request({"op":"stand","config":test,"steps":12})
        pose(f)
        var count:=0
        for slot in 6:
            var present:bool=f.own.mounts[slot][0]>0
            var rack:Node3D=rig.parts[24+slot]
            var fixtures:=rack.get_children().filter(func(n):return n.get_meta("label","")=="store")
            if present:count+=1
            if fixtures.size()!=1 or fixtures[0].is_visible_in_tree()!=present:
                push_error("Detached store "+str(slot));quit(6);return
        var expected:int={"clean":0,"training":2,"six":6}[preset]
        if count!=expected:push_error("Wrong carrier count "+preset);quit(7);return
        await snap("carriage-"+preset,Vector3(-.17,-10.327,-3.98),Vector3(.0,-.61,.824),48.)
        await snap("wing-"+preset,Vector3(4.759,-1.947,-.682),Vector3(2.734,-.957,2.216),29.)
        print("Mirage ",preset," occupied ",count)
    rig.free()
    simulator.close()
    quit()
