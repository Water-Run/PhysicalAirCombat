# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Local trial editor. It changes initial conditions only. Slots, structures
## and contacts are the same ones the free flight session uses.
const ZONES=preload("res://ephemeris.gd")
const C=preload("res://carbon.gd")
const SPD=preload("res://airspeed_units.gd")
const SPEED_TITLES:={"testSpeed":"真空速","testPeerSpeed":"对象机真空速","testRelative":"相对速度"}
var speed_labels:Dictionary={}
var speed_mode:=-1
const RATES:=[.03125,.0625,.125,.25,.5,1.,2.]
const DESIGN=preload("res://designations.gd")
const STORES=preload("res://trial_stores.gd")
const PROFILE=preload("res://trial_profiles.gd")
const OFFSET_FIELDS:=["testOffset","testVertical","testAlong"]
var drag_state:Dictionary={}
var position_selected:=false
var phase_pickers:Dictionary={}
var number_boxes:Dictionary={}
var stores:=STORES.new()
const PRESETS:=[
    ["机腹擦地",1,9.,119.,6.,-3.,-2.,0.,0.,0,130.],
    ["翼尖撞地",1,26.,142.,23.,46.,-13.,0.,0.,0,130.],
    ["机鼻撞地",1,42.,178.,68.,0.,-25.,0.,0.,0,130.],
    ["机炮贯穿",2,1250.,179.,0.,0.,1.,.1,0.,0,715.],
    ["破片近炸",3,1250.,179.,0.,0.,1.,-.5,.3,0,265.],
    ["杆式近炸",4,1250.,179.,0.,0.,1.,.2,.45,2,245.],
    ["未爆嵌入",5,1150.,160.,0.,0.,0.,0.,0.,0,60.],
    ["主轮接地",1,6.,76.,1.5,0.,4.,0.,0.,0,130.,{"gear":true}],
    ["侧倾接地",1,9.,84.,3.5,12.,4.,0.,0.,0,130.,{"gear":true}],
    ["硬着陆",1,9.,84.,9.,0.,4.,0.,0.,0,130.,{"gear":true}],
    ["高速触地",1,62.,385.,136.,0.,-22.,0.,0.,0,130.],
    ["倒飞触地",1,22.,121.,13.,180.,-5.,0.,0.,0,130.],
    ["擦过翼尖",2,1250.,179.,0.,0.,1.,1.,.1,3,430.],
    ["上方掠过",2,1250.,179.,0.,0.,1.,0.,3.8,0,420.],
    ["斜向破片近炸",3,1250.,179.,0.,0.,1.,2.5,1.8,1,260.],
    ["偏置杆式近炸",4,1250.,179.,0.,0.,1.,4.2,.9,2,245.],
    ["低速接触",5,1150.,160.,0.,0.,0.,0.,0.,0,19.],
    ["平缓入水",1,4.,67.,1.2,0.,5.,0.,0.,0,130.,{"sea":true}],
    ["带坡度入水",1,4.,91.,2.,18.,3.,0.,0.,0,130.,{"sea":true}],
    ["高速擦水",1,6.,132.27,5.89,-.56,6.56,0.,0.,0,130.,{"sea":true}],
    ["陡降撞水",1,11.46,115.7,111.8,0.,-73.,0.,0.,0,130.,{"sea":true}],
    ["放轮入水",1,4.,67.,1.2,0.,5.,0.,0.,0,130.,{"sea":true,"gear":true}],
    ["大角度撞水",1,24.,185.,114.,0.,-36.,0.,0.,0,130.,{"sea":true}],
    ["相向飞行",1,1250.,130.,0.,0.,1.,0.,0.,0,130.,{"pair":true}],
    ["侧向错开",1,1250.,130.,0.,0.,1.,5.,0.,0,130.,{"pair":true}],
    ["高度错开",1,1250.,130.,0.,0.,1.,0.,2.5,0,130.,{"pair":true}],
    ["双机低速",1,1250.,85.,0.,0.,1.,0.,0.,0,85.,{"pair":true}],
    ["双机高速",1,1250.,285.,0.,0.,1.,0.,0.,0,285.,{"pair":true}],
    ["翼尖交会",1,1250.,130.,0.,0.,1.,8.,0.,0,130.,{"pair":true}],
    ["低空弹射",1,62.,92.,1.,0.,4.,0.,0.,0,130.],
    ["高空弹射",1,8850.,206.,0.,0.,1.,0.,0.,0,130.],
    ["倒飞弹射",1,215.,125.,3.,180.,-1.,0.,0.,0,130.],
    ["空中再启动",1,2450.,154.,3.,0.,0.,0.,0.,0,130.,{"cold":true}],
    ["无动力滑翔",1,860.,125.,6.,0.,-3.,0.,0.,0,130.,{"cold":true}],
    ["海上弹射",1,155.,162.,4.,0.,-1.,0.,0.,0,130.,{"sea":true}],
    ["晴空平飞",1,2210.,175.,0.,0.,1.,0.,0.,0,130.],
    ["穿越云底",1,2210.,175.,0.,0.,1.,0.,0.,0,130.,{"weather":1}],
    ["低云进近",1,620.,95.,4.,0.,3.,0.,0.,0,130.,{"gear":true,"weather":2}],
    ["阵雨进近",1,620.,95.,4.,0.,3.,0.,0.,0,130.,{"gear":true,"weather":3}],
    ["强对流",1,2210.,175.,0.,0.,1.,0.,0.,0,130.,{"weather":4}],
    ["台风环境",1,2210.,175.,0.,0.,1.,0.,0.,0,130.,{"weather":5}],
    ["正侧相撞",1,1250.,130.,0.,0.,1.,7.,0.,0,176.,{"pair":true,"aspect":90.,"lead":.45,"peer":"MiG-29A"}],
    ["机翼切机身",1,1250.,130.,0.,0.,1.,-5.,0.,0,176.,{"pair":true,"aspect":90.,"lead":.45,"peer":"MiG-29A"}],
    ["同向追尾",1,1250.,100.,0.,0.,1.,0.,0.,0,185.,{"pair":true,"aspect":0.}],
    ["斜向交叉",1,1250.,165.,0.,8.,2.,1.,0.,0,158.,{"pair":true,"aspect":-60.,"lead":.5,"pitch":-3.,"sink":9.}],
    ["接触起爆",3,1250.,179.,0.,0.,1.,0.,0.,0,265.,{"contact":true}],
    # Additional presets keep their actual entry altitude in metres. They
    # do not force the first contact, a separation or any other outcome.
    ["轻载接地",1,6.,74.,.9,0.,4.,0.,0.,0,130.,{"gear":true,"flaps":1.,"power":.18,"fuel":18.}],
    ["满油接地",1,6.,74.,.9,0.,4.,0.,0.,0,130.,{"gear":true,"flaps":1.,"power":.18,"fuel":100.}],
    ["前轮低姿态",1,7.,80.,3.5,0.,-5.,0.,0.,0,130.,{"gear":true}],
    ["左主轮偏低",1,9.,82.,3.1,-9.,3.,0.,0.,0,130.,{"gear":true,"flaps":.5}],
    ["右主轮偏低",1,9.,82.,3.1,9.,3.,0.,0.,0,130.,{"gear":true,"flaps":.5}],
    ["雨中接地",1,11.,83.,4.,0.,4.,0.,0.,0,130.,{"gear":true,"flaps":1.,"weather":3,"power":.15}],
    ["高速平接",1,8.,123.,4.6,0.,.3,0.,0.,0,130.,{"gear":true,"power":.05}],
    ["大仰角擦尾",1,10.,78.,16.,0.,18.,0.,0.,0,130.,{"power":.02}],
    ["左翼低掠",1,19.,104.,12.,-34.,1.,0.,0.,0,130.],
    ["右翼低掠",1,19.,104.,12.,34.,1.,0.,0.,0,130.],
    ["左倾侧撞",1,45.,157.,44.,-86.,-10.,0.,0.,0,130.],
    ["右倾侧撞",1,45.,157.,44.,86.,-10.,0.,0.,0,130.],
    ["近垂直俯冲",1,141.,166.,155.,0.,-73.,0.,0.,0,130.],
    ["失速下坠",1,42.,55.,39.,12.,18.,0.,0.,0,130.,{"cold":true}],
    ["无动力迫降",1,14.,89.,6.5,0.,4.,0.,0.,0,130.,{"cold":true,"flaps":.5}],
    ["倒扣滑撞",1,14.,142.,12.,159.,-4.,0.,0.,0,130.,{"cold":true}],
    ["暴雨擦地",1,19.,123.,16.,-7.,-2.,0.,0.,0,130.,{"weather":4}],
    ["低尾触水",1,9.,77.,14.,0.,14.,0.,0.,0,130.,{"sea":true,"cold":true}],
    ["单侧翼尖入水",1,17.,115.,10.,-28.,0.,0.,0.,0,130.,{"sea":true}],
    ["倒置入水",1,29.,99.,23.,179.,-8.,0.,0.,0,130.,{"sea":true}],
    ["风雨迫降",1,9.,86.,7.2,0.,5.,0.,0.,0,130.,{"sea":true,"weather":3,"flaps":1.,"cold":true}],
    ["平行掠过",1,1510.,138.,0.,0.,1.,48.,0.,0,195.,{"pair":true,"aspect":0.,"lead":1.}],
    ["上方交叉",1,2200.,169.,0.,0.,2.,0.,22.,0,148.,{"pair":true,"aspect":75.,"lead":.9}],
    ["交叉下降",1,1750.,158.,0.,0.,1.,0.,0.,0,176.,{"pair":true,"aspect":122.,"lead":.75,"sink":22.,"pitch":-6.}],
    ["反向倾斜",1,1640.,168.,0.,-48.,2.,5.,0.,0,168.,{"pair":true,"aspect":-146.,"lead":.75,"bank":48.}],
    ["编队超越",1,3300.,162.,0.,3.,1.,14.,-4.,0,226.,{"pair":true,"aspect":5.,"lead":1.8}],
    ["高空失推",1,9200.,221.,1.,0.,2.,0.,0.,0,130.,{"cold":true}],
    ["低空失推",1,180.,97.,3.,0.,2.,0.,0.,0,130.,{"cold":true}],
    ["转弯失推",1,2210.,154.,3.,42.,1.,0.,0.,0,130.,{"cold":true}],
    ["放轮滑翔",1,900.,102.,5.,0.,5.,0.,0.,0,130.,{"cold":true,"gear":true}],
    ["进近失推",1,420.,91.,4.5,0.,4.,0.,0.,0,130.,{"cold":true,"gear":true,"flaps":1.}],
    ["雨中失推",1,1800.,142.,2.5,0.,2.,0.,0.,0,130.,{"cold":true,"weather":4}],
    ["侧倾离机",1,890.,147.,14.,76.,-6.,0.,0.,0,130.],
    ["大仰角离机",1,1100.,155.,-37.,0.,23.,0.,0.,0,130.],
    ["俯冲离机",1,960.,201.,104.,0.,-32.,0.,0.,0,130.],
    ["云中离机",1,1530.,132.,4.,-16.,0.,0.,0.,0,130.,{"weather":3}],
    ["山地低云",1,980.,126.,0.,0.,3.,0.,0.,0,130.,{"weather":2}],
    ["强对流云顶",1,11200.,238.,0.,0.,2.,0.,0.,0,130.,{"weather":4}],
    ["海上低飞",1,112.,158.,0.,0.,2.,0.,0.,0,130.,{"sea":true,"weather":1}],
    ["雨中爬升",1,720.,168.,-15.,0.,8.,0.,0.,0,130.,{"weather":3}],
    ["即将接地",1,4.,76.,1.1,0.,4.,0.,0.,0,130.,{"gear":true,"flaps":1.,"power":.14,"touchdown":true}]]

