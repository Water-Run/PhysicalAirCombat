# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Fixed-state pilot-view test. The exterior stays in the scene. Compare
## actual heated outlets against a tracer on the same exhaust geometry.
## A separate synthetic film input isolates window registration on the rig.
const VIEW=preload("res://bay.gd")
const REAR=preload("res://mirrors.gd")
const OBSERVER=preload("res://observer.gd")
var stage:=VIEW.new()
var sim:RefCounted
var folder:String
var path:=ProjectSettings.globalize_path("res://../data")
var model:String
var packet:Dictionary
var mirrors:REAR
var logbook:FileAccess
var failed:=false
var wet_scan:=false
var proof:=false
var crew_check:=false
var wide:=false

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if DisplayServer.get_name()=="headless" or args.is_empty() or args[0] in [".",".."] or not args[0].is_valid_filename():
        quit(2)
        return
    folder=ProjectSettings.globalize_path("res://../build/pictures/sight/")+args[0]+"/"
    args.remove_at(0)
    wet_scan=args.has("--rain")
    proof=args.has("--check")
    crew_check=args.has("--crew")
    wide=args.has("--wide")
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(3);return
    logbook=FileAccess.open(folder+"poses.jsonl",FileAccess.WRITE)
    sim=ClassDB.instantiate("FlightRuntime")
    if logbook==null or sim==null or not sim.open(path):quit(4);return
    root.add_child(stage)
    call_deferred("run",args)

func obtain(request:Dictionary)->bool:
    packet=JSON.parse_string(sim.exchange(JSON.stringify(request)))
    if not packet.get("ok",false) or packet.own.id!=model:
        push_error(model+" invalid application state")
        failed=true
        return false
    return true

func paint(yaw:float,pitch:float,height:float,angle:float,film:float)->void:
    var rig:=stage.rig
    var state:Dictionary=packet.state.duplicate()
    state.windscreen={"water":film,"ice":0.,"rate":.209,"travel":.417,"lateral":.038}
    rig.inside(true)
    rig.pose(packet.own,state.time,state)
    var cam:=stage.camera
    cam.azimuth=yaw
    cam.elevation=pitch
    cam.fov_target=angle
    cam.head_offset=Vector3(0,height,0)
    cam.place(stage.geo,rig,state,packet.own,0.,true)
    cam.force_update_transform()
    mirrors.sync(cam,.04)
    stage.repaint()

func snap(name:String)->Image:
    for i in 4:await RenderingServer.frame_post_draw
    var image:=stage.get_texture().get_image()
    if image==null or image.save_png(folder+model+"-"+name+".png")!=OK:
        push_error("capture "+model)
        failed=true
        return null
    var c:=stage.camera
    logbook.store_line(JSON.stringify({"model":model,"name":name,"tick":packet.tick,
        "eye":[c.position.x,c.position.y,c.position.z],"yaw":c.azimuth,"seat_yaw":c.crew_yaw,"pitch":c.elevation,
        "fov":c.fov,"canopy":packet.own.canopy,"rpm":packet.own.motors[0][0],"film":stage.rig.flight_deck.glazed,
        "panes":stage.rig.flight_deck.glazing.size()}))
    logbook.flush()
    return image

func frame_checks()->void:
    var rig:=stage.rig
    mirrors=REAR.new()
    rig.flight_deck.add_child(mirrors)
    mirrors.open(model)
    stage.camera.switch(0)
    var initial:={"aircraft":model,"weather":0,"sandbox":1,"scenario":0,"testSpeed":199.,
        "testPower":1.,"testHeight":1800.,"testPitch":1.,"fuel":.75,"loadout":3,
        "assistLevel":0,"physicsHz":540,"seed":1705}
    if not obtain({"op":"start","config":initial}):return
    for j in 12:
        if not obtain({"op":"frame","steps":24,"axes":{"throttle":1.}}):return
    rig.load_field(sim.skin_field(0))
    if crew_check:
        var observer:=OBSERVER.new()
        var chair:=stage.camera
        var headings:Array=rig.flight_deck.get_meta("crew_yaw_deg",[])
        for seat in observer.seats(packet):
            if seat.index==0:continue
            chair.crew_offset=seat.eye-rig.eye
            chair.crew_yaw=deg_to_rad(float(headings[seat.index])) if seat.index<headings.size() else 0.
            for direction in [-1.,0.,1.]:
                paint(2.599*direction,-.155,.117,86.,0.)
                await snap("crew-"+str(seat.index+1)+"-"+str(int(direction)))
        chair.crew_offset=Vector3.ZERO
        observer.carrier.free()
    paint(0.,-.18,.0,65.,0.)
    await snap("front")
    for side in [-1,1]:
        var key:="left" if side>0 else "right"
        paint(2.599*side,-.075,.117,118. if wide else 86.,0.)
        var lit:=await snap(key+"-high")
        for n in rig.nozzles:
            n.node.set_instance_shader_parameter("hot",Vector4(11.,.02,11.,0.))
        for jet in rig.emitters:jet.node.hide()
        stage.repaint()
        var dye:=await snap(key+"-probe")
        if lit==null or dye==null:return
        # This only counts pixels affected by the rear hardware. The
        # stored frames allow a separate check of normal external views.
        var affected:=0
        for y in range(0,lit.get_height(),3):
            for x in range(0,lit.get_width(),3):
                var a:=lit.get_pixel(x,y)
                var b:=dye.get_pixel(x,y)
                if absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)>.19:affected+=1
        print(model," ",key," sampled outlet pixels ",affected," windows ",rig.flight_deck.glazing.size())
        if proof and affected>3:
            push_error(model+" exposed exhaust in cockpit")
            failed=true
        paint(2.599*side,-.075,.0,68.,0.)
        await snap(key+"-normal")
        if wet_scan:
            for a in [.523,1.38]:
                var label:="sill" if a<1. else "side"
                paint(a*side,.016,.014,71.,0.)
                await snap(key+"-"+label+"-dry")
                paint(a*side,.016,.014,71.,.016)
                await snap(key+"-"+label+"-wet")
    mirrors.queue_free()

func run(args:PackedStringArray)->void:
    var fleet:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    stage.resize_for(Vector2(1240,775))
    stage.choose_backdrop(2)
    var lamp:=OmniLight3D.new()
    lamp.light_cull_mask=4
    lamp.omni_range=2.
    lamp.light_energy=.17
    lamp.light_color=Color("fff8ec")
    stage.add_child(lamp)
    var ids:=PackedStringArray()
    for id in args:
        if not id.begins_with("--"):ids.append(id)
    if ids.is_empty():
        for id in fleet:
            if ResourceLoader.exists("res://generated/"+id+".pit.scn"):ids.append(id)
    for id in ids:
        model=id
        if not stage.inspect(sim,{"fuel":.75,"loadout":3},id,1,fleet[id],"guide"):quit(5);return
        lamp.position=stage.rig.eye+Vector3(.11,-.086,-.07)
        stage.studio.environment.tonemap_exposure=.755
        await frame_checks()
        await process_frame
    logbook.close()
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
