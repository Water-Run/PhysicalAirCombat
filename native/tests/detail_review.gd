# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## A common lens for detail comparisons. Always work in aircraft metres
## and render the imported production rig. Save the poses with the frames.
const STAGE=preload("res://bay.gd")
const SWEEP=preload("res://tests/gear_sweep.gd")
const TYPES:=["MiG-29A","J-8I","F-CK-1A","J-10A","B737-800","Trident-1E","Tu-154","A340-313"]
var bay:=STAGE.new()
var path:=ProjectSettings.globalize_path("res://../data")
var sim:RefCounted
var folder:String
var book:FileAccess
var model:String
var failed:=false
var stowed:=false
var loaded:=false
var packet:Dictionary
var views:PackedStringArray=[]

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if not args.size() or not args[0].is_valid_filename() or args[0] in [".",".."]:
        quit(2)
        return
    folder=ProjectSettings.globalize_path("res://../build/pictures/detail/")+args[0]+"/"
    if DirAccess.make_dir_recursive_absolute(folder)!=OK:quit(3);return
    book=FileAccess.open(folder+"poses.jsonl",FileAccess.WRITE)
    sim=ClassDB.instantiate("FlightRuntime")
    if book==null or sim==null or not sim.open(path):quit(4);return
    root.add_child(bay)
    bay.size=Vector2i(1360,850)
    var models:Array=[]
    for i in range(1,args.size()):
        if args[i].begins_with("--views="):views=args[i].get_slice("=",1).split(",")
        elif args[i]=="--stowed":stowed=true
        elif args[i]=="--loaded":loaded=true
        else:models.append(args[i])
    call_deferred("run",TYPES if models.is_empty() else models)

func shoot(key:String,focus:Vector3,offset:Vector3,fov:=33.)->void:
    if views.size() and not key in views:return
    var camera:=bay.camera
    var at:=focus+offset
    camera.set_perspective(fov,.012,160.)
    camera.look_at_from_position(at,focus)
    camera.force_update_transform()
    bay.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    bay.repaint()
    for delay in 4:await RenderingServer.frame_post_draw
    var name:=model+"-"+key+".png"
    if bay.get_texture().get_image().save_png(folder+name)!=OK:failed=true
    book.store_line(JSON.stringify({"file":name,"type":model,"camera_m":[at.x,at.y,at.z],
        "aim_m":[focus.x,focus.y,focus.z],"fov":fov,"gear":packet.own.gear,
        "canopy":packet.own.canopy,"tick":packet.tick,"pose":packet.own.get("mechanism",[]),
        "width":bay.size.x,"height":bay.size.y,"exposure":bay.studio.environment.tonemap_exposure}))
    book.flush()

func paint()->void:
    bay.rig.restore_structure()
    bay.rig.load_field(sim.skin_field(0))
    bay.rig.pose(packet.own,float(packet.state.time),packet.state)

