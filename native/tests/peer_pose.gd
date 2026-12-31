# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## An aircraft must look the same whether the player flies it or meets it.
## Instruments are sent for the player's aircraft only, so a moving part that
## reads them stands still on every other aircraft. Two aircraft of one type
## fly at different speeds. Each is posed with and without instruments, and
## the parts that follow air speed must differ between the two.
## Usage: godot --headless --path native -s res://tests/peer_pose.gd -- [MODEL...]
const RIG:=preload("res://rig.gd")
const SPEED_PARTS:=["intake cone"]
var sim:RefCounted
var faults:=0

func _initialize()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    call_deferred("run")

func fault(text:String)->void:
    push_error(text)
    faults+=1

func request(body:Dictionary)->Dictionary:
    var reply:Variant=JSON.parse_string(sim.exchange(JSON.stringify(body)))
    return reply if reply is Dictionary else {}

func shape(rig:RIG,p:Dictionary,time:float,instruments:Dictionary)->Array:
    rig.pose(p,time,instruments)
    var out:=[]
    for action in rig.actuators:out.append([action.label,action.node.transform,action.node.visible])
    return out

func differing(a:Array,b:Array)->Dictionary:
    var out:={}
    for i in a.size():
        if a[i][2]!=b[i][2] or not a[i][1].is_equal_approx(b[i][1]):out[a[i][0]]=true
    return out

func examine(id:String)->void:
    var rig:=RIG.new()
    root.add_child(rig)
    if not rig.open(id,false):
        fault(id+" has no model")
        rig.free();return
    var fast:=rig.actuators.any(func(action:Dictionary)->bool:return action.label in SPEED_PARTS)
    var config:={"scenario":0,"aircraft":id,"sandbox":1,"weather":0,"physicsHz":540,
        "testHeight":9000.,"testSpeed":200.,"testPower":.8,"testPair":true,"testPeer":id,
        "testPeerSpeed":440. if fast else 250.,"testPeerPower":1.,"testOffset":60.,"testVertical":60.}
    var frame:=request({"op":"start","config":config})
    if frame.get("ok",false):frame=request({"op":"frame","steps":180})
    if not frame.get("ok",false) or frame.peers.is_empty():
        fault(id+" test pair did not start: "+str(frame.get("error","no peer")))
    elif frame.peers[0].id!=id:
        fault(id+" peer has another type")
    else:
        compare(id,rig,frame)
    rig.free()

func compare(id:String,rig:RIG,frame:Dictionary)->void:
    var peer:Dictionary=frame.peers[0]
    var time:=float(frame.state.time)
    var flown:=shape(rig,frame.own,time,frame.state)
    var met:=shape(rig,frame.own,time,{})
    var other:=shape(rig,peer,time,{})
    var wrong:=differing(flown,met)
    if not wrong.is_empty():fault(id+" parts read the player's instruments: "+str(wrong.keys()))
    var moved:=differing(met,other)
    for label in SPEED_PARTS:
        if flown.any(func(row:Array)->bool:return row[0]==label) and not moved.has(label):
            fault("%s %s stands alike at Mach %.2f and %.2f"%[id,label,float(frame.state.mach),float(peer.get("mach",0.))])
    print("%s Mach %.2f and %.2f, %d parts, differ: %s"%[id,float(frame.state.mach),float(peer.get("mach",0.)),flown.size(),moved.keys()])

func run()->void:
    var models:Array=OS.get_cmdline_user_args()
    if models.is_empty():
        for file in DirAccess.get_files_at("res://generated"):
            var id:=file.get_basename()
            if file.ends_with(".scn") and not id.contains(".") and not id.begins_with("store-"):models.append(id)
    for id in models:examine(id)
    print("%d types, %d faults"%[models.size(),faults])
    quit(1 if faults else 0)
