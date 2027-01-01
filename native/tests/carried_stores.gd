# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Silent, generated cases. No screenshot, cockpit camera or sound device.
const RIG=preload("res://rig.gd")
const TAPE=preload("res://flight_tape.gd")
const FX=preload("res://effects.gd")
const FITS:={
    "Su-15TM":[[4,4,9,9,8,8],0,[0,0]],
    "Lightning-F6":[[36,36,0,0,0,0],0,[0,0]],
    "Mirage-2000-5":[[40,40,35,35,35,35],0,[0,0]],
    "F-15C":[[37,38,38,37,16,37,38,16],17,[17,17]],
    "MiG-29A":[[7,7,5,5,5,5],18,[0,0]],
    "F-20":[[19,19,2,2,3,3],19,[0,0]],
    "J-7G":[[22,22,13,13,0,0],21,[0,0]],
    "J-10A":[[25,25,26,26,14,14],24,[0,0]],
    "J-8I":[[43,43,43,43,0,0],27,[0,0]],
    "F-CK-1A":[[28,28,31,31,29,29,30,30],0,[0,0]],
    "F-5A":[[20,20,10,10,0,0],20,[0,0]],
    "F-5E":[[31,31,31,31,31,31],0,[0,0]],
    "J-12":[[23,23,0,0,0,0],0,[0,0]],
    "B737-800":[[0,0,0,0,0,0],0,[0,0]]
}
var runtime:RefCounted
var checks:=0
var failures:=0

func _initialize()->void:
    if DisplayServer.get_name()!="headless":
        quit(2)
        return
    _test.call_deferred()

func check(ok:bool,message:String)->void:
    checks+=1
    if not ok:
        failures+=1
        push_error(message)

func run_request(request:Dictionary)->Dictionary:
    var data:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify(request,"",false,true)))
    check(data.get("ok",false),"simulation rejected "+str(data.get("error","")))
    return data

func config_for(model:String)->Dictionary:
    var fit:Array=FITS[model]
    return {"aircraft":model,"weather":0,"fuel":.5,"externalFuel":.625,"physicsHz":120,
        "centerTank":fit[1],"wingTanks":fit[2],"stations":fit[0]}

