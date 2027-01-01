# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
const SPD=preload("res://airspeed_units.gd")
## Stable flight-plan IDs. Only the expanded numerical conditions go into
## the host request and the recording, so future labels cannot change a rerun.
const TASK=preload("res://mission_types.gd")
const DEFAULT:="standard"
const LABELS:={
    "standard":["标准开场","標準開場","Standard"],
    "map":["地图选点…","地圖選點…","Pick on map…"],
    "sanming":["三明沙县机场上空","三明沙縣機場上空","Over Sanming Shaxian"],
    "wuyi":["武夷山","武夷山","Wuyi Mountains"],
    "ming":["闽江上游","閩江上游","Upper Min River"],
    "bay":["厦门湾","廈門灣","Xiamen Bay"],
    "matsu":["马祖列岛","馬祖列島","Matsu Islands"],
    "penghu":["澎湖水道","澎湖水道","Penghu Channel"],
    "east":["花东纵谷","花東縱谷","East Rift Valley"],
    "central":["中央山脉","中央山脈","Central Range"],
    "short_final":["短五边 3.4 km","短五邊 3.4 km","Short final 3.4 km"],
    "long_final":["长五边 12 km","長五邊 12 km","Long final 12 km"],
    "low":["低空巡航","低空巡航","Low cruise"],
    "medium":["中空巡航","中空巡航","Mid cruise"],
    "high":["高空巡航","高空巡航","High cruise"],
    "close":["紧密编队","緊密編隊","Close formation"],
    "wide":["疏开编队","疏開編隊","Wide formation"],
    "stepped":["梯次编队","梯次編隊","Stepped formation"],
    "pair_low":["低空交会","低空交會","Low meeting"],
    "pair_high":["高空交会","高空交會","High meeting"],
    "pair_wide":["侧向错开","側向錯開","Lateral offset"]}
const GROUPS:={
    0:[DEFAULT,"low","medium","high","map","sanming","wuyi","ming","bay","matsu","penghu","east","central"],
    3:[DEFAULT,"short_final","long_final"],
    TASK.FORMATION:[DEFAULT,"close","wide","stepped"],
    TASK.DUEL:[DEFAULT,"pair_low","pair_high","pair_wide"]}
const STARTS:={
    "map":{"latitude":26.042,"longitude":119.302,"heading":85.,"height":2000.,"speed":175.},
    # OpenStreetMap aerodrome w432047733. Only an airborne reference.
    "sanming":{"latitude":26.4253579,"longitude":117.832308,"heading":90.,"height":1660.,"speed":176.},
    "wuyi":{"latitude":27.675,"longitude":117.895,"heading":125.,"height":1280.,"speed":169.},
    "ming":{"latitude":26.193,"longitude":118.951,"heading":104.,"height":960.,"speed":169.},
    "bay":{"latitude":24.391,"longitude":118.028,"heading":52.,"height":1250.,"speed":168.},
    "matsu":{"latitude":26.133,"longitude":119.902,"heading":63.,"height":870.,"speed":172.},
    "penghu":{"latitude":23.534,"longitude":119.785,"heading":243.,"height":1100.,"speed":183.},
    "east":{"latitude":23.755,"longitude":121.454,"heading":21.,"height":1150.,"speed":168.},
    "central":{"latitude":23.412,"longitude":120.943,"heading":27.,"height":2050.,"speed":202.},
    "low":{"height":650.,"speed":153.},
    "medium":{"height":4800.,"speed":203.},
    "high":{"height":10668.,"speed":235.},
    "close":{"height":2750.,"speed":170.,"lateral":82.,"trail":96.,"step":3.},
    "wide":{"height":4200.,"speed":192.,"lateral":435.,"trail":332.,"step":23.},
    "stepped":{"height":3400.,"speed":184.,"lateral":155.,"trail":345.,"step":68.},
    "pair_low":{"height":890.,"speed":175.,"separation":5750.,"offset":475.},
    "pair_high":{"height":9050.,"speed":236.,"separation":5750.,"offset":475.},
    "pair_wide":{"height":2410.,"speed":170.,"separation":5750.,"offset":2200.}}

static func choices(task:int)->Array:
    return GROUPS.get(task,[])

static func caption(key:String)->String:
    var names:Array=LABELS.get(key,LABELS.standard)
    return TASK.text(names[0],names[1],names[2])

static func map_allowed(task:int)->bool:
    return task>=0 and task<TASK.CN.size() and task not in [1,2,3]

static func valid(task:int,key:String)->bool:
    if key=="map":return map_allowed(task)
    return key==DEFAULT or key in choices(task)

