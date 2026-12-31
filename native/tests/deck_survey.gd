# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Reproducible pilot and control views using the native rig and its real axes.
var model:=""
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
    if models.size()<2:quit(2);return
    var tag:=models[0]
    model=models[1]
    if not tag.is_valid_filename():quit(2);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    rig=RIG.new()
    stage.add_child(rig)
    preload("res://tests/every_seat.gd").unlock()
    if not rig.open(model,true):quit(3);return
    var config:={"aircraft":model,"weather":0,"scenario":0,"loadout":3,"assist":false,
        "assistLevel":0,"physicsHz":480,"seed":55334}
    var f:=request({"op":"stand","config":config,"steps":2})
    pose(f)
    var eye:=rig.eye
    rig.inside(true)
    rig.asset.visible=false
    camera.cull_mask=1|4
    light.directional_shadow_max_distance=3.
    light.rotation_degrees=Vector3(-61.,-23.,0.)
    var fill:=OmniLight3D.new()
    fill.light_cull_mask=4
    fill.omni_range=3.
    fill.light_energy=.29
    fill.position=eye+Vector3(.25,.21,.066)
    stage.add_child(fill)
    var twin:=absf(eye.x)>.24
    var shift:=-eye.x
    var who:=model+"-"
    for trial in 3:
        config["scenario"]=1 if trial==2 else 0
        request({"op":"start","config":config})
        var axis:={"pitch":.0 if trial!=1 else .72,"roll":0. if trial!=1 else -.61,
                   "yaw":0. if trial!=1 else .87,"throttle":.89 if trial==1 else .42 if trial==0 else .0}
        var state:=request({"op":"frame","axes":axis,"steps":90})
        pose(state)
        rig.flight_deck.pose(state.state,state.own)
        print(model,"  ",trial,"  seat ",eye,"  gauges ",rig.flight_deck.needles.size(),
              "  screens ",rig.flight_deck.displays.size(),"  controls ",rig.flight_deck.moving.size())
        await snap(who+"pilot-"+str(trial),eye,eye+Vector3(.0,-.223,-1.),66.)
        await snap(who+"instrument-"+str(trial),eye,eye+Vector3(.0,-.526,-.808),45.9)
        if trial==2:continue
        await snap(who+"controls-"+str(trial),eye+Vector3(shift*.49,-.062,.073),
            eye+Vector3(shift*.86 if twin else -.076,-.675,-.275),74.)
    request({"op":"start","config":{"aircraft":model,"scenario":0,"weather":0,"loadout":3}})
    f=request({"op":"frame","steps":28,"buttons":[["panel_lights",1]]})
    pose(f)
    rig.flight_deck.pose(f.state,f.own)
    var view:=eye+Vector3(shift,.042,.449 if twin else .039)
    await snap(who+"panel",view,eye+Vector3(shift,-.417,-.893),55.3 if twin else 71.1)
    if twin:
        var right:=eye+Vector3(2.*shift,0.,0.)
        await snap(who+"right",right,right+Vector3(-.04,-.287,-1.),69.3)
        await snap(who+"overhead",eye,eye+Vector3(shift,.431,-.17),65.)
    await snap(who+"port",eye,eye+Vector3(-.53,-.624,-.068),77.8)
    await snap(who+"starboard",eye,eye+Vector3(.47,-.577,-.133),73.7)
    rig.free()
    simulator.close()
    quit()