# Preset IDs are stable for recorded trials. Only the catalogue order changes.
const GROUPS:=[
    ["着陆载荷",[7,8,9,86,46,47,48,49,50,51,52],"放下起落架，比较主轮接地、单侧受力和大下沉率着陆时的支柱行程。"],
    ["机体撞地",[0,1,2,10,11,53,54,55,56,57,58,59,60,61,62],"收起起落架，改变姿态和下沉速度，查看机腹、机鼻或机翼首先在哪里接地。"],
    ["入水冲击",[17,18,19,20,21,22,63,64,65,66],"对照触水姿态、冲击峰值、机身进水、发动机吸水与乘员状态。"],
    ["双机碰撞",[23,24,25,41,42,26,27,28,43,44,67,68,69,70,71],"相对航向以本机为 0°，向右为正。横向间隔垂直于相对航迹，高度差为正时对象机在上。"],
    ["弹药毁伤",[3,4,5,6,45,12,13,14,15,16],"来袭方位以机头为 0°，右侧为 +90°。仰角为正表示从上方接近。"],
    ["动力故障",[32,33,72,73,74,75,76,77],"发动机初始关闭。可按 Home 尝试空中再启动，或保持无动力，观察滑翔时的速度和高度变化。"],
    ["弹射救生",[29,30,31,34,78,79,80,81],"用可驾驶机型按住 J 满三秒，或按住 Ctrl 连按三次 E。观察离轨、人椅分离和开伞。"],
    ["气象环境",[35,36,37,38,39,40,82,83,84,85],"保持机型、姿态和气象种子一致，对照风场与能见度变化。"]]
var group_index:=0
const FIELDS:=["sandbox","testHeight","testSpeed","testSink","testBank","testPitch",
    "testOffset","testVertical","testDirection","testRelative"]
signal run_trial(config:Dictionary)
var dispatcher:Callable
const LIMITS:={"testHeight":[4.,12000.],"testSpeed":[25.,470.],"testBank":[-180.,180.],
    "testPitch":[-85.,85.],"testSink":[-180.,180.],"testFuel":[0.,100.],"testPower":[0.,1.],
    "testFlaps":[0.,1.],"testRelative":[5.,900.],"testPeerSpeed":[25.,470.],"testPeerPitch":[-85.,85.],
    "testPeerSink":[-180.,180.],"testPeerBank":[-180.,180.],"testAspect":[-180.,180.],
    "testLead":[.1,4.],"weather":[0,5]}

signal back
var draft:Dictionary
var aircraft:Array
var pilots:Array=[]
var bases:Array
var shapes:Dictionary
var layout_width:=0.
const STUDIO=preload("res://bay.gd")
const RIG=preload("res://rig.gd")
var studio:STUDIO
# Use a separate session so the preview can read the exact initial frame
# without resetting the main world's aircraft, snapshots or bench.
var runtime:RefCounted
var data_root:=""
var pose_key:Dictionary={}
var initial:Dictionary={}
var preview:Control
var summary:Label
var panel:Control
var other:Node3D
var other_id:=""
var path:Dictionary={}
var run_in:Button
var gun_air:Button
var rehearsal:=true
var scrub:HSlider
var view_zoom:=1.
var view_offset:=Vector2.ZERO
var panning:=false
var fit_pose:=Transform3D.IDENTITY
var fit_height:=1.
var scale_metres:=1.
var scale_pixels:=0.
var readout:Label
var side_view:=false
var relative_marker:=Vector3.ZERO
var settings:Control
const ENVIRONMENT=preload("res://trial_environment.gd")
var environment:=ENVIRONMENT.new()
var atlas_image:Texture2D
var location_button:Button
var site_note:Label
var origin_selector:OptionButton
var preview_error:=""
var guns:Array=[]


func setup(values:Dictionary,options:Array,runways:Array,profiles:Dictionary,_light:bool)->void:
    runtime=ClassDB.instantiate("FlightRuntime")
    if runtime==null or not runtime.open(data_root,preload("res://components/registry.gd").terrain_file(data_root)):
        C.label(self,"无法读取试验数据，请检查安装目录。",32.,32.,size.x-64.,52.,20,C.DANGER)
        C.button(self,"返回飞行计划",32.,98.,187.,48.,back.emit,"secondary","arrow--left",16)
        return
    var info:Dictionary=JSON.parse_string(runtime.exchange('{"op":"info"}'))
    guns=info.get("guns",[])
    if guns.is_empty():guns=[{"id":0,"name":"20 mm","boreMm":20,"massKg":.102}]
    draft=values
    if environment.plan.is_empty():environment.plan=values.duplicate(true)
    environment.runtime=runtime
    rehearsal=bool(draft.get("testRunIn",true))
    draft.physicsHz=540
    draft.testAlong=draft.get("testAlong",0.)
    draft.erase("peerPhase")
    if draft.get("sandbox",0)==2:
        draft.testGun=int(draft.get("testGun",0))
        draft.testRoundKind=clampi(int(draft.get("testRoundKind",0)),0,STORES.ROUNDS.size()-1)
        draft.testGunAir=bool(draft.get("testGunAir",false))
        draft.testRoundCount=int(draft.get("testRoundCount",1))
        draft.testRoundDensity=draft.get("testRoundDensity",4.)
    aircraft=options
    bases=runways
    shapes=profiles
    var preset:=int(draft.get("trialPreset",-1))
    if not draft.has("sandbox") or preset<0 or preset>=PRESETS.size():
        _apply(GROUPS[0][1][0])
        return
    for g in GROUPS.size():
        if preset in GROUPS[g][1]:group_index=g
    # A cached editor belongs to the chosen preset, independently of the
    # last page's language. Never repair an invalid ID with a different missile.
    var mode:=int(PRESETS[preset][1])
    if mode>2:
        draft.sandbox=mode
        draft.testContact=_flags(preset).get("contact",false)
        if not stores.select(draft,int(draft.get("testWeapon",-1))):draft.erase("testWeapon")
    _build()

func _flags(preset:int)->Dictionary:
    var last:Variant=PRESETS[preset].back()
    return last if last is Dictionary else {}

func _choose_scene(i:int)->void:
    if dispatcher.is_valid():
        await dispatcher.call("set_trial",{"preset":i},"ui")
    else:_apply(i)

func _launch_scene()->void:
    if dispatcher.is_valid():
        await dispatcher.call("launch_trial",{},"ui")
    else:_start()

func snapshot()->Dictionary:
    var id:int=draft.trialPreset
    var values:={}
    for key in LIMITS.keys()+["aircraft","runway","testGear","testCold","testSea","trialSpeed","testPeer","testGun","testRoundKind","testGunAir","testRoundCount","testRoundDensity",
            "airStart","hour","day","weatherSeed","seed","environmentRate"]+ENVIRONMENT.OBSERVATIONS:
        if key=="testRelative" and (draft.testPair or draft.sandbox<=1):continue
        if draft.has(key):values[key]=draft[key]
    if draft.sandbox>1:
        values["testRunIn"]=rehearsal
        values["rehearsed"]=bool(path.get("rehearsed",false))
    return {"ok":true,"group":GROUPS[group_index][0],"preset":id,"name":PRESETS[id][0],
        "ready":not panel.get_node("LaunchTrial").disabled,"values":values,"status":summary.text}

func configure(args:Dictionary)->Dictionary:
    var i:=int(args.get("preset",draft.trialPreset))
    if i<0 or i>=PRESETS.size():return {"ok":false,"error":"无效试验编号"}
    var changes:Dictionary=args.get("changes",{}).duplicate()
    if args.has("aircraft"):changes.aircraft=args.aircraft
    var paired:=bool(_flags(i).get("pair",false))
    if changes.has("weather") and _flags(i).has("weather"):
        return {"ok":false,"error":"此预设使用专用天气，请选择普通试验后修改天气。"}
    for key in changes:
        var v:Variant=changes[key]
        if (str(key).begins_with("testPeer") or key in ["testAspect","testLead"]) and not paired:
            return {"ok":false,"error":"当前试验没有对象机"}
        if key=="testRelative" and (paired or int(PRESETS[i][1])<=1):
            return {"ok":false,"error":"当前试验没有来弹相对速度"}
        if key=="testGun":
            if int(PRESETS[i][1])!=2 or not (v is int or v is float) or not is_finite(v) or v<0 or v>=guns.size() or int(v)!=v:
                return {"ok":false,"error":"请选择机炮试验中的有效型号"}
            changes[key]=int(v)
        elif key in ["aircraft","testPeer"]:
            if not v in aircraft:return {"ok":false,"error":"机型不在本机目录"}
        elif key=="testRoundKind":
            if int(PRESETS[i][1])!=2 or not (v is int or v is float) or not is_finite(v) or v<0 or v>=STORES.ROUNDS.size() or int(v)!=v:
                return {"ok":false,"error":C.UI.text("请选择有效弹种")}
            changes[key]=int(v)
        elif key=="testGunAir":
            if int(PRESETS[i][1])!=2 or not v is bool:return {"ok":false,"error":"空气作用仅适用于机炮试验"}
        elif key in ["testGear","testCold","testRunIn"]:
            if not v is bool:return {"ok":false,"error":"开关应使用布尔值"}
        elif key=="hour":
            if not (v is int or v is float) or not is_finite(v) or v<0. or v>=24.:
                return {"ok":false,"error":"时刻须在 0 至 24 小时以内"}
        elif key=="airStart":
            if not v is Dictionary:return {"ok":false,"error":"请指定地图坐标与航向"}
            for name in ["latitude","longitude","heading"]:
                if not (v.get(name) is int or v.get(name) is float) or not is_finite(v[name]):
                    return {"ok":false,"error":"请指定地图坐标与航向"}
            if v.heading<0. or v.heading>360.:return {"ok":false,"error":"航向超出范围"}
            var phase:=0 if args.has("preset") else int(draft.get("ownPhase",0))
            if _flags(i).get("touchdown",false) or phase in [4,6] and not _flags(i).get("sea",false):
                return {"ok":false,"error":"进近与接地使用跑道起点"}
            var site:=ENVIRONMENT.check(runtime,v,_flags(i).get("sea",false),i in GROUPS[0][1] or i in GROUPS[1][1])
            if not site.error.is_empty():return {"ok":false,"error":site.error}
        elif key=="trialSpeed":
            if not v in RATES:return {"ok":false,"error":"不支持的实时倍率"}
        elif key=="runway" or LIMITS.has(key):
            var limits:Array=[0,bases.size()-1] if key=="runway" else LIMITS[key]
            if not (v is int or v is float) or not is_finite(v) or v<limits[0] or v>limits[1]:
                return {"ok":false,"error":str(key)+" 的取值超出范围"}
            if key in ["weather","runway"]:
                if floorf(v)!=v:return {"ok":false,"error":"编号应为整数"}
                changes[key]=int(v)
        else:return {"ok":false,"error":"未识别的试验条件 "+str(key)}
    # Preserve the draft object shared with the menu, including on rejection.
    var prior:=draft.duplicate(true)
    var prior_run_in:=rehearsal
    if changes.has("aircraft") and changes.aircraft!=draft.aircraft:
        _value("aircraft",changes.aircraft)
    if args.has("preset"):_apply(i)
    for key in changes:
        if key!="aircraft":_value(key,changes[key])
    if not changes.is_empty():_build()
    var result:=snapshot()
    if not result.ready:
        draft.assign(prior)
        rehearsal=prior_run_in
        for g in GROUPS.size():
            if draft.trialPreset in GROUPS[g][1]:group_index=g
        _build()
        return {"ok":false,"error":result.status}
    return result

