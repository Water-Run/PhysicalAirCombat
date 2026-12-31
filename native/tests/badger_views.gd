# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Fixed stations for the H-6N. No external photograph is loaded.
const MOTION=preload("res://tests/gear_sweep.gd")
const MODEL="H-6N"
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    var reply:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(msg)))
    if not reply.get("ok",false):push_error("No state");quit(4)
    return reply

func pose(packet:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(packet.own,packet.state.time,packet.state)

func shoot()->void:
    if DisplayServer.get_name()=="headless":push_error("No renderer");quit(2);return
    var tag:="badger" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    preload("res://tests/every_seat.gd").unlock()
    if not rig.open(MODEL,true):quit(3);return
    var config:={"aircraft":MODEL,"weather":0,"scenario":0,"loadout":3,"assist":false,
        "assistLevel":0,"physicsHz":480,"seed":55334}
    var f:=request({"op":"stand","config":config,"steps":2})
    pose(f)
    light.directional_shadow_max_distance=93.
    var c:=Vector3(0.,1.372,.523)
    await snap("left",c+Vector3(-48.,0.,0.),c,34.,24.24)
    await snap("right",c+Vector3(48.,0.,0.),c,34.,24.24)
    await snap("top",c+Vector3(0.,61.,0.),c,34.,38.24)
    await snap("bottom",c+Vector3(0.,-58.,0.),c,34.,38.24)
    await snap("front",c+Vector3(0.,0.,-61.),c,34.,22.09)
    await snap("back",c+Vector3(0.,0.,53.),c,34.,22.09)
    await snap("starboard-55334",Vector3(106.,-6.212,-24.948),Vector3(.04,.745,.83),13.73)
    await snap("port-2024",Vector3(-102.,-3.839,36.288),Vector3(0.,.148,1.087),13.97)
    await snap("overview",Vector3(-37.79,9.729,-46.338),Vector3(.126,.546,.512),24.26)
    await snap("rear",Vector3(33.72,11.987,44.075),Vector3(.729,.428,2.691),26.34)
    await snap("probe",Vector3(-4.74,1.741,-19.639),Vector3(.017,.433,-14.23),31.8)
    await snap("windshield",Vector3(4.729,2.627,-16.399),Vector3(.484,.74,-12.935),31.7)
    await snap("intake",Vector3(-2.417,.245,-11.667),Vector3(-2.361,-.04,-5.93),29.06)
    await snap("exhaust",Vector3(2.311,-.212,9.681),Vector3(2.361,-.148,5.05),28.94)
    await snap("wing-root",Vector3(-7.412,-1.46,-13.64),Vector3(-2.781,-.171,-3.28),31.2)
    await snap("fin",Vector3(14.836,3.416,11.851),Vector3(0.,2.814,13.785),35.13)
    for t in [0.,.054,.105,.18,.26,.34,.42,.5,.58,.66,.74,.82,.89,.957,1.]:
        f=MOTION.seek(simulator,MODEL,f,t)
        if f.is_empty():quit(5);return
        pose(f)
        var n:="%03d"%roundi(t*100.)
        print(n," arm ",f.own.mechanism[1][0]," carrier ",f.own.mechanism[1][7])
        await snap("nose-"+n,Vector3(4.26,-3.824,-11.917),Vector3(0.,-1.928,-8.526),39.2)
        await snap("bogie-"+n,Vector3(-8.121,-4.064,-2.854),Vector3(-4.885,-1.631,2.322),36.3)
        await snap("aft-"+n,Vector3(-3.397,-4.117,7.516),Vector3(-4.885,-1.951,2.911),35.08)
        await snap("pod-"+n,Vector3(-4.885,-10.083,2.591),Vector3(-4.885,-1.315,2.591),33.,6.381)
    await snap("landing-right",Vector3(53.1,-6.18,-25.32),Vector3(-.2,1.039,.746),24.1)
    await snap("landing-left",Vector3(-27.66,-2.45,-45.74),Vector3(-2.09,.34,-1.45),26.25)
    for k in 20:
        f=request({"op":"stand","buttons":[["flaps",1]],"axes":{"pitch":.9,"roll":.81,"yaw":.75},"steps":42})
        if k in [1,8,19]:
            pose(f)
            await snap("tail-"+str(k),Vector3(12.662,7.807,24.256),Vector3(0.,2.734,13.521),34.)
            await snap("flap-"+str(k),Vector3(-12.113,4.831,11.841),Vector3(-7.51,-.427,2.983),35.)
    for fuel in [0.,.75,1.]:
        var parking:=config.duplicate()
        parking.fuel=fuel
        f=request({"op":"stand","config":parking,"parked":true,"steps":48})
        for j in 23:f=request({"op":"stand","steps":48})
        pose(f)
        print("Load ",fuel," stroke ",f.own.compression)
        await snap("stroke-%03d"%roundi(fuel*100),Vector3(10.618,-3.213,3.084),Vector3(4.885,-2.21,1.278),32.1)
    rig.inspect(5)
    await snap("inner",Vector3(-46.16,8.72,-8.58),Vector3(0.,1.037,.426),29.38)
    await snap("engine-core",Vector3(-12.41,4.553,2.624),Vector3(-2.261,.164,-.759),41.28)
    rig.inspect(0)
    var trial:=config.duplicate()
    trial.merge({"sandbox":1,"testHeight":1850.,"testSpeed":172.})
    for angle in [-5.,6.]:
        trial.testPitch=angle
        request({"op":"start","config":trial})
        for i in 16:
            f=request({"op":"frame","steps":16})
            if i in [2,8,15]:
                pose(f)
                var kind:="unload" if angle<0 else "lift"
                print(kind," ",i," nz=",f.state.nz," tip=",f.own.rails[0][-5]*.0001)
                await snap(kind+"-"+str(i),Vector3(-.102,.317,-55.58),Vector3(.101,.365,-1.19),23.41)
                if i==8:
                    await snap("elevator-"+kind,Vector3(-8.682,5.652,19.363),Vector3(-3.04,1.822,14.366),35.)
    trial.testPitch=1.5
    request({"op":"start","config":trial})
    for i in 3:
        if i:request({"op":"fault","part":7 if i==1 else 8,"severity":1.37})
        f=request({"op":"frame","steps":108})
        pose(f)
        await snap("disturbance-"+str(i),Vector3(-8.157,2.114,11.704),Vector3(-1.747,.032,2.147),40.)
    rig.restore_structure()
    request({"op":"start","config":trial})
    for i in 3:
        f=request({"op":"frame","steps":12,"buttons":[["eject",1]]})
    for i in 3:
        f=request({"op":"frame","steps":58})
        pose(f)
        await snap("hatch-"+str(i),Vector3(-2.65,5.41,-11.488),Vector3(-.48,1.353,-12.576),40.)
    if not f.own.escape.launched or not f.own.escape.hoodAway:
        push_error("The left seat was not released in the inspection")
        quit(6)
        return
    rig.restore_structure()
    var eye:=rig.eye
    rig.inside(true)
    rig.asset.visible=false
    camera.cull_mask=1|4
    light.directional_shadow_max_distance=3.
    light.rotation_degrees=Vector3(-61.,-23.,0.)
    var fill:=OmniLight3D.new()
    fill.light_cull_mask=4
    fill.omni_range=3.
    fill.light_energy=.241
    fill.position=eye+Vector3(.446,.17,.061)
    stage.add_child(fill)
    request({"op":"start","config":trial})
    for i in 3:
        if i==2:request({"op":"fault","part":7,"severity":1.37})
        var control:={"pitch":0. if not i else .71,"roll":0. if not i else -.633,
            "yaw":0. if not i else .721,"throttle":.68 if not i else .973}
        f=request({"op":"frame","steps":96,"axes":control,"buttons":[["panel_lights",1]]})
        pose(f)
        rig.flight_deck.pose(f.state,f.own)
        await snap("pilot-"+str(i),eye,eye+Vector3(.02,-.183,-1.),62.8)
        await snap("captain-"+str(i),eye,eye+Vector3(0.,-.52,-.769),46.71)
        await snap("right-seat-"+str(i),eye+Vector3(1.132,0,0),eye+Vector3(1.132,-.48,-.793),47.2)
        await snap("controls-"+str(i),eye+Vector3(.336,-.062,.096),eye+Vector3(.416,-.689,-.283),70.39)
    await snap("deck",eye+Vector3(.566,.048,.482),eye+Vector3(.566,-.449,-.792),55.87)
    await snap("pedals",eye+Vector3(.151,-.198,.138),eye+Vector3(-.08,-1.008,-.658),62.79)
    await snap("overhead",eye,eye+Vector3(.566,.237,.079),65.)
    rig.free()
    simulator.close()
    quit()
