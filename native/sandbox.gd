# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Local trial editor. It changes initial conditions only. Slots, structures
## and contacts are the same ones the free flight session uses.
const C=preload("res://carbon.gd")
const KIND:=["飞行与着地","机炮弹丸","高爆冲击","环状破片","未起爆接触"]
const RATES:=[30,60,120,180,240,360]
const DIRECTIONS:=["从左侧","从右侧","从前方","从后方"]
const PRESETS:=[
    ["擦地滑行",1,9.,119.,6.,-3.,-2.,0.,0.,0,130.],
    ["大坡度触地",1,26.,142.,23.,46.,-13.,0.,0.,0,130.],
    ["机鼻撞地",1,42.,178.,68.,0.,-25.,0.,0.,0,130.],
    ["局部贯穿",2,1250.,179.,0.,0.,1.,.1,0.,0,715.],
    ["近距冲击",3,1250.,179.,0.,0.,1.,-.5,.3,0,265.],
    ["环状破片",4,1250.,179.,0.,0.,1.,.2,.45,2,245.],
    ["未爆接触",5,1150.,160.,0.,0.,0.,0.,0.,0,60.]]
const FIELDS:=["sandbox","testHeight","testSpeed","testSink","testBank","testPitch",
    "testOffset","testVertical","testDirection","testRelative"]
signal run_trial(config:Dictionary)
signal back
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
    aircraft=options
    bases=runways
    shapes=profiles
    day=light
    if not draft.has("sandbox"):_apply(1)
    else:_build()

func _apply(i:int)->void:
    for k in FIELDS.size():draft[FIELDS[k]]=PRESETS[i][k+1]
    draft["trialPreset"]=i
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
    C.button(panel,"任务库",26.,18.,114.,39.,back.emit,"ghost","arrow--left",16)
    C.label(panel,"损伤沙盒",34.,72.,310.,50.,33,C.INK,1)
    C.label(panel,"同一架飞机，改变一个初始条件，再比较记录。",35.,126.,left-70.,28.,16,C.MUTED)
    var width:=(left-78.)/4.
    for i in PRESETS.size():
        var b:=C.button(panel,PRESETS[i][0],34.+(i%4)*(width+4.),175.+(i/4)*48.,width,44.,
            _apply.bind(i),"selected" if i==draft.trialPreset else "default",
            "plane" if i<3 else "center--circle",16)
        b.name="trial_"+str(i)
    C.button(panel,"恢复本组",34.+3*(width+4.),223.,width,44.,func():_apply(draft.trialPreset),"ghost","renew",16)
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
    C.label(panel,"起飞后按 Esc 可重试或查看回放。示意图只表示初值，结果由仿真计算。",35.,size.y-66.,left-72.,35.,15,C.MUTED)
    var x:=left+28.
    var w:=layout_width-56.
    var half:=(w-14.)*.5
    C.label(panel,"试验条件",x,17.,w,46.,25,C.INK,1)
    C.label(panel,"机型",x,77.,half,22.,15,C.MUTED)
    C.label(panel,"初始位置",x+half+14.,77.,half,22.,15,C.MUTED)
    C.field(panel,aircraft,aircraft.find(draft.aircraft),x,104.,half,41.,func(i):
        draft.erase("stations")
        _value("aircraft",aircraft[i]))
    C.field(panel,bases.map(func(r):return r.name+" "+str(r.end)),draft.runway,x+half+14.,104.,half,41.,
        func(i):_value("runway",i))
    _number("离地高度  /  m","testHeight",x,164.,half,4.,12000.,1.)
    _number("真空速  /  m/s","testSpeed",x+half+14.,164.,half,25.,470.,1.)
    _number("下沉速度  /  m/s","testSink",x,246.,half,0.,180.,.5)
    _number("内油  /  %","testFuel",x+half+14.,246.,half,0.,100.,.1)
    _number("坡度  /  °","testBank",x,328.,half,-180.,180.,1.)
    _number("俯仰  /  °","testPitch",x+half+14.,328.,half,-85.,85.,1.)
    var y:=416.
    if draft.sandbox!=1:
        C.label(panel,"来向",x,y,half,22.,15,C.MUTED)
        C.field(panel,DIRECTIONS,draft.testDirection,x,y+26.,half,39.,func(i):_value("testDirection",i))
        _number("相对速度  /  m/s","testRelative",x+half+14.,y,half,5.,900.,1.)
        _number("水平偏移  /  m","testOffset",x,y+80.,half,-10.,10.,.05)
        _number("垂直偏移  /  m","testVertical",x+half+14.,y+80.,half,-4.,4.,.05)
        y+=162.
    C.label(panel,"模拟频率",x,y,half,22.,15,C.MUTED)
    C.label(panel,"初始播放速度",x+half+14.,y,half,22.,15,C.MUTED)
    C.field(panel,RATES.map(func(h):return "%d Hz"%h),RATES.find(draft.physicsHz),x,y+26.,half,41.,
        func(i):_value("physicsHz",RATES[i]))
    C.field(panel,["1/8 ×","1/4 ×","1/2 ×","1 ×"],[.125,.25,.5,1.].find(draft.trialSpeed),
        x+half+14.,y+26.,half,41.,func(i):_value("trialSpeed",[.125,.25,.5,1.][i]))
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
    var y_scale:=maxf(size_m*.82,profile.length_m*preview.size.y/preview.size.x*1.36)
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
        draft.aircraft,KIND[int(draft.sandbox)-1],draft.physicsHz,draft.testSpeed*3.6,draft.testFuel]) if valid else "下沉速度过大，请降低至真空速的 97% 以内。"

func _start()->void:
    var params:=draft.duplicate(true)
    params.fuel=params.testFuel*.01
    params.scenario=0
    params.players=1
    params.assistLevel=0
    params.assist=false
    params.wearMode=0
    params.reliability=0
    params.weather=0
    params.seed=20
    for key in ["temperature","wind_east","wind_north","pressure_msl","pressure","testFuel","trialPreset"]:params.erase(key)
    run_trial.emit(params)

func _plot()->void:
    var w:=preview.size.x
    var h:=preview.size.y
    preview.draw_rect(Rect2(0.,0.,w,h),Color("121e2a"))
    var centre:=Vector2(.5*w,.5*h)
    var profile:Dictionary=shapes[draft.aircraft]
    var length:=float(profile.length_m)
    var scale:=h/maxf(maxf(length,profile.span_m)*.82,length*h/w*1.36)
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
