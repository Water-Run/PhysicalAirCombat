# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://wiki_model.gd"
## The stand supplies the seat data. Dimensions, weights and thrust come
## from the flight model and its performance tables.
const SPD=preload("res://airspeed_units.gd")
const LABELS=preload("res://designations.gd")
const ARCHIVE=preload("res://wiki_history.gd")
const PHOTO=preload("res://handbook_photo.gd")
var story_code:=""
const GUNS=preload("res://gun_bench.gd")
const COUPON=preload("res://round_study.gd")
var round_study:COUPON
var gun_tab:=-1
var gun_lab:GUNS
var gun_state:Dictionary={}
var gun_view:=false
var feed_count:=0
var port_marker:Control
var full_orbit:=Vector3.ZERO
var full_preset:=-1
var service_tab:=-1
var service_options:Dictionary={}
const SERVICE=preload("res://armament_history.gd")
const PERFORMANCE=preload("res://performance.gd")
const LANDING=preload("res://landing_lab.gd")
var performance:=PERFORMANCE.new()
var landing:LANDING
var landing_state:=LANDING.initial()
var experiment_root:=""
var lab_values:={"altitude":2000.,"speed":200.,"fuel":75.,"load":1.}
var lab_readings:Dictionary={}
var lab_sliders:Dictionary={}
const TITLES:=["概览","机体","发动机","传感器","救生"]
const SYMBOLS:=["plane","cube","power","connection-signal","pilot"]
const MODELS:={
    "Su-15TM":[
        "苏霍伊 · 苏-15TM 酒壶-F 红 16 号","双发全天候截击机",
        "两侧的矩形进气口向外微倾。绿色机鼻下垂，座舱盖向后滑动。长前支柱装有两个并排的小轮，主轮向内收进翼根。",
        "加力涡喷","两台 R-13-300 并排安装。放下襟翼时，压气机可以向同侧机翼供气。对照两侧的转速、引气量、襟翼和载荷，可以看到单台动力变化的影响。",
        "台风-M","机载脉冲雷达","圆形显示器在主仪表板上方。小块反射玻璃只显示通电的光学分划。展台中的天线和机内回波来自模拟器的通用系统。"],
    "An-22":[
        "安东诺夫 · 安-22A 安泰 UR-09307","四发涡桨重型运输机",
        "从机鼻可以看见两层风挡。领航员坐在较低的一层，两名驾驶员在上面。机身两侧的整流罩各容纳三条双轮主支柱，双垂尾落在平尾上。",
        "双排对转涡桨发动机","每台 NK-12MA 带动前后两副四叶桨。两副桨共用一个减速器，叶片转向相反。试飞时可对比单台动力变化前后的桨距、转速和同侧机翼载荷。",
        "运输机导航设备","导航与气象观测","原型与后期生产型的导航设备有变化。UR-09307 的具体机载设备清单待核实。本机未接入对空火控雷达。"],
    "F-15C":[
        "麦道 · 鹰","双发制空战斗机",
        "从正面看，座舱和雷达罩夹在两侧高大的矩形进气口之间。转到机尾，双垂尾分立在发动机舱外侧，两片全动平尾一直伸到喷管后方。",
        "加力涡扇","左右发动机各有独立进气道和喷管。单侧推力下降时，剩余推力偏离中线，机头会向失去推力的一侧偏转。",
        "AN/APG-63 系列","脉冲多普勒","这里以机械扫描型为参考。服役期间各批次升级不同，座舱里的扫描线表示模拟搜索方位。"],
    "MiG-29A":[
        "米高扬 · 支点-A","双发前线战斗机",
        "宽大的翼根边条从座舱两侧向后延伸，与主翼连成一片。两条进气道悬在机腹下方，从下方可以看到发动机舱之间宽阔的通道。",
        "加力涡扇","两台 RD-33 分置机身两侧。观察进气道时，可对比主进气口和翼根上方辅助进气门在不同地面状态下的动作。",
        "N019","脉冲多普勒","机头雷达罩内是搜索天线，座舱前方偏一侧的球形窗口属于光电设备。两者的供电和观测方式各有区别。"],
    "F-20":[
        "诺斯罗普 · 虎鲨","单发轻型战斗机原型机",
        "虎鲨保留了 F-5 家族修长的前机身和两侧进气口。最容易辨认的变化在后半段，机身向中央收束，尾下只有一个大直径喷口。",
        "加力涡扇","两侧进气道向一台 F404 供气。推力变化主要沿机身中线，丧失动力后没有第二台发动机继续提供推力。",
        "AN/APG-67","多模式脉冲多普勒","机鼻内装有紧凑型火控雷达。此处采用后期原型机的设备作为参考，各架试验机配置有差异。"],
    "J-7G":[
        "成都 · 歼-7G","单发轻型战斗机",
        "外翼前缘比内翼平缓，俯视能看清双三角翼的折角。机头中央的锥体与外圈唇口组成环形进气口，机腹后方还能看到一片腹鳍。",
        "加力涡喷","气流从机头的环形开口进入，在座舱两侧分流，再汇入机身内的涡喷-13F。发动机和喷管都位于机体中线。",
        "KLJ-6E","脉冲多普勒","中央锥体内的空间限制了天线尺寸。模拟座舱在右侧显示雷达画面，雷达开关和供电状态都会影响显示。"],
    "B737-800":[
        "波音 · 737-800","双发窄体客机",
        "后掠翼下悬挂两台发动机。为了给短起落架留出离地间隙，进气唇下缘较平。收轮后，从机腹仍能看到主轮外侧面。",
        "高涵道比涡扇","两台发动机通过短吊架连接到机翼，推力和重量都由翼下吊点传递。喷口没有加力段，风扇承担了大部分推力。",
        "机载气象雷达","民航气象观测","机鼻雷达用于观察降水分布，设备型号随运营方选装变化。当前 AI 客机没有独立的气象雷达显示器。"],
    "F-5A":[
        "诺斯罗普 · 自由战士","双发轻型战斗机",
        "薄而短的机翼接在细长机身两侧，翼尖靠近副翼。绕到机尾可以看到两个紧靠的圆形喷口，和单发的 F-20 区别明显。",
        "加力涡喷","两台小直径 J85 并列装在后机身内。两侧推力线都很靠近机身中线，单发状态仍会产生偏航力矩。",
        "未装火控雷达","基础型","本条目对应早期 F-5A。后来的 F-5E 增加了火控雷达，机鼻外形和机内设备也随之改变。"],
    "J-12":[
        "南昌 · 歼-12","单发轻型战斗机原型机",
        "从正前方看，中央锥和唇口围出一圈进气通道。转到前上方，两侧低置后掠翼各有一道短翼刀。改进原型采用 145 号展机的银色涂装。座舱仪表位置按同年代机型推定。翼下两处挂架按 1975 年的同期弹种配 PL-2。公开资料只写预留两枚，未见试射记录。",
        "加力涡喷","单台涡喷-6B 安装在后机身，空气经机头进气口进入。缩短进气道和减少设备是这架小型原型机的布局特点。",
        "未装火控雷达","原型机","机头的圆形开口用来进气。前伸的细长探管用于采集气流参数，没有为大型机载搜索天线预留雷达罩。"],
    "J-8I":[
        "沈阳 · 歼-8I","双发全天候截击机",
        "环形进气口下方伸出细长空速管。座舱前有三块固定风挡，舱盖向后打开。转到机尾，可以看到两个喷口、中间的整流罩和一对向外倾斜的腹鳍。",
        "加力涡喷","两台涡喷-7 系列发动机并列安装。项目以 WP7B 作为动力表标识，公开资料所述的早期涡喷-7甲与本表的对应批次仍待核实。",
        "机头火控雷达（歼-8I 拟合）","早期全天候型","从正面看，天线装在进气口中央的绿色锥体里。打开内构，比较天线直径和两侧进气通道。后来的侧进气型重新设计了机头。"],
    "J-10A":[
        "成都 · 猛龙","单发鸭式战斗机",
        "从上方看，主翼之前有一对独立的前翼。转到侧前方，可以看到机头下方的进气口，后方通向一台发动机。",
        "加力涡扇","本构型采用 AL-31FN 动力表。转到发动机的下方观察附件机匣，再沿喷管外侧查看调节机构。不能把后续机型使用的动力配置直接套到 A 型。",
        "国产脉冲多普勒雷达（拟合）","机载火控雷达","机腹进气把机鼻空间留给航电设备。雷达展台按模拟器内的安装空间和方位运动绘制，未确定该批次的具体型号。"],
    "F-CK-1A":[
        "汉翔 · 经国号","双发轻型战斗机",
        "座舱两侧的机身向外过渡至翼根，进气口分列两侧。转到尾部看，两个喷口靠得很近，垂尾在正中。",
        "加力涡扇","两台 TFE1042-70 安装在后机身。单台推力和整机可用推力分开显示，只有两台处于同一工作状态时，推力才会左右对称。",
        "机鼻火控雷达","早期单座型","机头雷达和机身两侧的进气口各占独立空间。展品以 A 型为准，后来的 C/D 试验机和服役改装资料另行区分。"],
    "Mirage-2000-5":[
        "达索 · 幻影 2000-5EI  2046","单座三角翼战斗机",
        "侧面可见进气口上沿的小翼片。机尾只有一片垂尾。拉杆时，两侧升降副翼一起上偏。横向压杆时，它们再叠加左右相反的偏转量。地面检查还可以观察主轮向内折叠、前方双轮向后收起。",
        "加力涡扇","M53-P2 装在机身内，两个侧进气口通往一台发动机。座舱右屏的转速、排温、油量和流量跟随当前飞行状态。机腹前后两对挂座装米卡雷达型，两翼各有一个魔术二型挂位。",
        "RDY","多模式雷达","机鼻内雷达以通用扫描模型演示。座舱中上方的显示器呈现航迹，下方三屏分别显示飞行姿态、航向和动力读数。显示布局参考同系列资料。"],
    "H-6N":[
        "西安 · 轰-6N  55334","双发远程轰炸机",
        "机首受油管越过黑色雷达罩。前风挡分成数块窄窗。机翼根部包着发动机，后缘的长整流罩容纳双轴主轮架。收轮时可以观察轮梁和支柱的相对转动。",
        "低涵道比涡扇","本机采用两台 D-30KP-2 的拟合动力表。两侧风扇各自响应转速。机长与副驾驶面前都能看到两台发动机的转速、排温和流量。",
        "机鼻雷达","通用示意","机首雷达罩内安装展示用扫描机构。该批次的具体设备型号、内部布置和显示内容尚未核实。驾驶席按导航构型开放。"],
    "Lightning-F6":[
        "英国电气 · 闪电 F.6  XR728","双发截击机",
        "从机尾看，两台发动机上下排列。从侧面看，机腹隆起的大油箱终止于两片斜腹鳍，受油管从左翼根向前伸出。主轮向外、向后收，收起时轮胎转到近乎水平。前轮随接地运动偏转，左右主轮分别制动。",
        "加力涡喷","下方一号发动机装得靠前，尾管较长。上方二号发动机靠后。两台发动机分别计算转速、推力和燃油流量，座舱里两列小表可一起对照。",
        "AI.23 系列","机鼻进气锥","锥体外侧留出环形进气口。展台呈现机头外形和仪表遮光罩，具体电子设备批次待核实。"],
    "B-52H":[
        "波音 · 同温层堡垒","八发远程轰炸机",
        "每侧机翼下有两个双发吊舱。四组双轮主架分列机身前后两侧，外翼各有一个辅助轮。落地时观察主轮偏转和外翼挠度。右侧与左侧的七块上翼面扰流板分别偏转以改变滚转。",
        "低涵道比涡扇","机翼上四处吊点承受八台 TF33 的重量与推力。靠外的发动机离重心更远，相同推力差通常能产生更大的偏航力矩。",
        "机鼻雷达","服役构型有变化","不同年代的机头设备和天线配置有变化。本项目按 TF33 动力的 H 型展示，未将后续换发与改装设备直接并入。"],
    "Trident-1E":[
        "霍克·西德利 · 256 号","三发窄体客机",
        "两台发动机位于后机身两侧，第三台藏在尾段内。中间发动机的进气口在垂尾前缘下方，水平尾翼则安装在垂尾顶部。",
        "低涵道比涡扇","三台斯贝 511-5 共用同一套性能表。左右发动机直接通过短舱进气，中间发动机通过弯曲的进气通道供气，安装位置和推力线各自独立。",
        "机载气象雷达","民航气象观测","雷达罩位于机鼻。该架飞机的具体设备清单仍待核实，手册链接到气象雷达原理。"],
    "Tu-154":[
        "图波列夫 · 图-154M  RA-85684","三发中程客机",
        "从侧后方观察伊日马号的 T 形尾翼和三台尾置发动机。主轮架每侧有三根轮轴，收起时分别转入机翼后缘的长整流罩。",
        "低涵道比涡扇","左右发动机装在机身外侧，中央发动机经垂尾根部的进气道吸气。图-154M 在模拟中使用三台 D30KU154-II 的动力表。",
        "机载气象雷达","民航气象观测","机头装有气象雷达罩。当前 AI 客机没有独立雷达显示器，具体设备批次仍待核实。"],
    "A340-313":[
        "空客 · A340-313  D-AIGO","四发远程宽体客机",
        "全机 12 条轮胎分属 4 条支柱。左右主轮梁各有前后两轴，悬空时后轴下垂，承重后回平。机腹中央的双轮支柱参与承重，无机轮刹车。减震行程和阻尼为模拟拟合。",
        "高涵道比涡扇","四台 CFM56 分列两翼。外侧发动机离中线更远，相同的推力变化会产生更大的偏航力矩。",
        "机载气象雷达","民航气象观测","机头天线用于观察降水区，具体设备随运营方选装变化。当前 AI 客机没有独立的气象雷达显示器。"]
}
static func description(code:String,info:Dictionary)->Array:
    return MODELS.get(code,[str(info.name),"机体资料","拖动机体，从不同角度观察布局和翼面。",
        "动力装置","参数来自当前机型的推进模型。","待核实","设备资料","尚未录入该型的雷达配置。"])