func _apply(i:int)->void:
    for k in FIELDS.size():draft[FIELDS[k]]=PRESETS[i][k+1]
    # Extend only the preset run-in. User edits, saved conditions and
    # replay frames are already in absolute units and are never rescaled.
    if i in [0,1,2,7,8,9,10,11,17,18,19,20,21,22]:draft.testHeight*=1.5
    draft.erase("entryEdited")
    draft["trialPreset"]=i
    draft.testAlong=0.
    for opt in ["ownPhase","peerPhase","testPower","testFlaps","testPeerPower","testPeerGear","testPeerFlaps"]:
        draft.erase(opt)
    for g in GROUPS.size():
        if i in GROUPS[g][1]:group_index=g
    var flags:=_flags(i)
    if flags.has("power"):draft.testPower=flags.power
    if flags.has("flaps"):draft.testFlaps=flags.flaps
    if flags.has("fuel"):
        if not draft.has("beforeTestFuel"):draft.beforeTestFuel=draft.testFuel
        draft.testFuel=flags.fuel
    elif draft.has("beforeTestFuel"):
        draft.testFuel=draft.beforeTestFuel
        draft.erase("beforeTestFuel")
    for item in ["Sea","Gear","Pair","Cold"]:draft["test"+item]=flags.get(item.to_lower(),false)
    for key in ["testPeer","testPeerSpeed","testPeerBank","testPeerPitch","testPeerSink","testAspect","testLead",
            "testWeapon","testAzimuth","testElevation","testContact","testRange","testGun","testRoundKind","testGunAir","testRoundCount","testRoundDensity"]:draft.erase(key)
    if draft.testPair:
        draft.testPeer=flags.get("peer",draft.aircraft)
        draft.testPeerSpeed=draft.testRelative
        draft.testPeerBank=flags.get("bank",0.)
        draft.testPeerPitch=flags.get("pitch",1.)
        draft.testPeerSink=flags.get("sink",0.)
        draft.testAspect=flags.get("aspect",180.)
        draft.testLead=1.5*float(flags.get("lead",1.))
    elif draft.sandbox>1:
        # Distinct, repeatable oblique views. These are scenario layouts,
        # independent of either the selected model or its damage state.
        var approach:Array={
            3:[-66.,9.,.3,.28],4:[119.,-8.,-1.2,.6],5:[-38.,14.,1.6,.85],
            # The run-in already measures free fall. An extra .55 m
            # vertical bias clears the F-20. Keep that as a miss control.
            6:[-79.,4.,-.35,0.],12:[157.,6.,3.8,.1],13:[-61.,-18.,1.2,6.4],
            14:[55.,26.,2.5,1.8],15:[-128.,-11.,4.2,.9],
            16:[108.,-3.,.45,.7],45:[68.,-6.,.52,.58]}[i]
        draft.testAzimuth=approach[0]
        draft.testElevation=approach[1]
        draft.testOffset=approach[2]
        draft.testVertical=approach[3]
        draft.testRange=1.5*(13. if draft.sandbox==5 else 105. if draft.sandbox==2 else 78.)
        if draft.sandbox==2:
            draft.testGun=0
            draft.testRoundKind=0
            draft.testGunAir=true
            draft.testRoundCount=1
            draft.testRoundDensity=4.
        else:
            draft.testContact=flags.get("contact",false)
            stores.select(draft,stores.preferred(draft.sandbox,draft.testContact))
    if flags.get("touchdown",false):PROFILE.apply(draft,shapes,6,false)
    if i==17 and draft.aircraft=="B737-800":_gentle_entry()
    side_view=false
    _build()

func _gentle_entry()->void:
    # One investigated configuration. The integrator still determines
    # the actual contact sink and the aircraft can skip or settle.
    draft.testHeight=4.
    draft.testSpeed=81.
    draft.testSink=.3
    draft.testPitch=8.2
    draft.testFlaps=1.
    draft.testPower=.16

func _value(key:String,v:Variant)->void:
    if key=="testRunIn":rehearsal=bool(v)
    if key=="runway":
        draft.trialRunway=int(v)
        draft.erase("trialPoint")
    if key=="airStart":
        environment.set_point(draft,v)
        _refresh()
        return
    if key=="hour":draft.trialHour=float(v)
    if key=="weather":draft.trialWeather=int(v)
    if key=="testWeapon":
        if not stores.select(draft,int(v)):draft.erase("testWeapon")
        _refresh()
        return
    if key=="aircraft" and draft.aircraft!=v:
        preload("res://loadout.gd").clear(draft)
        draft.loadout=3
        if draft.trialPreset==17 and not draft.get("ownPhase",0)>0 and not draft.get("entryEdited",false):
            if v=="B737-800":_gentle_entry()
            else:
                for name in ["testHeight","testSpeed","testPitch","testSink"]:
                    draft[name]=PRESETS[17][FIELDS.find(name)+1]
                draft.testHeight*=1.5
                draft.erase("testPower")
                draft.erase("testFlaps")
    if key=="testFuel" and draft.has("beforeTestFuel"):draft.beforeTestFuel=v
    draft[key]=int(v) if key=="testRoundCount" else v
    if key in ["aircraft","testPeer","testFuel"]:
        if draft.get("ownPhase",0)>0:PROFILE.apply(draft,shapes,draft.ownPhase,false)
        _sync_controls()
    elif key in ["testHeight","testSpeed","testSink","testBank","testPitch","testCold","testGear","testPower","testFlaps",
            "testPeerSpeed","testPeerSink","testPeerPitch","testPeerBank","testPeerGear","testPeerPower","testPeerFlaps"]:
        draft.entryEdited=true
        var phase_key:="ownPhase"
        draft[phase_key]=0
        if phase_pickers.has(phase_key):phase_pickers[phase_key].select(0)
    _refresh()

func _gun_speed()->void:
    var value:=float(guns[int(draft.testGun)].get("speedMps",0.))
    if value<=0.:return
    _value("testRelative",value)
    _sync_speeds()

func _speed_id(key:String)->String:
    return draft.testPeer if key=="testPeerSpeed" else draft.aircraft

func _sync_speeds()->void:
    # Never feed rounded display values back into the stored SI conditions.
    speed_mode=SPD.preference
    for key in speed_labels:
        var id:=_speed_id(key)
        var factor:=SPD.factor(id)
        var box:SpinBox=number_boxes[key]
        speed_labels[key].text=SPEED_TITLES[key]+"  /  "+SPD.unit(id)
        var blocked:=box.is_blocking_signals()
        box.set_block_signals(true)
        box.max_value=snappedf(LIMITS[key][1]*factor,box.step)
        box.min_value=snappedf(LIMITS[key][0]*factor,box.step)
        box.set_value_no_signal(draft[key]*factor)
        # Also replace the edit buffer. Applying an untouched SpinBox immediately
        # after a unit switch must not parse text left over from the prior mode.
        box.get_line_edit().text="%.2f"%box.value
        box.set_block_signals(blocked)
    for index in GROUPS[group_index][1]:
        var row_:Array=PRESETS[index]
        panel.get_node("trial_"+str(index)).tooltip_text="%s   ·   %s   ·   下沉 %.1f m/s   ·   坡度 %.1f°   ·   俯仰 %.1f°"%[
            row_[0],SPD.format_speed(row_[3],draft.aircraft),row_[4],row_[5],row_[6]]

func _number_changed(value:float,key:String)->void:
    if speed_labels.has(key):
        var box:SpinBox=number_boxes[key]
        var factor:=SPD.factor(_speed_id(key),speed_mode)
        if absf(value-draft[key]*factor)<=box.step*.50001:return
        # Preserve the exact physical bounds when their knot equivalents round.
        if value<=box.min_value:value=LIMITS[key][0]
        elif value>=box.max_value:value=LIMITS[key][1]
        else:value/=factor
    _value(key,value)

func _sync_controls()->void:
    _sync_speeds()
    for key in number_boxes:
        if draft.has(key) and not speed_labels.has(key):number_boxes[key].set_value_no_signal(draft[key])
    if settings.has_node("TrialGear"):settings.get_node("TrialGear").select(int(draft.testGear))
    if settings.has_node("TrialEngine"):settings.get_node("TrialEngine").select(int(draft.testCold))

func _phase(index:int,peer:bool)->void:
    PROFILE.apply(draft,shapes,index,peer)
    _sync_controls()
    _refresh()

func _phase_picker(peer:bool,x:float,y:float,w:float)->void:
    var key:="peerPhase" if peer else "ownPhase"
    C.label(settings,"双机状态  ·  跟随本机" if draft.testPair else "本机状态",x,y,w,22.,15,C.MUTED)
    var selector:=C.field(settings,PROFILE.LABELS,int(draft.get(key,0)),x,y+23.,w,38.,_phase.bind(peer))
    selector.name=key
    phase_pickers[key]=selector

