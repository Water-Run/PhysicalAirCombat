# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://wiki_model.gd"
const ARCHIVE=preload("res://wiki_history.gd")
const PERFORMANCE=preload("res://performance.gd")
const ENGINE=preload("res://engine_exhibit.gd")
const SCANNER=preload("res://scanner_exhibit.gd")
const SEAT=preload("res://seat_exhibit.gd")
const LABELS=preload("res://designations.gd")
var scanner:SCANNER
var radar_control:HSlider
var angle_text:Label
var sweep_phase:=0.
var sweep_active:=false
var sweep_button:Button
var test_rows:Array=[]
var rotor:Node3D
var rotor_angle:=0.
var turning:=false
var angle:Label
var rotor_control:HSlider
var turn_btn:Button
var sample_player:AudioStreamPlayer
var audition:Button
var sample_name:=""
var sample_condition:=""
var sample_label:Label
const AUDITION_SEP:=8

func _more_audio(root:String,model:String,aircraft:String,level:float)->void:
    if root.is_empty() or not model.is_valid_filename():return
    var path:=root.path_join("engine-samples").path_join(model+".ogg")
    if not FileAccess.file_exists(path):return
    var clip:=AudioStreamOggVorbis.load_from_file(path)
    if clip==null:return
    sample_player=AudioStreamPlayer.new()
    sample_player.name="EngineAudio"
    sample_player.stream=clip
    sample_player.volume_db=linear_to_db(maxf(level*.85,.00001))
    sample_player.max_polyphony=1
    sample_name=model
    sample_condition=BOOK.words("定功率 70% · 单台机外声场","定功率 70% · 單臺機外聲場","70% power · single engine, exterior") if aircraft in ["An-22","Tu-154","Trident-1E","A340-313","F-5A"] else BOOK.words("慢车 → 82% 油门 → 回收 · 单台机外声场","慢車 → 82% 油門 → 回收 · 單臺機外聲場","Idle → 82% throttle → idle · exterior")
    sample_condition=BOOK.words("模拟试听","模擬試聽","Simulated audio")+"    "+sample_condition
    add_child(sample_player)
    sample_player.finished.connect(_end_audio)
    audition=C.button(self,"",size.x-inset-controls_span,55.,maxf(24.,floorf(controls_span/3.)-3.),42.,_play_audio,"secondary","volume--up",15)
    audition.name="Audition"
    audition.focus_mode=Control.FOCUS_ALL
    audition.clip_text=true
    audition.add_theme_constant_override("h_separation",AUDITION_SEP)
    extra_action=audition
    sample_label=C.label(model_view,"",16.,8.,maxf(1.,model_view.size.x-32.),28.,14,C.INK)
    sample_label.mouse_filter=MOUSE_FILTER_PASS
    sample_label.clip_text=true
    sample_label.autowrap_mode=TextServer.AUTOWRAP_OFF
    sample_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    sample_label.name="AuditionCondition"
    if not resized.is_connected(_relayout_audio):resized.connect(_relayout_audio)
    if not model_view.resized.is_connected(_place_sample_label):model_view.resized.connect(_place_sample_label)
    _end_audio()

func _position()->void:
    super._position()
    _relayout_audio()

func _relayout_audio()->void:
    if not is_instance_valid(audition):return
    var playing:=is_instance_valid(sample_player) and sample_player.playing
    _style_audition(playing)
    _place_sample_label()

func _audition_texts()->Array[String]:
    return [BOOK.words("试听","試聽","Listen"),BOOK.words("停止","停止","Stop")]

func _icon_draw_width(tex:Texture2D)->float:
    if tex==null:return 0.
    var cap:=audition.get_theme_constant("icon_max_width")
    return minf(tex.get_width(),float(cap)) if cap>0 else tex.get_width()

func _audition_tip(playing:bool,texts:Array[String])->String:
    var action:=texts[1] if playing else texts[0]
    return action+("\n"+sample_condition if not sample_condition.is_empty() else "")