static func keywords(code:String,info:Dictionary)->String:
    var d:=description(code,info)
    var photo:=PHOTO.description(code)
    var terms:=PackedStringArray()
    if code=="B737-800":terms.append("737 NG 737NG Next-Generation 737 737-800BCF")
    for lang in ["caption","caption_tw","caption_en"]:terms.append(photo.get(lang,""))
    for text in ARTICLE.FORM.get(code,[]):terms.append(text)
    return " ".join(terms)+" 发动机 雷达 救生 弹射座椅 翼展 内油 接地 着陆 轮载 试算 结构 损坏 "+" ".join(d)+" "+str(info.engines[0].id)+" "+ARCHIVE.keywords(code)

func setup(code:String,a:Dictionary,runtime:RefCounted,pilot:bool,related:Dictionary,back:bool,display:int,stores:Dictionary={},weights:Array=[],data_root:="",feeds:Array=[])->void:
    name="AircraftGuide"
    scene_aircraft=true
    experiment_root=data_root
    var d:=description(code,a)
    performance.setup(a,0.)
    open_view(LABELS.full_name(code,a.name),"机体图鉴    /    "+("可驾驶" if pilot else "AI")+"    /    "+d[1],"%d × %s    /    %s"%[a.engine_count,LABELS.engine_name(a.engines[0].id),d[3]],back)
    stage.name="GuideStage"
    var seat:Dictionary={}
    links=related
    if stage.inspect(runtime,{"loadout":3},code,0,a,"guide"):
        seat=stage.frame.get("seat",{})
        var modes:=[]
        for id in RIG.WIKI_MODES:modes.append([RIG.MODES[id],RIG.MODE_ICONS[id]])
        bind_model(stage.rig,modes,Vector2(-1.21,.29))
        _set_view(maxi(0,RIG.WIKI_MODES.find(display)))
    else:hint.text="模型载入失败"
    var e:Dictionary=a.engines[0]
    var map:Dictionary=PERFORMANCE.maps.get(e.id,{})
    var thrust:=float(map.get("thrust_n",0.))*.001
    var fueled:=float(a.mass_empty_equipped_kg)+float(a.fuel_capacity_kg)
    var wing_span:float=a.span_m
    var area:float=a.area_m2
    var count:=int(a.engine_count)
    var unit:="%.1f kN"%thrust if thrust>0. else "—"
    var total:="%.1f kN"%(thrust*count) if thrust>0. else "—"
    var load_ratio:="%.2f"%(thrust*count*1000./(fueled*9.80665)) if thrust>0. else "—"
    var power_note:="加力" if e.aug else "额定"
    var sensor:="机头雷达罩"
    if code in ["J-12","F-5A"]:sensor="无火控天线"
    elif code in ["J-7G","J-8I"]:sensor="机头中央锥"
    var related_power:=["power","发动机","%d × %s"%[count,LABELS.engine_name(e.id)]]
    if links.has(2):related_power.append("wiki/"+links[2])
    var grade=preload("res://simulation_grade.gd")
    var intro:=ARTICLE.recognition(code)
    sections=[
        [intro if not intro.is_empty() else d[2],[
            ["expand-all","机长","%.2f m"%a.length_m],["plane","翼展","%.2f m"%wing_span],["layers","翼面积","%.2f m²"%area],
            related_power,["opacity","机内燃油","%d kg"%a.fuel_capacity_kg,"wiki/fuel"],["activity","设计正过载","%.1f g"%a.limit_g,"wiki/load"]],""],
        ["满内油质量按装备空重加机内燃油计算，不含外挂。翼载和推重比都使用这一质量。",[
            ["cube","装备空重","%d kg"%a.mass_empty_equipped_kg],["opacity","满内油质量","%d kg"%fueled],
            ["layers","满油翼载","%.1f kg/m²"%(fueled/area),"wiki/mass"],["plane","展弦比","%.2f"%(wing_span*wing_span/area)],
            ["windy","参考弦长","%.2f m"%a.chord_m],["activity","临界迎角","%.1f°"%a.critical_aoa_deg,"wiki/aoa"],
            ["settings--adjust","襟翼最大偏角","%.1f°"%a.full_flap_deg],
            ["power","满油静推重比",load_ratio]],
            str(grade.level(code))+"    ·    "+str(grade.detail(code))],
        [d[4],[
            ["power","发动机型号",LABELS.engine_name(e.id)],["windy","动力类型",d[3],"wiki/"+("turbojet" if "涡喷" in d[3] else "turbofan" if "涡扇" in d[3] else "thrust")],["cube","装机数量","%d 台"%count],
            ["activity","单台"+power_note+"推力",unit],["analytics","全机静推力",total],["chart--line","满油静推重比",load_ratio]],
            "推力取自模拟器海平面静推力表。实际飞行中，空气密度、速度、进气状态和转速都会改变推力。"],
        [d[7],[
            ["connection-signal","雷达配置",d[5]],["grid","类别",d[6]],["location","天线位置",sensor],
            ["grid","雷达原理","雷达与回波","wiki/radar"],["link","信号处理","接触点与航迹","wiki/track"],["power","供电","电源与母线","wiki/electric"]],
            "模拟采用通用扫描与航迹模型，供电和设备损伤会影响工作状态。未逐批次复现雷达波形和处理器。" if pilot and not (code=="J-12" or a.role=="liner") else "光学分划用于目视观察，本机没有雷达扫描页面。" if code=="J-12" else "民航气象数据与照明按飞行环境更新。" if a.role=="liner" else "AI 飞行逻辑和实机设备分开建模，机型资料仅描述对应的实机配置。"]
    ]
    if code=="Mirage-2000-5":
        sections[1][1].append(["windy","纵向操纵","升降副翼"])
    if code=="J-10A":
        sections[1][1].append(["windy","纵向操纵","全动鸭翼","wiki/canard"])
    if e.get("paired",false):
        var supports:Array=stage.frame.get("own",{}).get("legs",[])
        if not supports.is_empty():
            sections[1][1].append(["layers","承重支柱",BOOK.words("%d 条，双轮","%d 條，雙輪","%d twin-wheel legs")%supports.size(),"wiki/gear"])
        sections[2][1][2][2]=BOOK.words("%d 台","%d 臺","%d")%count
        sections[2][1].append_array([
            ["power","单台额定轴功率","%.2f MW"%(float(e.rated_kw)*.001)],
            ["renew","额定桨转速","%d r/min"%int(e.rpm)],
            ["expand-all","桨盘直径","%.2f m"%float(e.diameter)],
            ["layers","每台前后两排",BOOK.words("%d + %d 片","%d + %d 片","%d + %d")%[int(e.blades)/2,int(e.blades)/2]]])
        sections[2][2]="静推力是两排桨在同一流管内的合力。试算页按额定转速查表，飞行中的转速和桨距会随轴功率、空速和负载变化。"
        sections[3][1][2][2]="具体布置待核实"
    if not seat.is_empty():
        var study:=ARTICLE.STUDIES.study("seat-"+code,LABELS.locale)
        var detail:String=study[1] if not study.is_empty() else BOOK.words(
            "座椅由导轨约束，离轨后由稳定伞控制姿态，主伞承担乘员重量。",
            "座椅由導軌約束，離軌後由穩定傘控制姿態，主傘承擔乘員重量。",
            "Rails guide the seat, drogues stabilise it and the main canopy supports the occupant.")
        sections.append([detail,[
            ["pilot","座椅参考",seat.label],["cube","座椅质量","%.0f kg"%seat.mass],
            ["arrow--up-right","离轨速度","%.1f m/s"%seat.rail],["power","助推时长","%.3f s"%seat.boost if seat.boost>0. else BOOK.words("无","無","None")],
            ["layers","伞面面积","%.1f m²"%seat.canopy],["expand-all","伞绳长度","%.1f m"%seat.lines]],
            BOOK.words("弹射包线取决于高度、空速、姿态和舱盖净空。所列数值为模拟拟合，未取得该批次完整的实机救生包线。",
                "彈射包線取決於高度、空速、姿態和艙蓋淨空。所列數值為模擬擬合，未取得該批次完整的實機救生包線。",
                "Height, speed, attitude and clearance affect the escape envelope. These figures are estimates. The full envelope for this batch is unverified.")])
        if links.has(4):sections[4][1][0].append("wiki/"+links[4])
    elif a.has("crew_eyes"):
        sections.append(["驾驶员和领航员分别在上、下两层。机组成员按各自座位所在处的受力和舱内状态记录过载与伤情。",[
            ["pilot","机组控制","AI"],["plane","机型类别",d[1]],["pilot","模拟机组",BOOK.words("%d 人","%d 人","%d")%(a.crew_eyes.size()+1)],["power","座椅","固定座椅"]]])
    else:
        sections.append(["客机通过舱门和应急出口组织撤离，驾驶舱使用固定座椅。" if a.role=="liner" else "该机型当前作为 AI 机展示，未接入独立的座椅弹射过程。",[
            ["pilot","机组控制","飞行员" if pilot else "AI"],["plane","机型类别",d[1]],["power","弹射模拟","不适用" if a.role=="liner" else "未接入"]]])
    _translated_sections(code,a,count,e.id,seat)
    if code=="An-22":_antei_text()
    if code=="Su-15TM":_flagon_text(count)
    titles.assign(TITLES)
    symbols.assign(SYMBOLS)
    if not stores.is_empty() or not feeds.is_empty():
        var choices:=[]
        for feed in feeds:
            var count_text:=BOOK.words("前射机炮  /  %d 发","前射機炮  /  %d 發","Forward gun  /  %d rounds")%int(feed.rounds)
            choices.append(["activity",count_text,str(feed.name)])
        for kind in stores:
            var slots:=LABELS.station_list(stores[kind])
            var mass:="%.1f kg"%weights[kind] if kind<weights.size() else "暂无质量"
            var basis:=LABELS.store_basis(code,kind)
            if not basis.is_empty():mass+="    /    "+basis
            choices.append(["cube",mass+"    /    挂点 "+slots,LABELS.store_title(kind,true),"load/"+str(kind)])
        var load_tab:=add_tab("挂载","grid",BOOK.words("点选外挂型号查看单件展台。机炮按供弹组分列，外挂质量和挂点来自本机的装配表。",
            "點選型號查看單件展臺。掛點編號和單件質量取自本機型的配置表。","Choose an item to inspect it. Station numbers and masses come from this aircraft’s configuration."),choices,
            BOOK.words("可用组合还受左右联动与对称安装限制。","可用組合還受左右聯動與對稱安裝限制。","Some stations must be used in pairs.") if not LABELS.TEST_FITS.has(code) else
            preload("res://ui_language.gd").text("该型未服役。表中按 %d 年可用弹种推断，试射记录另列。")%int(LABELS.TEST_FITS[code].year))
        service_options=stores
        service_tab=load_tab
        if code=="Su-15TM":
            sections[load_tab][2]+="\n"+BOOK.words(
                "历史挂载　R‑98M 在 1973 年完成国家试验，1975 年正式采用。常见搭配是左翼红外型 R‑98MT 和右翼半主动雷达型 R‑98MR。两型尚未实装，外侧挂位的练习弹只供试验。",
                "歷史掛載　R‑98M 在 1973 年完成國家試驗，1975 年正式採用。常見搭配是左翼紅外型 R‑98MT 和右翼半主動雷達型 R‑98MR。兩型尚未實裝，外側掛位的練習彈只供試驗。",
                "R-98M trials concluded in 1973. Formal adoption followed in 1975. A typical pair had an infrared R-98MT on the left and a semi-active radar R-98MR on the right. Both variants remain absent. The outer practice stores are for exercises only.")
        elif code=="F-15C":
            sections[load_tab][2]+="\n"+BOOK.words("翼下导轨可装响尾蛇或 AMRAAM。四个机腹挂位可装麻雀或 AMRAAM。","翼下導軌可裝響尾蛇或 AMRAAM。四個機腹掛位可裝麻雀或 AMRAAM。","Wing rails carry Sidewinders or AMRAAMs. The four fuselage launchers carry Sparrows or AMRAAMs.")
    if not performance.engines.is_empty():
        custom[add_tab("试算","chart--line","")]=_compute_panel
    if not experiment_root.is_empty() and is_instance_valid(stage.rig):
        custom[add_tab("接地","activity","")]=_landing_panel
    if pilot and is_instance_valid(stage.rig) and is_instance_valid(stage.rig.flight_deck):
        var detail:=BOOK.words("点「仪表」看中央面板，或拖动视线检查侧台和后方视野。","點「儀表」看中央面板，或拖動視線查看側臺和後方視野。",
            "Select the instrument view for the main panel. Drag to look along the consoles and behind the seat.")
        if a.role=="liner":detail=BOOK.words("从机长席查看主飞行仪表和中央操纵台。","從機長席查看主飛行儀表和中央操縱臺。","The captain’s seat faces the primary flight instruments, with the centre pedestal on the right.")
        interior_index=add_tab("内饰","view",detail,[["pilot","驾驶席",LABELS.title(code)],["view","观察角度","前方 · 仪表 · 左右侧"]])
    if not feeds.is_empty() and is_instance_valid(stage.rig) and ClassDB.class_exists("FlightMagazine"):
        feed_count=feeds.size()
        gun_tab=add_tab("机炮","activity","")
        custom[gun_tab]=_gun_panel
    _finish_aircraft(code)

