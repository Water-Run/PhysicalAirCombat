# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Physical instrument textures. Upper left and right are ADI and HSI.
## Lower cells contain radar, moving map, engine readouts and annunciators.
const TYPE = preload("res://fonts/IBMPlexMono-Medium.ttf")
const PAPER := Color("f1ede0")
const WARM := Color("ffbf66")
const GREEN := Color("88fba5")
const FAINT := Color("427854")
const MODES := ["NAV","A/A","V/S","BST","HMS","SKR","A/G"]
var russian:=false
var s:Dictionary={}
var p:Dictionary={}

func line(a:Vector2,b:Vector2,c:Color,w:=3.) -> void:
    draw_line(a,b,c,w,true)

func poly(points:Array,c:Color,width:=3.) -> void:
    draw_polyline(PackedVector2Array(points),c,width,true)

func ring(o:Vector2,r:float,col:Color,w:=3.,a:=0.,b:=TAU) -> void:
    draw_arc(o,r,a,b,96,col,w,true)

func txt(t:String,q:Vector2,size_px:int,col:=PAPER,align:=0) -> void:
    var width:=TYPE.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px).x
    draw_string(TYPE,q+Vector2(-width*(align+1)*.5,size_px*.35),t,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px,col)

func needle(a:float,d:float) -> Vector2:
    return Vector2(sin(a),-cos(a))*d

func _draw() -> void:
    draw_rect(Rect2(0,0,1024,1536),Color("06080a"))
    if s.is_empty():
        return
    _attitude()
    _compass()
    if s.powered:
        _radar()
        _map()
    _engine()
    _annunciators()
    draw_set_transform(Vector2.ZERO,0.)

func _attitude() -> void:
    var origin:=Vector2(256,256)
    var bank:float=deg_to_rad(s.roll)
    var pitch:float=clampf(s.pitch,-85.,85.)
    var offset:=pitch*4.6
    # Project the plane onto a round instrument. Sample only the visible cap
    # to keep a large pitch excursion out of the adjacent atlas cells.
    draw_set_transform(origin,-bank)
    draw_circle(Vector2.ZERO,220.,Color("265071") if not russian else Color("406586"))
    var limit:=clampf(offset,-219.999,219.999)
    var over:=asin(limit/220.)
    var earth:=PackedVector2Array()
    for j in 65:
        var h:=lerpf(over,PI-over,float(j)/64.)
        earth.append(Vector2(cos(h),sin(h))*220.)
    if earth.size()>2:
        draw_colored_polygon(earth,Color("75422b") if not russian else Color("694736"))
    if absf(offset)<220.:
        var r:=sqrt(220.*220.-offset*offset)
        line(Vector2(-r,offset),Vector2(r,offset),Color("ffead3"),5.)
    for i in range(-17,18):
        if i==0:
            continue
        var y:=offset-23.*i
        if absf(y)>163.:
            continue
        var half:=74. if i%2==0 else 35.
        line(Vector2(-half,y),Vector2(half,y),PAPER,3.)
        if i%2==0:
            txt(str(abs(i*5)),Vector2(half+27.,y),25)
            txt(str(abs(i*5)),Vector2(-half-27.,y),25)
    draw_colored_polygon(PackedVector2Array([Vector2(0,-196),Vector2(-12,-218),Vector2(12,-218)]),WARM)
    draw_set_transform(origin,0.)
    ring(Vector2.ZERO,238.,Color("111212"),32.)
    for d in [-90,-60,-45,-30,-20,-10,0,10,20,30,45,60,90]:
        var a:=deg_to_rad(float(d))
        line(needle(a,243.),needle(a,219. if d%30==0 else 228.),PAPER,4.)
    var indices:=[Vector2(-172,0),Vector2(-66,0),Vector2(-49,20),Vector2.ZERO,
        Vector2(49,20),Vector2(66,0),Vector2(172,0)]
    poly(indices,Color("161714"),15.)
    poly(indices,Color("ffbf34"),7.)
    line(Vector2(-71,184),Vector2(71,184),PAPER,4.)
    draw_circle(Vector2(clampf(s.beta*4.5,-66.,66.),184.),10.,Color("1d2124"))
    if not s.powered:
        draw_rect(Rect2(34,-153,83,33),Color("ba4428"))
        txt("OFF",Vector2(75,-137),24)

