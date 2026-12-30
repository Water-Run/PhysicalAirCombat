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

static func _resolve(frame:Dictionary,path:String)->Dictionary:
    var value:Variant=frame
    var parts:=path.split(".",true)
    var name_:=path
    if path.length()>240 or parts.size()>12:return {"status":"invalid_path"}
    if frame.get("own",{}).get("end",0)==6 and parts[0] in ["state","own"] and path not in ["own.end","own.id","own.slot","own.damage"]:
        return {"status":"retired"}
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
        if value.size()>32 or (not value.is_empty() and (value[0] is Dictionary or value[0] is Array)):
            answer={"status":"group","count":value.size()}
            if SELECTORS.has(name_):
                var keys:=[]
                for i in mini(value.size(),96):
                    if value[i] is Dictionary and value[i].has(SELECTORS[name_]):keys.append(value[i][SELECTORS[name_]])
                answer["ids"]=keys
                answer["id_field"]=SELECTORS[name_]
    if UNITS.has(name_):answer["unit"]=UNITS[name_]
    elif name_.ends_with("KgS"):answer["unit"]="kg/s"
    elif name_.ends_with("Kg"):answer["unit"]="kg"
    elif name_.ends_with("Pa"):answer["unit"]="Pa"
    return answer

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
    if keys.is_empty():
        out["groups"]=frame.keys()
        keys=["state","own","objects","peers","events"]
    for path in keys:
        if not path is String or path.is_empty():return {"ok":false,"error":"请用非空字段名组成数组"}
        out.fields[path]=_resolve(frame,path)
    return out
