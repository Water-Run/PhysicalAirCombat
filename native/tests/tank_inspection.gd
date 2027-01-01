# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the installed exterior, actual stand snapshot, paused inspection
## and reverse seek. Pass --capture with a display for same-camera images.
const VIEW=preload("res://inspection.gd")
const REG=preload("res://components/registry.gd")
const HISTORY=preload("res://flight_history.gd")
const GAUGE=preload("res://flight_gauge.gd")
var runtime:RefCounted
var failed:=false
var capture:=false
var details:=false
var folder:=ProjectSettings.globalize_path("res://../build/pictures/tanks/")

func _initialize()->void:
    var data:=ProjectSettings.globalize_path("res://../data")
    REG.configure({"core":data,"roots":[]})
    REG.ready()
    runtime=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(data):
        quit(2)
        return
    call_deferred("run")

func check(ok:bool,message:String)->void:
    if not ok:
        failed=true
        push_error(message)

func names(id:String,profile:Dictionary)->void:
    var seen:={}
    for i:int in profile.engines.size():
        var part:int=7+i if i<2 else 14+i
        var title:=VIEW.label(part,id)
        check(not seen.has(title),id+" duplicate engine "+title)
        seen[title]=true
        var x:float=profile.engines[i].point[1]
        if profile.engines.size()==1:check(title=="发动机",id+" single engine")
        elif x<0.:check(title.begins_with("左"),id+" port engine")
        elif x>0.:check(title.begins_with("右"),id+" starboard engine")
        elif profile.engines.size()==3:check(title.begins_with("中央"),id+" centre engine")
        else:check(title.begins_with("下置" if i==0 else "上置"),id+" stacked engine")
        var event:={"actor":0,"target":1,"key":"direct","received":[{"part":part,"openingM2":0.,"workJ":10.}]}
        var frame:={"own":{"id":"other"},"slot":0,"peers":[{"slot":1,"id":id}]}
        check(HISTORY.receipt(event,frame).sections==title,id+" event label")
    check(GAUGE.measure("rpm","auto",{},{"id":id},0)[0]==VIEW.label(7,id)+" 转速",id+" gauge label")

func stand(id:String,fraction:float)->Dictionary:
    var req:={"op":"stand","config":{"aircraft":id,"loadout":3,"fuel":fraction},"parked":true,"steps":1}
    return JSON.parse_string(runtime.exchange(JSON.stringify(req)))

func capture_view(view:VIEW,id:String,tag:String)->void:
    await process_frame
    await RenderingServer.frame_post_draw
    var image:Image=view.stage.get_texture().get_image()
    check(image.save_png(folder+id+"-"+tag+".png")==OK,id+" save")

func _box(size_:Vector3,center:Vector3,v:PackedVector3Array,t:PackedInt32Array)->void:
    var a:=AABB(center-size_*.5,size_)
    var first:=v.size()
    for i in 8:v.append(a.get_endpoint(i))
    for i in [0,2,3,0,3,1,4,5,7,4,7,6,0,1,5,0,5,4,2,6,7,2,7,3,0,4,6,0,6,2,1,3,7,1,7,5]:
        t.append(first+i)

func _area(v:PackedVector3Array)->float:
    var total:=0.
    for k in range(0,v.size(),3):total+=.5*(v[k+1]-v[k]).cross(v[k+2]-v[k]).length()
    return total

func section_geometry()->void:
    var v:=PackedVector3Array()
    var t:=PackedInt32Array()
    _box(Vector3(2.,2.,2.),Vector3.ZERO,v,t)
    check(is_equal_approx(_area(VIEW.SECTION.section(v,t,Vector4(0,1,0,0))),4.),"half-full box")
    check(is_equal_approx(_area(VIEW.SECTION.section(v,t,Vector4(1,1,0,0))),sqrt(2.)*4.),"tilted surface")
    _box(Vector3.ONE,Vector3.ZERO,v,t)
    check(is_equal_approx(_area(VIEW.SECTION.section(v,t,Vector4(0,1,0,0))),3.),"liquid bridged a dry tunnel")
    _box(Vector3.ONE,Vector3(0.,0.,3.),v,t)
    check(is_equal_approx(_area(VIEW.SECTION.section(v,t,Vector4(0,1,0,0))),4.),"separated regions joined")
    check(VIEW.SECTION.section(v,t,Vector4(0,1,0,4)).is_empty(),"surface outside vessel")

