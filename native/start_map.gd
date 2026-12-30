# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
const SPD=preload("res://airspeed_units.gd")
## Modal editor. All changes remain provisional until the ordinary flight
## plan command accepts the complete location, height, airspeed and course.
const C=preload("res://carbon.gd")
const GEO=preload("res://geo.gd")
const MAP=preload("res://navmap.gd")
const PROFILE=preload("res://start_profile.gd")
signal picked(start:Dictionary)
var chart:=MAP.new()
var marker:=Control.new()
var draft:Dictionary
var runtime:RefCounted
var summary:Label
var coord:Label
var confirm:Button
var press:=Vector2.ZERO
var dragging:=false
var turning:=false
var touch_id:=-1
var blocked:=false
var minimum_input:=0
var raise_button:Button
const ARROW_LENGTH:=62.
const WARNING:=Color("ff5965")
const NORMAL:=Color("ffcf6c")
var root_config:Dictionary
var fields:={}
var loaded:=false
var rejected:=false
var trial:=false
var land_only:=false
var shortcuts:={}
var height_label:Label
var strip_bearing:=0.
var speed_factor:=1.
const CHOICES:=["","cruise","low","medium","high"]
const BEARING:=["自定义","跑道方向","反向","正北","正东","正南","正西"]

func open(plan:Dictionary,airports:Array,terrain:Texture2D,sim:RefCounted)->void:
    name="StartPointMap"
    root_config=plan.duplicate(true)
    runtime=sim
    var strip:Dictionary=airports[plan.runway]
    var preset:=PROFILE.selected(plan)
    var saved:Dictionary=PROFILE.STARTS.get(preset,{})
    if preset=="map":saved=plan.get("startPoint",{})
    draft=saved.duplicate(true) if saved.has("latitude") else {
        "latitude":strip.lat,"longitude":strip.lon,"height":saved.get("height",1660.),
        "speed":saved.get("speed",176.),"heading":strip.heading}
    trial=int(plan.get("sandbox",0))>0
    if trial:
        draft=plan.get("airStart",draft).duplicate()
        draft.height=plan.testHeight
        draft.speed=plan.testSpeed
    else:draft=PROFILE.resolve_point(draft,plan.aircraft)
    strip_bearing=strip.heading
    speed_factor=SPD.factor(plan.aircraft)
    mouse_filter=Control.MOUSE_FILTER_STOP
    C.divider(self,0.,0.,size.x,size.y,Color("04090dbb"))
    var w:=minf(1410.,size.x-52.)
    var h:=minf(896.,size.y-48.)
    var l:=(size.x-w)*.5
    var t:=(size.y-h)*.5
    var side:=clampf(.262*w,264.,337.)
    C.divider(self,l,t,w,h,C.PANEL)
    C.label(self,"地图选点",l+22.,t+7.,175.,45.,23,C.INK,1)
    C.label(self,"左键选点   ·   拖箭头转向   ·   左右键平移   ·   滚轮缩放",l+188.,t+9.,w-288.,42.,16,C.MUTED)
    C.button(self,"",l+w-53.,t+6.,43.,44.,close,"ghost","close")
    C.place(self,chart,l+1.,t+60.,w-side-1.,h-61.)
    var origin:=GEO.new()
    origin.set_origin([draft.latitude,draft.longitude,0.])
    chart.embedded=true
    chart.span=115000.
    chart.open(terrain,airports,origin)
    chart.enable_overlays()
    chart.sync({"state":{},"atlas_only":true,"selected_runway":plan.runway})
    chart.map_gesture=point_event
    C.full(chart,marker)
    marker.mouse_filter=Control.MOUSE_FILTER_IGNORE
    marker.draw.connect(draw_point)
    var x:=l+w-side+18.
    var span:=side-37.
    var y:=t+62.
    var gap:=clampf((h-302.)/4.,54.,86.)
    C.label(self,"地图图层",x,y,span,24.,15,C.MUTED)
    var choose:=C.field(self,["地形","卫星影像","分层设色","交通"],0,x,y+29.,span,38.,
        func(i):chart.layer([0,1,3,5][i]);marker.queue_redraw())
    choose.name="Layer"
    coord=C.label(self,"",x,y+73.,span,26.,16,C.INK,2)
    C.button(self,"全图",x,y+106.,span*.5-3.,34.,func():
        chart.show_all()
        marker.queue_redraw(),"secondary","",15)
    C.button(self,"选点居中",x+span*.5+3.,y+106.,span*.5-3.,34.,func():
        chart.geo.set_origin([draft.latitude,draft.longitude,0.])
        chart.span=118000.
        chart.recenter()
        marker.queue_redraw(),"secondary","",15)
    var rows:=[["height","离地高度  /  m",480.,14600.,1.],
        ["heading","起始航向  /  °",0.,360.,.01],["speed","真空速  /  "+SPD.unit(plan.aircraft),ceilf(105.*speed_factor),floorf(405.*speed_factor),1.]]
    if trial:rows=[rows[1]]
    var start:=y+151.
    gap=clampf((t+h-start-181.)/3.,56.,84.)
    var choices:={"height":["自定离地","本机巡航","低空","中空","高空","自定海拔"],
        "speed":["自定义","本机巡航","低速","中速","高速"],"heading":BEARING}
    var field_width:=roundf(span*.44)
    for i in rows.size():
        var cell:Array=rows[i]
        var k:String=cell[0]
        var title:=C.label(self,cell[1],x,start+i*gap,span,21.,15,C.MUTED)
        if k=="height":height_label=title
        var input:=SpinBox.new()
        input.name=cell[0]
        input.min_value=cell[2];input.max_value=cell[3];input.step=cell[4]
        input.value=float(draft[k])*(speed_factor if k=="speed" else 1.)
        var line_h:=minf(39.,gap-23.)
        C.place(self,input,x,start+i*gap+22.,field_width,line_h)
        fields[k]=input
        input.value_changed.connect(_manual.bind(k))
        if k!="speed":draft[k]=input.value
        var idx:=CHOICES.find(str(draft.get(k+"Preset","")))
        if idx<=0 and k=="height" and draft.get("seaLevel",false):idx=5
        var select:=C.field(self,choices[k],maxi(idx,0),x+field_width+6.,start+i*gap+22.,
            span-field_width-6.,line_h,_preset.bind(k))
        select.name=k+"Preset"
        select.add_theme_font_size_override("font_size",15)
        shortcuts[k]=select
    var bottom:=start+gap*rows.size()+3.
    var pair:=PROFILE.cruise(plan.aircraft)
    var cruise:=C.button(self,"本机巡航   %.0f m  ·  %s"%[pair.x,SPD.format_speed(pair.y,plan.aircraft)],x,bottom,span,36.,
        use_cruise,"secondary","",15)
    cruise.name="Cruise"
    cruise.tooltip_text="同时应用本机巡航海拔和标准大气参考真空速，保留选点与航向。"
    if trial:
        cruise.hide()
        C.label(self,"试验条件保持不变",x,bottom,span,29.,15,C.PALE)
        C.label(self,"离地 %.2f m  ·  %s"%[draft.height,SPD.format_speed(draft.speed,plan.aircraft)],
            x,bottom+30.,span,29.,15,C.MUTED)
        bottom+=30.
    bottom+=45.
    summary=C.label(self,"",x,bottom,span,maxf(58.,t+h-61.-bottom),14,C.MUTED)
    summary.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    summary.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    raise_button=C.button(self,"",x,t+h-103.,span,36.,_use_clearance,"secondary","",15)
    raise_button.name="UseClearance"
    raise_button.hide()
    C.button(self,"取消",l+w-side,t+h-56.,side*.35,56.,close,"secondary","",17)
    confirm=C.button(self,"应用起点",l+w-side*.65,t+h-56.,side*.65,56.,accept,"primary","checkmark",17)
    confirm.name="ApplyPoint"
    loaded=true
    refresh()
    confirm.grab_focus()

