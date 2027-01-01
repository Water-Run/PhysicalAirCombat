# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Schematic drawings. The input is a normalized illustration control,
## deliberately independent of the aircraft control bindings.
const C=preload("res://carbon.gd")
var kind:=""
var t:=.64
var caption:Label
var swept:=false

# A caption explains what can be read from the drawing, independently of
# the slider, the current setting and the adjacent historical photograph.
const CAPTIONS:={
    "aileron":["机头朝上。两翼外侧后缘的箭头方向相反，表示两片副翼差动。","Plan view, nose up. Opposite arrows at the outer trailing edges show differential aileron movement."],
    "spoileron":["后掠角改变时，对照亮起的扰流板与左右平尾。橙色长箭头标出阻力方向。","Compare the highlighted spoilers and tailplanes as sweep changes. Long orange arrows indicate drag."],
    "elevator":["浅色部分是安定面。只有铰链后方的升降舵改变角度。","Only the elevator behind the hinge changes angle relative to the fixed forward surface."],
    "stabilator":["虚线随整片平尾转动。前缘和后缘都相对转轴移动。","The dashed chord turns with the entire tailplane. Both leading and trailing edges move about the pivot."],
    "canard":["从侧面看，鸭翼在主翼前方。橙色箭头标出前翼受力的变化。","The side view places the foreplane ahead of the wing. The orange arrow shows the change in foreplane force."],
    "rudder":["从上方看，尾部箭头表示方向舵偏转，机头的橙色箭头表示偏航方向。","From above, compare the rudder deflection at the tail with the orange yaw arrow at the nose."],
    "flaps":["青色区域位于左右机翼后缘内侧，箭头表示两侧襟翼一起伸出。","The highlighted inboard trailing edges extend together on the two wings."],
    "slats":["两翼前缘的青色条带向前移动。图中用间距变化表示缝翼伸出。","The highlighted strips move ahead of both leading edges. The opening gap illustrates slat extension."],
    "spoiler":["两侧板面在机翼上表面同时升起。与后缘襟翼对照，可见两种装置的位置不同。","The panels rise together on the upper wing surfaces. Compare their position with the trailing-edge flaps."],
    "airbrake":["俯视图中减速板位于机身中部。箭头表示展开程度，具体安装位置随机型而异。","The panel is on the centre fuselage in this example. The arrow illustrates extension. Location varies by aircraft."],
    "aoa":["来流沿水平方向进入。橙色圆弧量的是翼弦和来流的夹角。","Air approaches horizontally. The orange arc marks the angle between the chord and the incoming flow."],
    "jet":["空气从左侧进入。外涵气流绕过核心机，内涵气流经过压气机、燃烧室和涡轮。","Air enters from the left. The bypass stream goes around the core, while the core stream passes through compressor, combustor and turbine."],
    "turbojet":["从左向右依次是进气、压缩、燃烧、涡轮做功与喷气。图中级数为示意。","Follow the flow from intake through compression, combustion and turbine work to the exhaust. Stage counts are illustrative."],
    "radar":["扇区表示扫描范围，摆动的线表示天线当前指向。橙点是示例回波。","The sector shows scan coverage. The moving line indicates antenna bearing and the orange dot represents a sample echo."],
    "seat":["由左到右分列抛盖、离轨、助推、人椅分离和主伞充气。各段间距不代表实际用时。","The five stages show canopy release, rail exit, boost, separation and main inflation. Spacing is schematic."]}

static func explanation(mode:String,lang:String)->String:
    return preload("res://wiki_studies.gd").localized(CAPTIONS[mode],lang) if CAPTIONS.has(mode) else ""

