# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## F-CK-1A original two-screen panel. The two small engine windows and
## the caution matrix are separate from the MFD pages. One shared atlas
## keeps them synchronous with the analogue instruments on replay.
const REGIONS:={
    "idf standby horizon":Vector4(576./1024.,2./3.,384./1024.,384./1536.),
    "idf caution matrix":Vector4(0.,2./3.,240./1024.,486./1536.),
    "idf flow left":Vector4(256./1024.,2./3.,288./1024.,182./1536.),
    "idf flow right":Vector4(256./1024.,1216./1536.,288./1024.,182./1536.)}
# Legend wording and channel thresholds are simulation fits. The photo
# locates the bezels but does not resolve every inscription.
const LABELS:=[
    "L FIRE","R FIRE","CANOPY",
    "L OIL","R OIL","CABIN",
    "L GEN","R GEN","DC BUS",
    "HYD A","HYD B","FLCS",
    "L FEED","R FEED","FUEL",
    "L ENG","R ENG","BATT",
    "AIR","GYRO","RADAR",
    "GEAR","BRAKE","THROT",
    "STALL","OVER G","LEAK"]

static func flow_lb_h(engine:Dictionary)->int:
    return maxi(0,roundi(float(engine.get("flow",0.))*2.20462262))

static func sources(s:Dictionary,p:Dictionary)->Dictionary:
    var engines:Array=s.get("engines",[])
    if engines.size()<2:return {}
    var left:Dictionary=engines[0]
    var right:Dictionary=engines[1]
    var bus:Dictionary=s.get("electrical",{})
    var drive:Array=bus.get("drive",[])
    var feed:Array=s.get("feed",[1.,1.])
    var pressure:Array=s.get("pressure",[1.,1.])
    var leaky:=false
    for tank in s.get("tanks",[]):
        if tank.get("wallKgS",0.)>.0005:leaky=true
    var moving:=false
    for extension in p.get("legs",[]):
        if extension>.014 and extension<.986:moving=true
    var flight:Dictionary=s.get("controlPath",{})
    return {"L FIRE":left.get("fire",0.)>.05,"R FIRE":right.get("fire",0.)>.05,
        "CANOPY":p.get("canopy",0.)>.02 and not s.get("wow",false),
        "L OIL":left.run and left.oil<8.,"R OIL":right.run and right.oil<8.,
        "CABIN":p.get("cabinPa",0.)>0. and p.cabinPa<69700.,
        "L GEN":drive.size()>0 and drive[0]<.05,"R GEN":drive.size()>1 and drive[1]<.05,
        "DC BUS":s.get("volts",28.)<23. or bus.get("faultA",0.)>1.,
        "HYD A":pressure[0]<.41,"HYD B":pressure[1]<.41,
        "FLCS":flight.get("dead",false) or flight.get("yielded",false),
        "L FEED":left.run and feed[0]<.1,"R FEED":right.run and feed[1]<.1,
        "FUEL":s.get("lowFuel",false),
        "L ENG":left.get("health",1.)<.72,"R ENG":right.get("health",1.)<.72,
        "BATT":bus.get("charge",1.)<.22,"AIR":not s.get("airData",true),
        "GYRO":not s.get("gyroReady",true),
        "RADAR":s.get("radar",false) and not s.get("radarDrive",true),
        "GEAR":moving,"BRAKE":s.get("parking",false),
        "THROT":absf(float(left.get("lever",0.))-float(right.get("lever",0.)))>.24,
        "STALL":s.get("stalls",false),"OVER G":s.get("overload",false),"LEAK":leaky}

static func standby(screen,s:Dictionary)->void:
    var data:Dictionary=s.get("standbyGyro",{})
    var center:=Vector2(768.,1216.)
    var angle:=-deg_to_rad(float(data.get("roll",0.)))
    var offset:=clampf(float(data.get("pitch",0.))*3.3,-168.,168.)
    screen.draw_set_transform(center,angle)
    screen.draw_circle(Vector2.ZERO,169.,Color("417fa3"))
    var edge:=asin(offset/169.)
    var ground:=PackedVector2Array()
    for i in 65:
        var phi:=lerpf(edge,PI-edge,i/64.)
        ground.append(Vector2(cos(phi),sin(phi))*169.)
    screen.draw_colored_polygon(ground,Color("985a34"))
    for i in range(-9,10):
        var y:=offset-i*33.
        if absf(y)>160.:continue
        var span:=sqrt(169.*169.-y*y) if i==0 else 35. if i%2 else 53.
        screen.draw_line(Vector2(-span,y),Vector2(span,y),Color("ebebd8"),5.,true)
    screen.draw_set_transform(center,0.)
    for i in [-1.,1.]:
        screen.draw_line(Vector2(27.*i,0.),Vector2(129.*i,0.),Color("ffbf56"),11.,true)
        screen.draw_line(Vector2(27.*i,0.),Vector2(27.*i,28.),Color("ffbf56"),8.,true)
    screen.draw_circle(Vector2.ZERO,6.,Color("ffbf56"))
    # Old tracks contain no independent rotor, so keep its invalid flag.
    if not data.get("valid",false) or not data.get("mounted",false):
        screen.draw_rect(Rect2(18.,-115.,89.,48.),Color("a23621"))
        screen.txt("OFF",Vector2(62.,-91.),33,Color.WHITE)

static func draw(screen,s:Dictionary,p:Dictionary)->void:
    standby(screen,s)
    screen.draw_set_transform(Vector2(0.,1024.),0.)
    var lamps:=sources(s,p)
    var power:=bool(s.get("powered",false))
    var test:bool=power and s.get("lampTest",false)
    for i in LABELS.size():
        var at:=Vector2(40.+(i%3)*80.,27.+floori(i/3.)*54.)
        var key:String=LABELS[i]
        var on:bool=power and (test or lamps.get(key,false))
        var light:=Color("ffb644")
        if i<6 or key in ["STALL","OVER G","FLCS"]:light=Color("ff3925")
        var area:=Rect2(at-Vector2(37.,24.),Vector2(74.,48.))
        screen.draw_rect(area,light if on else Color("181f22"))
        screen.draw_rect(area.grow(-2.),Color("682a16") if on else Color("2b353c"),false,1.)
        screen.txt(key,at,18,Color("141915") if on else Color("758184"))
    if not power or s.engines.size()<2:return
    for i in 2:
        var q:=Vector2(400.,91.+192.*i)
        screen.draw_rect(Rect2(q-Vector2(144.,91.),Vector2(288.,182.)),Color("0a130d"))
        screen.txt("FF    LB/H",q+Vector2(0.,-53.),26,Color("a0bc94"))
        screen.txt("88888" if test else "%05d"%flow_lb_h(s.engines[i]),q+Vector2(0.,22.),77,Color("efffd2"))
