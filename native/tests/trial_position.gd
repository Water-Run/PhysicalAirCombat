# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the real number editor, orthographic camera and flight library.
const EDITOR=preload("res://sandbox.gd")
const C=preload("res://carbon.gd")
const PROFILE=preload("res://trial_profiles.gd")
const DATA="res://../data"
var failures:=0
var count:=0
var page:=EDITOR.new()
var launched:Dictionary={}
var sim:RefCounted

func _initialize()->void:call_deferred("run")

func check(ok:bool,what:String)->void:
    count+=1
    if not ok:
        failures+=1
        push_error(what)

func type_value(field:String,value:String,commit:int)->void:
    var control:SpinBox=page.number_boxes[field]
    var edit:=control.get_line_edit()
    edit.grab_focus()
    await process_frame
    edit.select_all()
    var typed:=""
    for letter in value:
        var event:=InputEventKey.new()
        event.pressed=true
        event.keycode=letter.unicode_at(0)
        event.unicode=event.keycode
        root.push_input(event,true)
        typed+=letter
        await process_frame
        check(edit.text==typed,"intermediate %s expected %s got %s"%[field,typed,edit.text])
    if commit==0:
        var enter:=InputEventKey.new()
        enter.keycode=KEY_ENTER
        enter.pressed=true
        root.push_input(enter,true)
    elif commit==1:edit.release_focus()
    else:
        launched.clear()
        page._start()
        check(is_equal_approx(launched.get(field,-999.),value.to_float()),"launch retained stale "+field)
    await process_frame
    check(is_equal_approx(page.draft[field],value.to_float()),"committed "+field)
    edit.release_focus()

func selection_check(key:Key,carry:bool)->void:
    var spin:SpinBox=page.number_boxes.testSink
    var edit:=spin.get_line_edit()
    edit.release_focus()
    spin.value=16.
    await process_frame
    edit.text="16"
    if carry:edit.grab_focus();await process_frame
    var letter:=edit.get_theme_font("font").get_string_size("1",HORIZONTAL_ALIGNMENT_LEFT,-1,edit.get_theme_font_size("font_size")).x
    var from:=edit.get_global_rect().position+Vector2(edit.get_theme_stylebox("normal").get_margin(SIDE_LEFT)+1.,edit.size.y*.5)
    var btn:=InputEventMouseButton.new()
    btn.pressed=true
    btn.position=from
    btn.button_index=MOUSE_BUTTON_LEFT
    btn.button_mask=MOUSE_BUTTON_MASK_LEFT
    root.push_input(btn,true)
    await process_frame
    var drag:=InputEventMouseMotion.new()
    drag.button_mask=MOUSE_BUTTON_MASK_LEFT
    drag.relative=Vector2(letter,0.)
    drag.position=from+drag.relative
    root.push_input(drag,true)
    await process_frame
    var during:=edit.get_selected_text()
    btn.pressed=false
    btn.position=drag.position
    btn.button_mask=0
    root.push_input(btn,true)
    await process_frame
    var selected:=edit.get_selected_text()
    var event:=InputEventKey.new()
    event.keycode=key
    event.pressed=true
    root.push_input(event,true)
    event.pressed=false
    root.push_input(event,true)
    await process_frame
    check(during=="1" and selected=="1","focus stole numeric selection")
    check(edit.text.to_float()==6.,"deleting the first digit must preserve 6")
    edit.release_focus()
    await process_frame
    check(is_equal_approx(page.draft.testSink,6.),"partial edit not committed")

