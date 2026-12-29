# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Stable flight-plan IDs. Only the expanded numerical conditions go into
## the host request and the recording, so future labels cannot change a rerun.
const TASK=preload("res://mission_types.gd")
const DEFAULT:="standard"
const LABELS:={
    "standard":["标准开场","標準開場","Standard"],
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
    0:[DEFAULT,"low","medium","high"],
    TASK.FORMATION:[DEFAULT,"close","wide","stepped"],
    TASK.DUEL:[DEFAULT,"pair_low","pair_high","pair_wide"]}
const STARTS:={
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

static func valid(task:int,key:String)->bool:
    return key==DEFAULT or key in choices(task)

static func selected(plan:Dictionary)->String:
    var requested:=str(plan.get("startPreset",DEFAULT))
    return requested if valid(int(plan.scenario),requested) else DEFAULT

static func describe(key:String)->String:
    if key==DEFAULT:
        return TASK.text("沿用任务的默认开场。","沿用任務的預設開場。","Use the mission's default starting conditions.")
    var d:Dictionary=STARTS[key]
    var value:=TASK.text("相对机场 %.0f m   ·   真空速 %.0f m/s","相對機場 %.0f m   ·   真空速 %.0f m/s",
        "Above field %.0f m   ·   TAS %.0f m/s")%[d.height,d.speed]
    if d.has("trail"):value+=TASK.text("   ·   横向 %.0f m   ·   后距 %.0f m","   ·   橫向 %.0f m   ·   後距 %.0f m",
        "   ·   Lateral %.0f m   ·   Trail %.0f m")%[d.lateral,d.trail]
    if d.has("offset"):value+=TASK.text("   ·   横向错开 %.0f m","   ·   橫向錯開 %.0f m","   ·   Lateral %.0f m")%d.offset
    return value

static func apply(plan:Dictionary,out:Dictionary)->void:
    var key:=selected(plan)
    if key==DEFAULT or int(out.get("players",1))!=1 or int(out.get("sandbox",0))!=0:return
    if int(plan.scenario)!=int(out.scenario):return
    out.airStart=STARTS[key].duplicate()
