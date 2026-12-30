# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/flight_stills.gd"
## Reproduce both fictional tests after baking the current fleet.
## $list=(Resolve-Path tools/photos/airframe_motion.json).Path
## godot --path native --audio-driver Dummy -s res://tests/airframe_motion.gd -- $list bounce cinema 1920 3 22
## godot --path native --audio-driver Dummy -s res://tests/airframe_motion.gd -- $list lift cinema 1920 3 22
## python -B tools/check_airframe_motion.py build/captures/cinema build/motion
## A continuous take from the ordinary flight scene. All poses, weather
## and instruments come from a FlightRuntime frame. No repositioning of
## the aircraft or animation of its components is performed here.
const BODY=preload("res://rig.gd")
var runway_basis:=Basis.IDENTITY
var logs:FileAccess
var saved:=0
var contacts:=0
var airborne:=true

func point(v:Vector3)->Array:
    return [v.x,v.y,v.z]

func lens(row:Array,f:Dictionary)->void:
    _camera(row,f)
    if config.get("runway_camera",false):
        # Follow horizontal travel along the runway. AGL cancels only in
        # the camera position. The aircraft remains in its original frame.
        var zero:=scene.ownship.global_position-Vector3.UP*float(f.state.agl)
        var from:=Vector3(row[0],row[1],row[2])
        var to:=Vector3(row[3],row[4],row[5])
        var mount:=Transform3D(runway_basis,zero)
        var local:=Transform3D(Basis.looking_at(to-from,Vector3.UP),from)
        scene.follow_transform=scene.ownship.global_transform.affine_inverse()*mount*local

func record(f:Dictionary,axes:Dictionary)->Dictionary:
    var p:Dictionary=f.own
    var s:Dictionary=f.state
    var force:Array=s.gearLoad
    var main:=float(force[1])+float(force[2])
    var nose:=float(force[0])
    if main>0. and airborne:contacts+=1
    airborne=main<=0.
    var float_now:=main<=0. and nose<=0.
    var phase:="空中"
    if config.runway_camera:
        if contacts==0:phase="接近跑道"
        elif main>0.:phase="主轮第 %d 次接地"%contacts
        elif nose>0.:phase="前轮接地"
        else:phase="离地回弹"
    else:
        var control:=float(axes.get("pitch",0.))
        phase="拉起输入" if control>.01 else "推杆输入" if control<-.01 else "纵杆中立"
    var left:Array=p.rails[0]
    var right:Array=p.rails[1]
    # The final two stations per wing are LE/TE translations in 0.1 mm.
    # Average at the tip to avoid interpreting local twist as heave.
    var dl:=.05*(float(left[61])+float(left[64]))
    var dr:=.05*(float(right[61])+float(right[64]))
    var readings:=[["真空速","%.1f m/s"%s.tas],["俯仰","%+.1f°"%p.angles[1]],
        ["法向载荷","%+.2f g"%s.nz,"load"]]
    if config.runway_camera:
        readings[0]=["垂直速度","%+.2f m/s"%s.climb]
        readings.append(["前轮轮载","%.0f kN"%(nose*.001),"load"])
        readings.append(["两侧主轮合力","%.0f kN"%(main*.001),"load"])
    else:
        readings.append(["右平尾转角","%+.1f°"%rad_to_deg(float(p.servos[1][3]))])
        readings.append(["右翼尖位移","%+.0f mm"%dr])
    return {"title":str(config.get("title",p.id)),"phase":phase,"time":float(f.tick)/f.hz,"readings":readings,
        "tick":f.tick,"hz":f.hz,"axes":axes,"tas_mps":s.tas,"agl_m":s.agl,"nz":s.nz,
        "climb_mps":s.get("climb",p.velocity[1]),"velocity":p.velocity,"angles_deg":p.angles,
        "alpha_deg":s.alpha,"position":p.position,"load_n":force,"compression_m":p.compression,
        "main_n":main,"any_wheel":not float_now,"main_contacts":contacts,"wow":s.get("wow",false),
        "tip_mm":[dl,dr],"outer_rail_0_1mm":[left.slice(60),right.slice(60)],
        "servos":p.servos,"surfaces":p.surfaces,"gear":p.gear,"end":p.end,
        "livery":int(p.get("livery",0)),"aircraft":p.id,"mass_kg":s.mass}

