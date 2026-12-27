# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Interactive museum display. Photometry and wheel motion are illustrative,
## with no real guidance constants, control output or engineering drawings.
const C=preload("res://carbon.gd")
const RIG=preload("res://rig.gd")
const NAMES=preload("res://designations.gd")
const TYPES:=[10,11,12,13,14,2,3,4,5,6,7,15,8,9]
const NOTES:={
    15:["苏联","红外","R-27 系列的红外型。对照 R-27R，头部改为光学窗口。模拟器中可在米格的内侧挂点选用，质量及热响应采用拟合值。","DCS MiG-29 系列公开介绍，批次适配待核"],
    10:["美国","早期红外","F-5A 的翼尖挂载。早期响尾蛇使用非制冷硫化铅探测器与旋转调制盘。","NASA 试验机三视图   /   NTRS 19750004862"],
    11:["苏联","早期红外","K-13 系列的红外型。博物馆记录将该系列的起源与 1958 年台海一次未爆事件联系起来。","Smithsonian   /   NASM A19930363000"],
    12:["中国","早期红外","霹雳-2 在引进的 K-13 基础上研制。保留独立型号与外形，各批次的可靠性缺乏可比统计。","北京航空航天博物馆   /   霹雳-2 展品说明"],
    13:["中国","红外","霹雳-5E 轻型全向近距格斗弹，常见于歼-7G 外侧挂架。外形细长，采用前舵与后滚转副翼。","公开航展与尺寸资料   /   PL-5E"],
    14:["中国","红外","霹雳-8 大离轴角红外格斗弹，由怪蛇-3 发展而来，配头盔瞄准具使用于歼-7G 内侧挂架。","公开航展与尺寸资料   /   PL-8"],
    2:["美国","红外","后续响尾蛇系列。可与早期型对照前翼轮廓、光学窗口和尾翼组件。","项目机队资料   /   AIM-9L"],
    3:["美国","红外","1983 年开始交付。M 型改进了背景识别，采用低烟动力段。","USAF   /   AIM-9   ·   DCS F-15C 手册"],
    4:["苏联","红外","展品采用短弹体和小翼面布置。旋转模型可观察翼面间的位置关系。","项目机队资料   /   R-60M"],
    5:["苏联","红外","展品展示头部窗口、舵面与尾部构件。手册与机翼下挂载共用模型。","项目机队资料   /   R-73"],
    6:["美国","半主动雷达","后续雷达型展品。对照红外型号观察整流罩和翼面布局。","项目机队资料   /   AIM-7M"],
    8:["训练器材","吊舱","训练吊舱与挂点刚性连接，可旋转查看外壳、端口和支架。","项目机队资料   /   训练吊舱"],
    9:["训练器材","练习弹","无动力训练模型。离架后保留原有速度，继续受重力作用。","项目机队资料   /   练习弹"],
    7:["苏联","半主动雷达","展品展示雷达整流罩和特征明显的中央翼面。","项目机队资料   /   R-27R"]}
signal back
signal changed(index:int)
var choice:=0
var stage:SubViewport
var camera:Camera3D
var specimen:Node3D
var drag:=false
var start:=Vector2.ZERO
var yaw:=1.26
var tilt:=.32
var scale_view:=1.
var disc_phase:=0.
var animated:=true
var elapsed:=0.
var model_view:TextureRect
var plate:Control
var span:=0.
var demo:=true
var readings:Array[Label]=[]
var ambient:=22.
var housing:=22.
var power_on:=true
var energy:=1.
var contrast:=.65
var response:=0.

