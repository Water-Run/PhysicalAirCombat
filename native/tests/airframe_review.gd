# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Compare identical lenses, lighting, timing and pilot inputs across bakes.
## Invoke with a fresh series name and one or more aircraft IDs. The recorded
## pose is the one drawn, including mounts, gear travel and elastic offsets.
const BAY=preload("res://bay.gd")
const SWEEP=preload("res://tests/gear_sweep.gd")
var bay:=BAY.new()
var sim:RefCounted
var path:=ProjectSettings.globalize_path("res://../data")
var directory:String
var logbook:FileAccess
var model:String
var chart:Dictionary
var cfg:Dictionary
var current:Dictionary
var failed:=false
var selected:=PackedStringArray()

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()<2 or args[0] in [".",".."] or not args[0].is_valid_filename():
        quit(2)
        return
    directory=ProjectSettings.globalize_path("res://../build/pictures/airframe/")+args[0]+"/"
    args.remove_at(0)
    if DirAccess.make_dir_recursive_absolute(directory)!=OK:
        quit(3)
        return
    logbook=FileAccess.open(directory+"lenses.jsonl",FileAccess.WRITE)
    sim=ClassDB.instantiate("FlightRuntime")
    if logbook==null or sim==null or not sim.open(path):
        quit(4)
        return
    root.add_child(bay)
    for arg in args:
        if arg.begins_with("--views="):selected=arg.get_slice("=",1).split(",")
    call_deferred("run",args)

func feed(msg:Dictionary)->bool:
    current=JSON.parse_string(sim.exchange(JSON.stringify(msg)))
    if not current.get("ok",false) or current.own.id!=model:
        push_error(model+" rejected "+str(msg)+" "+str(current.get("error","")))
        failed=true
        return false
    return true

func refresh()->void:
    bay.rig.restore_structure()
    bay.rig.load_field(sim.skin_field(0))
    bay.rig.pose(current.own,current.state.time,current.state)

func vec(v:Vector3)->Array:
    return [v.x,v.y,v.z]

func shot(key:String,target:Vector3,delta:Vector3,fov:=30.)->void:
    if selected.size() and key not in selected:return
    var camera:=bay.camera
    var point:=target+delta
    camera.keep_aspect=Camera3D.KEEP_HEIGHT
    if fov<0.:camera.set_orthogonal(-fov,.01,220.)
    else:camera.set_perspective(fov,.01,220.)
    var up:=Vector3.FORWARD if absf(delta.normalized().y)>.9999 else Vector3.UP
    if key=="ja-match":up=Vector3(35.,80.,.045).normalized()
    elif key.begins_with("ja-") or key=="ja":up=Vector3(1.,1.,.045).normalized()
    camera.look_at_from_position(point,target,up)
    camera.force_update_transform()
    bay.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    bay.repaint()
    for _step in 4:await RenderingServer.frame_post_draw
    var name:=model+"-"+key+".png"
    var img:=bay.get_texture().get_image()
    if img==null or img.get_size()!=Vector2i(1360,850) or img.save_png(directory+name)!=OK:
        push_error("Cannot save "+name)
        failed=true
        return
    var stations:=[]
    for a in bay.rig.actuators:
        if a.label not in ["station","store","hinged door","forward leaf","inner leaf","gear swing","canopy hinge","stabilator","rudder"]:continue
        var node:Node3D=a.node
        stations.append([a.label,a.part,node.is_visible_in_tree(),vec(node.global_position),vec(node.rotation),node.get_child_count()])
    logbook.store_line(JSON.stringify({"name":name,"config":cfg,"tick":current.tick,"time":current.state.time,
        "nz":current.state.nz,"position":vec(point),"look":vec(target),"fov":fov,
        "agl":current.state.get("agl",0.),"gearLoad":current.state.get("gearLoad",[]),
        "compression":current.own.get("compression",[]),
        "width":img.get_width(),"height":img.get_height(),
        "shadow_range_m":bay._lights[0].directional_shadow_max_distance,
        "mechanism":current.own.mechanism,"gear":current.own.gear,"canopy":current.own.canopy,
        "mounts":current.own.mounts,"actuators":stations,"servos":current.own.get("servos",[]),
        "motors":current.own.motors,"tailFlex":current.own.tailFlex,
        "tailIncidence":current.own.get("tailIncidence",0.),
        "rails":current.own.get("rails",[]),"exposure":bay.studio.environment.tonemap_exposure}))
    logbook.flush()
    print(name," nz ",current.state.nz," gear ",current.own.gear)

