# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Schematic drawings. The input is a normalized illustration control,
## deliberately independent of the aircraft control bindings.
const C=preload("res://carbon.gd")
const PAPER=Color("0a1522")
const EDGE=Color("7290aa")
const PLATE=Color("20384d")
const LIGHT=Color("72d6cb")
const WARM=Color("ffae67")
const KEY=Color("80b6ff")
const SOFT=Color("b8c7d9")
var kind:=""
var t:=.64
var caption:Label
var swept:=false

func setup(mode:String)->void:
    kind=mode
    name="Diagram"
    var slider:=HSlider.new()
    slider.name="DiagramPosition"
    slider.min_value=-1 if mode in ["spoileron","aileron","rudder","elevator","stabilator","aoa","radar"] else 0
    slider.max_value=1.
    slider.step=.01
    slider.value=t
    slider.tooltip_text="拖动滑块查看变化"
    C.place(self,slider,19.,size.y-49.,size.x-38.,32.)
    caption=C.label(self,"",19.,9.,size.x-36.,32.,15,LIGHT,1)
    if kind=="spoileron":
        var sweep:=C.button(self,"展开机翼",size.x-119.,8.,109.,31.,Callable(),"dark","",14)
        sweep.name="Sweep"
        sweep.pressed.connect(func():
            swept=not swept
            sweep.text="大后掠" if swept else "展开机翼"
            _update_value(t))
    slider.value_changed.connect(_update_value)
    _update_value(t)

func _update_value(value:float)->void:
    t=value
    var note:=""
    match kind:
        "spoileron":note=("差动平尾" if swept else "扰流板与平尾")+("  ·  右滚" if t>.04 else "  ·  左滚" if t<-.04 else "  ·  回中")
        "aileron":note="右滚  ·  左下 / 右上" if t>.04 else "左滚  ·  左上 / 右下" if t<-.04 else "两侧回中"
        "rudder":note="机头右偏" if t>.04 else "机头左偏" if t<-.04 else "方向舵回中"
        "elevator","stabilator":note="后缘上偏  ·  抬头力矩" if t>.04 else "后缘下偏  ·  低头力矩" if t<-.04 else "中立位置"
        "aoa":note="迎角    %+.1f°"%(t*20.)
        "radar":note="天线方位    %+.0f°"%(t*60.)
        "seat":note=["抛盖","离轨","助推","人椅分离","主伞充气"][mini(int(t*5.),4)]
        "jet","turbojet":note="转子与喷流    %d %%"%roundi(t*100.)
        _:note="展开比例    %d %%"%roundi(t*100.)
    caption.text=note
    queue_redraw()

func _shape(points:Array,fill:Color,edge:=EDGE)->void:
    var path:=PackedVector2Array()
    for p in points:path.append(Vector2(p[0],p[1]))
    draw_colored_polygon(path,fill)
    path.append(path[0])
    draw_polyline(path,edge,1.4,true)

func _arrow(a:Vector2,b:Vector2,ink:Color)->void:
    var v:=b-a
    if v.length()<1.:return
    var tip:=v.normalized()*minf(8.,v.length()*.41)
    draw_line(a,b,ink,2.2,true)
    draw_colored_polygon(PackedVector2Array([b,b-tip+tip.orthogonal()*.55,b-tip-tip.orthogonal()*.55]),ink)

func _text(x:float,y:float,note:String,ink:=SOFT)->void:
    draw_string(C.font(0),Vector2(x,y),note,HORIZONTAL_ALIGNMENT_LEFT,-1,14,ink)

func _plane()->void:
    for sign_ in [-1.,1.]:
        _basis(Vector2(sign_,1.))
        _shape([[7,-46],[54,-10],[154,23],[157,45],[137,48],[12,30]],PLATE)
        _shape([[6,50],[60,72],[61,85],[9,81]],PLATE)
        var ink:=LIGHT if kind!="aileron" or sign_*t>=0. else WARM
        if kind=="aileron":
            _shape([[88,29],[149,35],[149,47],[88,41]],ink.darkened(.25),ink)
            _arrow(Vector2(118,31),Vector2(118,31-52.*sign_*t),ink)
        elif kind=="flaps":
            _shape([[23,18],[84,28],[84,40+t*8],[23,31+t*8]],LIGHT.darkened(.38),LIGHT)
            _arrow(Vector2(56,46),Vector2(56,46+t*36),LIGHT)
        elif kind=="slats":
            _shape([[33,-26-t*9],[148,14-t*9],[149,21-t*9],[34,-18-t*9]],LIGHT.darkened(.45),LIGHT)
            _arrow(Vector2(97,-9),Vector2(97,-9-t*37),LIGHT)
        elif kind=="spoiler":
            _shape([[28,6],[86,17],[86,22+t*7],[28,12+t*7]],LIGHT.darkened(.4),LIGHT)
            _arrow(Vector2(55,10),Vector2(55,10-t*46),LIGHT)
    _basis()
    _shape([[-14,-33],[-10,-69],[0,-96],[10,-69],[14,-33],[12,42],[7,86],[-7,86],[-12,42]],Color("304d68"))
    _shape([[-6,-40],[0,-64],[6,-40],[4,-26],[-4,-26]],Color("0b2034"))
    draw_line(Vector2(0,-97),Vector2(0,94),EDGE,1.)
    if kind=="rudder":
        _arrow(Vector2(0,51),Vector2(t*43.,83.),LIGHT)
        _arrow(Vector2(0,-86),Vector2(t*46.,-86.),WARM)
    if kind=="airbrake":
        draw_rect(Rect2(-10,-17,20,44),LIGHT.darkened(.37))
        _arrow(Vector2(0,12),Vector2(t*65.,12.-t*52.),LIGHT)
    _text(-157,-64,"左翼")
    _text(123,-64,"右翼")
    _text(-77,114,"俯视示意    ·    机头朝上")

