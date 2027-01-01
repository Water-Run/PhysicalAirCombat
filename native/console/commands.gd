# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Shared typed dispatcher for the player, built-in DSH and local MCP.
## Tokens are data. Never evaluate expressions, expand paths or start a shell.
const NAMES:={
    "get_sim_context":"Get-SimContext","get_flight_telemetry":"Get-FlightTelemetry","get_frame_fields":"Get-Frame",
    "get_damage_report":"Get-DamageReport","get_aircraft_catalog":"Get-Aircraft",
    "get_runways":"Get-Runway","get_settings":"Get-Settings","search_manual":"Find-Manual",
    "capture_screenshot":"Get-Screenshot","update_settings":"Set-Settings","export_flight_dump":"Export-FlightDump","set_chart_layers":"Set-ChartLayers","update_flight_plan":"Set-FlightPlan",
    "start_or_restart_sortie":"Invoke-Sortie","aircraft_command":"Invoke-Aircraft",
    "set_flight_controls":"Set-FlightControl","set_camera_view":"Set-CameraView",
    "assign_ai_order":"Set-AIOrder","inject_fault":"Set-Fault",
    "get_simulation_rate":"Get-SimRate","set_simulation_rate":"Set-SimRate",
    "get_flight_panel":"Get-FlightPanel","set_flight_panel":"Set-FlightPanel",
    "get_trials":"Get-Trials","set_trial":"Set-Trial","launch_trial":"Invoke-Trial"}
const EXAMPLES:={
    "get_sim_context":"Get-SimContext","get_flight_telemetry":"Get-FlightTelemetry -IncludePeers true",
    "get_frame_fields":'Get-Frame -Fields ["state.tas","state.crew","objects"]',
    "get_damage_report":"Get-DamageReport -OnlyDamaged true -EventLimit 8",
    "get_aircraft_catalog":"Get-Aircraft -Aircraft F-15C","get_runways":"Get-Runway -Query 厦门",
    "get_settings":"Get-Settings","search_manual":"Find-Manual -Query 副翼",
    "capture_screenshot":"Get-Screenshot -Label cockpit","export_flight_dump":"Export-FlightDump","update_settings":'Set-Settings -Changes {"fov":70}',
    "set_chart_layers":"Set-ChartLayers -Places true -Stations false",
    "update_flight_plan":"Set-FlightPlan -Aircraft F-15C -Runway ZSAM -Hour 16.5",
    "start_or_restart_sortie":"Invoke-Sortie -Action start","aircraft_command":"Invoke-Aircraft -Key gear -Value 1",
    "set_flight_controls":"Set-FlightControl -Throttle 0.55 -Pitch -0.1",
    "set_camera_view":"Set-CameraView -Camera 2","assign_ai_order":"Set-AIOrder -Slot 1 -Intent follow",
    "inject_fault":"Set-Fault -Part engine1 -Severity 0.3 -Fire false",
    "get_simulation_rate":"Get-SimRate","set_simulation_rate":"Set-SimRate -Rate 0.25",
    "get_flight_panel":"Get-FlightPanel -Panel 1",
    "set_flight_panel":"Set-FlightPanel -Item meter_a -Source ground -Unit knots -Style dial -Enabled true",
    "get_trials":"Get-Trials -Query 机体撞地",
    "set_trial":'Set-Trial -Preset 53 -Aircraft B737-800 -Changes {"testHeight":20,"testPitch":14}',
    "launch_trial":"Invoke-Trial"}