func carry(gear:float)->bool:
    current=SWEEP.seek(sim,model,current,gear)
    if current.is_empty():
        failed=true
        return false
    refresh()
    return true

func flight(speed:float,pitch:float,load:float,ticks:int)->bool:
    cfg.merge({"sandbox":1,"testHeight":1250.,"testSpeed":speed,"testPitch":pitch,
        "testPower":.76,"testGear":false},true)
    if not feed({"op":"start","config":cfg}):return false
    while ticks>0:
        var n:=mini(ticks,24)
        if not feed({"op":"frame","steps":n,"axes":{"pitch":load,"throttle":.76}}):return false
        ticks-=n
    refresh()
    return true

func interceptors()->void:
    cfg.scenario=2
    for variant in [3,0]:
        cfg.loadout=variant
        if not feed({"op":"stand","config":cfg,"parked":true,"steps":4}):return
        refresh()
        var name:="clean" if variant==3 else "fit"
        await shot(name+"-rear",Vector3(0,0,0),Vector3(.38,.04,19),24.)
        await shot(name+"-flank",Vector3(0,-.35,-2.1),Vector3(-6.6,-1.2,-2.5),34.)
        await shot(name+"-front",Vector3.ZERO,Vector3(0,0,-25),20.)
        if variant==0:
            await shot("bay",Vector3(2.73,-.56,1.79),Vector3(1.48,-.78,4.34),29.)
            await shot("braces",Vector3(3.55,-.39,2.21),Vector3(-1.8,-1.4,-.91),34.)
            await shot("supports",Vector3(1.61,-.31,.74),Vector3(-.22,-2.,1.61),27.)
            if model=="Lightning-F6":
                await shot("front-well",Vector3(0,-.91,-5.191),Vector3(-1.87,-.93,2.817),28.)
                await shot("sill",Vector3(0,.896,-4.282),Vector3(-3.673,.127,-2.224),26.)
                await shot("windscreen",Vector3(0,1.029,-4.119),Vector3(-.891,-.081,-3.162),28.)
                await shot("saddle",Vector3(1.012,-.506,-2.626),Vector3(1.981,-.56,-1.732),26.)
                await shot("jamb",Vector3(2.69,-.117,1.88),Vector3(.071,-3.516,.001),32.)
        if not feed({"op":"start","config":cfg}):return
        if current.own.gear<.999:
            push_error(model+" runway gear not down")
            failed=true
            return
        refresh()
        await shot(name+"-live",Vector3(0,-.22,-1.3),Vector3(-4.,-1.9,-9.8),31.)
        await shot(name+"-overview",Vector3(0,.117,-.871),Vector3(-10.,-1.8,-17.2),28.)
        await shot(name+"-starboard",Vector3(0,.33,-.178),Vector3(14.,3.2,-16.18),28.)
    cfg.scenario=0
    if not feed({"op":"stand","config":cfg,"steps":4}):return
    for target in [1.,.6,.31,.08,0.]:
        if not carry(target):return
        await shot("cycle-%03d"%roundi(target*100.),Vector3(2.36,-.45,1.31),Vector3(1.2,-3.64,-1.3),37.)
        if model=="Lightning-F6":
            await shot("nose-%03d"%roundi(target*100.),Vector3(0,-.878,-5.299),Vector3(1.03,-3.48,-1.208),32.)
    await shot("neutral",Vector3.ZERO,Vector3(0,0,-25),20.)
    await shot("tip",Vector3(2.88,-.074,1.8),Vector3(.14,-.11,-5.7),13.)
    for speed in [180,280]:
        for load in [0.,.32]:
            var kind:="load" if load else "trim"
            if not flight(speed,1.,load,432):return
            await shot("%s-%d-front"%[kind,speed],Vector3.ZERO,Vector3(0,0,-25),20.)
            await shot("%s-%d-well"%[kind,speed],Vector3(2.3,-.13,1.25),Vector3(.41,-2.17,-4.66),24.)
            if load:await shot("%s-%d-below"%[kind,speed],Vector3(2.1,-.3,.7),Vector3(.02,-5.44,.5),36.)

