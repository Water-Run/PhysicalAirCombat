# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## The replay page over a flight into the ground. Route --replay-desk-qa.
## Curves against the stored records, stepping, events, the fixed camera
## through the break-up, the folded panel and the model display key.
## Known fault, not checked here: replay-time.png and replay-tick.png show the
## carried stores glowing red for some frames after a jump from the wreck.
const TRACE=preload("res://replay_trace.gd")
var app
var flow
var viewer

func run(host)->void:
    flow=host
    app=host.app
    if not await _record():return
    for check in [_curve,_steps,_events,_camera,_panel,_models]:
        if not await check.call():return
    var pose:=[app.flight.inspect_mode,viewer.previous_mode]
    app._end_replay()
    if not flow.ensure(app.mode==app.State.PAUSE and app.flight.inspect_mode==pose[1],"leaving the replay"):return
    print("REPLAY DESK COMPLETE")
    app._quit(0 if app.error_count==0 else 1)

func _record()->bool:
    app.home._select_model("F-20")
    app.home._navigate(9)
    var editor=app.home.page.get_node("Sandbox")
    editor._apply(1)
    editor.draft.merge({"testHeight":170.,"testSpeed":190.,"testSink":95.,"testBank":70.,"testPitch":-30.},true)
    editor._build()
    editor.panel.get_node("LaunchTrial").pressed.emit()
    for i in 3600:
        if app.mode==app.State.LOCAL and not is_instance_valid(app.cover):break
        await get_tree().process_frame
    if not flow.ensure(app.mode==app.State.LOCAL,"trial did not open"):return false
    var broken_at:=-1
    for i in 6000:
        if app.mode!=app.State.LOCAL:break
        if broken_at<0 and not app.frame.get("debris",[]).is_empty():broken_at=app.frame.tick
        if broken_at>=0 and app.frame.tick>broken_at+int(app.frame.hz)*.8:break
        if i%240==0:print("REPLAY flight ",app.frame.tick," h ",snappedf(app.frame.state.altitude,.1)," tas ",snappedf(app.frame.state.tas,.1),
            " end ",app.frame.own.end," debris ",app.frame.get("debris",[]).size()," nz ",snappedf(app.frame.state.nz,.01))
        await get_tree().process_frame
    if not flow.ensure(broken_at>=0 and app.mode==app.State.LOCAL,"no break-up to replay, mode %d tick %d"%[app.mode,app.frame.tick]):return false
    app._toggle_pause()
    app._command("replay")
    if not flow.ensure(app.mode==app.State.REPLAY,"no replay"):return false
    viewer=app.playback
    viewer.playing=false
    for i in 600:
        if viewer.chart_data.size()==viewer.ticks.size():break
        await get_tree().process_frame
    print("REPLAY ",viewer.ticks.size()," records  ",viewer.hz_rate," Hz  ",viewer.events.size()," events  break-up tick ",broken_at)
    return flow.ensure(viewer.chart_data.size()==viewer.ticks.size(),"curve not read")

# U308. The curve is the stored record, and its peak survives the drawing.
func _curve()->bool:
    var peak:=0
    var count:int=viewer.ticks.size()
    for i in range(0,count,maxi(1,count/160)):
        var record:Dictionary=viewer.tape.result(i).frame
        # Nothing is left to carry a load after the airframe is gone.
        var gone:bool=int(record.own.end)==6
        var shown:float=viewer.chart_data[i].x
        if not flow.ensure(not is_finite(shown) if gone else absf(shown-record.state.nz)<.001,
            "load curve %s, record %d %s"%[shown,i,record.state.nz]):return false
    for i in count:
        if is_finite(viewer.chart_data[i].x) and absf(viewer.chart_data[i].x)>absf(viewer.chart_data[peak].x):peak=i
    viewer.metric=0
    viewer.plot.select(0)
    await flow.grab("replay-curve",4)
    var drawn:=-INF
    for i in viewer.plot.maximum.size():
        for value in [viewer.plot.minimum[i],viewer.plot.maximum[i]]:
            if is_finite(value):drawn=maxf(drawn,absf(value))
    print("REPLAY peak %.3f g at tick %d, drawn %.3f"%[viewer.chart_data[peak].x,viewer.ticks[peak],drawn])
    if not flow.ensure(absf(drawn-absf(viewer.chart_data[peak].x))<.001,"peak lost in drawing"):return false
    # A click on the curve selects the record under it.
    var press:=InputEventMouseButton.new()
    press.button_index=MOUSE_BUTTON_LEFT
    press.pressed=true
    press.position=Vector2(lerpf(66.,viewer.plot.size.x-12.,.4),40.)
    viewer.plot._gui_input(press)
    var wanted:=lerpf(viewer.ticks[0],viewer.ticks[-1],.4)
    return flow.ensure(absf(viewer.ticks[viewer.cursor]-wanted)<=viewer.hz_rate*.02,"curve click %d for %.0f"%[viewer.ticks[viewer.cursor],wanted])

