# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://screens.gd"
## Four outputs on one display atlas. The raised head-level optic is the
## VTM. Three lower monitors are flat displays. Geometry and page artwork
## are fitted from family references. The fields use the simulator state.
const ICE=Color("86ddec")
const LIME=Color("89f1a1")
const TRACE=Color("315956")
const GOLD=Color("efcd73")
const BG=Color("040e0f")
const MUTED=Color("72998e")

func _edge(title:String,secondary:String)->void:
    draw_rect(Rect2(0,0,512,512),BG)
    draw_rect(Rect2(7,5,498,48),Color("0d2424"))
    line(Vector2(12,53),Vector2(500,53),TRACE,2.)
    txt(title,Vector2(21,29),26,LIME,-1)
    txt(secondary,Vector2(488,29),26,ICE,1)

func _pfd()->void:
    draw_set_transform(Vector2.ZERO,0.)
    var valid:bool=s.get("gyroReady",true)
    var air:bool=s.get("airData",true)
    _edge("FLIGHT","%03d°"%posmod(roundi(s.heading),360) if valid else "HDG ---")
    var center:=Vector2(256,237)
    var bank:=deg_to_rad(float(s.roll))
    var pitch:=clampf(float(s.pitch),-90.,90.)
    var limit:=clampf(pitch*3.2,-144.,144.)
    # Correct the inactive rectangular surround of the landscape screens
    # when forming the attitude ball. Positive pitch moves the horizon down.
    var aspect:=Vector2(.812,1.)
    if valid:
        draw_set_transform_matrix(Transform2D(Vector2(aspect.x,0.),Vector2(0.,1.),center).rotated_local(-bank))
        draw_circle(Vector2.ZERO,144.,Color("102932"))
        var phase:=asin(limit/144.)
        var ground:=PackedVector2Array()
        for k in 61:
            var a:=lerpf(phase,PI-phase,float(k)/60.)
            ground.append(Vector2(cos(a),sin(a))*144.)
        if absf(limit)<143.99:
            draw_colored_polygon(ground,Color("3d3026"))
            line(ground[0],ground[-1],PAPER,3.)
        elif limit<0.:
            draw_circle(Vector2.ZERO,144.,Color("3d3026"))
        for mark in range(-90,91,5):
            var dy:float=(pitch-mark)*3.2
            if mark==0 or absf(dy)>101.:continue
            var large:=mark%10==0
            var half:=47. if large else 22.
            for sign_ in [-1.,1.]:
                line(Vector2(9.*sign_,dy),Vector2(half*sign_,dy),PAPER,2.1)
                if large:
                    line(Vector2(sign_*half,dy),Vector2(sign_*half,dy+signf(mark)*7.),PAPER,2.)
                    txt(str(absi(mark)),Vector2(sign_*71.,dy),18,PAPER)
        var tri:=PackedVector2Array([Vector2(0,-144),Vector2(-9,-159),Vector2(9,-159)])
        draw_colored_polygon(tri,GOLD)
        draw_set_transform(center,0.,aspect)
        ring(Vector2.ZERO,144.,MUTED,2.)
        for a in [-60,-45,-30,-20,-10,0,10,20,30,45,60]:
            var u:=needle(deg_to_rad(a),1.)
            line(u*151.,u*(165. if a%30 else 174.),PAPER,2.6)
        for sign_ in [-1.,1.]:
            poly([Vector2(sign_*106.,0),Vector2(sign_*37.,0),Vector2(sign_*27.,12),Vector2(0,-1)],GOLD,5.)
    else:
        txt("ATT",center,38,GOLD)
    draw_set_transform(Vector2.ZERO,0.)
    for side in [-1,1]:
        var x:float=256.+197.*side
        var c:=LIME if air else GOLD
        draw_rect(Rect2(x-48.,215,96,52),BG)
        draw_rect(Rect2(x-48.,215,96,52),c,false,2.)
        txt("KTS" if side<0 else "FT",Vector2(x,193),21,ICE)
        var n:=roundi(s.cas*1.943844) if side<0 else roundi(s.altitude/.3048)
        txt(str(n) if air else "---",Vector2(x,241),27,c)
        for k in [-3,-2,-1,1,2,3]:
            var y:float=241.+42.*k
            line(Vector2(x-30.*side,y),Vector2(x-43.*side,y),MUTED,2.)
    line(Vector2(16,414),Vector2(496,414),TRACE,2.)
    txt("M %.2f"%s.mach if air else "M --",Vector2(20,443),27,ICE,-1)
    txt("%+.1f G"%s.nz,Vector2(489,443),27,LIME,1)
    txt("AOA %+.1f"%s.alpha if air else "AOA --",Vector2(20,482),23,LIME,-1)
    txt("%+d FT/M"%roundi(196.8504*s.climb) if air else "ADC",Vector2(489,482),23,PAPER if air else GOLD,1)