func _style_audition(playing:bool)->void:
    var texts:=_audition_texts()
    var vol:=C.icon("volume--up")
    var pause:=C.icon("pause")
    var font_:Font=audition.get_theme_font("font")
    if font_==null:font_=C.font()
    var px:=audition.get_theme_font_size("font_size")
    if px<=0:px=15
    var label_w:=0.
    for t in texts:
        label_w=maxf(label_w,maxf(font_.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x,font_.get_string_size(C.UI.text(t),HORIZONTAL_ALIGNMENT_LEFT,-1,px).x))
    var icon_w:=maxf(_icon_draw_width(vol),_icon_draw_width(pause))
    var sb:=audition.get_theme_stylebox("normal","Carbonsecondary")
    var margins:=sb.get_content_margin(SIDE_LEFT)+sb.get_content_margin(SIDE_RIGHT) if sb!=null else 24.
    var slot_left:=size.x-inset-controls_span
    var slot_right:=slot_left+floorf(controls_span/3.)-3.
    if not controls.is_empty():slot_right=minf(slot_right,controls[0].position.x-6.)
    slot_left=maxf(slot_left,0.)
    var max_w:=maxf(1.,slot_right-slot_left)
    var need:=ceilf(icon_w+AUDITION_SEP+label_w+margins+4.)
    if label_w>0. and need<=max_w:
        audition.text=texts[1] if playing else texts[0]
        C.skin(audition,"selected" if playing else "secondary")
        audition.icon=pause if playing else vol
        audition.icon_alignment=HORIZONTAL_ALIGNMENT_LEFT
        audition.alignment=HORIZONTAL_ALIGNMENT_CENTER
        audition.add_theme_constant_override("h_separation",AUDITION_SEP)
        audition.size.x=minf(max_w,maxf(need,64.))
        audition.position=Vector2(slot_left,55.)
    else:
        audition.text=""
        C.skin(audition,"selected" if playing else "secondary")
        audition.icon=pause if playing else vol
        audition.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
        audition.alignment=HORIZONTAL_ALIGNMENT_CENTER
        audition.add_theme_constant_override("h_separation",AUDITION_SEP)
        audition.size.x=minf(max_w,maxf(42.,icon_w+24.))
        audition.position=Vector2(slot_left+maxf(0.,(max_w-audition.size.x)*.5),55.)
    audition.size.y=42.
    audition.tooltip_text=_audition_tip(playing,texts)

func _place_sample_label()->void:
    if not is_instance_valid(sample_label) or not is_instance_valid(model_view):return
    var limit_y:=model_view.size.y-6.
    if is_instance_valid(bar) and bar.visible and bar.is_inside_tree():
        limit_y=minf(limit_y,bar.get_global_rect().position.y-model_view.get_global_rect().position.y-2.)
    var h:=maxf(1.,minf(28.,limit_y-8.))
    sample_label.position=Vector2(16.,minf(8.,maxf(0.,limit_y-h)))
    sample_label.size=Vector2(maxf(1.,model_view.size.x-32.),h)
    sample_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    sample_label.tooltip_text=sample_condition

func _play_audio()->void:
    if not is_instance_valid(sample_player) or not is_instance_valid(audition):return
    if sample_player.playing:
        _end_audio()
        return
    sample_player.play(0.)
    _style_audition(true)
    if is_instance_valid(sample_label):
        sample_label.text=sample_condition
        sample_label.tooltip_text=sample_condition
        _place_sample_label()
        sample_label.show()
    if not is_in_group("engine_audition"):add_to_group("engine_audition")

func _end_audio()->void:
    if is_in_group("engine_audition"):remove_from_group("engine_audition")
    if is_instance_valid(sample_player):sample_player.stop()
    if is_instance_valid(audition):_style_audition(false)
    if is_instance_valid(sample_label):sample_label.hide()

func _exit_tree()->void:
    _end_audio()


