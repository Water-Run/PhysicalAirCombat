# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Compare blade registration across the two copies of the glass using
## live, recorded, and reverse-ordered poses from the production runtime.
const BAY=preload("res://bay.gd")
var bay:=BAY.new()
var api:RefCounted
var failed:=false
var model:String
var samples:=0
var path:=ProjectSettings.globalize_path("res://../data")
var folder:String
var render:=false

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    render=DisplayServer.get_name()!="headless"
    if render:
        if args.is_empty() or args[0] in [".",".."] or not args[0].is_valid_filename():quit(2);return
        folder=ProjectSettings.globalize_path("res://../build/pictures/wipers/")+args[0]+"/"
        args.remove_at(0)
        if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(3);return
    root.add_child(bay)
    api=ClassDB.instantiate("FlightRuntime")
    if api==null or not api.open(path):quit(4);return
    call_deferred("run",PackedStringArray(["B-52H","B737-800","H-6N"]) if args.is_empty() else args)

func check(ok:bool,message:String)->void:
    if not ok:
        push_error(model+" "+message)
        failed=true

func request(message:Dictionary)->Dictionary:
    var data:Dictionary=JSON.parse_string(api.exchange(JSON.stringify(message)))
    check(data.get("ok",false),data.get("error","invalid response"))
    return data

func sample(f:Dictionary)->Array:
    var rig:=bay.rig
    rig.inside(true)
    rig.pose(f.own,f.state.time,f.state)
    var phase:float=f.state.windscreen.get("phase",0.)
    check(absf(.5-.5*cos(TAU*phase)-float(f.own.wipe))<.00002,"incorrect motor phase")
    var record:=[]
    var pairs:=0
    for motion in rig.actuators:
        if motion.label!="windshield wiper":continue
        var blade:Node3D=motion.node
        var side:int=blade.get_meta("side")
        var angle:float=float(blade.get_meta("motion").swing)*f.own.wipe
        var relat:Basis=motion.base.basis.inverse()*blade.basis
        check(relat.is_equal_approx(Basis(Vector3.BACK,angle)),"wrong outer blade angle")
        for inner in rig.flight_deck.sweeps:
            if int(inner.side)!=side:continue
            var pos:Transform3D=inner.node.global_transform
            check((pos.origin-blade.global_position).length()<.0001,"inner pivot offset")
            check(pos.basis.is_equal_approx(blade.global_basis),"eye/exterior disagreement")
            pairs+=1
            record.append(blade.transform)
    check(pairs==2,"missing wiper pair")
    samples+=1
    return record

func capture(name:String,f:Dictionary)->void:
    if not render:return
    var c:=bay.camera
    c.azimuth=.0
    c.elevation=-.016
    c.fov_target=56.
    c.head_offset=Vector3.ZERO
    c.place(bay.geo,bay.rig,f.state,f.own,0.,true)
    c.force_update_transform()
    bay.repaint()
    for _n in 4:await RenderingServer.frame_post_draw
    var image:=bay.get_texture().get_image()
    check(image!=null and image.save_png(folder+model+"-"+name+".png")==OK,"wiper shot")

func run(ids:PackedStringArray)->void:
    var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    bay.resize_for(Vector2(1360,850))
    bay.choose_backdrop(2)
    for id in ids:
        model=id
        var config:={"aircraft":id,"weather":3,"sandbox":1,"testHeight":450.,"testSpeed":170.,
            "testPitch":1.,"loadout":3,"physicsHz":540,"seed":3159,"fuel":.75}
        if not bay.inspect(api,config,id,1,data[id],"guide"):quit(5);return
        if bay.rig.flight_deck==null:preload("res://tests/glazing.gd").seat(bay.rig,id)
        bay.camera.switch(0)
        bay.studio.environment.tonemap_exposure=.67
        var result:=[]
        var history:=[]
        var peak:=0.
        for speed in 3:
            var start:=request({"op":"start","config":config})
            check(start.state.windscreen.wipers==0,"initial control")
            bay.rig.load_field(api.skin_field(0))
            var f:=request({"op":"frame","steps":81,"buttons":[["wipers",speed]]})
            result.append(f.own.wipe)
            check(int(f.state.windscreen.wipers)==speed,"switch")
            history.append([f,sample(f)])
            await capture("setting-"+str(speed),f)
            for i in 31:
                f=request({"op":"frame","steps":15})
                peak=maxf(peak,f.state.windscreen.get("water",0.))
                history.append([f,sample(f)])
                if i==9 or i==25:await capture("speed-"+str(speed)+"-"+str(i),f)
            var parked:=request({"op":"frame","steps":900,"buttons":[["wipers",0]]})
            check(parked.own.wipe==0.,"failed to park")
            history.append([parked,sample(parked)])
        check(result[0]==.0 and result[1]>result[0] and result[2]>result[1],"speed response")
        check(peak>.00001,"dry test weather")
        for i in range(history.size()-1,-1,-1):
            check(sample(history[i][0])==history[i][1],"different blade on backward seek")
        print(model," 81 steps ",result," peak retained kg/m2 ",peak," live / reverse ",history.size())
    print("Wiper poses ",samples)
    bay.free()
    api.close()
    await process_frame
    quit(1 if failed else 0)
