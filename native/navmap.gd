# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const GEO=preload("res://geo.gd")
const C=preload("res://carbon.gd")
const AIR=preload("res://atmosphere.gd")
const JOBS=preload("res://chart_jobs.gd")
static var satellite:Texture2D
static var relief_maps:Dictionary={}
var relief_root:=""
var relief_pending:=false
var names_pending:=false

static func _read_relief(path:String,extent:Vector2i,result:Array)->void:
    var f:=FileAccess.open(path,FileAccess.READ)
    if f==null or f.get_buffer(4).get_string_from_ascii()!="AR01":return
    var w:=f.get_16()
    var h:=f.get_16()
    if Vector2i(w,h)!=extent:return
    var bytes:=f.get_buffer(f.get_length()-8).decompress(w*h,FileAccess.COMPRESSION_DEFLATE)
    if bytes.size()!=w*h:return
    var im:=Image.create_from_data(w,h,false,Image.FORMAT_R8,bytes)
    im.generate_mipmaps()
    result[0]=im

static func _publish_relief(path:String,result:Array)->void:
    relief_maps[path]=ImageTexture.create_from_image(result[0]) if result[0]!=null else null

func _install_relief()->void:
    if relief_root==source_root:
        relief_pending=false
        return
    if not relief_root.is_empty():
        relief_root=""
        chart.set_shader_parameter("has_relief",false)
    var path:=source_root+"/terrain/chart.relief"
    relief_pending=not relief_maps.has(path)
    if relief_pending:
        if not JOBS.pending(path):
            var extent:=Vector2i(roundi((GEO.east-GEO.atlas_west)*450.),roundi((GEO.north-GEO.south)*450.))
            var result:=[null]
            JOBS.request(path,_read_relief.bind(path,extent,result),_publish_relief.bind(path,result))
        return
    relief_root=source_root
    chart.set_shader_parameter("relief",relief_maps[path])
    chart.set_shader_parameter("has_relief",relief_maps[path]!=null)

static func install_satellite(image:Image)->void:
    if satellite==null or satellite.get_width()!=image.get_width():
        satellite=ImageTexture.create_from_image(image)

const LAYERS:=["地形","卫星影像","夜航","分层设色","实时云图","交通"]
const STROKE=preload("res://shaders/chart_stroke.gdshader")
const SERVICE:=[2,1,0,0,2,1,0,2,1]
const WEIGHT:=[1.,1.38,1.88,1.75,2.4,2.14,1.40,2.65,1.62]
var route_clip:Control
var networks:Array[Control]=[]
var route_key:=[]
var layer_keys:Array=[]
var air:AIR
var weather_view:SubViewport
var weather_shader:ShaderMaterial
var weather_mode:=0
const NETWORK=preload("res://rail_map.gd")
var rail_map:=NETWORK.new()
var road_map:=NETWORK.new()
const OVERLAYS=preload("res://chart_overlays.gd")
var overlay:=OVERLAYS.new()
var public_map:=NETWORK.new()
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

func _paper()->Rect2:
    var top:=74. if embedded else 95.
    var bottom:=89. if layer_index==5 else 75.
    if size.y<350.:
        top=58. if embedded else 83.
        bottom=57.
    return Rect2(38.,top,maxf(10.,size.x-75.),maxf(12.,size.y-top-bottom))

func overview_span()->float:
    var box:=_paper()
    return size.y*maxf((GEO.east-GEO.chart_west)*geo.east_scale/box.size.x,(GEO.chart_north-GEO.chart_south)*geo.north_scale/box.size.y)

func _fit()->void:
    span=overview_span()
    var shift:=Vector2(((GEO.chart_west+GEO.east)*.5-geo.lon)*geo.east_scale,(geo.lat-(GEO.chart_south+GEO.chart_north)*.5)*geo.north_scale)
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
    north.set_origin([GEO.chart_north,GEO.chart_west,0.])
    mid.set_origin([.5*(GEO.chart_north+GEO.chart_south),GEO.chart_west,0.])
    south.set_origin([GEO.chart_south,GEO.chart_west,0.])
    var meridian:=(north.north_scale+4.*mid.north_scale+south.north_scale)*(GEO.chart_north-GEO.chart_south)/6.
    return .001*Vector3(north.east_scale*(GEO.east-GEO.chart_west),meridian,south.east_scale*(GEO.east-GEO.chart_west))

