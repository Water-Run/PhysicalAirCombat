# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
const C=preload("res://carbon.gd")
const CAM=preload("res://camera.gd")
var s:Dictionary
var pose:Dictionary
var cam:int
var unit:int
var hour:=12.
var clock_s:=0.
var id:=""
var debug:=false
var fields_mask:=2047

func assign(info:Dictionary,position_:Dictionary,view:int,time_of_day:float,system:int)->void:
    s=info
    pose=position_
    cam=view
    hour=time_of_day
    unit=system
    clock_s=float(s.get("environmentTime",s.time))
    id=str(pose.id)
    queue_redraw()

func _ink(value:String,x:float,y:float,px:int,ink:Color,weight:=2)->void:
    draw_string(C.font(weight),Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,ink)

func _draw()->void:
    if s.is_empty():return
    var ruler:=C.MUTED
    var accent:=C.PALE
    draw_rect(Rect2(Vector2.ZERO,size),C.FLOATING)
    draw_line(Vector2.ZERO,Vector2(size.x,0),C.RULE)
    draw_rect(Rect2(0.,0.,6.,size.y),C.BLUE)
    var fine:=size.x>1370.
    var metric:=unit!=2
    if unit==0:metric=not id.begins_with("F-")
    var speed:=SPD.factor(id,unit)
    var height:=1. if metric else 3.28084
    var speed_unit:=SPD.unit(id,unit)
    var high_unit:="m" if metric else "ft"
    var climb:="%.1f"%s.climb if metric else str(roundi(s.climb*196.85))
    var local:=posmod(roundi(hour*3600.+clock_s),86400)
    var position_:Array=pose.position
    var heading:=posmod(roundi(s.heading),360)
    var marker:="   %03d°"%heading
    var name_:=preload("res://designations.gd").short_name(id)
    _ink(name_,24.,30.,20,C.INK,1)
    _ink(CAM.NAMES[cam],24.,55.,14,accent,0)
    var n2:=str(roundi(s.engines[0].n2))
    if s.engines.size()==2:n2+="/"+str(roundi(s.engines[1].n2))
    var has_external:bool=pose.get("externalCapacityKg",0.)>0.
    var remaining:=float(s.fuel)+float(pose.get("externalFuelKg",0.))
    var fields:=[
        ["IAS   "+speed_unit,str(roundi(s.cas*speed))],
        ["TAS   "+speed_unit,str(roundi(s.tas*speed))],
        ["MACH","%.3f"%s.mach],["ALT   "+high_unit,str(roundi(s.altitude*height))],
        ["AGL   "+high_unit,str(roundi(s.agl*height))],
        ["VSI   "+("m/s" if metric else "ft/min"),climb],["HDG","%03d°"%heading],
        ["AoA","%.1f°"%s.alpha],["G","%+.2f"%s.nz],["N2   %",n2],
        [("总油  " if has_external else "内油  ")+("kg" if metric else "lb"),str(roundi(remaining*(1. if metric else 2.20462)))]]
    var left:=164.
    var right:=248. if fine else 138.
    var shown:=0
    for i in fields.size():
        if fields_mask&(1<<i):shown+=1
    var step:=(size.x-left-right)/maxi(1,shown)
    var slot:=0
    for i in fields.size():
        if not (fields_mask&(1<<i)):continue
        var start:=left+slot*step
        slot+=1
        draw_line(Vector2(start,14.),Vector2(start,size.y-14.),C.RULE)
        _ink(fields[i][0],start+12.,23.,13,ruler)
        var danger:bool=(i==7 and s.stalls) or (i==8 and s.overload) or (i==10 and s.lowFuel)
        _ink(fields[i][1],start+12.,52.,20,C.WARN if danger else C.INK)
    var x:=size.x-right+14.
    _ink("%02d:%02d:%02d"%[local/3600,(local/60)%60,local%60],x,27.,18,accent)
    if fine:_ink("N %.4f°   E %.4f°"%[position_[0],position_[1]],x,53.,14,ruler)

func read(hud:Control)->void:
    fields_mask=int(hud.settings.strip_fields)
    # Wall clock of the departure airport, as on the plan and pause pages.
    var origin:Dictionary=hud.map.fields[int(hud.mission.runway)] if hud.map!=null else {}
    assign(hud.state,hud.p,hud.camera.view,preload("res://ephemeris.gd").wall_seconds(hud.mission.hour,origin)/3600.,int(hud.settings.get("units",0)))
