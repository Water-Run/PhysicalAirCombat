# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Physical instrument textures. Upper left and right are ADI and HSI.
## Lower cells contain radar, moving map, engine readouts and annunciators.
const TYPE = preload("res://fonts/IBMPlexMono-Medium.ttf")
const CJK = preload("res://fonts/NotoSansSC.ttf")
const PAPER := Color("f1ede0")
const WARM := Color("ffbf66")
const GREEN := Color("88fba5")
const FAINT := Color("427854")
const MODES := ["NAV","A/A","V/S","BST","HMS","SKR","A/G"]
const MODES_ZH := ["导航","搜索","竖扫","格斗","头瞄","截获","对地"]
var russian:=false
var chinese:=false
var metric:=false
var metric_fuel_scale_kg:=2400.
var paired_metric:=false
var fulcrum:=preload("res://mig_display.gd").new()
var s:Dictionary={}
var p:Dictionary={}

func line(a:Vector2,b:Vector2,c:Color,w:=3.) -> void:
    draw_line(a,b,c,w,true)

func poly(points:Array,c:Color,width:=3.) -> void:
    draw_polyline(PackedVector2Array(points),c,width,true)

func ring(o:Vector2,r:float,col:Color,w:=3.,a:=0.,b:=TAU) -> void:
    draw_arc(o,r,a,b,96,col,w,true)

func txt(t:String,q:Vector2,size_px:int,col:=PAPER,align:=0) -> void:
    var font:Font=CJK if (chinese and t.to_utf8_buffer().size()!=t.length()) else TYPE
    var width:=font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px).x
    draw_string(font,q+Vector2(-width*(align+1)*.5,size_px*.35),t,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px,col)

## Balls of the electromechanical horizons, read off photographs. Types
## without a photograph of their own keep the first entry.
const BALLS:={"":[Color("265071"),Color("75422b"),false],
    "F-20":[Color("8fa6ba"),Color("4c3022"),true],
    "F-15C":[Color("7f95ab"),Color("191a1d"),false]}
# Fuel flow at the end of the bar, near the full afterburner of the type.
const FLOW_SPAN:={"J-10A":26000.,"J-7G":14000.}

func gyro()->bool:
    return s.get("gyroReady",true)

func flag(at:Vector2,word:String)->void:
    var font_px:=24
    var wide:=maxf(74.,17.*word.length()+20.)
    draw_rect(Rect2(at-Vector2(wide*.5,18.),Vector2(wide,36.)),Color("ba4428"))
    txt(word,at,font_px)

func needle(a:float,d:float) -> Vector2:
    return Vector2(sin(a),-cos(a))*d

func _draw() -> void:
    draw_rect(Rect2(0,0,1024,1536),Color("06080a"))
    if s.is_empty():
        return
    if p.get("id","")=="Su-15TM":
        _adi_mig(true)
        _compass()
        draw_set_transform(Vector2.ZERO,0.)
        if s.powered:_round_scope()
        draw_set_transform(Vector2.ZERO,0.)
        return
    if russian:
        _adi_mig()
        _compass()
        draw_set_transform(Vector2.ZERO,0.)
        if s.powered:
            draw_rect(Rect2(0,512,512,512),Color("091709"))
            fulcrum.draw(self,s,p,Vector2(256.,768.),1.353,true)
        _motors_mig()
        _combined()
        _fuel_tape()
        _lights_mig()
        return
    if p.get("id","") in ["J-8I","J-7G","J-12"]:_adi_mig(true)
    else:_attitude()
    _compass()
    if s.powered:
        _radar()
        _map()
    if p.get("id","")=="F-CK-1A":
        preload("res://idf_instruments.gd").draw(self,s,p)
    else:
        _engine()
        _annunciators()
    draw_set_transform(Vector2.ZERO,0.)