func _store_picker(y:float,half:float)->void:
    var choices:=stores.choices(draft.sandbox,draft.testContact)
    var mixed:bool=draft.testContact or draft.sandbox==STORES.INERT
    var names:=choices.map(func(code):
        var name_:String=DESIGN.store_title(code)
        return name_+" · "+STORES.LABELS[stores.entries[code].kind] if mixed else name_)
    var selected:=choices.find(int(draft.get("testWeapon",-1)))
    if choices.is_empty():names.append("暂无可用型号")
    var menu:=C.field(settings,names,maxi(selected,0),0.,y+23.,half,38.,func(i):
        if i>=0 and i<choices.size():_value("testWeapon",choices[i]))
    menu.name="TrialType"
    menu.disabled=choices.is_empty()
    for i in choices.size():
        var row:Dictionary=stores.entries[choices[i]]
        menu.set_item_metadata(i,choices[i])
        menu.get_popup().set_item_tooltip(i,"%s · 战斗部总质量 %s"%[row.family,STORES.mass(row)])
    if selected<0 and not choices.is_empty():
        menu.select(-1)
        menu.text="请重新选择型号"

func _store_readout(y:float,w:float)->void:
    for i in 2:
        var label:=C.label(settings,"",0.,y+i*24.,w,23.,14,C.PALE if i==0 else C.MUTED)
        label.name=["TrialFamily","TrialSource"][i]
        label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        label.mouse_filter=MOUSE_FILTER_PASS

func _show_store()->String:
    var menu:OptionButton=settings.get_node("TrialType")
    var a:Label=settings.get_node("TrialFamily")
    var b:Label=settings.get_node("TrialSource")
    if not stores.matches(draft):
        a.text=""
        b.text=""
        a.tooltip_text=""
        b.tooltip_text=""
        return "当前类别没有可用型号，请检查资料和模型。" if menu.disabled else "原型号不适用于这项试验，请重新选择。"
    var code:=int(draft.testWeapon)
    if menu.selected<0 or menu.get_item_metadata(menu.selected)!=code:
        return "型号与试验条件不符，请重新选择。"
    var entry:Dictionary=stores.entries[code]
    a.text="战斗部总质量 %s    ·    %s"%[STORES.mass(entry),entry.family]
    b.text=STORES.source_note(entry)
    a.tooltip_text=a.text+"\n"+("只计弹体接触，不起爆。" if draft.sandbox==STORES.INERT else "总质量包括壳体等构件，不等于装药量。损伤响应采用模拟拟合。")
    b.tooltip_text=b.text
    return ""

func _speed_number(key:String,x:float,y:float,w:float,step:float)->void:
    _number(SPEED_TITLES[key],key,x,y,w,LIMITS[key][0],LIMITS[key][1],step)

func _number(title:String,key:String,x:float,y:float,w:float,lo:float,hi:float,step:float)->void:
    var heading:=C.label(settings,title,x,y,w,22.,15,C.MUTED)
    if key=="testRange":heading.tooltip_text=tr("参考距离决定预演时长。图中相距为当前时刻的实际间距。")
    if SPEED_TITLES.has(key):speed_labels[key]=heading
    var b:=SpinBox.new()
    b.name=key
    b.min_value=lo
    b.max_value=hi
    b.step=.001 if key in OFFSET_FIELDS else .01 if SPEED_TITLES.has(key) or key in ["testAzimuth","testElevation","testRange"] else step
    b.custom_arrow_step=step
    b.value=draft[key]
    # Keep unfinished numbers such as "-", "-0." and a pasted decimal
    # intact until the edit is submitted or focus leaves the control.
    b.update_on_text_changed=false
    # A focus click can be the first half of a one-digit drag. Leave
    # that selection to LineEdit, including release on another frame.
    b.get_line_edit().select_all_on_focus=false
    number_boxes[key]=b
    b.value_changed.connect(_number_changed.bind(key))
    b.get_line_edit().add_theme_font_override("font",C.font(2))
    C.place(settings,b,x,y+23.,w,38.)

func _environment_controls(w:float,half:float,right:float,row:float)->float:
    var choices:=["地图选点"]
    choices.append_array(bases.map(func(r):return preload("res://airfield_guide.gd").field_name(r,true)+" "+str(r.end)))
    origin_selector=C.field(settings,choices,0,right,23.,half,38.,func(i):
        if i>0:_value("runway",i-1))
    origin_selector.name="TrialOrigin"
    origin_selector.set_item_disabled(0,true)
    location_button=C.button(settings,"地图选点",0.,row,half,36.,_pick_location,"secondary","map",15)
    location_button.name="TrialMap"
    var follow:=C.button(settings,"恢复跟随飞行计划",right,row,half,36.,_follow_plan,"ghost","renew",15)
    follow.name="FollowFlightPlan"
    follow.tooltip_text="仅恢复地点、航向、时刻和天气，保留试验中的机型、姿态、燃油与速度。"
    site_note=C.label(settings,"",0.,row+38.,w,26.,14,C.MUTED)
    site_note.name="TrialSite"
    var y:=row+68.
    C.label(settings,"专用天气 · 随试验" if environment.weather_locked else "天气",0.,y,half,21.,15,C.MUTED)
    var inherited:="跟随 · "+str(ENVIRONMENT.WEATHER[int(environment.plan.get("weather",1))])
    if environment.plan.has("wind_east"):inherited+=" · 实况" if environment.plan.has("observed") else " · 自定"
    var active:int=int(draft.weather)+1 if environment.weather_locked or draft.has("trialWeather") else 0
    var weather:=C.field(settings,[inherited]+ENVIRONMENT.WEATHER,active,0.,y+23.,half,36.,func(i):
        if i==0:
            draft.erase("trialWeather")
            _refresh()
        else:_value("weather",i-1))
    weather.name="TrialWeather"
    weather.disabled=environment.weather_locked
    weather.tooltip_text="本项比较指定天气。切换回普通试验后恢复原天气和气象数据。" if weather.disabled else "跟随飞行计划时保留风、温度、气压、湿度与云量。"
    C.label(settings,"时刻 · "+("自定" if draft.has("trialHour") else "跟随"),right,y,half,21.,15,C.MUTED).name="TrialTimeMode"
    var time:=LineEdit.new()
    time.name="TrialClock"
    time.text=_clock_value()
    time.alignment=HORIZONTAL_ALIGNMENT_CENTER
    time.tooltip_text="使用 24 小时制，输入 HH:MM 或 HH:MM:SS"
    C.place(settings,time,right,y+23.,half,36.)
    time.text_submitted.connect(func(_s):time.release_focus())
    time.focus_exited.connect(func():
        if is_instance_valid(settings) and time.get_parent()==settings:_change_clock(time))
    return 134.

func _clock_value()->String:
    var seconds:=ZONES.wall_seconds(draft.hour,bases[draft.runway])
    return "%02d:%02d:%02d"%[seconds/3600,seconds/60%60,seconds%60]

func _change_clock(input:LineEdit)->void:
    if input.text==_clock_value():return
    var parts:=input.text.strip_edges().split(":")
    var valid:=parts.size() in [2,3]
    var seconds:=0
    for i in parts.size():
        if not valid or not parts[i].is_valid_int() or int(parts[i])<0 or int(parts[i])>=[24,60,60][i]:
            valid=false
            break
        seconds+=int(parts[i])*[3600,60,1][i]
    if valid:
        settings.get_node("TrialTimeMode").text="时刻 · 自定"
        _value("hour",ZONES.civil_hour(seconds,bases[draft.runway]))
    input.text=_clock_value()

func _follow_plan()->void:
    ENVIRONMENT.clear_overrides(draft)
    _build()

func _show_environment()->void:
    var heading:float=bases[draft.runway].heading
    var label:="参考跑道"
    if draft.has("airStart"):
        var p:Dictionary=draft.airStart
        heading=p.heading
        label="N %.4f°  E %.4f°"%[p.latitude,p.longitude]
    elif draft.testSea:label="台湾海峡 · 海面"
    origin_selector.set_item_text(0,label)
    origin_selector.select(0 if draft.testSea or draft.has("airStart") else int(draft.runway)+1)
    origin_selector.disabled=draft.testSea
    location_button.disabled=ENVIRONMENT.runway_only(draft)
    location_button.tooltip_text=environment.reason if location_button.disabled else "地图选点并拖动箭头调整航向。高度和速度由本页设置。"
    var manual:bool=draft.has("trialRunway") or draft.has("trialPoint") or (draft.testSea and draft.has("trialWaterPoint"))
    var info:="自定起点" if manual else "跟随飞行计划"
    if not environment.reason.is_empty():info=environment.reason
    elif draft.testSea:info+=" · 水面"
    elif environment.land_only:info+=" · 陆地"
    site_note.text="航向 %06.2f°   ·   %s"%[heading,info]
    site_note.tooltip_text=site_note.text

func _pick_location()->void:
    if ENVIRONMENT.runway_only(draft) or get_node_or_null("StartPointMap")!=null:return
    var picker:=preload("res://start_map.gd").new()
    C.full(self,picker)
    picker.chart.source_root=preload("res://components/registry.gd").ground(data_root)
    picker.land_only=environment.land_only
    picker.picked.connect(func(point:Dictionary):_value("airStart",point))
    var cfg:=conditions()
    if not cfg.has("airStart") and initial.has("own"):
        var pos:Array=initial.own.position
        cfg.airStart={"latitude":pos[0],"longitude":pos[1],"heading":bases[draft.runway].heading}
    picker.open(cfg,bases,atlas_image,runtime)

func _sync_environment()->void:
    environment.sync(draft,_flags(draft.trialPreset),group_index in [0,1])