func canopy()->void:
    if not feed({"op":"stand","config":cfg,"steps":4}):return
    var eye:=Vector3(0,chart.eye_m[2],chart.eye_m[0])
    for position in [0.,.14,.5,1.,.32,0.]:
        var start:=float(current.own.canopy)
        var extending:bool=position>start
        for step in 160:
            if absf(current.own.canopy-position)<.001 or ((current.own.canopy>position)==extending):break
            if not feed({"op":"stand","steps":4,"buttons":[["canopy",1. if extending else 0.]]}):return
        refresh()
        var prefix:="closing" if start>position else "opening"
        for side in [-1,1]:
            var label:="%s-%03d-%s"%[prefix,roundi(100.*position),"left" if side<0 else "right"]
            await shot(label,eye+Vector3(0,-.023,.68),Vector3(side*2.04,.45,.831),26.)
        if position==0.:await shot(prefix+"-profile",eye,Vector3(-4.05,.36,.05),28.)
        if position==1. and model in ["F-5A","F-20","MiG-29A","J-7G","J-12"]:
            await shot("pilot-port",eye+Vector3(0,-.079,.006),Vector3(-1.175,.187,-.38),27.)
            await shot("pilot-starboard",eye+Vector3(.05,-.106,.05),Vector3(.794,.26,-.94),26.)

func foreplane()->void:
    if not feed({"op":"stand","config":cfg,"steps":4}):return
    var order:=[0.,1.,-1.,0.]
    for index in order.size():
        var target:float=order[index]
        for i in 9:
            if not feed({"op":"stand","steps":18,"axes":{"pitch":target}}):return
        refresh()
        var pose:String=["neutral","pull","push","return"][index]
        await shot(pose+"-top",Vector3(0,.42,-3.24),Vector3(.02,4.59,.218),37.)
        await shot(pose+"-right",Vector3(.849,.442,-2.917),Vector3(1.28,1.298,-1.814),20.)
        await shot(pose+"-left",Vector3(-.799,.419,-2.949),Vector3(-.631,-.892,1.423),25.)
    await shot("rear-plan",Vector3(0,.05,4.41),Vector3(.021,5.45,4.86),36.)
    await shot("rear-below",Vector3(0,-.02,5.13),Vector3(2.22,-2.514,4.97),35.)
    await shot("tail-fin",Vector3(0,.868,5.925),Vector3(-1.74,.52,2.672),32.)
    for level in [0.,.48,1.]:
        var key:="idle" if level==0. else "dry" if level<.7 else "full"
        cfg.merge({"sandbox":1,"testHeight":1400.,"testSpeed":228.,"testGear":false,
            "testPitch":1.,"testPower":level},true)
        if not feed({"op":"start","config":cfg}):return
        for j in 54:
            if not feed({"op":"frame","steps":24,"axes":{"throttle":level,"pitch":.061}}):return
        refresh()
        await shot(key+"-aft",Vector3(0,.051,5.823),Vector3(.034,2.41,3.3),32.)
        await shot(key+"-ventral",Vector3(.137,-.38,5.18),Vector3(1.188,-2.64,3.197),31.)
        await shot(key+"-petals",Vector3(0,.086,6.236),Vector3(-.714,.55,2.11),39.)
        await shot(key+"-above",Vector3(0,.632,-3.177),Vector3(.572,3.984,-.002),38.)
        await shot(key+"-quarter",Vector3(0,.26,-.428),Vector3(9.842,4.73,14.),32.)

