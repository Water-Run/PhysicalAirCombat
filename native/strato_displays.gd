# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://screens.gd"
## One texture atlas for both pilots and three crew stations. The operator
## pages repeat simulated flight data. They do not emulate mission software.

const CELLS:=["rpm_pair","checks","tape","alpha_g","alerts","eagle_repeat"]
const LIME:=Color("a1e6b3")
const SOFT:=Color("6ea88a")
const RULE:=Color("285343")
const AMBER:=Color("edb772")

static func region(key:String)->Vector4:
    if key=="primary":return Vector4(0.,0.,.5,1./3.)
    if key=="powerplant":return Vector4(.5,0.,.5,1./3.)
    var i:=CELLS.find(key)
    return Vector4(.5*(i%2),(512.+floori(i*.5)*340.)/1536.,.5,340./1536.)

func _draw()->void:
    draw_rect(Rect2(0,0,1024,1536),Color("050907"))
    if s.is_empty():return
    _attitude()
    _compass()
    draw_set_transform(Vector2.ZERO,0.)
    if not s.powered:return
    # The two navigation repeaters share a cell with the left lower display.
    # All six CRT cells have separate data, UV rectangles and power response.
    for i in CELLS.size():
        var cell:=region(CELLS[i])
        var origin:=Vector2(cell.x*1024.,cell.y*1536.)
        draw_set_transform(origin,0.,Vector2(512./384.,340./320.))
        draw_rect(Rect2(0,0,384,320),Color("071612"))
        var page:String=["COURSE","LEG DATA","AIR DATA","FUEL","ELEC","SYSTEMS"][i]
        txt(page,Vector2(15,21),19,LIME,-1)
        txt(_elapsed(),Vector2(367,21),18,SOFT,1)
        line(Vector2(14,38),Vector2(370,38),RULE,1.7)
        match i:
            0:_course()
            1:_leg()
            2:_air_data()
            3:_fuel()
            4:_electrical()
            5:_systems()
    draw_set_transform(Vector2.ZERO,0.)

func _elapsed()->String:
    var seconds:=maxi(0,int(s.time))
    return "%02d:%02d:%02d"%[floori(seconds/3600.),floori(seconds/60.)%60,seconds%60]

func _row(i:int,caption:String,value:String,alert:=false)->void:
    var h:=65.+44.*i
    txt(caption,Vector2(17,h),18,SOFT,-1)
    txt(value,Vector2(367,h),21,AMBER if alert else LIME,1)
    if i!=5:line(Vector2(17,h+22.),Vector2(367,h+22.),RULE,1.)

func _course()->void:
    var c:=Vector2(191.,171.)
    var h:=deg_to_rad(float(s.heading))
    ring(c,100.,SOFT,2.)
    ring(c,52.,RULE,1.)
    for i in 36:
        var a:=i*PI/18.-h
        line(c+needle(a,91. if i%3==0 else 96.),c+needle(a,100.),LIME,1.7)
        if i%3==0:
            var label:String={0:"N",9:"E",18:"S",27:"W"}.get(i,str(i))
            txt(label,c+needle(a,116.),17,LIME)
    var b:=deg_to_rad(float(s.bearing))-h
    var wp:=c+needle(b,clampf(float(s.range)/42000.,.16,.86)*94.)
    line(c,wp,LIME,2.)
    ring(wp,5.,LIME,2.)
    line(c+Vector2(0,12),c-Vector2(0,14),PAPER,3.)
    line(c-Vector2(13,2),c+Vector2(13,-2),PAPER,3.)
    line(c+Vector2(-5,9),c+Vector2(5,9),PAPER,2.)
    txt("HDG %03d"%(roundi(float(s.heading))%360),Vector2(16,297),19,LIME,-1)
    txt("%5.1f NM"%(float(s.range)/1852.),Vector2(368,297),19,LIME,1)

func _leg()->void:
    _row(0,"LEG","APP" if s.get("approach",false) else "EN ROUTE")
    _row(1,"BEARING","%03d"%posmod(roundi(float(s.bearing)),360))
    _row(2,"DISTANCE","%.1f NM"%(s.range/1852.))
    _row(3,"HEADING","%03d"%posmod(roundi(float(s.heading)),360))
    _row(4,"ALT REF","%.0f FT"%(float(s.get("targetHeight",0.))*3.28084))
    _row(5,"TAS","%.0f KT"%(s.tas*1.943844))

func _air_data()->void:
    _row(0,"AIRSPEED","%.0f KT"%(s.cas*1.943844))
    _row(1,"MACH","%.3f"%s.mach)
    _row(2,"ALTITUDE","%.0f FT"%(s.altitude*3.28084))
    _row(3,"VERT SPEED","%+.0f FPM"%(s.climb*196.8504))
    _row(4,"ROLL","%+.1f DEG"%s.roll)
    _row(5,"PITCH","%+.1f DEG"%s.pitch)

func _fuel()->void:
    var total:=0.
    var running:=0
    for engine in s.engines:
        total+=float(engine.flow)
        if float(engine.flow)>.1:running+=1
    _row(0,"REMAINING","%.0f LB"%(s.fuel*2.20462),s.get("lowFuel",false))
    _row(1,"FLOW","%.0f LB/H"%(total*2.20462))
    _row(2,"ENDURANCE","%.2f HR"%(s.fuel/total) if total>.1 else "---")
    _row(3,"GROSS WT","%.0f LB"%(s.mass*2.20462))
    _row(4,"ENG FLOW","%d / %d"%[running,s.engines.size()])
    _row(5,"FUEL LOW","YES" if s.get("lowFuel",false) else "NO",s.get("lowFuel",false))

func _electrical()->void:
    var bus:Dictionary=s.get("electrical",{})
    _row(0,"MAIN BUS","%.1f V"%s.volts)
    _row(1,"GENERATOR","ON" if s.generator else "OFF",not s.generator)
    _row(2,"GEN OUTPUT","%.1f KW"%(float(bus.get("generatorW",0.))*.001))
    _row(3,"LOAD","%.1f KW"%(float(bus.get("loadW",0.))*.001))
    var current:=float(bus.get("batteryA",0.))
    _row(4,"BATTERY","%+.1f A"%(current if absf(current)>=.05 else 0.))
    _row(5,"LIGHTS","ON" if p.get("panelLights",false) else "OFF")

func _systems()->void:
    var test:bool=s.get("lampTest",false)
    _row(0,"STATUS","TEST" if test else "WARNING" if s.warning else "CAUTION" if s.caution else "NORMAL",s.warning or s.caution)
    _row(1,"GYRO","READY" if s.gyroReady else "ALIGN",not s.gyroReady)
    _row(2,"HYD L","%4.0f PSI"%(s.pressure[0]*3000.))
    _row(3,"HYD R","%4.0f PSI"%(s.pressure[1]*3000.))
    _row(4,"GEAR","DOWN" if p.gear>.986 else "UP" if p.gear<.04 else "TRANSIT")
    _row(5,"FLAPS","%.0f%%"%(float(p.surfaces[4])*100.))
