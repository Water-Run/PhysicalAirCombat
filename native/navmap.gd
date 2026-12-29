# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const GEO=preload("res://geo.gd")
const C=preload("res://carbon.gd")
const AIR=preload("res://atmosphere.gd")
static var satellite:Texture2D
static var relief:Texture2D

func _install_relief()->void:
    if chart.get_shader_parameter("has_relief")==true:return
    if relief==null:
        var f:=FileAccess.open(source_root+"/terrain/chart.relief",FileAccess.READ)
        if f==null or f.get_buffer(4).get_string_from_ascii()!="AR01":return
        var w:=f.get_16()
        var h:=f.get_16()
        if w!=4500 or h!=3600:return
        var bytes:=f.get_buffer(f.get_length()-8).decompress(w*h,FileAccess.COMPRESSION_DEFLATE)
        if bytes.size()!=w*h:return
        var im:=Image.create_from_data(w,h,false,Image.FORMAT_R8,bytes)
        im.generate_mipmaps()
        relief=ImageTexture.create_from_image(im)
    chart.set_shader_parameter("relief",relief)
    chart.set_shader_parameter("has_relief",true)

static func install_satellite(image:Image)->void:
    if satellite==null or satellite.get_width()!=image.get_width():
        satellite=ImageTexture.create_from_image(image)

const LAYERS:=["地形","卫星影像","夜航","分层设色","实时云图","交通","地铁与轻轨","高速铁路",
    "高速公路","快速路与干线","快速公交 BRT"]
var air:AIR
var weather_view:SubViewport
var weather_shader:ShaderMaterial
var weather_mode:=0
var rail_map:=preload("res://rail_map.gd").new()
var road_map:=preload("res://rail_map.gd").new()
const OVERLAYS=preload("res://chart_overlays.gd")
var overlay:=OVERLAYS.new()
var public_map:=preload("res://rail_map.gd").new()
var source_root:=""
var dispatcher:=Callable()
# Embedded tools can take ownership of a drag before normal map panning.
var map_gesture:=Callable()
var popup:PopupMenu
var last_revision:=-1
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

var overview:=false
var frame_rect:=Rect2()
const WEST:=115.
const EAST:=125.
const SOUTH:=21.
const NORTH:=29.

func _paper()->Rect2:
    var top:=74. if embedded else 95.
    var bottom:=89. if layer_index==5 else 75.
    if size.y<350.:
        top=58. if embedded else 83.
        bottom=57.
    return Rect2(38.,top,maxf(10.,size.x-75.),maxf(12.,size.y-top-bottom))

func overview_span()->float:
    var box:=_paper()
    return size.y*maxf((EAST-WEST)*geo.east_scale/box.size.x,(NORTH-SOUTH)*geo.north_scale/box.size.y)

func _fit()->void:
    span=overview_span()
    var shift:=Vector2(((WEST+EAST)*.5-geo.lon)*geo.east_scale,(geo.lat-(SOUTH+NORTH)*.5)*geo.north_scale)
    offset=_paper().get_center()-size*.5-shift*size.y/span

func show_all()->void:
    overview=true
    pointing=false
    _fit()
    refresh()

func _dismiss_layers(event:InputEvent)->bool:
    if not is_instance_valid(popup) or not popup.visible:return false
    if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_RIGHT or not event.pressed:return false
    popup.hide()
    return true

func _popup_input(event:InputEvent)->void:
    if _dismiss_layers(event):popup.set_input_as_handled()

static func edge_lengths()->Vector3:
    # Parallel lengths differ at the two latitudes. Simpson integration
    # of the ellipsoid's meridian radius uses the chart's WGS84 scales.
    var north:=GEO.new()
    var mid:=GEO.new()
    var south:=GEO.new()
    north.set_origin([NORTH,WEST,0.])
    mid.set_origin([.5*(NORTH+SOUTH),WEST,0.])
    south.set_origin([SOUTH,WEST,0.])
    var meridian:=(north.north_scale+4.*mid.north_scale+south.north_scale)*(NORTH-SOUTH)/6.
    return .001*Vector3(north.east_scale*(EAST-WEST),meridian,south.east_scale*(EAST-WEST))

