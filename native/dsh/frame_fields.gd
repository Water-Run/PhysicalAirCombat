# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Discover and read only values already present in a public simulation
## packet. Never walk objects, invoke methods, parse code, or open paths.
const SCENE=preload("res://dsh/scene_context.gd")
const UNITS:={"velocity":"m/s (east, up, south)","position":"deg, deg, m MSL","tas":"m/s",
    "cas":"m/s","agl":"m AGL","altitude":"m MSL","climb":"m/s","wheelMps":"m/s",
    "speed":"m/s","nz":"g","loadG":"g","maxG":"g","minG":"g","limitG":"g",
    "pressurePa":"Pa","staticPa":"Pa","cabinPa":"Pa","ambientPa":"Pa","qbar":"Pa",
    "heading":"deg","alpha":"deg","pitch":"deg","bank":"deg","beta":"deg",
    "time":"s","age":"s","environmentTime":"s","airC":"°C","hz":"Hz","structureHz":"Hz",
    "tick":"step","fuel":"kg","mass":"kg","mach":"1","trackState":"status"}
const SELECTORS:={"objects":"id","peers":"slot","debris":"serial","wreckage":"serial","events":"seq"}
const RETIRED_FIELDS:=["own.end","own.id","own.slot","own.damage"]
const MAX_DEPTH:=12

static func _retired(frame:Dictionary,path:String)->bool:
    return frame.get("own",{}).get("end",0)==6 and path.get_slice(".",0) in ["state","own"] and path not in RETIRED_FIELDS

static func _resolve(frame:Dictionary,path:String)->Dictionary:
    var value:Variant=frame
    var parts:=path.split(".",true)
    var name_:=path
    if path.length()>240 or parts.size()>MAX_DEPTH:return {"status":"invalid_path"}
    if _retired(frame,path):return {"status":"retired"}
    for part in parts:
        if part.is_empty():return {"status":"invalid_path"}
        var portion:=part.get_slice("#",0)
        if value is Dictionary:
            if not value.has(portion):return {"status":"absent"}
            value=value[portion]
            name_=portion
        elif value is Array and part.is_valid_int():
            var idx:=int(part)
            if idx<0 or idx>=value.size():return {"status":"absent"}
            value=value[idx]
        else:return {"status":"invalid_path"}
        if part.contains("#"):
            var id:=part.get_slice("#",1)
            if not value is Array or not SELECTORS.has(portion) or not id.is_valid_int() or part.count("#")!=1:
                return {"status":"invalid_path"}
            var selected:Variant=null
            for row in value:
                if row is Dictionary and row.get(SELECTORS[portion])==int(id):
                    selected=row
                    break
            if selected==null:return {"status":"not_visible"}
            value=selected
    if value==null:return {"status":"unknown"}
    if value is Dictionary:
        return {"status":"group","fields":value.keys()}
    var answer:={"status":"ok","value":value}
    if value is Array:
        if value.size()>32 or value.any(func(v):return v is Dictionary or v is Array):
            answer={"status":"group","count":value.size()}
            if SELECTORS.has(name_):
                var keys:=[]
                for i in mini(value.size(),96):
                    if value[i] is Dictionary and value[i].has(SELECTORS[name_]):keys.append(value[i][SELECTORS[name_]])
                answer["ids"]=keys
                answer["id_field"]=SELECTORS[name_]
    if path=="state.controlPath.force":answer["unit"]="N"
    elif path=="state.controlPath.mostG":answer["unit"]="g"
    elif path=="state.roll":answer["unit"]="deg"
    elif UNITS.has(name_):answer["unit"]=UNITS[name_]
    elif name_.ends_with("KgS"):answer["unit"]="kg/s"
    elif name_.ends_with("Kg"):answer["unit"]="kg"
    elif name_.ends_with("Pa"):answer["unit"]="Pa"
    return answer

# Search packet keys only. Resolve each hit through the exact same path as
# an explicit read. Keep one page plus one lookahead, even for large frames.
static func _find(value:Variant,path:String,depth:int,page:Dictionary)->void:
    if depth>=MAX_DEPTH or page.more:return
    if value is Array:
        for i in value.size():
            if page.more:return
            if value[i] is Dictionary or value[i] is Array:
                _find(value[i],path+"."+str(i),depth+1,page)
    elif value is Dictionary:
        for key in value:
            if page.more:return
            if not key is String or key.is_empty() or "." in key or "#" in key:continue
            var field:String=key if path.is_empty() else path+"."+key
            if field.length()>240:continue
            if _retired(page.frame,field) and field!="own":continue
            if field.to_lower().contains(page.query) and not _retired(page.frame,field):
                if page.skip>0:page.skip-=1
                elif page.fields.size()>=page.limit:
                    page.more=true
                    return
                else:page.fields[field]=_resolve(page.frame,field)
            if value[key] is Dictionary or value[key] is Array:
                _find(value[key],field,depth+1,page)

static func read(app:Node,args:Dictionary)->Dictionary:
    var frame:=SCENE.snapshot(app)
    if frame.is_empty() or not frame.has("tick"):
        return {"ok":false,"status":"not_ready","error":"暂无飞行帧。可先使用 Get-SimContext 查询场景。"}
    if args.has("tick") and int(frame.tick)!=int(args.tick):
        var other:=SCENE.reference_frame(app,int(args.tick))
        if not other.ok:return other
        frame=other.frame
    var keys:Array=args.get("fields",[])
    var out:={"ok":true,"source":"replay" if app.mode==app.State.REPLAY else "live",
        "tick":frame.tick,"hz":frame.get("hz"),"slot":frame.get("slot"),"fields":{}}
    if args.has("find") or args.has("limit") or args.has("offset"):
        var query:=str(args.get("find","")).strip_edges().to_lower()
        if query.is_empty() or query.length()>240 or args.has("fields"):
            return {"ok":false,"error":"请单独用 -Find 搜索字段路径，或用 -Fields 指定字段。"}
        var offset:=int(args.get("offset",0))
        var limit:=int(args.get("limit",24))
        if offset<0:return {"ok":false,"error":"-Offset 应为非负数。","invalid_parameter":"offset"}
        if limit<1 or limit>64:return {"ok":false,"error":"-Limit 应为 1 至 64 的整数。","invalid_parameter":"limit"}
        var page:={"frame":frame,"fields":out.fields,"query":query,"skip":offset,"limit":limit,"more":false}
        _find(frame,"",0,page)
        out["offset"]=offset
        out["next_offset"]=offset+limit if page.more else null
        return out
    if keys.is_empty():
        out["groups"]=frame.keys()
        keys=["state","own","objects","peers","events"]
    for path in keys:
        if not path is String or path.is_empty():return {"ok":false,"error":"请用非空字段名组成数组"}
        out.fields[path]=_resolve(frame,path)
    return out