func slide(side:bool,object:bool)->void:
    page.side_view=side
    page._place_pair()
    var node:Node3D=page.other
    var point:=page._screen(node.position if object else page.relative_marker)
    var delta:=Vector2(5.,-14.)
    var start:Dictionary=page.path.duplicate(true)
    var marker:=page.relative_marker
    check(page._begin_shift(point),"could not grab target")
    page._shift(point+delta)
    var moved:=page._screen(node.position if object else page.relative_marker)
    check((moved-point).distance_to(delta)<1.4,"drag did not follow pointer "+str(moved-point))
    if side and page.draft.testPair:check(page.draft.testVertical>0.,"height sign reversed")
    page._finish_shift()
    if object and not page.draft.testPair:
        check(page.path.velocity!=start.velocity and page.path.duration!=start.duration,"rod did not turn")
        check(marker.distance_to(page.relative_marker)<.003,"target moved on rod drag")
    else:check(page.path.velocity==start.velocity and page.path.duration==start.duration,"drag changed velocity")
    check(page.path.start!=start.start,"drag lost")
    page._start()
    var solved:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"trial_path","config":launched})))
    check(solved==page.path,"launch and preview diverged")

func zoom_check(preset:int)->void:
    page._apply(preset)
    await process_frame
    var cam:=page.studio.camera
    var initial_size:=cam.size
    var point:=page.preview.size*Vector2(.36,.62)
    var anchor:=cam.project_position(point*Vector2(page.studio.size)/page.preview.size,cam.near+1.)
    var saved:=page.conditions()
    var wheel:=InputEventMouseButton.new()
    wheel.button_index=MOUSE_BUTTON_WHEEL_UP
    wheel.position=point
    wheel.pressed=true
    for i in 4:page._preview_input(wheel)
    for i in 2:await process_frame
    check(cam.size<initial_size*.5,"wheel did not zoom "+str(preset))
    check(page._screen(anchor).distance_to(point)<.6,"zoom centre drift "+str(preset))
    check(page.scale_metres>0. and absf(page.scale_pixels*cam.size/page.preview.size.y-page.scale_metres)<.0001,
        "invalid scale "+str(preset))
    wheel.button_index=MOUSE_BUTTON_LEFT
    wheel.double_click=true
    page._preview_input(wheel)
    check(is_equal_approx(cam.size,initial_size) and page.view_offset==Vector2.ZERO,"double click did not restore")
    check(page.conditions()==saved,"camera changed scenario")

