# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
var chart:Dictionary
var active:=false

func _draw()->void:
    if chart.is_empty():return
    var l:=float(chart.length_m)
    var b:=float(chart.span_m)
    var factor:=minf(size.x/l,size.y/b)
    var nose:=float(chart.nose_m)
    var color:=Color("eff6ff") if active else Color("a8bbcd")
    draw_set_transform(Vector2((size.x-l*factor)*.5-nose*factor,size.y*.5),0.,Vector2.ONE*factor)
    var end:=nose+l
    for s in [-1.,1.]:
        var wing:=PackedVector2Array()
        var rear:=PackedVector2Array()
        for rib in chart.plan.ribs:
            wing.append(Vector2(rib[1],s*rib[0]))
            rear.append(Vector2(rib[2],s*rib[0]))
        rear.reverse()
        wing.append_array(rear)
        draw_colored_polygon(wing,color)
        var w:float=chart.plan.ribs[0][0]*1.03
        var hull:=PackedVector2Array([Vector2(nose,0.),Vector2(nose+.173*l,s*w*.43),Vector2(nose+.323*l,s*w*.66),
            Vector2(nose+.388*l,s*w),Vector2(end-l*.072,s*w*.766),Vector2(end-.04*l,0.)])
        draw_colored_polygon(hull,color)
        var x:=end-l*.045
        if chart.form=="firebird":x=nose+.363*l
        var tail:=PackedVector2Array([Vector2(x-l*.128,w*.61*s),Vector2(x-l*.023,b*.271*s),
            Vector2(x,b*.268*s),Vector2(x+.029*l,w*.53*s)])
        draw_colored_polygon(tail,color)