func setup(catalog:RefCounted,id:String,runtime:RefCounted,back:bool,root:="",level:=.75)->void:
    name="WikiPage"
    var record:Dictionary=catalog.articles[id]
    var code:String=record.aircraft[0]
    var equipment:Node3D
    var boosted:=false
    var specs:=[]
    var caveat:String
    var view:Vector2
    var subtitle:String=record.term.replace(code,LABELS.title(code))
    open_view(catalog.title_for(id),record.group,subtitle,back)
    if record.model=="engine":
        var jet:=ENGINE.new()
        var key:=id.trim_prefix("engine-")
        jet.build(key)
        rotor=jet.moving
        equipment=jet
        view=jet.home
        var map:Dictionary=PERFORMANCE.maps.get(key,{})
        specs=[["power","海平面最大干推力","%.1f kN"%(map.dry_n*.001) if map.has("dry_n") else "暂无数据"],
            ["windy","海平面加力推力","%.1f kN"%(map.thrust_n*.001) if map.get("wet",false) else "无加力" if map.has("wet") else "暂无数据"],
            ["layers","涵道比","%.2f"%map.bypass if map.has("bypass") else "暂无数据"],
            ["activity","慢车 N1","%.0f %%"%map.idle_n1 if map.has("idle_n1") else "暂无数据"],["activity","慢车 N2","%.0f %%"%map.idle_n2 if map.has("idle_n2") else "暂无数据"],
            ["plane","装机参考",LABELS.title(code),"air/"+code]]
        caveat="推力与转速取自该型发动机的仿真表。N1、N2 为相对转速。剖面中的叶片、级数和附件布置为示意。" if not map.is_empty() else "性能表暂缺。展品为外形和功能分区示意。"
        if map.get("paired",false):
            specs=[["power","单台额定轴功率","%.2f MW"%(float(map.rated_kw)*.001)],
                ["windy","双排合计静推力","%.1f kN"%(float(map.thrust_n)*.001)],
                ["expand-all","桨盘直径","%.2f m"%float(map.rotor.diameter_m)],
                ["layers","前后每排桨叶",BOOK.words("%d 片","%d 片","%d")%int(map.rotor.row_blades)],
                ["renew","额定桨转速","%d r/min"%int(map.rpm)],
                ["plane","装机参考",LABELS.title(code),"air/"+code]]
            caveat="展品按慢速转动展示减速器和前后两排螺旋桨，桨距固定为示意值。静推力来自模拟器在海平面求解的桨距平衡。"
    else:
        var req:={"op":"stand","config":{"aircraft":code,"loadout":3},"parked":false,"steps":4}
        var data:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify(req)))
        if not data.has(record.model):
            _missing(record,id,code)
            return
        if record.model=="scanner":
            var fit:Dictionary=data.scanner
            scanner=SCANNER.new()
            scanner.build(code,fit)
            equipment=scanner
            view=scanner.home
            specs=[["expand-all","安装宽度","%.3f m"%fit.size[0]],["cube","安装高度","%.3f m"%fit.size[1]],
                ["layers","安装纵深","%.3f m"%fit.size[2]],["compass","模拟方位范围","±%.0f°"%fit.sweep],
                ["renew","模拟往返周期","%.2f s"%(TAU/fit.rate)],["plane","装机参考",LABELS.title(code),"air/"+code]]
            caveat="尺寸取自机内设备包围盒。方位范围与周期取自模拟器的通用显示模型，不能据此推算实机探测能力。"
        else:
            var fit:Dictionary=data.seat
            boosted=float(fit.boost)>0.
            var seat:=SEAT.new()
            seat.build(code,fit)
            equipment=seat
            view=seat.home
            specs=[["cube","座椅质量","%.0f kg"%fit.mass],["arrow--up-right","离轨速度","%.1f m/s"%fit.rail],
                ["power","助推时长","%.3f s"%fit.boost if boosted else BOOK.words("无","無","None")],["layers","主伞面积","%.1f m²"%fit.canopy],
                ["expand-all","伞绳长度","%.1f m"%fit.lines],["plane","装机参考",LABELS.title(code),"air/"+code],
                ["pilot","人员及随身装备","%.0f kg"%fit.crew],["cube","舱盖质量","%.0f kg"%fit.hood],
                ["windy","稳定伞",BOOK.words("%d 具","%d 具","%d")%fit.drogues]]
            test_rows=record.get("bench",[])
            caveat="当前模拟采用的拟合值。试验结果仅适用于模拟器内对应的初始条件。"
    photo_subject=id
    bind_model(equipment,[["外观","color-palette"],["内构","layers"]],view)
    if record.model=="engine":_more_audio(root,id.trim_prefix("engine-"),code,level)
    var overview:=preload("res://equipment_stories.gd").fit_text(id,LABELS.locale,record.lead)
    add_tab("参数","analytics",overview,specs,caveat)
    add_tab("构造","layers",record.principle+"\n"+record.observe,[],record.limits)
    if rotor!=null:custom[add_tab("转子","renew","")]=_rotor_panel
    if scanner!=null:custom[add_tab("扫描","compass","")]=_scanner_panel
    if test_rows.size()>=3:custom[add_tab("试验","activity","")]=_bench
    var related:=[]
    for aircraft in record.aircraft:
        related.append(["plane","机体图鉴",LABELS.full_name(aircraft),"air/"+aircraft])
    for target in record.links:
        var info:Dictionary=catalog.articles[target]
        related.append([catalog.GROUPS[info.group],info.group,catalog.title_for(target),"wiki/"+target])
    add_tab("相关","link",BOOK.words("选择机型查看安装位置，或打开相关原理图。","選擇機型查看安裝位置，或開啟相關原理圖。",
        "Choose an aircraft to see where the equipment is fitted, or open a related diagram."),related)
    if LABELS.locale not in ["zh_CN","zh_TW"]:
        match record.model:
            "seat":
                sections[0][2]="The figures are simulation estimates for the stated test conditions."
                sections[1][0]="The canopy and seat move separately. Rail exit speed sets the initial motion of the seat. " + (
                    "A short booster burn follows rail exit." if boosted else "After rail exit the seat coasts without additional thrust.")
                sections[1][2]="The simulation does not establish a real seat’s escape envelope."
            "scanner":
                sections[0][2]="The dimensions describe the equipment box in the model. The sweep angles and period are simulated."
                sections[1][0]="The antenna sits on a rotating mount. The display shows the contacts produced by signal processing."
                sections[1][2]="Power and equipment damage affect the device. The simulator uses a common display model."
            "engine":
                sections[0][2]="Thrust and shaft speeds come from the simulator’s sea-level table. Blade counts and accessory positions are illustrative."
                sections[1][0]="The aircraft page lists the number of engines and their combined thrust. The cutaway shows the shafts linking the compressor and turbine."
                sections[1][2]="In flight, altitude, airspeed and engine state change the available thrust."
    if id=="engine-NK12MA" and LABELS.locale!="zh_CN":
        for section in sections:
            for row in section[1]:
                row[1]=ARTICLE.term(row[1])
                row[2]=ARTICLE.term(row[2])
        sections[0][0]=BOOK.words("","每臺 NK-12MA 透過減速器帶動兩排反向轉動的四葉槳。",
            "Each NK-12MA drives two four-bladed propellers through one reduction gearbox.")
        sections[0][2]=BOOK.words("","展品的槳距固定。靜推力來自模擬器的海平面槳距平衡試算。",
            "This exhibit holds pitch fixed. The simulator finds the pitch for static thrust at sea level.")
        sections[1][0]=BOOK.words("","前後兩排螺旋槳共用一股氣流。試飛時可對照各臺發動機的轉速、槳距及燃油流量。",
            "The two rows share a stream of air. Compare individual propeller speeds, blade pitch and fuel flow during flight.")
        sections[1][2]=BOOK.words("","飛行推力會隨高度、速度及發動機狀態變化。","Altitude, airspeed and engine condition affect thrust in flight.")
    finish(ARCHIVE.equipment(id,LABELS.locale))

