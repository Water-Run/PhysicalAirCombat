# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://tests/stand.gd"
## The Su-15TM uses a monocular rear-view mount on the moving canopy,
## circular instruments and an illuminated reflector. Check the aircraft's
## own meshes, power bus, actuator trim and pilot eye on rendered frames.
const TYPE:="Su-15TM"
const MIRRORS=preload("res://mirrors.gd")
var rig:RIG
var mirrors:MIRRORS
var failed:=0
var samples:=0
var worst_pointer:=0.
var worst_slider:=0.

func check(condition:bool,report:String)->void:
    if condition:return
    failed+=1
    if failed<12:push_error(TYPE+" "+report)

func read(packet:Dictionary)->Dictionary:
    var f:Dictionary=JSON.parse_string(simulator.exchange(JSON.stringify(packet)))
    if not f.get("ok",false):
        check(false,str(f))
        return f
    if f.has("own"):
        rig.load_field(simulator.skin_field(0))
        rig.pose(f.own,f.state.time,f.state)
        samples+=1
        verify(f)
    return f

func verify(f:Dictionary)->void:
    var deck=rig.flight_deck
    var s:Dictionary=f.state
    var own:Dictionary=f.own
    var displayed:=s.duplicate()
    if s.has("indicated"):displayed.merge(s.indicated,true)
    check(s.crew.size()==1 and s.engines.size()==2 and s.rounds==0,"seat or powerplant")
    check(own.legs.size()==3 and own.flapJets.size()==2,"gear or flap lines")
    check(deck.flagon_panel and deck.metric and deck.instrument.russian,"wrong units")
    check(deck.displays.size()==3 and deck.needles.size()==25,"instrument count")
    check(deck.warning_strip.size()==26,"annunciators")
    check(deck.luminous!=null and deck.luminous.visible==(s.powered and not bool(own.end)),"reflector power")
    var names:={}
    for hand in deck.needles:
        var d:Dictionary=hand.dial
        var key:String=d.key+str(hand.minor)
        check(not names.has(key),"duplicate "+key)
        names[key]=true
        var expected:=float(deck.value(d,displayed,own,hand.minor))
        if not d.mech and not s.powered:check(is_equal_approx(expected,float(d.lo)),"unpowered "+key)
        if s.powered:
            match d.key:
                "ias":check(absf(expected-float(displayed.cas)*.036)<.001,"airspeed units")
                "alt":check(absf(expected-(5.+float(displayed.altitude)*(.001 if hand.minor else .01)))<.001,"altimeter")
                "rpm0","rpm1":
                    var engine:Dictionary=s.engines[0 if d.key=="rpm0" else 1]
                    check(absf(expected-(engine.n1 if hand.minor else engine.n2))<.01,"tachometer "+key)
                "egtPair":check(absf(expected-s.engines[1 if hand.minor else 0].egt*.01)<.001,"exhaust "+key)
                "flaps":check(absf(expected-rad_to_deg(own.servos[1 if hand.minor else 0][0]))<.001,"flap indicator")
        var error:=absf(wrapf(float(hand.angle)-hand.node.rotation.z,-PI,PI))
        worst_pointer=maxf(worst_pointer,error)
        check(error<.0002,"detached pointer "+key)
    var old:Node3D
    var external:Node3D
    for m in deck.moving:
        if m.label=="canopy arch":old=m.node
        if m.label=="stick pivot":
            check(absf(m.node.rotation.x-float(s.column[1])*.266)<.0001,"pitch column")
            check(absf(m.node.rotation.z+float(s.column[0])*.284)<.0001,"roll column")
        if m.label=="throttle lever":
            check(absf(m.node.rotation.x-(.454-s.engines[m.engine].lever*.93))<.0001,"power lever")
    for m in rig.actuators:
        if m.label=="canopy hinge":external=m.node
    if old!=null and external!=null:
        var gap:=old.global_position.distance_to(external.global_position)
        worst_slider=maxf(worst_slider,gap)
        check(gap<.0001,"cockpit / exterior canopy mismatch")
        var guide:Dictionary=external.get_meta("motion")
        check(is_equal_approx(float(guide.release_guide[2]),1.097),"wrong slide travel")
        if mirrors.panels.size()==1:
            var mirror:Node3D=mirrors.panels[0].carrier
            check(old.is_ancestor_of(mirror),"mirror left on fixed arch")
    else:check(false,"missing sliding canopy")

func view(label:String,from:Vector3,to:Vector3,fov:float)->void:
    camera.set_perspective(fov,.021,160.)
    camera.look_at_from_position(from,to,Vector3.UP)
    for i in 8:
        mirrors.sync(camera,.0625)
        await RenderingServer.frame_post_draw
    await snap("flagon-"+label,from,to,fov)