const KEYS:={
    "左翼":"Left","右翼":"Right","俯视示意    ·    机头朝上":"Plan view · Nose up",
    "平尾差动":"Differential tails","亮色板面展开   ·   橙色长箭头指示阻力":"Raised panels · Orange arrows show drag",
    "来流":"Airflow","橙色弧    弦线与来流的夹角":"Orange arc · Incidence to flow",
    "转轴":"Pivot","整片转动":"Whole surface pivots","前段固定    ·    后缘绕轴转动":"Fixed front · Moving rear",
    "鸭翼":"Canard","重心":"CG","主翼":"Wing","侧视示意    ·    橙色箭头表示前翼受力变化":"Side view · Change in foreplane force",
    "压气机":"Compressor","燃烧室":"Combustor","涡轮":"Turbine","外涵道":"Bypass","进气":"Inlet","喷口":"Nozzle",
    "天线在扇区内扫过":"Antenna sweep","示意回波":"Echo",
    "差动平尾":"Tails","扰流板与平尾":"Panels + tails","右滚":"Right","左滚":"Left","回中":"Neutral",
    "右滚  ·  左下 / 右上":"Roll right · L down / R up","左滚  ·  左上 / 右下":"Roll left · L up / R down",
    "两侧回中":"Both neutral","抬头力矩":"Nose-up moment","低头力矩":"Nose-down moment","前翼中立":"Canard neutral",
    "机头右偏":"Nose right","机头左偏":"Nose left","方向舵回中":"Rudder neutral",
    "后缘上偏  ·  抬头力矩":"Edge up · Nose up","后缘下偏  ·  低头力矩":"Edge down · Nose down","中立位置":"Neutral",
    "迎角":"Angle of attack","天线方位":"Antenna bearing","抛盖":"Canopy release","离轨":"Rail exit","助推":"Boost",
    "人椅分离":"Separation","主伞充气":"Main inflation","转子与喷流":"Spool and jet","展开比例":"Extension",
    "展开机翼":"Wings out","大后掠":"Swept","拖动滑块查看变化":"Drag the slider to compare settings"}

static func legend(text:String)->String:
    if C.UI.language.begins_with("zh"):return C.UI.text(text)
    return KEYS.get(text,text)

func setup(mode:String)->void:
    kind=mode
    name="Diagram"
    var slider:=HSlider.new()
    slider.name="DiagramPosition"
    slider.min_value=-1 if mode in ["spoileron","aileron","rudder","elevator","stabilator","canard","aoa","radar"] else 0
    slider.max_value=1.
    slider.step=.01
    slider.value=t
    slider.tooltip_text=legend("拖动滑块查看变化")
    C.place(self,slider,19.,size.y-49.,size.x-38.,32.)
    caption=C.label(self,"",19.,9.,size.x-36.,32.,15,C.TEAL,1)
    if kind=="spoileron":
        caption.size.x=size.x-148.
        var sweep:=C.button(self,legend("展开机翼"),size.x-119.,8.,109.,31.,Callable(),"dark","",14)
        sweep.name="Sweep"
        sweep.pressed.connect(func():
            swept=not swept
            sweep.text=legend("大后掠" if swept else "展开机翼")
            _update_value(t))
    slider.value_changed.connect(_update_value)
    _update_value(t)

func _update_value(value:float)->void:
    t=value
    var note:=""
    match kind:
        "spoileron":note=legend("差动平尾" if swept else "扰流板与平尾")+" · "+legend("右滚" if t>.04 else "左滚" if t<-.04 else "回中")
        "aileron":note="右滚  ·  左下 / 右上" if t>.04 else "左滚  ·  左上 / 右下" if t<-.04 else "两侧回中"
        "canard":note="抬头力矩" if t>.04 else "低头力矩" if t<-.04 else "前翼中立"
        "rudder":note="机头右偏" if t>.04 else "机头左偏" if t<-.04 else "方向舵回中"
        "elevator","stabilator":note="后缘上偏  ·  抬头力矩" if t>.04 else "后缘下偏  ·  低头力矩" if t<-.04 else "中立位置"
        "aoa":note=legend("迎角")+"    %+.1f°"%(t*20.)
        "radar":note=legend("天线方位")+"    %+.0f°"%(t*60.)
        "seat":note=["抛盖","离轨","助推","人椅分离","主伞充气"][mini(int(t*5.),4)]
        "jet","turbojet":note=legend("转子与喷流")+"    %d %%"%roundi(t*100.)
        _:note=legend("展开比例")+"    %d %%"%roundi(t*100.)
    caption.text=legend(note)
    caption.add_theme_font_size_override("font_size",preload("res://handbook.gd").point_size(caption.text,C.font(1),caption.size.x,15,11))
    queue_redraw()