func _test()->void:
    runtime=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(ProjectSettings.globalize_path("res://../data")):
        quit(2)
        return
    for model in FITS:
        var cfg:=config_for(model)
        var stand:=run_request({"op":"stand","config":cfg})
        if not stand.get("ok",false):continue
        var packet:Dictionary=stand.own
        if model=="B737-800":
            check(packet.externalFuelKg==0. and packet.centerTank==0 and packet.mounts.all(func(row):return row[0]==0),"liner acquired external stores")
            continue
        var rig:=RIG.new()
        root.add_child(rig)
        if not rig.open(model):
            check(false,"missing aircraft "+model)
            rig.free()
            continue
        rig.pose(packet,0.)
        var wet_count:=0
        for i in packet.mounts.size():
            var row:Array=packet.mounts[i]
            if row[0]==0:continue
            var carrier:Node3D=rig.parts[24+i]
            var label:String=model+" / "+str(i)
            check(carrier!=null and carrier.visible,"carrier not visible "+label)
            if carrier==null:continue
            var hook:Node3D
            for child in carrier.get_children():
                match child.get_meta("label",""):
                    "tank adapter":check(child.visible==(row.size()>=12),"wet adapter "+label)
                    "dry adapter":check(child.visible==(row.size()<12),"dry adapter "+label)
                    "store":hook=child
            check(hook!=null and hook.visible and hook.get_child_count()==1,"payload hook "+label)
            if hook==null or hook.get_child_count()!=1:continue
            var model_root:Node3D=hook.get_child(0)
            check(model_root.get_meta("type","")=="store-"+str(int(row[0])),"wrong model "+label)
            var anchor:Vector3=rig.to_local(hook.global_position)
            check(anchor.distance_to(RIG.vec(row[7]))<.003,"model and support datums differ "+label+" "+str(anchor))
            if row.size()<12:continue
            wet_count+=1
            check(absf(float(row[8])/float(row[9])-.625)<.0001,"external fuel fraction "+label)
        if model=="Mirage-2000-5":
            check(wet_count==0 and packet.mounts.size()==6,"unexpected drop tank on "+model)
            for k in range(2,6):check(packet.mounts[k][0]==35,"missing MICA "+str(k))
        elif model=="F-5E":
            check(wet_count==0 and packet.mounts.size()==6,"F-5E dry pylons")
            for k in 6:check(packet.mounts[k][0]==31,"missing P4 on "+str(k))
        elif model=="Su-15TM":
            check(wet_count==0 and packet.mounts.size()==6,"unexpected station on "+model)
            for k in 6:check(packet.mounts[k][0]==cfg.stations[k],"missing training fixture "+str(k))
        elif model=="Lightning-F6":
            check(wet_count==0 and packet.mounts.size()==6,"unexpected station on "+model)
            for k in 6:
                check(packet.mounts[k][0]==cfg.stations[k],"wrong cheek fitting "+str(k))
                if k<2:
                    var mount:Node3D=rig.parts[24+k]
                    check(mount!=null and mount.get_parent()==rig.parts[0] and not mount.get_meta("followsWing",false),
                        "Lightning cheek fitting attached to wing")
        else:check(wet_count>0,"missing wet support "+model)
        if OS.get_cmdline_user_args().has("--gear-motion"):
            _gear_motion(model,rig,packet)
        for mode in [1,3,4,5,6,0]:
            rig.inspect(mode)
            rig.pose(packet,0.)
        var bare:=run_request({"op":"stand","config":{"aircraft":model,"loadout":3}})
        rig.pose(bare.own,0.)
        for i in range(24,rig.parts.size()):
            if rig.parts[i]!=null:check(not rig.parts[i].visible,"clean configuration retained rail "+model+" "+str(i))
        rig.free()
    _broken_shells()
    _paired_motors()
    _cheeks()
    await _fragment_ownership()
    _replay()
    runtime.close()
    print("Carried stores checks=",checks," failures=",failures)
    quit(0 if failures==0 else 3)

func _paired_motors()->void:
    # Pass exactly the same physical readings through both native views.
    # A different object id or simulation clock must not move the nozzle.
    var fx:=FX.new()
    root.add_child(fx)
    fx.open(null,0)
    var geo:=preload("res://geo.gd").new()
    var visible_models:=0
    var samples:=0
    for article in run_request({"op":"info"}).trialStores:
        var model:=int(article.id)
        var query:={"op":"store_curve","type":model,"height":0.}
        var table:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify(query)))
        if not table.get("ok",false):continue
        var asset:=RIG.component(model)
        var aft:float=asset.get_meta("extent")[1][2]
        asset.free()
        var display:=preload("res://store_drive.gd").new()
        root.add_child(display)
        display.setup(model,aft)
        visible_models+=1
        for height in [0.,12000.]:
            if height!=0.:
                query.height=height
                table=run_request(query)
            for tick in [0,17,62,85,17]:
                var row:Array=table.samples[tick]
                display.sample(row,float(table.pressurePa),table.jets[tick])
                var entry:={"id":model+900,"type":model,"ambientPa":table.pressurePa,
                    "velocity":[0.,0.,-1.],"position":[26.,119.,height],"axis":[0.,0.,-1.],
                    "power":row[1],"smoke":row[3],"motorSeconds":row[0],"jet":table.jets[tick]}
                fx.clock=12.+float(samples)
                fx._moving({"objects":[entry],"decoys":[]},geo,0)
                var plume:=fx.sources[model+900].get_node("Burn") as MeshInstance3D
                check(plume.visible==display.visible,"motor heat visibility")
                if display.visible:
                    check(plume.transform.is_equal_approx(display.transform),"airborne and manual nozzle mismatch")
                    check(plume.get_instance_shader_parameter("motor")==display.get_instance_shader_parameter("motor"),
                        "burn clock did not survive a reverse seek")
                samples+=1
        display.free()
    fx.free()
    check(visible_models>=25,"missing live motor families")
    print("Shared exhaust ",visible_models," motors, ",samples," flight and manual comparisons")