func setup(index:int,right:float)->void:
    choice=index
    var code:int=TYPES[choice]
    var note:Array=NOTES[code]
    span=size.x-right
    C.divider(self,0.,0.,span,size.y,Color("0a121c"))
    for i in 16:C.divider(self,span*(i+.5)/16.,0.,1.,size.y,Color("9bc3e80b"))
    for i in 12:C.divider(self,0.,size.y*(i+.5)/12.,span,1.,Color("9bc3e80b"))
    C.label(self,"飞行手册    /    导弹    /    %02d"%[choice+1],35.,20.,span-70.,36.,16,C.PALE,2)
    C.label(self,NAMES.STORES[code],31.,54.,span-70.,82.,60,C.INK,1)
    C.label(self,note[0]+"     ·     "+note[1],36.,136.,span-72.,34.,18,C.MUTED)
    stage=SubViewport.new()
    stage.own_world_3d=true
    stage.transparent_bg=true
    stage.msaa_3d=Viewport.MSAA_4X
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE
    add_child(stage)
    model_view=TextureRect.new()
    model_view.texture=stage.get_texture()
    model_view.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    model_view.mouse_filter=MOUSE_FILTER_STOP
    model_view.mouse_default_cursor_shape=CURSOR_DRAG
    C.place(self,model_view,0.,125.,span,size.y-235.)
    stage.size=Vector2i(model_view.size*minf(1.75,1900./span))
    model_view.gui_input.connect(_input_model)
    var studio:=WorldEnvironment.new()
    studio.environment=Environment.new()
    studio.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    studio.environment.ambient_light_color=Color("e0eaff")
    studio.environment.ambient_light_energy=.64
    stage.add_child(studio)
    for i in 2:
        var light:=DirectionalLight3D.new()
        light.rotation_degrees=Vector3(-40.,-24.,0.) if not i else Vector3(34.,162.,14.)
        light.light_color=Color("fff2dc") if not i else Color("96cbfd")
        light.light_energy=1.6 if not i else 1.13
        stage.add_child(light)
    camera=Camera3D.new()
    camera.current=true
    stage.add_child(camera)
    specimen=RIG.component(code)
    stage.add_child(specimen)
    var toggle:=C.button(self,"内构",span-138.,31.,104.,44.,Callable(),"dark","layers",16)
    var legend:=C.label(self,"青  探测    紫  控制    黄  储能    灰  动力" if code not in [8,9] else "训练载荷    /    支撑结构",35.,size.y-145.,span-70.,38.,16,C.PALE)
    legend.visible=false
    toggle.pressed.connect(func():
        legend.visible=not legend.visible
        toggle.text="外观" if legend.visible else "内构"
        RIG.show_core(specimen,legend.visible)
        stage.render_target_update_mode=SubViewport.UPDATE_ONCE)
    _position()
    C.label(self,"拖动旋转     滚轮缩放     双击复位",35.,size.y-96.,span-63.,34.,16,C.MUTED)
    C.label(self,note[3],35.,size.y-53.,span-63.,30.,14,C.PALE,2)
    C.divider(self,span,0.,right,size.y,C.BASE)
    var x:=span+30.
    var w:=right-60.
    C.label(self,"导弹图鉴",x,20.,w,51.,32,C.INK,1)
    var choices:=[]
    for id in TYPES:choices.append(NAMES.STORES[id])
    C.field(self,choices,index,x,83.,w,51.,changed.emit)
    var text_:=C.label(self,note[2],x,151.,w,91.,17,C.INK)
    text_.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    C.divider(self,x,254.,w)
    C.label(self,"红外探测原理" if code>=10 else "系统概览",x,267.,w-95.,43.,21,C.INK,1)
    demo=code>=10
    if demo:
        var btn:=C.button(self,"暂停",x+w-85.,268.,85.,38.,Callable(),"secondary","",15)
        btn.pressed.connect(func():animated=not animated;btn.text="暂停" if animated else "继续")
        plate=Control.new()
        C.place(self,plate,x,322.,w,124.)
        plate.draw.connect(_diagram)
    var y:=454. if demo else 337.
    var rows:=[["光学窗口","可见光外的热辐射" if note[1]!="半主动雷达" else "雷达整流罩"],
        ["探测方式","单元探测 · 调制示意" if demo else note[1]],
        ["电源","独立储能 · 可失电"],["动力段","工作、耗尽或失效"],["维护状态","由本次任务可靠性设置决定"]]
    if demo:
        rows=[["探测元件","硫化铅  PbS" if code==10 else "早期红外 · 材料待核"],
            ["冷却方式","非制冷 · 自然散热" if code==10 else "被动散热 · 演示假设"],
            ["壳体温度",""],["相对响应",""],["电源余量",""],["动力段","有限工作 · 可失效"]]
    if code in [2,3]:
        rows[0]=["探测材料","锑化铟  InSb  ·  系列资料"]
        rows[1]=["冷却方式","制冷型" if code==2 else "闭式制冷  ·  手册描述"]
        rows.insert(2,["首批交付","1976 年" if code==2 else "1983 年"])
        rows.insert(3,["识别特征","全向红外" if code==2 else "改进热背景识别"])
    elif code in [4,5]:
        rows[0]=["探测元件","红外探测器"]
        rows[1]=["工作方式","热对比信号 · 模拟器近似"]
    if code in [8,9]:
        rows=[["类别",note[1]],["安装位置","兼容内挂点"],["光学跟踪","无"],["飞行状态","随载机运动" if code==8 else "无动力"],["维护状态","随任务设置"]]
    var row_h:=36. if demo else 43.
    for item in rows:
        C.divider(self,x,y,w)
        C.label(self,item[0],x,y,w*.35,row_h,16,C.MUTED)
        var value:=C.label(self,item[1],x+w*.307,y,w*.693,row_h,16,C.INK)
        value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        readings.append(value)
        y+=row_h
    if demo:
        var controls:=[[0,"低温",-8.],[1,"常温",22.],[2,"高温",42.]]
        for item in controls:
            C.button(self,item[1],x+item[0]*w*.216,y+7.,w*.208,36.,func():ambient=item[2],"default","",15)
        var on:=C.button(self,"断电",x+w*.66,y+7.,w*.34,36.,Callable(),"secondary","",15)
        on.pressed.connect(func():
            power_on=not power_on
            if power_on and energy<=0.:energy=1.
            on.text="断电" if power_on else "接通")
        y+=43.
        _temperature(0.)
    var caveat:=C.label(self,"温度与响应为演示值，非实测性能。批次差异不代表历史故障率。" if demo else "内构按功能分色，位置和比例为示意。",x,y+5.,w,57.,14,C.MUTED)
    caveat.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    C.button(self,"快速入门",span,size.y-76.,right,76.,back.emit,"secondary","arrow--left",20)

