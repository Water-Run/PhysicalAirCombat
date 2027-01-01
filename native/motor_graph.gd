# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## A cursor over C++ motor samples. No second burn clock or curve fit.
const C=preload("res://carbon.gd")
var rows:Array=[]
var cursor:=0
var transition:=0.
var duration:=0.

func _draw()->void:
    if rows.size()<2:return
    var ink:=[C.TRAJECTORY,C.PALE,C.MUTED]
    var chart:=Rect2(37.,42.,size.x-58.,size.y-68.)
    draw_rect(Rect2(Vector2.ZERO,size),C.BASE)
    var paths:=[PackedVector2Array(),PackedVector2Array(),PackedVector2Array()]
    for j in 5:
        var y:=chart.position.y+.25*j*chart.size.y
        draw_line(Vector2(chart.position.x,y),Vector2(chart.end.x,y),C.RULE)
        if j%2==0:draw_string(C.font(),Vector2(5.,y+4.),str(100-25*j),HORIZONTAL_ALIGNMENT_RIGHT,25,13,C.MUTED)
    for i in 6:
        var x:=chart.position.x+.2*i*chart.size.x
        draw_line(Vector2(x,chart.position.y),Vector2(x,chart.end.y),C.GRID)
        draw_string(C.font(),Vector2(x-17.,size.y-6.),"%.1f"%(.2*i*float(rows.back()[0])),HORIZONTAL_ALIGNMENT_CENTER,34,13,C.MUTED)
    var range_s:=float(rows.back()[0])
    if transition>0. and transition+.001<duration:
        var k:=chart.position.x+chart.size.x*transition/range_s
        draw_rect(Rect2(chart.position,Vector2(k-chart.position.x,chart.size.y)),Color(C.TRAJECTORY,.08))
        draw_dashed_line(Vector2(k,chart.position.y),Vector2(k,chart.end.y),C.MUTED,1.,4.)
    if duration>0. and duration<range_s:
        var k:=chart.position.x+chart.size.x*duration/range_s
        draw_rect(Rect2(Vector2(k,chart.position.y),Vector2(chart.end.x-k,chart.size.y)),Color(C.INK,.08))
    for row in rows:
        var x:=chart.position.x+chart.size.x*float(row[0])/float(rows.back()[0])
        for k in 3:
            paths[k].append(Vector2(x,chart.end.y-chart.size.y*float(row[k+1])))
    for k in [2,1,0]:
        var x:=chart.position.x+float(k)*minf(119.,chart.size.x/3.)
        draw_line(Vector2(x,20.),Vector2(x+13.,20.),ink[k],2.)
        draw_string(C.font(),Vector2(x+19.,25.),C.UI.text(["推力","余量","烟迹"][k]),HORIZONTAL_ALIGNMENT_LEFT,chart.size.x/3.-18.,14,ink[k])
        draw_polyline(paths[k],ink[k],2.,true)
    var line:float=paths[0][cursor].x
    draw_line(Vector2(line,chart.position.y-4.),Vector2(line,chart.end.y+3.),C.INK,1.5)
    for k in 3:draw_circle(paths[k][cursor],3.5,ink[k])