func _compass() -> void:
    var o:=Vector2(768,256)
    var heading:=deg_to_rad(s.heading)
    draw_set_transform(o,0.)
    draw_circle(Vector2.ZERO,248.,Color("0b1012"))
    var cardinal:=["N","3","6","E","12","15","S","21","24","W","30","33"]
    for step in 72:
        var a:=deg_to_rad(step*5.)-heading
        line(needle(a,241.),needle(a,205. if step%6==0 else 220.),PAPER,6. if step%6==0 else 2.)
        if step%6==0:
            draw_set_transform(o,a)
            txt(cardinal[step/6],Vector2(0,-170),37)
            draw_set_transform(o,0.)
    draw_set_transform(o,deg_to_rad(s.bearing)-heading)
    poly([Vector2(-18,-155),Vector2(0,-203),Vector2(18,-155)],WARM,7.)
    line(Vector2(0,-196),Vector2(0,-78),WARM,7.)
    line(Vector2(0,73),Vector2(0,188),WARM,7.)
    ring(Vector2.ZERO,106.,Color("8a928b"),2.)
    draw_set_transform(o,0.)
    line(Vector2(-54,0),Vector2(54,0),PAPER,8.)
    line(Vector2(0,-77),Vector2(0,68),PAPER,8.)
    line(Vector2(-21,52),Vector2(21,52),PAPER,8.)
    poly([Vector2(-14,-243),Vector2(0,-217),Vector2(14,-243)],WARM,6.)

func _radar() -> void:
    draw_set_transform(Vector2(0,512),0.)
    var green:=Color("a0ed8a") if russian else Color("8dffb8")
    var box:=Rect2(57,55,409,393)
    draw_rect(box,Color("08211f"))
    var range_m:=60000. if int(s.mode) in [1,2] else 15000.
    var spread:=60. if int(s.mode) in [1,2] else 23.
    for j in 9:
        var x:=box.position.x+box.size.x*float(j)/8.
        var y:=box.position.y+box.size.y*float(j)/8.
        line(Vector2(x,55),Vector2(x,448),FAINT,1.35)
        line(Vector2(57,y),Vector2(466,y),FAINT,1.35)
        if j%2==0:
            txt(str(int(range_m*(8-j)/8000.)),Vector2(28,y),22,green)
            txt(str(int(spread*(j-4)/4.)),Vector2(x,477),23,green)
    txt(MODES[clampi(int(s.mode)-1,0,6)],Vector2(53,26),27,green,-1)
    txt("%d KM"%int(range_m/1000.),Vector2(466,26),26,green,1)
    if s.radar:
        var scan:float=clampf(s.scanAngle/spread,-1.,1.)*.5+.5
        var x:float=box.position.x+scan*box.size.x
        for j in 13:
            var u:=float(13-j)/13.
            line(Vector2(x-j*2,55),Vector2(x-j*2,448),Color(green,u*u*.51),2.1)
    else:
        txt("STBY",Vector2(256,256),39,green)
    var cursor:Array=s.get("cursor",[0,0])
    var selector:=Vector2(262.+197.*cursor[0],252.+183.*cursor[1])
    for side in [-1.,1.]:
        line(selector+Vector2(11.*side,-13.),selector+Vector2(11.*side,13.),green,3.)
    for target in s.tracks:
        var bearing:float=wrapf(target.bearing-s.heading,-180.,180.)
        if absf(bearing)>spread or target.distance>range_m:
            continue
        var v:=Vector2(box.position.x+(.5+bearing/(2.*spread))*box.size.x,448.-393.*target.distance/range_m)
        var shade:=Color("94dce6") if target.friendly else green
        shade.a=clampf(1.-float(target.age)*.33,.21,1.)
        if target.shared:
            ring(v,9.,shade)
        else:
            line(v-Vector2(10,0),v+Vector2(10,0),shade,6.)
        if target.selected:
            draw_rect(Rect2(v-Vector2(20,15),Vector2(40,30)),shade,false,3.)
        if target.locked:
            ring(v,27.,shade,4.)
    poly([Vector2(240,445),Vector2(261,422),Vector2(282,445)],green,4.)