func _shape(points:Array,fill:Color,edge:=C.MUTED)->void:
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

func _text(x:float,y:float,note:String,ink:=C.INK)->void:
    draw_string(C.font(0),Vector2(x,y),legend(note),HORIZONTAL_ALIGNMENT_LEFT,-1,14,ink)

func _plane()->void:
    for sign_ in [-1.,1.]:
        _basis(Vector2(sign_,1.))
        _shape([[7,-46],[54,-10],[154,23],[157,45],[137,48],[12,30]],C.GRID)
        _shape([[6,50],[60,72],[61,85],[9,81]],C.GRID)
        var ink:=C.TEAL if kind!="aileron" or sign_*t>=0. else C.TRAJECTORY
        if kind=="aileron":
            _shape([[88,29],[149,35],[149,47],[88,41]],ink.darkened(.25),ink)
            _arrow(Vector2(118,31),Vector2(118,31-52.*sign_*t),ink)
        elif kind=="flaps":
            _shape([[23,18],[84,28],[84,40+t*8],[23,31+t*8]],C.TEAL.darkened(.38),C.TEAL)
            _arrow(Vector2(56,46),Vector2(56,46+t*36),C.TEAL)
        elif kind=="slats":
            _shape([[33,-26-t*9],[148,14-t*9],[149,21-t*9],[34,-18-t*9]],C.TEAL.darkened(.45),C.TEAL)
            _arrow(Vector2(97,-9),Vector2(97,-9-t*37),C.TEAL)
        elif kind=="spoiler":
            _shape([[28,6],[86,17],[86,22+t*7],[28,12+t*7]],C.TEAL.darkened(.4),C.TEAL)
            _arrow(Vector2(55,10),Vector2(55,10-t*46),C.TEAL)
    _basis()
    _shape([[-14,-33],[-10,-69],[0,-96],[10,-69],[14,-33],[12,42],[7,86],[-7,86],[-12,42]],C.RULE)
    _shape([[-6,-40],[0,-64],[6,-40],[4,-26],[-4,-26]],C.CANVAS)
    draw_line(Vector2(0,-97),Vector2(0,94),C.MUTED,1.)
    if kind=="rudder":
        _arrow(Vector2(0,51),Vector2(t*43.,83.),C.TEAL)
        _arrow(Vector2(0,-86),Vector2(t*46.,-86.),C.TRAJECTORY)
    if kind=="airbrake":
        draw_rect(Rect2(-10,-17,20,44),C.TEAL.darkened(.37))
        _arrow(Vector2(0,12),Vector2(t*65.,12.-t*52.),C.TEAL)
    _text(-157,-64,"左翼")
    _text(123,-64,"右翼")
    _text(-77,114,"俯视示意    ·    机头朝上")

func _tomcat()->void:
    for sign_ in [-1.,1.]:
        _basis(Vector2(sign_,1.))
        _shape([[8,-45],[42,-26],[32,60],[8,67]],C.GRID)
        _shape([[14,-27],[28,-24],[27,73],[17,73]],C.RULE)
        _shape([[26,-27],[52,-23],[49,14],[23,32]],C.GRID)
        var v:float=t*sign_
        var ink:=C.MUTED if absf(v)<.04 else C.TEAL if v>0. else C.TRAJECTORY
        _shape([[25,44],[66,69],[61,85],[22,75]],ink.darkened(.47),ink)
        _arrow(Vector2(48,73),Vector2(48,73-23.*v),ink)
        _shape([[31,6],[36,32],[35,56],[31,53]],C.MUTED)
        _basis(Vector2(sign_,1.),sign_*(.82 if swept else .0),Vector2(41.*sign_,-14.))
        _shape([[0,-8],[115,29],[116,44],[0,25]],C.GRID)
        for j in 4:
            var x:=9.+j*22.
            var y:=12.+x*.18
            var lift:=maxf(0.,v) if not swept else 0.
            _shape([[x,y],[x+20,y+3.6],[x+20,y+9.+lift*6.],[x,y+5.4+lift*6.]],
                C.GRID.lerp(C.TEAL,lift),C.TEAL if lift>.04 else C.MUTED)
        if not swept and v>.04:_arrow(Vector2(61,24),Vector2(61,24+36*v),C.TRAJECTORY)
    _basis()
    _shape([[-11,25],[-12,-47],[-7,-74],[0,-101],[7,-74],[12,-47],[11,25]],C.RULE)
    _shape([[-6,-45],[0,-77],[6,-45],[4,-27],[-4,-27]],C.CANVAS)
    _text(-151,-63,"左翼")
    _text(119,-63,"右翼")
    _text(-117,112,"平尾差动" if swept else "亮色板面展开   ·   橙色长箭头指示阻力",C.TEAL)

