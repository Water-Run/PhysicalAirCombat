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

func standby_horizon(centre:Vector2,roll:float,elevation:float,ready:bool)->void:
    if not ready:
        # Cover stale attitude cues. A physical flag is visible in
        # daylight even after the powered displays have gone dark.
        draw_circle(centre,RADIUS,PANEL)
        draw_set_transform(centre,0.)
        field(-54.,-24.,108.,48.,Color("a12218"))
        txt("GYRO",Vector2.ZERO,27,WHITE)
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
    var pointer:=-119.
    draw_colored_polygon(PackedVector2Array([Vector2(0,pointer),Vector2(9,pointer+17.),Vector2(-9,pointer+17.)]),WHITE)
    draw_set_transform(centre,0.)
    var inner:=122.
    for v in [-60,-45,-30,-20,-10,0,10,20,30,45,60]:
        var angle:=deg_to_rad(v)
        line(needle(angle,inner),needle(angle,inner+(11. if v%30==0 else 6.)),WHITE,2.)
    for i in [-1,1]:
        var mark:=[Vector2(88*i,0),Vector2(46*i,0),Vector2(46*i,14)]
        poly(mark,WHITE,10.)
        poly(mark,Color("ffb329"),6.)
    field(-6,-6,12,12,WHITE)
    field(-4,-4,8,8,BACK)
    draw_set_transform(Vector2.ZERO,0.)

# Primary flight display, measured on a picture of the 737-800 unit. The
# attitude window is a rounded rectangle. Only the standby horizon is round.
const EYE:=Vector2(223.,220.)
const WINDOW:=Rect2(100.,100.,247.,232.)
const SKY:=Color("0a85c2")
const EARTH:=Color("8d4312")
const AMBER:=Color("ffb329")
const PER_DEGREE:=4.72
var frame:=PackedVector2Array()
var core:=PackedVector2Array()

static func rounded_box(box:Rect2,radius:float)->PackedVector2Array:
    var out:=PackedVector2Array()
    var corners:=[box.position+Vector2(radius,radius),Vector2(box.end.x-radius,box.position.y+radius),
        box.end-Vector2(radius,radius),Vector2(box.position.x+radius,box.end.y-radius)]
    for i in 4:
        for j in 9:out.append(corners[i]+Vector2.from_angle(PI+PI*.5*(i+j/8.))*radius)
    return out

## Signed distance from the aircraft symbol down to the horizon, measured
## along the banked vertical. A strip of sky or ground always stays in view.
static func horizon_offset(outline:PackedVector2Array,bank:float,pitch:float)->float:
    var down:=Vector2(0.,1.).rotated(-bank)
    var low:=INF
    var high:=-INF
    for q in outline:
        var d:=(q-EYE).dot(down)
        low=minf(low,d)
        high=maxf(high,d)
    return clampf(pitch*PER_DEGREE,low+13.,high-13.)

func clipped(a:Vector2,b:Vector2,tone:Color,width:float)->void:
    for part in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a,b]),frame):
        draw_polyline(part,tone,width,true)

func caution(at:Vector2,word:String,upright:=true)->void:
    # Failure flags are amber words in an amber box.
    var extent:=Vector2(19.*word.length()+14.,34.) if upright else Vector2(28.,25.*word.length()+10.)
    draw_rect(Rect2(at-extent*.5,extent),AMBER,false,2.)
    if upright:txt(word,at,29,AMBER)
    else:
        for i in word.length():txt(word[i],at+Vector2(0.,25.*(i-.5*(word.length()-1))),25,AMBER)

