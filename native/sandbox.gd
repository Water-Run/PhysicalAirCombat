# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Local trial editor. It changes initial conditions only. Slots, structures
## and contacts are the same ones the free flight session uses.
const C=preload("res://carbon.gd")
const KIND:=["飞行与着地","机炮弹丸","高爆冲击","环状破片","未起爆接触"]
const DIRECTIONS:=["从左侧","从右侧","从前方","从后方"]
const PRESETS:=[
    ["擦地滑行",1,9.,119.,6.,-3.,-2.,0.,0.,0,130.],
    ["大坡度触地",1,26.,142.,23.,46.,-13.,0.,0.,0,130.],
    ["机鼻撞地",1,42.,178.,68.,0.,-25.,0.,0.,0,130.],
    ["局部贯穿",2,1250.,179.,0.,0.,1.,.1,0.,0,715.],
    ["近距冲击",3,1250.,179.,0.,0.,1.,-.5,.3,0,265.],
    ["环状破片",4,1250.,179.,0.,0.,1.,.2,.45,2,245.],
    ["未爆接触",5,1150.,160.,0.,0.,0.,0.,0.,0,60.],
    ["主轮接地",1,6.,76.,1.5,0.,4.,0.,0.,0,130.,{"gear":true}],
    ["侧倾接地",1,9.,84.,3.5,12.,4.,0.,0.,0,130.,{"gear":true}],
    ["硬着陆",1,9.,84.,9.,0.,4.,0.,0.,0,130.,{"gear":true}],
    ["高速触地",1,62.,385.,136.,0.,-22.,0.,0.,0,130.],
    ["倒飞触地",1,22.,121.,13.,180.,-5.,0.,0.,0,130.],
    ["擦过翼尖",2,1250.,179.,0.,0.,1.,1.,.1,3,430.],
    ["上方掠过",2,1250.,179.,0.,0.,1.,0.,3.8,0,420.],
    ["斜向冲击",3,1250.,179.,0.,0.,1.,2.5,1.8,1,260.],
    ["环状偏移",4,1250.,179.,0.,0.,1.,4.2,.9,2,245.],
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
    ["双机低速",1,1250.,85.,0.,0.,1.,0.,0.,0,130.,{"pair":true}],
    ["双机高速",1,1250.,285.,0.,0.,1.,0.,0.,0,130.,{"pair":true}],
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
    ["台风环境",1,2210.,175.,0.,0.,1.,0.,0.,0,130.,{"weather":5}]]
const GROUPS:=[
    ["接地",[0,1,2,7,8,9,10,11],"对照入射角、下沉速度和起落架状态，观察触地位置与形变。"],
    ["损伤沙盒",[3,4,5,6,12,13,14,15,16],"改变弹体与飞机的相对位置，检查局部穿孔和断裂。"],
    ["入水",[17,18,19,20,21,22],"海面试验。对照冲击峰值、机身进水、发动机吸水与乘员状态。"],
    ["空中相撞",[23,24,25,26,27,28],"两架同型飞机反向飞行。调节水平与垂直间隔，比较接触与错开。"],
    ["应急",[29,30,31,32,33,34],"可驾驶机型手动触发。连续按三次 J 弹射，按 Home 尝试启动。"],
    ["气象",[35,36,37,38,39,40],"保持机型、姿态和气象种子一致，对照风场与能见度变化。"]]
var group_index:=0
const FIELDS:=["sandbox","testHeight","testSpeed","testSink","testBank","testPitch",
    "testOffset","testVertical","testDirection","testRelative"]
signal run_trial(config:Dictionary)
signal back
signal tour
var draft:Dictionary
var aircraft:Array
var bases:Array
var shapes:Dictionary
var layout_width:=0.
const STUDIO=preload("res://bay.gd")
const RIG=preload("res://rig.gd")
var studio:STUDIO
var runtime:RefCounted
var preview:Control
var summary:Label
var panel:Control
var day:=false

