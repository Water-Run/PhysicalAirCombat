# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://screens.gd"
## Original display pages for the -5EI. One shared atlas, four apertures.
## The arrangement follows public family photographs. Legends, colour
## palette, page logic and scales are simulator choices.
const ICE=Color("72e4f6")
const LIME=Color("7bff94")
const TRACE=Color("377574")
const GOLD=Color("f8cc74")
const BG=Color("071617")

func _edge(title:String,secondary:String)->void:
    draw_rect(Rect2(0,0,512,512),BG)
    draw_rect(Rect2(0,0,512,49),Color("112b2c"))
    line(Vector2(4,49),Vector2(508,49),TRACE,2.)
    txt(title,Vector2(19,25),26,LIME,-1)
    txt(secondary,Vector2(490,25),24,ICE,1)

func _pfd()->void:
    draw_set_transform(Vector2.ZERO,0.)
    _edge("FLIGHT","%03d°"%posmod(roundi(s.heading),360))
    var center:=Vector2(256,244)
    var bank:=deg_to_rad(float(s.roll))
    var pitch:=clampf(float(s.pitch),-90.,90.)
    var limit:=clampf(pitch*3.4,-146.,146.)
    draw_set_transform(center,-bank)
    draw_circle(Vector2.ZERO,146.,Color("214e63"))
    var phase:=asin(limit/146.)
    var ground:=PackedVector2Array()
    for k in 55:
        var a:=lerpf(phase,PI-phase,float(k)/54.)
        ground.append(Vector2(cos(a),sin(a))*146.)
    if absf(limit)<145.99:
        draw_colored_polygon(ground,Color("574039"))
        line(ground[0],ground[ground.size()-1],PAPER,2.)
    elif limit<0.:
        draw_circle(Vector2.ZERO,146.,Color("574039"))
    for mark in range(-85,86,5):
        var dy:float=(pitch-mark)*3.4
        if mark==0 or absf(dy)>102.:continue
        var large:=mark%10==0
        var half:=44. if large else 22.
        line(Vector2(-half,dy),Vector2(half,dy),PAPER,1.7)
        if large:
            for side in [-1.,1.]:
                txt(str(absi(mark)),Vector2(side*64.,dy),16,PAPER)
    line(Vector2(0,-152),Vector2(0,-170),ICE,4.)
    draw_set_transform(center,0.)
    ring(Vector2.ZERO,146.,ICE,2.)
    for a in [-60,-45,-30,-20,-10,0,10,20,30,45,60]:
        var u:=needle(deg_to_rad(a),1)
        line(u*151.,u*(164. if a%30 else 171.),PAPER,2.)
    for sign_ in [-1.,1.]:
        poly([Vector2(sign_*93.,0),Vector2(sign_*36.,0),Vector2(sign_*25.,11),Vector2(0,-1)],GOLD,4.)
    draw_set_transform(Vector2.ZERO,0.)
    for side in [-1,1]:
        var x:float=256.+204.*side
        draw_rect(Rect2(x-45.,215,90,51),BG)
        draw_rect(Rect2(x-45.,215,90,51),LIME,false,2.)
        txt("KTS" if side<0 else "FT",Vector2(x,191),20,ICE)
        var n:=roundi(s.cas*1.943844) if side<0 else roundi(s.altitude/.3048)
        txt(str(n),Vector2(x,241),25,LIME)
        for k in [-3,-2,-1,1,2,3]:
            var y:float=241.+42.*k
            line(Vector2(x-14.*side,y),Vector2(x-34.*side,y),TRACE,2.)
    line(Vector2(22,416),Vector2(490,416),TRACE,1.8)
    txt("M %.2f"%s.mach,Vector2(27,447),26,ICE,-1)
    txt("%+.1f G"%s.nz,Vector2(486,447),26,LIME,1)
    txt("AOA %+.1f"%s.alpha,Vector2(27,484),23,LIME,-1)
    txt("%+d FT/M"%roundi(196.8504*s.climb),Vector2(486,484),21,PAPER,1)