func _border()->void:
    var corners:=Rect2(_point([NORTH,WEST]),_point([SOUTH,EAST])-_point([NORTH,WEST]))
    frame_rect=corners
    var lengths:=edge_lengths()
    var ink:=Color("bad2e6")
    var font:=C.font(2)
    var px:=13 if size.x>520. and size.y>360. else 11
    canvas.draw_rect(corners,Color("a6c8e2aa"),false,1.)
    var y1:=corners.position.y
    var y2:=corners.end.y
    var mid:=corners.get_center()
    for side in 2:
        var text_:="%d km"%roundi(lengths.x if side==0 else lengths.z)
        var w:=font.get_string_size(text_,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
        var x:=clampf(mid.x-w*.5,3.,maxf(3.,size.x-w-3.))
        var y:=maxf(13.,y1-6.) if side==0 else minf(size.y-4.,y2+16.)
        _label(Vector2(x,y),text_,ink,px)
    var height:="%d km"%roundi(lengths.y)
    var run:=font.get_string_size(height,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
    canvas.draw_set_transform(Vector2(corners.position.x-10.,mid.y+run*.5),-PI*.5)
    _label(Vector2.ZERO,height,ink,px)
    canvas.draw_set_transform(Vector2.ZERO)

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
        switcher.tooltip_text="地形、影像、天气与交通底图"
    if not embedded:enable_overlays()
    mouse_filter=Control.MOUSE_FILTER_STOP
    clip_contents=true
    mouse_exited.connect(_leave)
    resized.connect(refresh)

func enable_overlays()->void:
    if is_instance_valid(popup):return
    var b:=C.button(self,"图层",0.,11.,102.,40.,_show_overlays,"secondary","layers",15)
    b.name="LayerOptions"
    b.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    b.position=Vector2(size.x-114.,11.)
    popup=PopupMenu.new()
    add_child(popup)
    popup.hide_on_checkable_item_selection=false
    for key in OVERLAYS.SPEC:
        popup.add_check_item(OVERLAYS.SPEC[key])
    popup.index_pressed.connect(_select_option)
    popup.window_input.connect(_popup_input)
    b.tooltip_text="地名、站名、距离网格与交通方式"
    set_process(true)

func _show_overlays()->void:
    var b:Button=get_node("LayerOptions")
    _sync_menu()
    var anchor:=b.get_screen_position()+Vector2(b.size.x-206.,b.size.y)
    popup.min_size=Vector2i(206,0)
    popup.popup(Rect2i(Vector2i(anchor),Vector2i(206,0)))

func _sync_menu()->void:
    if not is_instance_valid(popup):return
    for i in OVERLAYS.SPEC.size():popup.set_item_checked(i,OVERLAYS.flags[OVERLAYS.SPEC.keys()[i]])

func _select_option(index:int)->void:
    var k:String=OVERLAYS.SPEC.keys()[index]
    var changes:={}
    changes[k]=not OVERLAYS.flags[k]
    if dispatcher.is_valid():dispatcher.call("set_chart_layers",changes,"ui")
    else:OVERLAYS.configure(changes)
    _sync_menu()
    refresh()

func _process(_delta:float)->void:
    if not is_visible_in_tree() or not is_instance_valid(popup) or last_revision==OVERLAYS.revision:return
    last_revision=OVERLAYS.revision
    _sync_menu()
    refresh()

func location_at(pixel:Vector2)->Array:
    var delta:Vector2=(pixel-center)*span/maxf(1.,size.y)
    return [geo.lat-delta.y/geo.north_scale,geo.lon+delta.x/geo.east_scale,0.]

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
    var limit:=overview_span()
    if factor>1. and span*factor>=limit-.1:
        show_all()
        return
    overview=false
    span=clampf(span*factor,1600.,limit)
    var pivot:=pixel-size*.5
    offset=pivot+(offset-pivot)*(old/span)
    refresh()

func recenter()->void:
    overview=false
    offset=Vector2.ZERO
    pointing=false
    refresh()

func readout(point:Vector2)->String:
    var ll:=location_at(point)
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
    if overview:_fit()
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
    if is_instance_valid(ground):source_root=ground.data_root
    if not source_root.is_empty():
        if is_visible_in_tree():_install_relief()
        if layer_index in [5,6,7] or OVERLAYS.flags.stations:rail_map.open(source_root)
        if layer_index in [5,8,9,10] or OVERLAYS.flags.stations:road_map.open(source_root,"roads-map.rlm")
        if layer_index==5:public_map.open(source_root,"public-map.rlm")
        if OVERLAYS.flags.places or OVERLAYS.flags.stations:OVERLAYS.prepare(source_root)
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
    return center+Vector2((ll[1]-geo.lon)*geo.east_scale,(geo.lat-ll[0])*geo.north_scale)*(size.y/span)

func _label(q:Vector2,value:String,color:Color,px:=16)->void:
    canvas.draw_string_outline(C.font(2),q,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,3,Color("0a1016cc"))
    canvas.draw_string(C.font(2),q,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _traffic(unit:float)->void:
    var enabled:=OVERLAYS.flags
    var ink:=OVERLAYS.COLORS
    var weight:=clampf(87000./span,.62,1.4)
    if enabled.roads:
        if span<130000.:public_map.lines(canvas,geo,center,unit,2,Color("788a9b82"),1.1*weight)
        road_map.lines(canvas,geo,center,unit,1,ink[0],1.25*weight)
        road_map.lines(canvas,geo,center,unit,0,ink[0].lightened(.21),1.85*weight)
    if enabled.ferry:public_map.lines(canvas,geo,center,unit,1,ink[4],1.55*weight)
    if enabled.bus:
        if span<94000.:public_map.lines(canvas,geo,center,unit,0,Color("53c4d5bc"),1.35*weight)
        road_map.lines(canvas,geo,center,unit,2,ink[3],2.5*weight)
    if enabled.rail:
        rail_map.lines(canvas,geo,center,unit,0,ink[1],1.6*weight)
        rail_map.lines(canvas,geo,center,unit,2,ink[1].lightened(.29),2.5*weight)
        rail_map.lines(canvas,geo,center,unit,1,ink[2],2.1*weight)
    OVERLAYS.key(canvas)

func _symbol(at:Vector2,friendly:bool,missile:bool,angle:float,caption:String)->void:
    if not Rect2(Vector2.ZERO,size).grow(24.).has_point(at):return
    var color:=Color("70d2f1") if friendly else Color("ff9394")
    var path:=PackedVector2Array()
    # Abstract air symbols at a constant screen size. The NATO-inspired
    # frame is an alternate map presentation, independent of team naming.
    if OVERLAYS.style==1:
        for p in ([Vector2(-10,7),Vector2(-10,-2),Vector2(-7,-7),Vector2(0,-10),Vector2(7,-7),Vector2(10,-2),Vector2(10,7)] if friendly else [Vector2(-10,7),Vector2(-10,-2),Vector2(0,-11),Vector2(10,-2),Vector2(10,7)]):
            path.append(at+p)
        _label(at+Vector2(-4.,5.),"M" if missile else "A",color,12)
    else:
        var shape:=[Vector2(-4,6),Vector2(0,-9),Vector2(4,6),Vector2(0,3),Vector2(-4,6)] if missile else [Vector2(-8,6),Vector2(0,-9),Vector2(8,6)]
        if OVERLAYS.style==2 and not missile:
            shape=[Vector2(0,-12),Vector2(2,-3),Vector2(11,2),Vector2(2,1),Vector2(1,6),Vector2(4,9),Vector2(-4,9),Vector2(-1,6),Vector2(-2,1),Vector2(-11,2),Vector2(-2,-3),Vector2(0,-12)]
        for p in shape:path.append(at+p.rotated(angle))
        if not missile and OVERLAYS.style==0:canvas.draw_arc(at,11.,0.,TAU,24,color,1.25,true)
    canvas.draw_polyline(path,Color("111c26"),4.,true)
    canvas.draw_polyline(path,color,2.,true)
    if not caption.is_empty():_label(at+Vector2(14.,-4.),caption,color,13)

func _contacts(s:Dictionary,unit:float)->void:
    var known:={}
    var teams:={int(packet.slot):int(packet.own.team)}
    for peer in packet.get("peers",[]):
        teams[int(peer.slot)]=int(peer.team)
        if int(peer.slot)==int(packet.slot) or int(peer.get("end",0))==6:continue
        known[int(peer.slot)]=true
        if OVERLAYS.flags.aircraft:
            var v:Array=peer.get("velocity",[0.,0.,0.])
            _symbol(_point(peer.position),peer.team==packet.own.team,false,atan2(v[0],-v[2]),str(peer.id))
    if OVERLAYS.flags.missiles:
        for obj in packet.get("objects",[]):
            if int(obj.get("attached",-1))>=0 or int(obj.type)<2 or int(obj.type) in [8,9,17,18,19,20,21,22,23,24,25,27,28]:continue
            var v:Array=obj.velocity
            _symbol(_point(obj.position),teams.get(int(obj.owner),-1)==int(packet.own.team),true,atan2(v[0],-v[2]),"")
    if OVERLAYS.flags.tracks:
        for contact in s.tracks:
            if known.has(int(contact.id)):continue
            var h:=deg_to_rad(contact.bearing)
            var symbol:Vector2=center+Vector2(sin(h),-cos(h))*contact.distance*cos(deg_to_rad(contact.elevation))*unit
            _symbol(symbol,contact.friendly,false,h,"T%02d"%contact.id)

func _paint()->void:
    if packet.is_empty():return
    var s:Dictionary=packet.state
    var unit:=size.y/span
    var km:=1.
    while km*1000.*unit<85.:km*=2.
    var d:=km*1000.*unit
    var grid_color:=Color("c3def222") if OVERLAYS.flags.grid else Color.TRANSPARENT
    for i in ceili(size.x/d)+1:
        var x:=fposmod(center.x,d)+i*d
        canvas.draw_line(Vector2(x,0),Vector2(x,size.y),grid_color)
    for i in ceili(size.y/d)+1:
        var y:=fposmod(center.y,d)+i*d
        canvas.draw_line(Vector2(0,y),Vector2(size.x,y),grid_color)
    var avoid:Array[Rect2]=[]
    if not packet.get("atlas_only",false):avoid.append(Rect2(center-Vector2(19.,19.),Vector2(38.,38.)))
    var room:=Rect2(9.,55. if embedded else 67.,size.x-18.,maxf(8.,size.y-(114. if embedded else 132.)))
    if layer_index==5:_traffic(unit)
    if layer_index in [6,7,8,9,10]:
        var net=rail_map if layer_index<8 else road_map
        var kind:=layer_index-5 if layer_index<8 else layer_index-8
        net.lines(canvas,geo,center,unit,kind,Color.TRANSPARENT,clampf(unit*54.,1.25,3.))
        net.key(canvas,kind)
    if overview:_border()
    else:frame_rect=Rect2()
    var chosen:=int(packet.get("selected_runway",-1))
    for i in fields.size():
        if not OVERLAYS.flags.airports and i!=chosen:continue
        var site:Dictionary=fields[i]
        var t:=_point([site.lat,site.lon])
        if room.grow(25.).has_point(t):
            var space:=5. if span>460000. else 10.
            avoid.append(Rect2(t-Vector2.ONE*space,Vector2.ONE*space*2.))
            if i==chosen and span<230000.:
                var bearing:=deg_to_rad(float(site.heading))
                var arm:=Vector2(sin(bearing),-cos(bearing))*maxf(6.,float(site.length)*unit)
                avoid.append(Rect2(t+Vector2(11.,1.),Vector2(31.,23.)))
                avoid.append(Rect2(t+arm-Vector2(19.,30.),Vector2(31.,23.)))
    overlay.paint_names(canvas,geo,center,unit,avoid,room)
    if OVERLAYS.flags.stations:
        rail_map.names(canvas,geo,center,unit,-1,avoid)
        road_map.names(canvas,geo,center,unit,-1,avoid)
    var seen:={}
    for i in fields.size():
        if not OVERLAYS.flags.airports and i!=chosen:continue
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
                if span<230000.:
                    _label(t+Vector2(15.,19.),str(site.end),ink)
                    _label(t+arm+Vector2(-16.,-12.),str(site.opposite),ink)
            continue
        canvas.draw_line(t,t+arm,Color.WHITE,3.,true)
        if not seen.has(site.id):
            canvas.draw_arc(t,4.6 if span>460000. else 10.,0.,TAU,28,Color("d3e6ed"),1.4,true)
            var fs:=13 if span>180000. else 15
            var bounds:=C.font(2).get_string_size(site.id,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).ceil()+Vector2(6.,3.)
            var spot:=OVERLAYS.position_label(t,bounds,room,avoid,13.)
            if spot.has_area():
                avoid.append(spot)
                _label(spot.position+Vector2(3.,1.+C.font(2).get_ascent(fs)),site.id,Color("d5efff"),fs)
        seen[site.id]=true
    if chosen>=0:
        var step:=maxf(.5,pow(2.,ceil(log(86./(1000.*unit))/log(2.))))
        var start:=Vector2(18.,size.y-(80. if layer_index==5 else 23.))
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
    _contacts(s,unit)
    var course:=deg_to_rad(s.heading)
    var triangle:=PackedVector2Array()
    for v in [Vector2(0,-16),Vector2(11,13),Vector2(0,8),Vector2(-11,13)]:
        triangle.append(center+v.rotated(course))
    canvas.draw_colored_polygon(triangle,Color.WHITE)
    if not embedded:
        canvas.draw_rect(Rect2(0,0,size.x,64.),C.FLOATING)
        canvas.draw_string(C.font(1),Vector2(32,41),"导航地图    /    %s    %03d°    %d m"%[preload("res://designations.gd").short_name(s.id),s.heading,s.altitude],HORIZONTAL_ALIGNMENT_LEFT,-1,21,C.INK)
        canvas.draw_string(C.font(),Vector2(size.x-406.,40.),"滚轮缩放    左右键平移    Ctrl+M 关闭" if size.x>1170. else "",HORIZONTAL_ALIGNMENT_LEFT,-1,16,C.MUTED)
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
    var scale_y:=size.y-(85. if layer_index==5 else 61.)
    canvas.draw_line(Vector2(41,scale_y),Vector2(41+d,scale_y),C.ON_MEDIA,3.)
    _label(Vector2(41,scale_y+21.),"%d km"%km,C.ON_MEDIA)
    if not embedded and layer_index!=4:_label(Vector2(size.x-355.,size.y-27.),readout(cursor if pointing else size*.5),C.MEDIA_MUTED)

func _gui_input(e:InputEvent)->void:
    if _dismiss_layers(e):
        accept_event()
        return
    if map_gesture.is_valid() and map_gesture.call(e):
        accept_event()
        return
    if e is InputEventMouseButton and e.pressed:
        if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
            zoom_at(.731 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1./.731,e.position)
        elif e.double_click and e.button_index==MOUSE_BUTTON_LEFT and not map_gesture.is_valid():recenter()
    if e is InputEventMouseMotion:
        cursor=e.position
        pointing=true
        if e.button_mask&(MOUSE_BUTTON_MASK_RIGHT|MOUSE_BUTTON_MASK_LEFT):
            overview=false
            offset+=e.relative
        refresh()
    if e is InputEventScreenDrag:
        overview=false
        offset+=e.relative
        refresh()
    if e is InputEventMagnifyGesture:zoom_at(1./e.factor,e.position)