func setup(values:Dictionary,options:Array,runways:Array,profiles:Dictionary,light:bool)->void:
    draft=values
    draft.physicsHz=720
    aircraft=options
    bases=runways
    shapes=profiles
    day=light
    if not draft.has("sandbox"):_apply(1)
    else:
        for g in GROUPS.size():
            if int(draft.get("trialPreset",1)) in GROUPS[g][1]:group_index=g
        _build()

func _apply(i:int)->void:
    for k in FIELDS.size():draft[FIELDS[k]]=PRESETS[i][k+1]
    draft["trialPreset"]=i
    for g in GROUPS.size():
        if i in GROUPS[g][1]:group_index=g
    var flags:Dictionary=PRESETS[i].back() if PRESETS[i].back() is Dictionary else {}
    for item in ["Sea","Gear","Pair","Cold"]:draft["test"+item]=flags.get(item.to_lower(),false)
    draft["weather"]=flags.get("weather",0)
    _build()

func _value(key:String,v:Variant)->void:
    draft[key]=v
    _refresh()

func _number(title:String,key:String,x:float,y:float,w:float,lo:float,hi:float,step:float)->void:
    C.label(panel,title,x,y,w,23.,15,C.MUTED)
    var b:=SpinBox.new()
    b.name=key
    b.min_value=lo
    b.max_value=hi
    b.step=step
    b.value=draft[key]
    b.value_changed.connect(func(v):_value(key,v))
    b.get_line_edit().add_theme_font_override("font",C.font(2))
    C.place(panel,b,x,y+26.,w,39.)