func _missing(record:Dictionary,id:String,code:String)->void:
    hint.text="当前数据包没有对应的安装参数。"
    model_view.hide()
    for tool in tools:tool.hide()
    C.label(self,"这件设备的独立展台暂不可用。",inset,150.,span,48.,20,C.MUTED)
    add_tab("说明","information",record.lead,[],record.limits)
    add_tab("机型","plane","", [["plane","所属机型",LABELS.title(code),"air/"+code]])
    if record.model=="engine":
        sections[0][0]=preload("res://equipment_stories.gd").intro(id,LABELS.locale,record.lead)
    finish(ARCHIVE.equipment(id,LABELS.locale))

func _rotor_panel()->float:
    var y:=_paragraph(BOOK.words("从正前方观察叶片，或切到内构查看转轴。拖动滑块可以逐角度检查转子与固定机匣的相对位置。",
        "從正前方觀察葉片，或切到內構查看轉軸。拖動滑桿可以逐角度檢查轉子與固定機匣的相對位置。",
        "Look at the blades from the front or open the cutaway to see the shaft. Drag the slider to inspect the rotor angle."),13.)
    turn_btn=C.button(panel,_turn_label(),20.,y,130.,40.,_toggle_rotor,"secondary","",16)
    rotor_control=HSlider.new()
    rotor_control.name="RotorAngle"
    rotor_control.min_value=0.
    rotor_control.max_value=360.
    rotor_control.step=.1
    C.place(panel,rotor_control,173.,y+4.,span-339.,32.)
    angle=C.label(panel,"",span-150.,y,112.,40.,18,C.PALE,2)
    angle.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    rotor_control.value_changed.connect(func(value:float):
        if turning:_toggle_rotor()
        _turn(value))
    _turn(rotor_angle)
    var w:=(span-61.)/3.
    for i in 3:
        var btn:=C.button(panel,[BOOK.words("正前观察","正前觀察","Front"),BOOK.words("侧面剖视","側面剖視","Cutaway"),BOOK.words("尾部观察","尾部觀察","Rear")][i],20.+i*w,y+53.,w-6.,39.,func():
            _set_view(1 if i==1 else 0)
            yaw=[0.,-PI*.5,PI][i]
            tilt=0.
            scale_view=1.
            _position(),"secondary","",15)
        btn.name="EngineView"+str(i)
    C.divider(panel,20.,y+105.,span-64.)
    if is_instance_valid(specimen.get("rear_hub")):
        return _paragraph(BOOK.words("前后桨沿相反方向转动。展台使用慢速示意，两排桨的实际转速取决于飞行中的减速器状态。",
            "前後槳沿相反方向轉動。展臺使用慢速示意，兩排槳的實際轉速取決於飛行中的減速器狀態。",
            "The rows turn in opposite directions. The exhibit runs slowly. In flight, the gearbox sets the speed of both rows."),y+118.,true)+9.
    return _paragraph(BOOK.words("展台让各转子组转过相同角度，方便比较叶片位置。飞行中的 N1 和 N2 分别反映不同轴的转速。",
        "展臺讓各轉子組轉過相同角度，方便比較葉片位置。飛行中的 N1 和 N2 分別反映不同軸的轉速。",
        "The exhibit turns each rotor through the same angle to compare blade positions. In flight, N1 and N2 refer to different shaft speeds."),y+118.,true)+9.

