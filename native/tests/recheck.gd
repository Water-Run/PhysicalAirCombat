# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Re-evaluate archived input without modifying any tape. Separate the first
## motion delta from changes to the structural solution and event history.
const TAPE=preload("res://flight_tape.gd")
var sim:RefCounted

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.size()<2 or not args[0].is_valid_filename() or args[0] in [".",".."]:quit(2);return
    var root:=ProjectSettings.globalize_path("res://../local/diagnostics/").path_join(args[0])
    DirAccess.make_dir_recursive_absolute(root)
    sim=ClassDB.instantiate("FlightRuntime")
    if not sim.open(ProjectSettings.globalize_path("res://../data")):quit(2);return
    var failed:=false
    for n in range(1,args.size()):
        var file:=args[n]
        if not check(file,root.path_join(file.get_file().get_basename()+".jsonl")):failed=true
    sim.close()
    quit(1 if failed else 0)

func values(f:Dictionary)->Dictionary:
    var s:Dictionary=f.state
    var systems:={}
    for key in ["powered","volts","current","generated","pressure","reserveL","feed","gearDown","electrical","hydraulics"]:
        if s.has(key):systems[key]=s[key]
    if f.own.has("legs"):systems["legs"]=f.own.legs
    return {"nz":s.nz,"q":s.qbar,"speed":s.tas,"angles":f.own.angles,"height":s.altitude,
        "mass":s.mass,"fuel":s.fuel,"health":s.integrity,"broken":s.broken,"end":f.own.end,
        "systems":systems,
        "shards":f.wreckage.size(),"loose":f.debris.size(),"loads":s.get("sectionLoads",[]),
        "events":f.events.map(func(e):return [e.key,e.part,e.get("fraction",0.)])}

func check(filename:String,output:String)->bool:
    var tape:=TAPE.new()
    if not tape.load_index(filename) or tape.header.get("stream","physics")!="physics":return false
    var cfg:Dictionary=tape.header.config.duplicate(true)
    for key in ["scenario","weather","runway","seed","weatherSeed","players","loadout","reliability","assistLevel","wearMode","physicsHz","day","sandbox","testWeapon","testDirection"]:
        if cfg.has(key):cfg[key]=int(cfg[key])
    cfg["physicsHz"]=int(tape.header.hz)
    if cfg.has("stations"):cfg.stations=cfg.stations.map(func(x):return int(x))
    if cfg.has("wind_north") and not cfg.has("pressure_msl"):cfg["pressure_msl"]=cfg.get("pressure",1013.25)
    var result:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":cfg},"",false,true)))
    if not result.get("ok",false):push_error(str(result.get("error","start rejected")));return false
    var out:=FileAccess.open(output,FileAccess.WRITE)
    if out==null:return false
    var first_motion:=-1
    var first_structure:=-1
    var first_event:=-1
    var first_system:=-1
    var first_channel:=""
    for i in tape.index.size():
        var row:=tape.result(i)
        if row.is_empty():return false
        var prev:Dictionary=row.frame
        if i>0:
            result=TAPE.rerun_step(sim,row)
        if not result.get("ok",false) or result.tick!=prev.tick:
            push_error("Cannot reconstruct tick %s, %s"%[prev.tick,result.get("error","timeline discontinuity")])
            return false
        if first_motion<0 and (prev.own.position!=result.own.position or prev.own.angles!=result.own.angles or prev.own.velocity!=result.own.velocity):
            first_motion=int(prev.tick)
        if first_structure<0 and (prev.state.broken!=result.state.broken or prev.state.integrity!=result.state.integrity):
            first_structure=int(prev.tick)
        var recorded:=values(prev)
        var rerun:=values(result)
        if first_system<0:
            for key in recorded.systems:
                if not rerun.systems.has(key) or recorded.systems[key]!=rerun.systems[key]:
                    first_system=int(prev.tick)
                    first_channel=key
                    break
        if first_event<0 and recorded.events!=rerun.events:first_event=int(prev.tick)
        out.store_line(JSON.stringify({"tick":prev.tick,"recorded":recorded,"rerun":rerun}))
    out.close()
    print(cfg.aircraft," frames ",tape.index.size()," first motion ",first_motion," structure ",first_structure,
        " systems ",first_system," ",first_channel," events ",first_event)
    return true