# Short forms of the same typed aircraft command. They have no handlers or
# extra privileges of their own and are visible to both completion clients.
const OPERATIONS=preload("res://operations.gd")
const HELP_SUMMARY:="共 %d 条    Get-Help 命令名 查看参数和示例"
const CAPTIONS:={
    "Get-SimContext":"读取模拟器上下文","Get-FlightTelemetry":"读取实时飞行遥测",
    "Get-Frame":"查询同帧读数","Get-DamageReport":"生成逐部件受损报告",
    "Get-Aircraft":"查询机队性能图鉴","Get-Runway":"查询机场与跑道",
    "Get-Settings":"读取模拟器设置","Find-Manual":"检索飞行手册与键位",
    "Get-Screenshot":"截取实时 3D 画面","Export-FlightDump":"导出飞行 Dump",
    "Set-Settings":"修改模拟器设置","Set-ChartLayers":"设置航图图层","Set-FlightPlan":"修改飞行计划",
    "Invoke-Sortie":"架次起飞 / 重开","Invoke-Aircraft":"操纵飞机","Set-FlightControl":"调整飞行操纵",
    "Set-CameraView":"切换视角","Set-AIOrder":"编队指令","Set-Fault":"设置故障",
    "Get-SimRate":"查询模拟倍率","Set-SimRate":"设置模拟倍率",
    "Get-FlightPanel":"读取仪表面板","Set-FlightPanel":"设置仪表面板",
    "Get-Trials":"查询试验条件","Set-Trial":"修改试验条件","Invoke-Trial":"启动试验"}
static var SWITCHES:=OPERATIONS.console()

static func caption(id:String)->String:
    return CAPTIONS.get(NAMES.get(id,""),id)

static func _switch(name_:String)->String:
    for key in SWITCHES:
        if _norm(name_)==_norm(SWITCHES[key][0]):return key
    return ""

func catalog()->Array:
    var items:=NAMES.values()
    items.append("Clear")
    for row in SWITCHES.values():items.append(row[0])
    return items

func help_for(name_:String)->Dictionary:
    if name_.to_lower()=="get-command":
        return {"ok":true,"command":"Get-Command","description":"列出命令，支持按名称或说明搜索。",
            "syntax":"Get-Command [关键词]","parameters":{},"example":"Get-Command 配平"}
    if name_.to_lower()=="get-help":
        return {"ok":true,"command":"Get-Help","description":"查看命令的参数、用法和示例。",
            "syntax":"Get-Help [命令名]","parameters":{},"example":"Get-Help Get-Frame"}
    if name_.to_lower() in ["clear","cls","clear-host"]:
        return {"ok":true,"command":"Clear","description":"清空控制台输出，保留命令历史。也可按 Ctrl+L。",
            "syntax":"Clear","parameters":{},"example":"Clear"}
    var key:=_switch(name_)
    if key.is_empty():return describe(lookup(name_))
    var row:Array=SWITCHES[key]
    var choices:String=row[2] if row.size()>2 else "0 关闭或收起 / 1 打开或放下"
    var flag:="" if choices=="" else " -Value"
    var example:String=row[0]+flag+("" if flag=="" else " -0.1" if choices.begins_with("-") else " 1")
    return {"ok":true,"command":row[0],"description":row[1],"syntax":row[0]+flag,
        "parameters":{} if flag=="" else {"-Value":choices},"example":example}

func _switch_command(key:String,words:PackedStringArray)->Dictionary:
    var row:Array=SWITCHES[key]
    var value:=1.
    if row.size()==3 and row[2]=="":
        if words.size()!=1:return fail(str(row[0])+" 无需参数")
    else:
        if words.size()!=2 and not (words.size()==3 and words[1].to_lower()=="-value"):
            return fail("用法  "+str(help_for(words[0]).example))
        var token:=words[-1].to_lower()
        if row.size()==2 and token in ["on","off","true","false"]:token="1" if token in ["on","true"] else "0"
        if not token.is_valid_float():return fail("请输入有效数值")
        value=float(token)
    return prepare("aircraft_command",{"commands":[{"key":key,"value":value}]})