func use_cruise()->void:
    _preset(1,"height")
    _preset(1,"speed")

func _manual(value:float,key:String)->void:
    draft[key]=value/speed_factor if key=="speed" else value
    draft.erase(key+"Preset")
    shortcuts[key].select(5 if key=="height" and draft.get("seaLevel",false) else 0)
    refresh()

func _preset(index:int,key:String)->void:
    shortcuts[key].select(index)
    if key=="heading":
        if index>0:draft.heading=[0.,strip_bearing,fposmod(strip_bearing+180.,360.),0.,90.,180.,270.][index]
    else:
        if index>0 and index<CHOICES.size():draft[key+"Preset"]=CHOICES[index]
        else:
            draft.erase(key+"Preset")
            if key=="height":
                if index==5:draft.seaLevel=true
                else:draft.erase("seaLevel")
        draft=PROFILE.resolve_point(draft,root_config.aircraft)
    var field:SpinBox=fields[key]
    field.set_value_no_signal(float(draft[key])*(speed_factor if key=="speed" else 1.))
    field.get_line_edit().text=str(field.value)
    refresh()

func close()->void:
    hide()
    queue_free()

func accept()->void:
    for key in fields:fields[key].apply()
    refresh()
    if confirm.disabled:return
    rejected=false
    picked.emit(draft.duplicate())
    if not rejected:close()

