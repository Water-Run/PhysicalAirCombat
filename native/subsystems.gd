# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Read-only single-line diagrams of the two fluid circuits, the shared
## electrical bus and the fuel feed. Arrows reflect measured flow direction.
const C=preload("res://carbon.gd")
const NETWORKS:=["电气","液压","燃油"]
var state:Dictionary
var network:=0
var switches:Array[Button]=[]
var details:Array=[]

func setup(sample:Dictionary)->void:
    name="Subsystems"
    for i in NETWORKS.size():
        var button:=C.button(self,NETWORKS[i],0.,0.,1.,1.,_select.bind(i),"default","",16)
        switches.append(button)
    resized.connect(_layout)
    state=sample
    _layout()
    _select(0)

func _layout()->void:
    var w:=minf(142.,size.x/4.)
    for i in switches.size():
        switches[i].position=Vector2(i*(w+3.),0.)
        switches[i].size=Vector2(w,38.)
    queue_redraw()

func _select(i:int)->void:
    network=i
    for k in switches.size():C.skin(switches[k],"selected" if k==i else "default")
    queue_redraw()

func sync(sample:Dictionary)->void:
    state=sample
    queue_redraw()

func _get_tooltip(p:Vector2)->String:
    for record in details:
        if record[0].has_point(p):return record[1]
    return ""

func _text(t:String,x:float,y:float,w:float,px:int,ink:Color,face:=0)->void:
    var font:=C.font(face)
    while px>11 and font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>w:px-=1
    draw_string(font,Vector2(x,y),t,HORIZONTAL_ALIGNMENT_LEFT,w,px,ink)

func _cell(col:int,row:int,count:int,title:String,value:String,extra:String,live:bool,fault:=false)->Rect2:
    var w:=size.x*.274
    var pitch:=(size.y-85.)/count
    var h:=minf(111.,pitch-9.)
    var left:=col*(size.x-w)*.5
    var top:=49.+pitch*(row+.5)-h*.5
    var r:=Rect2(left,top,w,h)
    var ink:=C.DANGER if fault else C.GOOD if live else C.MUTED
    draw_rect(r,C.BASE)
    draw_rect(r,C.RULE,false,1.)
    draw_rect(Rect2(left,top,3.,h),ink)
    _text(title,left+12.,top+h*.27,w-22.,16,C.MUTED,1)
    _text(value,left+12.,top+h*.60,w-22.,21,ink,2)
    _text(extra,left+12.,top+h*.87,w-22.,14,C.INK)
    details.append([r,title+"  ·  "+value+"\n"+extra])
    return r

func _link(a:Rect2,b:Rect2,flow:float,warn:=false)->void:
    var p:=Vector2(a.end.x,a.get_center().y)
    var q:=Vector2(b.position.x,b.get_center().y)
    var mid:=(p.x+q.x)*.5
    var ink:=C.DANGER if warn else C.PALE if absf(flow)>.00001 else C.RULE
    draw_polyline(PackedVector2Array([p,Vector2(mid,p.y),Vector2(mid,q.y),q]),ink,2.,true)
    if absf(flow)<.00001:return
    var tip:=q if flow>0. else p
    var foot:=tip+Vector2(-8. if flow>0. else 8.,0.)
    draw_colored_polygon(PackedVector2Array([tip,foot+Vector2(0.,4.),foot-Vector2(0.,4.)]),ink)

func _draw()->void:
    if state.is_empty() or size.y<150.:return
    details.clear()
    draw_rect(Rect2(Vector2(0,44),Vector2(size.x,size.y-44.)),Color(C.BASE,.38))
    var note:="流向取自当前记录，灰线表示无流量。"
    if network==0 and state.has("electrical"):
        var e:Dictionary=state.electrical
        var gen:=_cell(0,0,2,"发电机","%.2f kW"%(e.generatorW*.001),"源端 %.1f V"%e.sourceV,e.generatorW>1.)
        var bat:=_cell(0,1,2,"蓄电池 · "+("放电" if e.batteryA>0. else "充电" if e.batteryA<0. else "待机"),"%+.2f A"%e.batteryA,
            "荷电 %.1f %%    内耗 %.0f W"%[e.charge*100.,e.cellHeatW],state.battery)
        var bus:=_cell(1,0,1,"主母线","%.1f V"%state.volts,"馈线热耗 %.1f W"%e.feederHeatW,state.powered,not state.powered)
        var load_node:=_cell(2,0,2,"机载用电","%.1f W"%e.loadW,"负载 %.1f A"%state.current,e.loadW>0.)
        var shorted:=_cell(2,1,2,"故障支路","%.2f A"%e.faultA,"热耗 %.1f W"%e.faultHeatW,false,e.faultA>.01)
        _link(gen,bus,e.generatorW)
        _link(bat,bus,e.batteryA)
        _link(bus,load_node,e.loadW)
        _link(bus,shorted,e.faultA,e.faultA>.01)
        note="电池正电流为放电，负电流为充电。剩余储能 %.1f kJ"%(e.storedJ*.001)
    elif network==1 and state.has("hydraulics"):
        var h:Dictionary=state.hydraulics
        for i in 2:
            var pump:=_cell(0,i,2,"%d 号泵组"%(i+1),"%.3f L/s"%state.pumpLps[i],"液压功率 %.1f W"%h.pumpW[i],state.pumpLps[i]>0.)
            var rail:=_cell(1,i,2,"供压回路 %d"%(i+1),"%.1f %%"%(100.*state.pressure[i]),
                "储能 %.2f kJ    泄漏 %.3f L/s"%[h.storedJ[i]*.001,h.leakLps[i]],state.pressure[i]>.2,h.openingM2[i]>0.)
            var actuator:=_cell(2,i,2,"作动器组 %d"%(i+1),"%.3f L/s"%h.actuatorLps[i],
                "回流 %.3f    欠供 %.3f L/s"%[h.returnLps[i],h.unmetLps[i]],h.actuatorLps[i]>0.,h.unmetLps[i]>.001)
            _link(pump,rail,state.pumpLps[i])
            _link(rail,actuator,h.actuatorLps[i])
        note="液压油存量 %.2f / %.2f L    回流功率 %.1f / %.1f W    压力以额定值为基准。"%[h.inventoryL[0],h.inventoryL[1],h.returnW[0],h.returnW[1]]
    elif network==2 and state.get("tanks",[]).size()>=3:
        var flow:=0.
        var leak:=0.
        for engine in state.engines:flow+=float(engine.flow)
        for tank in state.tanks:leak+=float(tank.get("wallKgS",0.))
        var supply:=_cell(1,0,1,"内部供油系统","%.1f kg"%state.fuel,"壁面泄漏 %.3f kg/s"%leak,flow>0.,leak>.001)
        for i in 3:
            var tank:Dictionary=state.tanks[i]
            var port:=_cell(0,i,3,["左翼油箱","右翼油箱","中央油箱"][i],"%.1f kg"%tank.kg,
                "吸口 %.0f %%    集油 %.2f kg"%[tank.pickup*100.,tank.collector],tank.open,tank.get("wallKgS",0.)>.001)
            _link(port,supply,tank.pressure if tank.open else 0.)
        var burners:=_cell(2,0,1,"发动机合计","%.1f kg/h"%flow,"%d 台发动机"%state.engines.size(),flow>0.)
        _link(supply,burners,flow)
        note="左侧连线表示油路接通且有供压。右侧为各发动机实际耗油量之和。"
    else:note="这份记录缺少相应的子系统数据。"
    _text(note,10.,size.y-10.,size.x-20.,15,C.MUTED)
