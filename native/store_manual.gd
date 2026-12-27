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
    2:["美国","红外","1976 年开始交付。L 型增加全向红外探测能力。可与早期型对照光学窗口和前翼轮廓。","USAF   /   AIM-9 Sidewinder"],
    3:["美国","红外","1983 年开始交付。M 型改进了背景识别，采用低烟动力段。展台以循环制冷模拟散热。","USAF   /   AIM-9   ·   DCS F-15C 手册"],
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
const LAB=preload("res://detector_lab.gd")
const GRAPH=preload("res://bench_graph.gd")
var lab:LAB
var animated:=true
var elapsed:=0.
var model_view:TextureRect
var plate:GRAPH
var span:=0.
var readings:Dictionary={}
var power:Button
var illumination:Button
var refrigeration:Button
var pause:Button
var intensity:HSlider

func setup(index:int,right:float)->void:
    name="StoreManual"
    choice=index
    var code:int=TYPES[choice]
    var note:Array=NOTES[code]
    lab=LAB.new(code)
    span=size.x-right
    var chart_h:=clampf(size.y*.285,166.,264.) if lab.enabled else 0.
    var base:=size.y-chart_h-15.
    C.divider(self,0.,0.,span,size.y,Color("0a121c"))
    for i in 16:C.divider(self,span*(i+.5)/16.,0.,1.,size.y,Color("9bc3e80b"))
    for i in 12:C.divider(self,0.,size.y*(i+.5)/12.,span,1.,Color("9bc3e80b"))
    C.label(self,"飞行手册    /    挂载    /    %02d"%[choice+1],35.,20.,span-70.,36.,16,C.PALE,2)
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
    C.place(self,model_view,0.,145.,span,base-253.)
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
    var legend:=C.label(self,"前端  探测    紫  控制    黄  储能    灰  动力" if code not in [8,9] else "训练载荷    /    支撑结构",35.,base-113.,span-70.,34.,15,C.PALE)
    legend.visible=false
    toggle.pressed.connect(func():
        legend.visible=not legend.visible
        toggle.text="外观" if legend.visible else "内构"
        RIG.show_core(specimen,legend.visible)
        if lab.enabled:_read()
        stage.render_target_update_mode=SubViewport.UPDATE_ONCE)
    _position()
    C.label(self,"拖动旋转     滚轮缩放     双击复位",35.,base-76.,span-63.,30.,15,C.MUTED)
    C.label(self,note[3],35.,base-44.,span-63.,27.,14,C.PALE,2)
    C.divider(self,span,0.,right,size.y,C.BASE)
    var x:=span+30.
    var w:=right-60.
    C.label(self,"挂载图鉴",x,14.,w,49.,29,C.INK,1)
    var choices:=[]
    for id in TYPES:choices.append(NAMES.STORES[id])
    C.field(self,choices,index,x,73.,w,45.,changed.emit)
    var text_:=C.label(self,note[2],x,126.,w,87.,16,C.INK)
    text_.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    C.divider(self,x,221.,w)
    if lab.enabled:
        plate=GRAPH.new()
        plate.lab=lab
        C.place(self,plate,22.,base,span-44.,chart_h)
        var compact:=size.y<750.
        var line:=30. if compact else 36.
        C.label(self,"照射与接收" if lab.radar() else "红外探测演示",x,227.,w-92.,44.,21,C.INK,1)
        pause=C.button(self,"暂停",x+w-87.,232.,87.,35.,_pause,"secondary","",15)
        var y:=279.
        for k in ["元件","调制","冷却","温度","电源"]:
            C.divider(self,x,y,w)
            C.label(self,k,x,y,w*.22,line,15,C.MUTED)
            var value:=C.label(self,"",x+w*.22,y,w*.78,line,15,C.INK)
            value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            readings[k]=value
            y+=line
        C.divider(self,x,y,w)
        C.label(self,"照射强度" if lab.radar() else "光源亮度",x,y+5.,w*.34,38.,15,C.MUTED)
        intensity=HSlider.new()
        intensity.min_value=0.
        intensity.max_value=1.
        intensity.step=.01
        intensity.value=lab.source
        intensity.value_changed.connect(func(v):lab.source=v)
        C.place(self,intensity,x+w*.34,y+9.,w*.66,29.)
        y+=50.
        for i in 3:
            var temp:float=[-8.,22.,42.][i]
            C.button(self,["低温","常温","高温"][i],x+i*(w+4.)/3.,y,(w-8.)/3.,36.,_ambient.bind(temp),"default","",15)
        y+=41.
        var bw:=(w-8.)/3.
        power=C.button(self,"断电",x,y,bw,37.,_power,"secondary","",15)
        illumination=C.button(self,"遮挡",x+bw+4.,y,bw,37.,_cover,"secondary","",15)
        refrigeration=C.button(self,"停冷",x+2.*(bw+4.),y,bw,37.,_cool,"secondary","",15)
        refrigeration.disabled=lab.cooling==0
        y+=44.
        var caveat:=C.label(self,"示意盘、色彩、冷却与响应为展台拟合。",x,y,w,42.,14,C.MUTED)
        caveat.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
        C.button(self,"复位",x+w-89.,size.y-69.,89.,46.,_reset,"default","",16)
        _read()
    else:
        C.label(self,"训练挂载",x,236.,w,45.,21,C.INK,1)
        var table:=[["类别",note[1]],["探测器","无"],["调制盘","无"],["冷却","不适用"],
            ["安装状态","挂点连接" if code==8 else "无动力"],["检查方式","切换内构查看支撑"]]
        for j in table.size():
            var y:=301.+j*42.
            C.divider(self,x,y,w)
            C.label(self,table[j][0],x,y,w*.42,41.,16,C.MUTED)
            C.label(self,table[j][1],x+w*.42,y,w*.58,41.,16,C.INK).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    C.button(self,"快速入门",x,size.y-69.,w-100. if lab.enabled else w,46.,back.emit,"secondary","arrow--left",17)