func _build()->void:
    _sync_environment()
    if is_instance_valid(panel):
        remove_child(panel)
        panel.queue_free()
    drag_state.clear()
    position_selected=false
    number_boxes.clear()
    speed_labels.clear()
    speed_mode=-1
    phase_pickers.clear()
    other=null
    other_id=""
    scrub=null
    _reset_frame()
    run_in=null
    gun_air=null
    path.clear()
    panel=Control.new()
    C.full(self,panel)
    layout_width=clampf(size.x*.33,472.,555.)
    var left:=size.x-layout_width
    C.divider(panel,0.,0.,left,size.y,C.BASE)
    C.divider(panel,left,0.,layout_width,size.y,C.PANEL)
    var group:Array=GROUPS[group_index]
    var width:=(left-58.)/GROUPS.size()
    for g in GROUPS.size():
        C.button(panel,GROUPS[g][0],28.+g*width,20.,width-3.,43.,_choose_scene.bind(GROUPS[g][1][0]),
            "selected" if g==group_index else "dark","",16).name="group_"+str(g)
    C.label(panel,group[0]+"    /    "+PRESETS[draft.trialPreset][0],32.,76.,left-218.,49.,28,C.INK,1)
    C.button(panel,"恢复本组",left-172.,80.,141.,40.,func():_choose_scene(draft.trialPreset),"ghost","renew",16).name="RestoreTrial"
    C.label(panel,group[2],34.,126.,left-66.,32.,16,C.MUTED)
    var cols:=5 if group[1].size()>8 else 4 if group[1].size() in [4,7,8] else mini(3,group[1].size())
    width=(left-64.)/cols
    var row_pitch:=46. if OS.has_feature("mobile") else 39.
    var levels:=ceili(float(group[1].size())/cols)
    for j:int in range(group[1].size()):
        var i:int=group[1][j]
        var b:=C.button(panel,PRESETS[i][0],32.+(j%cols)*width,164.+(j/cols)*row_pitch,width-4.,row_pitch-3.,
            _choose_scene.bind(i),"selected" if i==draft.trialPreset else "default","",16)
        b.name="trial_"+str(i)
    preview=Control.new()
    var above:=178.+row_pitch*levels
    C.place(panel,preview,34.,above,left-68.,size.y-above-118.)
    preview.draw.connect(_plot)
    studio=STUDIO.new()
    preview.add_child(studio)
    studio.size=Vector2i(preview.size*1.5)
    studio.choose_backdrop(3)
    var screen:=TextureRect.new()
    screen.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    screen.mouse_filter=Control.MOUSE_FILTER_IGNORE
    screen.texture=studio.get_texture()
    C.full(preview,screen)
    var reticle:=Control.new()
    C.full(preview,reticle)
    reticle.mouse_filter=Control.MOUSE_FILTER_IGNORE
    reticle.draw.connect(_overlay.bind(reticle))
    preview.set_meta("overlay",reticle)
    summary=C.label(panel,"",35.,size.y-104.,left-72.,34.,18,C.PALE,2)
    C.label(panel,"点选机身或橙圈后方向键微调 0.1 m，Shift 细调 0.01 m。拖箭头改航向。" if draft.testPair else "点选橙圈后用方向键微调，Shift 细调。拖来弹或虚线改距离和角度。" if draft.sandbox>1 else "按 Esc 重试或查看回放。图中显示初始姿态，损伤和飞行结果由仿真计算。",35.,size.y-66.,left-72.,35.,15,C.MUTED)
    preview.focus_mode=Control.FOCUS_CLICK
    preview.gui_input.connect(_preview_input)
    preview.mouse_filter=Control.MOUSE_FILTER_STOP
    preview.mouse_force_pass_scroll_events=false
    preview.clip_contents=true
    if draft.testPair or draft.sandbox>1:
        var change:=C.button(preview,"侧视",preview.size.x-84.,9.,74.,32.,Callable(),"dark","",15)
        change.pressed.connect(func():
            side_view=not side_view
            _reset_frame()
            change.text="俯视" if side_view else "侧视"
            _place_pair())
        if draft.sandbox>1:
            run_in=C.button(panel,"轨迹预演",preview.position.x+preview.size.x-224.,above+9.,132.,32.,_toggle_rehearsal,"dark","",14)
            run_in.name="Rehearsal"
            run_in.toggle_mode=true
            run_in.tooltip_text=tr("预演只校准试验初始位置。开始后按自由运动计算。")
            if draft.sandbox==2:
                gun_air=C.button(panel,"空气作用",preview.position.x+preview.size.x-224.,above+48.,132.,32.,
                    func():_value("testGunAir",not draft.testGunAir),"dark","",14)
                gun_air.name="TrialAtmosphere"
                gun_air.toggle_mode=true
                gun_air.tooltip_text=tr("空气作用计入风和阻力。重力基线保留早期试验条件，橙圈始终标记手动位置。")
        readout=C.label(preview,"",16.,preview.size.y-43.,230.,34.,15,C.PALE,2)
        scrub=HSlider.new()
        scrub.min_value=0.
        scrub.max_value=1.
        scrub.step=.001
        scrub.value=.8
        scrub.value_changed.connect(func(_v):_place_pair())
        scrub.name="PreviewTime"
        C.place(preview,scrub,245.,preview.size.y-38.,preview.size.x-267.,25.)
    var x:=left+28.
    var w:=layout_width-56.
    C.label(panel,"试验条件",x,17.,w,46.,25,C.INK,1)
    C.button(panel,"返回飞行计划",x+w-174.,19.,174.,42.,back.emit,"ghost","arrow--left",16)
    var scroll:=ScrollContainer.new()
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(panel,scroll,x,73.,w+20.,size.y-148.)
    settings=Control.new()
    scroll.add_child(settings)
    var half:=(w-14.)*.5
    var right:=half+14.
    var store_h:=54. if draft.sandbox>2 else 0.
    var row:=clampf((size.y-148.-store_h)/(9. if draft.testPair else 8.),63. if store_h>0. else 66.,81.)
    C.label(settings,"本机型号",0.,0.,half,22.,15,C.MUTED)
    C.label(settings,"初始位置",right,0.,half,22.,15,C.MUTED)
    var choices:=aircraft.map(func(id):return DESIGN.title(id) if id in pilots else DESIGN.short_name(id)+"  ·  AI")
    var model_choice:=C.field(settings,choices,aircraft.find(draft.aircraft),0.,23.,half,38.,func(i):
        _value("aircraft",aircraft[i]))
    model_choice.name="TrialAircraft"
    for i in aircraft.size():model_choice.set_item_metadata(i,aircraft[i])
    var extra_height:=_environment_controls(w,half,right,row)
    _phase_picker(false,0.,row+extra_height,w)
    _number("离地高度  /  m","testHeight",0.,2.*row+extra_height,half,4.,12000.,.01)
    _speed_number("testSpeed",right,2.*row+extra_height,half,.01)
    _number("初始下沉  /  m/s" if draft.testSea else "下沉速度  /  m/s","testSink",0.,3.*row+extra_height,half,-180.,180.,.01)
    _number("内油  /  %","testFuel",right,3.*row+extra_height,half,0.,100.,.1)
    _number("坡度  /  °","testBank",0.,4.*row+extra_height,half,-180.,180.,.01)
    _number("俯仰  /  °","testPitch",right,4.*row+extra_height,half,-85.,85.,.01)
    var y:=5.*row+extra_height
    C.divider(settings,0.,y-5.,w,1.,C.RULE)
    if draft.testPair:
        C.label(settings,"对象机",0.,y,half,22.,15,C.PALE)
        C.field(settings,aircraft.map(DESIGN.short_name),aircraft.find(draft.testPeer),0.,y+23.,half,38.,func(i):_value("testPeer",aircraft[i])).name="PeerType"
        _speed_number("testPeerSpeed",right,y,half,.1)
        y+=row
        _number("相对航向  /  °","testAspect",0.,y,half,-180.,180.,.1)
        _number("对象机下沉速度  /  m/s","testPeerSink",right,y,half,-180.,180.,.1)
        y+=row
        _number("对象机坡度  /  °","testPeerBank",0.,y,half,-180.,180.,.1)
        _number("对象机俯仰  /  °","testPeerPitch",right,y,half,-85.,85.,.1)
        y+=row
    elif draft.sandbox==1:
        C.label(settings,"起落架",0.,y,half,22.,15,C.MUTED)
        C.field(settings,["收起","放下"],int(draft.testGear),0.,y+23.,half,38.,func(i):_value("testGear",i==1)).name="TrialGear"
        C.label(settings,"发动机",right,y,half,22.,15,C.MUTED)
        C.field(settings,["运转","关闭"],int(draft.testCold),right,y+23.,half,38.,func(i):_value("testCold",i==1)).name="TrialEngine"
        y+=row
    else:
        if draft.sandbox==2:
            C.label(settings,"来袭机炮  /  模拟弹丸",0.,y,half,22.,15,C.PALE)
            var names:=guns.map(func(g):return str(g.name) if g.id else "通用试验弹 · 20 mm")
            var field:=C.field(settings,names,int(draft.get("testGun",0)),0.,y+23.,half,38.,
                func(i):_value("testGun",i))
            field.name="TrialGun"
            field.tooltip_text=C.UI.text("更换机炮保留相对速度，可另选炮口初速。")
            for k in guns.size():
                field.set_item_metadata(k,int(guns[k].id))
                field.set_item_tooltip(k,"%s   %.0f g（模拟）"%[names[k],guns[k].massKg*1000.])
        else:
            C.label(settings,"来弹型号",0.,y,half,22.,15,C.PALE)
            _store_picker(y,half)
            _store_readout(y+row+1.,w)
        _speed_number("testRelative",right,y,half,1.)
        y+=row+store_h
        if draft.sandbox==2:
            C.label(settings,"模拟弹种",0.,y,half,22.,15,C.PALE)
            var kind:=C.field(settings,STORES.ROUNDS,int(draft.testRoundKind),0.,y+23.,half,38.,
                func(i):_value("testRoundKind",i))
            kind.name="TrialRoundKind"
            C.label(settings,"炮口初速",right,y,half,22.,15,C.MUTED)
            var use:=C.button(settings,"",right,y+23.,half,38.,_gun_speed,"secondary","",15)
            use.name="UseMuzzleSpeed"
            use.tooltip_text=C.UI.text("将炮口初速代入相对速度。试验不叠加发射机速度。")
            y+=row
            _number("弹丸数  /  枚","testRoundCount",0.,y,half,1.,64.,1.)
            _number("分布密度  /  枚/m²","testRoundDensity",right,y,half,.1,100.,.1)
            y+=row
        _number("来袭方位  /  °","testAzimuth",0.,y,half,-180.,180.,.5)
        _number("来袭仰角  /  °","testElevation",right,y,half,-90.,90.,.5)
        y+=row
    if draft.testPair or draft.sandbox>1:
        _number("横向间隔  /  m","testOffset",0.,y,half,-60.,60.,.05)
        _number("高度差  /  m" if draft.testPair else "垂直偏移  /  m","testVertical",right,y,half,-60.,60.,.05)
        y+=row
        if draft.testPair:_number("交会前置时间  /  s","testLead",0.,y,half,.1,4.,.025)
        else:_number("参考距离  /  m","testRange",0.,y,half,1.,1000.,.5)
        _number("沿航迹偏移  /  m","testAlong",right,y,half,-60.,60.,.05)
        y+=row
        right=0.
        C.button(settings,"间隔归零",half+14.,y+23.,half,38.,_zero_offsets,"secondary","renew",15)
    else:right=0.
    C.label(settings,"初始模拟倍率",right,y,half,22.,15,C.MUTED)
    C.field(settings,["1/32 ×","1/16 ×","1/8 ×","1/4 ×","1/2 ×","1 ×","2 ×"],RATES.find(draft.trialSpeed),
        right,y+23.,half,38.,func(i):_value("trialSpeed",RATES[i]))
    settings.custom_minimum_size=Vector2(w,y+64.)
    C.button(panel,"开始试验",left,size.y-68.,layout_width,68.,_launch_scene,"primary","arrow--right",21).name="LaunchTrial"
    _refresh()
    # A newly added SubViewport can render before its initial camera state
    # reaches the renderer. Draw the settled state once without moving it.
    if not RenderingServer.frame_post_draw.is_connected(_settle_preview):
        RenderingServer.frame_post_draw.connect(_settle_preview,CONNECT_ONE_SHOT)

