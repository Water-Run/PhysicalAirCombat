# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Local development comparison. Original results are never overwritten.
## The live rerun is deliberately separate from normal result playback.
const TAPE=preload("res://flight_tape.gd")
const RIG=preload("res://rig.gd")
const STUDIO=preload("res://bay.gd")
const INSPECT=preload("res://inspection.gd")
var record:=TAPE.new()
var sim:RefCounted
var studio:STUDIO
var output:=ProjectSettings.globalize_path("res://../local/diagnostics/")
var flags:=OS.get_cmdline_user_args()
var failed:=false

func _initialize()->void:
    DirAccess.make_dir_recursive_absolute(output)
    if flags.size()<2 or not record.load_index(flags[0]):
        push_error("Provide a flight tape and target tick")
        quit(2)
        return
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(ProjectSettings.globalize_path("res://../data")):
        quit(3)
        return
    call_deferred("run")

func report(label_:String,f:Dictionary,field:PackedFloat32Array)->void:
    print(label_,"  tick ",f.tick," links ",f.state.broken," integrity ",f.state.integrity,
        " part count ",f.members.size()," cells ",field.size())
    for m in f.members:
        if m.health<.99 or m.voids>0:
            print(int(m.id),"  solid ",m.health," attachment ",m.mount," plastic ",m.fatigue,
                " voids ",m.voids," lost ",m.lostSkin," strain ",m.volumetric)
    if "no-render" in flags:return
    var craft:RIG=studio.rig
    craft.restore_structure()
    craft.load_field(field)
    craft.pose(f.own,float(f.tick)/120.,f.state)
    for kind in ["aft","oblique","underside"]:
        var eye:Vector3={"aft":Vector3(4.,2.4,13.),"oblique":Vector3(-8.1,9.3,6.3),"underside":Vector3(-4.,-7.3,.7)}[kind]
        var aim:Vector3={"aft":Vector3(0.,.12,3.6),"oblique":Vector3(0.,0.,1.9),"underside":Vector3(0.,-.2,-.7)}[kind]
        studio.camera.look_at_from_position(eye,aim,Vector3.UP)
        studio.camera.set_perspective(36.,.014,160.)
        studio.render_target_update_mode=SubViewport.UPDATE_ALWAYS
        for j in 5:await RenderingServer.frame_post_draw
        studio.get_texture().get_image().save_png(output+label_+"-"+kind+".png")

func run()->void:
    var last:=record.at_tick(int(flags[1]))
    var saved:=record.result(last)
    var cfg:Dictionary=record.header.config
    for key in ["scenario","weather","runway","seed","players","loadout","reliability","assistLevel","wearMode"]:
        if cfg.has(key):cfg[key]=int(cfg[key])
    if cfg.has("stations"):cfg.stations=cfg.stations.map(func(index):return int(index))
    if cfg.has("wind_north") and not cfg.has("pressure_msl"):cfg["pressure_msl"]=cfg.get("pressure",1013.25)
    if "no-render" not in flags:
        studio=STUDIO.new()
        root.add_child(studio)
        studio.size=Vector2i(1320,810)
        var catalog=JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://../data/fleet.json")))
        if not studio.inspect(sim,{"loadout":0},cfg.aircraft,0,catalog[cfg.aircraft],"stores"):
            quit(4)
            return
        studio.choose_backdrop(2)
        studio.size=Vector2i(1320,810)
    await report("record",saved.frame,saved.frame.recorded_fields[0])
    var live:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":cfg})))
    var mismatch:=-1
    var last_change:=0
    for i in range(1,last+1):
        var row:=record.result(i)
        var req:Dictionary=row.input
        if i==last:req["archive"]=true
        var result:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify(req,"",false,true)))
        if not result.get("ok",false):quit(5);return
        if mismatch<0:
            for key in row.frame.own:
                if result.own.has(key) and result.own.get(key)!=row.frame.own[key]:
                    mismatch=i
                    print("first changed channel ",key)
                    break
        if result.state.broken!=live.state.broken:last_change=i
        live=result
    print("first difference ",mismatch," last fracture ",last_change)
    await report("rerun",live,sim.skin_field(0))
    sim.close()
    if is_instance_valid(studio):studio.free()
    await process_frame
    quit(1 if failed else 0)