static func _switch_error(key:String,value:float)->String:
    if not SWITCHES.has(key):return "无法识别座舱指令 "+key
    var row:Array=SWITCHES[key]
    var valid:=false
    match key:
        "mode":valid=value==floorf(value) and value>=1. and value<=7.
        "extinguish":valid=value in [1.,2.]
        "wipers":valid=value in [0.,1.,2.]
        "flaps":valid=value in [0.,.5,1.]
        "trim","roll_trim","yaw_trim","split","cursor_x","cursor_y":valid=absf(value)<=1.
        _:
            if row.size()==3 and row[2]=="":
                return "" if value==1. else str(row[0])+" 是一次性动作，请省略数值或填 1"
            valid=value in [0.,1.]
    if valid:return ""
    return "%s 允许值  %s"%[row[0],row[2] if row.size()>=3 else "0 / 1"]

static func _switch_values(key:String)->Array:
    if not SWITCHES.has(key):return []
    var row:Array=SWITCHES[key]
    if row.size()==2:return ["0","1","on","off"]
    if row[2]=="":return []
    match key:
        "extinguish":return ["1","2"]
        "wipers":return ["0","1","2"]
        "flaps":return ["0","0.5","1"]
        "mode":return ["1","2","3","4","5","6","7"]
        _:return ["-1","0","1"]
const RANGES:={"camera":[0,11],"hour":[0.,23.99999],"fuel":[0.,1.],"externalFuel":[0.,1.],"loadout":[0,3],"pitch":[-1,1],
    "roll":[-1,1],"yaw":[-1,1],"throttle":[0,1],"brake":[0,1],"event_limit":[0,40],
    "duration":[1,120],"advance_seconds":[0,5],"severity":[.1,2.]}
var kernel:Node
var sim:Node
var executed:=0
signal ran(command:String,origin:String,ok:bool)

func setup(k:Node,tools:Node)->void:
    kernel=k
    sim=tools

static func fail(message:String)->Dictionary:
    return {"ok":false,"error":message}

static func _token_error(message:String,index:int)->Dictionary:
    return {"ok":false,"error":message,"invalid_token":index}

# Derive character positions only after an error. Use the dispatcher's
# original tokens so spaces, quoted flags and repeated arguments are unambiguous.
static func problem_span(command:String,result:Dictionary)->Vector2i:
    var none:=Vector2i(-1,-1)
    if not result.has("invalid_token") and not result.has("invalid_parameter"):return none
    var scan:=_split(command)
    if not scan.ok:return none
    var tokens:PackedStringArray=scan.tokens
    var index:=int(result.get("invalid_token",-1))
    var parameter:=_norm(str(result.get("invalid_parameter","")))
    var pos:=0
    for i in tokens.size():
        var word:=tokens[i]
        var begin:=command.find(word,pos)
        if begin<0:return none
        pos=begin+word.length()
        if i==index:return Vector2i(begin,pos)
        if not parameter.is_empty() and word.begins_with("-") and _norm(word)==parameter:
            if i+1<tokens.size():
                var value_start:=command.find(tokens[i+1],pos)
                if value_start>=0:pos=value_start+tokens[i+1].length()
            return Vector2i(begin,pos)
    return none

static func _norm(s:String)->String:
    return s.to_lower().replace("_","").replace("-","")

static func param(key:String)->String:
    var s:=""
    for word in key.split("_",false):s+=word.left(1).to_upper()+word.substr(1)
    return "-"+s

static func lookup(name_:String)->String:
    for key in NAMES:
        if _norm(name_)==_norm(NAMES[key]) or name_==key:return key
    return ""

