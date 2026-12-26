# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const C=preload("res://carbon.gd")
var tab:=1
var phase:=.0
var update_in:=0.
var scale_value:=1.
func _process(dt:float)->void:
    if tab!=1:return
    phase+=dt
    update_in-=dt
    if update_in<=0.:
        update_in=1./23.
        queue_redraw()
func _draw()->void:
    var centre:=size*.5
    var edge:=minf(centre.x,centre.y)*.798
    var ink:=Color("456789")
    for k in range(-7,8):
        var x:=k*edge/6.
        draw_line(centre+Vector2(-edge*1.32,x),centre+Vector2(edge*1.32,x),Color("6889af21"))
        draw_line(centre+Vector2(x,-edge*1.08),centre+Vector2(x,edge*1.08),Color("6889af21"))
    if tab==1:
        for k in 4:draw_arc(centre,edge*.25*(1+k),0.,TAU,128,ink,1.,true)
        for i in 72:
            var v:=Vector2.UP.rotated(i*TAU/72.)
            draw_line(centre+v*edge,centre+v*edge*(1.062 if i%6==0 else 1.028),ink,1.3,true)
        var angle:=phase*.37
        for j in 79:
            var strength:=.16*pow(1.-j/80.,3.)
            draw_line(centre,centre+Vector2.RIGHT.rotated(angle-j*.009)*edge,Color(.2,.56,1.,strength),2.9,true)
        draw_line(centre,centre+Vector2.RIGHT.rotated(angle)*edge,Color("4589ff"),2.,true)
        var tip:=centre+Vector2.RIGHT.rotated(angle)*edge
        draw_circle(tip,4.,C.PALE)
        draw_arc(centre,9.,0.,TAU,30,C.INK,1.7,true)
        draw_string(C.font(2),centre+Vector2(12,24),"LOCAL",HORIZONTAL_ALIGNMENT_LEFT,-1,15,C.MUTED)
    else:
        for i in 4:
            var area:=Vector2(edge*2.15,edge*1.21)*(1.-i*.142)
            draw_rect(Rect2(centre-area*.5,area),C.PALE if i==0 else ink,false,1.6,true)
        var px:=Vector2(get_window().size)*scale_value
        draw_string(C.font(2),centre-Vector2(91,-7),"%d × %d"%[px.x,px.y],HORIZONTAL_ALIGNMENT_LEFT,-1,26,C.INK)
