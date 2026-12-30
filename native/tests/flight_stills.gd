# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Capture the ordinary flight scene. Only player inputs, simulation stepping
## and the replay camera are controlled here. No replacement lights or props.
const FLIGHT=preload("res://flight_scene.gd")
var sim:RefCounted
var scene:=FLIGHT.new()
var view:=SubViewport.new()
var folder:String
var data:=ProjectSettings.globalize_path("res://../data")
var config:Dictionary
var output:FileAccess
var airborne_angle:=0.
var released:=false
var release_step:=-1
var departing_id:=-1
var departure:=Vector3.ZERO
var width:=1600
var quality:=2
var desired_frames:=12
var markers:Control

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()<3 or not _safe_name(args[1]) or not _safe_name(args[2]):
        push_error("Use -- <shot list> <scene> <series> [width] [quality] [settle frames]")
        quit(2)
        return
    var roll:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
    if not roll.has(args[1]):
        push_error("Scene missing from shot list")
        quit(2)
        return
    config=roll[args[1]]
    if args.size()>3:width=clampi(int(args[3]),640,5120)
    if args.size()>4:quality=clampi(int(args[4]),0,3)
    if args.size()>5:desired_frames=clampi(int(args[5]),4,80)
    folder=ProjectSettings.globalize_path("res://../build/captures/")+args[2]+"/"+args[1]+"/"
    DirAccess.make_dir_recursive_absolute(folder)
    output=FileAccess.open(folder+"shots.jsonl",FileAccess.WRITE)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(data) or output==null:
        quit(3)
        return
    view.size=Vector2i(width,roundi(width*.5625))
    view.own_world_3d=true
    view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    view.msaa_3d=Viewport.MSAA_4X if quality>=2 else Viewport.MSAA_2X
    view.screen_space_aa=Viewport.SCREEN_SPACE_AA_DISABLED
    root.add_child(view)
    view.add_child(scene)
    call_deferred("_run")

func _safe_name(s:String)->bool:
    return RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$").search(s)!=null

func _request(payload:Dictionary)->Dictionary:
    var f:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(payload)))
    if not f.get("ok",false):
        push_error("Scene: "+str(f.get("error","invalid packet")))
        quit(3)
        return {}
    return f

func _camera(row:Array,frame:Dictionary={})->void:
    if config.get("cockpit",false):
        scene.follow_replay=false
        if scene.camera.view!=0:scene.switch(0)
        scene.camera.azimuth=deg_to_rad(float(row[0]))
        scene.camera.elevation=deg_to_rad(float(row[1]))
        scene.camera.fov_target=row[2]
        scene.camera.force_sync=true
        return
    var from:=Vector3(row[0],row[1],row[2])
    var aim:=Vector3(row[3],row[4],row[5])
    var basis:=Basis.looking_at(aim-from,Vector3.UP)
    if row.size()>7:basis=basis*Basis(Vector3.BACK,deg_to_rad(row[7]))
    scene.follow_transform=Transform3D(basis,from)
    if row.size()>8 and not frame.is_empty():
        var target:Dictionary=row[8]
        var focus:Vector3=scene.ownship.global_position
        var pose:Basis=scene.ownship.global_basis
        if target.has("field"):
            # Offsets in the runway's right/up/back axes, relative to
            # the threshold. Use the supplied field, never a proxy strip.
            var runway:=int(config.start.get("runway",0))
            if scene.fields[runway].id!=target.field:
                push_error("Field does not match the active runway")
                quit(8)
                return
            focus=scene.airports[runway].global_position
            pose=scene.airports[runway].global_basis
        if target.has("world"):
            focus=scene.geo.local(target.world)
            pose=Basis.IDENTITY
        if target.has("object"):
            var found:=false
            for obj in frame.objects:
                if int(obj.type)!=int(target.object) or int(obj.owner)!=int(target.get("owner",frame.slot)):continue
                focus=scene.geo.local(obj.position)
                var forward:=Vector3(obj.axis[0],obj.axis[1],obj.axis[2]).normalized()
                pose=Basis.looking_at(forward,Vector3.UP if absf(forward.y)<.999 else Vector3.RIGHT)
                found=true
                break
            if not found:
                push_error("No such store in this frame")
                quit(8)
                return
        if target.has("peer"):
            for peer in frame.peers:
                if int(peer.slot)!=int(target.peer):continue
                focus=scene.geo.local(peer.position)
                pose=scene.aircraft[int(peer.slot)].global_basis
                break
        if target.has("part"):
            var largest:=-1.
            for piece in frame.debris:
                if int(piece.owner)!=int(target.get("peer",frame.slot)) or int(piece.part)!=int(target.part):continue
                if float(piece.mass)<=largest:continue
                largest=float(piece.mass)
                focus=scene.geo.local(piece.position)
                pose=Basis.from_euler(Vector3(piece.angles[0],piece.angles[1],piece.angles[2]))
            if largest<0. and target.get("required",false):
                push_error("No detached part at frame %d"%int(frame.tick))
                quit(8)
                return
        if target.get("level",false):pose=Basis.IDENTITY
        var camera_pose:=Transform3D(pose,focus)*Transform3D(basis,from)
        scene.follow_transform=scene.ownship.global_transform.affine_inverse()*camera_pose
    scene.replay_fov=float(row[6])
    scene.follow_replay=true

