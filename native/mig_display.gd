# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## One vector symbol generator feeds both the combiner and repeater.
const FONT=preload("res://fonts/IBMPlexMono-Medium.ttf")
const MODES:=["МРШ","ДВБ","ВЕРТ","ОПТ","ШЛМ","ТЕП","ЗМЛ"]
const STORES:=["","П","9Л","9М","60М","73","7","27Р","С8","АБ","9Б","3С","ПЛ2","ПЛ5","ПЛ8","27Т","120",
    "ПБ","ПБ","ПБ","ПБ","ПБ","ПБ","ПБ","ПБ","ПБ","ПЛ12"]
var target:Control
var factor:=1.
var origin:=Vector2.ZERO
var ink:=Color.WHITE
var scale_:=1.

func stroke(a:Vector2,b:Vector2,width:=1.5)->void:
    target.draw_line(origin+a*factor,origin+b*factor,ink,maxf(1.,width*factor),true)

func line(x:float,y:float,u:float,v:float,width:=1.5)->void:
    stroke(Vector2(x,y),Vector2(u,v),width)

func mark(o:Vector2,r:float)->void:
    target.draw_arc(origin+o*factor,r*factor,0.,TAU,56,ink,maxf(1.,1.8*factor),true)

func text(value:String,x:float,y:float,height:=16.)->void:
    var px:=roundi(factor*height)
    var size:=FONT.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px)
    target.draw_string(FONT,origin+Vector2(x,y)*factor+Vector2(-size.x*.5,px*.34),value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

func draw(canvas:Control,s:Dictionary,p:Dictionary,mid:Vector2,units:float,crt:bool)->void:
    target=canvas
    origin=mid
    factor=units if crt else units*.9
    ink=Color("6ddf67") if crt else Color.WHITE
    var mode:=clampi(int(s.mode)-1,0,6)
    var bank:=deg_to_rad(s.roll)
    var pitch:=float(s.pitch)
    var nav:=mode==0
    var course:=float(s.heading)
    var current:=roundi(s.cas*.36)*10
    var radio:bool=s.agl<1000. and s.get("radarValid",true)
    var alt:=roundi(maxf(0.,s.agl)) if radio else roundi(s.altitude*.1)*10
    if nav:
        text(str(roundi(s.targetSpeed*.36)*10),-129.,-112.,14.)
        text(str(roundi(s.targetHeight*.1)*10),129.,-112.,14.)
    text(str(current),-129.,-91.,20.)
    text(str(alt)+(" Р" if radio else ""),129.,-91.,19.)
    line(-160.,-78.,-100.,-78.)
    var accel:=clampf(s.get("acceleration",0.)*4.,-24.,24.)
    line(-135.+accel,-69.,-130.+accel,-77.)
    line(-130.+accel,-77.,-125.+accel,-69.)
    var start:=floori(course/5.)*5
    line(-84.,-77.,84.,-77.)
    for a in range(start-15,start+21,5):
        var x:float=(a-course)*5.71
        if absf(x)>84.:continue
        line(x,-77.,x,-86. if a%10==0 else -83.)
        if a%10==0 and absf(x)<78.:text("%02d"%(posmod(a,360)/10),x,-95.,14.)
    line(-9.,-65.,0.,-77.)
    line(9.,-65.,0.,-77.)
    line(-9.,-65.,9.,-65.)
    var datum:=Vector2(0.,12.)
    var n:=Vector2(0.,1.).rotated(bank)
    var u:=Vector2(1.,0.).rotated(bank)
    if s.get("gyroReady",true):
        # A mobile bank index against the fixed reference arc, with a
        # vertically scrolling pitch scale on the right (degrees).
        for d in range(-60,61,15):
            if d==0:continue
            var ray:=Vector2.DOWN.rotated(deg_to_rad(d))
            stroke(datum+ray*59.,datum+ray*(73. if d%30==0 else 66.))
        for sign_ in [-1.,1.]:
            stroke(datum+u*11.*sign_,datum+u*54.*sign_,1.93)
            stroke(datum+u*39.*sign_,datum+u*39.*sign_+n*9.)
        stroke(datum-n*38.,datum-n*12.,1.95)
        line(-7,12,7,12)
        line(0,5,0,19)
        var base:=floori(pitch/10.)*10
        for angle in range(base-20,base+31,10):
            var y:=12.+(pitch-angle)*3.24
            if y< -59. or y>86.:continue
            line(83.,y,96.,y)
            text(str(angle),115.,y,14.)
            if angle==0:line(-77.,y,82.,y,1.86)
        line(78.,7.,85.,12.)
        line(78.,17.,85.,12.)
    else:
        text("АГ",-73.,67.,18.)
    if nav:
        var yaw:=wrapf(s.bearing-course,-180.,180.)
        var elev:=rad_to_deg(atan2(s.targetHeight-s.altitude,maxf(1.,s.range)))
        var delta:=Vector2(yaw*3.18,(pitch-elev)*3.18).rotated(-bank)
        mark(Vector2(clampf(delta.x,-112.,94.),clampf(12.+delta.y,-46.,77.)),14.)
        text("%.1f"%(s.range*.001),6.,116.,19.)
    else:
        var weapon:=clampi(int(s.weapon),0,STORES.size()-1)
        text(STORES[weapon],6.,93.,17.)
        var order:=[4,2,0,1,3,5]
        for j in order.size():
            var rack:int=order[j]
            if rack>=p.mounts.size() or p.mounts[rack][1]>1:continue
            var x:float=(j-2.5)*22.
            line(x-7.,117.,x+7.,117.,2.24)
            if s.rack==rack:text(str(rack+1),x,107.,12.)
        if mode==2:
            line(-23.,-49.,-23.,65.)
            line(23.,-49.,23.,65.)
        elif mode in [3,4,5]:mark(datum,39.)
        for contact in s.tracks:
            var yaw:=wrapf(contact.bearing-course,-180.,180.)
            var where_:=Vector2(yaw*3.1,(pitch-contact.elevation)*3.1).rotated(-bank)+datum
            if not crt:
                # The selected contact must stay on the projected ray
                # when the reticle or the surrounding labels are smaller.
                var point:Vector2=target._project(target.direction(contact.bearing,contact.elevation))
                where_=(point-origin)/factor
            if absf(where_.x)>121. or absf(where_.y)>62.:continue
            if contact.selected:mark(where_,17.)
            stroke(where_-Vector2(9.,0.),where_+Vector2(9.,0.),2.)
            if contact.friendly:stroke(where_-Vector2(9.,5.),where_+Vector2(9.,-5.),2.)
    text("ПОС" if nav and s.approach else MODES[mode],-117.,115.,18.)
    target=null
