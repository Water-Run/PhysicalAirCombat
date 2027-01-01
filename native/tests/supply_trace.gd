# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Read-only first-transition report. The isolated rerun is optional.
## No graphics, source filenames, coordinates, or per-frame files.
const TAPE=preload("res://flight_tape.gd")
const MOTOR=preload("res://status_widget.gd")

func _initialize()->void:
    var args:=OS.get_cmdline_user_args()
    if args.is_empty() or DisplayServer.get_name()!="headless":
        push_error("Use --headless -s res://tests/supply_trace.gd -- <recording> [--rerun] [--until=<tick>]")
        quit(2)
        return
    var tape:=TAPE.new()
    if not tape.load_index(args[0]):quit(2);return
    var end:=int(tape.ticks[-1])
    for option in args:
        if option.begins_with("--until="):end=mini(end,int(option.get_slice("=",1)))
    var compare:=args.has("--rerun")
    var sim:RefCounted
    var fresh:Dictionary
    if compare:
        if tape.header.get("stream","physics")!="physics":
            push_error("A remote result tape cannot reconstruct authoritative input")
            quit(3)
            return
        sim=ClassDB.instantiate("FlightRuntime")
        if not sim.open(ProjectSettings.globalize_path("res://../data")):quit(3);return
        fresh=JSON.parse_string(sim.exchange(JSON.stringify({"op":"start","config":tape.rerun_config()},"",false,true)))
    var recorded:={}
    var recomputed:={}
    var divergence:={}
    var previous:Dictionary
    var prior_run:Dictionary
    var seen:=0
    for i in tape.index.size():
        if tape.ticks[i]>end:break
        var row:=tape.result(i)
        if row.is_empty():quit(4);return
        var frame:Dictionary=row.frame
        transitions(recorded,frame,previous)
        if compare:
            if i>0:fresh=TAPE.rerun_step(sim,row)
            if not fresh.get("ok",false) or fresh.tick!=frame.tick:
                push_error("Cannot reproduce input at tick "+str(frame.tick))
                quit(5)
                return
            transitions(recomputed,fresh,prior_run)
            prior_run=fresh
            for key in ["fuel","feed","volts","pressure","reserveL","gearDown","nz","tas","altitude","throttle","integrity"]:
                if not divergence.has(key) and frame.state.has(key) and frame.state[key]!=fresh.state.get(key):
                    divergence[key]=int(frame.tick)
            if not divergence.has("engine_stage") and stage(frame)!=stage(fresh):
                divergence["engine_stage"]=int(frame.tick)
        previous=frame
        seen+=1
    if seen==0:quit(6);return
    recorded["last"]=sample(previous)
    var summary:={"hz":tape.header.hz,"frames":seen,"recorded":recorded}
    if compare:
        recomputed["last"]=sample(fresh)
        summary.merge({"rerun":recomputed,"first_difference":divergence})
        sim.close()
    tape.finish()
    print(JSON.stringify(summary,"",false,true))
    quit()

static func stage(frame:Dictionary)->Array:
    var out:=[]
    for engine in frame.state.get("engines",[]):out.append(int(engine.stage))
    return out

static func sample(frame:Dictionary)->Dictionary:
    var s:Dictionary=frame.state
    var supply:=[]
    for tank in s.get("tanks",[]):
        supply.append({"kg":tank.get("kg"),"wet":tank.get("pickup"),"collector_kg":tank.get("collector"),
            "pressure":tank.get("pressure"),"open":tank.get("open"),"ports":tank.get("ports"),"apparent_g":tank.get("apparentG"),
            "wing_cells":tank.get("wingCells"),"intakes":tank.get("intakeCells"),
            "collector_l":tank.get("collectorLitres"),"feed_tank_kg":tank.get("feedTankKg"),
            "feed_zone_equivalent_l":tank.get("feedZoneEquivalentL"),
            "body_groups":tank.get("bodyGroups"),"supply_line_kg":tank.get("supplyLineKg"),
            "supply_dry_s":tank.get("supplyDryS"),"fuel_accumulator":tank.get("fuelAccumulator")})
    var engines:=[]
    for e in s.get("engines",[]):
        var state:=int(e.get("stage",-1))
        var reason:=int(e.get("inhibit",-1))
        engines.append({"stage":MOTOR.STAGES[state] if state>=0 and state<MOTOR.STAGES.size() else null,
            "inhibit":MOTOR.REASON[reason] if reason>=0 and reason<MOTOR.REASON.size() else null,
            "run":e.get("run"),"n2":e.get("n2"),"flow_kg_h":e.get("flow")})
    return {"tick":int(frame.tick),"time_s":float(frame.tick)/float(frame.get("hz",TAPE.HZ)),"nz":s.get("nz"),"fuel_kg":s.get("fuel"),
        "tanks":supply,"engines":engines,"throttle":s.get("throttle"),"feed":s.get("feed",[]).slice(0,engines.size()),
        "volts":s.get("volts"),"pressure":s.get("pressure"),"reserve_l":s.get("reserveL"),"pump_lps":s.get("pumpLps"),
        "outlet_lps":s.get("outletLps"),"controls":frame.own.get("surfaces"),"integrity":s.get("integrity"),"links":s.get("broken")}

static func transitions(out:Dictionary,frame:Dictionary,previous:Dictionary)->void:
    if int(frame.own.end)==6:
        if not out.has("retired"):out["retired"]={"tick":int(frame.tick)}
        return
    var s:Dictionary=frame.state
    if not out.has("first"):out["first"]=sample(frame)
    var running:=false
    var any_open:=false
    var wetted:=false
    for tank in s.get("tanks",[]):
        if tank.get("open",false):any_open=true
        if tank.get("pickup",0.)>0.:wetted=true
    var engines:Array=s.get("engines",[])
    for i in engines.size():
        var e:Dictionary=engines[i]
        var key:="engine_%d"%(i+1)
        if int(e.stage)==3:
            if not out.has(key+"_on"):out[key+"_on"]=int(frame.tick)
            running=true
        elif out.has(key+"_on"):
            if not out.has(key+"_off"):out[key+"_off"]=int(frame.tick)
            if int(e.get("inhibit",-1))==3 and not out.has("feed_inhibit"):out["feed_inhibit"]=sample(frame)
            if int(e.get("inhibit",-1))==2 and not out.has("idle_inhibit"):out["idle_inhibit"]=sample(frame)
    if not out.has("engine_1_on"):return
    if wetted and not out.has("fuel_closed"):out["last_wetted_tick"]=int(frame.tick)
    if not any_open and not previous.is_empty() and not out.has("fuel_closed"):
        out["before_closure"]=sample(previous)
    if not any_open and not s.get("tanks",[]).is_empty() and not out.has("fuel_closed"):out["fuel_closed"]=sample(frame)
    if any_open and out.has("fuel_closed") and not out.has("feed_recovered"):out["feed_recovered"]=sample(frame)
    if not running and not out.has("all_off"):out["all_off"]=sample(frame)
    if running and out.has("all_off") and not out.has("relit"):out["relit"]=sample(frame)
    if not s.get("powered",true) and not out.has("power_lost"):out["power_lost"]=sample(frame)
    var lines:Array=s.get("pressure",[])
    if lines.size()<2:return
    var p:=maxf(float(lines[0]),float(lines[1]))
    for limit in [.5,.14,.055,.01]:
        var label:="both_below_"+str(limit)
        if p<limit and not out.has(label):out[label]=sample(frame)