func _turn_label()->String:
    return BOOK.words("停止慢转","停止慢轉","Stop") if turning else BOOK.words("慢速转动","慢速轉動","Slow turn")

func _toggle_rotor()->void:
    turning=not turning
    turn_btn.text=_turn_label()

func _turn(value:float)->void:
    rotor_angle=value
    rotor.rotation.z=deg_to_rad(value)
    if is_instance_valid(specimen.get("rear_hub")):specimen.rear_hub.rotation.z=-deg_to_rad(value)
    rotor_control.set_value_no_signal(value)
    angle.text="%.1f°"%value
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _bench()->float:
    var w:=span-54.
    var y:=10.
    var items:=[["试验初值","离轨","人椅分离","主伞张开","最大升高","着地速率"]]
    var profiles:=["静止跑道","低速平飞","高速平飞","高空延迟","近地大坡度"]
    for i in mini(profiles.size(),test_rows.size()):
        var sample:Dictionary=test_rows[i]
        var release:="%.3f s"%sample.release if sample.release>=0. else "—"
        var deployed:="%.3f s"%sample.open if sample.open>=0. else "—"
        var speed:="%.1f m/s"%sample.touchdown if sample.touchdown>0. else "—"
        items.append([profiles[i],"%.3f s"%sample.launch,release,deployed,"%.1f m"%sample.rise,speed])
    for i in items.size():
        C.divider(panel,20.,y,w,29.,C.TINT if i==0 else C.LAYER if i%2==0 else C.BASE)
        for j in 6:
            var face:=0 if i==0 or j==0 else 2
            var px:=BOOK.point_size(items[i][j],C.font(face),w/6.-17.,14 if span<890. else 15,11)
            var txt:=C.label(panel,items[i][j],28.+w*j/6.,y,w/6.-16.,29.,px,
                C.PALE if i==0 else C.MUTED if items[i][j]=="—" else C.INK,face)
            txt.name="SpecBench%d_%d"%[i,j]
            if j!=0:txt.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        y+=29.
    var note:=BOOK.words(
        "模拟器实测，540 Hz，晴空，半油，无外挂。离轨时间从触发起算，分离与主伞时间从离轨起算。主伞充气至 96% 记为张开。横线表示在记录期内未发生。",
        "模擬器實測，540 Hz，晴空，半油，無外掛。離軌時間從觸發起算，分離與主傘時間從離軌起算。主傘充氣至 96% 記為張開。橫線表示在記錄期內未發生。",
        "Simulator test at 540 Hz, clear skies, half fuel and no stores. Rail exit is timed from activation. Separation and main opening (96% inflation) are timed from rail exit. A dash indicates no event during the test.")
    y=_paragraph(note,y+7.,true)
    y=_paragraph(BOOK.words(
        "平飞组离地 750 m，真空速分别为 77.17 和 215 m/s。高空组离地 8450 m，只记录首秒。近地组离地 20 m、坡度 160°，可对照开伞时间与地面净空。",
        "平飛組離地 750 m，真空速分別為 77.17 和 215 m/s。高空組離地 8450 m，只記錄首秒。近地組離地 20 m、坡度 160°。",
        "Level runs start 750 m above the ground at 77.17 or 215 m/s true airspeed. The high run at 8,450 m records only the first second. The low run starts at 20 m with 160° of bank."),y+6.,true)
    return y+8.