func _power()->void:
    draw_set_transform(Vector2(512,0),0.)
    var engine:Dictionary=s.engines[0]
    _edge("M53-P2","RUN" if engine.get("run",false) else "OFF")
    for i in 2:
        var value:float=engine.n2 if i==0 else engine.egt
        var full:=110. if i==0 else 1100.
        var center:=Vector2(133.+246.*i,174.)
        var stop:=.75*PI
        var angle:float=lerpf(-stop,stop,clampf(value/full,0.,1.))
        var ink:=GOLD if engine.get("fire",0.)>.05 else LIME
        draw_set_transform(Vector2(512.,0.)+center,0.,Vector2(.812,1.))
        ring(Vector2.ZERO,87.,TRACE,5.,-1.25*PI,.25*PI)
        if value>.01:ring(Vector2.ZERO,87.,ink,6.,-1.25*PI,angle-PI*.5)
        for j in 11:
            var v:=needle(lerpf(-stop,stop,j*.1),1.)
            line(v*94.,v*(102. if j%5 else 110.),PAPER,2.)
        txt("N2 %" if i==0 else "EGT °C",Vector2(0,-32),22,ICE)
        txt("%.1f"%value if i==0 else str(roundi(value)),Vector2(0,10),37,PAPER)
        line(needle(angle,55.),needle(angle,84.),ink,3.)
    draw_set_transform(Vector2(512,0),0.)
    var quantities:=[["FUEL","%d KG"%roundi(s.fuel)],["FLOW","%d KG/H"%roundi(engine.flow)],
        ["BUS","%.1f V"%s.volts],["OIL","%d PSI"%roundi(engine.oil)]]
    for j in 4:
        var y:=275.+36.*j
        txt(quantities[j][0],Vector2(30,y),25,ICE,-1)
        txt(quantities[j][1],Vector2(482,y),26,LIME,1)
    line(Vector2(16,412),Vector2(496,412),TRACE)
    for j in 2:
        var x:=30.+239.*j
        var h:=clampf(float(s.pressure[j]),0.,1.)
        var col:=LIME if h>.5 else GOLD
        txt("HYD %d"%(j+1),Vector2(x,447),22,ICE,-1)
        txt("%d%%"%roundi(h*100.),Vector2(x+203,447),26,col,1)
        draw_rect(Rect2(x,477,203,10),TRACE)
        draw_rect(Rect2(x,477,203*h,10),col)

func _vtm()->void:
    if int(s.mode)>1:
        _radar()
        return
    # Navigation mode uses the flight plan and telemetry. The emerald
    # face remains distinct from the map below it. No terrain map is
    # stored in the aircraft or read from an external service.
    draw_set_transform(Vector2(0,512),0.)
    draw_rect(Rect2(0,0,512,512),Color("030d07"))
    if not s.get("gyroReady",true):
        txt("ATT",Vector2(256,242),34,GOLD)
        return
    var center:=Vector2(256.,249.)
    var course:float=s.heading
    txt("%03d"%posmod(roundi(course),360),Vector2(256.,48.),31,LIME)
    for i in range(-3,4):
        var d:=float(i)*45.
        line(Vector2(256.+d,71.),Vector2(256.+d,84. if i%2 else 89.),LIME,2.)
        if i%2==0 and i!=0:txt("%02d"%(posmod(roundi(course/10.)+i,36)),Vector2(256.+d,50.),23,LIME)
    var valid:bool=s.get("airData",true)
    txt("%03d"%roundi(s.cas*1.943844) if valid else "---",Vector2(52.,137.),29,LIME)
    txt("%05d"%roundi(s.altitude/.3048) if valid else "-----",Vector2(441.,137.),29,LIME)
    draw_set_transform(Vector2(0,512)+center,-deg_to_rad(float(s.roll)))
    for mark in range(-90,91,5):
        var y:float=(s.pitch-mark)*7.5
        if absf(y)>104.:continue
        for sign_ in [-1.,1.]:
            var w:=96. if mark==0 else 55.
            line(Vector2(16.*sign_,y),Vector2(w*sign_,y),LIME,2.5)
            if mark!=0:line(Vector2(w*sign_,y),Vector2(w*sign_,y+signf(mark)*7.),LIME,2.)
    draw_set_transform(Vector2(0,512),0.)
    for sign_ in [-1.,1.]:
        poly([center+Vector2(110.*sign_,0),center+Vector2(32.*sign_,0),center+Vector2(22.*sign_,12),center],ICE,3.)
    var bearing:=deg_to_rad(wrapf(float(s.bearing)-course,-180.,180.))
    var q:=center+needle(bearing,134.)
    draw_colored_polygon(PackedVector2Array([q+needle(bearing,13.),q+needle(bearing+2.35,12.),q+needle(bearing-2.35,12.)]),GOLD)
    txt("WP %02d"%(maxi(0,int(s.wp)+1)),Vector2(94.,393.),23,LIME)
    txt("%.1f NM"%(float(s.range)/1852.),Vector2(397.,393.),24,LIME)
    txt("NAV",Vector2(256.,454.),29,LIME)
    line(Vector2(93.,452.),Vector2(203.,452.),LIME,2.)
    line(Vector2(309.,452.),Vector2(419.,452.),LIME,2.)

func _navigation()->void:
    draw_set_transform(Vector2(512,512),0.)
    var gs:=Vector2(p.velocity[0],p.velocity[2]).length()
    _edge("NAV","GS %d"%roundi(gs*1.943844))
    if not s.get("gyroReady",true):
        txt("HDG",Vector2(256,247),37,GOLD)
        return
    var center:=Vector2(256.,260.)
    for radius in [79.,154.]:ring(center,radius,TRACE,2.)
    for k in 36:
        var a:=deg_to_rad(k*10.-float(s.heading))
        var u:=needle(a,1.)
        line(center+u*157.,center+u*(168. if k%3 else 177.),PAPER,2.)
        if k%3==0:
            var text_:String={0:"N",9:"E",18:"S",27:"W"}.get(k,"%02d"%k)
            txt(text_,center+u*189.,22,ICE if k%9==0 else PAPER)
    var direction_:float=deg_to_rad(s.bearing-s.heading)
    var point:=center+needle(direction_,clampf(float(s.range)/55560.,.16,.91)*154.)
    line(center,point,GOLD,3.)
    ring(point,10.,GOLD,2.8)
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
    _vtm()
    _navigation()
    draw_set_transform(Vector2.ZERO,0.)