func attitude()->void:
    if frame.is_empty():
        frame=rounded_box(WINDOW,24.)
        core=rounded_box(WINDOW.grow(-13.),14.)
    if not s.gyroReady:
        caution(EYE,"ATT")
        return
    var pitch:=clampf(s.pitch,-90.,90.)
    var bank:=deg_to_rad(s.roll)
    draw_colored_polygon(frame,SKY)
    var dy:=horizon_offset(frame,bank,pitch)
    var turned:=func(x:float,y:float)->Vector2:return EYE+Vector2(x,y).rotated(-bank)
    var half:=PackedVector2Array([turned.call(-500.,dy),turned.call(500.,dy),turned.call(500.,dy+900.),turned.call(-500.,dy+900.)])
    for part in Geometry2D.intersect_polygons(frame,half):draw_colored_polygon(part,EARTH)
    clipped(turned.call(-500.,dy),turned.call(500.,dy),WHITE,2.5)
    for j in range(-36,37):
        if j==0:continue
        # The scale follows the true pitch and stops short of the bank scale.
        var y:=pitch*PER_DEGREE-2.5*j*PER_DEGREE
        if y<-86. or y>(82. if s.agl*3.2808399<2500. else 108.):continue
        var wide:=53. if j%4==0 else 27. if j%2==0 else 13.
        clipped(turned.call(-wide,y),turned.call(wide,y),WHITE,2.)
        if j%4!=0:continue
        for side in [-1.,1.]:
            var at:Vector2=turned.call(side*(wide+13.),y)
            if not Geometry2D.is_point_in_polygon(at,core):continue
            # The radio height keeps its place at the lower edge.
            if s.agl*3.2808399<2500. and at.y>296. and absf(at.x-EYE.x)<52.:continue
            draw_set_transform(at,-bank)
            txt(str(absi(j*5/2)),Vector2.ZERO,17,WHITE)
            draw_set_transform(Vector2.ZERO,0.)
    # Fixed bank scale, fixed zero mark, moving pointer with the slip bar.
    for mark in [-60,-45,-30,-20,-10,10,20,30,45,60]:
        var a:=deg_to_rad(mark)
        clipped(EYE+needle(a,113.),EYE+needle(a,129. if mark%30==0 else 121.),WHITE,2.5)
    draw_colored_polygon(PackedVector2Array([EYE+Vector2(0.,-110.),EYE+Vector2(-8.,-120.),EYE+Vector2(8.,-120.)]),WHITE)
    draw_set_transform(EYE,-bank)
    var steep:=absf(s.roll)>=35.
    var tone:=AMBER if steep else WHITE
    var pointer:=[Vector2(0.,-109.),Vector2(10.,-97.),Vector2(-10.,-97.),Vector2(0.,-109.)]
    if steep:draw_colored_polygon(PackedVector2Array(pointer.slice(0,3)),tone)
    else:poly(pointer,tone,2.)
    var slip:=clampf(s.beta*2.73,-30.,30.)
    draw_rect(Rect2(slip-10.,-95.,20.,5.),tone,steep,-1. if steep else 2.)
    draw_set_transform(Vector2.ZERO,0.)
    # Fixed aircraft symbol, black with a white edge.
    for side in [-1.,1.]:
        var wing:=PackedVector2Array([Vector2(104.,-4.),Vector2(46.,-4.),Vector2(46.,16.),Vector2(54.,16.),Vector2(54.,5.),Vector2(104.,5.)])
        for i in wing.size():wing[i]=EYE+Vector2(wing[i].x*side,wing[i].y)
        draw_colored_polygon(wing,Color.BLACK)
        wing.append(wing[0])
        draw_polyline(wing,WHITE,2.,true)
    draw_rect(Rect2(EYE-Vector2(4.,4.),Vector2(8.,8.)),Color.BLACK)
    draw_rect(Rect2(EYE-Vector2(4.,4.),Vector2(8.,8.)),WHITE,false,2.)
    if s.agl>=0. and s.agl*3.2808399<2500.:txt("%d"%roundi(s.agl*3.2808399),Vector2(EYE.x,317.),21,WHITE)