func _attitude() -> void:
    var origin:=Vector2(256,256)
    var id:String=p.get("id","")
    if id in ["J-10A","H-6N"] and s.powered and not gyro():
        # A lit screen drops its horizon. It does not freeze the last one.
        draw_set_transform(origin,0.)
        ring(Vector2.ZERO,220.,FAINT,3.)
        line(Vector2(-155,-155),Vector2(155,155),WARM,3.)
        line(Vector2(155,-155),Vector2(-155,155),WARM,3.)
        flag(Vector2.ZERO,"姿态")
        return
    if id=="Lightning-F6":
        _attitude_rings()
        return
    var ball:Array=BALLS.get(id,BALLS[""])
    var bank:float=deg_to_rad(s.roll)
    var pitch:float=clampf(s.pitch,-85.,85.)
    var offset:=pitch*4.6
    # Project the plane onto a round instrument. Sample only the visible cap
    # to keep a large pitch excursion out of the adjacent atlas cells.
    draw_set_transform(origin,-bank)
    draw_circle(Vector2.ZERO,220.,ball[0])
    var limit:=clampf(offset,-219.999,219.999)
    var over:=asin(limit/220.)
    var earth:=PackedVector2Array()
    for j in 65:
        var h:=lerpf(over,PI-over,float(j)/64.)
        earth.append(Vector2(cos(h),sin(h))*220.)
    if earth.size()>2:
        draw_colored_polygon(earth,ball[1])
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
        if ball[2] and absi(i)==5:
            txt("CLIMB" if i>0 else "DIVE",Vector2(0,y),24)
            continue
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
    if paired_metric and s.powered:
        # Both observers use the same indicated values as the backup
        # instruments. The two windows stay upright during a bank.
        for side in [-1.,1.]:
            var x:float=side*183.
            draw_rect(Rect2(x-64.,-44.,128.,88.),Color("0f181a"))
            txt("千米/时" if side<0. else "米",Vector2(x,-23.),21,PAPER)
            var value:float=float(s.cas)*3.6 if side<0. else float(s.altitude)
            txt("%d"%roundi(value),Vector2(x,12.),36,GREEN)
    if not s.powered or not gyro():flag(Vector2(75,-137),"OFF")

# Lightning attitude dial: grey over black, two rings and a dot on the glass,
# a bank scale round the lower edge and the slip ball above.
func _attitude_rings()->void:
    var origin:=Vector2(256,256)
    var bank:=deg_to_rad(s.roll)
    var offset:=clampf(clampf(s.pitch,-85.,85.)*3.85,-199.,199.)
    draw_set_transform(origin,0.)
    draw_circle(Vector2.ZERO,253.,Color("101112"))
    draw_set_transform(origin,-bank)
    draw_circle(Vector2.ZERO,204.,Color("757a71"))
    var start:=asin(offset/204.)
    var dark:=PackedVector2Array()
    for j in 65:dark.append(Vector2.from_angle(lerpf(start,PI-start,j/64.))*204.)
    draw_colored_polygon(dark,Color("17181c"))
    for i in range(-8,9):
        var y:=clampf(s.pitch,-85.,85.)*3.85-38.5*i
        if i==0 or absf(y)>172.:continue
        var ink:=Color("2b2d2c") if y<offset else PAPER
        line(Vector2(-13,y),Vector2(13,y),ink,2.5)
        if i%3==0:txt(str(absi(i*10)),Vector2(31,y),19,ink)
    # The ball carries the bank mark at its lower edge.
    draw_colored_polygon(PackedVector2Array([Vector2(0,203),Vector2(-9,187),Vector2(9,187)]),PAPER)
    draw_set_transform(origin,0.)
    for a in [77.,150.]:ring(Vector2.ZERO,a,Color("d5d0bd"),2.2)
    ring(Vector2.ZERO,8.,Color("20262e"),5.)
    ring(Vector2.ZERO,11.,Color("d5d0bd"),2.)
    for d in [-90,-60,-45,-30,-20,-10,0,10,20,30,45,60,90]:
        var u:=-needle(deg_to_rad(d),1.)
        line(u*211.,u*(236. if d%30==0 else 225.),PAPER,9. if d%30==0 else 6.)
    draw_rect(Rect2(-72,-247,144,30),Color("20221e"))
    for x in [-13.,13.]:line(Vector2(x,-247),Vector2(x,-217),PAPER,2.)
    draw_circle(Vector2(clampf(s.beta*4.5,-60.,60.),-232.),10.,Color("c4c9a4"))
    if not s.powered or not gyro():flag(Vector2(118,-128),"OFF")

