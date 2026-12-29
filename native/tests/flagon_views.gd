# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Fixed cameras for the Su-15TM. A fresh output tag separates each bake.
const GEAR=preload("res://tests/gear_sweep.gd")
const TYPE:="Su-15TM"
var rig:RIG

func send(cmd:Dictionary)->Dictionary:
    var result:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(cmd)))
    if not result.get("ok",false):push_error(str(result));quit(4)
    return result

func load_rig(record:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(record.own,record.state.time,record.state)

func shoot()->void:
    if DisplayServer.get_name()=="headless" or models.size()==0 or not models[0].is_valid_filename():quit(2);return
    base+=models[0]+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open(TYPE,false):quit(3);return
    var cfg:={"aircraft":TYPE,"loadout":3,"fuel":.75,"assist":false,"weather":0,"seed":1516}
    var f:=send({"op":"stand","config":cfg,"steps":16})
    load_rig(f)
    light.directional_shadow_max_distance=63.
    studio.environment.tonemap_exposure=.839
    var target:=Vector3(0.,.279,-2.566)
    await snap("flagon-port",Vector3(-33.,.279,-2.566),target,30.,14.245)
    await snap("flagon-bow",Vector3(-18.3,3.212,-26.45),Vector3(.0,.332,-1.735),26.921)
    await snap("flagon-tail",Vector3(14.53,5.375,15.568),Vector3(.0,.539,2.126),32.913)
    await snap("flagon-head",Vector3(0.,.696,-29.),Vector3(0.,.696,-1.124),31.,6.95)
    await snap("flagon-top",Vector3(0.,29.7,-2.56),target,20.,23.296)
    await snap("flagon-bottom",Vector3(0.,-29.7,-2.56),target,20.,23.296)
    await snap("flagon-nozzle",Vector3(-1.676,.602,10.841),Vector3(.0,.362,6.606),34.)
    await snap("flagon-intake",Vector3(-2.985,-.471,-8.993),Vector3(-.807,.071,-4.919),29.)
    await snap("flagon-duct",Vector3(-1.586,.161,-10.989),Vector3(-.807,.04,-4.919),15.4)
    await snap("flagon-hood",Vector3(-3.367,1.629,-7.382),Vector3(-.037,.615,-5.453),29.9)
    await snap("flagon-tip",Vector3(-6.912,1.212,5.414),Vector3(-3.31,-.071,1.833),33.)
    await snap("flagon-fins",Vector3(-4.841,2.651,12.38),Vector3(.0,1.113,6.312),35.61)
    var samples:=[0.,.5,1.] if models.has("quick") else [0.,.031,.068,.107,.14,.29,.37,.5,.6,.71,.855,.912,1.]
    for t in samples:
        if absf(f.own.gear-t)>.002:f=GEAR.seek(simulator,TYPE,f,t)
        if f.is_empty():quit(5);return
        load_rig(f)
        var suffix:="%03d"%roundi(t*100.)
        await snap("flagon-mlg-"+suffix,Vector3(-5.188,-2.964,2.416),Vector3(-1.702,-.696,.938),37.)
        await snap("flagon-nlg-"+suffix,Vector3(-2.948,-2.285,-6.817),Vector3(0.,-1.223,-5.743),43.)
        await snap("flagon-bays-"+suffix,Vector3(.0,-6.673,1.154),Vector3(.0,-.232,.927),32.75)
    await snap("flagon-apron",Vector3(-16.31,-1.324,-21.44),Vector3(.51,.134,-3.959),28.8)
    for i in 19:
        f=send({"op":"stand","steps":42,"axes":{"pitch":.79,"roll":-.83,"yaw":.78},
            "buttons":[["airbrake",1.],["flaps",1.],["canopy",1.],["landing_lights",1.]]})
    load_rig(f)
    await snap("flagon-brakes",Vector3(-3.923,2.109,5.924),Vector3(-.64,.255,4.796),32.2)
    await snap("flagon-open",Vector3(-3.182,1.889,-6.12),Vector3(.0,.648,-5.18),35.47)
    await snap("flagon-surfaces",Vector3(5.39,2.101,7.895),Vector3(2.612,.039,2.979),34.03)
    if not models.has("quick"):
        var parked:=cfg.duplicate()
        parked.scenario=2
        parked.runway=2
        parked.physicsHz=480
        send({"op":"start","config":parked})
        for _j in 7:f=send({"op":"frame","steps":120})
        load_rig(f)
        print("Loaded stance ",f.state.pitch," deg, ",f.state.gearLoad," N at ",f.state.mass," kg")
        rig.rotation.x=deg_to_rad(f.state.pitch)
        await snap("flagon-loaded",Vector3(-23.1,.381,-8.536),Vector3(.182,.172,-3.365),32.31)
        await snap("flagon-standing",Vector3(-38.,.68,-2.55),Vector3(.0,.68,-2.55),30.,14.115)
        await snap("flagon-steering",Vector3(-2.693,-1.88,-6.489),Vector3(0.,-1.224,-5.246),39.37)
        rig.rotation.x=0.
        var fast:=cfg.duplicate()
        fast.merge({"scenario":0,"runway":2,"physicsHz":480,"sandbox":1,"testHeight":11750.,
            "testSpeed":465.,"testPitch":1.6,"testPower":.954,"testGear":false})
        send({"op":"start","config":fast})
        for _j in 8:f=send({"op":"frame","steps":144,"axes":{"throttle":.966}})
        load_rig(f)
        print("Loaded inlets ",f.own.intake[0][0]," / ",f.own.intake[1][0]," M ",f.state.mach)
        await snap("flagon-ramp",Vector3(-1.586,.161,-10.989),Vector3(-.807,.04,-4.919),15.4)
        await snap("flagon-augmented",Vector3(1.664,-.037,10.784),Vector3(.0,.123,6.529),35.)
        f=send({"op":"stand","config":{"aircraft":TYPE,"fuel":.75,"loadout":2},"steps":42})
        load_rig(f)
        await snap("flagon-fittings",Vector3(-4.226,-4.617,-5.597),Vector3(-.826,-.682,.201),38.4)
        await snap("flagon-carriers",Vector3(.0,-8.61,1.121),Vector3(.0,-.045,.022),55.6)
        f=send({"op":"stand","config":cfg,"steps":4})
        load_rig(f)
    rig.inspect(5)
    await snap("flagon-frame",Vector3(-12.414,6.531,-7.126),Vector3(.0,.277,-.568),39.81)
    await snap("flagon-core",Vector3(3.492,2.061,5.382),Vector3(.437,.063,3.663),38.63)
    rig.free()
    simulator.close()
    quit()
