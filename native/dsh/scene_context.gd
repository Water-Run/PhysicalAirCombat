# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## A replay is a separate source. Never substitute a live aircraft, later
## events, or the runtime inspection result for an archived sample.
const HISTORY=preload("res://flight_history.gd")
const VIEW=preload("res://inspection.gd")
const HOME:={"plan":0,"hangar":2,"settings":3,"manual":4,"missions":5,"loadout":6,"sandbox":9}
const PAUSE:={"map":0,"airframe":1,"weather":2,"combat":3,"log":4}
const TITLES:={"plan":"飞行计划","hangar":"机库","settings":"设置","manual":"飞行百科","missions":"任务库","loadout":"配置",
    "sandbox":"试验","map":"航图","airframe":"机体","weather":"天气","combat":"战斗","log":"飞行日志",
    "replay":"回放","bindings":"外设与按键","previous":"上一事件","next":"下一事件"}
const ROUTE:="pac://"

static func snapshot(app:Node)->Dictionary:
    if app==null:return {}
    if app.mode==app.State.REPLAY:
        return app.playback.frame if is_instance_valid(app.playback) else {}
    if app.mode in [app.State.LOCAL,app.State.PAUSE,app.State.REMOTE]:return app.frame
    return {}

static func replay_coverage(app:Node)->Dictionary:
    if app.mode!=app.State.REPLAY or not is_instance_valid(app.playback):return {}
    var viewer=app.playback
    var indexed:int=viewer.chart_data.size()
    var cursor:int=viewer.cursor
    var end:=mini(indexed-1,cursor)
    return {"complete_through_cursor":end==cursor and cursor>=0,
        "through_tick":int(viewer.ticks[end]) if end>=0 and end<viewer.ticks.size() else null,
        "first_tick":int(viewer.ticks[0]) if not viewer.ticks.is_empty() else null}

static func recent(app:Node,limit:int)->Array:
    if limit<=0:return []
    var sample:=snapshot(app)
    if sample.is_empty():return []
    if app.mode!=app.State.REPLAY:
        if is_instance_valid(app.hud) and app.hud.history!=null:
            return app.hud.history.logs.slice(0,limit)
        return []
    var out:=[]
    var viewer=app.playback
    var upper:int=viewer.cursor
    # The index for an older file is filled over several draw frames. Until
    # it reaches the cursor, use the current packet's own receipts as well.
    var seen:={}
    if viewer.chart_data.size()<=upper:
        var now:Array=sample.get("events",[])
        for i in range(now.size()-1,-1,-1):
            var ev:Dictionary=now[i]
            if int(ev.tick)>int(sample.tick) or sample.slot not in [ev.actor,ev.target]:continue
            out.append(ev)
            if ev.has("seq"):seen[ev.seq]=true
            if out.size()>=limit:return out
    var lo:=0
    var hi:int=viewer.events.size()
    while lo<hi:
        var mid:=(lo+hi)>>1
        if int(viewer.events[mid][0])<=upper:lo=mid+1
        else:hi=mid
    for i in range(lo-1,-1,-1):
        var event:Dictionary=viewer.events[i][1]
        if int(event.tick)>int(sample.tick) or sample.slot not in [event.actor,event.target] or seen.has(event.get("seq")):continue
        var copy:=event.duplicate()
        var index:=int(viewer.events[i][0])
        if index>=0 and index<viewer.ticks.size():copy["recordedTick"]=viewer.ticks[index]
        out.append(copy)
        if out.size()>=limit:break
    return out