func _translated_sections(code:String,a:Dictionary,count:int,engine_id:String,seat:Dictionary)->void:
    if LABELS.locale=="zh_CN":return
    for section in sections:
        for row in section[1]:
            row[1]=ARTICLE.term(row[1])
            row[2]=BOOK.subject(ARTICLE.term(row[2]))
    if LABELS.locale=="zh_TW":return
    var stories=preload("res://equipment_stories.gd")
    sections[1][0]="Wing loading and thrust-to-weight ratio use equipped empty mass plus full internal fuel, without external stores."
    sections[2][0]=stories.intro("engine-"+engine_id,LABELS.locale,sections[2][0])
    sections[2][1][2][2]=str(count)
    sections[2][2]="The table gives static thrust at sea level. Airspeed, density, inlet flow and rotor speed affect thrust in flight."
    sections[3][0]=stories.fit_text("sensor-"+code,LABELS.locale,sections[3][0])
    sections[3][2]="The simulator uses a shared display model. Available power and equipment damage affect its operation."
    if a.role=="liner":sections[3][2]="Weather and light follow the flight environment."
    elif code in ["J-12","F-5A","An-22"]:sections[3][2]=""
    if not seat.is_empty():return
    if a.role=="liner":
        sections[4][0]="The flight deck has fixed seats. Airliners use doors and emergency exits for evacuation."
    elif code!="An-22":
        sections[4][0]="The simulator does not model independent seat ejection on this AI aircraft."

