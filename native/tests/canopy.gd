# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/movement.gd"
## Use the actual stand and release sequence for both camera rigs.
## The canopy is built in body metres, the pilot view relative to its eye.
var outer:Node3D
var inner:Node3D
var seat:Node3D
var crew:Node3D
var panel_seat:Node3D
var drift:=0.
var measured:=0

func request(payload:Dictionary)->Dictionary:
    var result:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(payload)))
    check(result.get("ok",false),str(result.get("error","bad response")))
    return result

func match_pose(t:Dictionary,record:bool=false)->void:
    var rig=stage.rig
    if record:sample(t,"travel")
    else:rig.pose(t.own,t.state.time,t.state)
    rig.flight_deck.pose(t.state,t.own)
    for p in [Vector3.ZERO,Vector3(.28,.32,-2.41),Vector3(-.37,.12,-1.14)]:
        drift=maxf(drift,(outer.global_transform*p).distance_to(inner.global_transform*p))
    var escape:Dictionary=t.own.get("escape",{})
    var gone:bool=escape.get("hoodAway",false)
    var launched:bool=escape.get("launched",false)
    check(outer.visible!=gone and inner.visible!=gone,"two views disagree on hood release")
    check(seat.visible!=launched and crew.visible!=launched,"exterior seat release")
    if panel_seat:check(panel_seat.visible!=launched,"cockpit seat release")
    measured+=1

func run()->void:
    var args:=OS.get_cmdline_user_args()
    model=args[0] if not args.is_empty() else "F-15C"
    var cfg:={"aircraft":model,"loadout":3,"scenario":0,"weather":0,
        "physicsHz":480,"assist":false,"assistLevel":0}
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    stage.choose_backdrop(2)
    if not stage.inspect(sim,cfg,model,0,fleet[model],"plan"):quit(3);return
    for item in stage.rig.actuators:
        match item.label:
            "canopy hinge":outer=item.node
            "ejection seat":seat=item.node
            "crew member":crew=item.node
    for item in stage.rig.flight_deck.moving:
        if item.label in ["canopy arch","canopy hinge"]:inner=item.node
        if item.label=="ejection seat":panel_seat=item.node
    if not outer or not inner or not seat or not panel_seat or not crew:
        push_error("Missing movable canopy, seat or occupant")
        quit(3)
        return
    motion=FileAccess.open(folder+model+"-hood.jsonl",FileAccess.WRITE)
    var t:Dictionary=stage.frame
    var initial:=outer.global_transform
    var limit:=float(t.own.canopy)
    match_pose(t,true)
    for goal in [1.,0.]:
        for j in 2048:
            t=request({"op":"stand","steps":2,"buttons":[["canopy",goal]] if j==0 else []})
            match_pose(t,true)
            limit=maxf(limit,t.own.canopy)
            if absf(float(t.own.canopy)-goal)<.0001:break
        check(absf(float(t.own.canopy)-goal)<.0001,"canopy stroke stalled")
    motion.close()
    check(limit>.999 and initial.is_equal_approx(outer.global_transform),"hood closure drift")
    var first:=request({"op":"start","config":cfg})
    var replay:Array=[first]
    for i in 3:t=request({"op":"frame","buttons":[["eject",1]],"steps":30})
    var clearance:=false
    var departed:=false
    for j in 66:
        t=request({"op":"frame","steps":4})
        var escape:Dictionary=t.own.escape
        if escape.hoodAway and not escape.launched and not clearance:
            clearance=true
            replay.append(t)
        if escape.launched:departed=true
        match_pose(t)
    replay.append(t)
    check(clearance and departed and replay.size()==3,"missing clear interval before seat")
    if replay.size()==3:
        for j in [0,2,1,0,1,2,0]:match_pose(replay[j])
    check(drift<.00002,"interior and exterior canopy transforms disagree")
    print(model," canopy ",measured," poses, hinge and frame error m ",drift,
        " hood clear ",clearance," seat away ",departed)
    sim.close()
    stage.free()
    quit(1 if failed else 0)
