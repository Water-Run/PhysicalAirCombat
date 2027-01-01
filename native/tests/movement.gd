# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run after baking. Exercise every actuator registered by the native rig.
## In addition to numerical invariants retain the shaded poses for review:
## shader deformation cannot be inferred from node transforms alone.
const STUDIO=preload("res://bay.gd")
const RIG=preload("res://rig.gd")
var stage:=STUDIO.new()
var data:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/motion/")
var sim:RefCounted
var failed:=false
var model:String
var frames:=0
var motion:FileAccess
var kinds:Dictionary={}
var max_slip:=0.
var raised_spoilers:Dictionary={}
var wing_panels:Dictionary={}
var aileron_parts:Dictionary={}

func _initialize()->void:
    DirAccess.make_dir_recursive_absolute(folder)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(data):quit(2);return
    root.add_child(stage)
    stage.size=Vector2i(1040,650)
    call_deferred("run")

func check(ok:bool,what:String)->void:
    if ok:return
    if not failed:push_error(model+" "+what)
    failed=true

func check_powerplant(profile:Dictionary)->void:
    # For this fleet the exhaust arrangement is specified per engine.
    # Check the fitted hardware, including the fixed outlets of the
    # bombers, instead of assigning every military jet a moving nozzle.
    var jets:=0
    var augmented:=0
    var propellers:=0
    for unit in profile.engines:
        if unit.drive=="jet":
            jets+=1
            if unit.aug:augmented+=1
        elif unit.drive in ["piston","turboprop"]:
            propellers+=1
    check(jets+propellers==int(profile.engine_count),"incomplete powerplant profile")
    var pipes:=0
    var nozzles:=0
    var fans:=0
    for part in stage.rig.asset.find_children("*","Node3D",true,false):
        match part.get_meta("label",""):
            "jet pipe","mixed exhaust","bypass and exhaust":pipes+=1
    for arm in stage.rig.actuators:
        match arm.label:
            "variable nozzle":nozzles+=1
            "front fan":fans+=1
    check(pipes==jets,"exhausts %d, installed jets %d"%[pipes,jets])
    check(nozzles==augmented,"variable nozzles %d, augmented jets %d"%[nozzles,augmented])
    if jets>0 and augmented==0:
        check(fans>=jets and kinds.has("front fan"),"fan missing on fixed-exhaust jet")
    if propellers:
        check(kinds.has("propeller") and kinds.has("blade pitch"),"propeller or pitch control absent")

