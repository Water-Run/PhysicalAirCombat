# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## The drive number in an engine event and a structural part number use
## different namespaces. Resolve both including a peer in a replay.
const R=preload("res://components/registry.gd")
const INVENTORY=preload("res://aircraft_inventory.gd")
const HISTORY=preload("res://flight_history.gd")
const VIEW=preload("res://inspection.gd")
const GAUGE=preload("res://flight_gauge.gd")
const UI=preload("res://ui_language.gd")
const OVERLAY=preload("res://overlay.gd")
var errors:=0
var checked:=0

func check(ok:bool,where:String)->void:
    if not ok:
        errors+=1
        push_error(where)

func names(id:String,lang:String)->void:
    var engines:Array=R.profiles[id].engines
    var frame:={"slot":1,"own":{"id":"peer"},"peers":[{"slot":2,"id":id}]}
    var printed:={}
    for i in engines.size():
        var title:=INVENTORY.engine_name(id,i)
        var label:=UI.text(title)
        check(not label.is_empty() and not printed.has(label),id+" "+lang+" duplicate "+label)
        printed[label]=true
        if lang in UI.DATA.LANGUAGES:check(label!=title,lang+" untranslated "+title)
        check(VIEW.label(7+i if i<2 else 14+i,id)==title,id+" damage part")
        if i==0:check(GAUGE.measure("rpm","auto",{},{"id":id},0)[0].begins_with(title),id+" gauge")
        for event in ["engine_on","engine_off"]:
            var change:={"key":event,"actor":2,"target":-1,"part":i}
            var note:=HISTORY.replay_note(change,frame)
            check(UI.text(note).begins_with(label),id+" event "+note)
        if engines.size()==1:
            check(INVENTORY.switch_name(id,0)=="发动机" and INVENTORY.switch_name(id,1)=="",id+" single switch")
        elif engines.size()==2:check(INVENTORY.switch_name(id,i)==title,id+" dual switch")
        if engines.size()==8:
            var position:int=1
            for motor in engines:
                if motor.point[1]<engines[i].point[1]:position+=1
            check(title.ends_with(" "+str(position)),id+" engine number "+title)
        checked+=1

func cumulative()->void:
    var history:=HISTORY.new()
    var contact:={"key":"collision","tick":12,"lastTick":12,"actor":0,"target":1,"part":5,"seq":4,
        "workJ":.2,"patches":1,"slideJ":.2,"frictionHeatJ":.16,"wearWorkJ":.0001,
        "received":[{"part":5,"openingM2":0.,"workJ":.2}]}
    var sample:={"own":{"id":"J-7G"},"state":{},"slot":0,"tick":13,"hz":120,"events":[contact]}
    history.record(sample)
    var more:Dictionary=contact.duplicate(true)
    more.patches=2
    more.lastTick=13
    more.workJ=.6
    more.received[0].workJ=.6
    sample.events=[more]
    sample.tick=14
    history.record(sample)
    check(history.logs.size()==1 and history.logs[0].workJ==.6,"lost cumulative work")
    check(HISTORY.receipt(more,sample).lines.size()==5,"missing energy breakdown")
    check(HISTORY.energy(.2)!="0 J","small collision rounded away")
    # Contact openings are recorded in integer square millimetres. Keep
    # that precision in the table even at a half-tenth rounding boundary.
    var row:Dictionary=more.duplicate(true)
    row.received=[]
    for mm2 in [3960,190,240,35]:
        row.received.append({"part":5,"openingM2":mm2*1.e-6,"workJ":.15})
    for order in 2:
        var receipt:=HISTORY.receipt(row,sample)
        check(receipt.summary.ends_with("44.25 cm²"),"total aperture "+str(order))
        check(is_equal_approx(receipt.cut,.004425),"receipt changed recorded area")
        row.received.reverse()
    check(HISTORY.area(.000035)=="0.35 cm²" and HISTORY.area(.000001)=="0.01 cm²","small aperture")
    check(HISTORY.area(.000190)=="1.9 cm²" and HISTORY.area(.1)=="0.100 m²","aperture units")
    check(HISTORY.area(.1005)=="0.101 m²","half of 0.001 m² rounds up")
    sample.events=[contact]
    history.record(sample)
    check(history.logs.size()==1 and history.logs[0].patches==2,"stale contact replaced latest work")

func _initialize()->void:
    R.configure({"core":ProjectSettings.globalize_path("res://../data"),"roots":[]})
    R.ready()
    for lang in ["zh_CN","zh_TW"]+UI.DATA.LANGUAGES:
        UI.install(lang)
        for file in DirAccess.get_files_at("res://components/known/aircraft"):
            if file.ends_with(".json"):names(file.get_basename(),lang)
    UI.install("zh_CN")
    cumulative()
    check(checked>0,"no installed motors")
    print(checked," engine and language pairs, ",errors," errors")
    quit(int(errors>0))
