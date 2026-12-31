# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Where the drawn tyres meet the ground, for every type in four states:
## parked in the hangar, rolling on a runway, hanging at full extension and
## stowed. The gap is measured from the vertices of the wheel nodes, so an
## outdated model, a wrong datum and a wrong compression all show up.
## godot --path native -s res://tests/gear_states.gd -- [<ID>...] [--shots 1]
## Fails when a tyre that carries load is drawn off the ground, and when a rim
## changes shape or reaches the ground. Only the rubber may yield.
## Writes build/pictures/motion/gear-states.json and, with --shots, one side
## and one front view per state from the same camera.
const STUDIO=preload("res://bay.gd")
const RIG=preload("res://rig.gd")
const SWEEP=preload("res://tests/gear_sweep.gd")
const TYRE=preload("res://tyre_shape.gd")
var stage:=STUDIO.new()
var data:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/motion/")
var sim:RefCounted
var model:=""
var shots:=false
var report:Dictionary={}
## A parked or rolling tyre has to be drawn on the ground.
const CONTACT_GAP:=.005
var faults:=0
# Per wheel node: leg index and the vertices in the frame of the node.
var tyres:Array=[]

func _initialize()->void:
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(2);return
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):quit(2);return
    root.add_child(stage)
    stage.size=Vector2i(1040,650)
    call_deferred("run")

func collect()->void:
    tyres.clear()
    for action in stage.rig.actuators:
        if action.label!="wheel":continue
        var node:Node3D=action.node
        var points:=PackedVector3Array()
        var metal:=PackedVector3Array()
        for child in node.find_children("*","MeshInstance3D",true,false):
            var local:Transform3D=node.global_transform.affine_inverse()*child.global_transform
            for surface in child.mesh.get_surface_count():
                for v in child.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
                    if child.get_meta("rubber",false):points.append(local*v)
                    else:metal.append(local*v)
        # Only the tread can touch the ground.
        var reach:=0.
        for p in points:reach=maxf(reach,Vector2(p.y,p.z).length())
        var tread:=PackedVector3Array()
        for p in points:
            if Vector2(p.y,p.z).length()>.93*reach:tread.append(p)
        tyres.append({"leg":int(node.get_meta("leg",int(action.part)-13)),"node":node,"points":tread,
            "coats":action.tyres,"rim":node.get_meta("casing",[0.,0.]),"metal":metal})

## What the shader received. No height means an unloaded, round tyre.
func footprint(tyre:Dictionary)->Vector4:
    if tyre.coats.is_empty():return Vector4.ZERO
    var value=tyre.coats[0].get_shader_parameter("footprint")
    if value==null or value.z<=0.:return Vector4.ZERO
    # The test points are in the frame of the wheel, not of one tyre mesh.
    return value-Vector4(0.,0.,float(tyre.coats[0].get_meta("axle",0.))*value.w,0.)

## Largest change of a rim radius in the airframe, and the least height of the
## rim over the plane. A squashed rim shows in the first, a flat tyre in the second.
func rims(plane:float)->Dictionary:
    var bend:=0.
    var least:=INF
    for tyre in tyres:
        var pose:Transform3D=tyre.node.global_transform
        for p in tyre.metal:
            var q:Vector3=pose*p
            bend=maxf(bend,absf(q.distance_to(pose.origin)-p.length()))
            least=minf(least,q.y-plane)
    return {"bend":snappedf(bend,.00001),"clear":snappedf(least,.0001)}

## Lowest tread point of every leg over a plane at the given height.
func gaps(plane:float)->Array:
    var out:Array=[]
    for tyre in tyres:
        while out.size()<=tyre.leg:out.append(INF)
        var pose:Transform3D=tyre.node.global_transform
        var low:=INF
        var tread:=footprint(tyre)
        for p in tyre.points:
            low=minf(low,(pose*TYRE.press(p,tread,tyre.rim[0],tyre.rim[1])).y)
        out[tyre.leg]=minf(out[tyre.leg],low-plane)
    return out

func still(label:String,height:float,length:float)->void:
    if not shots:return
    stage.platform.visible=true
    var chart:Array=report[model].contact
    var aim:=Vector3(0.,-.45*height,.5*(float(chart[1])+float(chart[2])))
    for view in [["side",Vector3(-1.,.06,0.)],["front",Vector3(-.42,-.02,-1.)]]:
        stage.camera.set_perspective(24.,.05,900.)
        stage.camera.look_at_from_position(aim+view[1].normalized()*length*(1.75 if view[0]=="side" else 1.5),aim)
        stage.repaint()
        for i in 3:await RenderingServer.frame_post_draw
        if stage.get_texture().get_image().save_png(folder+model+"-state-"+label+"-"+view[0]+".png")!=OK:push_error("save "+label)

func rounded(values:Array)->Array:
    return values.map(func(v):return snappedf(float(v),.0001))