static func receipt(ev:Dictionary,frame:Dictionary)->Dictionary:
    var part:=int(ev.get("part",-1))
    var target:=int(ev.get("target",-1))
    var actor:=int(ev.get("actor",-1))
    var receiver:=HISTORY._receiver(ev)
    var owner:String=frame.own.id if receiver==frame.slot else ""
    for peer in frame.get("peers",[]):
        if int(peer.slot)==receiver:owner=str(peer.id)
    var hz:=maxf(1.,float(frame.get("hz",120.)))
    var result:={"time":HISTORY.event_stamp(ev,hz),"tick":int(ev.tick),
        "subtick":ev.get("fraction"),"key":ev.key,"actor":actor,"target":target,
        "label":HISTORY.describe(ev,int(frame.slot)),"receiver":receiver}
    if ev.has("seq"):result["sequence"]=int(ev.seq)
    if ev.has("fraction"):result["time_s"]=(float(ev.tick)+float(ev.fraction))/hz
    if ev.has("recordedTick") and int(ev.recordedTick)<=int(frame.tick):
        result["replay_link"]="pac://replay/%d"%int(ev.recordedTick)
    if ev.has("sourceJ"):result["source_j"]=ev.sourceJ
    if ev.has("workJ"):result["work_j"]=ev.workJ
    if ev.has("received"):
        var affected:=[]
        for sample in ev.received:
            affected.append({"part":int(sample.part),"name":VIEW.label(int(sample.part),owner),
                "work_j":sample.workJ,"new_opening_m2":sample.openingM2})
        result["receiving_sections"]=affected
    if part>=0 and ev.key in ["shedding","scrape","impact","collision","separation","strut_loss","fire","failure","structure","direct","inert_contact"]:
        result["part"]=part
        result["part_name"]=VIEW.label(part,owner)
    # Proximity has a nearest surface, not necessarily the damaged member.
    if ev.key=="proximity" and part>=0:result["nearest_part"]=VIEW.label(part,owner)
    return result

static func reference_frame(app:Node,tick:int)->Dictionary:
    if app.mode!=app.State.REPLAY or not is_instance_valid(app.playback):
        return {"ok":false,"error":"对照物理步只适用于回放"}
    var viewer=app.playback
    var current:Dictionary=viewer.frame
    if tick<0 or tick>int(current.tick) or viewer.ticks.is_empty() or tick<int(viewer.ticks[0]):
        return {"ok":false,"error":"只能对照本段录像覆盖的当前或更早物理步"}
    var index:int=viewer.tape.at_tick(tick)
    if index>viewer.cursor or viewer.ticks[index]!=tick:
        return {"ok":false,"error":"该物理步没有记录，未用邻近帧替代"}
    var other:Dictionary=viewer.tape.result(index).get("frame",{})
    if other.is_empty() or other.get("slot")!=current.slot or other.own.id!=current.own.id or other.get("hz")!=current.get("hz"):
        return {"ok":false,"error":"无法读取相同机型、机位和步率的对照帧"}
    return {"ok":true,"frame":other}

static func compare(previous:Dictionary,current:Dictionary)->Dictionary:
    # Use only the two archived packets. Missing channels in an older
    # recording do not denote zero pressure, no rain or an intact aircraft.
    var hz:=maxf(1.,float(current.get("hz",120)))
    var active:=int(previous.own.end)!=6 and int(current.own.end)!=6
    var fields:={"integrity":"integrity_fraction","broken":"broken_connections","fuelReleasedKg":"released_fuel_kg",
        "floodedLitres":"flooded_litres","waterWorkJ":"water_work_j","surgeHeatJ":"surge_heat_j"}
    if active:
        fields.merge({"tas":"tas_mps","altitude":"altitude_m","fuel":"fuel_kg","mass":"mass_kg","nz":"nz_g",
            "qbar":"dynamic_pressure_pa","volts":"bus_volts","staticPa":"static_pressure_pa","humidity":"humidity_fraction",
            "airC":"static_air_c"})
    var changes:={}
    for key in fields:
        if previous.state.has(key) and current.state.has(key):
            changes[fields[key]]=snappedf(float(current.state[key])-float(previous.state[key]),.000001)
    var old_power:Dictionary=previous.state.get("electrical",{})
    var power:Dictionary=current.state.get("electrical",{})
    if active and old_power.has("storedJ") and power.has("storedJ"):
        changes["battery_storage_j"]=float(power.storedJ)-float(old_power.storedJ)
    var old_stock:Array=previous.state.get("hydraulics",{}).get("storedJ",[])
    var stock:Array=current.state.get("hydraulics",{}).get("storedJ",[])
    if active and old_stock.size()==2 and stock.size()==2:
        changes["hydraulic_storage_j"]=[stock[0]-old_stock[0],stock[1]-old_stock[1]]
    if active:
        var carried:={"externalFuelKg":"external_fuel_kg","externalCapacityKg":"external_capacity_kg",
            "externalFlowKgS":"external_transfer_kg_s","externalLeakKgS":"external_leak_kg_s","storesCd":"stores_cd"}
        for key in carried:
            if previous.own.has(key) and current.own.has(key):
                changes[carried[key]]=snappedf(float(current.own[key])-float(previous.own[key]),.00000001)
        for key in ["massCenter","inertiaKgM2"]:
            var from:Array=previous.own.get(key,[])
            var to:Array=current.own.get(key,[])
            if from.size()!=3 or to.size()!=3:continue
            var delta:=[]
            for i in 3:delta.append(snappedf(float(to[i])-float(from[i]),.000001))
            changes["mass_center_m" if key=="massCenter" else "inertia_kg_m2"]=delta
        var vectors:={"sectionLoads":"root_moment_nm","pressure":"hydraulic_fraction","wind":"wind_north_east_up_mps"}
        for key in vectors:
            var a:Array=previous.state.get(key,[])
            var b:Array=current.state.get(key,[])
            if a.is_empty() or a.size()!=b.size():continue
            var delta:=[]
            for i in a.size():delta.append(snappedf(float(b[i])-float(a[i]),.000001))
            changes[vectors[key]]=delta
    var detached:=[]
    var before:={}
    for row in previous.get("members",[]):before[int(row.id)]=row
    for row in current.get("members",[]):
        var part:=int(row.id)
        if before.has(part) and before[part].get("detached")==false and row.get("detached",false):
            detached.append({"id":part,"name":VIEW.label(part,current.own.id)})
    return {"from_tick":int(previous.tick),"to_tick":int(current.tick),"elapsed_s":float(current.tick-previous.tick)/hz,
        "from_link":"pac://replay/%d"%int(previous.tick),"to_link":"pac://replay/%d"%int(current.tick),
        "delta":changes,"flight_readings_comparable":active,
        "newly_detached":detached if not before.is_empty() and not current.get("members",[]).is_empty() else null}