func _settle_preview()->void:
    if is_inside_tree() and is_instance_valid(studio) and preview.visible:_redraw()

func _toggle_rehearsal()->void:
    rehearsal=not rehearsal
    draft.testRunIn=rehearsal
    _refresh()

# Changing the sample position does not require a new aircraft or private
# flight instance. Keep model and count in this key for the equipment view.
func _aircraft_pose(cfg:Dictionary)->Dictionary:
    var key:=cfg.duplicate()
    if int(key.get("sandbox",0))>1:
        for setting in ["testOffset","testVertical","testAlong","testRange","testAzimuth",
                "testElevation","testDirection","testRunIn","testGunAir","testRelative","testRoundDensity"]:
            key.erase(setting)
    return key

func _preview_frame()->bool:
    var cfg:=conditions()
    cfg.erase("trialSpeed")
    if initial.is_empty() or _aircraft_pose(cfg)!=_aircraft_pose(pose_key):
        # Only the initial aircraft pose is needed here. Rehearsal lives
        # in trial_path, so an interrupted run still leaves an editable page.
        var pose_config:=cfg.duplicate()
        pose_config.erase("testRunIn")
        var frame:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"start","config":pose_config})))
        if not frame.get("ok",false) or frame.get("tick",-1)!=0:
            if "Trial peer outside map" in str(frame.get("error","")):preview_error="对象机超出图幅，请调整起点或航向。"
            else:preview_error=_overlap(frame)
            return false
        if draft.testPair and frame.peers.is_empty():return false
        initial=frame
        if number_boxes.has("testHeight"):
            var agl_box:SpinBox=number_boxes.testHeight
            var final_leg:bool=cfg.get("testTouchdown",false) or cfg.has("testFinalDistanceM")
            agl_box.min_value=0. if final_leg else 4.
            agl_box.set_value_no_signal(float(frame.state.agl) if final_leg else draft.testHeight)
            agl_box.editable=not final_leg
            agl_box.tooltip_text="由跑道与飞机几何计算，选择自定义可修改高度" if final_leg else ""
    pose_key=cfg
    var pose:Dictionary=initial.own
    if studio.subject!=pose.id:
        if is_instance_valid(studio.rig):
            studio.remove_child(studio.rig)
            studio.rig.queue_free()
        studio.rig=RIG.new()
        studio.add_child(studio.rig)
        if not studio.rig.open(pose.id):return false
        studio.subject=pose.id
    studio.frame=initial
    studio.rig.load_field(runtime.skin_field(0))
    # Trial paths use the lead's horizontal frame. Keep the solved bank
    # and pitch and remove only the lead's heading from both aircraft.
    studio.rig.basis=RIG.orientation([pose.angles[0],pose.angles[1],0.])
    studio.rig.pose(pose,0.,initial.state)
    return true

# Which body starts inside a building, a mast or a bridge.
func _overlap(reply:Dictionary)->String:
    var reason:=str(reply.get("error",""))
    if not reason.begins_with("Trial overlap of "):return ""
    var who:="本机"
    if "aircraft 1" in reason:who=DESIGN.short_name(draft.testPeer)
    elif "test body" in reason:who="机炮" if draft.sandbox==2 else DESIGN.store_title(draft.testWeapon)
    return "  ·  ".join([who,"起点与建筑、灯架或桥梁重叠，请调整位置或高度。"])

func _refresh()->void:
    _sync_environment()
    _show_environment()
    preview_error=""
    if speed_mode!=SPD.preference:_sync_speeds()
    var profile:Dictionary=shapes[draft.aircraft]
    var issue:=_show_store() if draft.sandbox>2 else ""
    if absf(draft.testSink)>draft.testSpeed*.97:
        issue="本机垂直速度过大，请降低至真空速的 97% 以内。"
    elif draft.testPair and absf(draft.testPeerSink)>draft.testPeerSpeed*.97:
        issue="对象机垂直速度过大，请降低至真空速的 97% 以内。"
    elif draft.sandbox>1 and draft.testRange>draft.testRelative*9.:
        issue=tr("预演时长超过 9 秒，请缩短参考距离或提高相对速度。")
    if issue.is_empty() and not _preview_frame():issue=preview_error if not preview_error.is_empty() else "请检查试验条件、型号和挂载。"
    if is_instance_valid(run_in):
        run_in.text=tr("轨迹预演") if rehearsal else tr("匀速布置")
        run_in.set_pressed_no_signal(rehearsal)
        C.skin(run_in,"selected" if rehearsal else "dark")
    if is_instance_valid(gun_air):
        gun_air.text=tr("空气作用") if draft.testGunAir else tr("重力基线")
        gun_air.set_pressed_no_signal(draft.testGunAir)
        C.skin(gun_air,"selected" if draft.testGunAir else "dark")
    if is_instance_valid(scrub) and issue.is_empty():
        path=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"trial_path","config":conditions()})))
        if not path.get("ok",false):
            issue=_overlap(path)
            if issue.is_empty():issue="请检查试验条件、型号和挂载。"
        elif draft.sandbox>1 and rehearsal and not path.get("rehearsed",false):
            issue=tr("预演未完成，请检查飞行状态或关闭预演。")
        elif draft.sandbox>2 and int(path.get("model",-1))!=int(draft.testWeapon):
            issue="预览型号与所选型号不一致，试验未启动。"
        elif not _prepare_other():
            issue="无法载入对象模型。"
        else:
            _place_pair()
            if draft.testPair and RIG.vec(path.start).length()<.42*(_extent(draft.aircraft)+_extent(draft.testPeer)):
                issue="两机起点过近，请增加交会前置时间、速度差或间隔。"
    elif issue.is_empty():
        var ground:=float(initial.state.agl)
        var aircraft_height:=_extent(draft.aircraft)*1.07
        var y_scale:=maxf(aircraft_height,profile.length_m*preview.size.y/preview.size.x*1.36)
        var centre:=Vector3.ZERO
        if ground<y_scale*.78:
            centre.y=minf(0.,y_scale*.41-ground)
            y_scale=maxf(y_scale,ground+aircraft_height*.61)
        var distance:=_extent(draft.aircraft)*2.
        studio.camera.look_at_from_position(centre+Vector3.RIGHT*distance,centre,Vector3.UP)
        studio.camera.set_orthogonal(y_scale,.03,distance*2.)
        _capture_fit()
        _redraw()
    preview.visible=issue.is_empty()
    panel.get_node("LaunchTrial").disabled=not issue.is_empty()
    var title:String=GROUPS[group_index][0]
    if draft.testPair:title="%s    ·    %+.1f°    ·    %s"%[DESIGN.short_name(draft.testPeer),draft.testAspect,SPD.format_speed(draft.testPeerSpeed,draft.testPeer)]
    elif draft.sandbox==2:
        var index:=int(draft.get("testGun",0))
        var model:String=guns[index].name if index>0 and index<guns.size() else "通用 20 mm"
        var kind:=int(draft.get("testRoundKind",0))
        if index>=0 and index<guns.size():
            var preset:=int(guns[index].get("roundKind",1))
            if not kind:kind=preset
            var options:=settings.get_node("TrialRoundKind") as OptionButton
            options.set_item_text(0,STORES.round_name(0)+" · "+STORES.round_name(preset))
            C.fit_choice(options,16)
            options.tooltip_text=C.UI.text("只有弹体破裂才释放破片。燃烧型把部分能量用于加热破口。")
            var use:=settings.get_node("UseMuzzleSpeed") as Button
            var mps:=float(guns[index].get("speedMps",0.))
            use.disabled=mps<=0.
            use.text=C.UI.text("代入")+"  "+SPD.format_speed(mps,draft.aircraft)
        title="%s · %s   %d 枚　%.1f 枚/m²"%[model,STORES.round_name(kind),draft.testRoundCount,draft.testRoundDensity]
    elif draft.sandbox>2 and issue.is_empty():
        var entry:Dictionary=stores.entries[int(draft.testWeapon)]
        title="%s · %s · %s"%[DESIGN.store_title(draft.testWeapon),entry.family,
            STORES.effect(draft.sandbox,draft.testContact)]
    var own:=DESIGN.title(draft.aircraft)
    var caption:="%s   %s   /   %s    ·    %d Hz"%[own,SPD.format_speed(draft.testSpeed,draft.aircraft),title,draft.physicsHz]
    var px:=18
    if C.font(2).get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>summary.size.x:
        caption=caption.replace("    ","  ").replace("   ","  ")
        while px>14 and C.font(2).get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>summary.size.x:px-=1
        if C.font(2).get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>summary.size.x:
            caption=caption.replace(own,DESIGN.short_name(draft.aircraft)).replace("  "," ")
    summary.text=caption if issue.is_empty() else issue
    summary.add_theme_font_size_override("font_size",px if issue.is_empty() else 18)
    C.fit_choice(settings.get_node("TrialAircraft"),16,DESIGN.short_name(draft.aircraft))
    if settings.has_node("TrialType") and stores.matches(draft):
        C.fit_choice(settings.get_node("TrialType"),17,DESIGN.short_name(DESIGN.STORES[int(draft.testWeapon)]))
    if settings.has_node("PeerType"):C.fit_choice(settings.get_node("PeerType"),17)
    summary.add_theme_color_override("font_color",C.PALE if issue.is_empty() else C.WARN)

func _extent(id:String)->float:
    return maxf(shapes[id].length_m,shapes[id].span_m)

func _prepare_other()->bool:
    var id:String=draft.testPeer if draft.testPair else "store-%d"%int(path.model)
    if not draft.testPair and path.model==1:id+="/"+str(int(path.get("gun",0)))
    if other_id==id and is_instance_valid(other):
        if draft.testPair:_pose_peer(other)
        return true
    if is_instance_valid(other):
        studio.remove_child(other)
        other.queue_free()
    if draft.testPair:
        var peer:=RIG.new()
        studio.add_child(peer)
        other=peer
        if not peer.open(id):return false
        _pose_peer(peer)
    else:
        var gun:=int(path.get("gun",-1))
        var diameter:=float(guns[gun].boreMm) if gun>=0 and gun<guns.size() else 24.
        other=RIG.component(int(path.model),diameter)
        if not other.has_meta("shells") or other.get_meta("shells").is_empty():
            other.free()
            other=null
            other_id=""
            return false
        studio.add_child(other)
    other_id=id
    return true

func _pose_peer(peer:RIG)->void:
    var pose:Dictionary=initial.peers[0]
    peer.load_field(runtime.skin_field(int(pose.slot)))
    peer.pose(pose,0.)
    peer.basis=RIG.orientation([pose.angles[0],pose.angles[1],pose.angles[2]-initial.own.angles[2]])

func _reset_frame()->void:
    panning=false
    view_zoom=1.
    view_offset=Vector2.ZERO

func _capture_fit()->void:
    fit_pose=studio.camera.transform
    fit_height=studio.camera.size
    _apply_frame()

