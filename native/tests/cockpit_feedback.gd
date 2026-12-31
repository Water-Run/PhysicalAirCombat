# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Read real flight frames, apply to the built cockpit and rewind the same
## frames. No head movement or pilot camera shake between comparisons.
const STUDIO=preload("res://bay.gd")
var sim:RefCounted
var stage:=STUDIO.new()
var folder:=ProjectSettings.globalize_path("res://../build/pictures/controls/")
var failed:=false

func _initialize()->void:
    if DisplayServer.get_name()=="headless":
        push_error("This inspection requires rendered frames")
        quit(2)
        return
    call_deferred("_run")

func _check(ok:bool,label:String)->void:
    if not ok:
        failed=true
        push_error(label)

func _request(params:Dictionary)->Dictionary:
    var reply:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(params)))
    _check(reply.get("ok",false),"runtime "+str(reply.get("error","")))
    return reply

func _read(frame:Dictionary)->Dictionary:
    var pit=stage.rig.flight_deck
    pit.pose(frame.state,frame.own)
    var positions:={}
    for item in pit.moving:
        var key:String=item.label
        if key=="throttle lever":key+=str(item.engine)
        if key=="rudder pedal":key+="L" if item.base.origin.x<0. else "R"
        positions[key]=item.node.transform
    return positions

func _shot(label:String,look:Vector3,fov:float)->void:
    var eye:=stage.rig.eye
    stage.camera.cull_mask=1|4
    stage.camera.set_perspective(fov,.014,5.)
    stage.camera.look_at_from_position(eye,eye+look,Vector3.UP)
    stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    for i in 4:await RenderingServer.frame_post_draw
    _check(stage.get_texture().get_image().save_png(folder+label+".png")==OK,"capture failed")

func _run()->void:
    var path:=ProjectSettings.globalize_path("res://../data")
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(path):quit(2);return
    var charts:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    DirAccess.make_dir_recursive_absolute(folder)
    root.add_child(stage)
    stage.size=Vector2i(1440,900)
    stage.choose_backdrop(3)
    # Fixed inspection light isolates the moving controls from the
    # changing exterior sun and the fuselage shadow in the test studio.
    var lamp:=OmniLight3D.new()
    lamp.light_cull_mask=4
    lamp.omni_range=2.
    lamp.light_energy=.16
    lamp.omni_attenuation=1.237
    lamp.light_color=Color("fff8ec")
    stage.add_child(lamp)
    preload("res://tests/every_seat.gd").unlock()
    for model in ["J-7G","F-15C","F-20","MiG-29A","Mirage-2000-5"]:
        if not stage.inspect(sim,{"loadout":3},model,1,charts[model],"guide"):quit(3);return
        stage.rig.inside(true)
        lamp.position=stage.rig.eye+Vector3(0.,-.13,-.071)
        var config:={"aircraft":model,"scenario":0,"loadout":3,"assist":false}
        _request({"op":"start","config":config})
        var delta_wing:bool=model=="Mirage-2000-5"
        var lift_control:="airbrake" if delta_wing else "flaps"
        var before:=_request({"op":"frame","steps":8,"buttons":[["panel_lights",0],["nav_lights",0],[lift_control,0]]})
        var neutral:=_read(before)
        await _shot(model+"-neutral",Vector3(0,-.572,-.421),56.)
        var change:=_request({"op":"frame","steps":12,"axes":{"throttle":.87,"split":.52,"brake_left":.87},
            "buttons":[["trim",.82],["roll_trim",-.65],["yaw_trim",.71],["panel_lights",1],["nav_lights",1],[lift_control,1]]})
        var moved:=_read(change)
        if delta_wing:
            _check(not moved.has("flap selector"),model+" unexpected flap selector")
            _check(change.state.airbrake>before.state.airbrake,model+" brake did not advance")
        for name in ["stick pivot","trim hat","pitch trim","roll trim","yaw trim","rudder pedalL","rudder pedalR",
                "speed brake lever" if delta_wing else "flap selector","switch backlight","switch navigationLights"]:
            _check(moved.has(name) and not moved[name].is_equal_approx(neutral[name]),model+" stationary "+name)
        if failed:quit(4);return
        _check(moved["rudder pedalL"].basis.get_euler().x<moved["rudder pedalR"].basis.get_euler().x,"toe brake side")
        _check(moved["rudder pedalL"].origin.z>neutral["rudder pedalL"].origin.z and moved["rudder pedalR"].origin.z<neutral["rudder pedalR"].origin.z,"yaw travel")
        if charts[model].engine_count==2:
            _check(moved["throttle lever0"].basis.get_euler().x>moved["throttle lever1"].basis.get_euler().x,"split throttle")
        else:_check(not moved.has("throttle lever1"),"extra lever")
        await _shot(model+"-trim",Vector3(0,-.572,-.421),56.)
        await _shot(model+"-console",Vector3(-.368,-.553,.093),58.)
        await _shot(model+"-right",Vector3(.352,-.565,-.063),61.)
        # Wait for the fitted spring residual to fall below the recorded
        # precision of 0.0001 before testing exact neutral on playback.
        var held:=_read(_request({"op":"frame","steps":720}))
        _check(held["trim hat"].is_equal_approx(neutral["trim hat"]),"hat did not return")
        _check(held["stick pivot"].is_equal_approx(moved["stick pivot"]),"lost manual trim")
        var reset:=_read(_request({"op":"frame","steps":48,"buttons":[["trim",0],["roll_trim",0],["yaw_trim",0]]}))
        _check(reset["stick pivot"].is_equal_approx(neutral["stick pivot"]),"stick did not recenter")
        var again:=_read(change)
        for key in moved:_check(again[key].is_equal_approx(moved[key]),model+" rewind "+key)
        print(model," cockpit checks ",moved.size()," column ",change.state.column)
    quit(1 if failed else 0)