func save(f:Dictionary,meta:Dictionary,idx:int)->void:
    var row:Array=config.cameras[idx]
    lens(row,f)
    var settle:=desired_frames if saved==0 or config.cameras.size()>1 else int(config.get("settle",2))
    for j in settle:
        scene.present_camera(f,0.)
        scene.landscape(0.,float(f.tick)/float(f.hz),f.state.environmentTime)
        await RenderingServer.frame_post_draw
    var file:="%05d-%02d.png"%[int(f.tick),idx]
    var im:=view.get_texture().get_image()
    if im==null or im.is_empty() or im.save_png(folder+file)!=OK:
        push_error("Failed to read rendered frame "+file)
        quit(4)
        return
    meta.file=file
    meta.camera=row
    meta.camera_position=point(scene.camera.global_position)
    meta.camera_fov_deg=scene.camera.fov
    meta.camera_relative=point(scene.follow_transform.origin)
    meta.width=im.get_width()
    meta.height=im.get_height()
    output.store_line(JSON.stringify(meta))
    output.flush()

func _run()->void:
    var cfg:Dictionary=config.start.duplicate(true)
    for k in ["physicsHz","runway","weather","weatherSeed","loadout","livery","scenario","sandbox","assistLevel","seed","day"]:
        if cfg.has(k):cfg[k]=int(cfg[k])
    if config.has("field"):
        var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(data+"/airfields.json"))
        cfg.runway=-1
        for i in fields.size():
            if fields[i].id==config.field and fields[i].end==config.end:
                cfg.runway=i
                break
        if cfg.runway<0:
            push_error("Runway is unavailable")
            quit(5)
            return
    if config.has("frames"):
        config.ticks=[]
        for i in int(config.frames):config.ticks.append(i*int(config.frame_step))
    var f:=_request({"op":"start","config":cfg})
    if f.is_empty():return
    var prefs:={"quality":quality,"taa":false,"volume":0.,"view":1,"head_motion":false}
    if not scene.open(data,f,cfg,prefs):
        push_error("Missing world")
        quit(3)
        return
    scene.switch(1)
    scene.air.adaptive=false
    scene.inspect_mode=0
    runway_basis=BODY.orientation([0.,0.,float(f.own.angles[2])])
    var events:Array=config.inputs
    var times:Array=config.ticks
    var i:=0
    var at:=0
    var t0:=Time.get_ticks_msec()
    logs=FileAccess.open(folder+"state.jsonl",FileAccess.WRITE)
    var applied:Dictionary={}
    _camera(config.cameras[0])
    while i<times.size():
        var tick:=int(f.tick)
        while at+1<events.size() and int(events[at+1][0])<=tick:at+=1
        var axes:Dictionary=events[at][1]
        var meta:=record(f,applied)
        logs.store_line(JSON.stringify(meta))
        if int(f.own.end)!=0 or int(f.own.get("livery",0))!=int(cfg.get("livery",0)):
            push_error("Playback ended or livery changed at "+str(tick))
            quit(4)
            return
        if tick==int(times[i]):
            f.recorded_fields={int(f.slot):sim.skin_field(int(f.slot))}
            scene.present(f,0. if i==0 else float(tick-int(times[i-1]))/float(f.hz),"",false,0.)
            lens(config.cameras[0],f)
            for j in config.cameras.size():await save(f,meta.duplicate(true),j)
            i+=1
            saved+=1
            if i==1 or i%10==0:
                print("Recorded ",i,"/",times.size()," at ",tick," nz ",meta.nz," wing ",meta.tip_mm,
                    " main ",meta.main_n," elapsed ",(Time.get_ticks_msec()-t0)*.001)
            if i==times.size():break
        var steps:=mini(int(config.get("stride",9)),int(times[i])-tick)
        if at+1<events.size():steps=mini(steps,int(events[at+1][0])-tick)
        if steps<=0:
            push_error("Non-increasing capture list")
            quit(3)
            return
        applied=axes
        f=_request({"op":"frame","steps":steps,"axes":applied})
        if f.is_empty():return
    logs.close()
    output.close()
    scene.close()
    sim.close()
    print("Finished ",saved," samples, ",contacts," main contact intervals")
    await process_frame
    quit(0)
