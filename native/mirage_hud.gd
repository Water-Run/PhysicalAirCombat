# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://hud.gd"
## The transparent HUD and the head-level sight below it have independent
## fields of view. Pitch marks are projected rays. The heading strip is a
## graduated instrument, so crossing north cannot jump the tape by 360°.

func _datum_box(x:float,y:float,w:float)->void:
    for side in [-1.,1.]:
        _symbol([Vector2(x+side*(w-9.),y-13.)*unit,Vector2(x+side*w,y-13.)*unit,
            Vector2(x+side*w,y+12.)*unit,Vector2(x+side*(w-9.),y+12.)*unit],1.03)

func _clear(q:Vector2)->bool:
    if not q.is_finite():return false
    var p:=q/unit
    if p.y<63. or p.y>255.:return false
    if p.y<126. or p.y>186.:return p.x>113. and p.x<303.
    return p.x>41. and p.x<373.

func _delta_ladder()->void:
    var course:=track_heading if has_path else float(s.heading)
    for mark in range(-90,91,5):
        if absf(mark-float(s.pitch))>16.:continue
        var elevation:=clampf(float(mark),-89.5,89.5)
        var scale:=maxf(.19,cos(deg_to_rad(elevation)))
        for sign_ in [-1.,1.]:
            var span:=7.35 if mark==0 else 3.78
            var end:=Vector2.ZERO
            for j in 13:
                var bearing:float=course+sign_*lerpf(1.48,span,float(j)/12.)/scale
                var next:=_project(direction(bearing,elevation))
                if j>0 and (mark>=0 or j%2==0) and _clear(end) and _clear(next):
                    _line(end,next,1.08 if mark==0 else .92)
                end=next
            if mark==0 or not _clear(end):continue
            var angle:float=course+sign_*span/scale
            var hook:=_project(direction(angle,elevation-signf(elevation)*.36))
            var label:=_project(direction(angle+sign_*.96/scale,elevation))
            if _clear(hook):_line(end,hook,1.)
            if _clear(label):_text(str(absi(mark)),label,15.)
    if has_path and not s.wow and _clear(velocity):
        _ring(velocity,7.5*unit*GLYPH)
        _line(velocity-Vector2(0,7.6)*unit*GLYPH,velocity-Vector2(0,16.5)*unit*GLYPH)
        for sign_ in [-1.,1.]:
            _line(velocity+Vector2(sign_*7.6,0)*unit*GLYPH,velocity+Vector2(sign_*21.,0)*unit*GLYPH)

func _heading()->void:
    var top:=40.*unit
    var mid:=aperture.x*.5
    var heading:=fposmod(float(s.heading),360.)
    var first:=floori(heading/5.)*5
    for mark in range(first-15,first+21,5):
        var x:=mid+float(mark-heading)*7.6*unit
        if absf(x-mid)>103.*unit:continue
        var big:=mark%10==0
        _line(Vector2(x,top+3.*unit),Vector2(x,top+(14. if big else 8.)*unit),1.)
        if big:_text("%02d"%(posmod(mark,360)/10),Vector2(x,top-7.*unit),16.)
    _symbol([Vector2(mid-5.*unit,top+23.*unit),Vector2(mid,top+15.*unit),
        Vector2(mid+5.*unit,top+23.*unit)])

func _draw()->void:
    if s.is_empty() or not active:return
    var attitude:bool=s.get("gyroReady",true)
    var air:bool=s.get("airData",true)
    if attitude:
        _delta_ladder()
        _heading()
    else:_text("ATT",Vector2(210.,43.)*unit,20.)
    for side in [-1.,1.]:
        _symbol([center+Vector2(16.*side,0.)*unit,center+Vector2(7.*side,0.)*unit,
            center+Vector2(4.*side,3.)*unit,center])
    var cas:=maxi(0,roundi(s.cas*1.943844))
    var altitude:=roundi(float(s.altitude)/.3048)
    var left:=68.*unit
    var right:=350.*unit
    _datum_box(left/unit,86.,27.)
    _datum_box(right/unit,86.,37.)
    _text("%03d"%cas if air else "---",Vector2(left,86.*unit),22.)
    _text("%05d"%altitude if air else "-----",Vector2(right,86.*unit),20.)
    _text("M %.2f"%s.mach if air else "ADC",Vector2(left,110.*unit),16.)
    _text("%+.1f G"%s.nz,Vector2(left,205.*unit),16.)
    if air:_text("A %+.1f"%s.alpha,Vector2(left,226.*unit),16.)
    if s.agl<762. and s.agl>=0.:
        _text("R %d"%roundi(s.agl/.3048),Vector2(right,207.*unit),17.)
    if attitude:_text("%.1f NM"%(s.range/1852.),Vector2(right,232.*unit),16.)
    _text(MODES_EN[clampi(int(s.mode)-1,0,6)],Vector2(82,260)*unit,18.)
    if int(s.mode)>1:_tracking()
    if (s.stalls or s.overload or s.lowFuel) and fmod(time,.73)<.54:
        _text("STALL" if s.stalls else "G LIMIT" if s.overload else "FUEL",Vector2(210.,246.)*unit,19.)
