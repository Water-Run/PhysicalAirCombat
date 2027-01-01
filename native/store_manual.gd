# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://wiki_model.gd"
## Interactive museum display. Photometry and wheel motion are illustrative,
## with no real guidance constants, control output or engineering drawings.
const NAMES=preload("res://designations.gd")
const STORES=preload("res://trial_stores.gd")
const CANDIDATES:=[10,11,12,43,13,14,2,3,41,4,5,42,6,7,15,16,37,38,8,9,26,29,30,31,35,39,40,36,32,33,34,17,18,19,20,21,22,23,24,25,27,28]
static var TYPES:Array=CANDIDATES.filter(func(code):return not preload("res://components/registry.gd").store(code).is_empty())
const NOTES:={
    42:["美国","半主动雷达","AIM-7F 在 1976 年进入美国空军装备序列。展台采用白色外壳，F-15C 可在机腹挂位选用。","USAF · AIM-7 / Designation Systems · AIM-7F"],
    43:["中国","早期红外","霹雳二乙是霹雳二型的后续改型。歼-8I 使用乙型，歼-12 继续按早期型展示。","海军博物馆 · 青岛 / 霹雳二型沿革"],
    16:["美国","主动雷达","早期 AMRAAM 保留全展长尾翼。可与 B 型和后来的截尖翼 C 型并排比较。","USAF · AIM-120 / Designation-Systems"],
    37:["美国","主动雷达","B 型更新数字电子设备，沿用早期的全展长尾翼。","Designation-Systems · AIM-120B"],
    38:["美国","主动雷达","C-5 的中翼和尾翼均截短。F-15C 标准制空携带六枚，外轨配两枚 AIM-9M。","Designation-Systems · AIM-120C-5 / 美国空军"],
    35:["法国","主动雷达","米卡 EM 的白色整流罩下是雷达天线，机腹前后各有一对挂位。","MBDA · MICA 2022 / 空军 M2000-5 机型介绍"],
    39:["法国","成像红外","米卡 IR 的光学头与雷达型外形不同。现有机队未确认装机，可在试验与展台中查看。","MBDA · MICA 2022"],
    41:["美国","成像红外","早期 AIM-9X 换用成像红外探测器。小型头部翼面和紧凑尾舵是外形特征。","US Navy · AIM-9X / 美国空军 · F-15C 2002 年试验照"],
    40:["法国","红外","魔术二型的两排小翼位于头罩后方，安装在幻影 2000-5EI 翼下。","Forecast International · R.550 Magic / 空军 M2000-5 机型介绍"],
    32:["中国","地空导弹","红旗九号属于远程地面防空系统。公开照片中，发射筒按组装在轮式底盘上。","中国军网 · 红旗九号实拍"],
    36:["英国","训练展示件","英国电气闪电 F.6 的两侧机身支架位于座舱后下方。展品采用 Red Top 外形，计入飞机质量和阻力，仅用于挂载展示。","闪电 F.6 机队图鉴和外观资料"],
    33:["美国","地空导弹","爱国者系统的早期任务是防空。PAC-2 沿用了修长的弹体，尾段有四片三角形翼面。","美国导弹防御局 · PAC-2 影像资料"],
    34:["俄罗斯","地空导弹","48N6E 是 S-300PMU-1 系统使用的一种弹。系统名称还包括地面雷达、指挥和发射车辆。","S-300PMU-1 公开型号介绍"],
    28:["F-CK-1A","副油箱","经国号的两个翼下内侧挂点各可带一只 275 美制加仑级副油箱。俯视时能看到挂架与机翼的位置，侧视时可比较主轮舱和箱体的高度。","Taiwan Air Power · IDF 翼下油箱近照"],
    29:["经国号","红外","天剑一型在经国号上可装外翼和翼尖，前翼呈三角形，后翼外缘截平。","航空教育展示馆 · 天剑一型 / 成功岭展品"],
    30:["经国号","主动雷达","天剑二型沿机腹中线前后串列，两个挂点对重心的影响不同。","航空教育展示馆 · 天剑二型 / RudolphChen · 空射型天剑二型"],
    31:["经国号","红外训练挂载","AIM-9P4 采用本项目的近距训练模型。用同一视角观察它与 TC-1 的前后翼面。","空军 IDF 机型资料与公开展品照片"],
    27:["J-8I","副油箱","在这架机头进气的全天候型上，油箱安装在机身中线，位于两侧主轮舱之间。手册按 800 L 估算，容量和空箱质量均为模拟拟合。","1985 年 Air Force Magazine 4 月号，早期歼-8 概述与 72063 号机侧照"],
    24:["J-10A","副油箱","机腹 800 L 副油箱独立于左右机翼的挂点。装到机腹后检查机体中线和两侧挂载的相对位置。","项目机队挂点与外置燃油表"],
    25:["J-10A","副油箱","翼下油箱在模拟器中采用 1600 L 的拟合值。不同资料对容量的记述有差异，展品数据只对应当前模拟器配置。","项目机队挂点与外置燃油表"],
    26:["中国","主动雷达","霹雳-12 与霹雳-8 的翼面布置不同。弹体色彩参考珠海航展照片，尺寸参照同系列 SD-10，具体批次仍待核实。","Alert5 · 2018 珠海航展 / Chinese Military Aviation"],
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
const MOTOR=preload("res://motor_graph.gd")
const DRIVE=preload("res://store_drive.gd")
var drive_view:=false
var playing_drive:=false
var drive_time:=0.
var height_index:=0
var motor_report:Dictionary={}
var height_controls:Array[Button]=[]
var heat_controls:Array[Button]=[]
var heat_probe:=1
var heat_readout:Label
var heat_badge:Label
var exhaust:DRIVE
var drive_ground:Label
var saved_environment:Environment
var motor_values:Array[Label]=[]
var whole_half:Vector3
var whole_centre:Vector3
var play_drive:Button
const PAYLOAD=preload("res://payload_board.gd")
var payload_board:PAYLOAD
var payload_entry:Dictionary
var payload_state:Dictionary={}
var payload_strip:Control
var expand_shell:Button
var cut_parts:Array[Node3D]=[]
var carrier_links:Dictionary={}
var fit_tab:=-1
var flight_runtime:RefCounted
var curve:MOTOR
var motor_sample:=20
var motor_failure:=false
var motor_summary:Label
var motor_slider:HSlider
var motor_toggle:Button
var lab:LAB
var animated:=true
var elapsed:=0.
var plate:GRAPH
var readings:Dictionary={}
var power:Button
var illumination:Button
var refrigeration:Button
var pair_control:Button
var original_centre:=Vector3.ZERO
var original_half:=Vector3.ONE
var original_orbit:=Vector3.ZERO
var original_preset:=-1
var face_view:=false
var exterior_visibility:Array[bool]=[]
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
        trial_store:Dictionary={},engine:RefCounted=null)->void:
    name="StoreManual"
    choice=index
    flight_runtime=engine
    payload_entry=trial_store
    var code:int=TYPES[choice]
    photo_subject="store-"+str(code)
    var note:Array=NOTES[code]
    lab=LAB.new(code)
    var tank:=code in NAMES.TANK_TYPES
    var source:String=NAMES.title(note[0]) if tank else note[0]
    open_view(NAMES.store_title(code),"挂载图鉴    /    "+note[1],source+"    ·    "+note[1],back,303. if lab.enabled else 218.)
    var looks:=[["外观","color-palette"],["内构","layers"]]
    if lab.enabled:looks.append(["探测头","center--circle"])
    bind_model(RIG.component(code),looks,Vector2(-1.285,.133))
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
    if code in [42,43]:
        values.append_array([["layers","参照公开弹长","3.66 m" if code==42 else "2.99 m"],
            ["cube","参照弹径","203 mm" if code==42 else "127 mm"],
            ["windy","参照翼展","1.02 m" if code==42 else "0.528 m"]])
    if code in [16,37,38]:
        var spans:="0.447 / 0.447 m" if code==38 else "0.533 / 0.635 m"
        values.append_array([["layers","参照公开弹长","3.66 m"],["windy","参照翼展/尾展",spans],["cube","参照公开质量","约 157 kg"]])
    if code==41:
        values.append_array([["layers","参照公开弹长","约 3.02 m"],["windy","参照翼展","约 0.45 m"]])
    if code in [35,39,40]:
        values.append_array([["layers","参照公开弹长","2.75 m" if code==40 else "3.10 m"],
            ["cube","参照弹径","157 mm" if code==40 else "160 mm"]])
    if code in [26,29,30]:
        var dim:Array={26:["3.85 m","203 mm"],29:["2.87 m","127 mm"],30:["3.593 m","190 mm"]}[code]
        values.append_array([["layers","同系列拟合全长" if code==26 else "馆方标称全长",dim[0]],["cube","参照弹径",dim[1]]])
        if code!=26:
            detail+="\n航空教育展示馆列出的弹头质量为 %s kg，未说明是否按整个总成计量。"%("10.34" if code==29 else "22")
    if lab.enabled:
        detail+="\n"+lab.principle()
    add_tab("参数","analytics",STORIES.intro(photo_subject,NAMES.locale,note[2]),values,detail)
    if lab.enabled:
        custom[add_tab("演示","activity","")]=_bench
        if flight_runtime:custom[add_tab("动力","chart--line","")]=_motor_panel
    elif code in [32,33,34]:
        add_tab("展品说明","activity","仅用于弹药毁伤试验，不提供空中挂点。",[],STORIES.history(photo_subject,NAMES.locale)[1][1])
    elif tank and fuel_capacity>0.:custom[add_tab("充填","opacity","")]=_fill_panel
    # Inert displays and tanks have no detector. Demonstrate the geometry
    # of their installed model without inventing a seeker or a launch mode.
    if not lab.enabled:custom[add_tab("演示","activity","")]=_geometry_panel
    if flight_runtime and not payload_entry.is_empty() and payload_entry.id==code:
        custom[add_tab("战斗部","center--circle","")]=_payload_panel
    carrier_links=aircraft
    var fits:=[]
    for id in aircraft:
        fits.append(["plane","挂点    "+NAMES.station_list(aircraft[id]),NAMES.title(id),"air/"+id])
    fit_tab=add_tab("适用机型","plane","地面发射系统专用，试验页可选。机载挂点不适用。" if code in [32,33,34] else "本机队暂未登记该型号的可用挂点。" if fits.is_empty() else "可选挂点来自模拟器的装配表。点选机型可检查它的其他挂载。",fits,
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
    if is_instance_valid(payload_strip) and payload_strip.visible and not face_view and not drive_view:
        # Leave the same space on either side of the inspection gap.
        # Project the extended box after orbiting, allowing for the
        # energy labels above the subject and the gesture strip below.
        var screen:=model_view.size
        var room:=maxf(60.,screen.y-100.)
        var fit:=frame_half
        fit.z*=1.135
        var x:=fit.dot(camera.basis.x.abs())*screen.y/maxf(1.,screen.x)
        var y:=fit.dot(camera.basis.y.abs())*screen.y/room
        camera.size=maxf(.01,2.22*maxf(x,y))*scale_view
        camera.position+=camera.basis.y*(camera.size*14./maxf(1.,screen.y))
        camera.force_update_transform()
    if is_instance_valid(demo_orbit) and demo_orbit.is_inside_tree():
        demo_orbit.set_value_no_signal(wrapf(rad_to_deg(yaw),-180.,180.))
        demo_angle.text="%.0f°"%demo_orbit.value

func _geometry_panel()->float:
    var w:=span-57.
    var step:=w/3.
    var measures:=[["纵向",frame_half.z],["横向",frame_half.x],["垂向",frame_half.y]]
    for i in measures.size():
        var row:Array=measures[i]
        var x:=20.+i*step
        C.label(panel,C.UI.text(row[0]),x,6.,step-10.,24.,14,C.MUTED)
        C.label(panel,"%.3f m"%(row[1]*2.),x,30.,step-9.,27.,17,C.INK,2)
        var bar:=C.divider(panel,x,61.,step-13.,4.,C.RULE)
        C.divider(bar,0.,0.,bar.size.x*row[1]/maxf(.001,frame_half[frame_half.max_axis_index()]),4.,C.PALE)
    var angle:=HSlider.new()
    angle.name="ExhibitOrbit"
    angle.min_value=-180.
    angle.max_value=180.
    angle.step=1.
    angle.value=wrapf(rad_to_deg(yaw),-180.,180.)
    angle.accessibility_name=C.UI.text("观察角度")
    C.place(panel,angle,20.,76.,w-84.,32.)
    demo_angle=C.label(panel,"%.0f°"%angle.value,20.+w-80.,76.,80.,32.,16,C.PALE,2)
    demo_angle.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    demo_orbit=angle
    angle.value_changed.connect(func(v:float):
        yaw=deg_to_rad(v)
        tilt=0.
        _presets(-1)
        _position())
    var caption:=C.UI.text("尺寸取自展品模型的外接框，包含伸出壳体的部件。拖动滑块，从正面转向侧面观察轮廓。")
    return _paragraph(caption,115.,true)+12.

func _focus_detector(visible_:bool)->void:
    if face_view==visible_:return
    var core:=specimen.get_node_or_null("FunctionalGroups")
    if core==null or not core.has_node("ReceiverFace"):return
    var face:Node3D=core.get_node("ReceiverFace")
    var shells:Array=specimen.get_meta("shells",[])
    if visible_:
        original_centre=frame_centre
        original_half=frame_half
        original_orbit=Vector3(yaw,tilt,scale_view)
        original_preset=preset_index
        exterior_visibility.clear()
        for part:MeshInstance3D in shells:
            exterior_visibility.append(part.visible)
            part.hide()
        _presets(-1)
        frame_centre=face.position
        frame_half=Vector3(1.19,1.19,.46)*face.scale.x
        yaw=-.12
        tilt=.04
        scale_view=1.
    else:
        for i in mini(shells.size(),exterior_visibility.size()):shells[i].visible=exterior_visibility[i]
        frame_centre=original_centre
        frame_half=original_half
        _presets(original_preset)
        yaw=original_orbit.x
        tilt=original_orbit.y
        scale_view=original_orbit.z
    face_view=visible_
    core.focus_receiver(face_view)
    _position()

func _reset_view()->void:
    if not face_view:
        super._reset_view()
        return
    _presets(-1)
    yaw=0.
    tilt=0.
    scale_view=1.
    _position()

func _gesture_help()->String:
    if drive_view:return C.UI.text("拖动时间轴查看发动机状态")
    if mode==2 and lab!=null and lab.enabled:
        return C.UI.text("探测器放大示意    /    拖动下方光点改变读数")
    if mode==1:
        if TYPES[choice] in NAMES.TANK_TYPES:return C.UI.text("湿舱  /  挡板  /  输油管")
        if lab!=null and lab.enabled:return C.UI.text("前端探测　紫色控制　黄色储能　橙色战斗部　蓝色推进剂")
        return C.UI.text("训练载荷    /    支撑结构")
    return super._gesture_help()

func _set_view(which:int)->void:
    if which==2 and drive_view:_stage_drive(false)
    if which!=2 and face_view:_focus_detector(false)
    super._set_view(which)
    _place_hint()
    if which==1 and TYPES[choice] in NAMES.TANK_TYPES:_update_section()
    if lab.enabled and which in [1,2]:
        if which==2:
            RIG.show_core(specimen,true)
            _focus_detector(true)
            var demo:=titles.find("演示")
            if demo>=0 and current!=demo:show_section(demo)
        var core:=specimen.get_node_or_null("FunctionalGroups")
        if core!=null:core.display(lab)
        _drive_display()
    if current==titles.find("战斗部"):_release_view()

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

func _section(which:int,y:float)->float:
    var end:=super._section(which,y)
    if which!=fit_tab:return end
    return preload("res://armament_history.gd").table(panel,span,end,"",int(TYPES[choice]),carrier_links,follow.emit)

func _payload_legend()->void:
    if not is_instance_valid(payload_board) or payload_board.record.is_empty():return
    payload_board.draw_ledger(payload_strip)

func _toggle_cut()->void:
    payload_state.expanded=not payload_state.get("expanded",true)
    _release_view()

func _stop_release()->void:
    if not is_instance_valid(payload_strip):return
    var refit:=payload_strip.visible
    payload_strip.hide()
    expand_shell.hide()
    specimen.show()
    for part in cut_parts:part.hide()
    if refit:_position()
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _release_view()->void:
    if not is_instance_valid(payload_strip):return
    if current!=titles.find("战斗部") or not is_instance_valid(payload_board) or payload_board.record.is_empty():
        _stop_release()
        return
    var report:=payload_board.record
    var paid:bool=bool(report.get("separated",false)) and report.get("casing",[]).size()==2
    var refit:=payload_strip.visible!=paid
    payload_strip.visible=paid
    if refit:_position()
    if paid:
        payload_strip.size=Vector2(maxf(240.,model_view.size.x-inset*2.-142.),62.)
        payload_strip.queue_redraw()
    # A four-column energy strip leaves a second line directly on the
    # exhibit. Narrow readers keep this row with the timeline instead.
    payload_board.arrival.visible=not (paid and payload_strip.size.x>=740.)
    expand_shell.position=Vector2(model_view.size.x-123.-inset,15.)
    expand_shell.visible=paid and mode==0
    var expanded:=bool(payload_state.get("expanded",true))
    expand_shell.text=C.UI.text("收拢断面" if expanded else "展开断面")
    var separate:bool=paid and mode==0 and float(payload_state.phase)>=.42
    if separate and cut_parts.is_empty():
        var clipping:=preload("res://store_fragment.gd")
        for slice in report.casing:
            var part:=RIG.component(int(report.type))
            clipping.trim(part,[slice[0],slice[1]],slice[2])
            part.name="CaseFront" if cut_parts.is_empty() else "CaseRear"
            specimen.get_parent().add_child(part)
            cut_parts.append(part)
    specimen.visible=not separate
    for part in cut_parts:part.visible=separate
    if separate:
        var front:Array=report.casing[0]
        var back:Array=report.casing[1]
        var t:=payload_board.elapsed_ms()*.001
        # The optional exploded view adds a labelled inspection gap.
        # Both terms preserve the actual remnant's first moment.
        var gap:=.095*(float(back[1])-float(front[0])) if expanded else 0.
        var mass:=float(front[3])+float(back[3])
        for i in 2:
            var direction:=(-float(back[3]) if i==0 else float(front[3]))/mass
            var distance:=float(report.casing[i][4])*t+gap*direction
            cut_parts[i].transform=specimen.transform.translated_local(Vector3.BACK*distance)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _payload_panel()->float:
    if not is_instance_valid(payload_strip):
        payload_strip=Control.new()
        payload_strip.name="EnergyLedger"
        payload_strip.hide()
        payload_strip.mouse_filter=MOUSE_FILTER_IGNORE
        C.place(model_view,payload_strip,inset,14.,span-142.,62.)
        payload_strip.draw.connect(_payload_legend)
        expand_shell=C.button(model_view,"展开断面",model_view.size.x-123.-inset,15.,123.,34.,_toggle_cut,"secondary","",14)
        expand_shell.name="CaseInspect"
        expand_shell.tooltip_text=C.UI.text("展开仅拉开观察间距。收拢时按本次破裂记录的速度和时间显示。")
    payload_board=PAYLOAD.new()
    payload_board.sample_changed.connect(_release_view)
    C.place(panel,payload_board,20.,8.,span-57.,10.)
    var y:=payload_board.setup(flight_runtime,payload_entry,payload_state)+14.
    _release_view()
    var kind:String=STORES.LABELS[payload_entry.kind]
    var subject:=kind+"    /    "+str(payload_entry.family)+"    ·    "+STORES.mass(payload_entry)
    y=_paragraph(subject,y)+2.
    if payload_entry.kind=="unknown":
        y=_paragraph("战斗部类别待核，只演示弹体的机械接触。",y,true)+3.
    else:
        y=_paragraph("拖动十字改变经过位置。橙点和部件做功随时间更新，青色弧段表示杆式样本。上方色条保留整次能量合计。",y,true)+3.
        y=_paragraph("青圈是游戏近炸判定区。试验弹已解除保险，沿直线掠过。飞行时需先解除保险，未模拟实物波束和电路。",y,true)+3.
        y=_paragraph("方向图正上方为弹头朝向。蓝色面积表示各方向分到的功，橙色表示网格实际吸收的功。",y,true)+3.
        y=_paragraph(PAYLOAD.fuze_note(int(payload_entry.id)),y,true)+3.
        y=_paragraph("色条列出壳体破裂、机体吸收、空气耗散和逸出试验范围的能量。时间轴按样本到达顺序展开，右侧保留全程合计。",y,true)+3.
        y=_paragraph("展开仅拉开观察间距。收拢时按本次破裂记录的速度和时间显示。",y,true)+3.
    y=_paragraph("数值取自游戏的 F-20 网格与材料模型。总成质量包括壳体，演示使用统一的模拟做功尺度。",y,true)+3.
    return _paragraph(STORES.source_note(payload_entry),y,true)+11.

func show_section(which:int)->void:
    if which<0 or which>=titles.size():return
    if face_view and titles[which]!="演示":_set_view(1)
    if drive_view and titles[which]!="动力":_stage_drive(false)
    if titles[which]!="战斗部":_stop_release()
    super.show_section(which)

func _stage_drive(opened:bool)->void:
    if drive_view==opened:return
    drive_view=opened
    if opened:
        if exhaust==null:
            exhaust=DRIVE.new()
            var bounds:Array=specimen.get_meta("extent",[])
            exhaust.setup(TYPES[choice],float(bounds[1][2]))
            specimen.add_child(exhaust)
            drive_ground=C.label(model_view,"",inset,13.,span,31.,16,Color("ccdfed"))
            drive_ground.name="MotorPhase"
            heat_badge=C.label(model_view,"",inset,43.,span,27.,14,Color("f4c392"))
            heat_badge.name="ExhaustSkin"
        saved_environment=stage.studio.environment
        var studio:=saved_environment.duplicate() as Environment
        studio.background_mode=Environment.BG_COLOR
        studio.background_color=Color("253947")
        studio.background_energy_multiplier=.75
        stage.studio.environment=studio
        stage.transparent_bg=false
        whole_half=frame_half
        whole_centre=frame_centre
        # Keep the full-burn envelope on screen as the user scrubs to
        # ignition and shutdown. The camera never chases the flame tip.
        var allowance:=3.8*sqrt(1.85)*.5
        frame_half.z+=allowance
        frame_centre.z+=allowance
        if mode!=1:_set_view(1)
    else:
        frame_half=whole_half
        frame_centre=whole_centre
        playing_drive=false
        exhaust.hide()
        stage.transparent_bg=true
        stage.studio.environment=saved_environment
        saved_environment=null
        var core:=specimen.get_node_or_null("FunctionalGroups")
        if core!=null:core.drive(1.,0.,15.)
    _place_hint()
    drive_ground.visible=opened
    heat_badge.visible=opened
    _position()

func _motor_panel()->float:
    var w:=span-57.
    var h:=clampf(data_h-147.,156.,237.)
    var wide:=w>670.
    var chart:=w-304. if wide else w
    var x:=chart+42. if wide else 20.
    var y:=10. if wide else h+59.
    var controls:=w-chart-22. if wide else w
    curve=MOTOR.new()
    curve.name="MotorCurve"
    C.place(panel,curve,20.,12.,chart,h)
    motor_slider=HSlider.new()
    motor_slider.name="MotorCursor"
    motor_slider.step=1.
    motor_slider.tooltip_text="沿曲线查看同一时刻的推力和剩余质量"
    C.place(panel,motor_slider,20.,h+14.,chart,36.)
    motor_summary=C.label(panel,"",x,y,controls,150.,15,C.INK)
    motor_summary.name="MotorSummary"
    motor_values.clear()
    var terms:=["时间","推力","整弹","消耗","余量","壳温"]
    for i in terms.size():
        var row:=25.*i
        C.label(motor_summary,C.UI.text(terms[i]),0.,row,controls*.53,25.,14,C.MUTED)
        var reading:=C.label(motor_summary,"",controls*.53,row,controls*.47,25.,15,C.INK,2)
        reading.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        motor_values.append(reading)
        if i<terms.size()-1:C.divider(motor_summary,0.,row+24.,controls)
    var button_y:=y+158.
    play_drive=C.button(panel,"播放",x,button_y,controls*.34-3.,35.,_play_drive,"primary","",15)
    play_drive.name="MotorPlay"
    motor_toggle=C.button(panel,"模拟点火失败",x+controls*.34,button_y,controls*.66,35.,_toggle_motor,"secondary","",15)
    motor_toggle.name="MotorFault"
    height_controls.clear()
    for i in 3:
        var button:=C.button(panel,["0 m","6 km","12 km"][i],x+controls*i/3.,button_y+39.,controls/3.-3.,34.,
            _altitude.bind(i),"default","",14)
        height_controls.append(button)
    var probe_y:=maxf(h+56.,button_y+81.)+5.
    C.label(panel,"F-20 蒙皮受热",20.,probe_y,142.,34.,15,C.INK)
    heat_controls.clear()
    var cell:=(w-146.)/3.
    for i in 3:
        var control:=C.button(panel,["正对 0.65 m","正对 3 m","背向"][i],166.+i*cell,probe_y,cell-4.,34.,
            _set_heat_probe.bind(i+1),"default","",14)
        heat_controls.append(control)
    heat_readout=C.label(panel,"",20.,probe_y+39.,w,32.,14,C.INK)
    heat_readout.name="SkinResponse"
    _stage_drive(true)
    _motor_run()
    motor_slider.value_changed.connect(_scrub_drive)
    var note:="曲线采用游戏拟合参数。橙线是相对推力，蓝线是剩余推进剂占比，灰线是烟迹强度。拖动时间轴，比较正常工作和点火失败时的质量变化。"
    var extra:="切换高度，观察相同推力下尾焰的膨胀。蓝色柱体的体积表示推进剂余量。停机后喷口仍会散热。"
    if wide:
        var copy:=C.label(panel,extra,20.,h+53.,chart,56.,14,C.MUTED)
        copy.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    return _paragraph(note+"\n固定喷流试验取机身上表面，记录局部温升、吸热和焦痕。"+("" if wide else "\n"+extra),probe_y+76.,true)+10.

func _set_heat_probe(value:int)->void:
    heat_probe=value
    _motor_run()

func _play_drive()->void:
    if curve.rows.is_empty():return
    if motor_sample>=curve.rows.size()-1:_scrub_drive(0.)
    drive_time=float(curve.rows[motor_sample][0])
    playing_drive=not playing_drive
    play_drive.text=C.UI.text("暂停" if playing_drive else "播放")

func _scrub_drive(index:float)->void:
    if playing_drive:
        playing_drive=false
        play_drive.text=C.UI.text("播放")
    _motor_read(index)

func _altitude(index:int)->void:
    height_index=index
    _motor_run()

func _tick_drive(delta:float)->void:
    if not playing_drive or not is_instance_valid(curve) or not curve.is_visible_in_tree():return
    drive_time+=delta
    var i:=motor_sample
    while i<curve.rows.size()-1 and float(curve.rows[i+1][0])<=drive_time:i+=1
    if i!=motor_sample:_motor_read(i)
    if i==curve.rows.size()-1:
        playing_drive=false
        play_drive.text=C.UI.text("播放")

func _toggle_motor()->void:
    motor_failure=not motor_failure
    _motor_run()

func _motor_run()->void:
    var request:={"op":"store_curve","type":TYPES[choice],"failed":motor_failure,"height":6000.*height_index,"heatProbe":heat_probe}
    var response:Variant=JSON.parse_string(flight_runtime.exchange(JSON.stringify(request)))
    if not response is Dictionary or not response.get("ok",false) or response.get("samples",[]).size()<2:
        curve.rows.clear()
        curve.queue_redraw()
        motor_summary.text="当前模拟核心没有动力记录"
        motor_toggle.disabled=true
        play_drive.disabled=true
        motor_slider.editable=false
        exhaust.hide()
        return
    motor_report=response
    for i in 3:C.skin(heat_controls[i],"selected" if i+1==heat_probe else "default")
    for i in 3:C.skin(height_controls[i],"selected" if i==height_index else "default")
    curve.rows=response.samples
    curve.transition=float(response.get("transition",0.))
    curve.duration=float(response.get("duration",0.))
    motor_slider.max_value=curve.rows.size()-1
    motor_toggle.text=C.UI.text("恢复点火" if motor_failure else "模拟点火失败")
    _motor_read(motor_sample)

func _motor_read(index:float)->void:
    if curve.rows.is_empty():return
    motor_sample=clampi(roundi(index),0,curve.rows.size()-1)
    var row:Array=curve.rows[motor_sample]
    curve.cursor=motor_sample
    var heating:Array=motor_report.get("heating",[])
    if heating.size()==curve.rows.size():
        var value:Dictionary=heating[motor_sample]
        heat_readout.text="温升  %.1f K      吸热  %.2f kJ      焦痕  %.1f cm²"%[value.riseK,.001*value.skinJ,1.e4*value.charM2]
        heat_badge.text="F-20  ·  %s     /     %s"%[heat_controls[heat_probe-1].text,heat_readout.text]
    curve.queue_redraw()
    motor_slider.set_value_no_signal(motor_sample)
    var consumed:=maxf(0.,float(curve.rows[0][4])-float(row[4]))
    var wall:Array=motor_report.get("wallC",[])
    var temperature:=float(wall[motor_sample]) if wall.size()==curve.rows.size() else 15.
    var pressure:=float(motor_report.get("pressurePa",101325.))
    var measures:=["%.2f s"%row[0],"%.2f kN"%(row[5]*.001),"%.2f kg"%row[4],
        "%.2f kg"%consumed,"%.1f %%"%(row[2]*100.),"%.1f °C"%temperature]
    for i in measures.size():motor_values[i].text=measures[i]
    var phase:="点火失败" if motor_failure else "点火前" if motor_sample==0 else "燃尽滑行" if row[1]<=0. else (
        "续航段" if row[0]>curve.transition and curve.transition<curve.duration else "助推段")
    drive_ground.text=C.UI.text(phase)+"     /     "+C.UI.text("气压")+" %.1f kPa     /     "%(pressure*.001)+C.UI.text("总冲量")+" %.2f kN·s"%(float(motor_report.impulseNs[motor_sample])*.001)
    _drive_display()

func _drive_display()->void:
    if not drive_view or not is_instance_valid(curve) or curve.rows.is_empty():return
    var row:Array=curve.rows[motor_sample]
    var wall:Array=motor_report.get("wallC",[])
    var temperature:=float(wall[motor_sample]) if wall.size()==curve.rows.size() else 15.
    var jets:Array=motor_report.get("jets",[])
    exhaust.sample(row,float(motor_report.get("pressurePa",101325.)),jets[motor_sample] if jets.size()==curve.rows.size() else [])
    var core:=specimen.get_node_or_null("FunctionalGroups")
    if core!=null:core.drive(row[2],row[1],temperature)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _bench()->float:
    var stack:=span<765.
    var w:=span-57. if stack else clampf(span*.366,303.,442.)
    var chart:=span-57. if stack else span-w-78.
    var chart_h:=clampf(data_h-149.,147.,254.) if not stack else 181.
    var x:=20. if stack else chart+40.
    var y:=chart_h+26. if stack else 11.
    plate=GRAPH.new()
    plate.field_changed.connect(_read)
    plate.lab=lab
    C.place(panel,plate,20.,12.,chart,chart_h)
    var title:="弹上发射与回波" if lab.active_radar() else "外部照射与回波" if lab.radar() else "成像红外" if lab.imaging() else "红外探测演示"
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
    C.label(panel,"反射强度" if lab.active_radar() else "照射强度" if lab.radar() else "光源亮度",x,y+3.,w*.34,34.,15,C.MUTED)
    intensity=HSlider.new()
    intensity.min_value=0.
    intensity.max_value=1.
    intensity.step=.01
    intensity.value=lab.source
    intensity.value_changed.connect(func(v):
        lab.source=v
        lab.refresh()
        _read())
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
    var bw:=(w-12.)/4.
    power=C.button(panel,"断电",x,y,bw,35.,_power,"secondary","",15)
    illumination=C.button(panel,"遮挡",x+bw+4.,y,bw,35.,_cover,"secondary","",15)
    refrigeration=C.button(panel,"停冷",x+2.*(bw+4.),y,bw,35.,_cool,"secondary","",15)
    refrigeration.disabled=lab.cooling==0
    pair_control=C.button(panel,"双光点",x+3.*(bw+4.),y,bw,35.,_pair,"secondary","",15)
    pair_control.name="DetectorPair"
    _read()
    var note:="拖动亮点改变入射方向，十字表示测得的中心。展台和飞行共用接收器，光路和温度参数为模拟拟合。"
    return _paragraph(note,maxf(y+42.,end+3.),true)+8.

func _reset()->void:
    lab=LAB.new(TYPES[choice])
    plate.lab=lab
    intensity.value=lab.source
    animated=true
    _read()

func _pause()->void:
    animated=not animated
    _read()

func _pair()->void:
    lab.paired=not lab.paired
    lab.refresh()
    _read()

func _ambient(value:float)->void:
    lab.ambient=value
    _read()

func _cover()->void:
    lab.illuminated=not lab.illuminated
    lab.refresh()
    _read()

func _power()->void:
    lab.power=not lab.power
    lab.refresh()
    _read()

func _cool()->void:
    lab.cooler=not lab.cooler
    _read()

func _read()->void:
    pause.text="暂停" if animated else "继续"
    pair_control.text="单光点" if lab.paired else "双光点"
    power.text="断电" if lab.power else "接通"
    illumination.text="遮挡" if lab.illuminated else "移开"
    refrigeration.text="被动" if not lab.cooling else "停冷" if lab.cooler else "制冷"
    readings["元件"].text=LAB.MODELS[lab.code][0]
    readings["调制"].text=LAB.PATTERNS[lab.pattern]
    var cooling:String=LAB.COOLING[lab.cooling]
    if lab.cooling==1:cooling+="  %.0f %%"%(100.*lab.cold_store/lab.sink)
    if lab.cooling>0 and not (lab.running() and lab.cooler):cooling+="   已停"
    readings["冷却"].text=cooling
    readings["温度"].text="环境 %.0f °C    元件 %.1f °C"%[lab.ambient,lab.element]
    readings["电源"].text="%.1f %%    %.2f W"%[lab.energy*100./lab.battery,lab.power_draw]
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
    saved["motor_sample"]=motor_sample
    saved["motor_failure"]=motor_failure
    saved["motor_height"]=height_index
    saved["payload_state"]=payload_state.duplicate()
    if face_view:
        saved["whole_orbit"]=original_orbit
        saved["whole_preset"]=original_preset
    return saved

func restore_reader(saved:Dictionary)->void:
    fuel_fraction=float(saved.get("fuel_fraction",.5))
    motor_sample=int(saved.get("motor_sample",20))
    motor_failure=bool(saved.get("motor_failure",false))
    height_index=clampi(int(saved.get("motor_height",0)),0,2)
    payload_state=saved.get("payload_state",{}).duplicate()
    if saved.has("lab"):
        lab=saved.lab
        animated=saved.animated
    super.restore_reader(saved)
    if face_view and saved.has("whole_orbit"):
        original_orbit=saved.whole_orbit
        original_preset=saved.get("whole_preset",-1)

func _process(delta:float)->void:
    if drive_view:_tick_drive(delta)
    if not animated or not is_instance_valid(plate) or not plate.is_inside_tree():return
    lab.advance(delta)
    elapsed+=delta
    if elapsed<1./30.:return
    elapsed=fmod(elapsed,1./30.)
    _read()