func refuse(reason:String)->void:
    rejected=true
    summary.text=reason
    print("Start selection rejected ",reason)

func _point()->Vector2:
    return chart._point([draft.latitude,draft.longitude,0.])

func _axis()->Vector2:
    var bearing:=deg_to_rad(float(draft.heading))
    return Vector2(sin(bearing),-cos(bearing))

func _over_arrow(point:Vector2)->bool:
    var origin:=_point()
    return point.distance_to(Geometry2D.get_closest_point_to_segment(point,origin,origin+_axis()*ARROW_LENGTH))<=14.

func _turn(point:Vector2)->void:
    var delta:=point-_point()
    if delta.length_squared()<64.:return
    var angle:=fposmod(snappedf(rad_to_deg(atan2(delta.x,-delta.y)),.01),360.)
    if is_equal_approx(angle,float(draft.heading)):return
    fields.heading.set_value_no_signal(angle)
    fields.heading.get_line_edit().text="%.2f"%angle
    _manual(angle,"heading")

func point_event(e:InputEvent)->bool:
    marker.queue_redraw()
    if e is InputEventMouseButton and e.button_index!=MOUSE_BUTTON_LEFT:
        if e.button_index==MOUSE_BUTTON_RIGHT and e.pressed:dragging=true
        return turning
    if e is InputEventMouse and e.button_mask&MOUSE_BUTTON_MASK_RIGHT and not turning:
        # Panning may begin over the handle. Do not reinterpret it as
        # a new point or a course when the buttons are released.
        dragging=true
        return e is InputEventMouseButton
    var down:=e is InputEventMouseButton or e is InputEventScreenTouch
    var motion:=e is InputEventMouseMotion or e is InputEventScreenDrag
    if not down and not motion:return turning and e is InputEventMagnifyGesture
    var finger:int=e.index if e is InputEventScreenTouch or e is InputEventScreenDrag else -1
    if turning and finger!=touch_id:return true
    var point:Vector2=e.position
    if down and e.pressed:
        press=point
        dragging=false
        turning=_over_arrow(point)
        touch_id=finger
        if turning:chart.mouse_default_cursor_shape=Control.CURSOR_DRAG
        return turning or e is InputEventMouseButton
    if motion:
        var held:bool=e is InputEventScreenDrag or (e.button_mask&MOUSE_BUTTON_MASK_LEFT)!=0
        if not held:
            turning=false
            chart.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND if _over_arrow(point) else Control.CURSOR_ARROW
            return false
        dragging=dragging or press.distance_to(point)>4.
        if turning and dragging:_turn(point)
        return turning or (e is InputEventMouseMotion and not dragging)
    if turning:
        if not e.canceled and (dragging or press.distance_to(point)>4.):_turn(point)
        turning=false
        touch_id=-1
        chart.mouse_default_cursor_shape=Control.CURSOR_ARROW
        return true
    if not e.canceled and not dragging and press.distance_to(point)<=4. and Rect2(Vector2.ZERO,chart.size).has_point(point):
        var loc:=chart.location_at(point)
        draft.latitude=loc[0];draft.longitude=loc[1]
        refresh()
    return e is InputEventMouseButton