func sample(packet:Dictionary,phase:="travel")->void:
    var rig:RIG=stage.rig
    rig.load_field(sim.skin_field(0))
    rig.pose(packet.own,packet.tick/float(packet.get("hz",120)),packet.state)
    frames+=1
    var transforms:Dictionary={}
    for action in rig.actuators:
        var n:Node3D=action.node
        kinds[action.label]=true
        var m:Transform3D=n.global_transform
        var a:=m.basis.x
        var b:=m.basis.y
        var c:=m.basis.z
        transforms[str(n.name).get_slice("_",0).substr(1).to_int()]=[a.x,a.y,a.z,b.x,b.y,b.z,c.x,c.y,c.z,m.origin.x,m.origin.y,m.origin.z]
        check(n.global_transform.is_finite(),"invalid pose "+str(action.label))
        if action.label=="roll spoiler" and n.basis.get_rotation_quaternion().get_angle()>.04:
            raised_spoilers[n.name]=true
        if action.has("panel"):
            # Each panel of the model follows one of the core, and upwards.
            var wing:=(int(action.part)+1)%2
            var up:float=packet.own.spoilers[wing][action.panel]
            wing_panels[n.name]=[wing,action.panel,maxf(up,wing_panels.get(n.name,[0,0,0.])[2])]
            check(absf(n.basis.get_rotation_quaternion().angle_to(action.base.basis.get_rotation_quaternion())-up)<.001,"panel angle")
            if up>.05:
                var middle:=Vector3.ZERO
                for face in n.find_children("*","MeshInstance3D",true,false):middle=face.transform*face.get_aabb().get_center()
                check((n.transform*middle).y>(action.base*middle).y,"panel turned into the wing")
        if action.label=="rudder":
            var axis:Array=n.get_meta("bearing",[])
            check(axis.size()==3,"missing upper bearing")
            if axis.size()!=3:continue
            var end:=Vector3(axis[0],axis[1],axis[2])
            var slip:float=(n.transform*end).distance_to(action.base*end)
            max_slip=maxf(max_slip,slip)
            check(slip<.00015,"upper bearing slip")
        if action.label in ["brake cylinder","brake piston"]:
            var data_:Dictionary=n.get_meta("motion")
            var foot:=RIG.vec(data_.base)
            var end:=RIG.vec(data_.eye).rotated(action.axis,-data_.stroke*packet.own.surfaces[5])
            var contact:float=foot.distance_to(end)
            check(contact>data_.get("minLength",1.04) and contact<data_.get("maxLength",2.0),"brake cylinder exceeded overlap")
            var point:=foot if action.label=="brake cylinder" else end
            check(n.position.distance_to(point)<.00015 and n.basis.y.dot(foot.direction_to(end))>.99999,"brake bearing slip")
        if action.label=="variable nozzle":
            check(n.transform.origin.distance_to(action.base.origin)<.0001 and n.scale.is_equal_approx(Vector3.ONE),"unseated nozzle")
        if action.label=="runway lens" and n.visible:
            check(packet.own.gear>.99,"exposed lamp before downlock")

    # Each aileron of the model turns with the one of the core at its station.
    for side in 2:
        var row:Array=packet.own.ailerons[side]
        for surface in rig.wing_surfaces[side]:
            if surface[1]!=1 or row.is_empty():continue
            var station:float=rig._station(surface[0])
            for k in range(0,row.size(),3):
                if station<row[k] or station>=row[k+1]:continue
                aileron_parts[surface[0].name]=k/3
                check(absf(surface[0].get_instance_shader_parameter("modal").x-row[k+2])<.0001,"aileron angle")

    var bogies:=[]
    for index in packet.own.legs.size():
        var channel:Array=packet.own.mechanism[index]
        bogies.append(float(channel[7]) if channel.size()>7 else 0.)
    motion.store_line(JSON.stringify({"strutMotion":packet.own.get("strutMotion",[]),"strutDatum":packet.own.get("strutDatum",""),
        "legSteer":packet.own.get("legSteer",[]),"carrierPitch":bogies,"matrices":transforms,"gear":packet.own.gear,"nz":packet.state.nz,"frame":frames,
        "noseSteer":packet.own.get("noseSteer",null),"steer":packet.own.surfaces[0],
        "wheel":packet.own.wheel,"compression":packet.own.compression,
        "rails":packet.own.get("rails",[]) if phase=="clean" or (rig.parts[14]!=null and rig.parts[14].get_meta("wing_recess",false)) else [],
        "legs":packet.own.legs,"phase":phase,"canopy":packet.own.canopy,"motors":packet.own.motors}))

func shot(tag:String,eye:Vector3,aim:Vector3)->void:
    stage.camera.set_perspective(35.,.016,170.)
    stage.camera.look_at_from_position(eye,aim)
    stage.repaint()
    for i in 3:await RenderingServer.frame_post_draw
    check(stage.get_texture().get_image().save_png(folder+model+"-"+tag+".png")==OK,"save "+tag)

func _camera_scale()->float:
    var ex:Array=stage.rig.asset.get_meta("extent",[])
    if ex.size()!=2:return 14.
    var lo:=Vector3(ex[0][0],ex[0][1],ex[0][2])
    var hi:=Vector3(ex[1][0],ex[1][1],ex[1][2])
    return maxf(8.,(hi-lo).length())