func _scanner_panel()->float:
    var y:=_paragraph(BOOK.words("拖动方位滑块，对照转台、支架和天线面的相对位置。自动扫描沿用座舱显示的运动周期。",
        "拖動方位滑桿，對照轉臺、支架和天線面的位置。自動掃描沿用座艙顯示的運動週期。",
        "Use the slider to compare the antenna and its mount. Auto scan follows the cycle shown in the cockpit."),16.)
    sweep_button=C.button(panel,"暂停扫描" if sweep_active else "自动扫描",20.,y,125.,40.,_toggle_scan,"secondary","",16)
    radar_control=HSlider.new()
    radar_control.name="SweepAngle"
    radar_control.min_value=-scanner.sweep
    radar_control.max_value=scanner.sweep
    radar_control.step=.1
    C.place(panel,radar_control,170.,y+5.,span-339.,31.)
    angle_text=C.label(panel,"",span-150.,y,110.,40.,18,C.PALE,2)
    angle_text.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    _aim(-rad_to_deg(scanner.moving.rotation.y))
    radar_control.value_changed.connect(func(value:float):
        if sweep_active:_toggle_scan()
        _aim(value))
    for i in 3:
        var angle:float=(i-1)*scanner.sweep
        var caption:String=["左极限","正前方","右极限"][i]
        var width:=(span-60.)/3.
        var btn:=C.button(panel,caption+"    %+.0f°"%angle,20.+i*width,y+54.,width-6.,37.,func():
            if sweep_active:_toggle_scan()
            _aim(angle),"default","",15)
        btn.name="ScannerPose"+str(i)
    C.divider(panel,20.,y+105.,span-65.)
    return _paragraph(BOOK.words("演示只驱动展台上的转台。摆角和周期为模拟值。",
        "演示只驅動展臺上的轉臺。擺角和週期為模擬值。",
        "The controls move only the exhibit. The sweep angle and period come from the simulator."),y+119.,true)+12.

func _aim(value:float)->void:
    scanner.aim(value)
    radar_control.set_value_no_signal(value)
    angle_text.text="0.0°" if absf(value)<.05 else "%+.1f°"%value
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _toggle_scan()->void:
    sweep_active=not sweep_active
    if sweep_active:sweep_phase=asin(clampf(radar_control.value/scanner.sweep,-1.,1.))
    sweep_button.text="暂停扫描" if sweep_active else "自动扫描"

func save_reader()->Dictionary:
    var saved:=super.save_reader()
    if rotor!=null:
        saved["rotor"]=rotor_angle
        saved["turning"]=turning
    if scanner!=null:
        saved["angle"]=-rad_to_deg(scanner.moving.rotation.y)
        saved["phase"]=sweep_phase
        saved["sweeping"]=sweep_active
    return saved

func restore_reader(saved:Dictionary)->void:
    if rotor!=null and saved.has("rotor"):
        rotor_angle=saved.rotor
        turning=saved.turning
        rotor.rotation.z=deg_to_rad(rotor_angle)
    if scanner!=null and saved.has("angle"):
        scanner.aim(saved.angle)
        sweep_phase=saved.phase
        sweep_active=saved.sweeping
    super.restore_reader(saved)

func _process(delta:float)->void:
    if is_instance_valid(sample_player) and sample_player.playing and (not is_visible_in_tree() or not model_view.visible):
        _end_audio()
    if turning and is_instance_valid(rotor_control) and rotor_control.is_inside_tree():
        _turn(fposmod(rotor_angle+delta*45.,360.))
    if not sweep_active or not is_instance_valid(radar_control) or not radar_control.is_inside_tree():return
    sweep_phase=fposmod(sweep_phase+delta*scanner.frequency,TAU)
    _aim(sin(sweep_phase)*scanner.sweep)