func _use_clearance()->void:
    if blocked and minimum_input>0 and minimum_input<=fields.height.max_value:
        fields.height.value=minimum_input
        fields.height.get_line_edit().text=str(minimum_input)
        refresh()

func refresh()->void:
    if not loaded:return
    if trial:
        coord.text="N %.5f    E %.5f"%[draft.latitude,draft.longitude]
        marker.queue_redraw()
        var site:=preload("res://trial_environment.gd").check(runtime,draft,root_config.testSea,land_only)
        blocked=not site.error.is_empty()
        confirm.disabled=blocked
        confirm.text="无法应用" if blocked else "应用起点"
        confirm.tooltip_text=site.error
        summary.add_theme_color_override("font_color",C.DANGER if blocked else C.MUTED)
        if blocked:summary.text=site.error+"，请重新选点。"
        else:
            summary.text="%s海拔 %.1f m    ·    航向 %.2f°\n初始海拔 %.1f m"%[
                "水面" if site.water else "地面",site.ground,draft.heading,site.ground+draft.height]
        return
    var msl:bool=draft.get("seaLevel",false)
    height_label.text="海拔高度  /  m" if msl else "离地高度  /  m"
    coord.text="N %.5f    E %.5f"%[draft.latitude,draft.longitude]
    marker.queue_redraw()
    var config:=root_config.duplicate(true)
    config.startPreset="map"
    config.startPoint=draft.duplicate()
    PROFILE.apply(config,config)
    var r:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"departure","config":config,"includeParticipants":true},"",false,true)))
    var reason:=PROFILE.clearance_message(r,draft)
    blocked=not reason.is_empty()
    confirm.disabled=blocked
    confirm.text="无法应用" if blocked else "应用起点"
    confirm.tooltip_text=reason
    summary.add_theme_color_override("font_color",C.DANGER if blocked else C.MUTED)
    raise_button.hide()
    minimum_input=0
    if not r.get("ok",false):
        summary.text=reason
        return
    var above:float=r.position[2]-r.ground
    summary.text="海拔 %.0f m    ·    离地 %.0f m\n"%[r.position[2],above]
    if blocked:
        summary.text+=reason
        minimum_input=ceili((float(r.minimumMSL)-(0. if msl else float(r.ground)))/10.)*10
        if minimum_input<=int(fields.height.max_value):
            raise_button.text="采用建议%s  %d m"%["海拔" if msl else "离地高度",minimum_input]
            raise_button.show()
        return
    if float(r.speed)+.01<float(draft.speed):summary.text+="机型限速 %s。"%SPD.format_speed(r.speed,root_config.aircraft)
    var starts:Array=r.get("participantStarts",[])
    if starts.size()>1:summary.text+="已检查全部 %d 架的起点与航迹。"%starts.size()
    else:summary.text+="前方 %.1f km 起始航迹已检查。"%(float(r.checkedDistance)*.001)

func draw_point()->void:
    if not loaded:return
    var at:=_point()
    var axis:=_axis()
    var edge:=Vector2(-axis.y,axis.x)
    var end:=at+axis*ARROW_LENGTH
    var ink:=WARNING if blocked else NORMAL
    var outline:=Color("152330")
    if turning:marker.draw_arc(at,ARROW_LENGTH,0.,TAU,64,Color(ink,.75),1.5,true)
    marker.draw_line(at,end,outline,7.,true)
    marker.draw_line(at,end,ink,3.,true)
    marker.draw_colored_polygon(PackedVector2Array([end+axis*8.,end-axis*10.+edge*7.,end-axis*10.-edge*7.]),ink)
    marker.draw_circle(at,11.,outline)
    marker.draw_circle(at,7.,ink)
    marker.draw_circle(at,3.,outline)
    var label:="%03d°"%(roundi(draft.heading)%360)
    var pos:=(at+axis*31.+edge*21.-Vector2(22.,13.)).round()
    marker.draw_rect(Rect2(pos,Vector2(49.,25.)),Color("111b27ef"))
    marker.draw_string(C.font(2),pos+Vector2(6.,18.),label,HORIZONTAL_ALIGNMENT_LEFT,-1,15,ink)

func _input(event:InputEvent)->void:
    if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
        get_viewport().set_input_as_handled()
        close()