func _compass() -> void:
    var o:=Vector2(768,256)
    var heading:=deg_to_rad(s.heading)
    draw_set_transform(o,0.)
    draw_circle(Vector2.ZERO,248.,Color("0b1012"))
    var cardinal:=["0","3","6","9","12","15","18","21","24","27","30","33"] if russian else ["N","3","6","E","12","15","S","21","24","W","30","33"]
    for step in 72:
        var a:=deg_to_rad(step*5.)-heading
        line(needle(a,241.),needle(a,205. if step%6==0 else 220.),PAPER,6. if step%6==0 else 2.)
        if step%6==0:
            draw_set_transform(o,a)
            txt(cardinal[step/6],Vector2(0,-178),37)
            draw_set_transform(o,0.)
    if not s.powered or not gyro():
        flag(Vector2(-92,-78),"КУРС" if russian else "HDG")
    if p.get("id","")=="Lightning-F6":
        _range_rings(o,deg_to_rad(s.bearing)-heading)
        return
    draw_set_transform(o,deg_to_rad(s.bearing)-heading)
    poly([Vector2(-15,-119),Vector2(0,-153),Vector2(15,-119)],WARM,7.)
    line(Vector2(0,-146),Vector2(0,-78),WARM,7.)
    line(Vector2(0,73),Vector2(0,152),WARM,7.)
    ring(Vector2.ZERO,106.,Color("8a928b"),2.)
    draw_set_transform(o,0.)
    line(Vector2(-54,0),Vector2(54,0),PAPER,8.)
    line(Vector2(0,-77),Vector2(0,68),PAPER,8.)
    line(Vector2(-21,52),Vector2(21,52),PAPER,8.)
    poly([Vector2(-14,-243),Vector2(0,-217),Vector2(14,-243)],WARM,6.)

# The Lightning compass carries three rings at 20, 40 and 60 miles. A bar
# across the bearing line gives the range on the same scale.
func _range_rings(o:Vector2,bearing:float)->void:
    draw_set_transform(o,0.)
    for i in 3:
        ring(Vector2.ZERO,47.*(i+1),Color("d5d0bd"),2.2)
        draw_circle(Vector2(-47.*(i+1),0),15.,Color("0b1012"))
        txt(str(20*(i+1)),Vector2(-47.*(i+1),0),22)
    line(Vector2.ZERO,Vector2(0,-122),PAPER,3.5)
    draw_set_transform(o,bearing)
    line(Vector2(0,-148),Vector2(0,148),PAPER,4.)
    var reach:=minf(float(s.range)/1852.,63.)*2.35
    line(Vector2(-13,-reach),Vector2(13,-reach),WARM,7.)
    draw_set_transform(o,0.)
    draw_circle(Vector2.ZERO,7.,PAPER)
    draw_colored_polygon(PackedVector2Array([Vector2(-15,-250),Vector2(15,-250),Vector2(0,-226)]),PAPER)