func _key(code:Key,down:=true)->InputEventKey:
    var e:=InputEventKey.new()
    e.keycode=code
    e.physical_keycode=code
    e.pressed=down
    return e

# U308. One press, one record. Times between records show the record before.
func _steps()->bool:
    var last:int=viewer.ticks.size()-1
    for case in [[0,-1,0],[0,1,1],[last,1,last],[last,-1,last-1],[last/2,1,last/2+1],[last/2,-1,last/2-1]]:
        viewer.seek(case[0])
        var code:=KEY_RIGHT if case[1]>0 else KEY_LEFT
        viewer.control(_key(code))
        viewer.control(_key(code,false))
        if not flow.ensure(viewer.cursor==case[2] and viewer.frame.tick==viewer.ticks[case[2]],"step "+str(case)):return false
    viewer.control(_key(KEY_HOME))
    if not flow.ensure(viewer.cursor==0,"Home"):return false
    viewer.control(_key(KEY_END))
    if not flow.ensure(viewer.cursor==last,"End"):return false
    for by_tick in [false,true]:
        if viewer.by_tick!=by_tick:viewer._units()
        var tick:float=viewer.ticks[last/3]+.4
        viewer._submit(str(tick if by_tick else tick/viewer.hz_rate))
        if not flow.ensure(viewer.cursor==last/3 and absf(viewer.time_pos-tick)<.02 and viewer.frame.tick==viewer.ticks[last/3],
            "jump to a time inside a step"):return false
        if not flow.ensure(viewer.stamp.text.begins_with("Tick")==by_tick,"clock caption "+viewer.stamp.text):return false
        await flow.grab("replay-"+("tick" if by_tick else "time"),3)
    viewer._units()
    # A paused page stays on its record.
    var at:int=viewer.cursor
    for i in 20:await get_tree().process_frame
    return flow.ensure(viewer.cursor==at,"paused replay moved")

func _events()->bool:
    if not flow.ensure(not viewer.events.is_empty(),"no recorded events"):return false
    viewer.seek(0)
    var seen:=0
    for k in viewer.events.size():
        var before:int=viewer.event_cursor
        viewer._event_step(1)
        if viewer.event_cursor==before or viewer.event_cursor<0:break
        var item:Array=viewer.events[viewer.event_cursor]
        if not flow.ensure(viewer.cursor==int(item[0]) and is_equal_approx(viewer.time_pos,item[1].tick+item[1].get("fraction",0.)),
            "event %d off its record"%k):return false
        seen+=1
    print("REPLAY stepped through ",seen," of ",viewer.events.size()," events")
    var early:int=viewer.events.filter(func(item):return int(item[0])<=0).size()
    return flow.ensure(seen>=viewer.events.size()-early,"events skipped")

