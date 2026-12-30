# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const STAGES:=["停止","起动","点火","运行","减速","故障"]
const REASON:=["","检查电源","油门未在慢车","供油中断","发动机损伤","启动超时","等待启动机"]
var lines:Array=[]

func read(hud:Control)->void:
    var s:Dictionary=hud.state
    var p:Dictionary=hud.p
    var network:bool=hud.network
    var controls_owned:bool=hud.controls_owned
    var objective:int=hud.objective
    var rows:=[]
    if s.wow and not s.powered:rows.append(["冷舱    Home 自动启动",C.WARN])
    elif s.wow and s.parking:rows.append(["驻车制动    H 释放",C.WARN])
    var i:=0
    for motor in s.engines:
        i+=1
        if motor.fire>.017:
            rows.append(["%d  发动机火警    Ctrl + %d"%[i,i],C.DANGER])
        if int(motor.stage) in [1,2,4,5] or int(motor.inhibit)!=0:
            var stage:String=STAGES[int(motor.stage)]
            var blocked:String=REASON[int(motor.inhibit)]
            rows.append(["%d  %s   N2 %d%%   %s"%[i,stage,motor.n2,blocked],C.WARN if blocked else C.INK])
    if not s.wow and p.gear>.03:
        rows.append(["起落架   %d%%"%roundi(p.gear*100),C.INK])
    if s.stalls:rows.append(["失速警告",C.DANGER])
    if s.lowFuel:rows.append(["剩余燃油偏低",C.WARN])
    if s.overload:rows.append(["过载警告",C.DANGER])
    if s.level:rows.append(["保持平飞",C.PALE])
    if network:rows.append(["联机  /  已接管" if controls_owned else "联机  /  观察",C.GOOD if controls_owned else C.PALE])
    if p.end!=0:
        rows=[[["","失去控制","入水","已弹射","超出地景","飞行计算异常","机体解体"][int(p.end)]+"    Esc 返回菜单",C.DANGER]]
    elif objective==1:rows.append(["训练目标已达成",C.GOOD])
    var e:Dictionary=p.get("escape",{})
    var phase:=int(e.get("phase",0))
    if phase>0:
        var status:String=["","拉环动作","座舱盖分离","座椅离轨","人椅分离 · 开伞中","伞降","安全着水" if e.get("wet",false) else "安全着陆","救生失败","座椅受阻"][phase]
        if phase in [3,4,5]:status+="    %.1f g"%e.get("load",0.)
        rows.append([status,C.DANGER if phase>6 else C.GOOD if phase>=5 else C.WARN])
    if rows.is_empty():rows.append(["系统正常",C.GOOD])
    lines=rows
    queue_redraw()

func _draw()->void:
    for i in mini(4,lines.size()):
        var row:Array=lines[i]
        var y:=39.*i
        draw_rect(Rect2(0.,y,size.x,37.),C.FLOATING)
        draw_rect(Rect2(0.,y,3.,37.),row[1])
        draw_string(C.font(0),Vector2(13.,y+25.),C.UI.text(row[0]),HORIZONTAL_ALIGNMENT_LEFT,size.x-22.,16,row[1])