# A circular tube shares the existing track set and electrical state.
# A rectangular modern display cropped to a circle lost the near edge
# and most of the graticule. Keep all strokes inside the glass.
func _round_scope()->void:
    draw_set_transform(Vector2(256,768),0.)
    var origin:=Vector2(0,173)
    var phosphor:=Color("9fda88")
    draw_circle(Vector2.ZERO,253.,Color("06190f"))
    ring(Vector2.ZERO,228.,Color("325135"),2.)
    for j in 5:
        var y:=171.-j*84.
        var edge:=sqrt(224.*224.-y*y)
        line(Vector2(-edge,y),Vector2(edge,y),Color("406043"),1.9)
    for j in range(-3,4):
        var x:=j*46.
        line(Vector2(x,-157.),Vector2(x,157.),Color("2d5035"),1.6)
    if not s.radar:
        txt("РЕЗЕРВ" if russian else "待机" if chinese else "STBY",Vector2.ZERO,32,phosphor)
        return
    var extent:=60. if int(s.mode) in [1,2] else 23.
    var scale:=60000. if int(s.mode) in [1,2] else 15000.
    var x:=clampf(float(s.scanAngle)/extent,-1.,1.)*139.
    for j in 10:
        line(Vector2(x-j,-166.),Vector2(x-j,166.),Color(phosphor,(1.-j*.1)*.5),1.9)
    for t in s.tracks:
        var bearing:=wrapf(float(t.bearing)-float(s.heading),-180.,180.)
        if t.shared or absf(bearing)>extent or t.distance>scale:continue
        var v:=origin+Vector2(139.*bearing/extent,-338.*float(t.distance)/scale)
        var shade:=Color(phosphor,clampf(1.-float(t.age)*.43,0.,1.))
        line(v-Vector2(10,0),v+Vector2(10,0),shade,5.)
    for j in range(-5,6):
        line(Vector2(j*26.,177.),Vector2(j*26.,186.),phosphor,2.2)

func _radar() -> void:
    if p.get("id","") in ["J-8I","Lightning-F6"]:
        _round_scope()
        return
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
    txt((MODES_ZH if chinese else MODES)[clampi(int(s.mode)-1,0,6)],Vector2(53,26),27,green,-1)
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
    ring(Vector2.ZERO,96.5,FAINT)
    # The outer ring takes the first range that holds the waypoint.
    var unit:=1000. if metric else 1852.
    var span:=10.
    while span*unit<float(s.range) and span<640.:span*=2.
    if gyro():
        var bearing:float=deg_to_rad(s.bearing-s.heading)
        for k in 36:
            var a:float=deg_to_rad(10.*k-s.heading)
            line(needle(a,192.),needle(a,176. if k%3==0 else 185.),GREEN,2.)
            if k%3==0:
                txt(str(k) if k else "N",needle(a,214.),23,GREEN)
        var waypoint:=needle(bearing,clampf(float(s.range)/(span*unit),.06,1.)*193.)
        line(Vector2.ZERO,waypoint,GREEN)
        ring(waypoint,11.,GREEN)
    else:flag(Vector2(0,-60),"航向" if chinese else "HDG")
    draw_rect(Rect2(76,49,52,28),Color("091911"))
    txt(str(int(span*.5)),Vector2(102,63),21,GREEN)
    line(Vector2(-24,0),Vector2(24,0),PAPER,4.)
    line(Vector2(0,27),Vector2(0,-29),PAPER,4.)
    line(Vector2(-13,19),Vector2(13,19),PAPER,4.)
    if p.get("id","")=="F-15C":
        # The round instrument has no rectangular corners. Route
        # range and heading to the separate glareshield repeater.
        draw_set_transform(Vector2(512.,1184.),0.)
        draw_rect(Rect2(0,0,512,104),Color("0b1010"))
        line(Vector2(225,9),Vector2(225,95),FAINT,3.)
        txt("HDG",Vector2(20,22),25,PAPER,-1)
        txt("%03d"%(roundi(float(s.heading))%360),Vector2(194,63),57,PAPER,1)
        txt("DIST  NM",Vector2(253,22),25,PAPER,-1)
        txt("%.1f"%(float(s.range)/1852.),Vector2(496,63),55,PAPER,1)
        return
    txt("导航" if chinese else "NAV",Vector2(-232,-224),27,GREEN,-1)
    txt("%4.1f KM"%(s.range/1000.) if metric else "%4.1f NM"%(s.range/1852.),Vector2(235,-224),25,GREEN,1)
    txt(("油量 %04d" if chinese else "FUEL %04d")%int(s.fuel if metric else s.fuel*2.20462),Vector2(-236,224),24,GREEN,-1)
    var speeds:=PackedStringArray()
    for engine in s.engines:speeds.append("%02d"%int(engine.n2))
    txt("N2 "+" ".join(speeds),Vector2(235,224),24,GREEN,1)