func _broken_shells()->void:
    var costs:=PackedInt64Array()
    var contours:=0
    var meshes:=0
    var articles:Array=run_request({"op":"info"}).trialStores
    for info in articles:
        var original:=RIG.component(int(info.id))
        var bounds:Array=original.get_meta("extent")
        var front:float=bounds[0][2]
        var back:float=bounds[1][2]
        var original_surface:Mesh=original.get_meta("shells")[0].mesh
        for u in [.25,.5,.78]:
            var cut:=lerpf(front,back,u)
            for left in [true,false]:
                var item:=RIG.component(int(info.id))
                var limits:=[front,cut] if left else [cut,back]
                var began:=Time.get_ticks_usec()
                preload("res://store_fragment.gd").trim(item,limits,(limits[0]+limits[1])*.5)
                costs.append(Time.get_ticks_usec()-began)
                if item.has_node("TornRim"):contours+=1
                var display:Array=item.get_meta("shells",[])
                var idx:=0
                for src:MeshInstance3D in original.get_meta("shells"):
                    var local:=src.transform
                    var group:=src.get_parent()
                    while group!=original:
                        local=group.transform*local
                        group=group.get_parent()
                    var reference:=preload("res://store_fragment.gd")._clip(src.mesh,local,limits[1] if left else limits[0],left)
                    if not reference.get_surface_count():continue
                    if idx>=display.size():
                        check(false,"missing shell on "+str(info.id))
                        break
                    var got:Mesh=display[idx].mesh
                    idx+=1
                    check(got.get_surface_count()==reference.get_surface_count(),"lost surface")
                    for k in mini(got.get_surface_count(),reference.get_surface_count()):
                        var a:=got.surface_get_arrays(k)
                        var b:=reference.surface_get_arrays(k)
                        check(got.surface_get_material(k)==reference.surface_get_material(k),"lost surface material")
                        for slot in [Mesh.ARRAY_VERTEX,Mesh.ARRAY_NORMAL,Mesh.ARRAY_TEX_UV,Mesh.ARRAY_COLOR,Mesh.ARRAY_INDEX]:
                            if failures<2 and a[slot]!=b[slot]:
                                for j in mini(a[slot].size(),b[slot].size()):
                                    if a[slot][j]!=b[slot][j]:
                                        print("Cut vertex ",j," native ",a[slot][j]," reference ",b[slot][j]," difference ",a[slot][j]-b[slot][j])
                                        break
                            check(a[slot]==b[slot],"trim differs %d at %.2f channel %d"%[info.id,u,slot])
                        meshes+=1
                check(idx==display.size(),"extra shell on "+str(info.id))
                RIG.inspect_store(item,5)
                check(not item.has_node("FunctionalGroups"),"full core drawn on fragment")
                var low:=INF
                var high:=-INF
                for shell:MeshInstance3D in item.get_meta("shells"):
                    var pose:=shell.transform
                    var parent:=shell.get_parent()
                    while parent!=item:
                        pose=parent.transform*pose
                        parent=parent.get_parent()
                    for k in shell.mesh.get_surface_count():
                        var arr:=shell.mesh.surface_get_arrays(k)
                        for index in arr[Mesh.ARRAY_INDEX]:
                            var local:Vector3=pose*arr[Mesh.ARRAY_VERTEX][index]
                            low=minf(low,local.z)
                            high=maxf(high,local.z)
                check(absf(low-limits[0])<.003 and absf(high-limits[1])<.003,
                    "invalid detached section "+str([info.id,low,high,limits]))
                item.free()
        var fresh:=RIG.component(int(info.id))
        check(fresh.get_meta("shells")[0].mesh==original_surface,"shared mesh clipped")
        fresh.free()
        original.free()
    check(contours>0 and ClassDB.class_exists("FlightStoreSection"),"native section geometry missing")
    print("Closed wall contours ",contours," trimmed surfaces ",meshes)
    costs.sort()
    print("Section us count ",costs.size()," median ",costs[costs.size()/2]," p95 ",costs[int(.95*costs.size())])

