# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Dense landing-gear travel sampling for the crossing review. The regular
## motion scan steps the gear by about 1.6 % per frame, so a wheel rim can
## travel 18 cm between samples and skip a thin skin. This script advances
## one simulation step per sample and writes <model>-sweep.jsonl next to the
## regular scan. Pass --articulation for the fleet gate (reversals, canopy,
## loaded steering envelope and touchdown). No screenshots: run it headless.
const STUDIO=preload("res://bay.gd")
const RIG=preload("res://rig.gd")
var stage:=STUDIO.new()
var data:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/motion/")
var sim:RefCounted
var model:String
var frames:=0
var motion:FileAccess
var articulation:=false
var phase:=""
var previous:Dictionary={}
var conditions:Dictionary={}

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
    if count<3 or count>7:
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
    var mounted:Dictionary={}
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
        if articulation and n.get_meta("wing_gate",false):
            var offset:Vector3=n.get_meta("bearing_shift",Vector3.ZERO)
            var found:=false
            for child in n.get_children():
                if child is not MeshInstance3D:continue
                var reading:Variant=child.get_instance_shader_parameter("modal")
                if not child.get_meta("spar",false) or not (Vector3.ZERO if reading==null else reading).is_equal_approx(offset):
                    push_error(model+" door surface missing measured pivot")
                    return false
                found=true
            if not found:return false
            mounted[key]=[offset.x,offset.y,offset.z]
    if transforms.is_empty():return false
    var beam:=[]
    for i in packet.own.legs.size():
        var channel:Array=packet.own.mechanism[i]
        beam.append(channel[7] if channel.size()>7 else 0.)
    var row:={"matrices":transforms,"gear":packet.own.gear,"legs":packet.own.legs,
        "wheel":packet.own.wheel,"steer":packet.own.surfaces[0],"noseSteer":packet.own.get("noseSteer",null),
        "legSteer":packet.own.get("legSteer",[]),"carrierPitch":beam,
        "compression":packet.own.compression,"canopy":packet.own.canopy,"tick":packet.tick,
        "phase":"clean" if float(packet.own.gear)<=.0005 else "travel","nz":packet.state.nz,"frame":frames}
    # The gear swing is measured in a moving wing frame. Preserve the raw
    # two-edge measurements independently of the observed node transform.
    if rig.parts[14]!=null and rig.parts[14].get_meta("wing_recess",false):
        row.rails=packet.own.get("rails",[])
    if articulation:
        row.phase=phase
        if not mounted.is_empty():row.doorShifts=mounted
        row.strutMotion=packet.own.get("strutMotion",[])
        row.strutDatum=packet.own.get("strutDatum","")
        row.load=packet.state.get("gearLoad",[])
        row.hz=int(packet.get("hz",120))
        if not conditions.is_empty():
            row.conditions=conditions
            conditions={}
        # Store only changed matrices within a run. The first row of each
        # phase is self contained, including all non-gear moving geometry.
        if not previous.is_empty():
            if transforms.size()!=previous.size():return false
            var delta:Dictionary={}
            for key in transforms:
                if not previous.has(key):return false
                if transforms[key]!=previous[key]:delta[key]=transforms[key]
            row.matrices=delta
            row.delta=true
        previous=transforms
    motion.store_line(JSON.stringify(row))
    frames+=1
    return motion.get_error()==OK

func begin_phase(label:String,options:Dictionary={})->void:
    phase=label
    previous={}
    conditions=options

func exercise(request:Dictionary)->Dictionary:
    var result:Variant=JSON.parse_string(sim.exchange(JSON.stringify(request)))
    if not (result is Dictionary) or not result.get("ok",false) or result.own.id!=model:
        push_error(model+" invalid "+phase+" response")
        return {}
    return result

func sweep_hood(t:Dictionary)->bool:
    for step in [["hood-partial",.62],["hood-reverse",.23],["hood-open",1.],["hood-close",0.]]:
        var target:=float(step[1])
        var opening:=target>float(t.own.canopy)
        begin_phase(step[0])
        for i in 1800:
            var cmd:={"op":"stand","steps":1}
            if i==0:cmd.buttons=[["canopy",1. if opening else 0.]]
            t=exercise(cmd)
            if t.is_empty() or not sample(t):return false
            if (float(t.own.canopy)>=target if opening else float(t.own.canopy)<=target):break
            if i==1799:return false
    return true

