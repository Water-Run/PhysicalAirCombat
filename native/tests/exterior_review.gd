# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run after tools/exterior_check.py --prepare. This is a frozen-pose
## visual comparison. No physics step occurs between the three lamp frames.
## Optional --series before / --series after matches the Python command.
const STUDIO=preload("res://bay.gd")
const MODELS=["F-20","MiG-29A","F-5A","J-7G","B737-800","F-15C","J-12","A340-313"]
const VIEWS={"top":Vector3.UP,"above-left":Vector3(-.68,1.,-.34),"above-right":Vector3(.68,1.,-.34),"bottom":Vector3.DOWN,"oblique-left":Vector3(-.68,-1.,-.34),"oblique-right":Vector3(.68,-1.,-.34)}
var stage:=STUDIO.new()
var sim:RefCounted
var data:=ProjectSettings.globalize_path("res://../data")
var folder:=ProjectSettings.globalize_path("res://../build/pictures/exterior/")
var output:String
var series:=""
var distance_m:float
var packet:Dictionary
var failed:=false

func _initialize()->void:
    sim=ClassDB.instantiate("FlightRuntime")
    if sim==null or not sim.open(data):
        quit(2)
        return
    root.add_child(stage)
    call_deferred("run")

func fail(reason:String)->void:
    failed=true
    push_error("exterior_review: "+reason)

func lights(enabled:bool)->int:
    var p:Dictionary=packet.own.duplicate(true)
    p.lamps=enabled
    stage.rig.pose(p,float(packet.state.time),packet.state)
    var count:=0
    for action in stage.rig.actuators:
        if action.label!="lamp":continue
        for child in action.node.get_children():
            if child is OmniLight3D and child.is_visible_in_tree() and child.light_energy>0.:
                count+=1
    return count

func shot(label:String,aim:Vector3,from:Vector3,span:float)->void:
    var camera:=stage.camera
    camera.keep_aspect=Camera3D.KEEP_HEIGHT
    camera.set_orthogonal(span,.02,4.*distance_m)
    var up:=Vector3.FORWARD if absf(from.y)>.999 and is_zero_approx(from.x) else Vector3.UP
    camera.look_at_from_position(aim+from.normalized()*distance_m,aim,up)
    stage.repaint()
    for _frame in 4:await RenderingServer.frame_post_draw
    var picture:=stage.get_texture().get_image()
    if picture==null or picture.get_size()!=stage.size or picture.save_png(output+label+".png")!=OK:
        fail("cannot save "+output+label)