func _flagon_text(count:int)->void:
    sections[1][1].append_array([
        ["layers","气动布局","双三角翼"],["windy","内外翼前缘后掠","60° / 45°"],
        ["settings--adjust","增升装置","吹气襟翼"],["plane","控制方式","全动平尾"],
        ["expand-all","前轮","2 × 620 × 180 mm"],["expand-all","主轮","2 × 880 × 230 mm"]])
    sections[2][1].append(["layers","进气调节","三段斜板","wiki/inlet"])
    sections[2][1][2][2]=BOOK.words("%d 台","%d 臺","%d")%count
    sections[0][2]=BOOK.words(str(sections[0][2])+" 模拟内油取 5,010 kg。红 16 号的仪表批次和后视装置缺少完整记录，按同型资料拟合。",
        "模擬內油取 5,010 kg。紅 16 號的儀表批次和後視裝置缺少完整記錄，按同型資料擬合。",
        "The model carries 5,010 kg of internal fuel. The panel and rear-view assembly use type references where individual records are missing.")
    if LABELS.locale=="zh_CN":return
    sections[1][0]=BOOK.words("","滿油質量等於裝備空重加機內燃油。前支柱比主支柱長，停放時機鼻略微抬起。",
        "Full fuel mass includes the equipped aircraft and its internal fuel. The long nose leg gives a slight nose-up stance on the ground.")
    sections[2][0]=BOOK.words("","兩臺 R-13-300 並排安裝。襟翼放下時，壓氣機可向同側翼面供氣。",
        "The R-13-300 turbojets sit side by side. When the flaps extend, each compressor can supply air to the wing on its own side.")
    sections[2][2]=BOOK.words("","表中推力為模擬海平面靜推力。高空和高速下的推力會改變。","The table uses simulated static thrust at sea level. Airspeed and altitude change it in flight.")
    sections[3][0]=BOOK.words("","圓形顯示器在儀表板上方，反射玻璃只顯示光學分劃。","A circular display sits above the main panel. The reflector glass carries a simple illuminated reticle.")
    sections[3][2]=BOOK.words("","顯示採用遊戲通用感測器。","The display uses the simulator’s existing sensor model.")