func loaded_steering()->bool:
    # The native preview resolves static compression but does not taxi.
    # Sweep the front steering joint of this *loaded pose* through its FDM
    # limits. This is a geometric envelope, never a simulated pedal response.
    var xml:=XMLParser.new()
    if xml.open(data+"/fdm/aircraft/"+model+"/"+model+".xml")!=OK:return false
    var limit:=0.
    while xml.read()==OK:
        if xml.get_node_type()!=XMLParser.NODE_ELEMENT or xml.get_node_name()!="max_steer":continue
        if xml.get_named_attribute_value_safe("unit")!="DEG" or xml.read()!=OK:return false
        limit=deg_to_rad(xml.get_node_data().to_float())
        break
    if limit<=0. or limit>=PI*.5:return false
    var config:={"aircraft":model,"loadout":3,"fuel":.75}
    var t:=exercise({"op":"stand","config":config,"parked":true,"steps":1})
    if t.is_empty() or t.own.gear<.999 or t.own.compression.max()<=0.:return false
    var gear:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/gear/"+model+".json"))
    begin_phase("static-steer",{"config":config,"steerLimitRad":limit,"parked":true})
    for i in 241:
        var request:=1.-absf(i-120.)/60.
        var angle:=limit*request
        t.own.noseSteer=angle
        t.own.legSteer[0]=angle
        # A tandem installation has two fore and two aft steering
        # channels. Sweep the common crab offset as well as the pedal pair.
        for k in range(1,gear.legs.size()):
            var fit:Dictionary=gear.legs[k].get("support",{})
            if float(fit.get("crosswind_deg",0.))>0.:
                t.own.legSteer[k]=request*deg_to_rad(float(fit.crosswind_deg)+float(fit.get("steer_deg",0.)))
        if not sample(t):return false
    return true

# Sink rate at first contact. A harder landing overloads the gear, and then
# there is no intact linkage to measure.
const LIMIT_SINK:=3.048

func touchdown()->bool:
    # The solver supplies actual normal loads, axle rotation and strut motion
    # every tick. The tyres start half a metre up, so a first run finds the
    # rate the aircraft gains on the way down.
    var cfg:={"aircraft":model,"sandbox":1,"scenario":0,"runway":2,"physicsHz":240,
        "weather":0,"loadout":3,"testTouchdown":true,"testHeight":0.,"testSink":1.5,"testSpeed":77.,
        "testPitch":1.2,"testBank":0.,"testGear":true,"fuel":.75,"assist":false,"assistLevel":0}
    var t:=exercise({"op":"start","config":cfg})
    if t.is_empty():return false
    var arrival:=0.
    for i in 720:
        if t.state.gearLoad.max()>0.:break
        arrival=-float(t.state.climb)
        t=exercise({"op":"frame","steps":1})
        if t.is_empty():return false
    var square:=LIMIT_SINK*LIMIT_SINK-arrival*arrival+1.5*1.5
    cfg.testSink=signf(square)*sqrt(absf(square))
    begin_phase("touchdown",cfg)
    t=exercise({"op":"start","config":cfg})
    if t.is_empty() or not sample(t):return false
    var first:=-1
    for i in 720:
        if first<0:arrival=-float(t.state.climb)
        t=exercise({"op":"frame","steps":1})
        if t.is_empty() or not sample(t):return false
        if first<0 and t.state.gearLoad.max()>0.:first=i
        if first>=0 and i>=first+240:
            print(model," touchdown at %.3f m/s"%arrival)
            return absf(arrival-LIMIT_SINK)<.15
    return false

func full_scan(t:Dictionary)->bool:
    begin_phase("clean",{"aircraft":model,"loadout":3})
    if not sample(t):return false
    for step in [["extend",1.],["retract",0.],["partial",.67],["reverse",.31],["resume",1.],["stow",0.]]:
        begin_phase(step[0])
        t=seek(sim,model,t,step[1],sample)
        if t.is_empty():return false
    for action in stage.rig.actuators:
        if action.label=="canopy hinge":
            if not sweep_hood(t):return false
            break
    return loaded_steering() and touchdown()

func run()->void:
    var models:=OS.get_cmdline_user_args()
    if models.has("--articulation"):
        articulation=true
        models.remove_at(models.find("--articulation"))
    if models.is_empty():models=PackedStringArray(["A340-313"])
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    for id in models:
        model=id
        if not profiles.has(model) or not stage.inspect(sim,{"loadout":3 if articulation else 0},model,0,profiles[model],"plan"):quit(3);return
        if stage.frame.own.id!=model:quit(3);return
        var t:=seek(sim,model,stage.frame,0.)
        if t.is_empty():quit(4);return
        frames=0
        if articulation:
            motion=FileAccess.open(folder+model+"-articulation.jsonl",FileAccess.WRITE)
            if motion==null or not full_scan(t):
                push_error(model+" incomplete articulation at "+phase)
                quit(4)
                return
            motion.flush()
            if motion.get_error()!=OK:quit(4);return
            motion.close()
            print(model," articulation samples ",frames)
            continue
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