func run(models:Array)->void:
    bay.choose_backdrop(2)
    bay.component_lighting()
    bay.studio.environment.tonemap_exposure=.672
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    for id in models:
        model=id
        if not profiles.has(model) or not bay.inspect(sim,{"loadout":0 if loaded else 3,"fuel":.75},model,0,profiles[model],"guide"):
            quit(5);return
        var data:Dictionary=profiles[model]
        packet=SWEEP.seek(sim,model,bay.frame,0. if stowed else 1.)
        if packet.is_empty() or packet.own.id!=model or absf(packet.own.gear-(0. if stowed else 1.))>.005:quit(6);return
        paint()
        var liner:bool=data.role=="liner"
        if not liner:
            if stowed:
                await shoot("fin-return",Vector3(1.1,.126,3.44),Vector3(2.7,1.05,4.3),31.)
                await shoot("rear-top",Vector3(0.,.23,2.91),Vector3(.13,4.71,.47),38.)
                await shoot("dorsal",Vector3(.39,.26,2.62),Vector3(1.71,2.14,6.02),34.)
                await shoot("aft",Vector3(.88,-.07,3.52),Vector3(2.34,.71,5.21),28.)
                await shoot("hinge",Vector3(0.,.99,-2.98),Vector3(.26,3.7,-3.41),27.)
                await shoot("sill",Vector3(-.31,.44,float(data.eye_m[0])+.11),Vector3(-2.72,1.04,-1.612),29.)
                await shoot("under",Vector3(0.,-.47,.38),Vector3(.01,-10.,-.35),38.)
                await shoot("rack",Vector3(1.55,-.45,.52),Vector3(2.84,-3.2,-4.14),38.)
                await shoot("belly",Vector3(0.,-.7,-.52),Vector3(-2.9,-1.31,-5.71),33.)
                # Every mount, from the front quarter below and square from the side.
                var seen:={}
                for at in data.get("stations",[]):
                    if at[0]<=0. or seen.has(snappedf(at[2],.4)):continue
                    seen[snappedf(at[2],.4)]=true
                    var hook:=Vector3(at[0],at[1],at[2])
                    await shoot("mount%d"%seen.size(),hook,Vector3(2.9,-1.5,-3.6),42.)
                    await shoot("mount%d-side"%seen.size(),hook,Vector3(6.4,-.7,.3),40.)
                for side in [-1.,1.]:
                    var suffix:="-l" if side<0. else "-r"
                    await shoot("well"+suffix,Vector3(side*.73,-.07,.5),Vector3(side*3.45,.77,-1.62),29.)
                    await shoot("fore"+suffix,Vector3(side*.77,.41,-3.19),Vector3(side*.6,3.41,-1.61),36.)
            await shoot("plan",Vector3(0.,.11,-.36),Vector3(0.,22.,-.1),47.)
        var eye:=Vector3(0.,data.eye_m[2],data.eye_m[0])
        if model=="A340-313":eye=Vector3(0,1.217,-26.215)
        var pin:Array=data.contact_m
        var motor:Array=data.engines[0].point
        var near:=Vector3(-absf(motor[1]),motor[2],motor[0])
        if liner:
            var view:=float(data.body_radius)/2.
            if model=="A340-313":
                for side in [-1.,1.]:
                    await shoot("titles-port" if side<0 else "titles-starboard",Vector3(2.46*side,1.,-18.),Vector3(side*23.,.4,0.),31.)
                    await shoot("tail-port" if side<0 else "tail-starboard",Vector3(.0,6.,27.),Vector3(side*29.,.4,-3.),32.)
                    await shoot("profile-port" if side<0 else "profile-starboard",Vector3(0.,2.,1.7),Vector3(side*97.,.4,0.),25.)
            if model=="B737-800":
                for side in [-1.,1.]:
                    await shoot("titles-port" if side<0 else "titles-starboard",Vector3(1.8*side,.48,-6.5),Vector3(side*20.,.5,0.),29.)
                    await shoot("profile-port" if side<0 else "profile-starboard",Vector3(0.,1.5,0.),Vector3(side*61.,.46,0.),25.)
            await shoot("front",eye+Vector3(0,-.49,.14),Vector3(-6.,1.94,-6.83)*view,34.)
            await shoot("deck",eye+Vector3(-.34,-.16,-.35),Vector3(-2.99,.62,-2.71)*view)
            await shoot("fan",near,Vector3(-1.6,-.835,-5.7))
            await shoot("pod",near,Vector3(-4.67,-.983,-4.82))
            await shoot("cabin",Vector3(-1.,.5,pin[2]-2.75),Vector3(-4.86,-.23,-1.52)*view)
        else:
            await shoot("front",eye+Vector3(0,-.188,-.176),Vector3(-2.88,.98,-2.38),34.)
            await shoot("deck",eye+Vector3(0,-.13,-.055),Vector3(-1.36,.4,-.52),35.)
            await shoot("sill",eye+Vector3(0,-.1,.12),Vector3(2.05,.22,1.063))
            var nozzle:Node3D
            for joint in bay.rig.actuators:
                if joint.label=="variable nozzle" and joint.engine==0:
                    nozzle=joint.node
                    break
            if is_instance_valid(nozzle):
                var centre:Vector3=nozzle.global_position+Vector3.BACK*float(nozzle.get_meta("extension",.7))*.66
                await shoot("petals",centre,Vector3(-1.615,.737,2.204),37.)
                await shoot("aft",centre,Vector3(-.34,-.19,2.48),34.)
            await shoot("exhaust",near,Vector3(-1.46,.741,2.37),38.)
            await shoot("fin",near+Vector3(0,1.108,-.84),Vector3(-4.821,1.817,3.56),40.)
        if not liner:
            await shoot("ventral",Vector3(0.,-.42,.6),Vector3(-.32,-12.,7.),46.)
            await shoot("shoulder",Vector3(0.,.22,-3.39),Vector3(.02,6.,.13),33.)
            await shoot("lips",Vector3(0.,-.17,eye.z*.34),Vector3(.46,-2.52,-11.6),23.)
        var ratio:=1. if not liner else 1.55
        var strut:=Vector3(0.,-float(pin[0])*.728,float(pin[1]))
        var main:=Vector3(-float(pin[3]),-.67*float(pin[0]),float(pin[2]))
        await shoot("nose",strut,Vector3(-2.62,-.4,-1.11)*ratio,36.)
        await shoot("main",main,Vector3(-2.65,-.88,1.687)*ratio,36.)
        await shoot("bearing",main,Vector3(1.284,-1.02,-1.648)*ratio,39.)
        if not liner and (not views.size() or "open" in views):
            for step in 80:
                packet=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","steps":12,"buttons":[["canopy",1.]]})))
                if packet.own.canopy>.998:break
            if packet.own.canopy<.95:push_error("Could not raise "+model+" hood");failed=true
            paint()
            await shoot("open",eye+Vector3(0,-.2,.03),Vector3(-1.32,1.28,-1.26),37.)
        print("Reviewed ",id,"  ",bay.size)
    book.close()
    bay.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