func _antei_text()->void:
    if LABELS.locale=="zh_CN":return
    sections[0][2]=BOOK.words("","數值來自模擬機。展品未加掛外物。","The figures describe the unloaded simulator model.")
    sections[1][0]=BOOK.words("","滿油質量等於裝備空重加機內燃油。翼載和推重比都以此計算。",
        "Wing loading and thrust-to-weight ratio use equipped empty mass plus full internal fuel.")
    sections[2][0]=BOOK.words("","每臺 NK-12MA 透過同一具減速器帶動前後兩副四葉槳。兩排葉片轉向相反。",
        "Each NK-12MA drives two four-bladed propellers through one gearbox. The two rows turn in opposite directions.")
    sections[2][2]=BOOK.words("","靜推力取兩排槳在同一股氣流中產生的合力。飛行中的轉速和槳距會隨軸功率、空速和負載變化。",
        "Static thrust combines both rows in one stream of air. In flight, shaft power, airspeed and load affect speed and pitch.")
    sections[3][0]=BOOK.words("","UR-09307 的完整航電配置待查。模擬機未裝對空射控雷達。",
        "The exact avionics fit of UR-09307 remains unconfirmed. The simulator has no airborne fire-control radar on this aircraft.")
    sections[3][2]=BOOK.words("","此頁描述實機設備的類別。","This page describes the broad role of the equipment.")
    sections[4][0]=BOOK.words("","駕駛員在上層，領航員在下層。模擬器按每個座位的受力和艙內狀態記錄傷情。",
        "The pilots sit above the navigator. Loads and cabin conditions at each seat determine injuries.")

