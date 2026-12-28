# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const GEO=preload("res://geo.gd")
const C=preload("res://carbon.gd")
const AIR=preload("res://atmosphere.gd")
static var satellite:Texture2D
static func install_satellite(image:Image)->void:
    if satellite==null or satellite.get_width()!=image.get_width():
        satellite=ImageTexture.create_from_image(image)

const LAYERS:=["地形","卫星影像","夜航","分层设色","实时云图","铁路网","地铁与轻轨","高速铁路",
    "高速公路","快速路与干线","快速公交 BRT"]
var air:AIR
var weather_view:SubViewport
var weather_shader:ShaderMaterial
var weather_mode:=0
var rail_map:=preload("res://rail_map.gd").new()
var road_map:=preload("res://rail_map.gd").new()
var last_cloud:=-999.
var cloud_geometry:=[]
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
    if satellite!=null:
        chart.set_shader_parameter("regional",satellite)
        chart.set_shader_parameter("has_region",true)
    base.material=chart
    canvas=Control.new()
    C.full(self,canvas)
    canvas.draw.connect(_paint)
    canvas.mouse_filter=Control.MOUSE_FILTER_IGNORE
    base.mouse_filter=Control.MOUSE_FILTER_IGNORE
    if not embedded:
        var switcher:=C.field(self,LAYERS,0,0.,0.,236.,43.,layer)
        switcher.set_anchors_preset(Control.PRESET_CENTER_TOP)
        switcher.position=Vector2((size.x-236.)*.5,10.)
        switcher.tooltip_text="切换图层，查看当前模拟时刻的垂直云量"
    mouse_filter=Control.MOUSE_FILTER_STOP
    clip_contents=true
    mouse_exited.connect(_leave)
    resized.connect(refresh)

func _leave()->void:
    pointing=false
    refresh()

func layer(index:int)->void:
    layer_index=clampi(index,0,LAYERS.size()-1)
    chart.set_shader_parameter("mode",layer_index)
    refresh()

func refresh()->void:
    if not packet.is_empty() and size.y>.1 and size.x>.1:sync(packet)

func zoom_at(factor:float,pixel:Vector2)->void:
    var old:=span
    span=clampf(span*factor,1600.,maxf(945000.,1040000.*size.y/maxf(1.,size.x)))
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
    var value:="N %.5f°    E %.5f°"%[ll[0],ll[1]]
    if layer_index==4 and air!=null and not air.parameters.is_empty():
        var local:=air.local_column(float(ll[1]),float(ll[0]))
        if weather_mode==2:value+="    %.1f mm/h"%local.rain
        elif local.cover>.02:value+="    %d – %d m"%[local.base,local.top]
        else:value+="    晴空"
    return value

func sync(frame:Dictionary)->void:
    packet=frame
    if not packet.get("atlas_only",false) and packet.state.time-last>1.:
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
    if layer_index==4:_clouds()
    if layer_index in [5,6,7] and is_instance_valid(ground):rail_map.open(ground.data_root)
    if layer_index in [8,9,10] and is_instance_valid(ground):road_map.open(ground.data_root,"roads-map.rlm")
    coordinates.emit(readout(cursor if pointing else size*.5))
    canvas.queue_redraw()

func weather_layer(index:int)->void:
    weather_mode=clampi(index,0,2)
    chart.set_shader_parameter("weather_mode",weather_mode)
    refresh()

