# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://screens.gd"
## 737NG flight and engine displays. Use indicated air data on the PFD
## and the actual waypoint, control positions and engine channels elsewhere.
## Advisory route values do not create an autopilot or a simulated FMC.
const WHITE:=Color("e1edef")
const CYAN:=Color("51d6ff")
const MAG:=Color("ff61eb")
const OK:=Color("72f8a2")
const BACK:=Color("05090c")
const PANEL:=Color("35434a")
const STANDBY:=Vector2(768.,1268.)
const RADIUS:=138.
const STANDBY_REGION:=Vector4((STANDBY.x-RADIUS)/1024.,(STANDBY.y-RADIUS)/1536.,
        2.*RADIUS/1024.,2.*RADIUS/1536.)

func field(x:float,y:float,w:float,h:float,tone:Color)->void:
    draw_rect(Rect2(x,y,w,h),tone)

func striped(x:float,reading:float,scale:float,step:int,width:int)->void:
    var right:=x>256.
    field(x-39.,68.,78.,360.,PANEL)
    for k in range(-7,8):
        var value:=int(floor(reading/step)+k)*step
        if not right and value<0:continue
        var y:=248.+(reading-value)*scale
        if y<79. or y>416.:continue
        field(x+(-39. if right else 25.),y,13.,2.,WHITE)
        if right or value%20==0:
            txt(str(value),Vector2(x+(4. if right else -4.),y),18 if right else 20,WHITE)
    var q:=Vector2(x,248.)
    field(x-width*.5,227.,width,42.,WHITE)
    field(x-width*.5+2.,229.,width-4.,38.,BACK)
    txt(str(roundi(reading)),q,24,WHITE)

func horizon(centre:Vector2,roll:float,elevation:float,ready:bool,mechanical:=false)->void:
    if not ready:
        # Cover stale attitude cues. A physical flag is visible in
        # daylight even after the powered displays have gone dark.
        draw_circle(centre,RADIUS,PANEL)
        draw_set_transform(centre,0.)
        field(-54.,-24.,108.,48.,Color("a12218") if mechanical else BACK)
        txt("GYRO" if mechanical else "ATT",Vector2.ZERO,27,WHITE if mechanical else WARM)
        draw_set_transform(Vector2.ZERO,0.)
        return
    var pitch:=clampf(elevation,-90.,90.)
    var bank:=deg_to_rad(roll)
    draw_set_transform(centre,-bank)
    var radius:=RADIUS
    var dy:=clampf(pitch*4.8,-138.,138.)
    draw_circle(Vector2.ZERO,radius,Color("3888c5"))
    var theta:=asin(dy/radius)
    var earth:=PackedVector2Array()
    for i in 49:
        var a:=lerpf(theta,PI-theta,float(i)/48.)
        earth.append(Vector2(cos(a),sin(a))*radius)
    if dy<137.9:draw_colored_polygon(earth,Color("89502a"))
    var edge:=sqrt(maxf(0.,radius*radius-dy*dy))
    line(Vector2(-edge,dy),Vector2(edge,dy),WHITE,3.)
    for j in range(-36,37):
        if j==0:continue
        var y:=pitch*4.8-12.*j
        if absf(y)>108.:continue
        var len_:float=53. if j%4==0 else 27. if j%2==0 else 12.
        line(Vector2(-len_,y),Vector2(len_,y),WHITE,2.)
        if j%4==0:
            for a in [-1,1]:txt(str(abs(j*5/2)),Vector2(a*66.,y),15,WHITE)
    var pointer:=-119. if mechanical else -131.
    draw_colored_polygon(PackedVector2Array([Vector2(0,pointer),Vector2(9,pointer+17.),Vector2(-9,pointer+17.)]),WHITE)
    draw_set_transform(centre,0.)
    var inner:=122. if mechanical else 140.
    for v in [-60,-45,-30,-20,-10,0,10,20,30,45,60]:
        var angle:=deg_to_rad(v)
        line(needle(angle,inner),needle(angle,inner+(11. if v%30==0 else 6.)),WHITE,2.)
    for i in [-1,1]:
        var mark:=[Vector2(88*i,0),Vector2(46*i,0),Vector2(46*i,14)]
        poly(mark,WHITE,10.)
        poly(mark,Color("ffb329") if mechanical else Color.BLACK,6.)
    field(-6,-6,12,12,WHITE)
    field(-4,-4,8,8,BACK)
    if not mechanical:
        var slip:float=clampf(s.beta*2.73,-35.,35.)
        field(slip-10.,-112.,20.,4.,WHITE)
    draw_set_transform(Vector2.ZERO,0.)