func _apply_frame()->void:
    # Distances are in the orthographic camera plane at unit zoom.
    # Refit on time changes without losing the operator's inspection area.
    var basis:=fit_pose.basis
    var metres:=fit_height/maxf(1.,preview.size.y)
    var pose:=fit_pose
    pose.origin+=(basis.x*view_offset.x-basis.y*view_offset.y)*metres
    studio.camera.transform=pose
    studio.camera.size=fit_height/view_zoom

func _zoom_at(point:Vector2,factor:float)->void:
    var old:=view_zoom
    view_zoom=clampf(old*factor,.25,48.)
    view_offset+=(point-preview.size*.5)*(1./old-1./view_zoom)
    _apply_frame()
    _redraw()

func _ruler(overlay:Control)->void:
    if initial.is_empty() or studio.camera.size<=0.:return
    var pixels_per_m:=preview.size.y/studio.camera.size
    var goal:=minf(125.,preview.size.x*.22)/pixels_per_m
    var decade:=pow(10.,floorf(log(goal)/log(10.)))
    scale_metres=decade*(5. if goal>=5.*decade else 2. if goal>=2.*decade else 1.)
    scale_pixels=scale_metres*pixels_per_m
    var y:=overlay.size.y-(55. if is_instance_valid(scrub) else 16.)
    var a:=Vector2(19.,y)
    var b:=a+Vector2(scale_pixels,0.)
    var label:="%.0f m"%scale_metres if scale_metres>=1. else "%.0f cm"%(scale_metres*100.)
    var ink:=C.INK
    var font:=C.font(2)
    var room:=maxf(scale_pixels,font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x)
    overlay.draw_rect(Rect2(11.,y-34.,room+16.,42.),Color(C.CANVAS,.88))
    overlay.draw_string(font,a-Vector2(0.,12.),label,HORIZONTAL_ALIGNMENT_LEFT,-1,14,ink)
    overlay.draw_line(a,b,ink,2.)
    for i in 3:
        var at:=a.lerp(b,i*.5)
        overlay.draw_line(at,at-Vector2(0.,4. if i==1 else 7.),ink,2.)

func _redraw()->void:
    studio.camera.force_update_transform()
    studio.render_target_update_mode=SubViewport.UPDATE_ONCE
    preview.queue_redraw()
    preview.get_meta("overlay").queue_redraw()

func _fit_line(value:String,space:float)->int:
    var px:=15
    while px>11 and C.font(2).get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>space:px-=1
    return px

func _track_point(at:float)->Vector3:
    var samples:Array=path.get("samples",[])
    if samples.size()<2:return RIG.vec(path.start).lerp(relative_marker,at)
    var frame:=clampf(at,0.,1.)*float(samples.size()-1)
    var i:=mini(floori(frame),samples.size()-2)
    return RIG.vec(samples[i]).lerp(RIG.vec(samples[i+1]),frame-float(i))

func _place_pair()->void:
    if not path.get("ok",false) or not is_instance_valid(other):return
    var line:=RIG.vec(path.velocity)
    relative_marker=RIG.vec(path.marker) if path.has("marker") else RIG.vec(path.start)+line*float(path.duration)
    var point:=_track_point(scrub.value)
    if path.get("rehearsed",false) or path.get("airDrag",false):
        line=_track_point(scrub.value+.01)-_track_point(scrub.value-.01)
    var centre:=point*.5
    other.position=point
    if not draft.testPair:other.basis=Basis(Quaternion(Vector3.FORWARD,line.normalized()))
    elif drag_state.get("rotate",false):
        other.basis=RIG.orientation([draft.testPeerBank,draft.testPeerPitch,draft.testAspect])
    var size_m:=_extent(draft.aircraft)
    if draft.testPair:size_m=maxf(size_m,_extent(draft.testPeer))
    var lateral:=absf(point.y if side_view else point.x)
    var extent:=maxf((absf(point.z)+size_m*1.34)*preview.size.y/preview.size.x,(lateral+size_m*.96)*1.38)
    var height:=maxf(100.,point.length()+size_m*2.)
    if drag_state.is_empty():
        studio.camera.look_at_from_position(centre+(Vector3.RIGHT if side_view else Vector3.UP)*height,centre,Vector3.UP if side_view else Vector3.LEFT)
        studio.camera.set_orthogonal(extent,.03,height*2.)
        _capture_fit()
    var status:=tr("无接触预演") if path.get("rehearsed",false) else tr("匀速预览")
    if path.get("airDrag",false):status=tr("空气作用") if path.get("rehearsed",false) else tr("空气对照")
    readout.text=status+"   %.2f / %.2f s"%[scrub.value*path.duration,path.duration]
    readout.add_theme_font_size_override("font_size",_fit_line(readout.text,readout.size.x-3.))
    _redraw()

func conditions()->Dictionary:
    var params:=draft.duplicate(true)
    params.fuel=params.testFuel*.01
    params.scenario=0
    ENVIRONMENT.clear_editor_fields(params)
    params.players=1
    if int(draft.sandbox)>1:params.testRunIn=rehearsal
    else:params.erase("testRunIn")
    params.assistLevel=0
    params.assist=false
    params.wearMode=0
    params.reliability=0
    params.erase("testFinalDistanceM")
    params.erase("testTouchdown")
    if not draft.get("testSea",false):
        if int(draft.get("ownPhase",0))==4:params.testFinalDistanceM=4200.
        elif int(draft.get("ownPhase",0))==6:params.testTouchdown=true
    return params

func _start()->void:
    # Guard shortcuts and stale button callbacks as well as pointer clicks.
    if not drag_state.is_empty():_finish_shift()
    for box in number_boxes.values():
        if box.get_line_edit().has_focus():box.apply()
    var clock:LineEdit=settings.get_node("TrialClock")
    if clock.has_focus():clock.release_focus()
    if panel.get_node("LaunchTrial").disabled:return
    if draft.sandbox>2:
        var cfg:=conditions()
        cfg.erase("trialSpeed")
        if not stores.matches(cfg) or cfg!=pose_key or not path.get("ok",false) or int(path.get("model",-1))!=int(cfg.testWeapon):
            _refresh()
            return
    run_trial.emit(conditions())

func _plot()->void:
    var w:=preview.size.x
    var h:=preview.size.y
    preview.draw_rect(Rect2(0.,0.,w,h),C.CANVAS)
    var centre:=_screen(Vector3.ZERO)
    if initial.is_empty():return
    var scale:=h/studio.camera.size
    var unit:=scale
    while unit<18.:unit*=2.
    while unit>76.:unit*=.5
    var dx:=fposmod(centre.x,unit)
    var dy:=fposmod(centre.y,unit)
    for j in ceili(w/unit):
        var a:=dx+j*unit
        preview.draw_line(Vector2(a,0),Vector2(a,h),C.GRID)
    for j in ceili(h/unit):
        var a:=dy+j*unit
        preview.draw_line(Vector2(0,a),Vector2(w,a),C.GRID)
    if not is_instance_valid(scrub):
        var angle:=asin(clampf(draft.testSink/draft.testSpeed,-1.,1.))
        var slope:=Vector2(cos(angle),sin(angle))
        preview.draw_line(centre,centre+slope*minf(w*.42,h*.45/maxf(.01,slope.y)),C.TRAJECTORY,2.,true)
        var agl:=float(initial.state.agl)
        var ground_y:=centre.y+agl*scale
        var surface:="海面" if draft.testSea else "地面"
        if ground_y<=h-12.:
            preview.draw_line(Vector2(0,ground_y),Vector2(w,ground_y),C.TEAL if draft.testSea else C.MUTED,2.)
        else:surface+="在视野下方"
        var gear:="放下" if initial.own.gear>.99 else "收起"
        var engine:="运转" if initial.state.engines[0].run else "关闭"
        preview.draw_string(C.font(),Vector2(15,25),"%s    /    %s %s    /    %s %s"%[tr("初始姿态"),tr("起落架"),tr(gear),tr("发动机"),tr(engine)],HORIZONTAL_ALIGNMENT_LEFT,-1,15,C.PALE)
        preview.draw_string(C.font(),Vector2(15,minf(h-15.,ground_y-9.)),"%s    ·    %s %.1f m"%[tr(surface),tr("离地"),agl],HORIZONTAL_ALIGNMENT_LEFT,-1,14,C.MUTED)

func _screen(p:Vector3)->Vector2:
    return studio.camera.unproject_position(p)*preview.size/Vector2(studio.size)