func _clouds()->void:
    if not is_instance_valid(air) or air.parameters.is_empty():return
    if not is_instance_valid(weather_view):
        weather_view=SubViewport.new()
        weather_view.disable_3d=true
        weather_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
        add_child(weather_view)
        var canvas_layer:=ColorRect.new()
        weather_view.add_child(canvas_layer)
        canvas_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        weather_shader=ShaderMaterial.new()
        weather_shader.shader=preload("res://shaders/weather_chart.gdshader")
        canvas_layer.material=weather_shader
        weather_shader.set_shader_parameter("climate",air.weather_map)
        weather_shader.set_shader_parameter("volume",air.volume)
        chart.set_shader_parameter("clouds",weather_view.get_texture())
    var geometry:=[size,span,offset]
    var t:=float(packet.state.get("environmentTime",float(packet.tick)/maxf(30.,float(packet.get("hz",120.)))))
    if geometry==cloud_geometry and absf(t-last_cloud)<.24:return
    last_cloud=t
    cloud_geometry=geometry
    var dims:=Vector2i((size*minf(1.,748./size.x)).round())
    if dims!=weather_view.size:weather_view.size=dims
    var scale:=span/size.y
    weather_shader.set_shader_parameter("span",size*scale)
    weather_shader.set_shader_parameter("translation",-offset*scale)
    weather_shader.set_shader_parameter("weather_uv",air.local_column(geo.lon,geo.lat).uv)
    weather_shader.set_shader_parameter("cloud_floor",air.base_height)
    weather_shader.set_shader_parameter("cloud_top",air.top_height)
    weather_shader.set_shader_parameter("cloud_cover",air.weather_cover)
    weather_shader.set_shader_parameter("coverage_scale",air.cloud_scale)
    weather_shader.set_shader_parameter("wet",air.preset>=3)
    weather_shader.set_shader_parameter("humidity",air.wave)
    weather_shader.set_shader_parameter("clock_s",t)
    weather_view.render_target_update_mode=SubViewport.UPDATE_ONCE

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
    if layer_index in [5,6,7]:rail_map.draw(canvas,geo,center,unit,-1 if layer_index==5 else layer_index-5)
    if layer_index in [8,9,10]:road_map.draw(canvas,geo,center,unit,layer_index-8)
    var seen:={}
    var chosen:=int(packet.get("selected_runway",-1))
    for i in fields.size():
        var site:Dictionary=fields[i]
        var t:=_point([site.lat,site.lon,site.alt])
        var h:=deg_to_rad(site.heading)
        var arm:=Vector2(sin(h),-cos(h))*maxf(6.,site.length*unit)
        if chosen>=0 and site.id==fields[chosen].id:
            var primary:=chosen==i
            var ink:=Color("78dfbf") if primary else Color("c6d4de")
            var thickness:=maxf(5. if primary else 3.,float(site.width)*unit)
            canvas.draw_line(t,t+arm,Color("0d1014"),thickness+3.,true)
            canvas.draw_line(t,t+arm,ink,thickness,true)
            if primary:
                canvas.draw_arc(t,9.,0.,TAU,32,ink,2.,true)
                _label(t+Vector2(15.,19.),str(site.end),ink)
                _label(t+arm+Vector2(-16.,-12.),str(site.opposite),ink)
            continue
        canvas.draw_line(t,t+arm,Color.WHITE,3.,true)
        if not seen.has(site.id):
            canvas.draw_arc(t,10.,0.,TAU,28,Color("d3e6ed"),1.4,true)
            _label(t+Vector2(14,-2),site.id,Color("d5efff"))
        seen[site.id]=true
    if chosen>=0:
        var step:=maxf(.5,pow(2.,ceil(log(86./(1000.*unit))/log(2.))))
        var start:=Vector2(18.,size.y-23.)
        canvas.draw_line(start,start+Vector2(step*1000.*unit,0.),Color.WHITE,2.)
        _label(start+Vector2(0.,-7.),str(step)+" km",Color.WHITE)
    if packet.get("atlas_only",false):return
    var dest:=_point(s.waypoint)
    canvas.draw_dashed_line(center,dest,Color("f1c21b"),2.,8.)
    canvas.draw_rect(Rect2(dest-Vector2(6,6),Vector2(12,12)),Color("f1c21b"),false,2.)
    _label(dest+Vector2(13,-8),"WP %02d"%maxi(0,int(s.wp)+1),Color("f1c21b"))
    if track.size()>1:
        var line:=PackedVector2Array()
        for point in track:line.append(_point(point))
        canvas.draw_polyline(line,C.MEDIA_ACCENT,2.,true)
    for contact in s.tracks:
        var h:=deg_to_rad(contact.bearing)
        var symbol:Vector2=center+Vector2(sin(h),-cos(h))*contact.distance*cos(deg_to_rad(contact.elevation))*unit
        var ink:=C.MEDIA_ACCENT if contact.friendly else Color("ff8389")
        canvas.draw_arc(symbol,8.,0.,TAU,16,ink,2.,true)
        _label(symbol+Vector2(15.,21.),"T%02d"%contact.id,ink)
    var course:=deg_to_rad(s.heading)
    var triangle:=PackedVector2Array()
    for v in [Vector2(0,-16),Vector2(11,13),Vector2(0,8),Vector2(-11,13)]:
        triangle.append(center+v.rotated(course))
    canvas.draw_colored_polygon(triangle,Color.WHITE)
    if not embedded:
        canvas.draw_rect(Rect2(0,0,size.x,64.),C.FLOATING)
        canvas.draw_string(C.font(1),Vector2(32,41),"导航地图    /    %s    %03d°    %d m"%[preload("res://designations.gd").short_name(s.id),s.heading,s.altitude],HORIZONTAL_ALIGNMENT_LEFT,-1,21,C.INK)
        canvas.draw_string(C.font(),Vector2(size.x-409.,40.),"滚轮缩放    拖动平移    Ctrl+M 关闭",HORIZONTAL_ALIGNMENT_LEFT,-1,16,C.MUTED)
    if layer_index==4:
        var line_y:=size.y-56.
        var from_x:=size.x-248.
        for i in 10:
            var color:=Color("405a6e").lerp(Color("effaff"),i/9.)
            canvas.draw_rect(Rect2(from_x+i*20.,line_y,20.,6.),color)
        _label(Vector2(from_x,line_y+26.),"薄         模拟云量         厚",Color.WHITE,14)
    if pointing:
        for dir in [Vector2.UP,Vector2.LEFT,Vector2.DOWN,Vector2.RIGHT]:
            canvas.draw_line(cursor+dir*5.,cursor+dir*15.,Color.WHITE,1.3,true)
    elif embedded:
        var mid:=size*.5
        canvas.draw_line(mid-Vector2(8.,0.),mid+Vector2(8.,0.),Color("ffffff99"),1.)
        canvas.draw_line(mid-Vector2(0.,8.),mid+Vector2(0.,8.),Color("ffffff99"),1.)
    canvas.draw_line(Vector2(41,size.y-61),Vector2(41+d,size.y-61),C.ON_MEDIA,3.)
    _label(Vector2(41,size.y-28.),"%d km"%km,C.ON_MEDIA)
    if not embedded and layer_index!=4:_label(Vector2(size.x-355.,size.y-27.),readout(cursor if pointing else size*.5),C.MEDIA_MUTED)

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
