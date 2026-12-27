# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## The stand supplies the seat data. Dimensions, weights and thrust come
## from the flight model and its performance tables.
const C=preload("res://carbon.gd")
const PERFORMANCE=preload("res://performance.gd")
const TITLES:=["概览","机体","发动机","雷达","救生"]
const SYMBOLS:=["plane","cube","power","connection-signal","pilot"]
const MODELS:={
    "F-15C":[
        "麦道 · 鹰","双发制空战斗机",
        "从正面看，座舱和雷达罩夹在两侧高大的矩形进气口之间。转到机尾，双垂尾分立在发动机舱外侧，两片全动平尾一直伸到喷管后方。",
        "加力涡扇","左右发动机各有独立进气道和喷管。单侧推力下降时，剩余推力偏离中线，机头会向失去推力的一侧偏转。",
        "AN/APG-63 系列","脉冲多普勒","这里以机械扫描型为参考。服役期间各批次升级不同，座舱里的扫描线表示模拟搜索方位。"],
    "MiG-29A":[
        "米高扬 · 支点 A","双发前线战斗机",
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
        "这架改进型原型机有短小的机身、圆形机头进气口和大后掠机翼。轻量化让起飞重量很低，紧凑的机身也限制了内油和航电的空间。",
        "加力涡喷","单台涡喷-6B 安装在后机身，空气经机头进气口进入。缩短进气道和减少设备是这架小型原型机的布局特点。",
        "未装火控雷达","原型机","机头的圆形开口用来进气。前伸的细长探管用于采集气流参数，没有为大型机载搜索天线预留雷达罩。"],
    "A340-313":[
        "空客 · A340-313","四发远程宽体客机",
        "沿机翼前缘可以依次看到内外两组吊架。机腹中线还有一组主起落架，与左右主轮共同承担较大着陆重量。",
        "高涵道比涡扇","四台 CFM56 分列两翼。外侧发动机离中线更远，相同的推力变化会产生更大的偏航力矩。",
        "机载气象雷达","民航气象观测","机头天线用于观察降水区，具体设备随运营方选装变化。当前 AI 客机没有独立的气象雷达显示器。"]
}
static func description(code:String,info:Dictionary)->Array:
    return MODELS.get(code,[str(info.name),"机体资料","拖动机体，从不同角度观察布局和翼面。",
        "动力装置","参数来自当前机型的推进模型。","待核实","设备资料","尚未录入该型的雷达配置。"])

static func keywords(code:String,info:Dictionary)->String:
    var d:=description(code,info)
    return "发动机 雷达 救生 弹射座椅 翼展 内油 "+" ".join(d)+" "+str(info.engines[0].id)

signal follow(key:String)
var links:Dictionary={}
var sections:Array=[]
var tabs:Array[Button]=[]
var panel:Control
var current:=-1

