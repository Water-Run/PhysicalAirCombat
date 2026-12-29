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
    require(deck.luminous!=null and deck.luminous.visible,"collimated HUD")
    var blocks:={}
    for m in deck.displays:blocks[m.get_shader_parameter("screen_rect")]=true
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
        await snap(tag+"-over-shoulder",Vector3(.037,0.,-.071),Vector3(-.447,-.11,.613),66.)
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
