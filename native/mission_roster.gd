# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The task editor keeps a private plan. Never copy a previous sortie, live
## network settings or agent credentials into a mission or a tape.
const FIT=preload("res://loadout.gd")
const TASK=preload("res://mission_types.gd")
const KINDS=preload("res://weather_kinds.gd")
const MODES:=[4,5,8,9,10,11]
const PRESETS:=["编队飞行","空中拦截","双队对抗","超视距","编队超视距","近距对抗"]
const POSITIONS:=["rightM","trailM","upM","speedMps"]
const RANGES:=[[-12500.,12500.],[-12500.,12500.],[-3000.,3000.],[105.,405.]]
const LIMIT:=8
const SAVES:=6
const INTEGERS:=["control","team","loadout","centerTank"]
const POINT_KEYS:=["latitude","longitude","heading","height","speed","seaLevel","fixedAltitude"]
const SETTINGS:=["runway","weather","hour","scenario","participants","airStart"]

static func path()->String:
    return "user://qa-air-missions.cfg" if "--qa" in OS.get_cmdline_user_args() else "user://air-missions.cfg"

static func member(id:String,team:int,player:=false)->Dictionary:
    return {"aircraft":id,"control":0 if player else 1,"team":team,"loadout":0,"fuel":.75}

static func aircraft_set(mode:int,catalog:Array,profiles:Dictionary)->Array:
    var allowed:=TASK.participants(mode,catalog,profiles)
    if mode in TASK.EXERCISES:
        return allowed.filter(func(id):return profiles[id].get("role","") not in ["liner","transport"])
    return allowed

static func from_plan(plan:Dictionary,catalog:Array,profiles:Dictionary)->Dictionary:
    var mode:=int(plan.scenario) if int(plan.scenario) in MODES else TASK.DUEL
    var pool:=aircraft_set(mode,catalog,profiles)
    var lead:String=plan.aircraft if plan.aircraft in pool else pool[0]
    var first:=member(lead,0,true)
    if lead==plan.aircraft:
        first.loadout=int(plan.get("loadout",0))
        first.fuel=float(plan.get("fuel",.75))
        for key in FIT.KEYS:
            if plan.has(key):first[key]=plan[key].duplicate() if plan[key] is Array else plan[key]
    var rows:=[first]
    for role in TASK.roles(mode):
        var model:String=plan.get(role,plan.get("wingman","F-5A"))
        var team:=0 if role=="wingman" or mode==TASK.FORMATION else 1
        if model not in pool:model=pool[0]
        var item:=member(model,team)
        if team==1:item.loadout=int(plan.get("opponentLoadout",0))
        rows.append(item)
    var task:={"scenario":mode,"runway":int(plan.runway),"weather":int(plan.weather),"hour":float(plan.hour),"participants":rows}
    if plan.scenario in MODES and plan.get("startPreset","")=="map" and plan.has("startPoint"):
        task.airStart=map_point(plan.startPoint)
    return task

static func map_point(p:Dictionary)->Dictionary:
    var point:={"fixedAltitude":true}
    for key in POINT_KEYS:
        if p.has(key):point[key]=p[key]
    return point

static func is_observer(plan:Dictionary)->bool:
    return not plan.get("participants",[]).is_empty() and int(plan.participants[0].get("control",1))==1

static func call_sign(packet:Dictionary,object:Dictionary)->String:
    var idx:=1
    for p in [packet.own]+packet.peers:
        if p.slot<object.slot and p.team==object.team:idx+=1
    return ("A" if int(object.team)==0 else "B")+"%02d"%idx

static func restore_rows(raw:Array)->Array:
    # Godot JSON decodes integer identifiers as floating point values.
    # Preserve custom loads on each aircraft even when types are repeated.
    var result:=[]
    for source in raw:
        if not source is Dictionary or not source.get("aircraft") is String:return []
        var item:={"aircraft":source.aircraft}
        for key in INTEGERS:
            if not source.has(key):continue
            var n:Variant=source[key]
            if not _finite(n) or int(n)!=n:return []
            item[key]=int(n)
        for key in ["fuel","externalFuel"]+POSITIONS:
            if not source.has(key):continue
            if not _finite(source[key]):return []
            item[key]=float(source[key])
        for key in ["stations","wingTanks","gunBelts"]:
            if not source.has(key):continue
            if not source[key] is Array or source[key].size()>16:return []
            for c in source[key]:
                if not _finite(c) or int(c)!=c:return []
            item[key]=FIT.integers(source[key])
        result.append(item)
    return result