func framing(view:VIEW,id:String)->void:
    var start:=view.center
    var seen:=0
    for key in view.components:
        var fitted:Dictionary=view.components[key]
        if not fitted.tag in ["generator1","battery","hydraulic1"] and not fitted.has("chamber"):continue
        view.select(fitted.owner,key)
        if not seen:check(view.focus_selection(),id+" cannot focus "+fitted.tag)
        check(view.focused and view.zoom<1.,id+" no detailed framing "+fitted.tag)
        var count:=0
        for item in view.surfaces:
            if not item.chosen:continue
            var node:MeshInstance3D=item.node
            if not node.is_visible_in_tree():continue
            count+=1
            var box:AABB=node.global_transform*node.get_aabb()
            for i in 8:
                var pixel:=view.cam.unproject_position(box.get_endpoint(i))
                check(Rect2(Vector2.ZERO,Vector2(view.stage.size)).has_point(pixel),
                    id+" inspection detail clipped "+fitted.tag)
        check(count>0,id+" no highlighted surfaces "+fitted.tag)
        seen+=1
    check(seen>=2,id+" missing equipment or chambers")
    view.select(-1)
    check(not view.focused and is_equal_approx(view.zoom,1.) and view.center.is_equal_approx(start),id+" lost datum")

func check_cells(view:VIEW,id:String,packet:Dictionary)->void:
    var slots:Dictionary={}
    for key in view.components:
        var part:Dictionary=view.components[key]
        if part.has("chamber"):slots[part.chamber]=key
    var row:Dictionary=packet.state.tanks[2]
    check(slots.size()==row.chambers.size(),id+" vessel selector count")
    var biggest:=-1
    for index in slots:
        var part:Dictionary=view.components[slots[index]]
        view.select(part.owner,slots[index])
        var focused:=0
        for item in view.surfaces:
            if item.chamber<0:continue
            var chosen:bool=item.shade.get_shader_parameter("installed_selected")
            check(chosen==(item.chamber==index),id+" adjacent cell selected")
            if chosen:focused+=1
        check(focused==1,id+" selection misses or duplicates a physical vessel")
        if biggest<0 or row.chambers[index].litres>row.chambers[biggest].litres:biggest=index
    if biggest<0:return
    # Open the same inspection at a useful working fill even when this
    # circuit is dry at half total fuel, for example on an A340.
    var working:=stand(id,.8 if row.fill<.1 else .5)
    view.refresh(working,VIEW.group_data(working,working.get("members",[])),PackedFloat32Array())
    var target:Dictionary=view.components[slots[biggest]]
    view.select(target.owner,slots[biggest])
    view.show_section(true)
    var exposed:=0
    var sensors:=0
    for item in view.surfaces:
        if item.chamber>=0:
            var plane:Vector4=item.shade.get_shader_parameter("service_cut")
            check((plane!=Vector4.ZERO)==(item.chamber==biggest),id+" cut crossed the adjacent shell")
        if item.probe==biggest and item.chosen:sensors+=1
    for cap in view.cut_faces:
        if cap.name=="Free surface":
            exposed+=1
            var face:PackedVector3Array=cap.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
            check(_area(face)>1.e-6,id+" empty fuel surface")
            var wet:Array=working.state.tanks[2].chambers[biggest].surface
            var ref:=VIEW.SECTION.rest_transform(cap.get_parent())
            for vertex in face:
                var p:Vector3=ref*vertex
                var error:=p.x*float(wet[0])+p.y*float(wet[1])+(p.z-ref.origin.z)*float(wet[2])+float(wet[3])
                check(absf(error)<.00005,id+" section and outlet disagree")
    check(sensors>0,id+" pickup missing in section")
    if working.state.tanks[2].chambers[biggest].has("surface"):
        check(exposed==1,id+" expected one physical free surface")
    view.show_section(false)
    check(view.cut_faces.is_empty(),id+" cut persisted")
    if not capture or not details:return
    var bounds:=AABB()
    var any:=false
    for item in view.surfaces:
        if item.chamber<0 or item.part>=3:continue
        var extent:AABB=item.node.global_transform*item.node.get_aabb()
        bounds=bounds.merge(extent) if any else extent
        any=true
    view.center=bounds.get_center()
    view.zoom=clampf(bounds.size.length()*.82/view.length_,.07,.83)
    view.select(target.owner,view.tank_sections[Vector2i(target.owner,2)])
    for pose in [[-1.18,.43,"cells"],[-1.57,.04,"profile"],[-1.26,-.6,"underside"]]:
        view.yaw=pose[0]
        view.elev=pose[1]
        view._position()
        await capture_view(view,id,pose[2])
    view.select(target.owner,slots[biggest])
    view.yaw=-.97
    view.elev=.36
    check(view.focus_selection(),id+" selected vessel close-up")
    await capture_view(view,id,"cell")
    view.show_section(true)
    await capture_view(view,id,"cutaway")
    view.show_section(false)
    for shot in ["generator","transfer","hydraulic","battery"]:
        for key in view.components:
            var entry:Dictionary=view.components[key]
            if not entry.tag.begins_with(shot):continue
            view.select(entry.owner,key)
            await capture_view(view,id,shot)
            break
    view.reset_view()