func pilot_runway()->void:
    var fields:Array=JSON.parse_string(FileAccess.get_file_as_string(path+"/airfields.json"))
    var runway:=-1
    for i in fields.size():
        if fields[i].id=="YIXU" and fields[i].end=="08":runway=i
    if runway<0:failed=true;return
    cfg.runway=runway
    var ground:=MeshInstance3D.new()
    var plane:=PlaneMesh.new()
    var concrete:=StandardMaterial3D.new()
    concrete.albedo_color=Color("949697")
    concrete.roughness=.97
    plane.material=concrete
    plane.size=Vector2(28.,28.)
    ground.mesh=plane
    bay.add_child(ground)
    for start in [[1,3],[2,3],[1,0],[2,0]]:
        cfg.scenario=start[0]
        cfg.loadout=start[1]
        if not feed({"op":"start","config":cfg}):return
        for step in 2:
            if step and not feed({"op":"frame","steps":1}):return
            refresh()
            var s:Dictionary=current.state
            var sign_:="cold" if cfg.scenario==1 else "hot"
            if cfg.loadout==0:sign_+="-loaded"
            if cfg.loadout==3:
                for slot in 2:
                    if int(current.own.mounts[slot][0])!=0:failed=true
            var agl:=float(s.agl)
            var down:=bay.rig.orientation(current.own.angles).inverse()*Vector3.DOWN
            ground.position=down*agl
            ground.basis=Basis(Quaternion(Vector3.UP,-down))
            var wheels:=0
            for joint in bay.rig.actuators:
                if joint.label!="wheel":continue
                var centre:=float(joint.node.global_position.dot(down))
                var extent:=-INF
                for mesh:MeshInstance3D in joint.node.find_children("*","MeshInstance3D",true,false):
                    var points:PackedVector3Array=mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
                    var world:=mesh.global_transform
                    for point in points:extent=maxf(extent,(world*point).dot(down))
                var gap:=agl-extent
                print(model," ",sign_," tick ",current.tick," leg ",joint.leg," agl ",agl," support ",
                    s.gearLoad[joint.leg]," N radius ",extent-centre," gap mm ",gap*1000.)
                if s.gearLoad[joint.leg]<=0. or absf(gap)>.003:
                    push_error("Displayed tread is not on the loaded runway")
                    failed=true
                wheels+=1
            if wheels!=3:failed=true
            if step==0:
                await shot(sign_+"-ground",Vector3(0,-.831,-.84),Vector3(-8.6,.2,-2.42),26.)
                await shot(sign_+"-axle",Vector3(-1.196,-1.042,.531),Vector3(-1.23,.063,1.46),31.)
    ground.free()
    cfg.scenario=0
    for code in [0,12,23]:
        cfg.stations=[code,code,0,0,0,0]
        if not feed({"op":"stand","config":cfg,"steps":5}):return
        if not carry(0.):return
        for slot in 2:
            if int(current.own.mounts[slot][0])!=code:failed=true
        var name:="station-"+str(code)
        await shot(name+"-left",Vector3(-1.978,-.405,.81),Vector3(-1.88,-.475,.188),35.)
        await shot(name+"-right",Vector3(1.978,-.405,.81),Vector3(1.646,-.19,-.387),32.)
        if not flight(164.,1.,.27,432):return
        await shot(name+"-load",Vector3(-1.978,-.392,.83),Vector3(-1.88,-.475,.188),35.)
        cfg.sandbox=0
    cfg.stations=[0,0,0,0,0,0]
    await canopy()

func tail_probe()->void:
    var eagle:=model=="F-15C"
    var bearing:=Vector3(1.842,.103,6.506) if eagle else Vector3(1.895,-.066,4.584)
    if not feed({"op":"stand","config":cfg,"steps":5}):return
    for target in [1.,-1.,.0]:
        var title:="pull" if target>0. else "push" if target<0. else "centre"
        for tick in 11:
            if not feed({"op":"stand","steps":18,"axes":{"pitch":target,"yaw":target,"throttle":.7}}):return
        refresh()
        for s in [-1,1]:
            var key:=title+("-left" if s<0 else "-right")
            var point:=bearing*Vector3(s,1.,1.)
            await shot(key+"-rear",point,Vector3(s*1.716,.566,2.177),29.)
            await shot(key+"-above",point,Vector3(s*.769,2.257,.178),35.)
            await shot(key+"-below",point,Vector3(s*1.678,-1.172,-.837),36.)
        await shot(title+"-axis",Vector3(0.,.107,bearing.z),Vector3(.521,3.71,9.834),23.)
        await shot(title+"-rudder",Vector3(-1.671,1.268,bearing.z),Vector3(-4.43,.9,3.136),36.)
    for pitch in [.0,.31,-.22]:
        if not flight(198.,1.,pitch,432):return
        var label:="load-"+str(roundi(pitch*100.))
        await shot(label+"-axis",Vector3(0.,.107,bearing.z),Vector3(.521,3.71,9.834),23.)
        await shot(label+"-root",bearing,Vector3(1.74,.79,2.443),32.)
        await shot(label+"-under",Vector3(0.,-.35,.98),Vector3(.02,-11.6,3.74),41.)