func _build()->void:
    if is_instance_valid(panel):
        remove_child(panel)
        panel.queue_free()
    panel=Control.new()
    C.full(self,panel)
    layout_width=clampf(size.x*.33,472.,555.)
    var left:=size.x-layout_width
    C.divider(panel,0.,0.,left,size.y,Color("0c131c"))
    C.divider(panel,left,0.,layout_width,size.y,Color("17191d"))
    var group:Array=GROUPS[group_index]
    var width:=(left-58.)/GROUPS.size()
    for g in GROUPS.size():
        C.button(panel,GROUPS[g][0],28.+g*width,20.,width-3.,43.,_apply.bind(GROUPS[g][1][0]),
            "selected" if g==group_index else "dark","",16).name="group_"+str(g)
    C.label(panel,group[0]+"    /    "+PRESETS[draft.trialPreset][0],32.,76.,left-218.,49.,28,C.INK,1)
    C.button(panel,"地图巡游",left-325.,80.,149.,40.,tour.emit,"secondary","map",16).name="MapTour"
    C.button(panel,"恢复本组",left-172.,80.,141.,40.,func():_apply(draft.trialPreset),"ghost","renew",16)
    C.label(panel,group[2],34.,126.,left-66.,32.,16,C.MUTED)
    var cols:=5 if group[1].size()>8 else 4 if group[1].size()>6 else 3
    width=(left-64.)/cols
    for j:int in range(group[1].size()):
        var i:int=group[1][j]
        var b:=C.button(panel,PRESETS[i][0],32.+(j%cols)*width,174.+(j/cols)*48.,width-4.,44.,
            _apply.bind(i),"selected" if i==draft.trialPreset else "default","",16)
        b.name="trial_"+str(i)
    preview=Control.new()
    C.place(panel,preview,34.,291.,left-68.,size.y-409.)
    preview.set_meta("fixed_preview",true)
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
    C.label(panel,"按 Esc 重试或查看回放。图中显示初始姿态，损伤和飞行结果由仿真计算。",35.,size.y-66.,left-72.,35.,15,C.MUTED)
    var x:=left+28.
    var w:=layout_width-56.
    var half:=(w-14.)*.5
    C.label(panel,"试验条件",x,17.,w,46.,25,C.INK,1)
    C.button(panel,"返回飞行计划",x+w-174.,19.,174.,42.,back.emit,"ghost","arrow--left",16)
    C.label(panel,"机型",x,77.,half,22.,15,C.MUTED)
    C.label(panel,"初始位置",x+half+14.,77.,half,22.,15,C.MUTED)
    var choices:=aircraft.map(func(id):return id if ResourceLoader.exists("res://generated/"+id+".pit.scn") else id+"  ·  AI")
    C.field(panel,choices,aircraft.find(draft.aircraft),x,104.,half,41.,func(i):
        draft.erase("stations")
        draft.loadout=3
        _value("aircraft",aircraft[i]))
    if draft.testSea:
        C.label(panel,"台湾海峡 · 海面",x+half+14.,104.,half,41.,17,C.PALE,1)
    else:
        C.field(panel,bases.map(func(r):return r.name+" "+str(r.end)),draft.runway,x+half+14.,104.,half,41.,
            func(i):_value("runway",i))
    _number("离地高度  /  m","testHeight",x,164.,half,4.,12000.,.01)
    _number("真空速  /  m/s","testSpeed",x+half+14.,164.,half,25.,470.,.01)
    _number("下沉速度  /  m/s","testSink",x,246.,half,0.,180.,.01)
    _number("内油  /  %","testFuel",x+half+14.,246.,half,0.,100.,.1)
    _number("坡度  /  °","testBank",x,328.,half,-180.,180.,.01)
    _number("俯仰  /  °","testPitch",x+half+14.,328.,half,-85.,85.,.01)
    var y:=416.
    if draft.testPair:
        _number("水平间隔  /  m","testOffset",x,y,half,-10.,10.,.05)
        _number("高度差  /  m","testVertical",x+half+14.,y,half,-4.,4.,.05)
        y+=82.
    elif draft.sandbox==1:
        C.label(panel,"起落架",x,y,half,22.,15,C.MUTED)
        C.field(panel,["收起","放下"],int(draft.testGear),x,y+26.,half,41.,func(i):_value("testGear",i==1))
        C.label(panel,"发动机",x+half+14.,y,half,22.,15,C.MUTED)
        C.field(panel,["运转","关闭"],int(draft.testCold),x+half+14.,y+26.,half,41.,func(i):_value("testCold",i==1))
        y+=82.
    else:
        C.label(panel,"来向",x,y,half,22.,15,C.MUTED)
        C.field(panel,DIRECTIONS,draft.testDirection,x,y+26.,half,39.,func(i):_value("testDirection",i))
        _number("相对速度  /  m/s","testRelative",x+half+14.,y,half,5.,900.,1.)
        _number("水平偏移  /  m","testOffset",x,y+80.,half,-10.,10.,.05)
        _number("垂直偏移  /  m","testVertical",x+half+14.,y+80.,half,-4.,4.,.05)
        y+=162.
    C.label(panel,"初始播放速度",x,y,w,22.,15,C.MUTED)
    C.field(panel,["1/8 ×","1/4 ×","1/2 ×","1 ×"],[.125,.25,.5,1.].find(draft.trialSpeed),
        x,y+26.,w,41.,func(i):_value("trialSpeed",[.125,.25,.5,1.][i]))
    C.button(panel,"开始试验",left,size.y-68.,layout_width,68.,_start,"primary","arrow--right",21).name="LaunchTrial"
    if day:C._light(panel)
    _refresh()

func _refresh()->void:
    var profile:Dictionary=shapes[draft.aircraft]
    if studio.subject!=draft.aircraft:
        var cfg={"aircraft":draft.aircraft,"loadout":draft.loadout,"fuel":draft.testFuel*.01}
        if draft.has("stations"):cfg["stations"]=draft.stations
        if not studio.inspect(runtime,cfg,draft.aircraft,0,profile,"plan"):
            push_error("Failed to prepare trial aircraft")
            return
    var size_m:=maxf(float(profile.length_m),float(profile.span_m))
    studio.rig.position=Vector3.ZERO
    studio.rig.basis=RIG.orientation([draft.testBank,draft.testPitch,0.]) if draft.sandbox==1 else Basis.IDENTITY
    var y_scale:=maxf(size_m*(1.07 if draft.sandbox==1 else .82),profile.length_m*preview.size.y/preview.size.x*1.36)
    if draft.sandbox==1:
        studio.camera.look_at_from_position(Vector3(60.,6.,12.),Vector3.ZERO,Vector3.UP)
    else:studio.camera.look_at_from_position(Vector3(0.,60.,0.),Vector3.ZERO,Vector3(-1.,0.,0.))
    studio.camera.set_orthogonal(y_scale,.03,185.)
    studio.repaint()
    preview.queue_redraw()
    preview.get_meta("overlay").queue_redraw()
    var valid:bool=draft.testSink<=draft.testSpeed*.97
    panel.get_node("LaunchTrial").disabled=not valid
    summary.text=("%s   /   %s    ·    %d Hz    ·    %.0f km/h    ·    %.1f%% 内油"%[
        draft.aircraft,GROUPS[group_index][0] if draft.sandbox==1 else KIND[int(draft.sandbox)-1],draft.physicsHz,draft.testSpeed*3.6,draft.testFuel]) if valid else "下沉速度过大，请降低至真空速的 97% 以内。"

