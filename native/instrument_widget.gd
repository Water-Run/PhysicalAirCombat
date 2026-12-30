# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
const REGISTRY=preload("res://app_catalog.gd")
const STATUS=preload("res://inspection.gd")
var kind:=""
var rows:Array=[]

func read(hud:Control)->void:
    var s:Dictionary=hud.state
    if s.is_empty():return
    var p:Dictionary=hud.p
    match kind:
        "sim_rate":
            var selected:float=hud.apps.requested_rate
            var real:float=hud.apps.achieved_rate
            rows=[["设定 "+("1/%d×"%roundi(1./selected) if selected<1. else "%d×"%int(selected)),
                "联机同步" if hud.network else ("实测 %.3f×"%real if real>=0. else "采样中")]]
        "readings":
            rows=[]
            for source in ["cas","altitude","climb","mach"]:
                var value:=preload("res://flight_gauge.gd").measure(source,"auto",s,p,int(hud.settings.get("units",0)))
                rows.append([value[0],String.num(value[1],value[5])+" "+value[2]])
        "crew_status":
            var crew:Dictionary=s.crew[0] if not s.get("crew",[]).is_empty() else {}
            rows=[["机体完整度","%.1f %%"%(s.get("integrity",1.)*100.)],["机组",STATUS.status_text(crew) if crew else "—"],
                ["操纵能力","%.0f %%"%(100.*crew.get("authority",1.))],["结构断裂","%d 处"%s.get("broken",0)]]
        "motors":
            var n2:=PackedStringArray()
            var egt:=PackedStringArray()
            var flow:=0.
            var thrust:=0.
            for e in s.engines:
                n2.append("%.0f"%e.n2)
                egt.append("%.0f"%e.egt)
                flow+=e.flow
                thrust+=e.thrust
            rows=[["N2"," / ".join(n2)+" %"],["排温"," / ".join(egt)+" °C"],
                ["总推力","%.1f kN"%(thrust*.001)],["耗油率","%.0f kg/h"%flow]]
        "position_info":
            rows=[["纬度","N %.5f°"%p.position[0]],["经度","E %.5f°"%p.position[1]],
                ["航向","%03d°"%posmod(roundi(s.heading),360)],["离地高度","%.0f m"%s.agl]]
        "aero_info":
            rows=[["动压","%.2f kPa"%(s.qbar*.001)],["迎角","%+.2f°"%s.alpha],
                ["过载","%+.2f g"%s.nz],["滚转角速度","%+.1f °/s"%s.get("pDegS",0.)]]
        "supply":
            var fuel:=["内油 / 外油","%.0f / %.0f kg"%[s.fuel,p.externalFuelKg]] if p.get("externalCapacityKg",0.)>0. else ["机内燃油","%.0f kg"%s.fuel]
            rows=[fuel,["母线电压","%.1f V"%s.volts],
                ["液压 1","%.0f %%"%(s.pressure[0]*100.)],["液压 2","%.0f %%"%(s.pressure[1]*100.)]]
        "avionics":
            var list:=preload("res://designations.gd").STORES
            var mode:String=hud.MODES[clampi(int(s.mode)-1,0,hud.MODES.size()-1)]
            rows=[["主模式",mode],["雷达","开启" if s.radar else "关闭"],
                ["当前挂载",list[clampi(int(s.weapon),0,list.size()-1)]],["总保险","ARM" if s.armed else "SAFE"]]
        "landing_info":
            rows=[["离地高度","%.1f m"%s.agl],["垂直速度","%+.1f m/s"%s.climb],
                ["起落架","%.0f %%"%(p.gear*100.)],["襟翼","%.0f %%"%(s.flaps*100.)]]
    queue_redraw()

func _fit(value:String,at:Vector2,width:float,font:Font,ink:Color,px:int,align:=HORIZONTAL_ALIGNMENT_LEFT)->void:
    var text:=C.UI.text(value)
    var length:=font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    var size_:=clampi(floori(px*width/maxf(length,1.)),10,px)
    draw_string(font,at,text,align,width,size_,ink)

func _draw()->void:
    draw_rect(Rect2(Vector2.ZERO,size),C.FLOATING)
    draw_rect(Rect2(0,0,3,size.y),C.PALE)
    draw_texture_rect(C.icon(REGISTRY.ITEMS[kind][2]),Rect2(16,10,18,18),false,C.PALE)
    _fit(REGISTRY.ITEMS[kind][0],Vector2(44.,26.),size.x-56.,C.font(1),C.INK,16)
    draw_line(Vector2(16,37),Vector2(size.x-16,37),C.RULE)
    for i in rows.size():
        var value:=C.UI.text(str(rows[i][1]))
        var width:=clampf(C.font(2).get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+3.,70.,size.x*.59)
        _fit(rows[i][0],Vector2(16.,60.+i*26.),size.x-40.-width,C.font(),C.MUTED,15)
        _fit(value,Vector2(size.x-width-16.,60.+i*26.),width,C.font(2),C.INK,15,HORIZONTAL_ALIGNMENT_RIGHT)