func _reset()->void:
    lab=LAB.new(TYPES[choice])
    plate.lab=lab
    intensity.value=lab.source
    animated=true
    _read()

func _pause()->void:
    animated=not animated
    _read()

func _ambient(value:float)->void:
    lab.ambient=value
    _read()

func _cover()->void:
    lab.illuminated=not lab.illuminated
    _read()

func _power()->void:
    lab.power=not lab.power
    _read()

func _cool()->void:
    lab.cooler=not lab.cooler
    _read()

func _read()->void:
    pause.text="暂停" if animated else "继续"
    power.text="断电" if lab.power else "接通"
    illumination.text="遮挡" if lab.illuminated else "移开"
    refrigeration.text="被动" if not lab.cooling else "停冷" if lab.cooler else "制冷"
    readings["元件"].text=LAB.MODELS[lab.code][0]
    readings["调制"].text=LAB.PATTERNS[lab.pattern]
    var cooling:String=LAB.COOLING[lab.cooling]
    if lab.cooling==1:cooling+="  %.0f %%"%(100.*lab.cold_store/440.)
    if lab.cooling>0 and not (lab.running() and lab.cooler):cooling+="   已停"
    readings["冷却"].text=cooling
    readings["温度"].text="环境 %.0f °C    元件 %.1f °C"%[lab.ambient,lab.element]
    readings["电源"].text="%.1f %%    %.2f W"%[lab.energy*100./240.,lab.power_draw]
    var core:=specimen.get_node_or_null("FunctionalGroups")
    if core!=null and core.visible:
        core.display(lab)
        stage.render_target_update_mode=SubViewport.UPDATE_ONCE
    plate.queue_redraw()

func _process(delta:float)->void:
    if not animated or not is_instance_valid(plate):return
    lab.advance(delta)
    elapsed+=delta
    if elapsed<1./30.:return
    elapsed=fmod(elapsed,1./30.)
    _read()

func _position()->void:
    specimen.basis=Basis(Vector3.FORWARD,tilt)*Basis(Vector3.UP,yaw)
    var extent:Array=specimen.get_meta("extent",[])
    var length_:float=extent[1][2]-extent[0][2] if extent.size()==2 else 3.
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