func _gun_panel()->float:
    gun_lab=GUNS.new()
    C.place(panel,gun_lab,20.,11.,span-57.,12.)
    var h:=gun_lab.setup(story_code,gun_state)
    gun_lab.size.y=h
    if h<=0.:return _paragraph(C.UI.text("未安装"),9.)
    gun_lab.focus_changed.connect(_focus_port)
    if not is_instance_valid(port_marker):
        port_marker=Control.new()
        port_marker.name="GunIndicator"
        port_marker.mouse_filter=MOUSE_FILTER_IGNORE
        C.full(model_view,port_marker)
        port_marker.draw.connect(_mark_port)
    gun_lab.sampled.connect(port_marker.queue_redraw)
    if not gun_view:
        full_orbit=Vector3(yaw,tilt,scale_view)
        full_preset=preset_index
        gun_view=true
    port_marker.show()
    _focus_port(int(gun_state.index))
    if gun_state.get("study",false):
        gun_lab.hide()
        gun_lab.set_process(false)
        round_study=COUPON.new()
        C.place(panel,round_study,20.,11.,span-57.,12.)
        var height:=round_study.setup(gun_state)
        round_study.size.y=height
        round_study.close.connect(_toggle_coupon.bind(false))
        var description:=C.UI.text("拖动时间轴查看受力顺序。右侧合计整次接触，计入材料、弹体、空气和离开试片的能量。")
        var y_:=_paragraph(description,height+17.,true)
        return _paragraph(C.UI.text("试片借用游戏中的截面参数。破片和传热为模拟拟合，不能换算成实弹穿透能力。"),y_+2.,true)+10.
    var inspect:=C.button(gun_lab,"弹种对照",0.,h-34.,gun_lab.timeline.position.x-7.,31.,
        _toggle_coupon.bind(true),"secondary","",14)
    inspect.name="TryRound"
    var note:=C.UI.text("点选供弹组查看炮口。按住试射键，观察各组的余弹和散热。电源图标能单独断开一组供弹。展台独立计数，不影响飞行计划。")
    var reached:=_paragraph(note,h+16.,true)
    var limit:=C.UI.text("标记对应游戏的弹丸起点。热负荷为相对读数。炮口位置按模型拟合，缺少同型资料时沿用共用布置。")
    reached=_paragraph(limit,reached+2.,true)
    if story_code=="J-10A":
        reached=_paragraph(BOOK.words(
            "GSh‑23 于 1965 年服役，两根炮管交替工作。歼‑10A 按同族的国产 23‑3 型展示。循环率按整门炮计算。试片使用 23 × 115 mm 弹族的示例弹重，实际弹带配置仍待核对。",
            "GSh‑23 於 1965 年服役，兩根炮管交替工作。殲‑10A 按同族的國產 23‑3 型展示。循環率按整門炮計算。試片使用 23 × 115 mm 彈族的示例彈重，實際彈帶配置仍待核對。",
            "The GSh‑23 entered service in 1965. Its barrels alternate. The J‑10A depicts the related Chinese Type 23‑3. The rate is for both barrels together. The trial uses a representative mass from the 23 × 115 mm family. The installed belt remains unverified."),reached+2.,true)
    return reached+10.