func wheel_bays()->void:
    cfg.loadout=3
    cfg.physicsHz=120
    if not feed({"op":"stand","config":cfg,"steps":5}):return
    var cargo:=model=="An-22"
    var fighter:=model=="F-5A"
    var centre:=Vector3(0.,-2.77,-13.435) if cargo else Vector3(.0,-.273,.724) if fighter else Vector3(-4.88,-1.62,2.193)
    var radius:=3.964 if cargo else 2.726 if fighter else 4.42
    var sequence:=[0.,.102,.503,1.,.498,.095,.0]
    for i in sequence.size():
        var step:=float(sequence[i])
        var extending:=step>float(current.own.gear)
        var label:="bay-"+("extend" if extending else "retract")+"-%03d"%roundi(step*100.)
        if i==0:label="bay-closed"
        if not carry(step):return
        if cargo and step==.102:
            var leaves:=0
            for arm in bay.rig.actuators:
                if arm.part!=13 or arm.label!="inner leaf":continue
                # The free edge hangs below its pin on both sides. A wrong
                # handedness can look plausible once the door closes again.
                var width:=float(arm.base.origin.x)
                var edge:Vector3=arm.node.global_basis*Vector3(-width,0.,0.)
                if edge.y>-.82:
                    push_error("Inverted nose door "+str(arm.side))
                    failed=true
                leaves+=1
            if leaves!=2:failed=true
        await shot(label+"-under",centre,Vector3(0.,-radius*1.928,.018),41.)
        await shot(label+"-rear",centre,Vector3(-radius*.93,-radius*.769,radius*1.475),34.)
        if step in [.102,1.,.095]:
            await shot(label+"-front",centre,Vector3(radius*.303,-radius*.632,-radius*1.893),33.)
    if fighter or model=="H-6N":
        cfg.physicsHz=540
        await canopy()

func clean_shell()->void:
    var clean:=cfg.duplicate(true)
    clean.loadout=3
    if not feed({"op":"stand","config":clean,"steps":6}):return
    if not carry(0.):return
    var previous:=cfg
    cfg=clean
    match model:
        "F-20","F-5A":
            await shot("shell-belly",Vector3(0,-.24,.76),Vector3(.005,-4.55,.015),36.)
            for s in [-1,1]:
                await shot("shell-aft-"+str(s),Vector3(s*1.23,-.256,.99),Vector3(s*2.63,-1.026,1.508),28.)
        "J-7G":
            await shot("shell-belly",Vector3(0,-.39,-4.03),Vector3(.0,-2.63,.01),36.)
            await shot("shell-forward",Vector3(0,-.39,-4.03),Vector3(-1.29,-1.34,-2.41),27.)
        "B737-800":
            await shot("shell-belly",Vector3(0,-1.83,1.87),Vector3(.0,-6.71,.01),32.)
            await shot("shell-profile",Vector3(0,-1.91,1.87),Vector3(9.71,.0,.0),-3.18)
            await shot("shell-forward",Vector3(0,-1.98,-14.4),Vector3(-2.32,-1.42,-1.58),36.)
        "Mirage-2000-5":
            await shot("shell-inlets",Vector3(0,-.12,-2.08),Vector3(0.,.0,-9.52),-1.81)
            await shot("shell-quarter",Vector3(.723,-.087,-2.33),Vector3(.537,-.031,-4.56),25.)
        "F-CK-1A":
            for s in [-1,1]:
                var rib:=Vector3(s*chart.plan.flap_start_m,.115,.609)
                await shot("shell-root-"+str(s),rib,Vector3(0.,3.79,.0),-3.74)
                await shot("shell-root-below-"+str(s),rib,Vector3(.0,-3.92,.0),-3.74)
        "MiG-29A","J-12","F-15C":
            var centre:=Vector3(.0,-.39,.244 if model=="J-12" else -.682)
            await shot("shell-belly",centre,Vector3(0.,-6.3,.0),-3.15 if model=="J-12" else -5.95)
    cfg=previous