static func selected(plan:Dictionary)->String:
    var requested:=str(plan.get("startPreset",DEFAULT))
    # Independent weapon trials can be opened from a saved draft without
    # a mission. Their own conditions() uses the free-flight environment.
    return requested if valid(int(plan.get("scenario",0)),requested) else DEFAULT

static func describe(key:String,id:String="")->String:
    if key==DEFAULT:
        return TASK.text("沿用任务的默认开场。","沿用任務的預設開場。","Use the mission's default starting conditions.")
    if key in ["long_final","short_final"]:return caption(key)
    var d:Dictionary=STARTS[key]
    if d.has("latitude"):
        return TASK.text("相对地面 %.0f m   ·   航向 %03d°","相對地面 %.0f m   ·   航向 %03d°",
            "%.0f m AGL   ·   %03d°")%[d.height,d.heading]
    var value:=TASK.text("相对机场 %.0f m   ·   真空速 %s","相對機場 %.0f m   ·   真空速 %s",
        "Above field %.0f m   ·   TAS %s")%[d.height,SPD.format_speed(d.speed,id)]
    if d.has("trail"):value+=TASK.text("   ·   横向 %.0f m   ·   后距 %.0f m","   ·   橫向 %.0f m   ·   後距 %.0f m",
        "   ·   Lateral %.0f m   ·   Trail %.0f m")%[d.lateral,d.trail]
    if d.has("offset"):value+=TASK.text("   ·   横向错开 %.0f m","   ·   橫向錯開 %.0f m","   ·   Lateral %.0f m")%d.offset
    return value

const HEIGHTS:={"low":650.,"medium":4800.,"high":10668.}
const SPEEDS:={"low":153.,"medium":203.,"high":235.}
const TRIAL=preload("res://trial_profiles.gd")

static func cruise(id:String)->Vector2:
    # A representative point in the existing trial table. Store the final
    # metres and m/s in the replay, so it never depends on a future table.
    var row:Array=TRIAL.CRUISE.get(id,[10000.,.78])
    var temperature:=maxf(216.65,288.15-.0065*float(row[0]))
    return Vector2(row[0],roundf(float(row[1])*sqrt(1.4*287.05*temperature)))

static func resolve_point(source:Dictionary,id:String)->Dictionary:
    var data:=source.duplicate(true)
    var fitted:=cruise(id)
    var hp:=str(data.get("heightPreset",""))
    var sp:=str(data.get("speedPreset",""))
    if hp=="cruise":
        data.height=fitted.x
        data.seaLevel=true
    elif HEIGHTS.has(hp):
        data.height=HEIGHTS[hp]
        data.erase("seaLevel")
    if sp=="cruise":data.speed=fitted.y
    elif SPEEDS.has(sp):data.speed=SPEEDS[sp]
    return data

static func apply(plan:Dictionary,out:Dictionary)->void:
    var key:=selected(plan)
    if key==DEFAULT or int(out.get("players",1))!=1 or int(out.get("sandbox",0))!=0:return
    if int(plan.scenario)!=int(out.scenario):return
    if int(plan.scenario)==3:
        out.finalDistanceM=3400. if key=="short_final" else 12000.
        return
    out.airStart=STARTS[key].duplicate()
    if key=="map":
        out.airStart=resolve_point(plan.get("startPoint",STARTS.map),str(out.aircraft))
        out.airStart.erase("heightPreset")
        out.airStart.erase("speedPreset")
    if out.airStart.has("latitude"):out.airStart.fixedAltitude=true

static func clearance_message(site:Dictionary,point:Dictionary)->String:
    if not site.get("ok",false):
        var reason:=str(site.get("error",""))
        if "outside map at slot" in reason:return "第 %d 架在地图外，请调整起点或航向。"%(int(reason.get_slice("slot ",1))+1)
        if "participant clearance at slot" in reason:return "第 %d 架前方净空不足，请调整高度或航向。"%(int(reason.get_slice("slot ",1))+1)
        return "请确保所有飞机的起点和前方航迹均在地图范围内。"
    if site.get("allowed",true):return ""
    var msl:bool=point.get("seaLevel",false)
    var minimum:=ceili(float(site.minimumMSL)-(0. if msl else float(site.ground)))
    var at:="起点" if float(site.hazardDistance)<1. else "前方 %.1f km"%(site.hazardDistance*.001)
    var cause:="建筑或设施" if site.obstacle else "地形"
    return "%s%s净空不足，%s至少 %d m。"%[at,cause,"海拔" if msl else "离地",minimum]