func conditions()->Dictionary:
    var params:=draft.duplicate(true)
    params.fuel=params.testFuel*.01
    params.scenario=0
    params.players=1
    params.assistLevel=0
    params.assist=false
    params.wearMode=0
    params.reliability=0
    params.weather=draft.weather
    params.weatherSeed=20
    params.seed=20
    for key in ["temperature","wind_east","wind_north","pressure_msl","pressure","testFuel","trialPreset"]:params.erase(key)
    return params

func _start()->void:
    run_trial.emit(conditions())

func _plot()->void:
    var w:=preview.size.x
    var h:=preview.size.y
    preview.draw_rect(Rect2(0.,0.,w,h),Color("121e2a"))
    var centre:=Vector2(.5*w,.5*h)
    var profile:Dictionary=shapes[draft.aircraft]
    var length:=float(profile.length_m)
    var scale:=h/maxf(maxf(length,profile.span_m)*(1.07 if draft.sandbox==1 else .82),length*h/w*1.36)
    var unit:=maxf(8.,scale)
    for j in range(-int(w/unit),int(w/unit)+1):
        var a:=centre.x+j*unit
        if a>0. and a<w:preview.draw_line(Vector2(a,0),Vector2(a,h),Color("213042"))
    for j in range(-int(h/unit),int(h/unit)+1):
        var a:=centre.y+j*unit
        if a>0. and a<h:preview.draw_line(Vector2(0,a),Vector2(w,a),Color("213042"))
    if draft.sandbox==1:
        var angle:=asin(clampf(draft.testSink/draft.testSpeed,0.,1.))
        var slope:=Vector2(cos(angle),sin(angle))
        preview.draw_line(centre,centre+slope*minf(w*.42,h*.45/maxf(.01,slope.y)),Color("ffad72"),2.,true)
        preview.draw_line(Vector2(0,h-16),Vector2(w,h-16),C.MUTED,2.)
    preview.draw_string(C.font(2),Vector2(15,23),"初始姿态示意" if draft.sandbox==1 else "俯视    /    垂直偏移  %+.2f m"%draft.testVertical,HORIZONTAL_ALIGNMENT_LEFT,-1,14,C.PALE)


func _overlay(target:Control)->void:
    if draft.sandbox==1:return
    var scale:=target.size.y/studio.camera.size
    var path:Vector2=[Vector2.DOWN,Vector2.UP,Vector2.LEFT,Vector2.RIGHT][draft.testDirection]
    var mark:Vector2=target.size*.5+(Vector2.LEFT if draft.testDirection<2 else Vector2.DOWN)*draft.testOffset*scale
    var color:=Color("ffb784")
    if not Rect2(Vector2.ZERO,target.size).has_point(mark):
        target.draw_string(C.font(0),Vector2(15.,53.),"偏移超出当前图幅",HORIZONTAL_ALIGNMENT_LEFT,-1,16,color)
        return
    var length:=minf(110.,target.size.y*.26)
    target.draw_line(mark-path*length,mark-path*12.,color,2.,true)
    target.draw_circle(mark,10.,color,false,2.,true)
    target.draw_circle(mark,2.5,color)
    for sign_ in [-1.,1.]:
        target.draw_line(mark-path*12.,mark-path*22.+path.orthogonal()*sign_*6.,color,2.,true)