func _tomcat()->void:
    for sign_ in [-1.,1.]:
        _basis(Vector2(sign_,1.))
        _shape([[8,-45],[42,-26],[32,60],[8,67]],PLATE)
        _shape([[14,-27],[28,-24],[27,73],[17,73]],Color("334b63"))
        _shape([[26,-27],[52,-23],[49,14],[23,32]],PLATE)
        var v:float=t*sign_
        var ink:=EDGE if absf(v)<.04 else LIGHT if v>0. else WARM
        _shape([[25,44],[66,69],[61,85],[22,75]],ink.darkened(.47),ink)
        _arrow(Vector2(48,73),Vector2(48,73-23.*v),ink)
        _shape([[31,6],[36,32],[35,56],[31,53]],EDGE)
        _basis(Vector2(sign_,1.),sign_*(.82 if swept else .0),Vector2(41.*sign_,-14.))
        _shape([[0,-8],[115,29],[116,44],[0,25]],PLATE)
        for j in 4:
            var x:=9.+j*22.
            var y:=12.+x*.18
            var lift:=maxf(0.,v) if not swept else 0.
            _shape([[x,y],[x+20,y+3.6],[x+20,y+9.+lift*6.],[x,y+5.4+lift*6.]],
                PLATE.lerp(LIGHT,lift),LIGHT if lift>.04 else EDGE)
        if not swept and v>.04:_arrow(Vector2(61,24),Vector2(61,24+36*v),WARM)
    _basis()
    _shape([[-11,25],[-12,-47],[-7,-74],[0,-101],[7,-74],[12,-47],[11,25]],Color("36536b"))
    _shape([[-6,-45],[0,-77],[6,-45],[4,-27],[-4,-27]],PAPER)
    _text(-151,-63,"左翼")
    _text(119,-63,"右翼")
    _text(-117,112,"平尾差动" if swept else "亮色板面展开   ·   橙色长箭头指示阻力",LIGHT)

func _foil()->void:
    for i in range(-2,3):
        var h:=float(i)*28.
        _arrow(Vector2(-158,h),Vector2(-100,h),KEY)
    _text(-156,-76,"来流",KEY)
    var angle:=t*.349
    var all:=kind=="stabilator"
    if kind=="aoa" or all:_basis(Vector2.ONE,angle if kind=="aoa" else -angle)
    if kind=="aoa" or all:
        _shape([[-87,0],[-81,-9],[-59,-15],[-27,-16],[41,-10],[134,0],[21,7],[-48,8],[-79,6]],PLATE,LIGHT)
        draw_dashed_line(Vector2(-87,0),Vector2(134,0),SOFT,1.,5.)
        _basis()
    else:
        _shape([[-87,0],[-81,-8],[-60,-14],[-23,-16],[42,-9],[42,7],[-48,8],[-79,6]],PLATE)
        _basis(Vector2.ONE,-angle,Vector2(46,0))
        _shape([[0,-8],[88,0],[0,7]],LIGHT.darkened(.4),LIGHT)
        _basis()
    var hinge:=Vector2.ZERO if all else Vector2(46,0)
    if kind=="aoa":
        draw_dashed_line(Vector2(-96,0),Vector2(15,0),KEY,1.4,5.)
        draw_arc(Vector2.ZERO,66.,minf(PI,PI+angle),maxf(PI,PI+angle),36,WARM,2.,true)
        _text(-83,99,"橙色弧    弦线与来流的夹角",WARM)
    else:
        draw_circle(hinge,4.5,WARM)
        _text(hinge.x-24,47,"转轴",WARM)
        _text(-96,99,"整片转动" if all else "前段固定    ·    后缘绕轴转动")

