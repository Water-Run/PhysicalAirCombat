# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## Repeatable in-game display views. Capture on a private viewport using
## flight, off-axis eye, gear, bank and power-off states.
const MODEL="Mirage-2000-5"
var rig:RIG
var failed:=false

func require(ok:bool,why:String)->void:
    if not ok:
        push_error(why)
        failed=true

func sample(data:Dictionary)->Dictionary:
    var f:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(data)))
    require(f.get("ok",false),str(f.get("error","runtime failure")))
    if f.has("own"):
        rig.load_field(simulator.skin_field(0))
        rig.pose(f.own,f.state.time,f.state)
    return f

func vtm_pixels()->PackedByteArray:
    # Test the phosphor, rather than the bright specular rim. All three
    # parallel views share this inner region of the actual aperture.
    var image:=stage.get_texture().get_image()
    var mask:=PackedByteArray()
    for y in range(501,731):
        for x in range(874,1046):
            var c:=image.get_pixel(x,y)
            mask.append(int(c.g-c.r>.118 and c.g-c.b>.059 and c.g>.37))
    return mask

func check_parallel(central:PackedByteArray,offset:PackedByteArray)->void:
    var union_:=0
    var shared:=0
    for i in central.size():
        union_+=central[i]|offset[i]
        shared+=central[i]&offset[i]
    var overlap:=float(shared)/maxi(union_,1)
    print("VTM common phosphor ",shared," / ",union_," = ",overlap)
    require(shared>500 and overlap>.9,"VTM angular image moved with the lens or was not illuminated")