func _border()->void:
    var corners:=Rect2(_point([GEO.chart_north,GEO.chart_west]),_point([GEO.chart_south,GEO.east])-_point([GEO.chart_north,GEO.chart_west]))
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
        var text_:="%s 29°N · %d km"%[tr("北缘"),roundi(lengths.x)] if side==0 else "%s 21°N · %d km"%[tr("南缘"),roundi(lengths.z)]
        var w:=font.get_string_size(text_,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
        var x:=clampf(mid.x-w*.5,3.,maxf(3.,size.x-w-3.))
        var y:=maxf(13.,y1-6.) if side==0 else minf(size.y-4.,y2+16.)
        _label(Vector2(x,y),text_,ink,px)
    var height:="%s · %d km"%[tr("南北跨度"),roundi(lengths.y)]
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
    if not source_root.is_empty():GEO.use_map(source_root)
    chart.set_shader_parameter("longitude_grid",Vector2(GEO.atlas_west,GEO.east-GEO.atlas_west))
    chart.set_shader_parameter("latitude_grid",Vector2(GEO.south,GEO.north-GEO.south))
    var cells:=Vector2(GEO.east-GEO.atlas_west,GEO.north-GEO.south)
    var low:=Vector2(GEO.chart_west-GEO.atlas_west,GEO.chart_south-GEO.south)/cells
    var high:=Vector2(1.,(GEO.chart_north-GEO.south)/cells.y)
    chart.set_shader_parameter("chart_clip",Vector4(low.x,low.y,high.x,high.y))
    chart.set_shader_parameter("atlas",atlas)
    if satellite!=null:
        chart.set_shader_parameter("regional",satellite)
        chart.set_shader_parameter("has_region",true)
    base.material=chart
    # Render routes only within the geographic bounds of the chart.
    route_clip=Control.new()
    add_child(route_clip)
    route_clip.mouse_filter=Control.MOUSE_FILTER_IGNORE
    route_clip.clip_contents=true
    for i in OVERLAYS.THEMATIC.size():
        var pane:=Control.new()
        pane.name="Route_"+OVERLAYS.THEMATIC[i]
        route_clip.add_child(pane)
        # Ordinary bus routes form the background, never obscure rail or BRT.
        if i==6:route_clip.move_child(pane,1)
        pane.mouse_filter=Control.MOUSE_FILTER_IGNORE
        pane.hide()
        pane.draw.connect(_draw_network.bind(i))
        networks.append(pane)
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
    _sync_menu()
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
    var next:Array=[]
    for k in OVERLAYS.SPEC:
        if layer_index!=5 and k in OVERLAYS.THEMATIC:continue
        if packet.get("atlas_only",false) and k in ["aircraft","missiles","tracks"]:continue
        next.append(k)
    if layer_keys!=next:
        layer_keys=next
        popup.clear()
        for k in layer_keys:popup.add_check_item(OVERLAYS.SPEC[k])
    for i in layer_keys.size():popup.set_item_checked(i,OVERLAYS.flags[layer_keys[i]])

func _select_option(index:int)->void:
    if index<0 or index>=layer_keys.size():return
    var k:String=layer_keys[index]
    var changes:={}
    changes[k]=not OVERLAYS.flags[k]
    if dispatcher.is_valid():dispatcher.call("set_chart_layers",changes,"ui")
    else:OVERLAYS.configure(changes)
    _sync_menu()
    refresh()

var name_language:=""
var local_names:=false
func transport_ready()->bool:
    return not relief_pending and not names_pending and not rail_map.pending() and not road_map.pending() and not public_map.pending()

func _process(_delta:float)->void:
    if relief_pending:_install_relief()
    if names_pending and OVERLAYS.prepare(source_root):
        names_pending=false
        canvas.queue_redraw()
    if not transport_ready():
        var changed:=false
        for network in [rail_map,road_map,public_map]:
            if not network.pending():continue
            if not network.initialized:
                if not network.poll():continue
                changed=true
            if network.upload_step():changed=true
        if changed and is_visible_in_tree():
            if layer_index==5:
                route_key.clear()
                _sync_networks()
            canvas.queue_redraw()
    if not is_visible_in_tree() or not is_instance_valid(popup):return
    if name_language!=OVERLAYS.LABELS.locale or local_names!=OVERLAYS.LABELS.local_place_names:
        name_language=OVERLAYS.LABELS.locale
        local_names=OVERLAYS.LABELS.local_place_names
        overlay.recent_offsets.clear()
        refresh()
    if last_revision==OVERLAYS.revision:return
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
    _sync_menu()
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
    var atlas_changed:bool=packet.get("atlas_only",false)!=frame.get("atlas_only",false)
    packet=frame
    if atlas_changed:_sync_menu()
    if not packet.get("atlas_only",false) and packet.state.time-last>1.:
        last=packet.state.time
        track.append(packet.own.position)
        if track.size()>2400:track.pop_front()
    if not visible or size.y<1. or size.x<1.:return
    if overview:_fit()
    center=size*.5+offset
    var origin:=Vector2((geo.lon-GEO.atlas_west)/(GEO.east-GEO.atlas_west),(geo.lat-GEO.south)/(GEO.north-GEO.south))
    var step:=Vector2(size.x/size.y*span/geo.east_scale/(GEO.east-GEO.atlas_west),-span/geo.north_scale/(GEO.north-GEO.south))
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
        if layer_index==5 or OVERLAYS.flags.stations:rail_map.request(source_root)
        if layer_index==5 or OVERLAYS.flags.stations:road_map.request(source_root,"roads-map.rlm")
        if layer_index==5:public_map.request(source_root,"public-map.rlm")
        names_pending=(OVERLAYS.flags.places or OVERLAYS.flags.stations) and not OVERLAYS.prepare(source_root)
    _sync_networks()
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

func _sync_networks()->void:
    if networks.is_empty():return
    var signature:=[layer_index,OVERLAYS.revision,source_root]
    if layer_index==5:signature.append_array([center,size,span,geo.world_x,geo.world_z])
    if route_key==signature:return
    route_key=signature
    route_clip.visible=layer_index==5
    if route_clip.visible:
        var border:=Rect2(_point([GEO.chart_north,GEO.chart_west]),_point([GEO.chart_south,GEO.east])-_point([GEO.chart_north,GEO.chart_west]))
        var clip:=border.intersection(Rect2(Vector2.ZERO,size))
        route_clip.position=clip.position
        route_clip.size=clip.size
    var weight:=clampf(87000./span,.64,1.22)
    var far:=smoothstep(55000.,380000.,span)
    for i in networks.size():
        var pane:Control=networks[i]
        pane.visible=layer_index==5 and OVERLAYS.flags[OVERLAYS.THEMATIC[i]]
        if not pane.visible:continue
        pane.position=-route_clip.position
        pane.size=size
        if pane.material==null:
            var mat:=ShaderMaterial.new()
            mat.shader=STROKE
            pane.material=mat
        var ink:Color=OVERLAYS.COLORS[i]
        if i==6:
            # Dense city bus networks have repeated segments around every
            # stop. Reduce ink, especially when viewing entire counties.
            if OVERLAYS.flags.metro or OVERLAYS.flags.arterials or OVERLAYS.flags.motorways:
                ink.a*=.83-.815*smoothstep(8500.,81000.,span)
        elif i==0:ink.a*=1.-.94*far
        elif i in [1,5,8]:ink.a*=1.-.32*far
        pane.material.set_shader_parameter("ink",ink)
        pane.material.set_shader_parameter("metres_per_pixel",span/size.y)
        pane.material.set_shader_parameter("weight",WEIGHT[i]*weight)
        pane.material.set_shader_parameter("subpixel_coverage",i in [0,6])
        pane.queue_redraw()

func _draw_network(i:int)->void:
    var source:=public_map if i in [0,6,8] else road_map if i in [1,2,7] else rail_map
    source.draw_service(networks[i],geo,center,size.y/span,SERVICE[i])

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
    var avoid:=OVERLAYS.LabelBoxes.new()
    if not packet.get("atlas_only",false):avoid.append(Rect2(center-Vector2(19.,19.),Vector2(38.,38.)))
    var room:=Rect2(9.,55. if embedded else 67.,size.x-18.,maxf(8.,size.y-(114. if embedded else 132.)))
    var chosen:=int(packet.get("selected_runway",-1))
    var atlas_only:=bool(packet.get("atlas_only",false))
    # Reserve the actual screen rectangles first. City names, road numbers,
    # railway stops and runway codes all compete for the same space.
    var upper:=size.y-(29. if atlas_only else 42.)
    if layer_index==5:
        var key_box:=OVERLAYS.key(canvas,0. if embedded else 24.)
        if key_box.has_area():
            avoid.append(key_box.grow(6.))
            upper=key_box.position.y-14.
    var ruler:=Vector2(18.,upper)
    var step:=pow(10.,floorf(log(95./unit)/log(10.)))
    if step*unit<48.:step*=5.
    elif step*unit<83.:step*=2.
    var length:=step*unit
    var caption:=str(roundi(step))+" m" if step<1000. else str(roundi(step/1000.))+" km"
    var scale_bounds:=Rect2(ruler-Vector2(8.,32.),Vector2(maxf(88.,length+16.),42.))
    if not atlas_only or chosen>=0:avoid.append(scale_bounds)
    if not atlas_only:
        var waypoint:=_point(s.waypoint)
        avoid.append(Rect2(waypoint+Vector2(-10.,-28.),Vector2(92.,41.)))
    if overview:_border()
    else:frame_rect=Rect2()
    var paper:=Rect2(_point([GEO.chart_north,GEO.chart_west]),_point([GEO.chart_south,GEO.east])-_point([GEO.chart_north,GEO.chart_west]))
    if not paper.encloses(room):
        var inside:=paper.grow(-2.).intersection(Rect2(Vector2.ZERO,size))
        room=room.intersection(inside)
        # Stops use the same exclusion boxes as the city and airport
        # layout, even when the paper is very narrow or letterboxed.
        avoid.append(Rect2(0.,0.,size.x,inside.position.y))
        avoid.append(Rect2(0.,inside.end.y,size.x,size.y-inside.end.y))
        avoid.append(Rect2(0.,0.,inside.position.x,size.y))
        avoid.append(Rect2(inside.end.x,0.,size.x-inside.end.x,size.y))
    # When cities and the transport network share an overview, keep
    # airport pins but draw codes only after zooming in. A map with
    # place names switched off remains useful as an airport index.
    var dense:bool=paper.size.x<515. or (OVERLAYS.flags.places and span>650000.)
    for i in fields.size():
        if (dense or not OVERLAYS.flags.airports) and i!=chosen:continue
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
    # A second map can finish a different catalogue between sync and draw.
    if OVERLAYS.flags.places or OVERLAYS.flags.stations:
        names_pending=not OVERLAYS.prepare(source_root)
    if names_pending:
        overlay.drawn.clear()
        overlay.visible_labels=0
    elif room.has_area():overlay.paint_names(canvas,geo,center,unit,avoid,room)
    if not names_pending and OVERLAYS.flags.stations:
        var flags:=OVERLAYS.flags
        var rail_mask:=int(flags.rail)+2*int(flags.metro)+4*int(flags.hsr) if layer_index==5 else 7
        var road_mask:=3*int(flags.arterials or flags.motorways)+4*int(flags.brt) if layer_index==5 else 7
        if rail_mask:rail_map.names(canvas,geo,center,unit,rail_mask,avoid)
        if road_mask:road_map.names(canvas,geo,center,unit,road_mask,avoid)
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
        if dense:
            # An airfield symbol wider than the city it serves must not
            # displace the city. Mark once per airport when space permits.
            var pin:=Rect2(t-Vector2(4.,4.),Vector2(8.,8.))
            if seen.has(site.id) or not room.encloses(pin) or avoid.occupied(pin):continue
            seen[site.id]=true
            avoid.append(pin)
            canvas.draw_circle(t,3.4,Color("14232c"))
            canvas.draw_arc(t,2.6,0.,TAU,12,Color("c5dcec"),1.2,true)
            continue
        canvas.draw_line(t,t+arm,Color.WHITE,3.,true)
        if not seen.has(site.id):
            canvas.draw_arc(t,4.6 if span>460000. else 10.,0.,TAU,28,Color("d3e6ed"),1.4,true)
            var fs:=13 if span>180000. else 15
            var bounds:=C.font(2).get_string_size(site.id,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).ceil()+Vector2(6.,3.)
            var spot:=avoid.position(t,bounds,room,13.)
            if spot.has_area():
                avoid.append(spot)
                _label(spot.position+Vector2(3.,1.+C.font(2).get_ascent(fs)),site.id,Color("d5efff"),fs)
        seen[site.id]=true
    if not atlas_only or chosen>=0:
        canvas.draw_rect(scale_bounds.grow(-2.),Color("0b1421ba"))
        canvas.draw_line(ruler,ruler+Vector2(length,0.),Color.WHITE,2.)
        for mark in [0.,length*.5,length]:
            canvas.draw_line(ruler+Vector2(mark,0.),ruler+Vector2(mark,-5.),Color.WHITE,2.)
        _label(ruler+Vector2(0.,-9.),caption,Color.WHITE,14)
    if atlas_only:return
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
        canvas.draw_string(C.font(1),Vector2(32,41),tr("导航地图")+"    /    %s    %03d°    %d m"%[preload("res://designations.gd").short_name(s.id),s.heading,s.altitude],HORIZONTAL_ALIGNMENT_LEFT,-1,21,C.INK)
        canvas.draw_string(C.font(),Vector2(size.x-536.,40.),tr("滚轮缩放    左右键平移    Ctrl+M 关闭") if size.x>1170. else "",HORIZONTAL_ALIGNMENT_RIGHT,508.,15,C.MUTED)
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