func setup(code:String,a:Dictionary,seat:Dictionary,pilot:bool)->void:
    name="AircraftGuide"
    var d:=description(code,a)
    var e:Dictionary=a.engines[0]
    var map:Dictionary=PERFORMANCE.maps.get(e.id,{})
    var thrust:=float(map.get("thrust_n",0.))*.001
    var fueled:=float(a.mass_empty_equipped_kg)+float(a.fuel_capacity_kg)
    var span:float=a.span_m
    var area:float=a.area_m2
    var count:=int(a.engine_count)
    var unit:="%.1f kN"%thrust if thrust>0. else "—"
    var total:="%.1f kN"%(thrust*count) if thrust>0. else "—"
    var load_ratio:="%.2f"%(thrust*count*1000./(fueled*9.80665)) if thrust>0. else "—"
    var power_note:="加力" if e.aug else "额定"
    var sensor:="机头雷达罩"
    if code in ["J-12","F-5A"]:sensor="无火控天线"
    elif code=="J-7G":sensor="机头中央锥"
    sections=[
        [d[2],[
            ["expand-all","机长","%.2f m"%a.length_m],["plane","翼展","%.2f m"%span],["layers","翼面积","%.2f m²"%area],
            ["power","发动机","%d × %s"%[count,e.id]],["opacity","机内燃油","%d kg"%a.fuel_capacity_kg],["activity","设计正过载","%.1f g"%a.limit_g]]],
        ["满内油质量按装备空重加机内燃油计算，不含外挂。翼载和推重比都使用这一质量。",[
            ["cube","装备空重","%d kg"%a.mass_empty_equipped_kg],["opacity","满内油质量","%d kg"%fueled],
            ["layers","满油翼载","%.1f kg/m²"%(fueled/area)],["plane","展弦比","%.2f"%(span*span/area)],
            ["windy","参考弦长","%.2f m"%a.chord_m],["activity","临界迎角","%.1f°"%a.critical_aoa_deg],
            ["settings--adjust","襟翼最大偏角","%.1f°"%a.full_flap_deg],["renew","起落架行程时间","%.1f s"%a.gear_time_s],
            ["power","满油静推重比",load_ratio]]],
        [d[4],[
            ["power","发动机型号",e.id],["windy","动力类型",d[3]],["cube","装机数量","%d 台"%count],
            ["activity","单台"+power_note+"推力",unit],["analytics","全机静推力",total],["chart--line","满油静推重比",load_ratio]],
            "推力取自模拟器海平面静推力表。实际飞行中，空气密度、速度、进气状态和转速都会改变推力。"],
        [d[7],[
            ["connection-signal","雷达配置",d[5]],["grid","类别",d[6]],["location","天线位置",sensor]],
            "模拟采用通用扫描与航迹模型，供电和设备损伤会影响工作状态。未逐批次复现雷达波形和处理器。" if pilot else "AI 飞行逻辑和实机设备分开建模，机型资料仅描述对应的实机配置。"]
    ]
    if not seat.is_empty():
        sections.append(["连续按三次 J 或按住 Ctrl 连按三次 E。抛盖让出通道后，座椅沿导轨离开机体，火箭助推并稳定姿态，随后人椅分离、主伞充气。",[
            ["pilot","座椅参考",seat.label],["cube","座椅质量","%.0f kg"%seat.mass],
            ["arrow--up-right","离轨速度","%.1f m/s"%seat.rail],["power","助推时长","%.3f s"%seat.boost],
            ["layers","伞面面积","%.1f m²"%seat.canopy],["expand-all","伞绳长度","%.1f m"%seat.lines]],
            "数值均为游戏拟合。姿态、净空、气压和结构损伤共同影响结果，不能用作实机救生依据。"])
    else:
        sections.append(["客机通过舱门和应急出口组织撤离，驾驶舱使用固定座椅。" if a.role=="liner" else "该机型当前作为 AI 机展示，未接入独立的座椅弹射过程。",[
            ["pilot","机组控制","AI"],["plane","机型类别",d[1]],["power","弹射模拟","不适用" if a.role=="liner" else "未接入"]]])
    C.divider(self,0.,0.,size.x,size.y,Color("101720fa"))
    var w:=size.x/float(TITLES.size())
    for i in TITLES.size():
        var button:=C.button(self,TITLES[i],i*w,0.,w-2.,42.,show_section.bind(i),"dark",SYMBOLS[i],16)
        tabs.append(button)
    var scroll:=ScrollContainer.new()
    scroll.name="Specs"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(self,scroll,0.,44.,size.x,size.y-44.)
    panel=Control.new()
    panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(panel)
    show_section(0)

func _paragraph(note:String,y:float,small:=false)->float:
    var w:=size.x-57.
    var px:=14 if small else 17
    var h:=ceilf(C.font(0).get_multiline_string_size(note,HORIZONTAL_ALIGNMENT_LEFT,w-8.,px).y)+7.
    var text:=C.label(panel,note,20.,y,w,h,px,C.MUTED if small else C.INK)
    text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    h=maxf(h,(text.get_line_height()+text.get_theme_constant("line_spacing"))*text.get_line_count()+6.)
    text.size.y=h
    return y+h

func show_section(which:int)->void:
    if current==which:return
    current=which
    for i in tabs.size():C.skin(tabs[i],"selected" if i==which else "dark")
    for child in panel.get_children():panel.remove_child(child);child.queue_free()
    panel.get_parent().scroll_vertical=0
    var page:Array=sections[which]
    var y:=_paragraph(page[0],10.)+8.
    var cols:=3 if size.x>=755. else 2
    var w:=(size.x-54.)/cols
    for i:int in range(page[1].size()):
        var row:Array=page[1][i]
        var x:=20.+(i%cols)*w
        if i%cols==0:C.divider(panel,x,y,w*cols)
        var icon:=TextureRect.new()
        icon.texture=C.icon(row[0])
        icon.modulate=C.PALE
        icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
        icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        C.place(panel,icon,x,y+10.,18.,18.)
        C.label(panel,row[1],x+26.,y+3.,w-35.,30.,14,C.MUTED)
        var val:=str(row[2])
        var px:=clampi(floori(18.*(w-10.)/maxf(1.,C.font(2).get_string_size(val,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x)),13,18)
        if i==0 and links.has(which):
            var item:=C.button(panel,val,x,y+28.,w-12.,33.,follow.emit.bind("wiki/"+links[which]),"inline","arrow--up-right",mini(px,16))
            item.alignment=HORIZONTAL_ALIGNMENT_LEFT
            item.icon_alignment=HORIZONTAL_ALIGNMENT_RIGHT
            item.tooltip_text="查看独立词条    "+val
        else:
            C.label(panel,val,x,y+27.,w-7.,32.,px,C.INK,2)
        if (i+1)%cols==0 or i==page[1].size()-1:y+=64.
    if page.size()>2:y=_paragraph(page[2],y+5.,true)
    panel.custom_minimum_size.y=y+10.