func shoot()->void:
    if DisplayServer.get_name()=="headless":quit(2);return
    var tag:="mirage" if models.is_empty() else models[0]
    if not tag.is_valid_filename():quit(3);return
    base+=tag+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(4);return
    rig=RIG.new()
    stage.add_child(rig)
    preload("res://tests/every_seat.gd").unlock()
    if not rig.open(MODEL,true):quit(5);return
    stage.size=Vector2i(1920,1152)
    camera.cull_mask=1|4
    light.directional_shadow_max_distance=3.
    light.rotation_degrees=Vector3(-61.,-21.,0.)
    rig.inside(true)
    rig.position=-rig.eye
    var cfg:={"aircraft":MODEL,"loadout":0,"fuel":.75,"weather":0,"scenario":0,
        "assist":false,"assistLevel":0,"physicsHz":480,"seed":2046}
    sample({"op":"start","config":cfg})
    var f:=sample({"op":"frame","steps":168})
    var deck=rig.flight_deck
    require(deck.mirage_panel and deck.displays.size()==4,"2000-5 display panels")
    require(deck.needles.size()==10,"analogue backups")
    var brake:Node3D
    for part in deck.moving:
        if part.label=="speed brake lever":brake=part.node
        require(part.label!="flap selector","the delta has no separate flap selector")
    require(brake!=null,"missing brake control")
    require(deck.luminous!=null and deck.luminous.visible,"collimated HUD")
    var blocks:={}
    var high_count:=0
    for m in deck.displays:
        blocks[m.get_shader_parameter("screen_rect")]=true
        if m.shader.resource_path=="res://shaders/mirage_hld.gdshader":
            high_count+=1
            var aperture:Vector2=m.get_shader_parameter("aperture_m")
            var observer:Vector3=m.get_shader_parameter("reference_eye")
            require(aperture.x>.13 and aperture.y>.11 and observer.z>.45,"invalid head-level optical geometry")
            require(m.get_shader_parameter("screen_rect")==Vector4(0.,1./3.,.5,1./3.),"wrong head-level panel binding")
    require(high_count==1,"expected one collimated VTM, three direct-view displays")
    require(blocks.size()==4,"overlapping display bindings")
    await snap(tag+"-pilot",Vector3.ZERO,Vector3(0.,-.156,-1.),64.)
    await snap(tag+"-dashboard",Vector3(0.,-.031,.024),Vector3(0.,-.37,-.574),55.)
    await snap(tag+"-sight",Vector3.ZERO,Vector3(0.,-.031,-1.),29.)
    await snap(tag+"-left",Vector3(.025,.012,.016),Vector3(-.369,-.387,-.254),69.)
    await snap(tag+"-right",Vector3(-.012,.018,.009),Vector3(.342,-.442,-.221),66.)
    await snap(tag+"-stick",Vector3(0.,-.061,0.),Vector3(0.,-.561,-.328),61.)
    if not models.has("quick"):
        await snap(tag+"-fuel",Vector3(.077,-.181,-.13),Vector3(.242,-.357,-.49),58.)
        await snap(tag+"-avionics",Vector3(-.077,-.181,-.13),Vector3(-.232,-.357,-.49),56.)
        await snap(tag+"-aperture",Vector3(.067,.006,.015),Vector3(0.,-.037,-.548),32.)
        # Parallel rather than toed-in views: the VTM image should remain
        # collimated as the physical aperture moves across the visual field.
        var bundle:Array[PackedByteArray]=[]
        for side:int in [-1,0,1]:
            var eye:=Vector3(.032*side,0.,0.)
            await snap(tag+"-optic-"+str(side),eye,eye+Vector3(0.,-.212,-.53),34.)
            bundle.append(vtm_pixels())
        check_parallel(bundle[1],bundle[0])
        check_parallel(bundle[1],bundle[2])
        await snap(tag+"-over-shoulder",Vector3(.037,0.,-.071),Vector3(-.447,-.11,.613),66.)
        # Change each transducer independently. Go backwards in time
        # after each injection, as a replay seek would, to check recovery.
        for channel in ["gyroReady","airData"]:
            var degraded:Dictionary=f.state.duplicate(true)
            degraded[channel]=false
            if degraded.has("indicated"):degraded.indicated[channel]=false
            degraded.time+=.066
            rig.pose(f.own,degraded.time,degraded)
            var lamp:Vector4=deck.warning_strip["GYRO" if channel=="gyroReady" else "AIR"].get_instance_shader_parameter("hot")
            require(not deck.instrument.s[channel] and lamp.w>0.,"missing "+channel+" fault")
            await snap(tag+"-lost-"+channel,Vector3.ZERO,Vector3(0.,-.259,-.612),57.)
            rig.pose(f.own,f.state.time,f.state)
            require(deck.instrument.s[channel],"failed to restore "+channel+" on reverse seek")
        var extended:Dictionary=f.state.duplicate(true)
        extended.airbrake=1.
        extended.time+=.071
        rig.pose(f.own,extended.time,extended)
        require(brake!=null and absf(brake.rotation.x-.83)<.001,"brake lever travel")
        rig.pose(f.own,f.state.time,f.state)
        for j in 15:
            f=sample({"op":"frame","steps":40,"axes":{"roll":.371,"pitch":.082,"yaw":.017,"throttle":.672}})
        await snap(tag+"-bank",Vector3.ZERO,Vector3(0.,-.184,-1.),61.)
        f.state.powered=false
        f.own.panelLights=false
        rig.pose(f.own,f.state.time,f.state)
        require(not deck.luminous.visible,"unpowered projection remained on")
        await snap(tag+"-unpowered",Vector3(0.,0.,.019),Vector3(0.,-.277,-.612),59.)
        var dark:Image=deck.sheet.get_texture().get_image()
        var remaining:=0
        for y in range(0,1024,6):
            for x in range(0,1024,6):
                if dark.get_pixel(x,y).v>.12:remaining+=1
        require(remaining==0,"a powered display persisted on the unpowered bus")
    print("Mirage cockpit ",deck.displays.size()," displays, ",deck.needles.size()," needles, ",deck.moving.size()," physical controls")
    rig.free()
    simulator.close()
    quit(1 if failed else 0)