# U310. A pinned camera keeps its place on the map while the aircraft breaks
# up, in both directions and over a jump. A following one keeps its place
# on the airframe.
func _camera()->bool:
    var first:=-1
    for i in viewer.ticks.size():
        if not viewer.tape.result(i).frame.debris.is_empty():
            first=i
            break
    var last:int=viewer.ticks.size()-1
    var path:=[maxi(0,first-40),maxi(0,first-1),first,mini(last,first+30),last,first,maxi(0,first-20)]
    viewer.seek(maxi(0,first-30))
    app.flight.switch(1)
    viewer.scene.present(viewer.frame,0.,"",false)
    await get_tree().process_frame
    viewer.control(_key(KEY_F))
    if not flow.ensure(viewer.fixed,"camera not pinned"):return false
    var cam:Camera3D=app.flight.camera
    var place:Array=app.flight.geo.geo(cam.position)
    var basis:=cam.basis
    var fov:=cam.fov
    var worst:=0.
    for i in path:
        viewer.seek(i)
        await get_tree().process_frame
        worst=maxf(worst,cam.position.distance_to(app.flight.geo.local(place)))
        if not flow.ensure(cam.basis.is_equal_approx(basis) and is_equal_approx(cam.fov,fov),"pinned camera turned at %d"%i):return false
        if i==first:await flow.grab("replay-pinned",3)
    if not flow.ensure(worst<.02,"pinned camera moved %.3f m"%worst):return false
    viewer._follow()
    if not flow.ensure(viewer.body_lock and not viewer.fixed,"follow and pin together"):return false
    var seat:Transform3D=app.flight.ownship.global_transform.affine_inverse()*cam.global_transform
    var drift:=0.
    for i in path:
        viewer.seek(i)
        await get_tree().process_frame
        var now:Transform3D=app.flight.ownship.global_transform.affine_inverse()*cam.global_transform
        drift=maxf(drift,now.origin.distance_to(seat.origin))
    print("REPLAY pinned drift %.4f m, following drift %.4f m"%[worst,drift])
    viewer._follow()
    return flow.ensure(drift<.02,"following camera drifted %.3f m"%drift)

# U350. The keys go on working with the panel folded or away.
func _panel()->bool:
    for mode in [1,2]:
        viewer.control(_key(KEY_TAB if mode==1 else KEY_H))
        if not flow.ensure(viewer.panel_mode==mode,"panel mode %d"%mode):return false
        await flow.grab("replay-panel-%d"%mode,3)
        var at:int=viewer.ticks.size()/2
        viewer.seek(at)
        viewer.control(_key(KEY_RIGHT))
        viewer.control(_key(KEY_RIGHT,false))
        if not flow.ensure(viewer.cursor==at+1,"step with panel %d"%mode):return false
        viewer.control(_key(KEY_SPACE))
        if not flow.ensure(viewer.playing,"play with panel %d"%mode):return false
        viewer.control(_key(KEY_SPACE))
        if mode==2:
            for child in viewer.get_children():
                if child!=viewer.inspection and not flow.ensure(not child.visible,"hidden panel shows "+child.name):return false
        viewer.control(_key(KEY_TAB if mode==1 else KEY_H))
        if not flow.ensure(viewer.panel_mode==0,"panel did not return"):return false
    return true

# U453. Tap for the next display, twice for the original, hold for the list.
func _models()->bool:
    viewer.playing=false
    viewer.seek(viewer.ticks.size()/4)
    var tap:=func():
        viewer.control(_key(KEY_SLASH))
        await get_tree().process_frame
        viewer.control(_key(KEY_SLASH,false))
    var order:Array=viewer.inspection.QUICK_MODELS
    for k in range(1,3):
        await tap.call()
        if not flow.ensure(app.flight.inspect_mode==order[k],"tap %d gives %d"%[k,app.flight.inspect_mode]):return false
        await flow.grab("replay-model-%d"%order[k],3)
        await get_tree().create_timer(.4).timeout
    viewer.advance(5)
    viewer.toggle()
    for i in 12:await get_tree().process_frame
    if viewer.playing:viewer.toggle()
    if not flow.ensure(app.flight.inspect_mode==order[2],"playing changed the display"):return false
    await tap.call()
    await tap.call()
    if not flow.ensure(app.flight.inspect_mode==0,"double tap gives %d"%app.flight.inspect_mode):return false
    viewer.control(_key(KEY_SLASH))
    await get_tree().create_timer(.6).timeout
    if not flow.ensure(viewer.inspection.opened,"holding opens no list"):return false
    await flow.grab("replay-model-list",3)
    var at:int=viewer.cursor
    viewer.control(_key(KEY_RIGHT))
    if not flow.ensure(viewer.cursor==at,"the open list let a key through"):return false
    viewer.control(_key(KEY_ESCAPE))
    viewer.control(_key(KEY_SLASH,false))
    if not flow.ensure(not viewer.inspection.opened and app.mode==app.State.REPLAY and app.flight.inspect_mode==0,"Escape from the list"):return false
    return true