func tape(left:float,right:float,reading:float,scale:float,step:int,every:int,width:float,on_right:bool)->void:
    draw_rect(Rect2(left,59.,right-left,323.),PANEL)
    var first:=int(floor((reading-162./scale)/step))*step
    for i in 60:
        var value:=first+i*step
        var y:=EYE.y+(reading-value)*scale
        if y<61.:break
        if y>380. or value<0 and not on_right:continue
        var x:=left if on_right else right-12.
        line(Vector2(x,y),Vector2(x+(7. if on_right else 12.),y),WHITE,2.)
        if value%every==0 and y>69. and y<372.:
            txt(str(value),Vector2(right-3. if on_right else right-17.,y),17 if on_right else 20,WHITE,1)
    # Boxed reading with its point on the scale.
    var tip:=left+8. if on_right else right-1.
    var near:=tip+9. if on_right else tip-9.
    var far:=near+width if on_right else near-width
    var box:=PackedVector2Array([Vector2(far,197.),Vector2(near,197.),Vector2(near,211.),Vector2(tip,220.),
        Vector2(near,229.),Vector2(near,243.),Vector2(far,243.)])
    draw_colored_polygon(box,BACK)
    box.append(box[0])
    draw_polyline(box,WHITE,2.,true)
    txt(str(roundi(reading)),Vector2(maxf(near,far)-5.,220.),20 if on_right else 28,WHITE,1)

## Height on the vertical speed scale. The scale is wide near level flight
## and compressed beyond 2000 ft/min.
static func climb_mark(fpm:float)->float:
    var size_:=absf(fpm)*.001
    var h:=47.*size_ if size_<1. else 47.+31.*(size_-1.) if size_<2. else 78.+6.25*(minf(size_,6.)-2.)
    return signf(fpm)*h

func climb_scale(fpm:float)->void:
    var plate:=PackedVector2Array([Vector2(464,108),Vector2(486,108),Vector2(511,162),Vector2(511,278),
        Vector2(486,332),Vector2(464,332),Vector2(464,264),Vector2(476,252),Vector2(476,188),Vector2(464,176)])
    draw_colored_polygon(plate,PANEL)
    for value in [500,1000,1500,2000,4000,6000]:
        for side in [-1.,1.]:
            var y:=EYE.y-climb_mark(side*value)
            line(Vector2(480,y),Vector2(485. if value%1000 else 488.,y),WHITE,2.)
            if value in [1000,2000,6000]:txt(str(value/1000),Vector2(472.,y),14,WHITE)
    line(Vector2(480,EYE.y),Vector2(490,EYE.y),WHITE,2.)
    # The hand turns about a point off the right edge of the glass.
    var mark:=EYE.y-climb_mark(fpm)
    line(Vector2(511.,lerpf(mark,EYE.y,.42)),Vector2(485.,mark),WHITE,3.)
    if absf(fpm)>400.:
        txt(str(roundi(absf(fpm)/50.)*50),Vector2(488.,95. if fpm>0. else 346.),18,WHITE)

func compass_arc()->void:
    var pivot:=Vector2(223.,569.)
    var plate:=PackedVector2Array()
    for i in 41:
        var a:=lerpf(-1.238,1.238,i/40.)
        plate.append(pivot+needle(a,175.))
    draw_colored_polygon(plate,PANEL)
    if not s.gyroReady:
        caution(Vector2(223.,452.),"HDG")
        return
    for k in 72:
        var a:=wrapf(deg_to_rad(k*5.-s.heading),-PI,PI)
        if absf(a)>1.17:continue
        var u:=needle(a,1.)
        line(pivot+u*174.,pivot+u*(164. if k%2==0 else 169.),WHITE,2.)
        if k%2==0 and absf(a)<1.02:
            draw_set_transform(pivot+u*152.,a)
            txt(str(k/2),Vector2.ZERO,23 if k%6==0 else 17,WHITE)
            draw_set_transform(Vector2.ZERO,0.)
    poly([pivot+Vector2(0.,-175.),pivot+Vector2(-8.,-188.),pivot+Vector2(8.,-188.),pivot+Vector2(0.,-175.)],WHITE,2.)
    # Track line from the ground velocity. The simulator has no magnetic
    # variation, so the card is referred to true north.
    var v:=Vector2(p.velocity[0],-p.velocity[2])
    var drift:=wrapf(atan2(v.x,v.y)-deg_to_rad(s.heading),-PI,PI) if v.length()>15. else 0.
    if absf(drift)<1.1:line(pivot+needle(drift,174.),pivot+needle(drift,62.),WHITE,2.)
    txt("TRU",Vector2(286.,484.),17,OK)