func primary_flight()->void:
    draw_set_transform(Vector2.ZERO,0.)
    field(0,0,512,512,BACK)
    horizon(Vector2(244,248),s.roll,s.pitch,s.gyroReady)
    var kts:float=s.cas*1.94384449
    var feet:float=s.altitude*3.2808399
    striped(51,kts,3.6,10,86)
    striped(428,feet,.156,200,93)
    field(480.,105.,23.,282.,PANEL)
    var vsi:float=s.climb*196.85039
    var extent:=clampf(vsi/4000.,-1.,1.)
    for i in range(-3,4):field(481.,248.-i*34.,8.,1.8,WHITE)
    line(Vector2(503,248),Vector2(481,248.-extent*132.),WHITE,3.)
    txt("%03d"%roundi(s.heading),Vector2(242,438),25,WHITE)
    txt("%.3f"%s.mach,Vector2(54,457),21,WHITE)
    txt("%d FT"%roundi(maxf(s.agl,0.)*3.2808399),Vector2(396,459),21,OK)
    for i in range(-3,4):
        var angle:float=floor(s.heading/10.)*10.+10.*i
        var x:float=242.+(angle-s.heading)*5.3
        if x<102. or x>392.:continue
        field(x,461,2,10,WHITE)
        txt("%02d"%(posmod(int(angle),360)/10),Vector2(x,485),18,WHITE)
    field(112,14,265,42,Color("101c1f"))
    txt("SPD" if s.airData else "SPD FAIL",Vector2(159,35),18,OK if s.airData else WARM)
    var failure:="FAIL" if s.get("gyroSpeed",0.)>.51 else "ALIGN"
    txt("ATT" if s.gyroReady else failure,Vector2(245,35),18,OK if s.gyroReady else WARM)
    txt("ALT",Vector2(333,35),18,OK)

func standby_reading()->Dictionary:
    if s.has("standbyGyro"):return s.standbyGyro
    # Old tapes only recorded the primary indication and its bus.
    if s.is_empty() or not s.powered:return {}
    return {"roll":s.roll,"pitch":s.pitch,"valid":s.gyroReady,"mounted":true}

func navigation()->void:
    var origin:=Vector2(768,421)
    draw_set_transform(origin,0.)
    for j in range(1,4):
        var r:=j*111.
        ring(Vector2.ZERO,r,Color("627f8d"),1.6,PI*1.287,PI*1.713)
    for j in range(72):
        var a:=wrapf(deg_to_rad(j*5.-s.heading),-PI,PI)
        if absf(a)>.716:continue
        line(needle(a,333),needle(a,320. if j%2 else 312.),WHITE,2.)
        if j%2==0:txt("%02d"%(j/2),needle(a,296),18,WHITE)
    var ownship:=[Vector2(0,-18),Vector2(12,12),Vector2(0,6),Vector2(-12,12),Vector2(0,-18)]
    poly(ownship,WHITE,3.)
    line(Vector2(0,-19),Vector2(0,-333),Color("87959a"),1.)
    var distance:float=s.range/1852.
    var nm:=5.
    while nm<distance and nm<640.:nm*=2.
    var brg:=wrapf(deg_to_rad(s.bearing-s.heading),-PI,PI)
    var goal:=needle(brg,clampf(distance/nm,.04,.92)*322.)
    var ratio:=minf(1.,223./maxf(.1,absf(goal.x)))
    if goal.y>27.:ratio=minf(ratio,27./goal.y)
    goal*=ratio
    line(Vector2.ZERO,goal,MAG,3.)
    var diamond:=[Vector2(0,-10),Vector2(9,0),Vector2(0,10),Vector2(-9,0),Vector2(0,-10)]
    for j in diamond.size():diamond[j]+=goal
    poly(diamond,MAG,2.5)
    txt("%.0f"%nm,Vector2(-189,-257),20,WHITE)
    txt("%.1f"%(nm*.5),Vector2(-106,-145),17,WHITE)
    txt("HDG %03d"%roundi(s.heading),Vector2(0,-384),25,OK)
    var gs:=Vector2(p.velocity[0],p.velocity[2]).length()*1.94384449
    txt("GS %d"%roundi(gs),Vector2(-191,-390),20,WHITE)
    txt("TAS %d"%roundi(s.tas*1.94384449),Vector2(-191,-362),18,WHITE)
    txt("WPT %02d"%int(s.wp+1),Vector2(186,-390),18,MAG)
    txt("%.1f NM"%distance,Vector2(186,-362),20,WHITE)
    txt("TRK   %03d°"%roundi(s.bearing),Vector2(0,63),19,CYAN)
    draw_set_transform(Vector2.ZERO,0.)