func shoot()->void:
    if DisplayServer.get_name()=="headless" or models.is_empty() or not models[0].is_valid_filename():quit(2);return
    base+=models[0]+"/"
    DirAccess.make_dir_recursive_absolute(base)
    simulator=ClassDB.instantiate("FlightRuntime")
    if simulator==null or not simulator.open(ProjectSettings.globalize_path("res://../data")):quit(3);return
    rig=RIG.new()
    stage.add_child(rig)
    preload("res://tests/every_seat.gd").unlock()
    if not rig.open(TYPE,true):quit(4);return
    stage.size=Vector2i(1920,1152)
    camera.cull_mask=1|4
    light.directional_shadow_max_distance=4.8
    light.rotation_degrees=Vector3(-47.,-18.,-9.)
    rig.inside(true)
    rig.position=-rig.eye
    mirrors=MIRRORS.new()
    rig.flight_deck.add_child(mirrors)
    mirrors.open(TYPE)
    check(mirrors.panels.size()==1,"expected centre mirror")
    var common:={"aircraft":TYPE,"weather":0,"fuel":.75,"scenario":0,"runway":2,"loadout":3,
        "assist":false,"assistLevel":0,"physicsHz":480,"seed":1516}
    var f:=read({"op":"start","config":common})
    f=read({"op":"frame","steps":192})
    var deck=rig.flight_deck
    var regions:={}
    for material in deck.displays:regions[material.get_shader_parameter("screen_rect")]=true
    check(regions.size()==3,"duplicate screens")
    await view("pilot",Vector3.ZERO,Vector3(.0,-.172,-1.),62.)
    await view("panel",Vector3(0.,-.037,.031),Vector3(.0,-.314,-.605),54.)
    await view("tube",Vector3(.042,-.094,-.147),Vector3(.066,-.134,-.649),31.)
    await view("reticle",Vector3.ZERO,Vector3(.0,-.01,-1.),29.)
    await view("left",Vector3(.023,0.,-.031),Vector3(-.357,-.394,-.202),67.)
    await view("right",Vector3(-.032,.019,-.047),Vector3(.379,-.479,-.22),63.)
    if not models.has("quick"):
        await view("stick",Vector3(.046,-.077,.026),Vector3(.0,-.561,-.324),58.)
        await view("gauges",Vector3(-.108,-.196,-.31),Vector3(-.102,-.324,-.71),56.)
        await view("temperature",Vector3(.138,-.198,-.27),Vector3(.186,-.393,-.711),48.)
        await view("offaxis",Vector3(.084,.016,.011),Vector3(.0,-.027,-.541),31.)
        await view("shoulder",Vector3(-.056,.0,-.078),Vector3(-.478,-.133,.565),64.)
        await view("mirror",Vector3.ZERO,Vector3(.0,.111,-.395),34.)
        if mirrors.panels.size()==1:
            var mirror:Dictionary=mirrors.panels[0]
            var home:Transform3D=mirror.carrier.transform
            check(mirror.was_visible,"no reflection in range")
            mirrors.set_folded(true)
            await view("folded",Vector3.ZERO,Vector3(.0,.111,-.395),34.)
            check(mirrors.travel>.999 and home.basis.z.dot(mirror.carrier.basis.z)<0.,"fold")
            mirrors.reset()
            await view("returned",Vector3.ZERO,Vector3(.0,.069,-.395),36.)
            check(home.is_equal_approx(mirror.carrier.transform),"reopening drifted")
        for j in 24:
            f=read({"op":"frame","steps":24,"axes":{"roll":.364,"pitch":.061,"yaw":.03,"throttle":.684}})
        await view("bank",Vector3.ZERO,Vector3(.0,-.196,-1.),61.)
    var cold:=common.duplicate()
    cold.scenario=1
    f=read({"op":"start","config":cold})
    check(not f.state.powered and f.own.canopy>.99,"cold / open start")
    await view("cold",Vector3.ZERO,Vector3(.0,-.322,-.661),60.)
    await view("open-rail",Vector3(.023,.01,-.049),Vector3(-.353,.018,.394),69.)
    f=read({"op":"frame","steps":36,"buttons":[["canopy",0.],["power",1.]]})
    for i in 13:
        f=read({"op":"frame","steps":80})
    check(f.state.powered and f.own.canopy>.2 and f.own.canopy<.8,"half travel under bus power")
    await view("sliding",Vector3.ZERO,Vector3(-.313,.029,-.078),70.)
    for i in 15:f=read({"op":"frame","steps":80})
    check(f.own.canopy<.001,"closure")
    await view("battery",Vector3.ZERO,Vector3(.0,-.349,-.554),62.)
    print(TYPE," deck checks ",samples," frames, hands ",deck.needles.size()," displays ",deck.displays.size(),
        " actuators ",deck.moving.size()," lamps ",deck.warning_strip.size()," mirror ",mirrors.panels.size(),
        " hand rad ",worst_pointer," hood m ",worst_slider," errors ",failed)
    rig.free()
    simulator.close()
    quit(1 if failed else 0)