func _shot(frame:Dictionary,label:String,camera:Array)->void:
    _camera(camera,frame)
    if markers:
        markers.sync(frame,scene,{"label_view":0,"labels":true,"edges":false,"edge_detail":true,"feedback":false,
            "label_filter":0,"marker_fields":31,"label_objects":true,"own_marker":true,
            "label_distance":90,"naming":2,"only_tracks":false})
    scene.air.prev={}
    for _i in desired_frames:
        # Integrate cloud history at a frozen physics time as in paused replay.
        scene.present_camera(frame,0.)
        if markers:markers.queue_redraw()
        scene.landscape(0.,frame.tick/float(frame.hz),frame.state.environmentTime)
        await RenderingServer.frame_post_draw
    var shot:=view.get_texture().get_image()
    if shot==null or shot.get_size()!=view.size or shot.save_png(folder+label+".png")!=OK:
        push_error("No render for "+label)
        quit(4)
        return
    var metadata:={"label":label,"tick":frame.tick,"hz":frame.hz,"id":frame.own.id,
        "width":width,"quality":quality,"camera":camera,"attitude":frame.own.angles,
        "position":frame.own.position,"speed":frame.state.tas,"mach":frame.state.mach,
        "peers":frame.peers.size(),"objects":frame.objects.size(),"releaseAngle":airborne_angle}
    if config.get("cockpit",false):
        metadata["rain"]=frame.state.atmosphere.rain
        metadata["window"]=frame.state.get("windscreen",{})
        metadata["wiper"]=frame.own.get("wipe",0.)
        metadata["glass"]=scene.ownship.flight_deck.glazing.size()
        metadata["blades"]=scene.ownship.flight_deck.sweeps.size()
    if frame.own.motors.any(func(m):return m.size()>15):
        metadata.shutterSeconds=scene.ownship.shutter_seconds
        metadata.propellers=[]
        for motor in frame.own.motors:
            metadata.propellers.append({"rpm":motor[8],"setting":motor[9],"phase":motor[10],
                "tipRadii":motor[16] if motor.size()>16 else []})
        metadata.servos=frame.own.servos
        metadata.supports=frame.state.gearLoad
    if frame.own.has("flapJets"):
        metadata.flapJets=frame.own.flapJets
        metadata.servos=frame.own.servos
        metadata.supports=frame.state.gearLoad
        metadata.legs=frame.own.legs
        metadata.canopy=frame.own.canopy
        metadata.brake=frame.own.surfaces[5]
        metadata.inlet=frame.own.intake
        metadata.lamp=frame.own.lampAngle
    if released:
        metadata.releaseTick=release_step
        for obj in frame.objects:
            if int(obj.id)!=departing_id:continue
            var axis:=Vector3(obj.axis[0],obj.axis[1],obj.axis[2]).normalized()
            metadata.turnDeg=rad_to_deg(departure.angle_to(axis))
            metadata.age=obj.age
            metadata.storePosition=obj.position
            metadata.storeAxis=obj.axis
            metadata.directionRate=obj.get("directionRate",[])
            var item:Node3D=scene.fx.sources.get(departing_id)
            if is_instance_valid(item) and item.has_meta("plume_vanes"):
                metadata.vanes=item.get_meta("plume_vanes").map(func(node):return node.rotation.y)
                metadata.jetAxis=Array(PackedFloat32Array([item.get_node("Burn").basis.z.x,
                    item.get_node("Burn").basis.z.y,item.get_node("Burn").basis.z.z]))
    metadata.field=scene.fields[int(config.start.get("runway",0))].id
    metadata.lightning=frame.get("lightning",[]).map(func(f):return [int(f.id),f.age])
    metadata.gear=frame.own.gear
    metadata.cameraPosition=scene.geo.geo(scene.camera.global_position)
    metadata.settle=desired_frames
    metadata.hour=scene.air.current_hour
    metadata.wind=frame.state.wind
    metadata.environmentTime=frame.state.environmentTime
    metadata.subjects=[]
    for craft in [frame.own]+frame.peers:
        var stores:Array=[]
        for row in craft.mounts:
            if int(row[0])>1 and int(row[1]) in [0,1]:stores.append(int(row[0]))
        for tank in [craft.centerTank]+craft.wingTanks:
            if int(tank)>1 and not int(tank) in stores:stores.append(int(tank))
        metadata.subjects.append({"id":craft.id,"slot":craft.slot,"stores":stores})
    if not frame.debris.is_empty():
        metadata.debris=frame.debris.map(func(d):return [d.serial,d.owner,d.part,d.get("carrier",0),d.position,d.angles])
    output.store_line(JSON.stringify(metadata))
    output.flush()
    print("Capture ",label," tick ",frame.tick," angle ",airborne_angle," peers ",frame.peers.size(),
        " objects ",frame.objects.size()," mach ",frame.state.mach)

