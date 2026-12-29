# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://hud.gd"
## Original angular flight symbology for the simulator's 2000-5EI.
## The projected ladder and velocity marker use the same local frame
## and optical eye box as the other collimated instruments.
func _datum_box(x:float,y:float,w:float)->void:
    _symbol([Vector2(x-w,y+8)*unit,Vector2(x-w,y-12)*unit,Vector2(x+w,y-12)*unit,Vector2(x+w,y+8)*unit],.86)

func _clear(q:Vector2)->bool:
    # Reserve the speed, height and climb readouts in high-bank turns.
    var p:=q/unit
    if p.y<60. or p.y>265.:return false
    if p.y<128. or p.y>184.:return p.x>109. and p.x<306.
    return p.x>42. and p.x<371.

func _delta_ladder()->void:
    var course:=track_heading if has_path else float(s.heading)
    for mark in range(-90,91,5):
        if absf(mark-float(s.pitch))>16.:continue
        var elevation:=clampf(float(mark),-89.5,89.5)
        var scale:=maxf(.19,cos(deg_to_rad(elevation)))
        for sign_ in [-1.,1.]:
            var span:=6.08 if mark==0 else 3.82
            var end:=Vector2.ZERO
            for j in 11:
                var bearing:float=course+sign_*lerpf(1.29,span,float(j)/10.)/scale
                var next:=_project(direction(bearing,elevation))
                if j>0 and (mark>=0 or j%2==0) and _clear(end) and _clear(next):
                    _line(end,next,.82)
                end=next
            if mark==0 or not _clear(end):continue
            var angle:float=course+sign_*span/scale
            var hook:=_project(direction(angle,elevation-signf(elevation)*.36))
            var label:=_project(direction(angle+sign_*.94/scale,elevation))
            if _clear(hook):_line(end,hook,.81)
            if _clear(label):_text(str(absi(mark)),label,14.)
    if has_path and not s.wow and _clear(velocity):
        _ring(velocity,7.5*unit)
        _line(velocity-Vector2(0,7.6)*unit,velocity-Vector2(0,16.5)*unit)
        for sign_ in [-1.,1.]:
            _line(velocity+Vector2(sign_*7.6,0)*unit,velocity+Vector2(sign_*21.,0)*unit)
    # Dash on either side of the aircraft's optical datum.
    for side in [-1.,1.]:
        _symbol([center+Vector2(16.*side,0.)*unit,center+Vector2(7.*side,0.)*unit,
            center+Vector2(4.*side,3.)*unit,center])

func _draw()->void:
    if s.is_empty() or not active:return
    _delta_ladder()
    # Airspeed and barometric altitude use the atmospheric state.
    # Flight-path angle follows actual velocity, including wind drift.
    var top:=44.*unit
    var mid:=aperture.x*.5
    var first:=int(floor(s.heading/5.))*5
    for mark in range(first-15,first+21,5):
        var x:=mid+tan(deg_to_rad(mark-s.heading))*focal*.451
        if absf(x-mid)>102.*unit:continue
        var big:=mark%10==0
        _line(Vector2(x,top+3.*unit),Vector2(x,top+(14. if big else 9.)*unit),.82)
        if big:_text("%02d"%(posmod(mark,360)/10),Vector2(x,top-7.*unit),15.)
    _symbol([Vector2(mid-5.*unit,top+23.*unit),Vector2(mid,top+15.*unit),
        Vector2(mid+5.*unit,top+23.*unit)])
    var cas:=maxi(0,roundi(s.cas*1.943844))
    var altitude:=roundi(float(s.altitude)/.3048)
    var left:=65.*unit
    var right:=352.*unit
    _datum_box(left/unit,83.,29.)
    _datum_box(right/unit,83.,32.)
    _text("%03d"%cas,Vector2(left,83.*unit),20.)
    _text("%05d"%altitude,Vector2(right,83.*unit),18.)
    _text("M %.2f"%s.mach,Vector2(left,105.*unit),15.)
    _text("%+.1f G"%s.nz,Vector2(left,206.*unit),15.)
    _text("A %+.1f"%s.alpha,Vector2(left,226.*unit),15.)
    if s.agl<762. and s.agl>=0.:
        _text("R %d"%roundi(s.agl/.3048),Vector2(right,209.*unit),17.)
    _text("%.1f NM"%(s.range/1852.),Vector2(right,233.*unit),15.)
    _text(MODES_EN[clampi(int(s.mode)-1,0,6)],Vector2(82,263)*unit,18.)
    if int(s.mode)>1:_tracking()
    if (s.stalls or s.overload or s.lowFuel) and fmod(time,.73)<.54:
        _text("STALL" if s.stalls else "G LIMIT" if s.overload else "FUEL",Vector2(210.,252.)*unit,20.)
