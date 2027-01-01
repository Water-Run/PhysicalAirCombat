# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Fly an airliner through the runtime, shut every engine down and draw the
## axis panel from the same frames that the cockpit receives.
const C=preload("res://carbon.gd")
const PANEL=preload("res://axis_widget.gd")
const AREA:=Vector2i(231,176)
var sim:RefCounted
var port:=SubViewport.new()
var panel:=PANEL.new()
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

func _shot(label:String,frame:Dictionary)->void:
    panel.state=frame.state
    panel.p=frame.own
    panel.queue_redraw()
    port.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    for i in 4:await RenderingServer.frame_post_draw
    _check(port.get_texture().get_image().save_png(folder+label+".png")==OK,"capture failed")

# Fly until the law lets go, for a given number of seconds at most.
func _watch(model:String,fuel:float,seconds:int)->Dictionary:
    _request({"op":"start","config":{"scenario":4,"airStart":{"height":3000.,"speed":130.},"participants":[
        {"aircraft":model,"team":0,"control":1,"fuel":fuel},
        {"aircraft":model,"team":0,"control":1,"fuel":fuel,"rightM":3000.}]}})
    var frame:={}
    for i in seconds:
        frame=_request({"op":"frame","steps":540,"slot":0})
        if failed:break
        if frame.state.controlPath.degraded:
            return _request({"op":"frame","steps":1620,"slot":0})
    return frame

func _run()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    DirAccess.make_dir_recursive_absolute(folder)
    # Draw at three times the size, so that the label can be read.
    port.size=AREA*3
    port.size_2d_override=AREA
    port.size_2d_override_stretch=true
    port.transparent_bg=false
    root.add_child(port)
    panel.size=AREA
    port.add_child(panel)
    # Only the computer flies these two, so watch the aircraft. The first
    # flight has fuel, the second burns its last in the air.
    for model in ["A320-214","A340-313"]:
        var normal:=_watch(model,.5,2)
        _check(not normal.state.controlPath.degraded and normal.state.controlPath.rollRate>14.,model+" starts in direct law")
        await _shot(model+"-normal",normal)
        var direct:=_watch(model,.001,600)
        _check(direct.state.controlPath.degraded and not direct.state.controlPath.dead,model+" keeps the normal law without generators")
        await _shot(model+"-direct",direct)
        for law in [["normal",normal],["direct",direct]]:
            var s:Dictionary=law[1].state
            print(model," ",law[0]," path ",s.controlPath," powered ",s.powered," generator ",s.generator,
                " n2 ",s.engines.map(func(e):return e.n2)," cas ",s.cas," agl ",s.agl," bank ",s.get("roll")," pressure ",s.get("hydraulic")," stick ",s.axes," surfaces ",law[1].own.surfaces," fuel ",s.fuel)
    quit(1 if failed else 0)