func _capture_orbit(prefix:String,dist:float,aim:=Vector3.ZERO)->void:
    await shot(prefix+"-sideR",aim+Vector3(dist*.95,dist*.05,0.),aim)
    await shot(prefix+"-sideL",aim+Vector3(-dist*.95,dist*.05,0.),aim)
    await shot(prefix+"-front",aim+Vector3(.01,dist*.03,-dist*.98),aim)
    await shot(prefix+"-rear",aim+Vector3(.01,dist*.03,dist*.98),aim)
    await shot(prefix+"-front34",aim+Vector3(dist*.62,dist*.28,-dist*.68),aim)
    await shot(prefix+"-rear34",aim+Vector3(dist*.62,dist*.28,dist*.68),aim)
    await shot(prefix+"-belly",aim+Vector3(dist*.42,-dist*.62,dist*.48),aim)
    await shot(prefix+"-top",aim+Vector3(.01,dist*.98,dist*.08),aim)

func _details(prefix:String)->void:
    if model in ["F-20","F-5A"]:
        var gear_center:=Vector3(.83,-.314,.73)
        await shot(prefix+"-well",gear_center+Vector3(.745,-3.6,.57),gear_center)
        await shot(prefix+"-nose-well",Vector3(1.65,-2.24,-5.32),Vector3(.03,-.42,-4.82))
        await shot(prefix+"-inlets",Vector3(-2.25,-.923,-6.4),Vector3(-.67,-.08,-2.1))
    if model=="J-7G":
        for sign_ in [-1.,1.]:
            var station:=Vector3(sign_*.97,-.29,.71)
            await shot(prefix+"-root"+str(int(sign_)),station+Vector3(sign_*1.82,1.48,.44),station)
            await shot(prefix+"-bay"+str(int(sign_)),station+Vector3(sign_*.66,-2.8,-.5),station)
        await shot(prefix+"-socket",Vector3(.01,.12,7.33),Vector3(0.,.087,5.32))
    if model=="MiG-29A":
        await shot(prefix+"-rear-throats",Vector3(.001,-.53,8.638),Vector3(0.,-.53,4.7))
        await shot(prefix+"-rear-saddles",Vector3(-.24,.483,9.06),Vector3(0.,-.064,4.5))
        await shot(prefix+"-rear-hinge",Vector3(-2.45,.86,6.77),Vector3(-1.28,-.16,4.6))
    if model=="J-12":
        await shot(prefix+"-inlet",Vector3(-.647,.161,-7.632),Vector3(.0,.067,-5.461))
        await shot(prefix+"-wells",Vector3(.14,-3.93,.159),Vector3(.0,-.104,.558))
        await shot(prefix+"-assembly",Vector3(-.85,.541,6.52),Vector3(.0,.059,4.237))
    if model=="F-15C":
        await shot(prefix+"-profile",Vector3(-35.,.45,-1.27),Vector3(0.,.45,-1.27))
        await shot(prefix+"-airbox",Vector3(-2.36,-.51,-9.21),Vector3(-1.02,.116,-4.45))
        await shot(prefix+"-wells",Vector3(.75,-5.64,.278),Vector3(.14,-.46,.201))
        await shot(prefix+"-exhaust",Vector3(.3,.16,10.43),Vector3(.03,-.03,5.38))
        await shot(prefix+"-eagle-tail",Vector3(-5.56,1.736,6.93),Vector3(-1.612,1.772,5.71))
        await shot(prefix+"-hood",Vector3(-3.95,1.912,-5.606),Vector3(.0,1.04,-6.236))
    if model=="A340-313":
        await shot(prefix+"-belly",Vector3(.01,-14.,2.9),Vector3(0.,-1.7,3.05))
        await shot(prefix+"-truck",Vector3(-9.2,-5.8,.87),Vector3(-5.342,-3.3,3.0576))
        await shot(prefix+"-fan",Vector3(-9.28,-1.85,-10.4),Vector3(-9.28,-1.79,-3.73))
    if model=="B737-800":
        await shot(prefix+"-approach",Vector3(-34.,-6.2,-51.),Vector3(0.,1.46,-1.36))
        await shot(prefix+"-profile",Vector3(-62.,1.6,1.96),Vector3(0.,2.64,1.96))
        await shot(prefix+"-nose",Vector3(-10.,.22,-15.32),Vector3(0.,.22,-15.32))
        await shot(prefix+"-flight-deck",Vector3(-3.3,1.25,-18.7),Vector3(0.,.71,-15.39))
        await shot(prefix+"-fan",Vector3(-5.12,-1.55,-7.71),Vector3(-4.83,-1.61,-4.12))
        await shot(prefix+"-pylon",Vector3(-10.8,-1.26,-6.24),Vector3(-4.78,-1.29,-2.35))
        await shot(prefix+"-aft-core",Vector3(-6.28,-2.31,3.56),Vector3(-4.83,-1.57,-1.31))
        await shot(prefix+"-fin",Vector3(-13.,6.51,16.52),Vector3(0.,5.37,16.88))
        await shot(prefix+"-passengers",Vector3(-4.,.96,-8.),Vector3(-1.76,.81,-8.))
        await shot(prefix+"-wells",Vector3(.01,-6.5,2.41),Vector3(0.,-1.35,1.87))
    if model=="F-5A":
        for sign_ in [-1.,1.]:
            await shot(prefix+"-duct"+str(int(sign_)),Vector3(sign_*.683,-.052,-3.04),Vector3(sign_*.666,-.052,-1.42))
    var aim:Vector3=stage.rig.asset.get_meta("eye",Vector3.ZERO)
    if aim.y>0.:
        aim+=Vector3(0.,-.07,.38)
        await shot(prefix+"-canopy",aim+Vector3(-2.45,.05,0.),aim)
        await shot(prefix+"-sill",aim+Vector3(1.94,.4,1.25),aim)
    var hinges:=[]
    for action in stage.rig.actuators:
        if action.label=="stabilator":hinges.append(action.node.global_position)
    if hinges.size()>=2:
        var pivot:Vector3=(hinges[0]+hinges[1])*.5
        var span:=maxf(_camera_scale()*.24,3.)
        await shot(prefix+"-tail-deck",pivot+Vector3(.01,span*.82,span*.66),pivot)
        await shot(prefix+"-tail-below",pivot+Vector3(.2,-span*.55,span*.75),pivot)