func primary_flight()->void:
    draw_set_transform(Vector2.ZERO,0.)
    field(0,0,512,512,BACK)
    # Mode annunciator: thrust, roll, pitch. Empty without the hold.
    field(81.,6.,290.,28.,PANEL)
    for x in [177.,274.]:line(Vector2(x,6.),Vector2(x,34.),WHITE,2.)
    if s.get("level",false):
        txt("HDG SEL",Vector2(225.5,20.),18,OK)
        txt("ALT HOLD",Vector2(322.5,20.),18,OK)
        txt("CMD",Vector2(EYE.x,84.),23,OK)
    attitude()
    compass_arc()
    if s.airData:
        tape(8.,71.,s.cas*1.94384449,2.7,10,20,57.,false)
        tape(385.,449.,s.altitude*3.2808399,.2035,100,200,69.,true)
        climb_scale(s.climb*196.85039)
        if s.mach>=.4:txt((".%03d"%roundi(s.mach*1000.)) if s.mach<.9995 else "%.2f"%s.mach,Vector2(41.,401.),20,WHITE)
        else:txt("GS %d"%roundi(Vector2(p.velocity[0],p.velocity[2]).length()*1.94384449),Vector2(41.,401.),19,WHITE)
        txt("STD",Vector2(425.,401.),20,OK)
    else:
        caution(Vector2(40.,220.),"SPD",false)
        caution(Vector2(417.,220.),"ALT",false)
        caution(Vector2(489.,220.),"VERT",false)

func standby_reading()->Dictionary:
    if s.has("standbyGyro"):return s.standbyGyro
    # Old tapes only recorded the primary indication and its bus.
    if s.is_empty() or not s.powered:return {}
    return {"roll":s.roll,"pitch":s.pitch,"valid":s.gyroReady,"mounted":true}