func _map() -> void:
    draw_set_transform(Vector2(768,768),0.)
    draw_circle(Vector2.ZERO,203.,Color("091911"))
    ring(Vector2.ZERO,193.,GREEN,3.)
    ring(Vector2.ZERO,98.,FAINT)
    var bearing:float=deg_to_rad(s.bearing-s.heading)
    for k in 36:
        var a:float=deg_to_rad(10.*k-s.heading)
        line(needle(a,192.),needle(a,176. if k%3==0 else 185.),GREEN,2.)
        if k%3==0:
            txt(str(k) if k else "N",needle(a,214.),23,GREEN)
    line(Vector2.ZERO,needle(bearing,184.),GREEN)
    var waypoint:=needle(bearing,clampf(s.range/42000.,.06,.82)*203.)
    ring(waypoint,11.,GREEN)
    line(Vector2(-24,0),Vector2(24,0),PAPER,4.)
    line(Vector2(0,27),Vector2(0,-29),PAPER,4.)
    line(Vector2(-13,19),Vector2(13,19),PAPER,4.)
    txt("NAV",Vector2(-232,-224),27,GREEN,-1)
    txt("%4.1f NM"%(s.range/1852.),Vector2(235,-224),25,GREEN,1)
    txt("FUEL %04d"%int(s.fuel*2.20462),Vector2(-236,224),24,GREEN,-1)
    txt("N2 %02d"%int(s.engines[0].n2),Vector2(229,224),24,GREEN,1)

func _engine() -> void:
    draw_set_transform(Vector2(0,1024),0.)
    if not s.powered:
        return
    var a:Dictionary=s.engines[0]
    var b:Dictionary=s.engines[-1]
    var labels:=["ОБ","Т °","ГД","КГ","В"] if russian else ["RPM","EGT","FF","OIL","FUEL"]
    var readings:Array=[a.n2,a.egt,s.pressure[0]*210.,s.fuel,s.volts] if russian else [
        a.n2,a.egt,a.flow*2.20462,a.oil,s.fuel*2.20462]
    var maxima: Array=[100.,920.,210.,3400.,29.] if russian else [100.,990.,9200.,82.,4520.]
    var right: Array=[b.n2,b.egt,s.pressure[1]*210.]
    for k in 5:
        var y:=52.+101.*k
        draw_rect(Rect2(4,y-41,504,77),Color("0f181a"))
        txt(labels[k],Vector2(14,y),39,PAPER,-1)
        var two:=russian and k<3
        txt("%d"%roundi(readings[k]),Vector2(306 if two else 481,y),49,WARM,1)
        if two:
            txt("%d"%roundi(right[k]),Vector2(485,y),49,WARM,1)
        line(Vector2(11,y+43),Vector2(11.+487.*clampf(readings[k]/maxima[k],0.,1.),y+43),GREEN,7.)

func _annunciators() -> void:
    draw_set_transform(Vector2(512,1024),0.)
    var labels:=["ПОЖАР","ГИДР","ГЕН","ТОПЛ","ШАССИ","ЩИТОК","ТОРМ","УГОЛ"] if russian else [
        "FIRE","HYD","GEN","FUEL","GEAR","FLAP","BRK","AOA"]
    var fire:=false
    for engine in s.engines:
        fire=fire or engine.fire>.05
    var active:=[fire,minf(s.pressure[0],s.pressure[1])<.37,not s.generator,s.lowFuel,
        p.gear>.987,p.surfaces[4]>.05,s.parking or s.brake>.23,s.stalls or s.overload]
    for k in 8:
        var q:=Vector2(64+128*(k%4),29+59*(k/4))
        var on:bool=active[k] and s.powered
        var light:=Color("ff3721") if k in [0,7] else GREEN if k in [4,5] else WARM
        draw_rect(Rect2(q-Vector2(61,26),Vector2(122,52)),light if on else Color("171a17"))
        txt(labels[k],q,28,Color("09100f") if on else Color("5f6254"))
