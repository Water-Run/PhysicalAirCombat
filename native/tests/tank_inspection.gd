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
        var owner:int=owners[0]
        view.select(owner,view.tank_sections[Vector2i(owner,i)])
        for item in view.surfaces:
            if item.tank!=i:continue
            var color:Color=item.shade.get_shader_parameter("status_tint")
            check(color.a>.8 and item.shade.render_priority==1,id+" missing linked bay on "+str(item.part))
            check(is_equal_approx(item.shade.get_shader_parameter("fuel_fraction"),tank.fill),id+" stale fill")
            var plane:Vector4=item.shade.get_shader_parameter("fuel_plane")
            var joined:bool=item.part<3 and tank.has("bodySurface")
            check((plane!=Vector4.ZERO)==joined,id+" wrong surface for carrier "+str(item.part))
        if capture and i==0:await capture_view(view,id,"wing")
    check(absf(capacity-REG.profiles[id].fuel_capacity_kg)<.003,id+" usable capacity")
    check(absf(mass-packet.state.fuel)<.025,id+" tank total")
    view.mesh.inspect(5)
    for i in 3:
        for entry in view.mesh.tank_coats[i]:
            check(is_equal_approx(entry[0].get_shader_parameter("fuel_fraction"),packet.state.tanks[i].fill),id+" in-flight section")
    # Display the same airframe before and after loading an older snapshot.
    var legacy:=packet.duplicate(true)
    for row in legacy.state.tanks:
        row.erase("fill")
        row.erase("bodySurface")
        row.erase("capacityKg")
    for sample in [legacy,packet]:
        view.refresh(sample,parts,PackedFloat32Array())
        for item in view.surfaces:
            if item.tank<0:continue
            var expected:float=sample.state.tanks[item.tank].get("fill",-1.)
            check(is_equal_approx(item.shade.get_shader_parameter("fuel_fraction"),expected),id+" seek")
        if capture:
            var tag:="live" if sample.state.tanks[2].has("fill") else "legacy"
            await capture_view(view,id,tag)
    view.select(-1)
    for item in view.surfaces:
        check(item.shade.render_priority==0,id+" stale section selection")
    print(id,"  ",view.tank_sections.size()," carrier/circuit pairs  ",mass," / ",capacity," kg")
    view.free()

func run()->void:
    var ids:=Array(OS.get_cmdline_user_args())
    capture=ids.has("--capture")
    ids.erase("--capture")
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