# Simplified stores page on the Eagle's own 512-square atlas tile.
# Neither the weight readouts nor an empty station depend on a preset.
func _eagle_load()->void:
    draw_rect(Rect2(0,0,512,512),Color("02110b"))
    var stations:Array=p.get("mounts",[])
    var total:=0.
    var sides:=[0.,0.,0.]
    for m in stations:
        if m.size()<8 or m[7].size()<3:continue
        var weight:=maxf(0.,float(m[6]))
        var side:=clampi(roundi(signf(float(m[7][0])))+1,0,2)
        sides[side]+=weight
        total+=weight
    txt("FUEL",Vector2(22,31),27,GREEN,-1)
    txt("%05d LB"%roundi(float(s.fuel)*2.20462),Vector2(492,31),31,GREEN,1)
    line(Vector2(20,58),Vector2(492,58),FAINT,2.)
    for i in 3:
        var x:=81.+175.*i
        txt(["L","CTR","R"][i],Vector2(x,94),24,GREEN)
        txt("%04d"%roundi(sides[i]*2.20462),Vector2(x,130),34,GREEN)
    for side in [-1.,1.]:
        poly([Vector2(256,159),Vector2(256+side*27,243),Vector2(256+side*180,324),
            Vector2(256+side*176,348),Vector2(256+side*24,311),Vector2(256+side*17,387),Vector2(256,387)],GREEN,3.)
    for j in stations.size():
        var m:Array=stations[j]
        if m.size()<8 or m[7].size()<3:continue
        var x:=clampf(256.+float(m[7][0])*32.,22.,490.)
        var y:=clampf(300.+float(m[7][2])*15.,192.,364.)
        var r:=Rect2(x-7.,y-11.,14.,22.)
        if float(m[6])>0.:draw_rect(r,GREEN)
        else:draw_rect(r,FAINT,false,2.)
    line(Vector2(20,415),Vector2(492,415),FAINT,2.)
    txt("STORES",Vector2(24,452),27,GREEN,-1)
    txt("%05d LB"%roundi(total*2.20462),Vector2(490,452),32,GREEN,1)

func _engine() -> void:
    draw_set_transform(Vector2(0,1024),0.)
    if not s.powered:
        return
    if p.get("id","")=="F-15C":
        _eagle_load()
        return
    if p.get("id","")=="F-20":
        _engine_column()
        return
    var a:Dictionary=s.engines[0]
    var b:Dictionary=s.engines[-1]
    var labels:=["ОБ","Т °","ГД","КГ","В"] if russian else ["转速","排温","耗油","滑油","油量"] if chinese else ["RPM","EGT","FF","OIL","FUEL"]
    var readings:Array=[a.n2,a.egt,s.pressure[0]*210.,s.fuel,s.volts] if russian else [
        a.n2,a.egt,a.flow,a.oil,s.fuel] if metric else [
        a.n2,a.egt,a.flow*2.20462,a.oil,s.fuel*2.20462]
    var maxima: Array=[100.,920.,210.,3400.,29.] if russian else [100.,990.,FLOW_SPAN.get(p.get("id",""),6000.),82.,metric_fuel_scale_kg] if metric else [100.,990.,9200.,82.,4520.]
    var right: Array=[b.n2,b.egt,b.flow,b.oil] if paired_metric else [b.n2,b.egt,s.pressure[1]*210.]
    for k in 5:
        var y:=52.+101.*k
        draw_rect(Rect2(4,y-41,504,77),Color("0f181a"))
        txt(labels[k],Vector2(14,y),39,PAPER,-1)
        var two:=(russian and k<3) or (paired_metric and k<4)
        txt("%d"%roundi(readings[k]),Vector2(306 if two else 481,y),49,WARM,1)
        if two:
            txt("%d"%roundi(right[k]),Vector2(485,y),49,WARM,1)
        if paired_metric and two:
            line(Vector2(116,y+43),Vector2(116.+184.*clampf(readings[k]/maxima[k],0.,1.),y+43),GREEN,7.)
            line(Vector2(315,y+43),Vector2(315.+184.*clampf(right[k]/maxima[k],0.,1.),y+43),GREEN,7.)
        else:
            line(Vector2(11,y+43),Vector2(11.+487.*clampf(readings[k]/maxima[k],0.,1.),y+43),GREEN,7.)

