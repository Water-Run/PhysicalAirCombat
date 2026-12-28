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

func setup(catalog:RefCounted,id:String,runtime:RefCounted,back:bool)->void:
    name="WikiPage"
    var record:Dictionary=catalog.articles[id]
    var code:String=record.aircraft[0]
    var equipment:Node3D
    var specs:=[]
    var caveat:String
    var view:Vector2
    open_view(record.title,record.group,record.term,back)
    if record.model=="engine":
        var jet:=ENGINE.new()
        var key:=id.trim_prefix("engine-")
        jet.build(key)
        equipment=jet
        view=jet.home
        var map:Dictionary=PERFORMANCE.maps[key]
        specs=[["power","海平面最大干推力","%.1f kN"%(map.dry_n*.001)],
            ["windy","海平面加力推力","%.1f kN"%(map.thrust_n*.001) if map.wet else "无加力"],
            ["layers","涵道比","%.2f"%map.bypass],
            ["activity","慢车 N1","%.0f %%"%map.idle_n1],["activity","慢车 N2","%.0f %%"%map.idle_n2],
            ["plane","装机参考",LABELS.title(code),"air/"+code]]
        caveat="推力与转速取自该型发动机的仿真表。N1、N2 为相对转速。剖面中的叶片、级数和附件布置为示意。"
    else:
        var req:={"op":"stand","config":{"aircraft":code,"loadout":3},"parked":false,"steps":4}
        var data:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify(req)))
        if record.model=="scanner":
            var fit:Dictionary=data.scanner
            scanner=SCANNER.new()
            scanner.build(code,fit)
            equipment=scanner
            view=scanner.home
            specs=[["expand-all","安装宽度","%.3f m"%fit.size[0]],["cube","安装高度","%.3f m"%fit.size[1]],
                ["layers","安装纵深","%.3f m"%fit.size[2]],["compass","模拟方位范围","±%.0f°"%fit.sweep],
                ["renew","模拟往返周期","%.2f s"%(TAU/fit.rate)],["plane","装机参考",LABELS.title(code),"air/"+code]]
            caveat="尺寸取自机内设备包围盒。方位范围与周期取自游戏通用显示模型，不能据此推算实机探测能力。"
        else:
            var fit:Dictionary=data.seat
            var seat:=SEAT.new()
            seat.build(code,fit)
            equipment=seat
            view=seat.home
            specs=[["cube","座椅质量","%.0f kg"%fit.mass],["arrow--up-right","离轨速度","%.1f m/s"%fit.rail],
                ["power","助推时长","%.3f s"%fit.boost],["layers","主伞面积","%.1f m²"%fit.canopy],
                ["expand-all","伞绳长度","%.1f m"%fit.lines],["plane","装机参考",LABELS.title(code),"air/"+code],
                ["pilot","人员及随身装备","%.0f kg"%fit.crew],["cube","舱盖质量","%.0f kg"%fit.hood],
                ["windy","稳定伞","%d 具"%fit.drogues]]
            test_rows=record.get("bench",[])
            caveat="当前模拟采用的拟合值。试验结果仅适用于游戏内对应的初始条件。"
    bind_model(equipment,[["外观","color-palette"],["内构","layers"],["白模","cube"]],view)
    add_tab("参数","analytics",record.lead,specs,caveat)
    add_tab("构造","layers",record.principle+"\n"+record.observe,[],record.limits)
    if scanner!=null:custom[add_tab("扫描","compass","")]=_scanner_panel
    if test_rows.size()>=3:custom[add_tab("试验","activity","")]=_bench
    var related:=[]
    for aircraft in record.aircraft:
        related.append(["plane","机体图鉴",LABELS.full_name(aircraft),"air/"+aircraft])
    for target in record.links:
        var info:Dictionary=catalog.articles[target]
        related.append([catalog.GROUPS[info.group],info.group,info.title,"wiki/"+target])
    add_tab("相关","link","选择型号查看装机位置，或打开相关原理图。",related)
    finish(ARCHIVE.EQUIPMENT.get(id,[]))

func _bench()->float:
    var w:=span-54.
    var y:=14.
    var items:=[["初始条件","人椅分离","主伞张开","最大升高"]]
    for i in 3:
        var sample:Dictionary=test_rows[i]
        items.append([["地面静止","低速平飞","高速平飞"][i],"%.2f s"%sample.release,"%.2f s"%sample.open,"%.1f m"%sample.rise])
    for i in items.size():
        C.divider(panel,20.,y,w,32.,Color("19222e") if i%2==0 else Color("131a23"))
        for j in 4:
            var txt:=C.label(panel,items[i][j],28.+w*j*.25,y,w*.25-16.,32.,15,
                C.PALE if i==0 else C.INK,0 if i==0 or j==0 else 2)
            if j!=0:txt.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
        y+=32.
    var note:="游戏实测，480 Hz，晴空，半油，无外挂。平飞初高 750 m，真空速分别为 77.17 和 215 m/s。从离轨开始计时，主伞充气到 96%% 记为张开。地面组着地速率 %.1f m/s。"%test_rows[0].touchdown
    return _paragraph(note,y+10.,true)+12.

func _scanner_panel()->float:
    var y:=_paragraph("拖动方位滑块，观察天线背面的支架。自动扫描沿用座舱显示的运动周期。",16.)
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
    return _paragraph("演示仅改变展台模型方位，不会启动飞行中的雷达。",y+60.,true)+12.

func _aim(value:float)->void:
    scanner.aim(value)
    radar_control.set_value_no_signal(value)
    angle_text.text="%+.1f°"%value
    stage.render_target_update_mode=SubViewport.UPDATE_ONCE

func _toggle_scan()->void:
    sweep_active=not sweep_active
    if sweep_active:sweep_phase=asin(clampf(radar_control.value/scanner.sweep,-1.,1.))
    sweep_button.text="暂停扫描" if sweep_active else "自动扫描"

func _process(delta:float)->void:
    if not sweep_active or not is_instance_valid(radar_control) or not radar_control.is_inside_tree():return
    sweep_phase=fposmod(sweep_phase+delta*scanner.frequency,TAU)
    _aim(sin(sweep_phase)*scanner.sweep)
