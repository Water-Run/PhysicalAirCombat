# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Dense landing-gear travel sampling for the crossing review. The regular
## motion scan steps the gear by about 1.6 % per frame, so a wheel rim can
## travel 18 cm between samples and skip a thin skin. This script advances
## one simulation step per sample and writes <model>-sweep.jsonl next to the
## regular scan. No screenshots: run it headless.
const STUDIO=preload("res://bay.gd")
const RIG=preload("res://rig.gd")
var stage:=STUDIO.new()
var data:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/motion/")
var sim:RefCounted
var model:String
var frames:=0
var motion:FileAccess

func _initialize()->void:
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(2);return
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):quit(2);return
    root.add_child(stage)
    stage.size=Vector2i(1040,650)
    call_deferred("run")

## Also used by gear_closeup.gd. Follow the actual travel in both directions
## and keep each intermediate frame, including the reversal at the downlock.
static func seek(runtime:RefCounted,id:String,packet:Dictionary,target:float,record:=Callable(),pedal:=0.)->Dictionary:
    var count:int=packet.own.legs.size()
    if count<3 or count>6:
        push_error(id+" unsupported support count")
        return {}
    var extending:=target>float(packet.own.gear)
    var command:=1. if extending else 0.
    var request:=JSON.stringify({"op":"stand","axes":{"yaw":pedal,"pitch":0.,"roll":0.},"buttons":[["gear",command]],"steps":1})
    for _guard in 6000:
        var travel:=float(packet.own.gear)
        var legs:Array=packet.own.legs
        if target==0. and maxf(travel,float(legs.max()))<=.0005:return packet
        if target==1. and minf(travel,float(legs.min()))>=.9995:return packet
        if target>0. and target<1. and (travel>=target if extending else travel<=target):return packet
        var next:Variant=JSON.parse_string(runtime.exchange(request))
        if not (next is Dictionary) or not next.get("ok",false) or next.own.id!=id or next.own.legs.size()!=count:
            push_error(id+" stand rejected gear request")
            return {}
        packet=next
        if record.is_valid() and not record.call(packet):return {}
    push_error(id+" gear travel stalled at "+str(packet.own.gear)+" seeking "+str(target))
    return {}

func sample(packet:Dictionary)->bool:
    var rig:RIG=stage.rig
    rig.load_field(sim.skin_field(0))
    rig.pose(packet.own,float(packet.state.time),packet.state)
    var transforms:Dictionary={}
    for action in rig.actuators:
        var n:Node3D=action.node
        var m:Transform3D=n.global_transform
        var a:=m.basis.x
        var b:=m.basis.y
        var c:=m.basis.z
        var key:=str(n.name).get_slice("_",0).substr(1).to_int()
        if transforms.has(key) or not m.is_finite():
            push_error(model+" invalid transform at "+str(n.name))
            return false
        transforms[key]=[a.x,a.y,a.z,b.x,b.y,b.z,c.x,c.y,c.z,m.origin.x,m.origin.y,m.origin.z]
    if transforms.is_empty():return false
    var beam:=[]
    for i in packet.own.legs.size():
        var channel:Array=packet.own.mechanism[i]
        beam.append(channel[7] if channel.size()>7 else 0.)
    motion.store_line(JSON.stringify({"matrices":transforms,"gear":packet.own.gear,"legs":packet.own.legs,
        "wheel":packet.own.wheel,"steer":packet.own.surfaces[0],"noseSteer":packet.own.get("noseSteer",null),
        "legSteer":packet.own.get("legSteer",[]),"carrierPitch":beam,
        "compression":packet.own.compression,"canopy":packet.own.canopy,"tick":packet.tick,
        "phase":"clean" if float(packet.own.gear)<=.0005 else "travel","nz":packet.state.nz,"frame":frames}))
    frames+=1
    return motion.get_error()==OK

func run()->void:
    var models:=OS.get_cmdline_user_args()
    if models.is_empty():models=PackedStringArray(["A340-313"])
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    for id in models:
        model=id
        if not profiles.has(model) or not stage.inspect(sim,{"loadout":0},model,0,profiles[model],"plan"):quit(3);return
        if stage.frame.own.id!=model:quit(3);return
        var t:=seek(sim,model,stage.frame,0.)
        if t.is_empty():quit(4);return
        frames=0
        motion=FileAccess.open(folder+model+"-sweep.jsonl",FileAccess.WRITE)
        if motion==null or not sample(t):quit(4);return
        t=seek(sim,model,t,1.,sample)
        if t.is_empty():quit(4);return
        var peak:=float(t.own.gear)
        t=seek(sim,model,t,0.,sample)
        motion.flush()
        if t.is_empty() or motion.get_error()!=OK:quit(4);return
        motion.close()
        print(model," sweep samples ",frames," peak gear ",peak," end gear ",float(t.own.gear))
    stage.free()
    sim.close()
    await process_frame
    quit(0)