func _run()->void:
    var cfg:Dictionary=config.start.duplicate(true)
    # Godot reads numbers from a JSON shot list as floats. Restore the
    # integer IDs required by the same strict parser used in normal flight.
    for field in ["weather","weatherSeed","day","loadout","scenario","runway","sandbox","physicsHz","seed","assistLevel","centerTank",
                  "testWeapon","testRoundCount","testDirection","players","wearMode","reliability"]:
        if cfg.has(field):cfg[field]=int(cfg[field])
    for field in ["stations","wingTanks"]:
        if cfg.has(field):
            for i in cfg[field].size():cfg[field][i]=int(cfg[field][i])
    var f:=_request({"op":"start","config":cfg})
    if f.is_empty():return
    var prefs:={"quality":quality,"taa":false,"volume":0.,"view":1,"head_motion":false}
    if not scene.open(data,f,cfg,prefs):
        push_error("Scene resources unavailable")
        quit(2)
        return
    scene.switch(1)
    if config.get("markers",false):
        markers=preload("res://awareness.gd").new()
        view.add_child(markers)
        markers.size=view.size
    if config.has("shutterSeconds"):
        scene.ownship.shutter_seconds=clampf(float(config.shutterSeconds),0.,.04)
    scene.air.adaptive=false
    scene.inspect_mode=int(config.get("inspect",0))
    if config.has("survey"):
        # Scenic frames use the free-camera origin. Loading at the player's
        # spawn can leave distant streets outside the resident city pages.
        var location:Array=config.survey
        var ready:=scene.ground.prepare_position(location)
        while ready==0:
            await process_frame
            ready=scene.ground.prepare_position(location)
        if ready<0:
            push_error("Cannot load local scenery for this view")
            quit(9)
            return
        scene.observer.photo=true
        scene.observer.anchor=location.duplicate()
    var list:Array=config.ticks
    var angles:Array=config.cameras
    _camera(angles[0])
    var done:=0
    var count:=0
    var current:Dictionary={}
    var events:Array=config.get("inputs",[])
    var index:=0
    while done<list.size():
        var dt:=0.
        if int(f.tick)<int(list[done]):
            var steps:=mini(int(config.get("stride",8)),int(list[done])-int(f.tick))
            # Capture the first post-release pose before coarse sampling
            # resumes. The sight angle and the trajectory bend are distinct.
            if config.has("release") and not released:steps=1
            var buttons:Array=[]
            while index<events.size() and int(events[index][0])<=int(f.tick):
                current=events[index][1]
                if events[index].size()>2:buttons.append_array(events[index][2])
                index+=1
            if index<events.size():steps=mini(steps,int(events[index][0])-int(f.tick))
            var tick:=int(f.tick)
            f=_request({"op":"frame","steps":steps,"axes":current,"buttons":buttons})
            if f.is_empty():return
            if int(f.tick)<=tick:
                push_error("Simulation stopped")
                quit(5)
                return
            dt=(int(f.tick)-tick)/float(f.hz)
        var fields:={int(f.slot):sim.skin_field(int(f.slot))}
        for peer in f.peers:fields[int(peer.slot)]=sim.skin_field(int(peer.slot))
        f.recorded_fields=fields
        scene.present(f,dt,"",false,0.)
        for e in f.events:
            if not released and e.key=="release" and int(e.actor)==int(f.slot) and e.weapon==config.get("release",-1):
                released=true
                release_step=int(e.tick)
                for obj in f.objects:
                    if int(obj.owner)!=int(f.slot) or int(obj.type)!=int(e.weapon):continue
                    if int(obj.id)<=departing_id:continue
                    departing_id=int(obj.id)
                    departure=Vector3(obj.axis[0],obj.axis[1],obj.axis[2]).normalized()
                for peer in f.peers:
                    if peer.slot!=e.target:continue
                    var direction:=scene.geo.local(peer.position)-scene.ownship.position
                    airborne_angle=rad_to_deg((-scene.ownship.basis.z).angle_to(direction))
        if int(f.tick)==int(list[done]):
            if config.has("release") and (not released or airborne_angle<float(config.get("minAngle",0.))):
                push_error("Required airborne release was not recorded")
                quit(6)
                return
            if f.peers.size()<int(config.get("minPeers",0)):
                push_error("Missing formation")
                quit(7)
                return
            for j in angles.size():
                await _shot(f,"%05d-%02d"%[int(f.tick),j],angles[j])
                count+=1
            done+=1
        else:
            await RenderingServer.frame_post_draw
    output.close()
    scene.close()
    sim.close()
    print("Completed ",count," flight frames")
    await process_frame
    quit(0)