func rolling(contact:Array,charts:Dictionary)->Dictionary:
    var air:RefCounted=ClassDB.instantiate("FlightRuntime")
    if not air.open(data):return {}
    var config:={"aircraft":model,"runway":0,"scenario":0,"weather":0,"assist":false,"assistLevel":0,"physicsHz":240,
        "loadout":0,"fuel":.75,"sandbox":1,"testHeight":maxf(4.,float(contact[0])+.05),"testGear":true,"testSpeed":30.,"testSink":.2,
        "testPitch":0.,"testBank":0.,"testPower":0.}
    var packet:Dictionary=JSON.parse_string(air.exchange(JSON.stringify({"op":"start","config":config})))
    if not packet.get("ok",false):push_error(model+" "+str(packet.get("error","")));return {}
    # Let the bounce die away, then take the frame with the least vertical speed.
    var best:Dictionary={}
    var quiet:=INF
    for i in 240:
        packet=JSON.parse_string(air.exchange(JSON.stringify({"op":"frame","steps":12})))
        if not packet.get("ok",false):push_error(model+" "+str(packet.get("error","")));return {}
        var speed:=absf(float(packet.state.climb)) if packet.state.has("climb") else 0.
        if i>=120 and packet.state.gearLoad.min()>0. and speed<=quiet:
            quiet=speed
            best=packet
    air.close()
    return best if not best.is_empty() else packet

func run()->void:
    var models:=PackedStringArray()
    var args:=OS.get_cmdline_user_args()
    var i:=0
    while i<args.size():
        if args[i]=="--shots":shots=args[i+1]=="1";i+=1
        else:models.append(args[i])
        i+=1
    var charts:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    if models.is_empty():
        for id in charts:
            if FileAccess.file_exists("res://generated/"+id+".scn"):models.append(id)
    for id in models:
        model=id
        var chart:Dictionary=charts[id]
        var contact:Array=chart.contact_m
        var row:={"contact":contact,"static":float(chart.get("reference_compression_m",.112))}
        report[model]=row
        var length:=maxf(float(contact[2])-float(contact[1]),2.2*float(contact[3]))*1.25
        # Parked. The hangar places the plane at the height the core reports.
        stage.choose_backdrop(1)
        for loadout in [0,3]:
            if not stage.inspect(sim,{"loadout":loadout},model,0,chart,"hangar") or stage.frame.own.id!=model:quit(3);return
            if loadout==0:collect()
            await process_frame
            row["parked%d"%loadout]={"gap":rounded(gaps(stage.platform.global_position.y)),"compression":rounded(stage.frame.own.compression),
                "rim":rims(stage.platform.global_position.y),"agl":float(stage.frame.state.agl),"pitch":float(stage.frame.own.angles[1])}
            if loadout==0:await still("parked",float(contact[0]),length)
        # Rolling. Same body axes, with the attitude and height of the packet.
        var packet:=rolling(contact,charts)
        if packet.is_empty():quit(4);return
        stage.rig.basis=RIG.orientation([packet.own.angles[0],packet.own.angles[1],0.])
        stage.rig.pose(packet.own,float(packet.state.time),packet.state)
        stage.platform.position.y=-float(packet.state.agl)
        row.rolling={"gap":rounded(gaps(stage.platform.global_position.y)),"compression":rounded(packet.own.compression),
            "rim":rims(stage.platform.global_position.y),"agl":float(packet.state.agl),"pitch":float(packet.own.angles[1]),"mps":float(packet.state.get("tas",0.)),"load":packet.state.gearLoad}
        await still("rolling",float(contact[0]),length)
        # Extended, then stowed. No load, level, the plane at full extension.
        if not stage.inspect(sim,{"loadout":0},model,0,chart,"plan"):quit(3);return
        var t:=stage.frame
        for step in [["extended",1.],["stowed",0.]]:
            t=SWEEP.seek(sim,model,t,step[1])
            if t.is_empty():quit(4);return
            stage.rig.basis=Basis.IDENTITY
            stage.platform.position.y=-float(contact[0])
            stage.rig.pose(t.own,float(t.state.time),t.state)
            row[step[0]]={"gap":rounded(gaps(stage.platform.global_position.y)),"compression":rounded(t.own.compression)}
            await still(step[0],float(contact[0]),length)
        for tyre in tyres:
            if tyre.coats.is_empty():
                faults+=1
                push_error("%s leg %d: no rubber bound to the wheel"%[model,tyre.leg])
        for state in ["parked0","parked3","rolling"]:
            var rim:Dictionary=row[state].rim
            if rim.bend>.0002 or rim.clear<.01:
                faults+=1
                push_error("%s %s: rim bent %.5f m, %.4f m over the ground"%[model,state,rim.bend,rim.clear])
            for leg in row[state].gap.size():
                if absf(row[state].gap[leg])>CONTACT_GAP:
                    faults+=1
                    push_error("%s leg %d %s: tyre drawn %.4f m off the ground"%[model,leg,state,row[state].gap[leg]])
        print(model," parked ",row.parked0.gap," loaded ",row.parked3.gap," rolling ",row.rolling.gap," extended ",row.extended.gap," rim ",row.parked3.rim)
    var out:=FileAccess.open(folder+"gear-states.json",FileAccess.WRITE)
    out.store_string(JSON.stringify(report,"  "))
    out.close()
    stage.free()
    sim.close()
    await process_frame
    quit(5 if faults else 0)
