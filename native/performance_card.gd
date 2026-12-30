# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
const C=preload("res://carbon.gd")
signal changed(value:int)
var detail:=1
var aircraft:Dictionary={}
var aircraft_id:=""
var total:=0.
var fuel:=0.
var stores:=0.
var plot:=0
var estimate:=preload("res://performance.gd").new()
var sample_speed:=200.
var metric_buttons:Array[Button]=[]
var icons:Dictionary={}
var heading:Button
const TITLES:=["升力系数  /  迎角","俯仰力矩系数  /  迎角","阻力系数  /  迎角"]
func configure(source:Dictionary,kg:float,ratio:float,style:int,external_fuel:=0.,stores_cd:=-1.,id:String="")->void:
    aircraft_id=id
    aircraft=source
    estimate.setup(aircraft,kg)
    detail=style
    update_external(kg,external_fuel,ratio,stores_cd)
    mouse_filter=MOUSE_FILTER_STOP
    heading=C.button(self,["机体参数","机体参数 · 简洁","机体参数 · 详细"][detail],
        0.,0.,size.x-48.,41.,func():changed.emit((detail+1)%3),"dark","analytics",16)
    heading.alignment=HORIZONTAL_ALIGNMENT_LEFT
    var toggle:=C.button(self,"",size.x-46.,0.,46.,41.,func():changed.emit(0 if detail else 1),
        "dark","close" if detail else "chevron--down",14)
    toggle.name="Collapse"
    toggle.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    toggle.tooltip_text="收起机体参数" if detail else "展开机体参数"
    if detail==2:
        var quarter:=(size.x-22.)/4.
        for i in 4:
            var item:=C.button(self,["升力","俯仰","阻力","爬升"][i],10.+i*quarter,size.y-236.,
                quarter-2.,34.,func():
                    plot=i
                    for j in metric_buttons.size():C.skin(metric_buttons[j],"selected" if i==j else "dark")
                    queue_redraw(),"selected" if i==0 else "dark","",14)
            item.tooltip_text=TITLES[i] if i<3 else "定高比剩余功率  /  真空速"
            metric_buttons.append(item)
        var half:=(size.x-26.)*.5
        C.field(self,["海平面","2,000 m","5,000 m","8,000 m","11,000 m"],0,10.,size.y-196.,half,34.,
            func(i):estimate.air([0.,2000.,5000.,8000.,11000.][i]);queue_redraw())
        var speeds:Array=[]
        for i in 6:speeds.append(SPD.format_speed(100.+50.*i,aircraft_id))
        C.field(self,speeds,roundi((sample_speed-100.)/50.),16.+half,size.y-196.,half,34.,
            func(i):sample_speed=100.+50.*i;queue_redraw()).name="SampleSpeed"
    tooltip_text="标准大气、最大可用推力、平飞等效阻力估算。计入当前内油和外挂。未计爬升角配平、风、推力过渡和机体损伤。"

func update_external(kg:float,external_fuel:float,ratio:float,stores_cd:=-1.)->void:
    stores=kg
    estimate.external=kg
    estimate.external_fuel=external_fuel
    estimate.stores_cd=stores_cd
    update_mass(ratio)

func update_mass(ratio:float)->void:
    fuel=float(aircraft.get("fuel_capacity_kg",0.))*ratio
    total=aircraft.get("mass_empty_equipped_kg",0.)+fuel+stores
    estimate.update(ratio)
    queue_redraw()

func _ink(text:String,at:Vector2,px:int,col:Color,font:=0)->void:
    draw_string(C.font(font),at,C.UI.text(text),HORIZONTAL_ALIGNMENT_LEFT,-1,px,col)