func _jet()->void:
    var fan:=kind=="jet"
    var outer:=54. if fan else 32.
    for h in [-1.,1.]:
        _basis(Vector2(1.,h))
        _shape([[-115,outer],[-105,outer+8],[-15,outer+4],[13,outer-6],[-106,outer-1]],PLATE)
        _shape([[-87,29],[-10,23],[30,24],[115,16],[109,25],[33,30],[-79,35]],PLATE)
        if fan:_arrow(Vector2(-149,42),Vector2(63+t*65.,42.),KEY)
        for i in 6:
            draw_line(Vector2(-72+10*i,9),Vector2(-68+10*i,25-i*.9),LIGHT,2.3,true)
        for i in 3:
            draw_line(Vector2(33+11*i,8),Vector2(29+11*i,22),SOFT,3.,true)
        draw_line(Vector2(-100,3),Vector2(-107,outer-3),KEY,4.,true)
    _basis()
    draw_rect(Rect2(-14,-19,39,38),WARM.darkened(.64-.45*t))
    draw_line(Vector2(-112,0),Vector2(78,0),EDGE,9.,true)
    _arrow(Vector2(-156,0),Vector2(-116,0),KEY)
    for i in [-1.,1.]:_arrow(Vector2(63,i*12),Vector2(92.+t*70,i*10),WARM)
    _text(-79,-76,"压气机",LIGHT)
    _text(-13,84,"燃烧室",WARM)
    _text(34,-52,"涡轮")
    _text(-151,84,"外涵道" if fan else "进气",KEY)
    _text(97,84,"喷口",WARM)

func _radar()->void:
    var o:=Vector2(0.,78.)
    for j in range(1,5):
        draw_arc(o,42.*j,-2.62,-.52,72,EDGE,1.,true)
    for i in range(-2,3):
        draw_line(o,o+Vector2.UP.rotated(i*PI/6.)*168.,EDGE,1.,true)
    var v:=Vector2.UP.rotated(t*PI/3.)
    var wedge:=PackedVector2Array([o,o+v.rotated(-.12)*166.,o+v.rotated(.12)*166.])
    draw_colored_polygon(wedge,Color(.35,.89,.78,.3))
    _arrow(o,o+v*173.,LIGHT)
    draw_circle(o+Vector2.UP.rotated(.31)*123.,4.,WARM)
    _text(-151,109,"天线在扇区内扫过",LIGHT)
    _text(67,109,"示意回波",WARM)

func _seat()->void:
    draw_line(Vector2(-160,78),Vector2(160,78),EDGE,1.5)
    for i in 5:
        var x:=-130.+i*65.
        var y:=[48.,17.,-29.,-53.,-5.][i] as float
        var active:=i==mini(4,floori(t*5.))
        var ink:=LIGHT if active else EDGE
        if i<4:
            var offset:=Vector2(15.,47.) if i==3 else Vector2.ZERO
            draw_line(Vector2(x-8,y-7)+offset,Vector2(x-4,y+17)+offset,ink,4.)
            draw_line(Vector2(x-4,y+17)+offset,Vector2(x+10,y+17)+offset,ink,4.)
        if i==2:_arrow(Vector2(x,y+24),Vector2(x,y+60),WARM)
        if i==0:draw_arc(Vector2(x+6.,y-29.),24.,-2.75,-.26,24,ink,2.)
        if i==4:
            draw_arc(Vector2(x,y-51),29.,PI,TAU,36,ink,2.5)
            for j in [-1,1]:draw_line(Vector2(x+29*j,y-51),Vector2(x,y),ink,1.4)
        draw_circle(Vector2(x,y-13),5.8,ink)
        draw_line(Vector2(x,y-5),Vector2(x,y+12),ink,4.,true)
        _text(x-12.,100.,"0%d"%(i+1),ink)

func _basis(mirror:=Vector2.ONE,rotation_:float=0.,offset:=Vector2.ZERO)->void:
    var k:=minf((size.x-22.)/348.,(size.y-96.)/233.)
    draw_set_transform(size*.5+offset*k,rotation_,mirror*k)

func _draw()->void:
    draw_rect(Rect2(Vector2.ZERO,size),PAPER)
    for i in range(0,int(size.x),32):draw_line(Vector2(i,0),Vector2(i,size.y),Color("172635"))
    for i in range(0,int(size.y),32):draw_line(Vector2(0,i),Vector2(size.x,i),Color("172635"))
    var scale_:=minf((size.x-22.)/348.,(size.y-96.)/233.)
    draw_set_transform(size*.5,0.,Vector2.ONE*scale_)
    match kind:
        "spoileron":_tomcat()
        "aoa","elevator","stabilator":_foil()
        "jet","turbojet":_jet()
        "radar":_radar()
        "seat":_seat()
        _:_plane()
