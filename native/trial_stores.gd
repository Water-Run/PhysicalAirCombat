# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The simulation supplies the equipment catalogue. Keep stable IDs across
## language changes, and never infer a family from the spelling of a name.
const NAMES=preload("res://designations.gd")
const FRAGMENT:=3
const ROD:=4
const INERT:=5
const KINDS:={FRAGMENT:"fragment",ROD:"rod"}
const LABELS:={"fragment":"破片式","rod":"杆式","unknown":"分类待核"}
var entries:Dictionary={}
var guns:Dictionary={}
const UI=preload("res://ui_language.gd")
const ROUNDS:=["随炮型","实心对照","破片","破片燃烧"]

static func round_name(kind:int)->String:
    return UI.text(ROUNDS[kind]) if kind>=0 and kind<ROUNDS.size() else ""

static func _id(value:Variant)->int:
    if not (value is int or value is float) or not is_finite(value):return -1
    if value<2 or value>=NAMES.STORES.size() or int(value)!=value:return -1
    return -1 if int(value) in NAMES.TANK_TYPES or int(value)==36 else int(value)

static func _clean(row:Variant)->Dictionary:
    if not row is Dictionary:return {}
    var code:=_id(row.get("id"))
    if code<0:return {}
    var kind:=str(row.get("kind","unknown"))
    if kind not in LABELS:kind="unknown"
    var mass:Variant=row.get("massKg")
    if not (mass is int or mass is float) or not is_finite(mass) or mass<=0.:mass=0.
    var family:=str(row.family).strip_edges() if row.get("family") is String else ""
    var source:=str(row.source).strip_edges() if row.get("source") is String else ""
    return {"id":code,"kind":kind,"family":family if not family.is_empty() else LABELS[kind],
        "massKg":float(mass),"massVerified":mass>0. and row.get("massVerified",false) is bool and bool(row.get("massVerified",false)),
        "source":source,"default":row.get("default",false) is bool and bool(row.get("default",false))}

func install(rows:Variant,cannon_types:Array=[])->void:
    entries.clear()
    guns.clear()
    for item in cannon_types:
        if item is Dictionary and item.get("name") is String and item.get("id",-1)==guns.size():
            guns[guns.size()]={"gun":int(item.id),"name":item.name,"massKg":item.massKg,
                "roundKind":int(item.get("roundKind",1))}
    if not rows is Array:return
    var seen:={}
    for item in rows:
        var row:=_clean(item)
        if row.is_empty():continue
        var code:int=row.id
        # A conflicting ID must never silently change a live trial.
        if seen.has(code):
            entries.erase(code)
            continue
        seen[code]=true
        if not preload("res://components/registry.gd").store(code).is_empty():
            entries[code]=row

func choices(mode:int,contact:bool)->Array[int]:
    var ids:Array[int]=[]
    if mode not in [FRAGMENT,ROD,INERT]:return ids
    for code in entries:
        var kind:String=entries[code].kind
        if mode==INERT or (kind!="unknown" and (contact or kind==KINDS[mode])):
            ids.append(code)
    return ids

func preferred(mode:int,contact:bool)->int:
    var ids:=choices(mode,contact)
    var desired:String=KINDS.get(mode,KINDS[FRAGMENT])
    for code in ids:
        if entries[code].default and entries[code].kind==desired:return code
    for code in ids:
        if entries[code].default:return code
    return ids[0] if not ids.is_empty() else -1

func select(draft:Dictionary,code:int)->bool:
    var mode:=int(draft.get("sandbox",0))
    var contact:=bool(draft.get("testContact",false))
    if code not in choices(mode,contact):return false
    draft.testWeapon=code
    if mode!=INERT:draft.sandbox=KINDS.find_key(entries[code].kind)
    else:draft.testContact=false
    return true

func matches(config:Dictionary)->bool:
    var mode:=int(config.get("sandbox",0))
    var code:=_id(config.get("testWeapon"))
    if not entries.has(code):return false
    if mode==INERT:return not bool(config.get("testContact",false))
    return mode in KINDS and entries[code].kind==KINDS[mode]

func snapshot(config:Dictionary)->Dictionary:
    if int(config.get("sandbox",0))==2:
        var gun:Dictionary=guns.get(int(config.get("testGun",0)),{}).duplicate()
        var kind:=int(config.get("testRoundKind",0))
        if not gun.is_empty() and kind>0 and kind<ROUNDS.size():gun.roundKind=kind
        return gun
    if not matches(config):return {}
    var row:Dictionary=entries[int(config.testWeapon)].duplicate()
    row.erase("default")
    return row

static func mass(row:Dictionary)->String:
    if row.massKg<=0.:return "未核实"
    return str(float(row.massKg))+" kg"+("" if row.massVerified else "（拟合）")

static func source_note(row:Dictionary)->String:
    var source:String=row.source if not row.source.is_empty() else "暂无可核对来源"
    return "资料来源　"+source

static func effect(mode:int,contact:bool)->String:
    if mode==INERT:return "未起爆"
    return "接触起爆" if contact else "近炸"

static func replay_note(header:Dictionary)->String:
    # Playback reads its own metadata. Changes to the current catalogue or
    # a missing historical ID must never change or reject recorded results.
    var config:Dictionary=header.get("config",{})
    var mode:=int(config.get("sandbox",0))
    if mode==2:
        var saved:Variant=header.get("trialGun")
        if not saved is Dictionary or saved.get("gun",-1)!=config.get("testGun",0):return ""
        if not saved.get("name") is String or not (saved.get("massKg") is float or saved.get("massKg") is int):return ""
        var note:="%s · 模拟弹丸 %.0f g · %d 枚"%[saved.name,float(saved.massKg)*1000.,int(config.get("testRoundCount",1))]
        var kind:Variant=saved.get("roundKind")
        if (kind is int or kind is float) and kind>0 and kind<ROUNDS.size() and int(kind)==kind:
            note+=" · "+round_name(int(kind))
        return note
    if mode not in [FRAGMENT,ROD,INERT]:return ""
    var code:=_id(config.get("testWeapon"))
    var title:=NAMES.store_title(code) if code>0 else "型号未记录"
    var recorded:Variant=config.get("testWeapon")
    if code<0 and (recorded is int or recorded is float) and is_finite(recorded) and recorded>0:
        title="旧型号 #%d"%int(recorded)
    var suffix:=effect(mode,config.get("testContact",false))
    var row:=_clean(header.get("trialStore"))
    if row.is_empty() or row.id!=code:return title+" · "+suffix+" · 未记录战斗部资料"
    return "%s · %s · %s · 战斗部总质量 %s"%[title,suffix,row.family,mass(row)]
