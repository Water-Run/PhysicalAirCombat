# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
signal changed(value:int)
var detail:=1
var aircraft:Dictionary={}
var total:=0.
var fuel:=0.
var stores:=0.
var plot:=0
var icons:Dictionary={}
var heading:Button
const TITLES:=["升力系数  /  迎角","俯仰力矩系数  /  迎角","阻力系数  /  迎角"]
func configure(source:Dictionary,kg:float,ratio:float,style:int)->void:
    aircraft=source
    stores=kg
    detail=style
    update_mass(ratio)
    mouse_filter=MOUSE_FILTER_STOP
    heading=C.button(self,["机体参数","机体参数 · 简洁","机体参数 · 详细"][detail],
        0.,0.,size.x-48.,41.,func():changed.emit((detail+1)%3),"dark","analytics",16)
    heading.alignment=HORIZONTAL_ALIGNMENT_LEFT
    C.button(self,"",size.x-46.,0.,46.,41.,func():changed.emit(0 if detail else 1),
        "dark","close" if detail else "chevron--down",14)
    if detail==2:
        for i in 3:
            var item:=C.button(self,["升力","俯仰","阻力"][i],10.+i*(size.x-20.)/3.,size.y-157.,
                (size.x-20.)/3.-2.,35.,func():plot=i;queue_redraw(),"default","",15)
            item.tooltip_text=TITLES[i]

func update_mass(ratio:float)->void:
    fuel=float(aircraft.get("fuel_capacity_kg",0.))*ratio
    total=aircraft.get("mass_empty_equipped_kg",0.)+fuel+stores
    queue_redraw()

func _ink(text:String,at:Vector2,px:int,col:Color,font:=0)->void:
    draw_string(C.font(font),at,text,HORIZONTAL_ALIGNMENT_LEFT,-1,px,col)

func _draw()->void:
    if detail==0:return
    draw_rect(Rect2(Vector2.ZERO,size),Color("0d141dec"))
    var area:=float(aircraft.get("area_m2",0.))
    var entries:=[["起飞质量","%.0f kg"%total,"cube"],["翼载荷","%.0f kg/m²"%(total/maxf(area,.01)),"pressure"],
        ["机长","%.2f m"%aircraft.get("length_m",0.),"arrow--right"],["翼展","%.2f m"%aircraft.get("span_m",0.),"grid"]]
    if detail==2:
        entries.append_array([["机翼面积","%.2f m²"%area,"layers"],["发动机","%d 台"%int(aircraft.get("engine_count",0)),"activity"],
            ["临界迎角","%.1f°"%aircraft.get("critical_aoa_deg",0.),"windy"],["正过载限制","%.1f g"%aircraft.get("limit_g",0.),"chart--line"]])
    for i in entries.size():
        var y:=43.+(i/2)*54.
        var x:=11.+(size.x*.5-4.)*(i%2)
        if detail==2:
            if not icons.has(entries[i][2]):icons[entries[i][2]]=C.icon(entries[i][2])
            draw_texture_rect(icons[entries[i][2]],Rect2(x,y+5.,16.,16.),false,C.PALE)
            x+=22.
        _ink(entries[i][0],Vector2(x,y+19.),14,C.MUTED)
        _ink(entries[i][1],Vector2(x,y+41.),17,C.INK,2)
    if detail!=2:return
    var graph:=Rect2(17.,size.y-91.,size.x-34.,63.)
    _ink(TITLES[plot],Vector2(16.,graph.position.y-8.),14,C.MUTED)
    _ink("模型基线",Vector2(size.x-79.,graph.position.y-8.),14,C.PALE)
    var path:=PackedVector2Array()
    var samples:Array=aircraft.get("pitch_moment" if plot==1 else "lift",[])
    var low:=0.
    var high:=.001
    for sample in samples:
        var a:=float(sample[0])
        if a< -20. or a>45.:continue
        var v:=float(sample[1])
        if plot==2:v=aircraft.get("parasite_cd",.02)+aircraft.get("induced_factor",.12)*v*v
        path.append(Vector2(a,v))
        low=minf(low,v)
        high=maxf(high,v)
    if path.size()<2:return
    for i in 5:
        var x:=graph.position.x+graph.size.x*i*.25
        draw_line(Vector2(x,graph.position.y),Vector2(x,graph.end.y),Color("a8cceb40"))
    for i in 3:
        var y:=graph.position.y+graph.size.y*i*.5
        draw_line(Vector2(graph.position.x,y),Vector2(graph.end.x,y),Color("a8cceb40"))
    var first:=path[0].x
    var last:=path[-1].x
    for i in path.size():
        path[i]=graph.position+graph.size*Vector2((path[i].x-first)/maxf(1.,last-first),(high-path[i].y)/(high-low))
    draw_polyline(path,C.PALE,2.3,true)
    _ink("%d°"%first,Vector2(16.,graph.end.y+19.),13,C.MUTED,2)
    _ink("%d°"%last,Vector2(graph.end.x-23.,graph.end.y+19.),13,C.MUTED,2)
    _ink("%.2f … %.2f"%[low,high],Vector2(size.x*.5-52.,graph.end.y+19.),13,C.MUTED,2)