static func _split(command:String)->Dictionary:
    if command.length()>8192:return fail("命令超过 8192 个字符")
    var tokens:=PackedStringArray()
    var quote:=""
    var stack:=""
    var buffer:=""
    var escape:=false
    for c in command.strip_edges():
        if escape:
            buffer+=c
            escape=false
        elif quote!="":
            buffer+=c
            if c=="\\" and quote=='"':escape=true
            elif c==quote:quote=""
        elif c=='"' or c=="'":
            quote=c
            buffer+=c
        elif c=="[" or c=="{":
            if stack.length()>8:return fail("数据嵌套过深")
            stack+="]" if c=="[" else "}"
            buffer+=c
        elif c=="]" or c=="}":
            if not stack.ends_with(c):return fail("括号没有配对")
            stack=stack.left(-1)
            buffer+=c
        elif stack.is_empty() and c in [" ","\t"]:
            if buffer!="":tokens.append(buffer)
            buffer=""
        elif stack.is_empty() and c in ["|",";","&","\n","\r","<",">"]:
            return fail("一次只执行一条模拟器命令")
        else:buffer+=c
    if quote!="" or not stack.is_empty():return fail("请补全引号或括号")
    if buffer!="":tokens.append(buffer)
    return {"ok":true,"tokens":tokens}

func _props(id:String)->Dictionary:
    var schema:Dictionary=kernel.get_tool(id).get("parameters",{})
    var fields:Dictionary=schema.get("properties",{}).duplicate(true)
    if id=="aircraft_command":
        fields.key={"type":"string","enum":SWITCHES.keys()}
        fields.value={"type":"number"}
    return fields

func describe(id:String)->Dictionary:
    if not NAMES.has(id) or not kernel.has_tool(id):return fail("未找到命令。输入 Get-Command 查看列表")
    var entry:Dictionary=kernel.get_tool(id)
    var syntax:String=NAMES[id]
    var options:={}
    var fields:=_props(id)
    for key in fields:
        var f:Dictionary=fields[key]
        var arg:=param(key)
        var type:=str(f.get("type","编号或名称"))
        var note:=str(f.get("description",""))
        if f.has("enum"):note+="   "+" / ".join(f["enum"].map(func(v):return str(v)))
        var required:bool=key in entry.parameters.get("required",[])
        options[arg]=(type+"    "+note).strip_edges()
        syntax+=" "+(arg if required else "["+arg+"]")
    if id=="aircraft_command":syntax="Invoke-Aircraft -Key 名称 [-Value 数值] 或 Invoke-Aircraft -Commands 数组"
    return {"ok":true,"command":NAMES[id],"description":entry.description,"syntax":syntax,
        "parameters":options,"example":EXAMPLES[id]}

func complete(input:String)->PackedStringArray:
    var result:=PackedStringArray()
    # Do not offer a flag inside a pasted JSON array or a quoted string.
    # A complete token must have the same boundaries as the dispatcher.
    var scanned:=_split(input)
    if not scanned.ok:return result
    var pieces:PackedStringArray=scanned.tokens
    var more:=input.ends_with(" ") or input.ends_with("\t")
    var prefix:="" if more or pieces.is_empty() else pieces[-1].to_lower()
    var n:=pieces.size()-(0 if more else 1)
    if n<=0 or (n==1 and pieces[0].to_lower()=="get-help"):
        for name_ in ["Get-Command","Get-Help"]+catalog():
            if name_.to_lower().begins_with(prefix):result.append(name_)
        return result
    var alias:=_switch(pieces[0])
    if alias!="":
        var row:Array=SWITCHES[alias]
        if row.size()==3 and row[2]=="":return result
        if n==1 and "-value".begins_with(prefix):result.append("-Value")
        if n!=1 and (n!=2 or pieces[1].to_lower()!="-value"):return result
        for v in _switch_values(alias):
            if v.begins_with(prefix):result.append(v)
        return result
    var id:=lookup(pieces[0])
    if id=="":return result
    var props:=_props(id)
    var prior:=_norm(pieces[n-1])
    var supplied:={}
    for i in range(1,n):
        if pieces[i].begins_with("-"):supplied[_norm(pieces[i])]=true
    var values:Array=[]
    for key in props:
        if _norm(key)!=prior or not pieces[n-1].begins_with("-"):continue
        var p:Dictionary=props[key]
        # A bare boolean is complete before another flag. Every other
        # parameter still needs its value, even if it begins with a minus.
        if p.get("type")=="boolean" and prefix.begins_with("-"):break
        if p.has("enum"):values=p["enum"]
        elif id=="aircraft_command" and key=="value":
            for i in range(1,n-1):
                if pieces[i].to_lower()=="-key":values=_switch_values(pieces[i+1].to_lower())
        elif p.get("type")=="boolean":values=["true","false"]
        elif key in ["aircraft","opponent","wingman","opposingWingman"] and is_instance_valid(sim.app.home):
            values=sim.app.home.aircraft_options if key=="aircraft" and id=="update_flight_plan" else sim.app.home.catalog
        elif key=="runway":values=sim.app.fields.map(func(f):return f.id)
        elif key=="weather":values=sim.HOME.WEATHER
        elif key=="part":values=sim.PART_ALIASES.keys()
        for val in values:
            if str(val).to_lower().begins_with(prefix) and not str(val) in result:result.append(str(val))
        return result
    for key in props:
        var token:=param(key)
        if id=="aircraft_command":
            if supplied.has("commands") and key in ["key","value"]:continue
            if (supplied.has("key") or supplied.has("value")) and key=="commands":continue
        if id=="get_frame_fields":
            if supplied.has("fields") and key in ["find","limit","offset"]:continue
            if (supplied.has("find") or supplied.has("limit") or supplied.has("offset")) and key=="fields":continue
        if not token.to_lower().begins_with(prefix):continue
        if supplied.has(_norm(token)):continue
        result.append(token)
    return result