func run()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    var path:=ProjectSettings.globalize_path(DATA)
    if not sim.open(path):quit(2);return
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(path+"/airfields.json"))
    var info:Dictionary=JSON.parse_string(sim.exchange('{"op":"info"}'))
    page.stores.install(info.trialStores)
    page.data_root=path
    root.add_child(page)
    page.theme=C.theme()
    root.size=Vector2i(1430,836)
    page.size=Vector2(1430,836)
    page.run_trial.connect(func(values:Dictionary):launched=values)
    var cfg:={"aircraft":"B737-800","runway":0,"scenario":0,"loadout":3,"testFuel":75.,"trialSpeed":.25,"hour":12.}
    var models:Array=info.aircraft.map(func(r):return r.id).filter(func(id):return id!="F-5E" and ResourceLoader.exists("res://generated/"+id+".scn"))
    page.setup(cfg,models,fields,profiles,false)
    for i in [7,23,5]:await zoom_check(i)
    page._apply(23)
    await process_frame
    for key in [KEY_BACKSPACE,KEY_DELETE]:
        for carry in [false,true]:await selection_check(key,carry)
    await type_value("testHeight","11000",0)
    await type_value("testHeight","11001",1)
    await type_value("testHeight","11000",2)
    await type_value("testSink","-3.25",1)
    await type_value("testPeerBank","-17.5",0)
    await type_value("testOffset","-2.5",2)
    for preset in [23,41,43,44,4,5,45,6]:
        page._apply(preset)
        await process_frame
        slide(false,true)
        slide(true,false)
    page._apply(23)
    page._phase(4,false)
    check(not page.settings.has_node("peerPhase"),"two phase selectors")
    page._value("testPeer","A340-313")
    check(page.initial.own.gear>.99 and page.initial.peers[0].gear>.99,"gear did not extend")
    page._phase(5,false)
    check(page.initial.own.gear<.01 and page.initial.peers[0].gear<.01,"peer phase did not follow")
    check(page.draft.testPeerSpeed>page.draft.testSpeed,"shared altitude, distinct Mach")
    var dot:=page._screen(page.other.position)
    check(page._begin_shift(dot+Vector2.LEFT*35.),"heading handle")
    page._shift(dot+Vector2.DOWN*35.)
    page._finish_shift()
    check(page.draft.testAspect==90.,"quick heading")
    page._apply(3)
    var drag_button:=page.panel.get_node("TrialAtmosphere") as Button
    check(page.path.get("airDrag",false) and drag_button.button_pressed,"new trial missing air motion")
    var measured:Dictionary=page.path.duplicate(true)
    drag_button.pressed.emit()
    check(not page.path.has("airDrag") and page.path.samples==measured.baseline,"gravity reference changed")
    check(page.path.marker==measured.marker and page.path.velocity==measured.velocity,"air switch moved marker")
    drag_button.pressed.emit()
    check(page.path==measured,"air rerun drift")
    page._value("testRoundCount",12)
    page._value("testRoundDensity",1.)
    check(page.initial.objects.size()==12 and page.path.offsets.size()==12,"multi-shot mismatch")
    var radius:=Vector3(page.path.offsets[0][0],page.path.offsets[0][1],page.path.offsets[0][2]).length()
    page._value("testRoundDensity",4.)
    check(absf(Vector3(page.path.offsets[0][0],page.path.offsets[0][1],page.path.offsets[0][2]).length()-radius*.5)<.001,"density")
    # A point picked on the map inside a tower: the page says so and the
    # launch stays shut until the point or the height changes.
    var warning:="起点与建筑、灯架或桥梁重叠"
    var tower:={"latitude":25.033668,"longitude":121.56481,"heading":0.}
    page._apply(5)
    page._value("airStart",tower)
    page._value("testHeight",200.)
    check(warning in page.summary.text and page.panel.get_node("LaunchTrial").disabled,"start inside a tower: "+page.summary.text)
    page._value("testHeight",700.)
    check(warning not in page.summary.text and not page.panel.get_node("LaunchTrial").disabled,"start above a tower: "+page.summary.text)
    # Only the body beside the aircraft is inside. Moving it is enough.
    page._apply(3)
    page._value("testHeight",200.)
    var at:Array=page.path.start
    var turn:=deg_to_rad(0.)
    var east:float=-(at[0]*cos(turn)-at[2]*sin(turn))
    var north:float=at[0]*sin(turn)+at[2]*cos(turn)
    page._value("airStart",{"latitude":tower.latitude+north/110790.,"longitude":tower.longitude+east/(111320.*cos(deg_to_rad(tower.latitude))),"heading":0.})
    check(warning in page.summary.text,"body inside a tower: "+str(page.path)+" "+page.summary.text)
    for id in models:
        for phase in range(1,PROFILE.LABELS.size()):
            var c:Dictionary={"aircraft":id,"testFuel":75.,"sandbox":1,"loadout":3,"physicsHz":480,"weather":0}
            PROFILE.apply(c,profiles,phase,false)
            var f:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":c})))
            check(f.get("ok",false),"phase "+id+" "+str(phase))
            if not f.get("ok",false):continue
            check(absf(f.state.tas-c.testSpeed)<1. and absf(f.state.agl-c.testHeight)<.5,"start "+id)
            check(absf(f.own.velocity[1]+c.testSink)<.35,"sink "+id)
            check(f.own.gear==float(c.testGear),"configuration "+id)
    check(models.size()==PROFILE.CRUISE.size() and PROFILE.CRUISE.keys().all(func(id):return id in models),"incomplete fleet or missing cruise reference")
    print("Trial positioning checks ",count," fleet ",models.size()," failures ",failures)
    page.free()
    sim.close()
    quit(1 if failures else 0)
