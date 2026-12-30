# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Four main trucks and both outriggers under the same pose as the pilotless aircraft.
const MOTION=preload("res://tests/gear_sweep.gd")
const MODEL="B-52H"
var rig:RIG

func request(msg:Dictionary)->Dictionary:
    var p:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(msg)))
    if not p.get("ok",false):push_error("B-52H missing flight result");quit(4)
    return p

func pose(p:Dictionary)->void:
    rig.load_field(simulator.skin_field(0))
    rig.pose(p.own,p.state.time,p.state)

func shoot()->void:
    if DisplayServer.get_name()=="headless":quit(2);return
    var tag:="strato" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    if not rig.open(MODEL,false):quit(3);return
    var cfg:={"aircraft":MODEL,"loadout":3,"fuel":.75,"assist":false,"weather":0,"seed":6024}
    var f:=request({"op":"stand","config":cfg,"steps":16})
    pose(f)
    light.directional_shadow_max_distance=121.
    var centre:=Vector3(0.,2.8,3.84)
    await snap("left",Vector3(-82.,2.8,3.84),centre,34.,32.24)
    await snap("right",Vector3(82.,2.8,3.84),centre,34.,32.24)
    await snap("top",Vector3(0.,74.,3.84),centre,34.,55.77)
    await snap("bottom",Vector3(0.,-74.,3.84),centre,34.,55.77)
    await snap("front",Vector3(0.,2.8,-77.4),centre,34.,37.73)
    await snap("overview",Vector3(-54.,16.,-66.87),Vector3(.116,.926,2.99),28.)
    await snap("rear",Vector3(42.,18.36,72.43),Vector3(.4,2.18,4.5),26.)
    await snap("windshield",Vector3(-5.21,3.673,-22.616),Vector3(0.,.73,-16.91),39.)
    var bow:=Vector3(0.,.225,-16.697)
    await snap("forehead",bow+Vector3(0.,0.,-32.),bow,35.,5.46)
    await snap("bow-port",bow+Vector3(-31.,0.,.0),bow,35.,5.46)
    await snap("bow-starboard",bow+Vector3(31.,0.,.0),bow,35.,5.46)
    await snap("bow-quarter",bow+Vector3(-9.7,1.22,-12.6),bow,24.)
    await snap("chin",bow+Vector3(6.52,-3.52,-10.52),bow+Vector3(0.,-.48,-1.43),25.)
    await snap("hood",bow+Vector3(-4.62,1.79,-4.5),bow+Vector3(-.24,.924,-.391),27.)
    await snap("crown",bow+Vector3(-.18,13.,-.42),bow,35.,6.92)
    await snap("engines",Vector3(-14.914,-2.816,-16.77),Vector3(-12.09,.366,-4.481),35.)
    await snap("exhaust",Vector3(12.12,-2.48,6.73),Vector3(10.42,.04,-2.211),26.)
    await snap("tail",Vector3(-15.76,5.045,25.416),Vector3(0.,4.26,21.979),35.)
    var samples:=[0.,.5,1.] if models.has("quick") else [0.,.056,.104,.19,.33,.5,.66,.74,.86,.91,1.]
    for t in samples:
        f=MOTION.seek(simulator,MODEL,f,t)
        if f.is_empty():quit(5);return
        pose(f)
        var suffix:="%03d"%roundi(t*100.)
        await snap("front-bay-"+suffix,Vector3(-4.881,-5.111,-11.71),Vector3(-.124,-1.88,-8.321),41.6)
        await snap("rear-bay-"+suffix,Vector3(4.881,-5.111,11.04),Vector3(.181,-1.87,7.771),41.6)
        await snap("outrigger-"+suffix,Vector3(-26.614,-4.21,6.331),Vector3(-22.69,-1.375,9.056),44.9)
    await snap("landing",Vector3(-38.392,-8.651,-65.12),Vector3(-1.57,.19,.594),29.4)
    f=request({"op":"stand","config":cfg,"parked":true,"steps":35})
    pose(f)
    await snap("parked",Vector3(12.04,-2.11,-69.34),Vector3(0.,1.2,.631),31.12)
    for i in 10:f=request({"op":"stand","steps":44,"axes":{"roll":1.,"pitch":.81,"yaw":.71},"buttons":[["flaps",1]]})
    pose(f)
    await snap("high-lift",Vector3(16.311,11.313,20.165),Vector3(12.624,1.04,6.616),38.)
    rig.free()
    simulator.close()
    quit()