func parse(command:String)->Dictionary:
    var scan:=_split(command)
    if not scan.ok:return scan
    var words:PackedStringArray=scan.tokens
    if words.is_empty():return fail("请输入命令")
    var name_:=words[0].to_lower()
    if name_ in ["clear","cls","clear-host"]:
        if words.size()!=1:return fail("Clear 无需参数")
        return {"ok":true,"info":{"ok":true,"clear_console":true}}
    if name_=="get-command" or (name_=="get-help" and words.size()==1):
        if words.size()>2:return fail("用法  Get-Command [关键词]")
        var items:=catalog()
        if words.size()==2:
            var pattern:=words[1].replace("*","").to_lower()
            items=items.filter(func(item):return item.to_lower().contains(pattern) or str(help_for(item).get("description","")).contains(pattern))
        return {"ok":true,"info":{"ok":true,"commands":items,"help":HELP_SUMMARY%items.size()}}
    if name_=="get-help":
        if words.size()!=2:return fail("用法  Get-Help 命令名")
        var help:=help_for(words[1])
        if not help.ok:return help
        return {"ok":true,"info":help}
    var alias:=_switch(words[0])
    if not alias.is_empty():return _switch_command(alias,words)
    var id:=lookup(words[0])
    if id=="":return _token_error("无法识别命令。使用 Tab 补全或 Get-Command 查看列表",0)
    var props:=_props(id)
    var args:={}
    var i:=1
    while i<words.size():
        var name:=""
        if words[i].begins_with("-"):
            for key in props:
                if _norm(key)==_norm(words[i]):name=key;break
            if name=="":return _token_error("未知参数 "+words[i],i)
            i+=1
        elif props.size()==1:name=props.keys()[0]
        elif id=="get_flight_telemetry":name="include_peers"
        else:return _token_error("参数名前应有短横线，例如 -Aircraft",i)
        if args.has(name):return _token_error("重复参数 "+param(name),i-1)
        var kind:String=props[name].get("type","")
        if kind=="boolean" and (i==words.size() or words[i].begins_with("-")):
            args[name]=true
            continue
        if i==words.size():return _token_error("缺少参数值 "+param(name),i-1)
        var raw:=words[i]
        i+=1
        var quoted:=raw.begins_with('"') or raw.begins_with("'")
        if quoted:
            if raw.length()<2 or raw.right(1)!=raw.left(1):return fail("引号没有配对")
            if raw.begins_with('"') and kind in ["string",""]:
                var literal:=JSON.new()
                if literal.parse(raw)!=OK or not literal.data is String:return fail("字符串格式错误，请检查引号和转义")
                raw=literal.data
            else:raw=raw.substr(1,raw.length()-2)
        if kind=="array" or kind=="object":
            var json:=JSON.new()
            if json.parse(raw)!=OK:return _token_error("参数 "+param(name)+" 需要有效的 JSON",i-1)
            args[name]=json.data
        elif kind=="boolean":
            if not raw.to_lower() in ["true","false","$true","$false","1","0"]:return _token_error("布尔值应为 true 或 false",i-1)
            args[name]=raw.to_lower() in ["true","$true","1"]
        elif kind=="integer" or (kind=="" and not quoted and raw.is_valid_int()):
            if not raw.is_valid_int():return _token_error("参数 "+param(name)+" 需要整数",i-1)
            args[name]=int(raw)
        elif kind=="number":
            if id=="aircraft_command" and name=="value" and raw.to_lower() in ["on","off","true","false","$true","$false"]:
                raw="1" if raw.to_lower() in ["on","true","$true"] else "0"
            if not raw.is_valid_float():return _token_error("参数 "+param(name)+" 需要数字",i-1)
            args[name]=float(raw)
        else:args[name]=raw
    if id=="aircraft_command" and (args.has("key") or args.has("value")):
        if args.has("commands") or not args.has("key"):return fail("请用 -Key 名称 -Value 数字，或单独传入 -Commands 数组")
        args={"commands":[{"key":str(args.key).to_lower(),"value":args.get("value",1.)}]}
    return prepare(id,args)