func airliner()->void:
    if not feed({"op":"stand","config":cfg,"steps":12}):return
    if not carry(0.):return
    # Approximate the viewing direction of the JA737N underside photo.
    await shot("ja-match",Vector3(.0,-.64,.8),Vector3(80.,-35.,49.),-8.6)
    await shot("ja",Vector3(0.,1.03,1.5),Vector3(58.,-58.,53.),-32.5)
    await shot("ja-fairing",Vector3(1.96,-1.39,1.71),Vector3(10.,-10.,9.138),-5.8)
    await shot("wheel-shoulder",Vector3(2.16,-1.407,1.843),Vector3(3.1,-3.5,4.07),37.)
    var fin_base:=Vector3(.0,1.66,16.29)
    var nose:=Vector3(0.,-.025,-14.92)
    await shot("nose-side",nose,Vector3(-34.,0.,0.),-5.1)
    await shot("nose-front",nose,Vector3(0.,0.,-34.),-5.1)
    await shot("nose-plan",nose,Vector3(.0,34.,0.),-5.1)
    await shot("nose-quarter",nose,Vector3(-8.6,1.97,-7.03),28.)
    await shot("nose-lower",nose,Vector3(-5.7,-2.71,-6.53),33.)
    await shot("windshield",nose+Vector3(-.56,.64,-.78),Vector3(-3.3,1.72,-2.65),28.)
    await shot("fin-side",Vector3(.0,4.3,16.86),Vector3(-38.,0.,0.),-11.63)
    await shot("fin-root",fin_base,Vector3(-16.,1.93,3.57),21.)
    await shot("fin-aft",fin_base,Vector3(-2.39,1.864,7.271),27.)
    await shot("whole",Vector3(.0,1.46,.0),Vector3(-48.,12.46,-48.73),24.)
    for sample in [["level",.0,.0],["pull",.32,.0],["rudder",.0,.6]]:
        cfg.merge({"sandbox":1,"testHeight":1550.,"testSpeed":156.,"testPitch":1.,
            "testGear":false,"testPower":.67},true)
        if not feed({"op":"start","config":cfg}):return
        for t in 18:
            if not feed({"op":"frame","steps":24,"axes":{"pitch":sample[1],"yaw":sample[2],"throttle":.67}}):return
        refresh()
        await shot(sample[0]+"-side",fin_base,Vector3(-33.,0.,0.),-5.8)
        await shot(sample[0]+"-aft",fin_base,Vector3(-3.2,2.41,10.57),28.)
        await shot(sample[0]+"-elevator",Vector3(-3.15,1.59,18.03),Vector3(-8.99,3.42,6.99),28.)

func run(models:PackedStringArray)->void:
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path+"/fleet.json"))
    var runways:Array=JSON.parse_string(FileAccess.get_file_as_string(path+"/airfields.json"))
    var airfield:=-1
    for i in runways.size():
        if runways[i].id=="RCBS" and runways[i].end=="06":airfield=i
    if airfield<0:
        quit(5)
        return
    bay.resize_for(Vector2(1360,850))
    bay.choose_backdrop(2)
    bay.component_lighting()
    for id in models:
        if id.begins_with("--"):continue
        model=id
        chart=profiles[id]
        cfg={"aircraft":id,"scenario":0,"runway":airfield,"fuel":.75,"loadout":0,"physicsHz":540,
            "weather":0,"assist":false,"assistLevel":0,"seed":1516}
        if not bay.inspect(sim,cfg,model,0,chart,"guide"):
            failed=true
            break
        bay.studio.environment.tonemap_exposure=.672
        if id in ["F-20","F-5A","J-7G","B737-800","Mirage-2000-5","F-CK-1A","MiG-29A","J-12","F-15C"]:
            await clean_shell()
        if id in ["Lightning-F6","Su-15TM"]:await interceptors()
        elif id=="J-10A":await foreplane()
        elif id=="B737-800":await airliner()
        elif id=="J-12":await pilot_runway()
        elif id in ["An-22","F-5A","H-6N"]:await wheel_bays()
        elif id in ["F-15C","MiG-29A"]:
            await tail_probe()
            if id=="MiG-29A":
                cfg.sandbox=0
                await canopy()
        else:await canopy()
    logbook.close()
    bay.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