func _cheeks()->void:
    var model:="Lightning-F6"
    var runway:=-1
    var sites:Array=JSON.parse_string(FileAccess.get_file_as_string("res://../data/airfields.json"))
    for i in sites.size():
        if sites[i].id=="RCBS" and sites[i].end=="06":runway=i
    check(runway>=0,"missing runway for Lightning check")
    if runway<0:return
    var rig:=RIG.new()
    root.add_child(rig)
    if not rig.open(model):
        check(false,"missing Lightning-F6")
        rig.free()
        return
    var fit:={"aircraft":model,"scenario":2,"runway":runway,"fuel":.75,"weather":0,"loadout":0,"physicsHz":540}
    var clean:=fit.duplicate()
    clean.loadout=3
    var clean_frame:=run_request({"op":"start","config":clean})
    var tape:=TAPE.new()
    if not tape.begin(fit,"cheek fittings",false,"user://stores-test","",540):
        check(false,"could not start Lightning recording")
        rig.free()
        return
    var rows:=[]
    for i in 6:
        var cmd:={"op":"start","config":fit,"archive":true} if i==0 else {"op":"frame","steps":12,"archive":true}
        var result:String=runtime.exchange(JSON.stringify(cmd,"",false,true))
        var frame:Dictionary=JSON.parse_string(result)
        if not frame.get("ok",false):
            check(false,"failed Lightning flight")
            tape.finish()
            rig.free()
            return
        if i==0:
            check(absf(frame.state.mass-clean_frame.state.mass-316.)<.1,"incorrect loaded mass")
            check(frame.own.gear>.999 and clean_frame.own.gear>.999,"incorrect runway state")
        tape.capture(frame,result,runtime,cmd)
        rows.append(frame.own.mounts)
    tape.finish()
    if not tape.load_index(tape.path) or tape.ticks.size()!=6:
        check(false,"incomplete Lightning recording")
        rig.free()
        return
    for index in [5,0,3,-1,4,0]:
        var frame:Dictionary=clean_frame if index<0 else tape.result(index).frame
        if index>=0:
            check(frame.own.mounts==rows[index],"recorded fitting changed on seek")
        rig.restore_structure()
        rig.pose(frame.own,float(frame.state.time),frame.state)
        for i in 6:
            var loaded:bool=index>=0 and i<2
            check(frame.own.mounts[i][0]==(36 if loaded else 0),"Lightning preset changed")
            var fitting:Node3D=rig.parts[24+i]
            check((fitting!=null and fitting.is_visible_in_tree())==loaded,"Lightning rail visibility")
            if fitting==null or i>=2:continue
            var hooks:=fitting.get_children().filter(func(n):return n.get_meta("label","")=="store")
            check(hooks.size()==1 and hooks[0].get_child_count()==int(loaded),"missing or retained exhibit")
    rig.free()

static func _pose_row(node:Node3D)->Array:
    var t:=node.global_transform
    var r:=t.basis.x
    var u:=t.basis.y
    var a:=t.basis.z
    return [r.x,r.y,r.z,u.x,u.y,u.z,a.x,a.y,a.z,t.origin.x,t.origin.y,t.origin.z]