func _foil()->void:
    for i in range(-2,3):
        var h:=float(i)*28.
        _arrow(Vector2(-158,h),Vector2(-100,h),C.PALE)
    _text(-156,-76,"来流",C.PALE)
    var angle:=t*.349
    var all:=kind=="stabilator"
    if kind=="aoa" or all:_basis(Vector2.ONE,angle if kind=="aoa" else -angle)
    if kind=="aoa" or all:
        _shape([[-87,0],[-81,-9],[-59,-15],[-27,-16],[41,-10],[134,0],[21,7],[-48,8],[-79,6]],C.GRID,C.TEAL)
        draw_dashed_line(Vector2(-87,0),Vector2(134,0),C.INK,1.,5.)
        _basis()
    else:
        _shape([[-87,0],[-81,-8],[-60,-14],[-23,-16],[42,-9],[42,7],[-48,8],[-79,6]],C.GRID)
        _basis(Vector2.ONE,-angle,Vector2(46,0))
        _shape([[0,-8],[88,0],[0,7]],C.TEAL.darkened(.4),C.TEAL)
        _basis()
    var hinge:=Vector2.ZERO if all else Vector2(46,0)
    if kind=="aoa":
        draw_dashed_line(Vector2(-96,0),Vector2(15,0),C.PALE,1.4,5.)
        draw_arc(Vector2.ZERO,66.,minf(PI,PI+angle),maxf(PI,PI+angle),36,C.TRAJECTORY,2.,true)
        _text(-83,99,"橙色弧    弦线与来流的夹角",C.TRAJECTORY)
    else:
        draw_circle(hinge,4.5,C.TRAJECTORY)
        _text(hinge.x-24,47,"转轴",C.TRAJECTORY)
        _text(-96,99,"整片转动" if all else "前段固定    ·    后缘绕轴转动")

func _canard()->void:
    _shape([[-159,2],[-119,-12],[-90,-16],[-77,-25],[-46,-26],[-12,-16],[83,-16],[115,-55],
        [130,-55],[123,-15],[145,-11],[145,9],[50,17],[-70,16],[-83,30],[-94,29],[-114,12]],C.GRID)
    _shape([[-16,2],[73,-5],[107,1],[85,7],[-16,7]],C.RULE)
    _basis(Vector2.ONE,t*.37,Vector2(-64.,-9.))
    _shape([[-31,0],[-12,-3],[29,0],[-8,4]],C.TEAL,C.TEAL)
    _basis()
    draw_circle(Vector2(-64,-9),3.,C.INK)
    draw_circle(Vector2(13,3),4.,C.INK)
    draw_dashed_line(Vector2(-64,3),Vector2(13,3),C.MUTED,1.,4.)
    _arrow(Vector2(-64,-9),Vector2(-64,-9-68.*t),C.TRAJECTORY)
    _text(-148,-79,"鸭翼",C.TEAL)
    _text(-7.,41.,"重心")
    _text(64.,35.,"主翼")
    _text(-147,98,"侧视示意    ·    橙色箭头表示前翼受力变化",C.TRAJECTORY)