func arc_meter(x:float,y:float,value:float,hi:float,label:String)->void:
    var o:=Vector2(x,y)
    var f:=clampf(value/hi,0.,1.)
    var a:=.34+3.91*f
    draw_arc(o,73.,.34-PI*.5,a-PI*.5,38,Color("37444d"),33.,true)
    ring(o,93.,WHITE,2.,.34-PI*.5,4.25-PI*.5)
    line(o,o+needle(a,96.),WHITE,4.)
    line(o+needle(4.11,83.),o+needle(4.11,96.),Color("fb5043"),5.)
    field(x-72,y-34,79,34,BACK)
    draw_rect(Rect2(x-72,y-34,79,34),WHITE,false,1.5)
    txt(label,Vector2(x-32,y-17),22,WHITE)

func engines()->void:
    draw_set_transform(Vector2(0.,512.),0.)
    for i in 2:
        var e:Dictionary=s.engines[i]
        var x:=133.+246.*i
        arc_meter(x,107.,e.n1,110.,"%.1f"%e.n1)
        arc_meter(x,316.,e.egt,1050.,"%d"%roundi(e.egt))
        txt("%.2f"%(e.flow*.001),Vector2(x,454),26,WHITE)
        if e.fire>.0 or not e.run:txt("FIRE" if e.fire>.0 else "ENG OUT",Vector2(x,214),22,WARM)
    for a in [["N1",99.],["EGT",301.],["FF",454.]]:txt(a[0],Vector2(256,a[1]),20,CYAN)
    draw_set_transform(Vector2(512.,512.),0.)
    txt("ENGINE",Vector2(256,34),25,CYAN)
    var names:=["N2  %","OIL  PSI","FUEL  KG","HYD  PSI"]
    for n in 4:
        var h:=92.+72.*n
        txt(names[n],Vector2(256,h),18,CYAN)
        for i in 2:
            var e:Dictionary=s.engines[i]
            var x:=87.+338.*i
            var v:float=[e.n2,e.oil,s.tanks[i].kg if i<s.tanks.size() else 0.,s.pressure[i]*3000.][n]
            field(x-51,h-14,102,28,PANEL)
            txt("%.1f"%v if n==0 else str(roundi(v)),Vector2(x,h),21,WHITE)
    txt("TOTAL FUEL   %.0f KG"%s.fuel,Vector2(256,394),26,WHITE)
    txt("BUS  %.1f V"%s.volts,Vector2(256,457),24,OK)
    draw_set_transform(Vector2.ZERO,0.)

func instruments()->void:
    draw_set_transform(Vector2(0.,1024.),0.)
    txt("ROUTE   %02d"%int(1+s.wp),Vector2(256,46),28,WHITE)
    var entries:=[["BRG","%03d°"%roundi(s.bearing)],["DIST","%.1f NM"%(s.range/1852.)],
                  ["ALT","%d FT"%roundi(s.altitude*3.28084)],["TAS","%d KT"%roundi(s.tas*1.943844)],
                  ["FUEL","%.1f T"%(s.fuel*.001)],["SAT","%.1f C"%s.tempC]]
    for j in entries.size():
        var y:=114.+j*65.
        txt(entries[j][0],Vector2(27,y),24,CYAN,-1)
        txt(entries[j][1],Vector2(475,y),30,WHITE,1)
    draw_set_transform(Vector2(512.,1024.),0.)
    for pair in [[.034,s.bearing],[.218,s.cas*1.94384],[.389,s.heading],
            [.557,s.altitude*3.28084],[.699,s.climb*196.85],[.96,s.bearing]]:
        txt("%03d"%roundi(pair[1]),Vector2(pair[0]*512.,13.),14,Color("ffc177"))
    draw_set_transform(Vector2.ZERO,0.)

func _draw()->void:
    draw_set_transform(Vector2.ZERO,0.)
    field(0.,0.,1024.,1536.,BACK)
    if s.is_empty():return
    var gyro:=standby_reading()
    if gyro.get("mounted",false):
        horizon(STANDBY,gyro.roll,gyro.pitch,gyro.valid,true)
    if not s.powered:return
    primary_flight()
    navigation()
    engines()
    instruments()
