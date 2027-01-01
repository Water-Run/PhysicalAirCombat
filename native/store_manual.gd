# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://wiki_model.gd"
## Interactive museum display. Photometry and wheel motion are illustrative,
## with no real guidance constants, control output or engineering drawings.
const NAMES=preload("res://designations.gd")
const STORES=preload("res://trial_stores.gd")
const CANDIDATES:=[10,11,12,13,14,2,3,4,5,6,7,15,16,8,9,26,29,30,31,35,36,32,33,34,17,18,19,20,21,22,23,24,25,27,28]
static var TYPES:Array=CANDIDATES.filter(func(code):return not preload("res://components/registry.gd").store(code).is_empty())
const NOTES:={
    32:["中国","地空导弹","红旗九号属于远程地面防空系统。公开照片中，发射筒按组装在轮式底盘上。","中国军网 · 红旗九号实拍"],
    36:["英国","训练展示件","英国电气闪电 F.6 的两侧机身支架位于座舱后下方。展品采用 Red Top 外形，计入飞机质量和阻力，仅用于挂载展示。","闪电 F.6 机队图鉴和外观资料"],
    35:["法国","雷达训练挂载","幻影 2000-5 的 MICA 训练展品，用蓝色标带和细长边条标识。机腹前后两对安装座随各自的机身段运动。","空军 M2000-5 机型介绍与本项目挂载表"],
    33:["美国","地空导弹","爱国者系统的早期任务是防空。PAC-2 沿用了修长的弹体，尾段有四片三角形翼面。","美国导弹防御局 · PAC-2 影像资料"],
    34:["俄罗斯","地空导弹","48N6E 是 S-300PMU-1 系统使用的一种弹。系统名称还包括地面雷达、指挥和发射车辆。","S-300PMU-1 公开型号介绍"],
    28:["F-CK-1A","副油箱","经国号的两个翼下内侧挂点各可带一只 275 美制加仑级副油箱。俯视时能看到挂架与机翼的位置，侧视时可比较主轮舱和箱体的高度。","Taiwan Air Power · IDF 翼下油箱近照"],
    29:["经国号","红外训练挂载","模拟器中的 TC-1 可选在外翼或翼尖挂位。试着在两处装上同一型号，对比载荷到翼根的距离。","空军 IDF 机型资料与公开翼下照片"],
    30:["经国号","雷达训练挂载","TC-2 在本型机腹沿中线前后串列。前后座分别计入俯仰惯量，使用模拟器已有的雷达训练类别。","Air International · 1996 年 6 月经国号示意图"],
    31:["经国号","红外训练挂载","AIM-9P4 采用本项目的近距训练模型。用同一视角观察它与 TC-1 的前后翼面。","空军 IDF 机型资料与公开展品照片"],
    27:["J-8I","副油箱","在这架机头进气的全天候型上，油箱安装在机身中线，位于两侧主轮舱之间。手册按 800 L 估算，容量和空箱质量均为模拟拟合。","1985 年 Air Force Magazine 4 月号，早期歼-8 概述与 72063 号机侧照"],
    24:["J-10A","副油箱","机腹 800 L 副油箱独立于左右机翼的挂点。装到机腹后检查机体中线和两侧挂载的相对位置。","项目机队挂点与外置燃油表"],
    25:["J-10A","副油箱","翼下油箱在模拟器中采用 1600 L 的拟合值。不同资料对容量的记述有差异，展品数据只对应当前模拟器配置。","项目机队挂点与外置燃油表"],
    26:["中国","雷达训练挂载","用于歼-10A 的模拟雷达训练挂载。展品可与 PL-8 做外形对照，内部功能区和演示读数采用模拟器的通用模型。","项目机队挂点表与歼-10A 外观资料"],
    16:["美国","雷达训练挂载","编码 16 标为 AIM-120A 参照构型：主图为 AIM-120A 馆藏照，A 与 B 外形布局相同，属未截尖大翼路线而非 AIM-120C 截尖翼。3D 模型实为与 PL-12、TC-2 共用的训练展品骨架拟合，158 kg 为拟合质量，战斗部质量待核，飞行与导引共用抽象雷达弹模型。","Designation-Systems AIM-120 分型表 · AIM-120A 馆藏参照照"],
    17:["F-15C","副油箱","610 美制加仑级副油箱。在中线和左右翼下可用的位置分别选择，观察重量和左右分配。","项目机队挂点与外置燃油表"],
    18:["MiG-29A","副油箱","1500 L 机身中线油箱，安装位置在两台发动机舱之间，翼下导轨保持独立。","项目机队挂点与外置燃油表"],
    19:["F-20","副油箱","275 美制加仑级副油箱。可在中心线或翼下兼容站位试装，外油滑块同时调整已装油箱的初始充填比例。","项目机队挂点与外置燃油表"],
    20:["F-5A","副油箱","150 美制加仑级副油箱。中线和翼下各有相应的连接位置。选择机型可查看本项目的装配表。","项目机队挂点与外置燃油表"],
    21:["J-7G","副油箱","720 L 中线油箱。它位于机腹，和机翼下的 480 L 油箱分开登记。","项目机队挂点与外置燃油表"],
    22:["J-7G","副油箱","480 L 翼下油箱。左右可用位置与其他外挂共用挂点，可对照两侧加挂后的质量分布。","项目机队挂点与外置燃油表"],
    23:["J-12","副油箱","400 L 翼下油箱。手册标明模拟器采用的容量和安装位置，原型机批次与服役构型须分开理解。","项目机队挂点与外置燃油表"],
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
const STORIES=preload("res://equipment_stories.gd")
var choice:=0
const LAB=preload("res://detector_lab.gd")
const GRAPH=preload("res://bench_graph.gd")
var lab:LAB
var animated:=true
var elapsed:=0.
var plate:GRAPH
var readings:Dictionary={}
var power:Button
var illumination:Button
var refrigeration:Button
var pause:Button
var intensity:HSlider
var empty_mass:=0.
var fuel_capacity:=0.
var fuel_fraction:=.5
var tank_slider:HSlider
var tank_caption:Label
var tank_kg:Label
var tank_total:Label

func setup(index:int,weights:Array,back:bool,aircraft:Dictionary={},dry:Array=[],capacity:Array=[],
        trial_store:Dictionary={})->void:
    name="StoreManual"
    choice=index
    var code:int=TYPES[choice]
    photo_subject="store-"+str(code)
    var note:Array=NOTES[code]
    lab=LAB.new(code)
    var tank:=code in NAMES.TANK_TYPES
    var source:String=NAMES.title(note[0]) if tank else note[0]
    open_view(NAMES.store_title(code),"挂载图鉴    /    "+note[1],source+"    ·    "+note[1],back,303. if lab.enabled else 218.)
    bind_model(RIG.component(code),[["外观","color-palette"],["内构","layers"]],Vector2(-1.285,.133))
    var values:=[["cube","类别",note[1]],["activity","模拟质量","%.1f kg"%weights[code] if code<weights.size() else "—"],
        ["expand-all","模型全长","%.2f m"%(frame_half.z*2.)]]
    if tank:
        if code<dry.size() and code<capacity.size() and capacity[code]>0.:
            empty_mass=dry[code]
            fuel_capacity=capacity[code]
            values[1][2]="%.1f kg"%(empty_mass+fuel_capacity)
        values[1][1]="满油质量"
        values.append_array([["layers","空箱质量","%.1f kg"%dry[code] if code<dry.size() else "暂无数据"],
            ["opacity","可用外油","%.1f kg"%capacity[code] if code<capacity.size() else "暂无数据"],
            ["link","供油原理","燃油、油箱与供油","wiki/fuel"]])
    elif code==36:
        values.append_array([["layers",BOOK.words("安装位置","安裝位置","Mounting"),BOOK.words("前机身两侧","前機身兩側","Forward fuselage")],
            ["plane",BOOK.words("装机参考","裝機參考","Installed on"),NAMES.title("Lightning-F6"),"air/Lightning-F6"],
            ["activity",BOOK.words("模拟用途","模擬用途","In simulation"),BOOK.words("训练展示","訓練展示","Inert display")]])
    elif lab.enabled:
        values.append_array([["connection-signal","探测演示",LAB.MODELS[code][0]],["settings--adjust","信号示意",LAB.PATTERNS[lab.pattern]],
            ["windy","散热演示",LAB.COOLING[lab.cooling]]])
    else:
        values.append_array([["layers","安装","挂点连接" if code==8 else "无动力"],["connection-signal","探测器","无"],["power","冷却","不适用"]])
    var detail:="标称容积与模拟燃油质量的单位不同。空箱质量只含副油箱结构，满油质量还包含外油。" if tank else "质量来自挂载配置，全长取自展品模型。内部功能分区和信号响应仅用于讲解。"
    if code==36:
        detail=BOOK.words("展示件参与质量与阻力计算，不能发射。","展示件參與質量與阻力計算，不能發射。",
            "The display store adds mass and drag. It cannot be launched.")
    elif not trial_store.is_empty() and trial_store.id==code:
        var kind:String=trial_store.kind
        var status:="已核实" if trial_store.massVerified else "模拟拟合" if trial_store.massKg>0. else "未核实"
        values.append_array([["layers","战斗部类别",STORES.LABELS[kind]],
            ["activity","战斗部总质量",STORES.mass(trial_store)],["settings--adjust","质量依据",status]])
        detail="战斗部结构　%s。战斗部总质量包含壳体等构件，不等于装药量。整件挂载的质量已包含战斗部，损伤响应是模拟估算。"%trial_store.family
        if kind=="unknown":detail+="类别尚未核实，试验中只可选择未爆接触。"
        detail+="\n"+STORES.source_note(trial_store)
    if code==16:
        values.append_array([["layers","参照公开弹长","3.66 m"],["windy","参照翼展/尾展","0.533 / 0.635 m"],["cube","参照公开质量","约 157 kg"]])
        detail=BOOK.words("编码 16 按 AIM-120A 作外形参照标识（A 与 B 弹体外形相同，主图为 AIM-120A 馆藏照），编码不变以兼容旧存档与回放。当前模型实测全长见上表（3.49 m），弹径 0.18 m，45° 十字中弹翼对角跨距 0.564 m、尾翼对角跨距 0.533 m（公开 A 型分别为 0.533 m、0.635 m），并非批次测绘；158 kg 为通用训练质量类拟合（公开 A/B 约 157 kg），战斗部质量待核。发射后与 AIM-7、R-27、PL-12 等共用抽象雷达弹参数并依赖本机雷达锁定，并非 AIM-120A 实物主动雷达制导或动力模型。\n","編碼 16 按 AIM-120A 作外形參照標識（A 與 B 彈體外形相同，主圖為 AIM-120A 館藏照），編碼不變以相容舊存檔與回放。目前模型實測全長見上表（3.49 m），彈徑 0.18 m，45° 十字中彈翼對角跨距 0.564 m、尾翼對角跨距 0.533 m（公開 A 型分別為 0.533 m、0.635 m），並非批次測繪；158 kg 為通用訓練質量類擬合（公開 A/B 約 157 kg），戰鬥部質量待核。發射後與 AIM-7、R-27、PL-12 等共用抽象雷達彈參數並依賴本機雷達鎖定，並非 AIM-120A 實物主動雷達制導或動力模型。\n","Store code 16 is labelled with the AIM-120A external reference (A and B share the airframe layout; the main photo is an AIM-120A museum example), keeping code 16 unchanged for save and replay compatibility. Measured exhibit length is listed above (3.49 m), body diameter 0.18 m, 45-degree cruciform mid-wing tip-to-tip span 0.564 m and tail span 0.533 m (public AIM-120A figures: 0.533 m and 0.635 m); this is a fitted training exhibit, not a batch measurement. Mass uses the 158 kg common training class (public A/B figure about 157 kg), and warhead mass remains unverified. Flight and guidance use the shared abstract radar-weapon parameters requiring ownship radar lock, not the real AIM-120A active radar seeker or motor model.\n")+detail
    add_tab("参数","analytics",STORIES.intro(photo_subject,NAMES.locale,note[2]),values,detail)
    if lab.enabled:custom[add_tab("演示","activity","")]=_bench
    elif code in [32,33,34]:
        add_tab("展品说明","activity","仅用于弹药毁伤试验，不提供空中挂点。",[],STORIES.history(photo_subject,NAMES.locale)[1][1])
    elif tank and fuel_capacity>0.:custom[add_tab("充填","opacity","")]=_fill_panel
    # Inert displays and tanks have no detector. Demonstrate the geometry
    # of their installed model without inventing a seeker or a launch mode.
    if not lab.enabled:custom[add_tab("演示","activity","")]=_geometry_panel
    var fits:=[]
    for id in aircraft:
        fits.append(["plane","挂点    "+NAMES.station_list(aircraft[id]),NAMES.title(id),"air/"+id])
    add_tab("适用机型","plane","地面发射系统专用，试验页可选。机载挂点不适用。" if code in [32,33,34] else "本机队暂未登记该型号的可用挂点。" if fits.is_empty() else "可选挂点来自模拟器的装配表。点选机型可检查它的其他挂载。",fits,
        "编号与配置页一致。对称约束和预设组合以该机型的配置页为准。")
    var switcher:=[]
    for k in TYPES:
        if k!=code:switcher.append(["cube",NOTES[k][1],NAMES.store_title(k),"load/"+str(k)])
    add_tab("其他挂载","grid","选择另一件展品，对照外形、质量和内部功能分区。",switcher)
    finish(STORIES.history(photo_subject,NAMES.locale))

var demo_orbit:HSlider
var demo_angle:Label

func _position()->void:
    super._position()
    if is_instance_valid(demo_orbit) and demo_orbit.is_inside_tree():
        demo_orbit.set_value_no_signal(wrapf(rad_to_deg(yaw),-180.,180.))
        demo_angle.text="%.0f°"%demo_orbit.value

func _geometry_panel()->float:
    var w:=span-57.
    var step:=w/3.
    var measures:=[["纵向","縱向","Length",frame_half.z],["横向","橫向","Width",frame_half.x],
        ["垂向","垂向","Height",frame_half.y]]
    for i in measures.size():
        var row:Array=measures[i]
        var x:=20.+i*step
        C.label(panel,BOOK.words(row[0],row[1],row[2]),x,6.,step-10.,24.,14,C.MUTED)
        C.label(panel,"%.3f m"%(row[3]*2.),x,30.,step-9.,27.,17,C.INK,2)
        var bar:=C.divider(panel,x,61.,step-13.,4.,C.RULE)
        C.divider(bar,0.,0.,bar.size.x*row[3]/maxf(.001,frame_half[frame_half.max_axis_index()]),4.,C.PALE)
    var angle:=HSlider.new()
    angle.name="ExhibitOrbit"
    angle.min_value=-180.
    angle.max_value=180.
    angle.step=1.
    angle.value=wrapf(rad_to_deg(yaw),-180.,180.)
    angle.accessibility_name=BOOK.words("观察角度","觀察角度","View")
    C.place(panel,angle,20.,76.,w-84.,32.)
    demo_angle=C.label(panel,"%.0f°"%angle.value,20.+w-80.,76.,80.,32.,16,C.PALE,2)
    demo_angle.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    demo_orbit=angle
    angle.value_changed.connect(func(v:float):
        yaw=deg_to_rad(v)
        tilt=0.
        _presets(-1)
        _position())
    var caption:=BOOK.words("尺寸取自展品模型的外接框，包含伸出壳体的部件。拖动滑块，从正面转向侧面观察轮廓。",
        "尺寸取自展品模型的外接框，包含伸出殼體的部件。拖動滑桿，從正面轉向側面觀察輪廓。",
        "Dimensions enclose the complete model, including protrusions. Move the slider to compare the front and side profiles.")
    return _paragraph(caption,115.,true)+12.

func _set_view(which:int)->void:
    super._set_view(which)
    hint.text="前端为探测区，紫色为控制，黄色为储能，灰色为动力" if which==1 and lab.enabled else (
        "训练载荷    /    支撑结构" if which==1 else "拖动旋转    滚轮缩放    双击复位")
    if which==1 and TYPES[choice] in NAMES.TANK_TYPES:
        hint.text="湿舱  /  挡板  /  输油管"
        _update_section()
    if lab.enabled and which==1:
        var core:=specimen.get_node_or_null("FunctionalGroups")
        if core!=null:core.display(lab)

func _update_section()->void:
    var core:=specimen.get_node_or_null("FunctionalGroups")
    if core==null:return
    core.set_fuel_fraction(fuel_fraction,0.,0.)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _set_fill(percent:float)->void:
    fuel_fraction=clampf(percent*.01,0.,1.)
    tank_caption.text="%.0f %%"%(fuel_fraction*100.)
    tank_kg.text="%.1f kg"%(fuel_fraction*fuel_capacity)
    tank_total.text="%.1f kg"%(empty_mass+fuel_fraction*fuel_capacity)
    _update_section()

func _preset_fill(percent:float)->void:
    if mode!=1:_set_view(1)
    tank_slider.value=percent

func _fill_panel()->float:
    if mode!=1:_set_view(1)
    var w:=span-56.
    var button_w:=clampf(.12*w,72.,103.)
    C.label(panel,"外油充填",20.,10.,100.,38.,17,C.INK,1)
    tank_caption=C.label(panel,"",117.,10.,80.,38.,18,C.PALE,2)
    for i in 3:
        var x:=20.+w-(3-i)*(button_w+3.)
        C.button(panel,["空箱","半箱","满箱"][i],x,10.,button_w,36.,_preset_fill.bind(50.*i),"secondary","",15)
    tank_slider=HSlider.new()
    tank_slider.name="TankFill"
    tank_slider.tooltip_text="调整展台外油充填比例"
    tank_slider.max_value=100.
    tank_slider.step=1.
    tank_slider.value=fuel_fraction*100.
    tank_slider.value_changed.connect(_set_fill)
    C.place(panel,tank_slider,20.,47.,w,35.)
    C.divider(panel,20.,84.,w)
    var labels:Array[Label]=[]
    for i in 3:
        var x:=20.+w*i/3.
        C.label(panel,["空箱质量","外油质量","合计质量"][i],x,87.,w/3.-5.,27.,15,C.MUTED)
        labels.append(C.label(panel,"",x,111.,w/3.-5.,33.,19,C.PALE if i==2 else C.INK,2))
    labels[0].text="%.1f kg"%empty_mass
    tank_kg=labels[1]
    tank_total=labels[2]
    _set_fill(tank_slider.value)
    C.divider(panel,20.,150.,w)
    var y:=_paragraph("青色显示外油。液位按水平圆筒的等体积分数换算，未模拟燃油晃动。展台调整不改飞行计划。",159.,true)
    return _paragraph("飞行中查看内构时，绿色管路表示正在向机内输油，橙色标记提示油箱正在漏油。",y+3.,true)+12.

func _bench()->float:
    var stack:=span<765.
    var w:=span-57. if stack else clampf(span*.366,303.,442.)
    var chart:=span-57. if stack else span-w-78.
    var chart_h:=clampf(data_h-149.,147.,254.) if not stack else 181.
    var x:=20. if stack else chart+40.
    var y:=chart_h+26. if stack else 11.
    plate=GRAPH.new()
    plate.lab=lab
    C.place(panel,plate,20.,12.,chart,chart_h)
    var title:="照射与接收" if lab.radar() else "红外探测演示"
    C.label(panel,title,x,y,w-145.,36.,17,C.INK,1)
    pause=C.button(panel,"暂停",x+w-139.,y,68.,34.,_pause,"secondary","",14)
    C.button(panel,"复位",x+w-69.,y,69.,34.,_reset,"default","",14)
    y+=39.
    readings.clear()
    for k in ["温度","电源","冷却","元件","调制"]:
        C.divider(panel,x,y,w)
        C.label(panel,k,x,y,w*.22,26.,14,C.MUTED)
        var value:=C.label(panel,"",x+w*.22,y,w*.78,26.,14,C.INK)
        value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        readings[k]=value
        y+=26.
    C.label(panel,"照射强度" if lab.radar() else "光源亮度",x,y+3.,w*.34,34.,15,C.MUTED)
    intensity=HSlider.new()
    intensity.min_value=0.
    intensity.max_value=1.
    intensity.step=.01
    intensity.value=lab.source
    intensity.value_changed.connect(func(v):lab.source=v)
    C.place(panel,intensity,x+w*.34,y+6.,w*.66,29.)
    y+=42.
    var end:=y
    if not stack:
        x=20.
        y=chart_h+17.
        w=chart
    for i in 3:
        var temp:float=[-8.,22.,42.][i]
        C.button(panel,["低温","常温","高温"][i],x+i*(w+4.)/3.,y,(w-8.)/3.,35.,_ambient.bind(temp),"default","",15)
    y+=39.
    var bw:=(w-8.)/3.
    power=C.button(panel,"断电",x,y,bw,35.,_power,"secondary","",15)
    illumination=C.button(panel,"遮挡",x+bw+4.,y,bw,35.,_cover,"secondary","",15)
    refrigeration=C.button(panel,"停冷",x+2.*(bw+4.),y,bw,35.,_cool,"secondary","",15)
    refrigeration.disabled=lab.cooling==0
    _read()
    if stack:return _paragraph("盘面、色彩、冷却与响应均为展台示意。",y+42.,true)+8.
    C.label(panel,"盘面与响应为展台示意。",chart+40.,end,span-chart-76.,28.,14,C.MUTED)
    return maxf(y+42.,end+30.)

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

func save_reader()->Dictionary:
    var saved:=super.save_reader()
    # One independent lab belongs to each history entry. It does not run
    # while the article is absent, so charge and cooling stay at that step.
    saved["lab"]=lab
    saved["animated"]=animated
    saved["fuel_fraction"]=fuel_fraction
    return saved

func restore_reader(saved:Dictionary)->void:
    fuel_fraction=float(saved.get("fuel_fraction",.5))
    if saved.has("lab"):
        lab=saved.lab
        animated=saved.animated
    super.restore_reader(saved)

func _process(delta:float)->void:
    if not animated or not is_instance_valid(plate) or not plate.is_inside_tree():return
    lab.advance(delta)
    elapsed+=delta
    if elapsed<1./30.:return
    elapsed=fmod(elapsed,1./30.)
    _read()
