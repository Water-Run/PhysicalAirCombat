# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Flight displays as they sit in the cockpit, from the pilot's eye. The
## aircraft names follow the folder name on the command line.
var broken:=false

func look(name_:String,eye:Vector3,aim:Vector3,fov:float)->void:
    # The near plane of the game camera, clear of the pilot's own head.
    camera.set_perspective(fov,.076,160.)
    camera.look_at_from_position(eye,aim)
    for i in 6:await RenderingServer.frame_post_draw
    stage.get_texture().get_image().save_png(base+name_+".png")

func shoot()->void:
    if DisplayServer.get_name()=="headless":quit(2);return
    base+=(models[0] if models.size() else "decks")+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(4);return
    stage.size=Vector2i(1600,1000)
    camera.cull_mask=1|4
    light.directional_shadow_max_distance=3.
    light.rotation_degrees=Vector3(-61.,-21.,0.)
    var types:Array=Array(models.slice(1)) if models.size()>1 else ["B737-800","F-20","F-15C","F-CK-1A","J-10A","Lightning-F6","H-6N"]
    preload("res://tests/every_seat.gd").unlock()
    for type:String in types:
        var rig:=RIG.new()
        stage.add_child(rig)
        if not rig.open(type,true):
            push_error("cannot open "+type)
            broken=true
            continue
        rig.inside(true)
        rig.position=-rig.eye
        var cfg:={"aircraft":type,"loadout":0,"fuel":.75,"weather":0,"scenario":0,"sandbox":1,"testHeight":3000.,
            "testPitch":3.,"testPower":.75,"testSpeed":190.,"assist":false,"assistLevel":0,"physicsHz":480,"seed":2046}
        var f:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify({"op":"start","config":cfg})))
        for k in 6:
            f=JSON.parse_string(simulator.exchange(JSON.stringify({"op":"frame","steps":80,"axes":{"roll":.16 if k<3 else 0.,"pitch":.02,"yaw":0.,"throttle":.75}})))
        if not f.get("ok",false):
            push_error(type+" "+str(f.get("error","frame")))
            broken=true
            rig.free()
            continue
        rig.load_field(simulator.skin_field(0))
        rig.pose(f.own,f.state.time,f.state)
        await look(type+"-pilot",Vector3.ZERO,Vector3(0.,-.34,-1.),62.)
        await look(type+"-panel",Vector3.ZERO,Vector3(0.,-.55,-1.),40.)
        rig.free()
    simulator.close()
    quit(1 if broken else 0)