func inspect_model(id:String,chart:Dictionary)->void:
    output=folder+id+"/"
    if not series.is_empty():output+=series+"/"
    var plan:Variant=JSON.parse_string(FileAccess.get_file_as_string(output+"plan.json"))
    if not (plan is Dictionary) or plan.get("id","")!=id:
        fail(id+" missing or incorrect plan")
        return
    var width:=int(plan.pixels)
    stage.size=Vector2i(width,width)
    if not stage.inspect(sim,{"loadout":0},id,0,chart,"plan"):
        fail(id+" cannot open stand")
        return
    packet=stage.frame
    if packet.own.id!=id or float(packet.own.gear)>=.01 or float(packet.own.legs.max())>=.01 or float(packet.own.canopy)>=.01:
        fail(id+" expected closed canopy and retracted gear")
        return
    stage.rig.load_field(sim.skin_field(0))
    var lo:=Vector3(plan.low[0],plan.low[1],plan.low[2])
    var hi:=Vector3(plan.high[0],plan.high[1],plan.high[2])
    var centre:=(hi+lo)*.5
    var reach:=(hi-lo).length()
    distance_m=reach*.65+3.
    var off:=lights(false)
    await shot("front",centre,Vector3.FORWARD,maxf(hi.x-lo.x,hi.y-lo.y)*1.09)
    for angle in VIEWS:
        await shot(angle,centre,VIEWS[angle],reach*1.06)
    await shot("rear",centre,Vector3.BACK,maxf(hi.x-lo.x,hi.y-lo.y)*1.09)
    await shot("port",centre,Vector3.LEFT,(hi.z-lo.z)*1.09)
    await shot("starboard",centre,Vector3.RIGHT,(hi.z-lo.z)*1.09)
    for leg in plan.bays:
        var pos:=Vector3(leg.centre[0],leg.centre[1],leg.centre[2])
        for angle in VIEWS:
            await shot("bay-%d-%s"%[leg.leg,angle],pos,VIEWS[angle],float(leg["size"]))
    var on:=0
    for i in plan.ports.size():
        var port:Dictionary=plan.ports[i]
        var aim:=Vector3(port.profile[0],port.profile[1],centre.z)
        for tag in ["off","on","repeat"]:
            var active:=lights(tag=="on")
            if tag=="on":
                on=active
                if active==0:fail(id+" no active navigation light")
            elif active!=0:
                fail(id+" navigation light still on")
            await shot("intake-%d-%s"%[i,tag],aim,Vector3.FORWARD,float(port["size"]))
    if id=="F-15C":
        if not stage.inspect(sim,{"loadout":3},id,0,chart,"guide"):
            fail("could not inspect clean F-15C")
            return
        stage.choose_backdrop(3)
        var target:=Vector3(0.,1.38,-6.07)
        await shot("cabin-rim",target,Vector3(-.963,.02,-.17),4.83)
        await shot("cabin-frame",target,Vector3(-.77,.61,.33),4.85)
        await shot("tail-plan",Vector3(0.,.21,5.45),Vector3.UP,10.)
        await shot("wing-cut",Vector3(5.477,.12,2.54),Vector3(.34,.92,-.083),4.625)
        await shot("lip-aft",Vector3(-1.066,.11,-4.623),Vector3(-.54,.617,-.632),3.86)
        var fraction:=0.
        for goal in [.48,1.]:
            for k in 768:
                var stepped:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"stand",
                    "steps":2,"buttons":[["canopy",1.]] if k==0 else []})))
                fraction=stepped.own.canopy
                if fraction>=goal-.002:
                    stage.frame=stepped
                    stage.rig.pose(stepped.own,stepped.state.time,stepped.state)
                    break
            if fraction<goal-.002:
                fail("canopy stalled")
                return
            await shot("hood-%03d"%roundi(100.*goal),target+Vector3.UP*.46,Vector3(-.944,.139,.219),4.92)
        await shot("bay-5",Vector3(.0,.927,-5.398),Vector3(.477,.71,-.126),2.59)
        stage.choose_backdrop(2)
    if id=="J-12":
        if not stage.inspect(sim,{"loadout":3},id,0,chart,"guide"):
            fail("could not inspect clean J-12")
            return
        stage.choose_backdrop(3)
        await shot("profile-clean",Vector3(0.,.68,-.992),Vector3.LEFT,12.98)
        await shot("wing-fence",Vector3(-2.45,.014,.257),Vector3(-1.,.328,-.525),2.76)
        await shot("nose-145",Vector3(0.,.135,-4.71),Vector3(-.715,.214,-.71),3.93)
        await shot("pressure-rail",Vector3(0.,.637,-3.217),Vector3(-1.,.271,-.197),2.92)
        await shot("inlet-axis",Vector3(0.,.035,-5.497),Vector3.FORWARD,1.29)
        await shot("three-quarter",Vector3(0.,.386,-.473),Vector3(-.72,.415,-.709),10.61)
        await shot("empennage",Vector3(.0,.584,3.469),Vector3(-.875,.31,.72),4.9)
        stage.rig.inspect(5)
        await shot("core",Vector3(0.,.174,-.397),Vector3(-.92,.23,-.15),11.94)
        stage.rig.inspect(0)
        stage.choose_backdrop(2)
    if id=="J-7G":
        # Compare the actual clean silhouette with the underside in three
        # projections. Stores in side elevation can obscure a shallow fin.
        if not stage.inspect(sim,{"loadout":3},id,0,chart,"guide"):
            fail("could not inspect clean J-7G")
            return
        stage.choose_backdrop(3)
        await shot("profile-clean",Vector3(0.,.67,-.94),Vector3.LEFT,15.78)
        var aim:=Vector3(0.,-.49,3.58)
        await shot("keel-port",aim,Vector3.LEFT,4.13)
        await shot("keel-aft",aim,Vector3(-.78,-.42,.59),4.28)
        await shot("keel-below",aim,Vector3.DOWN,4.12)
        await shot("windshield",Vector3(0.,.7,-3.89),Vector3(-.94,.17,-.25),2.87)
        stage.rig.inspect(5)
        await shot("core",Vector3(0.,.16,-.43),Vector3(-.96,.23,-.17),13.79)
        stage.rig.inspect(0)
        stage.choose_backdrop(2)
    if id=="B737-800":
        var rig=stage.rig
        if rig.overhead.size()<50:fail("passenger banks missing")
        var deployed:Dictionary=packet.own.duplicate(true)
        deployed.oxygenMasks=true
        deployed.maskDrop=[.05,-.571,.07]
        rig.inspect(5)
        rig.pose(deployed,1.,packet.state)
        if rig.masks==null or rig.masks.deployed<150:fail("missing cabin equipment")
        await shot("cabin-masks",Vector3(.91,.71,1.1),Vector3(1.,-.09,.22),3.54)
        var damaged:=sim.skin_field(0) as PackedFloat32Array
        for i in range(52,64):
            for j in 4:damaged[4*i+j]=65535.
        var before:int=rig.masks.deployed
        rig.load_field(damaged)
        rig.pose(deployed,1.1,packet.state)
        if rig.masks.deployed>=before or rig.masks.deployed<1:fail("unsupported mask row")
        rig.load_field(sim.skin_field(0))
        rig.pose(packet.own,0.,packet.state)
        if rig.masks.visible or rig.masks.deployed>0:fail("cabin equipment persisted on rewind")
        rig.inspect(0)
        # Same camera and ground datum. Compare the loaded mesh and both
        # retracted and extended main gear without changing the flight plan.
        var last_y:=0.
        var last_stroke:=0.
        stage.choose_backdrop(1)
        for n in 2:
            var fuel:=float(n)
            if not stage.inspect(sim,{"loadout":3,"fuel":fuel},id,0,chart,"hangar"):
                fail("cannot open parked aircraft")
                return
            for step in 30:
                stage.frame=JSON.parse_string(sim.exchange('{"op":"stand","steps":48}'))
            var pose:Dictionary=stage.frame.own
            rig.load_field(sim.skin_field(0))
            rig.pose(pose,stage.frame.state.time,stage.frame.state)
            var stroke:float=pose.compression[1]
            var end_y:float=pose.rails[0][-5]*.0001
            if n>0 and (absf(end_y-last_y+.10)>.008 or stroke<=last_stroke):
                fail("wrong load response on parked aircraft")
            if absf(stage.platform.position.y+chart.contact_m[0]-stroke)>.001:
                fail("wheels do not coincide with the floor")
            last_stroke=stroke
            last_y=end_y
            var tag:="empty" if n==0 else "full"
            var offset:=stage.platform.position.y
            var datum:=Vector3(0,offset,0)
            await shot(tag+"-nose",datum+Vector3(0,4.5,0),Vector3.FORWARD,38.5)
            await shot(tag+"-pod",datum+Vector3(-4.4,1.72,-2.6),Vector3(-.29,.048,-1.),5.04)
            await shot(tag+"-tip",datum+Vector3(-15.2,4.26,5.5),Vector3.FORWARD,6.58)
            print("737 ",tag," strut compression ",stroke," m, wing offset ",end_y," m")
        stage.choose_backdrop(2)
    if failed:return
    var receipt:=FileAccess.open(output+"capture.json",FileAccess.WRITE)
    if receipt==null:
        fail(id+" cannot save capture metadata")
        return
    receipt.store_string(JSON.stringify({"id":id,"run":plan.run,"gear":packet.own.gear,
        "tick":packet.tick,"off":off,"on":on,"pixels":width}))
    receipt.close()
    print(id," exterior review: ",plan.ports.size()," inlets, ",plan.bays.size()," bays, ",on," lights on")

func run()->void:
    stage.choose_backdrop(2)
    stage.use_taa=false
    stage.mesh_lod_threshold=0.
    var profiles:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(data+"/fleet.json"))
    var models:=OS.get_cmdline_user_args()
    var index:=models.find("--series")
    if index>=0:
        if index+1>=models.size():
            quit(2)
            return
        series=models[index+1]
        if RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$").search(series)==null:
            quit(2)
            return
        models.remove_at(index+1)
        models.remove_at(index)
    if models.is_empty():models=PackedStringArray(MODELS)
    for id in models:
        if not MODELS.has(id) or not profiles.has(id):
            fail("unknown inspection model "+id)
            break
        await inspect_model(id,profiles[id])
        if failed:break
    stage.free()
    sim.close()
    await process_frame
    quit(1 if failed else 0)