func _diagram()->void:
    var origin:=Vector2(57.,60.)
    var r:=42.
    var width:=plate.size.x
    plate.draw_rect(Rect2(0.,0.,width,124.),Color("101b28"))
    plate.draw_circle(origin,r+1.,Color("7390aa"))
    plate.draw_circle(origin,r,Color("182e42"))
    for i in 6:
        var a:=disc_phase+i*TAU/6.
        plate.draw_arc(origin,26.,a,a+.46,16,Color("a2c1da"),21.,true)
    plate.draw_circle(origin+Vector2(18.,-14.),4.,Color("ffac54"))
    plate.draw_circle(origin,5.,Color("83c4ff"))
    plate.draw_line(Vector2(116.,14.),Vector2(116.,110.),C.RULE)
    plate.draw_string(C.font(),Vector2(131.,32.),"转盘遮光    /    相对亮度",HORIZONTAL_ALIGNMENT_LEFT,-1,15,C.MUTED)
    var line:=PackedVector2Array()
    for j in 91:
        var t:float=j/90.
        var level:=smoothstep(-.5,.5,cos(disc_phase*6.-(1.-t)*TAU*3.))
        line.append(Vector2(132.+(width-153.)*t,96.-level*57.*response))
    plate.draw_polyline(line,C.PALE,2.,true)
    plate.draw_circle(line[-1],3.,Color("ffac54"))

func _temperature(dt:float)->void:
    # Lumped heat balance for the gallery housing. Dimensionless signal
    # and drain are display values only, independent of any flight controls.
    var running:=power_on and energy>0.
    var heat:=1.6 if running else 0.
    housing+=(ambient+heat*4.-housing)*(1.-exp(-dt/4.))
    energy=clampf(energy-(.0025 if running else 0.)*dt,0.,1.)
    response=(contrast/(1.+.013*maxf(0.,housing-10.))) if running else 0.
    readings[2].text="%.1f °C    /    环境 %.0f °C"%[housing,ambient]
    readings[3].text="%.1f %%    ·    演示"%(100.*response)
    readings[4].text="%.1f %%    ·    %s"%[100.*energy,"供电" if running else "断开"]

func _process(delta:float)->void:
    if not demo or not animated or not is_instance_valid(plate):return
    elapsed+=delta
    if elapsed<1./30.:return
    _temperature(elapsed)
    if power_on and energy>0.:disc_phase=fposmod(disc_phase+.814*elapsed,TAU)
    elapsed=0.
    plate.queue_redraw()

func _position()->void:
    specimen.basis=Basis(Vector3.FORWARD,tilt)*Basis(Vector3.UP,yaw)
    var length_:float=[2.8,2.85,2.9,2.86,2.86,2.14,2.92,3.7,4.03,2.1,2.14][choice]
    camera.set_orthogonal(length_*1.25*model_view.size.y/model_view.size.x*scale_view,.01,70.)
    camera.look_at_from_position(Vector3(0,0,5.),Vector3.ZERO,Vector3.UP)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _input_model(e:InputEvent)->void:
    if e is InputEventMouseButton:
        if e.button_index==MOUSE_BUTTON_LEFT:drag=e.pressed
        if e.pressed and e.double_click:
            yaw=1.26;tilt=.32;scale_view=1.
        if e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            scale_view=clampf(scale_view*(.84 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.19),.17,2.)
    elif e is InputEventMouseMotion and drag:
        yaw+=e.relative.x*.009;tilt+=e.relative.y*.01
    elif e is InputEventScreenDrag:
        yaw+=e.relative.x*.009;tilt+=e.relative.y*.01
    else:return
    _position()