# A tool receipt can seed an editable prompt only when the normal player
# parser reproduces the same call. Never carry over an approval.
func editable_line(id:String,args:Dictionary)->String:
    if not NAMES.has(id):return ""
    var words:=PackedStringArray([NAMES[id]])
    for key in args:
        if not (key is String or key is StringName):return ""
        words.append(param(key))
        var value:Variant=args[key]
        if value is float and is_finite(value) and value==floor(value) and absf(value)<9e15:
            words.append(str(int(value)))
        else:words.append(JSON.stringify(value,"",false,true))
    var line:=" ".join(words)
    var parsed:=parse(line)
    if parsed.get("id")!=id or parsed.get("args")!=args:return ""
    return line

static func _validate(value:Variant,rule:Dictionary,path:String,depth:=0,issue:Dictionary={})->String:
    if depth>6:return "参数嵌套过深"
    var kind:=str(rule.get("type",""))
    var num:=value is int or value is float
    if num and not is_finite(value):return "数值无效 "+path
    if kind=="object":
        if not value is Dictionary:return "需要键值对象 "+path
        if value.size()>64:return "参数过多 "+path
        for key in rule.get("required",[]):
            if not value.has(key):return "缺少必需参数 "+param(key)
        if rule.has("properties"):
            for key in value:
                # Assignment through a GDScript property uses StringName,
                # while JSON uses String. Validate both against the same schema.
                if not (key is String or key is StringName) or not rule.properties.has(str(key)):return "未知参数 "+str(key)
                var bad:=_validate(value[key],rule.properties[str(key)],str(key),depth+1)
                if bad!="":
                    if depth==0:issue["invalid_parameter"]=str(key)
                    return bad
    elif kind=="array":
        if not value is Array or value.size()>64:return "需要长度不超过 64 的数组 "+path
        if rule.has("items"):
            for item in value:
                var bad:=_validate(item,rule.items,path+"[]",depth+1)
                if bad!="":return bad
    elif (kind=="integer" and (not num or value!=floor(value))) or (kind=="number" and not num):
        return "数字类型不符 "+param(path)
    elif kind=="boolean" and not value is bool:return "需要 true 或 false  "+param(path)
    elif kind=="string" and not value is String:return "需要文本 "+param(path)
    elif kind=="" and not num and not value is String:return "需要编号或名称 "+param(path)
    if rule.has("enum") and not value in rule["enum"]:return "选项无效 "+param(path)
    if num and RANGES.has(path) and (value<RANGES[path][0] or value>RANGES[path][1]):
        return "%s 超出范围  %s 至 %s"%[param(path),RANGES[path][0],RANGES[path][1]]
    return ""

