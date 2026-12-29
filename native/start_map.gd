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
var root_config:Dictionary
var fields:={}
var loaded:=false
var rejected:=false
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
    draft=PROFILE.resolve_point(draft,plan.aircraft)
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
    C.label(self,"单击选点    ·    拖动平移    ·    滚轮缩放",l+188.,t+9.,w-288.,42.,16,C.MUTED)
    C.button(self,"",l+w-53.,t+6.,43.,44.,close,"ghost","close")
    C.place(self,chart,l+1.,t+60.,w-side-1.,h-61.)
    var origin:=GEO.new()
    origin.set_origin([draft.latitude,draft.longitude,0.])
    chart.embedded=true
    chart.span=115000.
    chart.open(terrain,airports,origin)
    chart.enable_overlays()
    chart.sync({"state":{},"atlas_only":true,"selected_runway":plan.runway})
    chart.gui_input.connect(point_event)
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
        chart.geo.set_origin([25.07,120.01,0.])
        chart.span=928000.
        chart.recenter()
        marker.queue_redraw(),"secondary","",15)
    C.button(self,"选点居中",x+span*.5+3.,y+106.,span*.5-3.,34.,func():
        chart.geo.set_origin([draft.latitude,draft.longitude,0.])
        chart.span=118000.
        chart.recenter()
        marker.queue_redraw(),"secondary","",15)
    var rows:=[["height","离地高度  /  m",480.,14600.,1.],
        ["heading","起始航向  /  °",0.,360.,.01],["speed","真空速  /  "+SPD.unit(plan.aircraft),ceilf(105.*speed_factor),floorf(405.*speed_factor),1.]]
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
    var bottom:=start+gap*3.+3.
    var pair:=PROFILE.cruise(plan.aircraft)
    var cruise:=C.button(self,"本机巡航   %.0f m  ·  %s"%[pair.x,SPD.format_speed(pair.y,plan.aircraft)],x,bottom,span,36.,
        use_cruise,"secondary","",15)
    cruise.name="Cruise"
    cruise.tooltip_text="同时应用本机巡航海拔和标准大气参考真空速，保留选点与航向。"
    bottom+=45.
    summary=C.label(self,"",x,bottom,span,maxf(58.,t+h-61.-bottom),14,C.MUTED)
    summary.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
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

func point_event(e:InputEvent)->void:
    marker.queue_redraw()
    if e is InputEventMouseMotion and e.button_mask&MOUSE_BUTTON_MASK_LEFT:
        dragging=dragging or press.distance_to(e.position)>4.
    if not e is InputEventMouseButton or e.button_index!=MOUSE_BUTTON_LEFT:return
    if e.pressed:
        press=e.position
        dragging=false
    elif not dragging and chart.get_rect().has_point(e.position+chart.position):
        var loc:=chart.location_at(e.position)
        draft.latitude=loc[0];draft.longitude=loc[1]
        refresh()

func refresh()->void:
    if not loaded:return
    height_label.text="海拔高度  /  m" if draft.get("seaLevel",false) else "离地高度  /  m"
    coord.text="N %.5f    E %.5f"%[draft.latitude,draft.longitude]
    marker.queue_redraw()
    var config:=root_config.duplicate(true)
    config.startPreset="map"
    config.startPoint=draft.duplicate()
    PROFILE.apply(config,config)
    var r:Dictionary=JSON.parse_string(runtime.exchange(JSON.stringify({"op":"departure","config":config})))
    confirm.disabled=not r.get("ok",false)
    if confirm.disabled:
        summary.text="请确保起点与前方航迹均在台湾海峡地图内。"
        return
    var above:float=r.position[2]-r.ground
    var lift:=maxf(0.,(float(r.position[2]) if draft.get("seaLevel",false) else above)-float(draft.height))
    summary.text="海拔 %.0f m    ·    离地 %.0f m\n"%[r.position[2],above]
    if float(r.speed)+.01<float(draft.speed):summary.text+="机型限速 %s。"%SPD.format_speed(r.speed,root_config.aircraft)
    summary.text+="前方地形较高，起点抬升 %.0f m。"%lift if lift>.5 else "已检查起点与前方航迹地形。"

func draw_point()->void:
    if not loaded:return
    var at:=chart._point([draft.latitude,draft.longitude,0.])
    var r:=deg_to_rad(draft.heading)
    var axis:=Vector2(sin(r),-cos(r))
    var edge:=Vector2(-axis.y,axis.x)
    var end:=at+axis*55.
    marker.draw_line(at,end,Color("142331"),6.,true)
    marker.draw_line(at,end,Color("ffce64"),2.4,true)
    marker.draw_colored_polygon(PackedVector2Array([end+axis*6.,end-axis*9.+edge*6.,end-axis*9.-edge*6.]),Color("ffce64"))
    marker.draw_circle(at,10.,Color("172635"))
    marker.draw_circle(at,7.,Color("ffce64"))
    marker.draw_circle(at,3.,Color("122337"))

func _input(event:InputEvent)->void:
    if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
        get_viewport().set_input_as_handled()
        close()