func _power()->void:
    draw_set_transform(Vector2(512,0),0.)
    var engine:Dictionary=s.engines[0]
    _edge("M53", "RUN" if engine.get("run",false) else "OFF")
    for i in 2:
        var value:float=engine.n2 if i==0 else engine.egt
        var full:=110. if i==0 else 1100.
        var x:=133.+246.*i
        var center:=Vector2(x,184)
        var stop:=.75*PI
        ring(center,92.,TRACE,5.,-1.25*PI,.25*PI)
        var angle:float=lerpf(-stop,stop,clampf(value/full,0.,1.))
        ring(center,92.,LIME,8.,-1.25*PI,angle-PI*.5)
        for j in 11:
            var v:=needle(lerpf(-stop,stop,j*.1),1.)
            line(center+v*97.,center+v*(107. if j%5 else 112.),PAPER,1.8)
        txt("RPM %" if i==0 else "EGT °C",center-Vector2(0,33),20,ICE)
        txt("%.1f"%value if i==0 else str(roundi(value)),center+Vector2(0,9),37,PAPER)
        line(center+needle(angle,61.),center+needle(angle,88.),LIME,3.)
    var quantities:=[["FUEL","%d KG"%roundi(s.fuel)],["FLOW","%d KG/H"%roundi(engine.flow)],
        ["BUS","%.1f V"%s.volts],["OIL","%d PSI"%roundi(engine.oil)]]
    for j in 4:
        var y:=285.+34.*j
        txt(quantities[j][0],Vector2(36,y),24,ICE,-1)
        txt(quantities[j][1],Vector2(469,y),26,LIME,1)
    line(Vector2(20,415),Vector2(492,415),TRACE)
    for j in 2:
        var x:=30.+239.*j
        var h:=clampf(float(s.pressure[j]),0.,1.)
        var col:=LIME if h>.5 else GOLD
        txt("HYD %d"%(j+1),Vector2(x,447),23,ICE,-1)
        txt("%d%%"%roundi(h*100.),Vector2(x+203,447),25,col,1)
        draw_rect(Rect2(x,477,203,10),TRACE)
        draw_rect(Rect2(x,477,203*h,10),col)

func _navigation()->void:
    draw_set_transform(Vector2(512,512),0.)
    _edge("NAV","GS %d"%roundi(Vector2(p.velocity[0],p.velocity[2]).length()*1.943844))
    var center:=Vector2(256.,256.)
    for radius in [77.,154.]:ring(center,radius,TRACE,2.)
    for k in 36:
        var a:=deg_to_rad(k*10.-float(s.heading))
        line(center+needle(a,157.),center+needle(a,169. if k%3 else 176.),PAPER,2.)
        if k%3==0:
            var text_:String={0:"N",9:"E",18:"S",27:"W"}.get(k,str(k))
            txt(text_,center+needle(a,190.),21,ICE if k%9==0 else PAPER)
    var direction_:float=deg_to_rad(s.bearing-s.heading)
    var point:=center+needle(direction_,clampf(float(s.range)/55560.,.16,.91)*154.)
    line(center,point,LIME,3.)
    ring(point,10.,LIME,2.8)
    poly([center+Vector2(-55,0),center+Vector2(-9,-5),center+Vector2(0,-32),
        center+Vector2(9,-5),center+Vector2(55,0)],PAPER,3.)
    line(center,center+Vector2(0,38),PAPER,2.8)
    line(center+Vector2(-18,27),center+Vector2(18,27),PAPER,2.5)
    txt("BRG %03d"%posmod(roundi(s.bearing),360),Vector2(22,481),24,LIME,-1)
    txt("%.1f NM"%(s.range/1852.),Vector2(489,481),24,LIME,1)

func _draw()->void:
    draw_rect(Rect2(0,0,1024,1536),Color("040709"))
    if s.is_empty() or not s.get("powered",false):return
    _pfd()
    _power()
    _radar()
    _navigation()
    draw_set_transform(Vector2.ZERO,0.)