func prepare(id:String,args:Dictionary)->Dictionary:
    if not kernel.has_tool(id) or not NAMES.has(id):return fail("命令未注册 "+id)
    var entry:Dictionary=kernel.get_tool(id)
    var issue:={}
    var invalid:=_validate(args,entry.parameters,"",0,issue)
    if invalid!="":return fail(invalid).merged(issue)
    if id=="aircraft_command":
        if args.commands.is_empty() or args.commands.size()>32:return fail("座舱指令每次需要 1 至 32 项")
        for command in args.commands:
            var switch_error:=_switch_error(command.key,float(command.get("value",1.)))
            if switch_error!="":return fail(switch_error)
    if id=="update_settings":
        for v in args.changes.values():
            if not (v is bool or v is int or v is float or v is String):return fail("设置值需要标量")
    var read_only:bool=entry.category in ["query","multimodal"]
    if not read_only and sim.reviewing():return fail("回放只允许查询")
    var approval:Dictionary=sim.requires_approval_for(id,args)
    return {"ok":true,"id":id,"args":args.duplicate(true),"read_only":read_only,
        "confirm":bool(entry.requires_approval or approval.required),"reason":approval.reason}

func line(command:String,origin:="player",confirmed:=false,query_only:=false)->Dictionary:
    var spec:=parse(command)
    if not spec.ok:return spec
    if spec.has("info"):return spec.info
    return await dispatch(spec.id,spec.args,origin,confirmed,query_only)

func dispatch(id:String,args:Dictionary,origin:String,confirmed:=false,query_only:=false)->Dictionary:
    var spec:=prepare(id,args)
    if not spec.ok:return spec
    if query_only and not spec.read_only:return fail("当前只允许查询")
    if origin=="mcp" and id=="capture_screenshot":return fail("MCP 不读取本机画面")
    var entry:Dictionary=kernel.get_tool(id)
    var hook:Dictionary=kernel.run_hooks("before_tool",{"name":id,"arguments":spec.args.duplicate(true),
        "blocked":false,"reason":"","source":origin})
    if hook.get("blocked",false):return fail(hook.get("reason","操作已被拦截"))
    var actual:Variant=hook.get("arguments",spec.args)
    if not actual is Dictionary:return fail("命令参数无效")
    var checked:=prepare(id,actual)
    if not checked.ok:return checked
    # A one-time approval applies only to the reviewed arguments.
    if (checked.confirm or spec.confirm or (origin=="dsh" and confirmed and not spec.read_only)) and (not confirmed or actual!=args):
        return {"ok":false,"needs_confirmation":true,"error":checked.reason if checked.reason!="" else "需要确认此操作"}
    var handler:Callable=entry.handler
    if not handler.is_valid():return fail("命令不可用")
    # Local screenshots are invoked by the foreground console only. The
    # origin cannot be supplied as a command parameter or model argument.
    var raw:Variant
    if id=="capture_screenshot" and origin=="player" and sim.has_method("capture_console"):
        raw=await sim.capture_console(actual)
    else:
        raw=await handler.call(actual)
    var out:Dictionary=raw if raw is Dictionary else {"ok":true,"result":raw}
    kernel.run_hooks("after_tool",{"name":id,"arguments":actual,"result":out,"source":origin})
    executed+=1
    ran.emit(NAMES[id],origin,out.get("ok",false))
    return out