func _draw()->void:
    if detail==0:return
    draw_rect(Rect2(Vector2.ZERO,size),C.FLOATING)
    var area:=float(aircraft.get("area_m2",0.))
    var entries:=[["起飞质量","%.0f kg"%total,"cube"],["翼载荷","%.0f kg/m²"%(total/maxf(area,.01)),"pressure"],
        ["海平面平飞估速",SPD.format_speed(estimate.speed_limit,aircraft_id) if estimate.speed_limit>0. else "—","windy"],
        ["海平面爬升估值","%.1f m/s"%estimate.best_rate if estimate.best_rate>0. else "—","chart--line"],
        ["静推重比","%.2f"%estimate.dry_ratio,"activity"],["内油 / 外挂","%.0f / %.0f kg"%[fuel,stores],"layers"]]
    if detail==2:
        entries.append_array([["机长","%.2f m"%aircraft.length_m,"arrow--right"],["翼展","%.2f m"%aircraft.span_m,"grid"],["机翼面积","%.2f m²"%area,"layers"],["发动机","%d 台"%int(aircraft.get("engine_count",0)),"activity"],
            ["临界迎角","%.1f°"%aircraft.get("critical_aoa_deg",0.),"windy"],["正过载限制","%.1f g"%aircraft.get("limit_g",0.),"chart--line"]])
    for i in entries.size():
        var y:=43.+(i/2)*47.
        var x:=11.+(size.x*.5-4.)*(i%2)
        if detail==2 and size.y<568.:
            var step:=(size.y-282.)/6.
            var label_:String={2:"平飞估速",3:"爬升估计",5:"内油 / 外挂"}.get(i,entries[i][0])
            var text_:String=entries[i][1]
            var space:=size.x*.5-17.
            label_=C.UI.text(label_)
            var span:=C.font().get_string_size(label_,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
            var digits:=clampi(floori(14.*(space-span-5.)/maxf(1.,C.font(2).get_string_size(text_,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x)),12,14)
            if i==5 and digits==12:text_=text_.replace(" / ","/")
            var at:=46.+(i/2)*step+step*.5+5.
            _ink(label_,Vector2(x,at),13,C.MUTED)
            draw_string(C.font(2),Vector2(x+span+4.,at),text_,HORIZONTAL_ALIGNMENT_RIGHT,space-span-4.,digits,C.INK)
            continue
        if detail==2:
            if not icons.has(entries[i][2]):icons[entries[i][2]]=C.icon(entries[i][2])
            draw_texture_rect(icons[entries[i][2]],Rect2(x,y+5.,16.,16.),false,C.PALE)
            x+=22.
        var legend:=C.UI.text(entries[i][0])
        var max_width:=size.x*.5-(38. if detail==2 else 18.)
        var scale_px:=clampi(floori(14.*max_width/maxf(1.,C.font(0).get_string_size(legend,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x)),11,14)
        draw_string(C.font(0),Vector2(x,y+19.),legend,HORIZONTAL_ALIGNMENT_LEFT,max_width,scale_px,C.MUTED)
        _ink(entries[i][1],Vector2(x,y+41.),17,C.INK,2)
    if detail!=2:return
    var perf:=estimate.point(sample_speed)
    var q:=.5*estimate.density*sample_speed*sample_speed
    _ink("动压 %.1f kPa    推力 %.1f kN"%( [q*.001,perf.x*.001] ),Vector2(13.,size.y-139.),14,C.INK,2)
    _ink("阻力 %.1f kN    "%(perf.y*.001)+("余功率 %.1f m/s"%perf.z if is_finite(perf.z) else "升力不足"),Vector2(13.,size.y-118.),14,C.MUTED,2)
    var graph:=Rect2(17.,size.y-84.,size.x-34.,59.)
    _ink(TITLES[plot] if plot<3 else "比剩余功率 (m/s)  /  真空速 (%s)"%SPD.unit(aircraft_id),Vector2(16.,graph.position.y-8.),14,C.MUTED)
    _ink("估算",Vector2(size.x-53.,graph.position.y-8.),14,C.PALE)
    var path:=PackedVector2Array()
    var samples:Array=aircraft.get("pitch_moment" if plot==1 else "lift",[])
    var low:=0.
    var high:=.001
    if plot==3:
        samples=[]
        for v in range(50,551,10):
            var rate:=estimate.point(v).z
            if is_finite(rate):samples.append([v,rate])
    for sample in samples:
        var a:=float(sample[0])
        if plot!=3 and (a< -20. or a>45.):continue
        var v:=float(sample[1])
        if plot==0 or plot==2:v*=preload("res://performance.gd").curve(preload("res://performance.gd").COMPRESS,sample_speed/estimate.sound)
        if plot==2:v=aircraft.parasite_cd+aircraft.induced_factor*v*v+preload("res://performance.gd").curve(preload("res://performance.gd").WAVE,sample_speed/estimate.sound)+estimate.stores_drag()
        path.append(Vector2(a,v))
        low=minf(low,v)
        high=maxf(high,v)
    if path.size()<2:return
    for i in 5:
        var x:=graph.position.x+graph.size.x*i*.25
        draw_line(Vector2(x,graph.position.y),Vector2(x,graph.end.y),C.RULE)
    for i in 3:
        var y:=graph.position.y+graph.size.y*i*.5
        draw_line(Vector2(graph.position.x,y),Vector2(graph.end.x,y),C.RULE)
    var first:=path[0].x
    var last:=path[-1].x
    for i in path.size():
        path[i]=graph.position+graph.size*Vector2((path[i].x-first)/maxf(1.,last-first),(high-path[i].y)/(high-low))
    draw_polyline(path,C.PALE,2.3,true)
    var start_label:="%.0f"%(first*SPD.factor(aircraft_id)) if plot==3 else "%d°"%first
    var end_label:="%.0f"%(last*SPD.factor(aircraft_id)) if plot==3 else "%d°"%last
    _ink(start_label,Vector2(16.,graph.end.y+19.),13,C.MUTED,2)
    draw_string(C.font(2),Vector2(graph.end.x-54.,graph.end.y+19.),end_label,HORIZONTAL_ALIGNMENT_RIGHT,54.,13,C.MUTED)
    _ink("%.2f … %.2f"%[low,high],Vector2(size.x*.5-52.,graph.end.y+19.),13,C.MUTED,2)