func run()->void:
    stage.choose_backdrop(2)
    var models:=OS.get_cmdline_user_args()
    var clean_only:=models.has("--geometry-only")
    if clean_only:models.remove_at(models.find("--geometry-only"))
    if models.is_empty():models=PackedStringArray(["F-20","MiG-29A","F-5A","J-7G","B737-800","F-15C","J-12","J-10A","Trident-1E","A340-313"])
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    for id in models:
        model=id
        kinds.clear()
        raised_spoilers.clear()
        wing_panels.clear()
        aileron_parts.clear()
        max_slip=0.
        frames=0
        motion=FileAccess.open(folder+model+".jsonl",FileAccess.WRITE)
        if not stage.inspect(sim,{"loadout":0},model,0,profiles[model],"plan"):quit(3);return
        if clean_only:
            var cruise:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","steps":2})))
            sample(cruise,"clean")
            motion.close()
            continue
        var scale_m:=_camera_scale()
        var dist:=scale_m*1.38
        var tail:=Vector3(0.,scale_m*.06,scale_m*.27)
        var face:=Vector3(scale_m*.05,-scale_m*.01,-scale_m*.13)
        var yaw:=0.
        var range_:=Vector2(1.,1.)
        var min_gear:=1.
        var max_gear:=0.
        # The gear time is a result of the jacks. Leave every type room to
        # reach true gear=1.0 AND true gear=0.0 clean cruise.
        var down_steps:=115
        var up_steps:=down_steps+15
        var total:=down_steps+up_steps
        var mid_down:=down_steps/2
        var mid_up:=down_steps+up_steps/2
        for k in total:
            var commands:=[]
            if k==0:commands=[["gear",1.],["flaps",1.],["canopy",1.],["landing_lights",1.],["airbrake",1.]]
            if k==down_steps:commands=[["gear",0.],["flaps",0.],["canopy",0.],["airbrake",0.]]
            var axes:={"yaw":1. if k<down_steps else -1.,"pitch":cos(k*.065),"roll":sin(k*.071)}
            var t:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","axes":axes,"buttons":commands,"steps":14})))
            check(t.get("ok",false),"stand rejected")
            for motor in t.own.motors:motor[1]=float(k)/float(maxi(1,total-1))
            sample(t)
            var g:=float(t.own.gear)
            min_gear=minf(min_gear,g)
            max_gear=maxf(max_gear,g)
            yaw=maxf(yaw,absf(t.own.servos[0][4]))
            if k in [0,10,mid_down,down_steps-1,mid_up,total-1]:
                await shot("gear-%03d"%k,Vector3(dist*.34,-dist*.35,-dist*.33),Vector3(0.,-scale_m*.03,-scale_m*.08))
            if k==down_steps-1:
                await _capture_orbit("land",dist)
                await _details("land")
            if k in [0,mid_down,total-1]:
                await shot("fin-%03d"%k,tail+Vector3(dist*.35,dist*.05,dist*.24),tail)
                await shot("exhaust-%03d"%k,Vector3(0.,scale_m*.015,dist*.61),Vector3(0.,-scale_m*.01,scale_m*.27))
            if k in [0,mid_down,total-1]:
                await shot("inlet-%03d"%k,face+Vector3(dist*.14,-scale_m*.03,-dist*.29),face)
        # Guarantee one explicit clean-cruise retracted pose with zero flap/brake/canopy.
        for _i in 24:
            var clean:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","axes":{"yaw":0.,"pitch":0.,"roll":0.},"buttons":[["gear",0.],["flaps",0.],["canopy",0.],["airbrake",0.]],"steps":14})))
            if clean.get("ok",false):
                sample(clean,"clean")
                min_gear=minf(min_gear,float(clean.own.gear))
                if float(clean.own.gear)<=.0005 and float(clean.own.surfaces[4])<=.001 and float(clean.own.surfaces[5])<=.001:break
        await _capture_orbit("clean",dist)
        await _details("clean")
        if not wing_panels.is_empty():
            for state in [["brake",0.,1.],["roll",1.,0.],["both",.5,1.]]:
                var out:Dictionary={}
                for _i in 12:
                    out=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","axes":{"yaw":0.,"pitch":0.,"roll":state[1]},"buttons":[["airbrake",state[2]]],"steps":24})))
                sample(out,"panels")
                await shot("panels-"+state[0],Vector3(.02,dist*.34,dist*.42),Vector3(0.,0.,scale_m*.03))
            for _i in 24:
                sim.exchange(JSON.stringify({"op":"stand","axes":{"yaw":0.,"pitch":0.,"roll":0.},"buttons":[["airbrake",0.]],"steps":14}))
        await shot("loaded-ventral",Vector3(-.28,-.825,-.63)*dist*.67,Vector3.ZERO)
        if model=="MiG-29A":
            await shot("loaded-main",Vector3(3.5,-3.83,-1.52),Vector3(1.96,-.06,-.22))
        if profiles[model].get("role","") not in ["liner","transport"]:
            if not stage.inspect(sim,{"loadout":3},model,0,profiles[model],"plan"):quit(3);return
            var neutral:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","steps":2})))
            sample(neutral,"bare")
            await shot("bare-ventral",Vector3(-.28,-.825,-.63)*dist*.67,Vector3.ZERO)
            var cx:float={"MiG-29A":1.95,"F-20":1.2,"F-15C":1.14,"J-7G":.75}.get(model,1.05)
            var cz:float=-.2 if model=="MiG-29A" else .63
            var focus_:=Vector3(cx,-.23,cz)
            await shot("bare-well",focus_+Vector3(1.62,-3.72,-1.25),focus_)
            await shot("bare-profile",focus_+Vector3(4.32,-1.12,-.61),focus_)
            await shot("bare-nadir",focus_+Vector3(.01,-4.63,-.003),focus_)
            if model=="F-15C":
                await shot("brake-closed",Vector3(1.43,4.7,-2.62),Vector3(0.,.91,-1.41))
            for power in [.5,1.]:
                var reached:=0.
                for i in 80:
                    var moved:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand","buttons":[["airbrake",1.]],"steps":3})))
                    sample(moved,"speedbrake")
                    reached=float(moved.own.surfaces[5])
                    if reached>=power-.003:break
                if model in ["F-15C","MiG-29A"]:check(reached>=power-.003,"brake stopped at "+str(reached))
                var spine:=Vector3(0.,1.2,-1.56) if model=="F-15C" else Vector3(.0,.2,4.2)
                if model in ["F-15C","MiG-29A"]:
                    await shot("brake-"+str(int(power*100)),spine+Vector3(2.5,2.16,3.1),spine)
                    if model=="F-15C" and power==1.:
                        await shot("brake-above",spine+Vector3(1.62,3.49,-2.41),spine)
                        await shot("brake-side",spine+Vector3(4.08,.55,.59),spine)
                        await shot("brake-inner",spine+Vector3(.84,.31,3.46),spine+Vector3(0.,.32,-.17))
        stage.rig.inspect(5)
        await shot("cutaway-sideR",Vector3(dist*.82,dist*.18,-dist*.20),Vector3.ZERO)
        stage.rig.inspect(0)
        check(min_gear<.01,"did not reach full gear retraction: "+str(min_gear))
        check(max_gear>.99,"did not reach full gear extension: "+str(max_gear))
        check(yaw>.045,"pedal test did not move the rudder")
        var req_labels:=["rudder","stabilator","gear swing","wheel","flap","aileron"]
        if profiles[model].plan.has("spoiler"):
            var panels:Array=profiles[model].plan.spoiler.panels
            req_labels.erase("aileron")
            req_labels.append("roll spoiler")
            check(not kinds.has("aileron") and raised_spoilers.size()==2*panels.size(),
                "incomplete spoiler roll travel "+str(raised_spoilers.size()))
        var followed:={}
        var wing_rows:Array=JSON.parse_string(FileAccess.get_file_as_string(data+"/spoilers.json")).types.get(model,{"panels":[]}).panels
        for item in wing_panels.values():
            followed[[item[0],item[1]]]=true
            # Some panels only open on the ground, which this stand is not.
            var panel:Dictionary=wing_rows[(int(item[1])-1)/2]
            check(item[2]>.1 or float(panel.roll)+float(panel.brake)==0.,"wing panel never rose")
        check(followed.size()==wing_panels.size(),"two wing panels follow the same one")
        if not wing_panels.is_empty():print(model," wing panels ",wing_panels.size())
        if not aileron_parts.is_empty():print(model," ailerons by segment ",aileron_parts.values())
        if model=="Su-15TM":
            req_labels.append_array(["landing lamp","inlet cowl","intake ramp","canopy hinge",
                "dorsal brake","brake cylinder","brake piston","front fan","variable nozzle"])
        if model=="Mirage-2000-5":
            req_labels.erase("stabilator")
            req_labels.append("leading edge")
            check(not kinds.has("stabilator"),"tailless delta has a separate horizontal tail")
        check_powerplant(profiles[model])
        for label in req_labels:
            check(kinds.has(label),"actuator missing "+label)
        for sign_ in [-1.,1.]:
            var f:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":{"aircraft":model,"scenario":0,"weather":0,"assist":false,"assistLevel":0}})))
            if not f.get("ok",false):
                # Liners are AI-only airframes, so the sim refuses a player start by design.
                check(not bool(profiles[model].get("player",false)) and str(f.get("error","")) in ["No player seat","AI-only seat","Not a player seat"],"cannot fly test case")
                break
            for k in 20:
                f=JSON.parse_string(sim.exchange(JSON.stringify({"op":"frame","steps":10,"axes":{"pitch":sign_*.85,"roll":.21,"yaw":.46,"throttle":.88}})))
                sample(f,"flight")
                range_.x=minf(range_.x,f.state.nz)
                range_.y=maxf(range_.y,f.state.nz)
                if k in [6,14]:
                    await shot(("pull" if sign_>0. else "push")+str(k),Vector3(dist*.46,-dist*.23,dist*.63),Vector3.ZERO)
                if k==14:await _details("pull" if sign_>0. else "push")
        motion.close()
        print(model," poses ",frames," gear[",min_gear,",",max_gear,"] joints ",kinds.keys()," rudder ",yaw," g ",range_," bearing slip m ",max_slip)
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