func _overlay(target:Control)->void:
    _ruler(target)
    if not is_instance_valid(scrub) or not path.get("ok",false) or not is_instance_valid(other):return
    var color:=C.TRAJECTORY
    var p:=_screen(other.position)
    var t:=_screen(relative_marker)
    var a:=_screen(Vector3.ZERO)
    var bounds:=Rect2(10.,51.,target.size.x-20.,target.size.y-102.)
    var projection:="侧视" if side_view else "俯视"
    var label:=DESIGN.short_name(draft.testPeer) if draft.testPair else DESIGN.store_title(int(path.model))
    var caption:=tr(projection)+"   /   "+tr("本机")+" "+DESIGN.short_name(draft.aircraft)
    var separation:=tr("相距")+" %.1f m"%other.position.length()
    var sample:=label+"   ·   "+separation
    var text_space:=target.size.x-(255. if is_instance_valid(run_in) else 114.)
    var px:=_fit_line(caption+"    "+sample,text_space)
    var start:=C.font(2).get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+35.
    if C.font(2).get_string_size(sample,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+start>text_space+15.:
        sample=separation
    target.draw_string(C.font(2),Vector2(15.,29.),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px,C.PALE)
    target.draw_string(C.font(2),Vector2(start,29.),sample,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)
    if not draft.testPair and (path.model==1 or studio.camera.size>90.):target.draw_circle(p,4.,color,false,1.5,true)
    for offset in path.get("offsets",[]):
        var shift:=RIG.vec(offset)
        target.draw_circle(_screen(other.position+shift),2.3,color)
        target.draw_circle(_screen(relative_marker+shift),1.6,Color(color,.76))
    var next:=t
    var air:bool=path.get("airDrag",false)
    if air:
        next=_screen(_track_point(1.))
        var reference:Array=path.get("baseline",[])
        var step:=int(roundf(scrub.value*float(path.airLossJ.size()-1)))
        if reference.size()>1:
            for i in range(0,reference.size()-1,2):
                target.draw_line(_screen(RIG.vec(reference[i])),_screen(RIG.vec(reference[i+1])),Color(C.MUTED,.55),1.3,true)
        if bounds.has_point(next):
            target.draw_line(next+Vector2(-5.,-5.),next+Vector2(5.,5.),C.TEAL,2.,true)
            target.draw_line(next+Vector2(5.,-5.),next+Vector2(-5.,5.),C.TEAL,2.,true)
        if drag_state.is_empty():
            var loss:=tr("空气耗散")+"  %.1f J"%path.airLossJ[step]
            var transfer:=tr("风做功")+"  %+.1f J"%path.windWorkJ[step]
            var values:=loss+"     "+transfer
            var width:=maxf(100.,target.size.x-258.)
            target.draw_string(C.font(2),Vector2(16.,68.),values,HORIZONTAL_ALIGNMENT_LEFT,width,_fit_line(values,width),C.MUTED)
            var legend:=tr("参考时刻位置")
            target.draw_line(Vector2(17.,82.),Vector2(26.,91.),C.TEAL,1.6,true)
            target.draw_line(Vector2(26.,82.),Vector2(17.,91.),C.TEAL,1.6,true)
            target.draw_string(C.font(2),Vector2(34.,92.),legend,HORIZONTAL_ALIGNMENT_LEFT,width-16.,14,C.TEAL)
    var dir:=p.direction_to(next)
    var arrow:=minf(p.distance_to(next)-8.,124.)
    if (path.get("rehearsed",false) or air) and arrow>16.:
        # The tangent follows the computed path. The manual marker remains
        # independent of the unimpeded endpoint in the moving air.
        var pts:=PackedVector2Array()
        for j in 33:pts.append(_screen(_track_point(lerpf(scrub.value,1.,j/32.))))
        for j in range(0,32,2):
            target.draw_line(pts[j],pts[j+1],Color(color,.68),1.5,true)
        var stem:=p
        var left:=arrow
        for j in range(1,33):
            var d:=stem.distance_to(pts[j])
            if d<.001:continue
            dir=stem.direction_to(pts[j])
            if d>=left:
                var end:=stem+dir*left
                for sign_ in [-1.,1.]:
                    target.draw_line(end,end-dir*9.+dir.orthogonal()*sign_*5.,color,2.,true)
                break
            stem=pts[j]
            left-=d
    elif arrow>16.:
        var end:=p+dir*arrow
        target.draw_dashed_line(p,end,color,1.5,5.)
        for sign_ in [-1.,1.]:
            target.draw_line(end,end-dir*9.+dir.orthogonal()*sign_*5.,color,2.,true)
    if bounds.has_point(t):
        target.draw_circle(t,9.,Color(C.BASE,.48))
        target.draw_circle(t,7.,color,false,1.8,true)
        target.draw_circle(t,2.,color)
    if drag_state.get("rotate",false):
        var bearing:float=draft.testAspect if draft.testPair else draft.testAzimuth
        var note:="相对航向  %+.1f°"%bearing if draft.testPair else "方位 %+.1f°    仰角 %+.1f°    距离 %.1f m"%[bearing,draft.testElevation,draft.testRange]
        target.draw_string(C.font(2),Vector2(16.,54.),note,HORIZONTAL_ALIGNMENT_LEFT,-1,15,color)
    elif not drag_state.is_empty():
        target.draw_string(C.font(2),Vector2(16.,54.),"横向 %+.2f m    高度 %+.2f m    沿程 %+.2f m"%[draft.testOffset,draft.testVertical,draft.testAlong],HORIZONTAL_ALIGNMENT_LEFT,-1,15,color)
    if draft.testPair:
        for entry in [[a,C.PALE,studio.rig],[p,color,other]]:
            var tip:=_screen(entry[2].position-entry[2].basis.z*3.)
            var head:Vector2=entry[0].direction_to(tip)
            var dot:Vector2=entry[0]
            target.draw_circle(dot,3.,entry[1])
            if not side_view and entry[2]==other:
                target.draw_circle(dot+head*35.,7.,Color(C.BASE,.84))
                target.draw_circle(dot+head*35.,7.,color,false,1.6,true)
            target.draw_line(dot,dot+head*35.,entry[1],1.7,true)
            for sign_ in [-1.,1.]:
                target.draw_line(dot+head*35.,dot+head*27.+head.orthogonal()*sign_*4.,entry[1],1.7,true)

func _zero_offsets()->void:
    for key in OFFSET_FIELDS:draft[key]=0.
    drag_state.clear()
    _sync_controls()
    _refresh()

func _handle(point:Vector2)->String:
    if not path.get("ok",false) or not is_instance_valid(other) or not is_instance_valid(scrub):return ""
    var p:=_screen(other.position)
    var t:=_screen(relative_marker)
    if point.distance_to(t)<=14.:return "target"
    if draft.testPair:
        var tip:=p+p.direction_to(_screen(other.position-other.basis.z*3.))*35.
        if not side_view and tip.distance_to(point)<14.:return "heading"
        if point.distance_to(p)<clampf(_extent(other_id)*.41*preview.size.y/studio.camera.size,18.,94.):return "target"
    elif scrub.value<1.:
        var end:=p.move_toward(_screen(_track_point(1.)) if path.get("airDrag",false) else t,124.)
        if point.distance_to(p)<18. or Geometry2D.get_closest_point_to_segment(point,p,end).distance_to(point)<11.:
            return "rod"
    return ""

func _axes()->Basis:
    if draft.testPair:
        var v:=RIG.vec(path.velocity)
        var x:=Vector3(v.z,0.,-v.x).normalized()
        if x.is_zero_approx():x=Vector3.RIGHT
        return Basis(x,Vector3.UP,Vector3(-x.z,0.,x.x))
    return RIG.orientation([draft.testBank,draft.testPitch,0.])*RIG.orientation([0.,draft.testElevation,draft.testAzimuth])

func _begin_shift(point:Vector2)->bool:
    var handle:=_handle(point)
    position_selected=handle=="target"
    if handle.is_empty():return false
    if position_selected:preview.grab_focus()
    var camera:=studio.camera
    var center:=_screen(other.position)
    var t:=_screen(relative_marker)
    drag_state={"screen":point,"offset":Vector3(draft.testOffset,draft.testVertical,draft.testAlong),
        "factor":camera.size/preview.size.y,"camera":camera.global_basis,"axes":_axes().transposed(),
        "rotate":handle!="target","start":other.position,"target":relative_marker,"center":center,
        "lever":clampf((point-t).dot(center-t)/maxf(.01,center.distance_squared_to(t)),.08,1.)}
    if path.get("rehearsed",false) and handle=="rod":
        drag_state.free_line=-RIG.vec(path.velocity)*float(path.duration)*(1.-scrub.value)
    preview.mouse_default_cursor_shape=Control.CURSOR_DRAG
    return true

func _shift(point:Vector2)->void:
    if drag_state.is_empty():return
    var delta:Vector2=(point-drag_state.screen)*float(drag_state.factor)
    var world_delta:Vector3=drag_state.camera*Vector3(delta.x,-delta.y,0.)
    var values:Vector3=drag_state.offset+drag_state.axes*world_delta
    if drag_state.rotate and draft.testPair:
        var direction:Vector2=point-drag_state.center
        if direction.length()<5.:return
        draft.testAspect=snappedf(rad_to_deg(direction.angle()),.1)
        values=drag_state.offset
    elif drag_state.rotate:
        # Keep the marker fixed in aircraft space while the projectile is
        # moved in the current projection. Undo the preview time fraction
        # and the grip's position along the stem, then invert the attitude.
        var ray:Vector3=drag_state.start-drag_state.target+world_delta/float(drag_state.lever)
        if drag_state.has("free_line"):ray=drag_state.free_line+world_delta/float(drag_state.lever)
        if ray.length()<.001:return
        var local:=RIG.orientation([draft.testBank,draft.testPitch,0.]).transposed()*ray
        if Vector2(local.x,local.z).length()>.0001:
            draft.testAzimuth=snappedf(rad_to_deg(atan2(local.x,-local.z)),.01)
        draft.testElevation=snappedf(rad_to_deg(asin(clampf(local.normalized().y,-1.,1.))),.01)
        var minimum:=.5*_extent(draft.aircraft)+6.
        draft.testRange=snappedf(clampf(ray.length()/(1.-scrub.value),minimum,minf(1000.,draft.testRelative*9.)),.01)
        values=_axes().transposed()*drag_state.target
    for i in 3:
        draft[OFFSET_FIELDS[i]]=snappedf(clampf(values[i],-60.,60.),.001)
    _sync_controls()
    path=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"trial_path","config":conditions()})))
    _place_pair()

func _finish_shift()->void:
    if drag_state.is_empty():return
    drag_state.clear()
    preview.mouse_default_cursor_shape=Control.CURSOR_ARROW
    _refresh()

func _preview_input(event:InputEvent)->void:
    if event is InputEventMouseButton and drag_state.is_empty():
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            if event.pressed:
                var sign_:=1. if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1.
                _zoom_at(event.position,pow(1.2,sign_*(event.factor if event.factor>0. else 1.)))
            preview.accept_event()
            return
        if event.button_index==MOUSE_BUTTON_RIGHT:
            panning=event.pressed
            preview.mouse_default_cursor_shape=Control.CURSOR_DRAG if panning else Control.CURSOR_ARROW
            preview.accept_event()
            return
        if event.pressed and event.double_click and event.button_index==MOUSE_BUTTON_LEFT:
            _reset_frame()
            _apply_frame()
            _redraw()
            preview.accept_event()
            return
    if panning and event is InputEventMouseMotion:
        view_offset-=event.relative/view_zoom
        _apply_frame()
        _redraw()
        preview.accept_event()
        return
    if event is InputEventMagnifyGesture and drag_state.is_empty():
        _zoom_at(event.position,event.factor)
        preview.accept_event()
        return
    if not is_instance_valid(scrub):return
    if event is InputEventKey and event.pressed and position_selected and drag_state.is_empty() and path.get("ok",false):
        var step:=.01 if event.shift_pressed else 1. if event.ctrl_pressed else .1
        var delta:=Vector3.ZERO
        match event.keycode:
            KEY_UP:delta.y=step
            KEY_DOWN:delta.y=-step
            KEY_LEFT:delta.x=-step
            KEY_RIGHT:delta.x=step
            KEY_ESCAPE:
                position_selected=false
                preview.release_focus()
                preview.accept_event()
                return
            _:return
        var shift:=_axes().transposed()*(studio.camera.global_basis*delta)
        for i in 3:
            var key:String=OFFSET_FIELDS[i]
            draft[key]=snappedf(clampf(float(draft[key])+shift[i],-60.,60.),.001)
        _sync_controls()
        _refresh()
        preview.accept_event()
        return
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        if event.pressed:
            if not _begin_shift(event.position):return
        else:_finish_shift()
    elif event is InputEventScreenTouch:
        if event.pressed:
            if not _begin_shift(event.position):return
        else:_finish_shift()
    elif event is InputEventMouseMotion or event is InputEventScreenDrag:
        if drag_state.is_empty():
            if path.get("ok",false) and is_instance_valid(other):
                preview.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND if not _handle(event.position).is_empty() else Control.CURSOR_ARROW
            return
        _shift(event.position)
    else:return
    preview.accept_event()