func _toggle_coupon(enable:bool)->void:
    if not gun_view or current!=gun_tab:return
    if is_instance_valid(gun_lab):gun_lab.release()
    gun_state.study=enable
    _clear_table()
    panel.custom_minimum_size.y=_gun_panel()

func _port_link(index:int)->void:
    if not gun_state.is_empty():gun_state.study=false
    show_section(gun_tab)
    if is_instance_valid(gun_lab):gun_lab.select(index)

func _focus_port(index:int)->void:
    if not gun_view or index<0 or index>=gun_state.guns.size():return
    var point:Vector3=gun_state.guns[index].muzzle
    var side:float=signf(point.x) if point.x!=0. else -1.
    yaw=side*.92
    tilt=-.43 if point.y<0. else .48
    if story_code=="F-20":tilt=.69
    if story_code=="MiG-29A":tilt=1.12
    if story_code=="F-15C":tilt=.74
    if story_code=="F-CK-1A":tilt=.37
    if story_code=="J-10A":tilt=-.99
    scale_view=1.
    _presets(-1)
    _position()

func _mark_port()->void:
    if not gun_view or not is_instance_valid(gun_lab) or not is_instance_valid(stage.rig):return
    var current_gun:Dictionary=gun_state.guns[gun_state.index]
    var spot:Vector3=stage.rig.global_transform*Vector3(current_gun.muzzle)
    var p:=camera.unproject_position(spot)*port_marker.size/Vector2(stage.size)
    var delta:Vector3=stage.rig.global_transform.basis*Vector3(current_gun.halfSpacing)
    var ink:=C.TRAJECTORY
    var hot:=false
    var pulses:PackedVector2Array=gun_state.pulses
    for i in range(pulses.size()-1,-1,-1):
        if float(gun_state.meter.time)-pulses[i].x>.06:break
        if int(pulses[i].y)==gun_state.index:hot=true;break
    var label:String=gun_state.guns[gun_state.index].title
    var hand:=Vector2(55.,-48.)
    if p.x>port_marker.size.x*.61:hand.x=-hand.x
    var w:=minf(257.,C.font(2).get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+25.)
    var corner:=p+hand-Vector2(w if hand.x<0. else 0.,30.)
    var box:=Rect2(corner,Vector2(w,30.))
    var pair:=delta.length_squared()>.000001
    var last:=1-int(gun_state.meter.feeds[gun_state.index].nextBarrel)
    var radius:=7. if pair else 12.
    port_marker.draw_line(p+hand.normalized()*(radius+1.),p+hand,ink,1.6,true)
    for i in (2 if pair else 1):
        var point:=camera.unproject_position(spot+delta*(-1. if not i else 1.))*port_marker.size/Vector2(stage.size)
        port_marker.draw_circle(point,radius,Color(C.CANVAS,.82),false,4.,true)
        port_marker.draw_circle(point,radius,ink,false,1.8,true)
        if hot and (not pair or i==last):port_marker.draw_circle(point,radius*.43,ink)
    port_marker.draw_rect(box,Color(C.BASE,.92))
    port_marker.draw_rect(Rect2(box.position,Vector2(3.,30.)),ink)
    port_marker.draw_string(C.font(2),corner+Vector2(12.,21.),label,HORIZONTAL_ALIGNMENT_LEFT,w-20.,15,C.INK)

func _position()->void:
    if not gun_view or interior or gun_state.is_empty():
        super._position()
        return
    var spot:Vector3=stage.rig.global_transform*Vector3(gun_state.guns[gun_state.index].muzzle)
    var arm:=Vector3(sin(yaw)*cos(tilt),sin(tilt),-cos(yaw)*cos(tilt))
    camera.look_at_from_position(spot+arm*11.,spot,Vector3.UP)
    var height:=1.46 if story_code in ["F-15C","MiG-29A","J-10A"] else 1.16
    camera.set_orthogonal(maxf(.02,height*scale_view),.005,38.)
    camera.force_update_transform()
    magnification.text="%d%%"%roundi(100./scale_view)
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE
    if is_instance_valid(port_marker):port_marker.queue_redraw()

func _reset_view()->void:
    if gun_view:_focus_port(int(gun_state.index))
    else:super._reset_view()

func show_section(which:int)->void:
    if gun_view and which!=gun_tab:
        gun_view=false
        if is_instance_valid(gun_lab):gun_lab.release()
        if is_instance_valid(port_marker):port_marker.hide()
        yaw=full_orbit.x
        tilt=full_orbit.y
        scale_view=full_orbit.z
        _presets(full_preset)
        _position()
    super.show_section(which)

func _section(which:int,y:float)->float:
    var end:=super._section(which,y)
    if which==service_tab:
        for k in feed_count:
            var label:=panel.get_node_or_null("SpecValue"+str(k)) as Label
            if not label:continue
            var link:=BOOK.link(panel,label.text,label.position.x,label.position.y,label.size.x-4.,_port_link.bind(k))
            link.name="OpenFeed"+str(k)
            link.size.y=label.size.y
            label.hide()
        return SERVICE.table(panel,span,end,story_code,0,service_options,follow.emit)
    return end

func _finish_aircraft(code:String)->void:
    story_code=code
    finish(ARCHIVE.aircraft(code,LABELS.locale))

func _still()->Texture2D:
    return PHOTO.texture(story_code)