func _jet()->void:
    var fan:=kind=="jet"
    var outer:=54. if fan else 32.
    for h in [-1.,1.]:
        _basis(Vector2(1.,h))
        _shape([[-115,outer],[-105,outer+8],[-15,outer+4],[13,outer-6],[-106,outer-1]],C.GRID)
        _shape([[-87,29],[-10,23],[30,24],[115,16],[109,25],[33,30],[-79,35]],C.GRID)
        if fan:_arrow(Vector2(-149,42),Vector2(63+t*65.,42.),C.PALE)
        for i in 6:
            draw_line(Vector2(-72+10*i,9),Vector2(-68+10*i,25-i*.9),C.TEAL,2.3,true)
        for i in 3:
            draw_line(Vector2(33+11*i,8),Vector2(29+11*i,22),C.INK,3.,true)
        draw_line(Vector2(-100,3),Vector2(-107,outer-3),C.PALE,4.,true)
    _basis()
    draw_rect(Rect2(-14,-19,39,38),C.TRAJECTORY.darkened(.64-.45*t))
    draw_line(Vector2(-112,0),Vector2(78,0),C.MUTED,9.,true)
    _arrow(Vector2(-156,0),Vector2(-116,0),C.PALE)
    for i in [-1.,1.]:_arrow(Vector2(63,i*12),Vector2(92.+t*70,i*10),C.TRAJECTORY)
    _text(-79,-76,"压气机",C.TEAL)
    _text(-13,84,"燃烧室",C.TRAJECTORY)
    _text(34,-52,"涡轮")
    _text(-151,84,"外涵道" if fan else "进气",C.PALE)
    _text(97,84,"喷口",C.TRAJECTORY)

func _radar()->void:
    var o:=Vector2(0.,78.)
    for j in range(1,5):
        draw_arc(o,42.*j,-2.62,-.52,72,C.MUTED,1.,true)
    for i in range(-2,3):
        draw_line(o,o+Vector2.UP.rotated(i*PI/6.)*168.,C.MUTED,1.,true)
    var v:=Vector2.UP.rotated(t*PI/3.)
    var wedge:=PackedVector2Array([o,o+v.rotated(-.12)*166.,o+v.rotated(.12)*166.])
    draw_colored_polygon(wedge,Color(C.TEAL,.24))
    _arrow(o,o+v*173.,C.TEAL)
    draw_circle(o+Vector2.UP.rotated(.31)*123.,4.,C.TRAJECTORY)
    _text(-151,109,"天线在扇区内扫过",C.TEAL)
    _text(67,109,"示意回波",C.TRAJECTORY)

func _seat()->void:
    draw_line(Vector2(-160,78),Vector2(160,78),C.MUTED,1.5)
    for i in 5:
        var x:=-130.+i*65.
        var y:=[48.,17.,-29.,-53.,-5.][i] as float
        var active:=i==mini(4,floori(t*5.))
        var ink:=C.TEAL if active else C.MUTED
        if i<4:
            var offset:=Vector2(15.,47.) if i==3 else Vector2.ZERO
            draw_line(Vector2(x-8,y-7)+offset,Vector2(x-4,y+17)+offset,ink,4.)
            draw_line(Vector2(x-4,y+17)+offset,Vector2(x+10,y+17)+offset,ink,4.)
        if i==2:_arrow(Vector2(x,y+24),Vector2(x,y+60),C.TRAJECTORY)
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
    draw_rect(Rect2(Vector2.ZERO,size),C.CANVAS)
    for i in range(0,int(size.x),32):draw_line(Vector2(i,0),Vector2(i,size.y),C.GRID)
    for i in range(0,int(size.y),32):draw_line(Vector2(0,i),Vector2(size.x,i),C.GRID)
    var scale_:=minf((size.x-22.)/348.,(size.y-96.)/233.)
    draw_set_transform(size*.5,0.,Vector2.ONE*scale_)
    match kind:
        "spoileron":_tomcat()
        "aoa","elevator","stabilator":_foil()
        "canard":_canard()
        "jet","turbojet":_jet()
        "radar":_radar()
        "seat":_seat()
        _:_plane()