func _gear_motion(model:String,rig:Node3D,packet:Dictionary)->void:
    var out:=FileAccess.open("res://../local/bake/"+model+".carriers.jsonl",FileAccess.WRITE)
    if out==null:
        check(false,"missing local/bake")
        return
    var members:={}
    for node in rig.asset.find_children("*","MeshInstance3D",true,false):
        if node.get_meta("part",-1) in [13,14,15]:
            members[str(node.name).get_slice("_",0).substr(1).to_int()]=node
    var hooks:={}
    var types:={}
    for action in rig.actuators:
        if action.label!="store" or action.slot>=packet.mounts.size():continue
        var row:Array=packet.mounts[action.slot]
        if row[0]<=1:continue
        hooks[action.slot]=action.node
        types[action.slot]=int(row[0])
    var loadout:=run_request({"op":"loadout","config":config_for(model)})
    out.store_line(JSON.stringify({"model":model,"stores":types,"members":members.keys(),
        "options":loadout.options,"weights":loadout.weights,"guns":loadout.guns}))
    var count:=0
    var step:=1 if OS.get_cmdline_user_args().has("--every-tick") else 4
    for target in [1,0]:
        var complete:=false
        for j in 1200/step:
            var gear:={}
            var carriers:={}
            for id in members:
                if members[id].is_visible_in_tree():gear[id]=_pose_row(members[id])
            for i in hooks:carriers[i]=_pose_row(hooks[i])
            out.store_line(JSON.stringify({"tick":count,"legs":packet.legs,"gear":gear,"carriers":carriers}))
            if (target==1 and packet.legs.min()>.9995) or (target==0 and packet.legs.max()<.0005):
                complete=true
                break
            var next:=run_request({"op":"stand","buttons":[["gear",target]],"steps":step})
            if not next.get("ok",false):break
            packet=next.own
            rig.pose(packet,float(next.tick)/120.)
            count+=step
        check(complete,"gear did not reach stop on "+model)
    out.close()

func _fragment_ownership()->void:
    # Independent arrival of the structural and rack channels must not
    # create a second payload. Include a seek straight to a separated rail.
    var flight:=run_request({"op":"stand","config":config_for("F-15C")})
    var rig:=RIG.new()
    root.add_child(rig)
    if not rig.open("F-15C"):
        check(false,"missing Eagle")
        rig.free()
        return
    const SLOT:=3
    const MEMBER:=24+SLOT
    var parent:Node3D=rig.parts[MEMBER].get_parent()
    for mode in [0,5,0]:
        rig.inspect(mode)
        for phase in ["both","intact","rack","structure","empty","intact"]:
            var p:Dictionary=flight.own.duplicate(true)
            var code:=int(p.mounts[SLOT][0])
            if phase in ["both","rack","empty"]:
                p.mounts[SLOT][1]=3 if phase=="empty" else 4
                p.mounts[SLOT][6]=0.
            if phase in ["both","structure"]:p.damage.append({"id":MEMBER,"detached":true})
            rig.restore_structure()
            rig.load_field(runtime.skin_field(0))
            rig.pose(p,0.)
            var fitted:Node3D=rig.parts[MEMBER]
            var hook:Node3D=fitted.get_children().filter(func(n):return n.get_meta("label","")=="store")[0]
            check(fitted.is_visible_in_tree()==(phase in ["empty","intact"]),"wrong rail state "+phase)
            check(hook.is_visible_in_tree()==(phase=="intact"),"ghost payload "+phase)
            var loose:Node3D=rig.fragment(MEMBER,[],[],code if phase=="both" else 0)
            root.add_child(loose)
            var payload:Node3D=loose.get_children().filter(func(n):return n.get_meta("label","")=="store")[0]
            check(payload.visible==(phase=="both") and payload.get_child_count()==int(phase=="both"),"stale debris fit")
            # Let the rendering server register the fragment's private
            # materials before releasing it, as in a real replay frame.
            await process_frame
            loose.queue_free()
            if phase=="both":
                var wing:=rig.fragment(int(parent.get_meta("part")))
                root.add_child(wing)
                var replicas:=wing.find_children("*","Node3D",true,false).filter(func(n):return n.has_meta("pylon"))
                check(replicas.is_empty(),"wing fragment duplicated a separate carrier")
                await process_frame
                wing.queue_free()
    rig.free()