static func describe(app:Node)->String:
    const NAMES=preload("res://designations.gd")
    if app.mode==app.State.MENU:
        var section:int=app.home.section if is_instance_valid(app.home) else 0
        if section==9 and not app.home.trial.is_empty():
            var t:Dictionary=app.home.trial
            return "沙盒草稿 · %s · %d m/s · 内油 %.1f%%"%[NAMES.title(t.aircraft),t.testSpeed,t.testFuel]
        if section==4 and app.home.entry.begins_with("air/"):
            return "飞行百科 · "+NAMES.title(app.home.entry.get_slice("/",1))
        if section==4 and app.home.entry.begins_with("load/"):
            return "飞行百科 · "+NAMES.store_title(int(app.home.entry.get_slice("/",1)))
        if section==4 and app.home.entry.begins_with("wiki/"):
            var article:Dictionary=app.home.wiki.articles.get(app.home.entry.get_slice("/",1),{})
            if article.has("title"):return "飞行百科 · "+str(article.title)
        var page=HOME.find_key(section)
        var model:String=app.home.model if section in [2,6] else app.selection.aircraft
        return str(TITLES.get(page,"主页"))+" · "+NAMES.title(model)
    var sample:=snapshot(app)
    if sample.is_empty():return "暂无飞行数据"
    var title:="回放" if app.mode==app.State.REPLAY else "飞行"
    if app.mode==app.State.PAUSE and is_instance_valid(app.hud):
        var sheet=app.hud.pause_sheet
        title=str(TITLES.get(PAUSE.find_key(sheet.tab),"暂停"))
        if sheet.tab==1 and sheet.detail>=0 and sheet.detail<30:
            title=VIEW.label(sheet.detail,sample.own.id)
    return "%s · %s · %.3f s"%[title,NAMES.title(sample.own.id),float(sample.tick)/maxf(1.,float(sample.get("hz",120)))]

static func routes(app:Node)->Array:
    if app.mode==app.State.MENU:return HOME.keys()+["bindings"]
    if app.mode==app.State.PAUSE:
        var items:=PAUSE.keys()+["bindings"]
        if app.last_mode==app.State.LOCAL and app.tape.running:items.append("replay")
        return items
    if app.mode==app.State.REPLAY:return ["previous","next"]
    return []

