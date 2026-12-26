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
var embedded:=false
var layer_index:=0
var ground:MeshInstance3D
var cursor:=Vector2.ZERO
var pointing:=false
signal coordinates(text:String)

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
    clip_contents=true
    mouse_exited.connect(_leave)
    resized.connect(refresh)

func _leave()->void:
    pointing=false
    refresh()

func layer(index:int)->void:
    layer_index=clampi(index,0,3)
    chart.set_shader_parameter("mode",layer_index)
    refresh()

func refresh()->void:
    if not packet.is_empty() and size.y>.1 and size.x>.1:sync(packet)

func zoom_at(factor:float,pixel:Vector2)->void:
    var old:=span
    span=clampf(span*factor,1600.,830000.)
    var pivot:=pixel-size*.5
    offset=pivot+(offset-pivot)*(old/span)
    refresh()

func recenter()->void:
    offset=Vector2.ZERO
    pointing=false
    refresh()

func readout(point:Vector2)->String:
    var delta:Vector2=(point-center)*span/maxf(1.,size.y)
    var ll:=geo.geo(Vector3(delta.x,0.,delta.y),false)
    return "N %.5f°    E %.5f°"%[ll[0],ll[1]]

func sync(frame:Dictionary)->void:
    packet=frame
    if packet.state.time-last>1.:
        last=packet.state.time
        track.append(packet.own.position)
        if track.size()>2400:track.pop_front()
    if not visible or size.y<1. or size.x<1.:return
    center=size*.5+offset
    var origin:=Vector2((geo.lon-115.)*.1,(geo.lat-21.)*.125)
    var step:=Vector2(size.x/size.y*span/geo.east_scale*.1,-span/geo.north_scale*.125)
    chart.set_shader_parameter("center",origin-step*offset/size)
    chart.set_shader_parameter("extent",step)
    if is_instance_valid(ground) and layer_index==1:
        chart.set_shader_parameter("sector",Vector2(ground.origin))
        chart.set_shader_parameter("aerial",ground.far_color)
        chart.set_shader_parameter("detail",ground.city)
        chart.set_shader_parameter("has_image",true)
    coordinates.emit(readout(cursor if pointing else size*.5))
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
    if not embedded:
        canvas.draw_rect(Rect2(0,0,size.x,64.),Color("10151bed"))
        _label(Vector2(32,41),"导航地图    /    %s    %03d°    %d m"%[s.id,s.heading,s.altitude],Color.WHITE,21)
        _label(Vector2(size.x-409.,40.),"滚轮缩放    拖动平移    F10 关闭",C.MUTED)
    if pointing:
        for dir in [Vector2.UP,Vector2.LEFT,Vector2.DOWN,Vector2.RIGHT]:
            canvas.draw_line(cursor+dir*5.,cursor+dir*15.,Color.WHITE,1.3,true)
    elif embedded:
        var mid:=size*.5
        canvas.draw_line(mid-Vector2(8.,0.),mid+Vector2(8.,0.),Color("ffffff99"),1.)
        canvas.draw_line(mid-Vector2(0.,8.),mid+Vector2(0.,8.),Color("ffffff99"),1.)
    canvas.draw_line(Vector2(41,size.y-61),Vector2(41+d,size.y-61),C.INK,3.)
    _label(Vector2(41,size.y-28.),"%d km"%km,C.INK)
    if not embedded:_label(Vector2(size.x-355.,size.y-27.),readout(cursor if pointing else size*.5),C.MUTED)

func _gui_input(e:InputEvent)->void:
    if e is InputEventMouseButton and e.pressed:
        if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            zoom_at(.731 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1./.731,e.position)
        if e.double_click:recenter()
    if e is InputEventMouseMotion:
        cursor=e.position
        pointing=true
        if e.button_mask&MOUSE_BUTTON_MASK_LEFT:offset+=e.relative
        refresh()
    if e is InputEventScreenDrag:
        offset+=e.relative
        refresh()
    if e is InputEventMagnifyGesture:zoom_at(1./e.factor,e.position)