func navigation()->void:
    # Map display: aircraft at the bottom, heading arc on top.
    var origin:=Vector2(768,421)
    draw_set_transform(origin,0.)
    var v:=Vector2(p.velocity[0],-p.velocity[2])
    txt("GS",Vector2(-246,-396),17,WHITE,-1)
    txt(str(roundi(v.length()*1.94384449)),Vector2(-218,-396),22,WHITE,-1)
    txt("TAS",Vector2(-246,-370),17,WHITE,-1)
    txt(str(roundi(s.tas*1.94384449)) if s.airData else "---",Vector2(-206,-370),22,WHITE if s.airData else AMBER,-1)
    txt("WPT %02d"%int(s.wp+1),Vector2(246,-396),20,MAG,1)
    var distance:float=s.range/1852.
    txt("%.1f NM"%distance,Vector2(246,-370),20,WHITE,1)
    if v.length()>20.:
        var left:=int(minf(5999.,s.range/v.length()))
        txt("%d:%02d"%[left/60,left%60],Vector2(246,-344),20,WHITE,1)
    if not s.gyroReady:
        caution(Vector2(0.,-180.),"MAP")
        draw_set_transform(origin,0.)
        caution(Vector2(0.,-394.),"HDG")
        draw_set_transform(Vector2.ZERO,0.)
        return
    txt("HDG",Vector2(-62,-396),19,OK)
    draw_rect(Rect2(-32,-411,64,30),WHITE,false,2.)
    txt("%03d"%posmod(roundi(s.heading),360),Vector2(0,-396),25,WHITE)
    txt("TRU",Vector2(62,-396),19,OK)
    poly([Vector2(0,-336),Vector2(-8,-352),Vector2(8,-352),Vector2(0,-336)],WHITE,2.)
    for j in range(1,4):ring(Vector2.ZERO,j*83.25,Color("9fb0b8"),1.6,PI*1.25,PI*1.75)
    ring(Vector2.ZERO,333.,WHITE,2.,PI*1.272,PI*1.728)
    for j in 72:
        var a:=wrapf(deg_to_rad(j*5.-s.heading),-PI,PI)
        if absf(a)>.716:continue
        line(needle(a,333),needle(a,325. if j%2 else 318.),WHITE,2.)
        if j%2==0:
            draw_set_transform(origin+needle(a,302.),a)
            txt(str(j/2),Vector2.ZERO,23 if j%6==0 else 17,WHITE)
            draw_set_transform(origin,0.)
    poly([Vector2(0,0),Vector2(12,32),Vector2(-12,32),Vector2(0,0)],WHITE,2.5)
    # Track line over the ground, then the leg to the active waypoint.
    if v.length()>15.:
        var drift:=wrapf(atan2(v.x,v.y)-deg_to_rad(s.heading),-PI,PI)
        if absf(drift)<.716:line(Vector2.ZERO,needle(drift,333),WHITE,1.6)
    var nm:=5.
    while nm<distance and nm<640.:nm*=2.
    var brg:=wrapf(deg_to_rad(s.bearing-s.heading),-PI,PI)
    var goal:=needle(brg,clampf(distance/nm,.04,.98)*333.)
    var ratio:=minf(1.,240./maxf(.1,absf(goal.x)))
    if goal.y>60.:ratio=minf(ratio,60./goal.y)
    var inside:=ratio>=1.
    goal*=ratio
    line(Vector2.ZERO,goal,MAG,3.)
    # A waypoint outside the glass has a leg that runs off, without a star.
    if inside:
        var star:=[]
        for j in 9:star.append(goal+Vector2.from_angle(j*PI*.25)*(12. if j%2==0 else 4.))
        poly(star,MAG,2.)
        txt("%02d"%int(s.wp+1),goal+Vector2(16.,14.),17,MAG,-1)
    txt(str(roundi(nm*.5)) if nm>5. else "2.5",Vector2(-14,-166),17,WHITE,1)
    draw_set_transform(Vector2.ZERO,0.)

func arc_meter(o:Vector2,value:float,hi:float,limit:float,label:String)->void:
    # The dial opens to the upper right, where the boxed reading sits.
    var stop:=lerpf(.5*PI,.5*PI+3.67,clampf(value/hi,0.,1.))
    var fan:=PackedVector2Array([o])
    for i in 33:fan.append(o+needle(lerpf(.5*PI,stop,i/32.),45.))
    if value>.01*hi:draw_colored_polygon(fan,PANEL)
    ring(o,54.,WHITE,2.,0.,3.67)
    line(o,o+needle(stop,54.),WHITE,3.)
    var red:=lerpf(.5*PI,.5*PI+3.67,limit/hi)
    line(o+needle(red,49.),o+needle(red,63.),Color("fb5043"),4.)
    draw_rect(Rect2(o.x+2.,o.y-42.,72.,30.),BACK)
    draw_rect(Rect2(o.x+2.,o.y-42.,72.,30.),Color("fb5043") if value>limit else WHITE,false,2.)
    txt(label,Vector2(o.x+70.,o.y-27.),22,WHITE,1)

func fuel_dial(o:Vector2,kg:float,full:float,label:String)->void:
    ring(o,44.,WHITE,2.,PI*.75,PI*2.25)
    var end:=PI*.75+PI*1.5*clampf(kg/full,0.,1.)
    ring(o,38.,AMBER if kg<453. and label!="CTR" else WHITE,6.,PI*.75,maxf(PI*.7501,end))
    txt(label,o+Vector2(0.,-14.),15,CYAN)
    txt(str(roundi(kg*.1)*10),o+Vector2(0.,8.),20,WHITE)