func inspect_airframe(id:String)->void:
    var packet:=stand(id,.5)
    if not packet.get("ok",false):
        check(false,id+" stand failed "+str(packet.get("error","")))
        return
    var view:=VIEW.new()
    root.add_child(view)
    view.size=Vector2(1200,720)
    var parts:=VIEW.group_data(packet,packet.get("members",[]))
    view.open(packet,parts,PackedFloat32Array(),-1)
    if view.mesh.asset==null:
        check(false,id+" missing exterior")
        view.free()
        return
    view.yaw=-1.05
    view.elev=.38
    view._position()
    framing(view,id)
    for motor in packet.state.engines:
        check(motor.has("meter") and motor.controlLink==1. and motor.feedLink==1. and motor.lineLossKgS==0.,
            id+" engine connections missing or leaking on stand")
    var mass:=0.
    var capacity:=0.
    for i in 3:
        var tank:Dictionary=packet.state.tanks[i]
        var exists:bool=tank.capacityKg>0.
        mass+=tank.kg
        capacity+=tank.capacityKg
        check(exists!=view.mesh.tank_coats[i].is_empty(),id+" tank materials "+str(i))
        var owners:=[]
        for key in view.tank_sections:
            if key.y==i:owners.append(key.x)
        check(exists!=owners.is_empty(),id+" tank sections "+str(i))
        if not exists or owners.is_empty():continue
        if i<2:
            var retained:=0.
            var litres:=0.
            for port in tank.get("intakeCells",[]):
                check(port.cell>=0 and port.cell<int(tank.wingCells),id+" receiver missing")
                check(port.riserKg<=port.kg+.001 and port.riserKg<=port.riserCapacityKg+.00001,
                    id+" riser volume counted twice")
                check(port.wet>=0. and port.wet<=1. and port.dryS>=0.,id+" suction screen")
                if id=="Lightning-F6":
                    check(port.has("upperWet") and port.has("lowerWet") and
                        is_equal_approx(float(port.wet),maxf(float(port.upperWet),float(port.lowerWet))),
                        id+" opposed impellers")
                retained+=float(port.kg)
                litres+=float(port.litres)
            if id=="B737-800":
                check(tank.intakeCells.size()==2 and tank.intakeCells[0].cell!=tank.intakeCells[1].cell,
                    id+" separate forward and aft pumps")
            if id=="Lightning-F6":
                check(tank.has("packValve") and tank.has("packLow") and tank.has("flapKg")
                    and tank.feedTankKg<=tank.kg+.001,id+" pack and flap transfer")
            check(litres>0. and absf(litres-float(tank.get("collectorLitres",0.)))<.01,
                id+" wing collector volume")
            check(absf(retained-float(tank.collector))<.01 and retained<=tank.kg+.01,
                id+" wing collector inventory")
            check(tank.has("panelFills") and not tank.panelFills.is_empty(),id+" rib inventory not sent")
        else:
            var line:=float(tank.get("supplyLineKg",-1.))
            var reserve:Dictionary=tank.get("fuelAccumulator",{})
            var stored:=float(reserve.get("kg",0.))
            check(line>=0. and absf(stored+line-float(tank.collector))<.002,id+" hidden feed mass")
            check((id=="MiG-29A")!=reserve.is_empty(),id+" wrong accumulator layout")
            if not reserve.is_empty():
                check(reserve.host=="3" and reserve.vesselL==40. and reserve.pressureKPa>=0.,id+" accumulator station")
            var group_mass:=float(tank.get("rootKg",0.))
            for group in tank.get("bodyGroups",[]):
                group_mass+=float(group.kg)
                var held:=float(group.pipeKg)+(stored if group.id==reserve.get("host","") else 0.)
                check(absf(float(group.mobileKg)+held-float(group.kg))<.001,id+" charge in two places")
            check(absf(group_mass-float(tank.kg))<.01,id+" manifold sum")
        var accounted:=float(tank.get("rootKg",0.))
        for volume in tank.get("chambers",[]):
            accounted+=float(volume.kg)
            check(absf(float(volume.litres)*float(volume.fill)*.79-float(volume.kg))<.1,
                id+" wet volume and stored mass differ "+str(volume.id))
        if tank.has("chambers"):check(absf(accounted-tank.kg)<.02,id+" chamber sum")
        var owner:int=owners[0]
        view.select(owner,view.tank_sections[Vector2i(owner,i)])
        for item in view.surfaces:
            if item.tank!=i:continue
            var color:Color=item.shade.get_shader_parameter("status_tint")
            check(color.a>.8 and item.shade.render_priority==1,id+" missing linked bay on "+str(item.part))
            var actual:float=tank.get("rootFill",tank.fill)
            var plane:Vector4=item.shade.get_shader_parameter("fuel_plane")
            var joined:bool=item.part<3 and tank.has("bodySurface")
            if item.chamber<=-2:
                actual=tank.panelFill
                var slot:=-2-int(item.chamber)
                if tank.has("panelFills"):actual=tank.panelFills[slot]
                joined=tank.has("panelLevels") and actual>0. and actual<1. and VIEW.RIG.vec(tank.panelDown).length_squared()>.5
                if joined:
                    check(slot<tank.panelLevels.size(),id+" no liquid level for rib")
                    check(is_equal_approx(plane.w,float(tank.panelLevels[slot])),id+" wing liquid level")
            if item.chamber>=0:
                check(tank.get("chambers",[]).size()>item.chamber,id+" missing chamber")
                var chamber:Dictionary=tank.chambers[item.chamber]
                actual=chamber.get("mobileFill",chamber.fill)
                check(int(chamber.part)==item.part and chamber.litres>0.,id+" wrong chamber volume or carrier")
                joined=chamber.has("surface")
                if joined:check(is_equal_approx(plane.w,float(chamber.surface[3])),id+" surface mismatch")
            check(is_equal_approx(item.shade.get_shader_parameter("fuel_fraction"),actual),id+" stale fill")
            check((plane!=Vector4.ZERO)==joined,id+" wrong surface for carrier "+str(item.part))
        if capture and i==0:await capture_view(view,id,"wing")
    check(absf(capacity-REG.profiles[id].fuel_capacity_kg)<.003,id+" usable capacity")
    check(absf(mass-packet.state.fuel)<.025,id+" tank total")
    view.mesh.inspect(5)
    for i in 3:
        for entry in view.mesh.tank_coats[i]:
            var reading:Dictionary=packet.state.tanks[i]
            var value:float=reading.get("rootFill",reading.fill)
            if entry[2]>=0:
                var volume:Dictionary=reading.chambers[entry[2]]
                value=volume.get("mobileFill",volume.fill)
            if entry[2]<=-2:
                value=reading.panelFills[-2-int(entry[2])] if reading.has("panelFills") else reading.panelFill
            check(is_equal_approx(entry[0].get_shader_parameter("fuel_fraction"),value),id+" in-flight section")
    # Display the same airframe before and after loading an older snapshot.
    var legacy:=packet.duplicate(true)
    for row in legacy.state.tanks:
        row.erase("fill")
        row.erase("bodySurface")
        row.erase("chambers")
        row.erase("rootFill")
        row.erase("panelFill")
        row.erase("panelFills")
        row.erase("panelDown")
        row.erase("panelLevels")
        row.erase("capacityKg")
    for sample in [legacy,packet]:
        view.refresh(sample,parts,PackedFloat32Array())
        for item in view.surfaces:
            if item.tank<0:continue
            var current:Dictionary=sample.state.tanks[item.tank]
            var expected:float=current.get("rootFill",current.get("fill",-1.))
            if item.chamber>=0 and current.has("chambers"):
                var chamber:Dictionary=current.chambers[item.chamber]
                expected=chamber.get("mobileFill",chamber.fill)
            if item.chamber<=-2:
                expected=current.panelFills[-2-int(item.chamber)] if current.has("panelFills") else current.get("panelFill",-1.)
            check(is_equal_approx(item.shade.get_shader_parameter("fuel_fraction"),expected),id+" seek")
        if capture:
            var tag:="live" if sample.state.tanks[2].has("fill") else "legacy"
            await capture_view(view,id,tag)
    await check_cells(view,id,packet)
    view.select(-1)
    for item in view.surfaces:
        check(item.shade.render_priority==0,id+" stale section selection")
    print(id,"  ",view.tank_sections.size()," carrier/circuit pairs  ",mass," / ",capacity," kg")
    view.free()

func run()->void:
    section_geometry()
    var ids:=Array(OS.get_cmdline_user_args())
    capture=ids.has("--capture")
    ids.erase("--capture")
    details=ids.has("--detail")
    ids.erase("--detail")
    if capture:DirAccess.make_dir_recursive_absolute(folder)
    var all_models:=ids.is_empty()
    for file in DirAccess.get_files_at("res://components/known/aircraft"):
        if not file.ends_with(".json"):continue
        names(file.get_basename(),REG.profiles[file.get_basename()])
        if all_models:ids.append(file.get_basename())
    check(not ids.is_empty(),"empty aircraft inventory")
    for id in ids:await inspect_airframe(id)
    runtime.close()
    quit(1 if failed else 0)
