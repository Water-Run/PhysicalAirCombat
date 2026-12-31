# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://screens.gd"
## Six front instruments share the same attitude, navigation and engine
## data. The two rear seats add air data and electrical monitoring.

const TEAL:=Color("8ddbdd")
const MINT:=Color("84dcab")
const LABEL:=Color("9fb6c0")
const INK:=Color("0c1821")
const RULE:=Color("294557")

func _draw()->void:
    draw_rect(Rect2(0,0,1024,1536),Color("020506"))
    if s.is_empty() or not s.powered:return
    _attitude()
    _map()
    _engines()
    _annunciators()
    _navigation()
    _energy()
    draw_set_transform(Vector2.ZERO,0.)

func _page(title:String,x:float,y:float,height:float)->void:
    draw_set_transform(Vector2(x,y),0.,Vector2(1.,height/512.))
    draw_rect(Rect2(0,0,512,512),INK)
    draw_rect(Rect2(0,0,512,66),Color("142c3a"))
    txt(title,Vector2(20,33),32,TEAL,-1)
    var t:=maxi(0,int(s.time))
    txt("%02d:%02d:%02d"%[floori(t/3600.),floori(t/60.)%60,t%60],Vector2(491,33),29,LABEL,1)

func _row(i:int,title:String,reading:String,unit:String,alert:=false)->void:
    var h:=104.+72.*i
    txt(title,Vector2(19,h),29,LABEL,-1)
    txt(reading,Vector2(389,h),38,WARM if alert else MINT,1)
    txt(unit,Vector2(490,h),23,LABEL,1)
    line(Vector2(19,h+36),Vector2(493,h+36),RULE,1.7)

func _navigation()->void:
    _page("飞行数据",0.,512.,512.)
    _row(0,"真空速","%.0f"%(s.tas*3.6),"km/h")
    _row(1,"指示空速","%.0f"%(s.cas*3.6),"km/h")
    _row(2,"气压高度","%.0f"%s.altitude,"m")
    _row(3,"升降速度","%+.1f"%s.climb,"m/s")
    _row(4,"航向","%03d"%posmod(roundi(float(s.heading)),360),"°")
    _row(5,"航点距离","%.1f"%(s.range*.001),"km")

func _energy()->void:
    _page("系统监视",512.,1152.,384.)
    _row(0,"汇流条","%.1f"%s.volts,"V",not s.generator)
    var bus:Dictionary=s.get("electrical",{})
    _row(1,"用电负荷","%.2f"%(float(bus.get("loadW",0.))*.001),"kW")
    for i in 2:_row(i+2,"液压 "+str(i+1),"%.1f"%(s.pressure[i]*21.),"MPa",s.pressure[i]<.37)
    _row(4,"剩余燃油","%.0f"%s.fuel,"kg",s.lowFuel)
    var flow:float=s.engines[0].flow+s.engines[1].flow
    _row(5,"总耗油率","%.0f"%flow,"kg/h")

func _engines()->void:
    _page("发动机",0.,1024.,512.)
    txt("左",Vector2(248,99),29,LABEL)
    txt("右",Vector2(424,99),29,LABEL)
    for i in 4:
        var h:=153.+75.*i
        txt(["转速 %","排温 °C","耗油 kg/h","滑油 kPa"][i],Vector2(15,h),25,LABEL,-1)
        for k in 2:
            var engine:Dictionary=s.engines[k]
            var value:float=[engine.n2,engine.egt,engine.flow,engine.oil*6.894757][i]
            var limit:float=[110.,1000.,6000.,600.][i]
            var x:=171.+k*176.
            txt("%.0f"%value,Vector2(x+140.,h),36,WARM if engine.fire>.01 else MINT,1)
            line(Vector2(x,h+28.),Vector2(x+140.,h+28.),RULE,6.)
            line(Vector2(x,h+28.),Vector2(x+140.*clampf(value/limit,0.,1.),h+28.),TEAL,5.)
    line(Vector2(18,430),Vector2(493,430),RULE,2.)
    txt("油量 kg",Vector2(17,467),27,LABEL,-1)
    txt("%.0f"%s.fuel,Vector2(483,467),39,WARM if s.lowFuel else MINT,1)