static func valid_route(uri:String)->bool:
    if not uri.begins_with(ROUTE) or uri.length()>80:return false
    var key:=uri.trim_prefix(ROUTE)
    if TITLES.has(key):return true
    if key.begins_with("manual/"):
        if key.get_slice_count("/")!=3 or key.get_slice("/",1) not in ["wiki","air","map","load"]:return false
        var code:=key.get_slice("/",2)
        if key.get_slice("/",1) in ["map","load"]:return _index(code)
        if code.is_empty():return false
        for c in code:
            if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-".contains(c):return false
        return true
    return key.get_slice_count("/")==2 and key.get_slice("/",0) in ["replay","airframe"] and _index(key.get_slice("/",1))

static func _index(value:String)->bool:
    return value.length()<=10 and value.is_valid_int() and int(value)>=0 and str(int(value))==value

static func manual_link(app:Node,entry:String)->String:
    var uri:=ROUTE+"manual/"+entry
    if not valid_route(uri) or not is_instance_valid(app) or app.mode!=app.State.MENU or not is_instance_valid(app.home):return ""
    var code:=entry.get_slice("/",1)
    match entry.get_slice("/",0):
        "wiki":
            if app.home.wiki.articles.has(code):return uri
        "air":
            if code in app.home.catalog and app.home.charts.has(code):return uri
        "map":
            if int(code)<app.fields.size():return uri
        "load":
            if int(code) in preload("res://store_manual.gd").TYPES:return uri
    return ""

static func part_link(app:Node,part:int)->String:
    if not is_instance_valid(app) or app.mode!=app.State.PAUSE or not is_instance_valid(app.hud):return ""
    var sheet=app.hud.pause_sheet
    if part<0 or not is_instance_valid(sheet) or not sheet.parts.has(part):return ""
    return ROUTE+"airframe/"+str(part)

static func available_link(app:Node,uri:String)->bool:
    if not valid_route(uri) or not is_instance_valid(app):return false
    var key:=uri.trim_prefix(ROUTE)
    if key.begins_with("manual/"):return manual_link(app,key.trim_prefix("manual/"))==uri
    if key.begins_with("airframe/"):return part_link(app,int(key.get_slice("/",1)))==uri
    if key.begins_with("replay/"):
        var frame:=snapshot(app)
        var tick:=int(key.get_slice("/",1))
        if frame.is_empty() or tick>int(frame.tick):return false
        if app.mode==app.State.REPLAY:
            var ticks:PackedInt64Array=app.playback.ticks
            var i:=ticks.bsearch(tick)
            return i<ticks.size() and ticks[i]==tick
        key="replay"
    return key in routes(app) or (key=="replay" and app.mode==app.State.REPLAY)

static func jump(app:Node,uri:String)->bool:
    if not available_link(app,uri):return false
    var key:=uri.trim_prefix(ROUTE)
    if key.begins_with("manual/"):
        var entry:=key.trim_prefix("manual/")
        if app.home.section!=HOME.manual:
            app.home.wiki_history.clear()
            app.home.entry=entry
            app.home._navigate(HOME.manual)
        elif app.home.entry!=entry:
            app.home._wiki_follow(entry)
        app.close_agent_panel()
        return true
    if key.begins_with("airframe/"):
        var part:=int(key.get_slice("/",1))
        app.hud.pause_sheet._jump_to(part)
        app.close_agent_panel()
        return true
    var tick:=-1
    if key.begins_with("replay/"):
        tick=int(key.get_slice("/",1))
        key="replay"
    if key=="replay":
        var from_pause:bool=app.mode==app.State.PAUSE
        if from_pause:app._replay()
        if app.mode!=app.State.REPLAY:return false
        if tick>=0 and (app.playback.ticks.is_empty() or app.playback.ticks[app.playback.tape.at_tick(tick)]!=tick):
            if from_pause:app._end_replay()
            return false
        app.playback.playing=false
        if tick>=0:app.playback.seek(app.playback.tape.at_tick(tick))
    elif key in ["previous","next"]:
        app.playback._event_step(-1 if key=="previous" else 1)
    elif key=="bindings":app._configure_inputs()
    elif HOME.has(key):app.home._navigate(HOME[key])
    else:app.hud.pause_sheet._change(PAUSE[key])
    app.close_agent_panel()
    return true