static func _finite(v:Variant)->bool:
    return (v is float or v is int) and is_finite(float(v))

static func request(task:Dictionary)->Dictionary:
    var result:={"players":1,"physicsHz":540,"sandbox":0}
    for key in SETTINGS:
        if task.has(key):result[key]=task[key]
    var first:Dictionary=task.participants[0]
    result.aircraft=first.aircraft
    result.fuel=first.fuel
    result.loadout=first.loadout
    return result.duplicate(true)

static func check(task:Dictionary,catalog:Array,pilots:Array,profiles:Dictionary,airports:int)->String:
    if task.get("scenario",-1) not in MODES or not task.get("participants") is Array:return "任务数据不完整"
    if not task.get("runway") is int or task.runway<0 or task.runway>=airports:return "请选择起始机场"
    if not task.get("weather") is int or task.weather<0 or task.weather>KINDS.last() or not _finite(task.get("hour")) or task.hour<0 or task.hour>=24:return "请检查天气与时间"
    var rows:Array=task.participants
    if rows.size()<2 or rows.size()>LIMIT:return "编组需要 2 至 8 架飞机"
    var pool:=aircraft_set(task.scenario,catalog,profiles)
    var b:=false
    for i in rows.size():
        var item:Variant=rows[i]
        if not item is Dictionary or item.get("aircraft","") not in pool:return "第 %d 架机型不适用于此任务"%(i+1)
        if item.get("control",-1) not in [0,1] or item.control==0 and (i>0 or item.aircraft not in pilots):return "玩家需要第一席和可驾驶机型"
        if item.get("team",-1) not in [0,1] or item.team==1 and (i==0 or task.scenario==4):return "请检查第 %d 架的阵营"%(i+1)
        if not item.has("fuel") or item.get("loadout",-1) not in [0,1,2,3] or not FIT.valid_fields(item):return "第 %d 架的挂载或燃油无效"%(i+1)
        for j in POSITIONS.size():
            if not item.has(POSITIONS[j]):continue
            var n:Variant=item[POSITIONS[j]]
            if not _finite(n) or n<RANGES[j][0] or n>RANGES[j][1]:return "第 %d 架的起始状态超出范围"%(i+1)
        if item.team==1:b=true
    if not b and task.scenario!=4:return "对抗任务至少要有一架 B 队飞机"
    if task.has("airStart"):
        if not task.airStart is Dictionary:return "当前任务不支持地图选点"
        for k in ["latitude","longitude","height","speed","heading"]:
            if not _finite(task.airStart.get(k)):return "地图起点数据不完整"
    return ""

static func save_slot(choice:int,title:String,task:Dictionary)->Error:
    if choice<0 or choice>=SAVES:return ERR_INVALID_PARAMETER
    var ini:=ConfigFile.new()
    var error:=ini.load(path())
    if error not in [OK,ERR_FILE_NOT_FOUND]:return error
    var section:="flight_%d"%choice
    ini.set_value(section,"version",1)
    ini.set_value(section,"title",title.strip_edges().left(28))
    var copy:={}
    for key in SETTINGS:
        if task.has(key):copy[key]=task[key]
    ini.set_value(section,"plan",copy)
    return ini.save(path())

static func slots()->Array:
    var result:=[]
    var ini:=ConfigFile.new()
    ini.load(path())
    for i in SAVES:
        var key:="flight_%d"%i
        var plan:Variant=ini.get_value(key,"plan",{})
        var label:=str(ini.get_value(key,"title","")).left(28)
        if ini.get_value(key,"version",0)!=1 or not plan is Dictionary:plan={}
        result.append({"title":label,"plan":plan})
    return result

static func message(reason:String)->String:
    if reason.begins_with("Initial overlap at slots "):
        var pair:=reason.trim_prefix("Initial overlap at slots ").split(" and ")
        if pair.size()==2:return "第 %d 架与第 %d 架重叠，请调整间距"%[int(pair[0])+1,int(pair[1])+1]
    if "outside map at slot" in reason:return "第 %d 架在地图外，请调整起点或间距"%(int(reason.get_slice("slot ",1))+1)
    if "participant clearance at slot" in reason:return "第 %d 架前方净空不足，请调整高度或航向"%(int(reason.get_slice("slot ",1))+1)
    if "flight path leaves map" in reason:return "出发航迹超出地图，请调整起点或航向"
    if "clearance" in reason:return "前方净空不足，请调整高度或航向"
    if "participant" in reason:return "请检查各机型、阵营、挂载和起始参数"
    return "暂时无法进入任务，请检查起点与挂载"