# F-20 engine column right of the second display: a caption over red digits,
# five times. Fuel has its own dial below.
func _engine_column()->void:
    var engine:Dictionary=s.engines[0]
    var motors:Array=p.get("motors",[])
    var nozzle:float=clampf(float(motors[0][1]),0.,1.)*100. if not motors.is_empty() else 0.
    var rows:=[["RPM - %",engine.n2],["EGT - °C",engine.egt],["NOZZLE - %",nozzle],
        ["FF - PPH",engine.flow*2.20462],["OIL - PSI",engine.oil]]
    draw_rect(Rect2(0,0,512,512),Color("0a0b0c"))
    for k in rows.size():
        var y:=10.+100.*k
        txt(rows[k][0],Vector2(256,y+16),27,PAPER)
        draw_rect(Rect2(112,y+34,288,58),Color("160706"))
        txt(str(roundi(rows[k][1])),Vector2(384,y+63),55,Color("ff5a34"),1)

func _annunciators() -> void:
    draw_set_transform(Vector2(512,1024),0.)
    var labels:=["ПОЖАР","ГИДР","ГЕН","ТОПЛ","ШАССИ","ЩИТОК","ТОРМ","УГОЛ"] if russian else [
        "火警","液压","发电","油量","起落","襟翼","刹车","迎角"] if chinese else [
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

func _adi_mig(early_chinese:=false)->void:
    var o:=Vector2(256,256)
    var bank:=deg_to_rad(s.roll)
    var pitch:=clampf(float(s.pitch),-90.,90.)
    var bar:=Color("e6bf44")
    var white:=Color("f3f2d9")
    draw_set_transform(o,0.)
    draw_circle(Vector2.ZERO,253.,Color("19191c"))
    draw_circle(Vector2.ZERO,194.,Color("111319"))
    # The drum scrolls vertically. The miniature aircraft turns with
    # bank against an upright scale. Pitch remains legible at any bank.
    var horizon:=clampf(pitch*3.93,-151.,151.)
    var half:=sqrt(169.*169.-horizon*horizon)
    var blue:=PackedVector2Array([Vector2(-half,horizon),Vector2(half,horizon)])
    var a0:=asin(horizon/169.)
    # The chord already contains both endpoints. Repeating either one
    # creates a zero-length edge and loses the drum at some pitch angles.
    for i in range(1,48):
        var a:=lerpf(a0,-PI-a0,float(i)/48.)
        blue.append(Vector2(cos(a),sin(a))*169.)
    draw_colored_polygon(blue,Color("1b2a42"))
    line(Vector2(-half,horizon),Vector2(half,horizon),Color("c5e3ed"),4.)
    for d in range(-90,91,5):
        var y:=3.93*(pitch-d)
        if absf(y)>145. or d==0:continue
        for sign_ in [-1.,1.]:
            line(Vector2(sign_*35.,y),Vector2(sign_*(72. if d%10==0 else 52.),y),white,2.8)
        if d%10==0:txt(str(absi(d)),Vector2(0,y),26,white)
    ring(Vector2.ZERO,175.,Color("242327"),12.)
    for side in [-1,1]:
        for angle in range(0,61,5):
            var a:=deg_to_rad(float(side)*(90.+angle))
            line(needle(a,181.),needle(a,200. if angle%15==0 else 190.),white,4.)
            if angle in [15,30,45]:
                txt(str(angle),needle(a,220.),25,white)
        for j in range(-4,5):
            if j==0:continue
            draw_circle(Vector2(j*18.,-191.),2.8,white)
            draw_circle(Vector2(-194.,j*16.),2.7,white)
    var course:=wrapf(s.bearing-s.heading,-180.,180.)
    var climb:=rad_to_deg(atan2(s.targetHeight-s.altitude,maxf(30.,s.range)))
    var glide:=clampf((pitch-climb)*4.,-116.,116.)
    var cross:=clampf(course*2.24,-127.,127.)
    if not early_chinese and s.get("gyroReady",true):
        line(Vector2(-119.,glide),Vector2(119.,glide),bar,5.)
        line(Vector2(cross,-123.),Vector2(cross,123.),bar,5.)
        ring(Vector2(clampf(course*3.,-71.,71.),-191.),10.,white,3.)
        ring(Vector2(-194.,clampf((pitch-climb)*3.,-63.,63.)),10.,white,3.)
        if s.approach:
            var pos:=Vector2(153.,glide)
            poly([pos+Vector2(-18,-8),pos+Vector2(-8,6),pos,pos+Vector2(8,6),pos+Vector2(18,-8)],WARM,4.)
    elif not s.get("gyroReady",true):
        draw_rect(Rect2(83,-159,62,34),Color("ad3725"))
        txt("故障" if early_chinese else "АГ",Vector2(114,-142),22)
    if early_chinese:
        white=Color("f3b146")
        for j in [-1.,1.]:
            line(Vector2(j*148.,0),Vector2(j*178.,0),PAPER,4.)
    draw_set_transform(o,bank)
    var plane:=[Vector2(-180.,0.),Vector2(-76.,0.),Vector2(-40.,15.),Vector2(0.,0.),Vector2(40.,15.),Vector2(76.,0.),Vector2(180.,0.)]
    poly(plane,Color("0a0d11"),11.)
    poly(plane,white,5.)
    ring(Vector2.ZERO,10.,white,4.)
    draw_set_transform(o,0.)
    line(Vector2(-78.,222.),Vector2(78.,222.),Color("e5dcc1"),17.)
    draw_circle(Vector2(clampf(s.beta*4.5,-67.,67.),222.),10.,Color("1a1919"))
    for x in [-15.,15.]:line(Vector2(x,211.),Vector2(x,233.),Color("241e1b"),2.)

func _motors_mig()->void:
    draw_set_transform(Vector2(768.,768.),0.)
    draw_circle(Vector2.ZERO,249.,Color("0b0e0f"))
    for j in 56:
        var a:=deg_to_rad(146.+j*5.54)
        var ink:=Color("ed884b") if j>=50 else PAPER
        line(needle(a,227.),needle(a,198. if j%5==0 else 212.),ink,4.)
        if j%5==0:txt(str(j*2),needle(a,167.),29,ink)
    txt("ОБОРОТЫ",Vector2(0.,-72.),24)
    txt("%",Vector2(0.,94.),27)
    for i in 2:
        var e:Dictionary=s.engines[i]
        var angle:=deg_to_rad(146.+clampf(e.n2,0.,110.)*2.77)
        var near:=needle(angle,93.)
        var ink:=PAPER if i==0 else WARM
        line(needle(angle,-35.),needle(angle,206.-i*16.),ink,7.5)
        var point:=near+needle(angle+(PI*.5 if i==0 else -PI*.5),23.)
        draw_circle(point,18.,Color("363d3c"))
        txt("Л" if i==0 else "П",point,24,ink)
    draw_circle(Vector2.ZERO,13.,Color("77776c"))

func _combined()->void:
    draw_set_transform(Vector2(168.,1192.),0.)
    draw_circle(Vector2.ZERO,166.,Color("151719"))
    for side in [-1.,1.]:
        var hi:=35. if side<0. else 10.
        var lo:=-10. if side<0. else -4.
        var value:float=s.alpha if side<0. else s.nz
        var count:=9 if side<0. else 7
        var pivot:=Vector2(24.*side,0.)
        for j in count*2+1:
            var f:=float(j)/(count*2)
            var a:float=side*deg_to_rad(158.-136.*f)
            var ink:=Color("f2663a") if f>.8 else PAPER
            line(pivot+needle(a,122.),pivot+needle(a,105. if j%2==0 else 112.),ink,3.)
            if j%2==0:txt(str(roundi(lerpf(lo,hi,f))),pivot+needle(a,86.),19,ink)
        var angle:float=side*deg_to_rad(158.-136.*clampf((value-lo)/(hi-lo),0.,1.))
        line(pivot,pivot+needle(angle,113.),PAPER,5.)
        draw_circle(pivot,8.,Color("636963"))
    txt("α     g",Vector2(0.,-36.),19,PAPER)

func _fuel_tape()->void:
    draw_set_transform(Vector2(356.,1024.),0.)
    draw_rect(Rect2(0.,0.,200.,512.),Color("272c2a"))
    draw_rect(Rect2(49.,9.,102.,462.),Color("0e1112"))
    for i in 37:
        var y:=447.-i*11.5
        line(Vector2(57,y),Vector2(71. if i%5==0 else 65.,y),PAPER,2.)
        if i%5==0:txt(str(i),Vector2(102.,y),25)
    txt("КГ ×100",Vector2(100.,488.),21)
    var at:=447.-clampf(s.fuel*.01,0.,36.)*11.5
    if s.powered:
        draw_colored_polygon(PackedVector2Array([Vector2(139,at),Vector2(184,at-13),Vector2(184,at+13)]),PAPER)
    for i in 4:
        var y:=55.+120.*i
        draw_colored_polygon(PackedVector2Array([Vector2(61,y),Vector2(21,y-12),Vector2(21,y+12)]),WARM)
    if s.powered and s.lowFuel:draw_rect(Rect2(63.,456.,86.,13.),Color("e1472e"))

func _lights_mig()->void:
    draw_set_transform(Vector2(570,1024),0.)
    var a:Dictionary=s.engines[0]
    var b:Dictionary=s.engines[1]
    var labels:=["ПОЖАР Л","ПОЖАР П","ГИДР ОСН","ГИДР БУС","ГЕНЕР","ТОПЛ","ШАССИ","ЩИТКИ","ТОРМОЗ","РАДИО","САУ","УГОЛ","ФОРСАЖ Л","ФОРСАЖ П","ДВИГ Л","ДВИГ П","БОРТ","СИГНАЛ"]
    var lit:=[a.fire>.01,b.fire>.01,s.pressure[0]<.41,s.pressure[1]<.41,not s.generator,s.lowFuel,p.gear>.98,
        p.surfaces[4]>.01,s.parking or s.brake>.18,s.radar,s.level,s.stalls or s.overload,p.motors[0][2]>.05,
        p.motors[1][2]>.05,not a.run,not b.run,s.volts<22.,s.warning]
    for i in labels.size():
        var q:=Vector2(108.+(i%2)*216.,28.+(i/2)*56.7)
        var on:bool=s.powered and lit[i]
        var light:=Color("ff3823") if i in [0,1,11,12,13] else GREEN if i in [6,7,9,10] else WARM
        draw_rect(Rect2(q-Vector2(102.,25.),Vector2(204.,50.)),light if on else Color("313331"))
        txt(labels[i],q,29,Color("101513") if on else Color("747464"))
