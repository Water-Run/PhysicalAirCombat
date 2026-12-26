# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const GEO=preload("res://geo.gd")
const C=preload("res://carbon.gd")
const MAP=preload("res://shaders/chart.gdshader")
var center:Vector2
var span:=136000.
var geo:GEO
var chart:=ShaderMaterial.new()
var fields:Array
var packet:Dictionary={}
var base:ColorRect
var canvas:Control
var track:Array=[]
var last:=-2.
var offset:=Vector2.ZERO

func open(atlas:Texture2D,airports:Array,origin:GEO) -> void:
    geo=origin
    fields=airports
    base=ColorRect.new()
    C.full(self,base)
    chart.shader=MAP
    chart.set_shader_parameter("atlas",atlas)
    base.material=chart
    canvas=Control.new()
    C.full(self,canvas)
    canvas.draw.connect(_paint)
    mouse_filter=Control.MOUSE_FILTER_STOP

func sync(frame:Dictionary)->void:
    packet=frame
    if packet.state.time-last>1.:
        last=packet.state.time
        track.append(packet.own.position)
        if track.size()>2400:track.pop_front()
    if not visible:return
    center=size*.5+offset
    var origin:=Vector2((geo.lon-115.)*.1,(geo.lat-21.)*.125)
    var step:=Vector2(size.x/size.y*span/geo.east_scale*.1,-span/geo.north_scale*.125)
    chart.set_shader_parameter("center",origin-step*offset/size)
    chart.set_shader_parameter("extent",step)
    canvas.queue_redraw()

func _point(ll:Array)->Vector2:
    var v:=geo.local(ll,false)
    return center+Vector2(v.x,v.z)*(size.y/span)

func _label(q:Vector2,value:String,color:Color,px:=16)->void:
    canvas.draw_string_outline(C.font(2),q,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,3,Color("0a1016cc"))
    canvas.draw_string(C.font(2),q,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _paint()->void:
    if packet.is_empty():return
    var s:Dictionary=packet.state
    var unit:=size.y/span
    var km:=1.
    while km*1000.*unit<85.:km*=2.
    var d:=km*1000.*unit
    var grid_color:=Color("c3def222")
    for i in ceili(size.x/d)+1:
        var x:=fposmod(center.x,d)+i*d
        canvas.draw_line(Vector2(x,0),Vector2(x,size.y),grid_color)
    for i in ceili(size.y/d)+1:
        var y:=fposmod(center.y,d)+i*d
        canvas.draw_line(Vector2(0,y),Vector2(size.x,y),grid_color)
    var seen:={}
    for site in fields:
        var t:=_point([site.lat,site.lon,site.alt])
        var h:=deg_to_rad(site.heading)
        var arm:=Vector2(sin(h),-cos(h))*maxf(6.,site.length*unit)
        canvas.draw_line(t-arm*.4,t+arm,Color.WHITE,3.,true)
        if not seen.has(site.id):
            canvas.draw_arc(t,10.,0.,TAU,28,Color("d3e6ed"),1.4,true)
            _label(t+Vector2(14,-2),site.id,Color("d5efff"))
        seen[site.id]=true
    var dest:=_point(s.waypoint)
    canvas.draw_dashed_line(center,dest,C.WARN,2.,8.)
    canvas.draw_rect(Rect2(dest-Vector2(6,6),Vector2(12,12)),C.WARN,false,2.)
    _label(dest+Vector2(13,-8),"WP %02d"%maxi(0,int(s.wp)+1),C.WARN)
    if track.size()>1:
        var line:=PackedVector2Array()
        for point in track:line.append(_point(point))
        canvas.draw_polyline(line,C.PALE,2.,true)
    for contact in s.tracks:
        var h:=deg_to_rad(contact.bearing)
        var symbol:Vector2=center+Vector2(sin(h),-cos(h))*contact.distance*cos(deg_to_rad(contact.elevation))*unit
        var ink:=C.PALE if contact.friendly else C.DANGER
        canvas.draw_arc(symbol,8.,0.,TAU,16,ink,2.,true)
        _label(symbol+Vector2(15.,21.),"T%02d"%contact.id,ink)
    var course:=deg_to_rad(s.heading)
    var triangle:=PackedVector2Array()
    for v in [Vector2(0,-16),Vector2(11,13),Vector2(0,8),Vector2(-11,13)]:
        triangle.append(center+v.rotated(course))
    canvas.draw_colored_polygon(triangle,Color.WHITE)
    canvas.draw_rect(Rect2(0,0,size.x,64.),Color("10151bed"))
    _label(Vector2(32,41),"导航地图    /    %s    %03d°    %d m"%[s.id,s.heading,s.altitude],Color.WHITE,21)
    _label(Vector2(size.x-409.,40.),"滚轮缩放    拖动平移    F10 关闭",C.MUTED)
    canvas.draw_line(Vector2(41,size.y-61),Vector2(41+d,size.y-61),C.INK,3.)
    _label(Vector2(41,size.y-28.),"%d km"%km,C.INK)
    _label(Vector2(size.x-285.,size.y-27.),"模拟地景  ·  仅限游戏使用",C.MUTED)

func _gui_input(e:InputEvent)->void:
    if e is InputEventMouseButton and e.pressed:
        if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            var prior:=span
            span=clampf(span*(.731 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.367),9000.,830000.)
            offset*=prior/span
    if e is InputEventMouseMotion and e.button_mask&MOUSE_BUTTON_MASK_LEFT:offset+=e.relative
    if e is InputEventScreenDrag:offset+=e.relative
    if e is InputEventMagnifyGesture:span=clampf(span/e.factor,9000.,830000.)