func _story(y:=14.)->float:
    if not ARTICLE.FORM.has(story_code):return super._story(y)
    # Keep the uncut aspect ratio and use the actual measured caption
    # height. The first two paragraphs wrap alongside the photo on desktop.
    var available:=span-58.
    var col:=20.
    var bottom:=y
    var tex:=_still()
    if tex!=null:
        var wide:=available>=710.
        var w:=minf(416.,available*.41) if wide else minf(available,368.)
        var h:=w*tex.get_height()/float(tex.get_width())
        var x:=20. if wide else 20.+(available-w)*.5
        var picture:=TextureRect.new()
        picture.name="HistoryStill"
        picture.texture=tex
        picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        picture.mouse_filter=MOUSE_FILTER_IGNORE
        C.place(panel,picture,x,y,w,h)
        var caption:=PHOTO.legend(1,PHOTO.caption(story_code))+"\n"+PHOTO.credit(story_code)
        bottom=BOOK.paragraph(panel,caption,x,y+h+8.,w,15,C.MUTED,heights)+14.
        heights.back().name="HistoryCaption"
        if wide:col+=w+26.
        else:y=bottom
    else:
        y=BOOK.paragraph(panel,BOOK.words("尚未收录获准使用的照片。","尚未收錄獲准使用的照片。",
            "No licensed photograph available."),col,y,available,15,C.MUTED,heights)+14.
        heights.back().name="HistoryCaption"
    for i in history.size():
        if i==2:
            y=maxf(y,bottom)
            col=20.
        var row:Array=history[i]
        var reference:=i+1==history.size()
        var width:=available-(col-20.)
        if i>0:
            C.divider(panel,col,y,width)
            y+=12.
        y=BOOK.paragraph(panel,row[0],col,y,width,16 if reference else 18,C.PALE,heights)
        heights.back().name="HistoryTitle"+str(i)
        y=BOOK.paragraph(panel,row[1],col,y+2.,width,15 if reference else 17,C.MUTED if reference else C.INK,heights)
        heights.back().name="HistoryText"+str(i)
        y+=14.
    return maxf(y,bottom)

func _landing_panel()->float:
    landing=LANDING.new()
    var height:=clampf(data_h-47.,186.,219.)
    C.place(panel,landing,20.,0.,span-57.,height)
    landing.open(stage,experiment_root,landing_state)
    return _paragraph("从离地 6 m、抬头 4° 开始，真空速以 %s 显示，下沉速度以 m/s 计。总轮载为各轮支撑力之和，每秒取样 40 次，短时尖峰可能落在采样间隔内。颜色较淡的曲线表示上一次试验。"%SPD.unit(story_code),height+1.,true)+11.

func _compute_panel()->float:
    lab_readings.clear()
    lab_sliders.clear()
    var params:=[["altitude","海拔","%.0f m",0.,12000.,100.],["speed","真空速","",40.,420.,5.],
        ["fuel","机内燃油","%.0f %%",0.,100.,1.],["load","法向载荷","%.1f g",.5,minf(9.,performance.a.limit_g),.1]]
    var col:=(span-56.)*.25
    for i in params.size():
        var item:Array=params[i]
        var key:String=item[0]
        var x:=20.+col*i
        C.label(panel,item[1],x,6.,col*.5,31.,15,C.MUTED)
        var readout:=C.label(panel,"",x+col*.45,6.,col*.55-14.,31.,16,C.PALE,2)
        readout.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        var slider:=HSlider.new()
        slider.min_value=item[3]
        slider.max_value=item[4]
        slider.step=item[5]
        slider.value=lab_values[key]
        slider.name="Lab"+key.capitalize()
        slider.tooltip_text=item[1]
        lab_sliders[key]=slider
        readout.text=SPD.format_speed(slider.value,story_code) if key=="speed" else item[2]%slider.value
        slider.value_changed.connect(func(value:float):
            lab_values[key]=value
            readout.text=SPD.format_speed(value,story_code) if key=="speed" else item[2]%value
            _compute())
        C.place(panel,slider,x,35.,col-16.,31.)
    C.divider(panel,20.,70.,span-70.)
    var titles:=["动压","所需升力系数","总温估计","参考推力","阻力估计","剩余功率 / 重量"]
    var width:=(span-56.)/3.
    for i in titles.size():
        var x:=20.+width*(i%3)
        var y:=76.+(i/3)*39.
        C.label(panel,titles[i],x,y,width*.52,34.,15,C.MUTED)
        var value:=C.label(panel,"",x+width*.48,y,width*.52-15.,34.,16,C.INK,2)
        value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        lab_readings[i]=value
    C.divider(panel,20.,154.,span-70.)
    _compute()
    return _paragraph("按标准大气和无外挂构型估算，推力按发动机表取值。总温是气流完全减速时的估计值，不能当作蒙皮温度。超出参考升力范围时不显示剩余功率。",162.,true)+10.

func _compute()->void:
    performance.update(lab_values.fuel*.01)
    performance.air(lab_values.altitude)
    var speed:float=lab_values.speed
    var q:=.5*performance.density*speed*speed
    var weight:=performance.weight
    # At a given normal load, the lift needed is n W. The denominator in
    # specific excess power remains the actual aircraft weight.
    performance.weight=weight*float(lab_values.load)
    var cl:=performance.weight/(q*float(performance.a.area_m2))
    var point:=performance.point(speed)
    performance.weight=weight
    var recovery:=performance.temperature+speed*speed/(2.*1004.5)-273.15
    var values:=["%.2f kPa"%(q*.001),"%.3f"%cl,"%+.1f °C"%recovery,"%.1f kN"%(point.x*.001),
        "%.1f kN"%(point.y*.001) if is_finite(point.z) else "升力不足",
        "%+.1f m/s"%((point.x-point.y)*speed/weight) if is_finite(point.z) else "—"]
    for i in values.size():
        lab_readings[i].text=values[i]
        lab_readings[i].add_theme_color_override("font_color",C.WARN if not is_finite(point.z) and i>=4 else C.INK)

func save_reader()->Dictionary:
    var state:=super.save_reader()
    state["lab"]=lab_values.duplicate()
    state["landing"]=landing_state
    if not gun_state.is_empty():
        state["gun"]=gun_state
        state["full_port_view"]=full_orbit
        state["full_port_preset"]=full_preset
    return state

func restore_reader(saved:Dictionary)->void:
    if saved.has("lab"):lab_values=saved.lab.duplicate()
    if saved.has("landing"):landing_state=saved.landing
    if saved.has("gun"):gun_state=saved.gun
    super.restore_reader(saved)
    if gun_view and saved.has("full_port_view"):
        full_orbit=saved.full_port_view
        full_preset=saved.full_port_preset