func engines()->void:
    # Upper display: N1, EGT and fuel flow on the left, crew alerts and the
    # three tanks on the right.
    var origin:=Vector2(0.,512.)
    draw_set_transform(origin,0.)
    for i in 2:
        var e:Dictionary=s.engines[i]
        var x:=66.+142.*i
        arc_meter(Vector2(x,104.),e.n1,110.,104.,"%.1f"%e.n1)
        arc_meter(Vector2(x,244.),e.egt,1050.,950.,str(roundi(e.egt)))
        draw_rect(Rect2(x-22.,350.,84.,32.),WHITE,false,2.)
        txt("%.2f"%(e.flow*.001),Vector2(x+57.,366.),24,WHITE,1)
        if e.fire>0. or not e.run:txt("FIRE" if e.fire>0. else "ENG FAIL",Vector2(x+10.,272.),20,Color("fb5043") if e.fire>0. else AMBER)
    txt("N1",Vector2(137.,150.),17,CYAN)
    txt("EGT",Vector2(137.,290.),17,CYAN)
    txt("FF",Vector2(157.,366.),17,CYAN)
    var alerts:=[]
    for i in 2:
        if s.engines[i].run and s.engines[i].oil<13.:alerts.append("LOW OIL PRESS %d"%(i+1))
    for i in 2:
        if s.tanks[i].kg<453.:alerts.append("LOW FUEL %d"%(i+1))
    for i in alerts.size():
        field(312.,28.+34.*i,190.,28.,AMBER)
        txt(alerts[i],Vector2(407.,42.+34.*i),19,BACK)
    fuel_dial(Vector2(405.,262.),s.tanks[2].kg,11492.,"CTR")
    fuel_dial(Vector2(352.,358.),s.tanks[0].kg,4701.,"1")
    fuel_dial(Vector2(458.,358.),s.tanks[1].kg,4701.,"2")
    txt("FUEL KG",Vector2(405.,422.),17,CYAN)
    txt(str(roundi(s.fuel*.1)*10),Vector2(405.,450.),25,WHITE)
    # Lower display: core speed, fuel flow and oil, with both hydraulic systems.
    draw_set_transform(Vector2(512.,512.),0.)
    var rows:=["N2","FF","OIL PRESS","HYD PRESS"]
    for n in 4:
        var y:=92.+94.*n
        txt(rows[n],Vector2(256.,y),19,CYAN)
        for i in 2:
            var e:Dictionary=s.engines[i]
            var x:=112.+288.*i
            var value:float=[e.n2,e.flow*.001,e.oil,s.pressure[i]*3000.][n]
            var full:float=[110.,6.,100.,4000.][n]
            var low:bool=n==2 and e.run and value<13. or n==3 and value<1300.
            var ink:=AMBER if low else WHITE
            draw_rect(Rect2(x-48.,y-17.,96.,32.),ink,false,2.)
            txt(["%.1f","%.2f","%.0f","%.0f"][n]%value,Vector2(x+42.,y),24,ink,1)
            line(Vector2(x-48.,y+25.),Vector2(x+48.,y+25.),PANEL,5.)
            line(Vector2(x-48.,y+25.),Vector2(x-48.+96.*clampf(value/full,0.,1.),y+25.),ink,5.)
    for i in 2:txt(["1","2"][i] if i<2 else "",Vector2(112.+288.*i,42.),22,CYAN)
    txt("BUS  %.1f V"%s.volts,Vector2(256,470),21,OK)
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
        standby_horizon(STANDBY,gyro.roll,gyro.pitch,gyro.valid)
    if not s.powered:return
    primary_flight()
    navigation()
    engines()
    instruments()