func _replay()->void:
    var cfg:=config_for("F-15C")
    var tape:=TAPE.new()
    if not tape.begin(cfg,"stores",false,"user://stores-test","",120):
        check(false,"could not start recording")
        return
    var rows:Array=[]
    for i in 25:
        var request:={"op":"frame","steps":1,"archive":true}
        if i==0:request={"op":"start","config":cfg,"archive":true}
        if i==12:request.buttons=[["jettison_tanks",1]]
        var raw:String=runtime.exchange(JSON.stringify(request,"",false,true))
        var frame:Dictionary=JSON.parse_string(raw)
        if not frame.get("ok",false):
            tape.finish()
            check(false,"flight failed")
            return
        tape.capture(frame,raw,runtime,request)
        rows.append(frame)
    tape.finish()
    var viewer:=TAPE.new()
    if not viewer.load_index(tape.template+".acr") or viewer.ticks.size()!=25:
        check(false,"incomplete tape")
        return
    var archived:=viewer.rerun_config()
    check(archived.stations==cfg.stations and archived.wingTanks==cfg.wingTanks and
        archived.centerTank==17 and archived.externalFuel==cfg.externalFuel,"tape configuration changed")
    var fx:=FX.new()
    root.add_child(fx)
    fx.open(null,0)
    for i in [24,11,12,0]:
        var frame:Dictionary=viewer.result(i).frame
        check(frame.own.mounts==rows[i].own.mounts and frame.debris==rows[i].debris,"seek changed external stores")
        if i<12:
            check(frame.own.externalFuelKg>0. and frame.debris.is_empty(),"future jettison leaked into past")
        else:
            check(frame.own.externalFuelKg==0. and frame.debris.size()==3 and frame.state.weapon==FITS["F-15C"][0][0],"selective release lost a rail")
            for piece in frame.debris:
                var obj:=fx._part(piece,{})
                var shell:Node3D=obj.get_child(0)
                check(shell.get_meta("type","")=="store-17","detached tank used a placeholder")
                RIG.inspect_store(shell,5)
                RIG.tank_reading(shell,piece.fuelKg,piece.capacityKg,0.,piece.leakKgS)
                var display:=shell.get_node_or_null("FunctionalGroups")
                check(display!=null and absf(display.fuel_fill-piece.fuelKg/piece.capacityKg)<.001 and not display.transferring,
                    "detached display kept a pump or reset fuel")
                RIG.inspect_store(shell,0)
                # Reuse the recorded dimensions. Inject a single missing
                # sample to check the render mask without mutating the tape.
                var hit:Dictionary=piece.duplicate(true)
                var cells:=[]
                cells.resize(48)
                cells.fill(0)
                cells[0]=15
                hit["cells"]=cells
                hit["axis"]=2
                const LAST_PYLON:=63*64*4
                var sample:PackedFloat32Array
                sample.resize(64*64*4)
                sample[LAST_PYLON+7]=1.
                sample[LAST_PYLON+8]=.3125
                RIG.bind_fragment(shell,-1,sample)
                check(shell.get_meta("surface_data")[RIG.FRAGMENT_MASK+7]==0.,"pylon activated detached damage")
                fx._update_piece(obj,hit)
                check(shell.has_meta("detached_field") and shell.get_meta("surface_data")[RIG.FRAGMENT_MASK+8]==15.,
                    "eroded shell ignored detached grid")
                check(shell.get_meta("surface_data")[LAST_PYLON+8]==.3125,"detached grid changed the last pylon")
                obj.free()
    fx.free()
    viewer.finish()
    for i in rows.size():
        var request:={"op":"frame","steps":1,"archive":true}
        if i==0:request={"op":"start","config":archived,"archive":true}
        if i==12:request.buttons=[["jettison_tanks",1]]
        var frame:=run_request(request)
        check(frame.own.mounts==rows[i].own.mounts and frame.debris==rows[i].debris and
            frame.own.massCenter==rows[i].own.massCenter and frame.state.mass==rows[i].state.mass,
            "independent rerun differs at tick "+str(i))
