# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Repeatable cameras for RA-85684. The state of the wheel beam is
## measured through the running solver, not supplied by a keyframe.
const MOTION=preload("res://tests/gear_sweep.gd")
const MODEL="Tu-154"
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    return JSON.parse_string(simulator.exchange(JSON.stringify(msg)))

func pose(packet:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(packet.own,packet.state.time,packet.state)

func long_lens(label:String,eye:Vector3,aim:Vector3,fov:float,roll:float)->void:
    # Approximate the two reference sightlines in the same 3:2 frame.
    # Preserve the lens perspective even though both eyes lie beyond the
    # studio's usual 160 m clip plane. No photograph is loaded here.
    var old_size:=stage.size
    var old_shadow:=light.directional_shadow_max_distance
    stage.size=Vector2i(1440,960)
    light.directional_shadow_max_distance=285.
    camera.set_perspective(fov,.38,340.)
    camera.look_at_from_position(eye,aim,Vector3.UP)
    camera.rotate_object_local(Vector3.BACK,roll)
    for i in 8:await RenderingServer.frame_post_draw
    if stage.get_texture().get_image().save_png(base+label+".png")!=OK:
        push_error("Cannot save "+label)
        quit(6)
    stage.size=old_size
    light.directional_shadow_max_distance=old_shadow
    print("View ",label)

func shoot()->void:
    if DisplayServer.get_name()=="headless":push_error("No renderer");quit(2);return
    var tag:="tupolev" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open(MODEL,false):quit(3);return
    var cfg:={"aircraft":MODEL,"loadout":3,"weather":0,"scenario":0,"assist":false,
        "assistLevel":0,"physicsHz":480,"seed":2131}
    var packet:=request({"op":"stand","config":cfg,"steps":2})
    if not packet.get("ok",false):quit(4);return
    pose(packet)
    light.directional_shadow_max_distance=87.
    var centre:=Vector3(0.,1.277,-.0958)
    await snap("left",centre+Vector3(-55.,0.,0.),centre,34.,31.42)
    await snap("right",centre+Vector3(55.,0.,0.),centre,34.,31.42)
    await snap("top",centre+Vector3(0.,68.,0.),centre,34.,51.94)
    await snap("bottom",centre+Vector3(0.,-68.,0.),centre,34.,51.94)
    await snap("forward",centre+Vector3(0.,0.,-61.),centre,34.,25.81)
    await snap("rear",centre+Vector3(0.,0.,61.),centre,34.,25.81)
    await snap("overview",Vector3(-48.27,15.216,-51.83),Vector3(-.24,.52,-.673),27.)
    await snap("high-tail",Vector3(26.92,12.872,54.177),Vector3(-.126,.182,3.764),33.)
    await snap("windshield",Vector3(-7.191,2.421,-27.563),Vector3(-.062,.061,-21.237),38.)
    await snap("cabin",Vector3(-18.049,3.289,-15.77),Vector3(-1.854,.352,-11.509),29.)
    await snap("trijet",Vector3(.022,.683,30.74),Vector3(0.,.616,13.779),24.)
    await snap("duct",Vector3(-.036,2.689,1.623),Vector3(0.,2.546,7.848),23.)
    await snap("inlet",Vector3(-3.887,.565,3.683),Vector3(-3.251,.081,7.155),32.)
    await snap("fairings",Vector3(-8.419,-3.416,9.524),Vector3(-5.573,-1.278,4.045),29.)
    await snap("belly",Vector3(8.154,-17.416,12.216),Vector3(.764,-1.197,2.816),38.)
    await snap("fin",Vector3(-13.399,4.764,11.688),Vector3(0.,4.328,14.886),34.)
    for t in [0.,.06,.12,.21,.29,.37,.43,.50,.57,.63,.71,.79,.88,.94,1.]:
        packet=MOTION.seek(simulator,MODEL,packet,t)
        if packet.is_empty():quit(5);return
        pose(packet)
        var label:="%03d"%roundi(100*t)
        print(label," arm ",packet.own.mechanism[1][0]," beam ",packet.own.mechanism[1][7])
        await snap("nose-"+label,Vector3(-5.86,-4.978,-20.19),Vector3(0.,-1.966,-15.47),33.)
        await snap("main-"+label,Vector3(-10.615,-4.609,-3.622),Vector3(-5.75,-2.259,2.975),34.)
        await snap("side-"+label,Vector3(-19.264,-2.328,3.256),Vector3(-5.75,-2.328,3.256),35.,5.138)
        await snap("truck-"+label,Vector3(-4.183,-4.219,9.18),Vector3(-5.741,-2.316,3.708),33.)
        await snap("underside-"+label,Vector3(-5.751,-10.863,3.417),Vector3(-5.751,-1.236,3.417),31.,7.288)
    for i in 20:
        packet=request({"op":"stand","buttons":[["flaps",1],["airbrake",1]],
            "axes":{"roll":.72,"pitch":.96,"yaw":-.91},"steps":42})
        if i in [2,9,19]:
            pose(packet)
            await snap("wing-"+str(i),Vector3(-18.245,5.992,12.657),Vector3(-7.812,-1.061,2.525),35.)
            await snap("tail-"+str(i),Vector3(14.153,12.242,28.986),Vector3(0.,5.832,17.496),34.)
    for fuel in [0.,.75,1.]:
        var parked:=cfg.duplicate()
        parked.fuel=fuel
        packet=request({"op":"stand","config":parked,"parked":true,"steps":48})
        for i in 23:packet=request({"op":"stand","steps":48})
        pose(packet)
        print("Fuel ",fuel," compression ",packet.own.compression)
        await snap("stroke-%03d"%roundi(fuel*100.),Vector3(-11.655,-3.584,4.902),
            Vector3(-5.674,-2.656,2.109),31.)
        if is_equal_approx(fuel,.75):
            await snap("rollout-2018",Vector3(-58.5,5.661,-17.818),Vector3(.214,.226,-1.225),31.7)
            await snap("rollout-2016",Vector3(29.381,3.87,57.152),Vector3(0.,.704,1.524),30.)
            await long_lens("port-2018",Vector3(-146.257,7.681,-149.954),Vector3(-1.015,.146,.997),7.287,-.01211)
            await long_lens("starboard-2016",Vector3(96.619,.946,171.076),Vector3(-4.791,-.491,2.708),7.611,-.01114)
            await long_lens("side-2012",Vector3(71.647,-3.057,-29.506),Vector3(-1.048,-1.243,-2.415),22.298,.02199)
            await long_lens("oblique-2012",Vector3(116.913,1.363,-138.646),Vector3(-1.721,.214,-1.45),6.747,.00227)
            for side in [-1.,1.]:
                await snap("serial-port" if side<0. else "serial-starboard",
                    Vector3(side*3.881,-2.641,-16.902),Vector3(0.,-2.381,-16.57),31.)
            await snap("stance",centre+Vector3(-55.,0.,0.),centre,34.,31.42)
            await snap("stance-front",Vector3(-.271,-.947,-57.316),Vector3(0.,-.732,-6.93),27.)
    rig.inspect(5)
    await snap("inside",Vector3(-55.271,7.033,-17.56),Vector3(0.,.516,-1.712),32.)
    await snap("engines",Vector3(-15.194,3.314,23.613),Vector3(-1.063,.623,14.091),35.)
    rig.inspect(0)
    var trial:=cfg.duplicate()
    trial.merge({"sandbox":1,"testHeight":1900.,"testSpeed":147.})
    for attitude in [-4.,5.]:
        trial.testPitch=attitude
        request({"op":"start","config":trial})
        for i in 16:
            packet=request({"op":"frame","steps":16})
            if i in [2,8,15]:
                pose(packet)
                var tag_:="unload" if attitude<0. else "lift"
                print(tag_," ",i," g=",packet.state.nz," tip=",packet.own.rails[0][-5]*.0001)
                await snap(tag_+"-"+str(i),Vector3(.332,.697,-62.616),Vector3(0.,.478,.217),29.)
                if i==8:
                    await snap("elevator-"+tag_,Vector3(-9.736,9.174,29.035),Vector3(-2.85,6.691,18.744),30.)
    trial.testPitch=1.
    request({"op":"start","config":trial})
    for i in 3:
        if i:request({"op":"fault","part":7 if i==1 else 16,"severity":1.37})
        packet=request({"op":"frame","steps":96})
        pose(packet)
        await snap("support-"+str(i),Vector3(-12.69,4.583,23.432),Vector3(-1.879,.527,14.476),41.)
    rig.free()
    simulator.close()
    quit()
