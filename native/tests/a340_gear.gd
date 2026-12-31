# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Headless test. The aeroplane is controlled by the independent flight trial.
const ID:="A340-313"
const TAPE=preload("res://flight_tape.gd")
const RIG=preload("res://rig.gd")
const HZ:=240
var sim:RefCounted
var rig:=RIG.new()
var tape:=TAPE.new()

func _initialize()->void:
    call_deferred("run")

func run()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    root.add_child(rig)
    if not sim or not sim.open(ProjectSettings.globalize_path("res://../data")) or not rig.open(ID,false):
        quit(2)
        return
    if rig.parts.size()<=35 or rig.parts[35]==null:
        push_error("Centre strut missing from the baked scene")
        quit(2)
        return
    var passed:=trial()
    tape.finish()
    if not passed:push_error("Centre strut live / ACR check failed")
    quit(0 if passed else 1)

func trial()->bool:
    var config:={"aircraft":ID,"runway":0,"scenario":0,"weather":0,"assist":false,"assistLevel":0,
        "physicsHz":HZ,"loadout":3,"fuel":.75,"sandbox":1,"testHeight":5.13,"testGear":true,
        "testSpeed":38.,"testSink":.3,"testPitch":0.,"testBank":0.}
    if not tape.begin(config,"gear-test",false,"user://gear-test","",HZ):return false
    var snapshots:=[]
    var peak:=0.
    var loaded:=-1
    for i in 61:
        var request:={"op":"start","config":config,"archive":true} if i==0 else {"op":"frame","steps":4,"archive":true}
        var text:String=sim.exchange(JSON.stringify(request))
        var packet:Dictionary=JSON.parse_string(text)
        if not packet.get("ok",false):
            print(packet.get("error",""))
            return false
        if packet.own.id!=ID or packet.own.motors.size()!=4 or packet.own.integrity<.99:return false
        # The mechanism field predates multi-support telemetry and reserves six slots.
        if packet.own.get("mechanism",[]).size()<4:return false
        for channel in ["legs","legSteer","wheel","compression","wheelMps","wheelRate","strutMotion"]:
            if packet.own.get(channel,[]).size()!=4:return false
        for channel in ["tyres","gearLoad","tireC","tireWear","struts"]:
            if packet.state.get(channel,[]).size()!=4:return false
        for leg in 4:
            var tyres:Array=packet.state.tyres[leg]
            if tyres.size()!=[2,4,4,2][leg]:return false
            var force:=0.
            for tyre in tyres:force+=float(tyre.loadN)
            if i>0 and absf(force-float(packet.state.gearLoad[leg]))>.1:return false
            var actual:Dictionary=packet.state.struts[leg]
            if actual.pistonM>actual.strokeM or actual.lossW<0. or actual.springJ<0.:return false
            var sensor:Array=packet.own.strutMotion[leg]
            if sensor.size()!=4 or sensor.slice(0,3)!=[actual.pistonM,actual.tyreM,actual.bufferM]:return false
            var depth:=0.
            for tyre in tyres:depth+=float(tyre.stroke)/tyres.size()
            if absf(actual.pistonM+actual.tyreM+actual.bufferM-depth)>.000003:return false
        peak=maxf(peak,float(packet.state.gearLoad[3]))
        if packet.state.gearLoad[3]>10000. and packet.own.compression[3]>.03 and absf(packet.own.wheelRate[3])>10.:
            loaded=i
        tape.capture(packet,text,sim,request)
        snapshots.append(text)
    tape.finish()
    print("A340 rolling, peak centre N ",peak,", last loaded frame ",loaded)
    if loaded<=0:return false
    var reader:=TAPE.new()
    if not reader.load_index(tape.template+".acr") or reader.ticks.size()!=snapshots.size():return false
    for i in [loaded,0,60,loaded]:
        var row:Dictionary=reader.result(i)
        if row.get("packet","")!=snapshots[i]:return false
        var packet:Dictionary=row.frame
        var field:PackedFloat32Array=packet.recorded_fields[0]
        if field.size()!=64*64*4 or field[4*(61*64+1)+3]<=0.:return false
        rig.pose(packet.own,float(packet.tick)/HZ,packet.state)
        var centre_axles:=0
        for item in rig.actuators:
            if item.part==35 and item.label=="wheel":
                centre_axles+=1
                var axis:Basis=item.node.basis
                if absf(angle_difference(atan2(axis.y.z,axis.z.z),-float(packet.own.wheel[3])))>.00001:return false
                var radius:float=packet.own.strutMotion[3][3]
                if absf(radius*(1.-axis.determinant())-packet.state.struts[3].tyreM)>.000005:return false
            if item.part==35 and item.label=="oleo" and absf(item.node.position.y+item.extension-packet.state.struts[3].pistonM-packet.state.struts[3].bufferM)>.00001:
                return false
        if centre_axles==0:return false
    # A pre-extension recording contains only the original three wheel arrays.
    var legacy:Dictionary=reader.result(loaded).frame.own
    for key in ["legs","wheel","compression","wheelMps","wheelRate","mechanism"]:
        legacy[key].resize(3)
    legacy.erase("legSteer")
    legacy.erase("strutMotion")
    rig.pose(legacy,0.)
    if not rig.parts[35].visible:return false
    legacy.damage=[{"id":35,"detached":true}]
    rig.pose(legacy,0.)
    if rig.parts[35].visible or not rig.parts[14].visible or not rig.parts[15].visible:return false
    print("A340 ACR ",snapshots.size()," packets, 4 seeks, 3-leg fallback and centre-only detachment OK")
    rig.restore_structure()
    return heavy_landing(config)

func heavy_landing(config:Dictionary)->bool:
    config.merge({"testHeight":5.4,"testSpeed":50.,"testSink":28.},true)
    if not tape.begin(config,"gear-impact",false,"user://gear-test","",HZ):return false
    var lost:=-1
    var peak:=0.
    for i in 90:
        var request:={"op":"start","config":config,"archive":true} if i==0 else {"op":"frame","steps":1,"archive":true}
        var text:String=sim.exchange(JSON.stringify(request))
        var packet:Dictionary=JSON.parse_string(text)
        if not packet.get("ok",false):return false
        peak=maxf(peak,float(packet.state.gearLoad[3]))
        tape.capture(packet,text,sim,request)
        if lost<0:
            for damage in packet.own.damage:
                if int(damage.id)==35 and damage.detached:lost=i
        elif i>=lost+4:break
    tape.finish()
    if lost<=0 or peak<=0.:return false
    var reader:=TAPE.new()
    if not reader.load_index(tape.template+".acr"):return false
    for i in [lost+4,0,lost+4]:
        var packet:Dictionary=reader.result(i).frame
        rig.restore_structure()
        rig.pose(packet.own,float(packet.tick)/HZ,packet.state)
        if rig.parts[35].visible!=(i==0):return false
        if i>0 and (packet.state.gearLoad[3]!=0. or packet.own.wheelRate[3]!=0.):return false
    print("A340 impact, peak centre N ",peak,", separated at tick ",lost,", zero residual load in ACR")
    return true
