# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## A replay is a separate source. Never substitute a live aircraft, later
## events, or the runtime inspection result for an archived sample.
const HISTORY=preload("res://flight_history.gd")
const VIEW=preload("res://inspection.gd")
const HOME:={"plan":0,"settings":3,"manual":4,"missions":5,"loadout":6,"sandbox":9}
const PAUSE:={"map":0,"airframe":1,"weather":2,"combat":3,"log":4}
const TITLES:={"plan":"飞行计划","settings":"设置","manual":"手册","missions":"任务库","loadout":"配置",
    "sandbox":"损伤沙盒","map":"航图","airframe":"机体","weather":"天气","combat":"战斗","log":"飞行日志",
    "replay":"回放","bindings":"外设与按键","previous":"上一事件","next":"下一事件"}
const ROUTE:="pac://"

static func snapshot(app:Node)->Dictionary:
    if app==null:return {}
    if app.mode==app.State.REPLAY:
        return app.playback.frame if is_instance_valid(app.playback) else {}
    if app.mode in [app.State.LOCAL,app.State.PAUSE,app.State.REMOTE]:return app.frame
    return {}

static func recent(app:Node,limit:int)->Array:
    var sample:=snapshot(app)
    if sample.is_empty():return []
    if app.mode!=app.State.REPLAY:
        if is_instance_valid(app.hud) and app.hud.history!=null:
            return app.hud.history.logs.slice(0,limit)
        return []
    var out:=[]
    var viewer=app.playback
    var upper:int=viewer.cursor
    var lo:=0
    var hi:int=viewer.events.size()
    while lo<hi:
        var mid:=(lo+hi)>>1
        if int(viewer.events[mid][0])<=upper:lo=mid+1
        else:hi=mid
    for i in range(lo-1,-1,-1):
        var event:Dictionary=viewer.events[i][1]
        if sample.slot not in [event.actor,event.target]:continue
        out.append(event)
        if out.size()>=limit:break
    return out

static func receipt(ev:Dictionary,frame:Dictionary)->Dictionary:
    var part:=int(ev.get("part",-1))
    var target:=int(ev.get("target",-1))
    var actor:=int(ev.get("actor",-1))
    var receiver:=target if ev.key in ["direct","proximity","inert_contact","inert_exit","ricochet"] else actor
    var owner:String=frame.own.id if receiver==frame.slot else ""
    for peer in frame.get("peers",[]):
        if int(peer.slot)==receiver:owner=str(peer.id)
    var result:={"time":HISTORY.event_stamp(ev,frame.get("hz",120.)),"tick":int(ev.tick),
        "subtick":float(ev.get("fraction",0.)),"key":ev.key,"actor":actor,"target":target,
        "label":HISTORY.describe(ev,int(frame.slot)),"receiver":receiver}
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

static func describe(app:Node)->String:
    if app.mode==app.State.MENU:
        var section:int=app.home.section if is_instance_valid(app.home) else 0
        if section==9 and not app.home.trial.is_empty():
            var t:Dictionary=app.home.trial
            return "沙盒草稿 · %s · %d m/s · 内油 %.1f%%"%[t.aircraft,t.testSpeed,t.testFuel]
        var page=HOME.find_key(section)
        return str(TITLES.get(page,"主页"))+" · "+str(app.selection.aircraft)
    var sample:=snapshot(app)
    if sample.is_empty():return "暂无飞行数据"
    var title:="回放" if app.mode==app.State.REPLAY else "飞行"
    if app.mode==app.State.PAUSE and is_instance_valid(app.hud):
        var sheet=app.hud.pause_sheet
        title=str(TITLES.get(PAUSE.find_key(sheet.tab),"暂停"))
        if sheet.tab==1 and sheet.detail>=0 and sheet.detail<30:
            title=VIEW.label(sheet.detail,sample.own.id)
    return "%s · %s · %.3f s"%[title,sample.own.id,float(sample.tick)/maxf(1.,float(sample.get("hz",120)))]

static func routes(app:Node)->Array:
    if app.mode==app.State.MENU:return HOME.keys()+["bindings"]
    if app.mode==app.State.PAUSE:
        var items:=PAUSE.keys()+["bindings"]
        if app.last_mode==app.State.LOCAL and app.tape.running:items.append("replay")
        return items
    if app.mode==app.State.REPLAY:return ["previous","next"]
    return []

static func valid_route(uri:String)->bool:
    if not uri.begins_with(ROUTE) or uri.length()>32:return false
    var key:=uri.trim_prefix(ROUTE)
    if TITLES.has(key):return true
    var n:=key.trim_prefix("replay/")
    return key.begins_with("replay/") and n.length()<=10 and n.is_valid_int() and int(n)>=0 and str(int(n))==n

static func jump(app:Node,uri:String)->bool:
    if not valid_route(uri) or not is_instance_valid(app):return false
    var key:=uri.trim_prefix(ROUTE)
    var tick:=-1
    if key.begins_with("replay/"):
        tick=int(key.get_slice("/",1))
        var frame:=snapshot(app)
        if frame.is_empty() or tick>int(frame.tick):return false
        key="replay"
    if key not in routes(app) and not (key=="replay" and app.mode==app.State.REPLAY):return false
    if key=="replay":
        if app.mode==app.State.PAUSE:app._replay()
        if app.mode!=app.State.REPLAY:return false
        app.playback.playing=false
        if tick>=0:app.playback.seek(app.playback.tape.at_tick(tick))
    elif key in ["previous","next"]:
        app.playback._event_step(-1 if key=="previous" else 1)
    elif key=="bindings":app._configure_inputs()
    elif HOME.has(key):app.home._navigate(HOME[key])
    else:app.hud.pause_sheet._change(PAUSE[key])
    app.close_agent_panel()
    return true
