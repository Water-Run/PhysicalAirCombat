# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Standalone map component. The host owns only its placement and choice of package.
const ATLAS=preload("res://survey/atlas.gd")
const CHART=preload("res://survey/chart.gd")
const SCENE=preload("res://survey/scene.gd")
const C=preload("res://carbon.gd")
const UI=preload("res://ui_language.gd")
var atlas:=ATLAS.new()
var chart:=CHART.new()
var map:Dictionary
var orbit:SCENE
var hint:Label
var credit:Label
var tools:Control
var caption:Label
var rows:Array[Button]=[]
var scroll:ScrollContainer
var airport_panel:Dictionary
var switch_list:Button
var active_airport:=0
var landmark_mode:=false
var selected:=-1
var loaded:=false

static func mount(host:Control,pack:Dictionary,area:Rect2)->Control:
    var view:=new()
    view.name="SurveyMap"
    C.place(host,view,area.position.x,area.position.y,area.size.x,area.size.y)
    view.open(pack)
    return view

func open(pack:Dictionary)->void:
    map=pack
    clip_contents=true
    loaded=atlas.open(map)
    if not loaded:
        C.label(self,"地景数据不完整",26,14,size.x-52,54,20,C.WARN)
        return
    C.full(self,chart)
    chart.mouse_filter=MOUSE_FILTER_STOP
    chart.open(atlas,map)
    chart.selected.connect(show_site)
    chart.airport_selected.connect(_airport)
    chart.inspect.connect(show_region)
    tools=Control.new()
    C.place(self,tools,18,15,318,42)
    C.button(tools,"全图",0,0,89,40,chart.show_all,"dark","map",16).name="Fit"
    var roads:=C.button(tools,"路网",92,0,78,40,_roads,"selected","",16)
    roads.name="Roads"
    var labels:=C.button(tools,"地名",173,0,78,40,_labels,"selected","",16)
    labels.name="Labels"
    caption=C.label(self,"",144,15,size.x-166,42,18,C.ON_MEDIA,1)
    caption.add_theme_constant_override("outline_size",5)
    caption.add_theme_color_override("font_outline_color",Color("182327"))
    var back:=C.button(self,"返回航图",18,15,115,42,back_to_chart,"dark","",16)
    back.name="BackToChart"
    back.hide()
    var bottom:=Panel.new()
    bottom.mouse_filter=MOUSE_FILTER_IGNORE
    var style:=StyleBoxFlat.new()
    style.bg_color=Color("0c1821eb")
    bottom.add_theme_stylebox_override("panel",style)
    add_child(bottom)
    bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
    bottom.offset_top=-40
    hint=C.label(bottom,"",14,0,1,40,14,C.MEDIA_MUTED)
    credit=C.label(bottom,"© OpenStreetMap contributors  ·  Mapzen",0,0,290,40,13,C.ON_MEDIA)
    credit.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    resized.connect(_layout)
    _layout()
    back_to_chart()

func _layout()->void:
    credit.position.x=size.x-credit.size.x-14
    hint.size.x=maxf(0.,credit.position.x-24.)
    caption.size.x=maxf(0.,size.x-166.)

func panel(parent:Control,x:float,y:float,width:float,bottom:float,aircraft:="",units:=-1)->void:
    if not loaded:return
    const INFO=preload("res://map_info.gd")
    INFO.panel(parent,map,x,y,width,aircraft,units)
    y+=INFO.HEIGHT
    var places:=[]
    for i in map.airports.size():
        var field:Dictionary=map.airports[i]
        places.append({"id":field.id,"runway":i,"title":_name(field),"runways":field.runways.size(),
            "tooltip":field.name+"   ·   "+UI.text("此条目只收录公开资料，飞行计划中没有对应的起降跑道。")})
    var initial:String=places[0].id if not places.is_empty() else ""
    airport_panel=INFO.airport_list(parent,map,places,x,y,width,bottom,initial,_airport,_tour,
        UI.text("此条目只收录公开资料，飞行计划中没有对应的起降跑道。"))
    switch_list=C.button(parent,"三维地标",x+width-118.,y+30.,118.,34.,_toggle_list,"inline","",14)
    switch_list.name="SurveyList"
    switch_list.alignment=HORIZONTAL_ALIGNMENT_RIGHT
    switch_list.visible=not places.is_empty()
    chart.airport=0 if not places.is_empty() else -1
    scroll=ScrollContainer.new()
    scroll.name="SurveyPlaces"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(parent,scroll,x,y+65,width,24.)
    layout_panel(bottom)
    var list:=VBoxContainer.new()
    list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation",2)
    scroll.add_child(list)
    for i in map.sites.size():
        var s:Dictionary=map.sites[i]
        var item:=C.button(list,s.city+"   ·   "+s.name,0,0,width,42,show_site.bind(i),"default","",16)
        item.name="Site_"+str(s.id)
        item.alignment=HORIZONTAL_ALIGNMENT_LEFT
        item.custom_minimum_size.y=42.
        item.tooltip_text="%.5f° N    %.5f° E    ·    "%[s.lat,s.lon]+UI.text("轮廓拟合")
        rows.append(item)
    _list(places.is_empty())

func layout_panel(bottom:float)->void:
    if not is_instance_valid(scroll):return
    scroll.size.y=maxf(24.,bottom-scroll.position.y-60.)
    airport_panel.scroll.size.y=scroll.size.y
    airport_panel.tour.position.y=bottom-46.

func _name(field:Dictionary)->String:
    return UI.text(field.get("zh_CN",field.name)) if UI.language.begins_with("zh") else field.name

func _list(landmarks:bool)->void:
    landmark_mode=landmarks
    scroll.visible=landmarks
    airport_panel.scroll.visible=not landmarks
    airport_panel.title.text="三维地标" if landmarks else UI.text("图内机场")+"  ·  "+UI.text("仅资料")
    switch_list.text="图内机场" if landmarks else "三维地标"
    airport_panel.tour.disabled=false

func _toggle_list()->void:
    _list(not landmark_mode)

func _airport(index:int)->void:
    back_to_chart()
    _list(false)
    active_airport=index
    var field:Dictionary=map.airports[index]
    for id in airport_panel.rows:
        C.skin(airport_panel.rows[id],"selected" if id==field.id else "default")
    airport_panel.scroll.ensure_control_visible(airport_panel.rows[field.id])
    chart.airport=index
    chart.zoom=clampf(chart.extent().size.x*chart.zoom/118000.,1.,85.)
    chart.move_to(Vector2(field.point[0],field.point[1]))

func _tour()->void:
    if landmark_mode:
        show_site(maxi(0,selected))
        return
    var field:Dictionary=map.airports[active_airport]
    var xy:=Vector2(field.point[0],field.point[1])
    _begin(_name(field)+"   /   "+str(field.id)+"    ·    "+UI.text("仅资料"))
    if not orbit.region(atlas,xy,chart.network,map.airports,true):_failed()

func _roads()->void:
    chart.network=not chart.network
    C.skin(tools.get_node("Roads"),"selected" if chart.network else "dark")
    chart.queue_redraw()

func _labels()->void:
    chart.labels=not chart.labels
    C.skin(tools.get_node("Labels"),"selected" if chart.labels else "dark")
    chart.queue_redraw()

func _select(index:int)->void:
    if selected>=0 and selected<rows.size():C.skin(rows[selected],"default")
    selected=index
    if selected>=0 and selected<rows.size():
        C.skin(rows[selected],"selected")
        scroll.ensure_control_visible(rows[selected])

func back_to_chart()->void:
    if is_instance_valid(orbit):
        orbit.hide()
        orbit.queue_free()
        orbit=null
    chart.show()
    tools.show()
    caption.hide()
    get_node("BackToChart").hide()
    hint.text="拖动平移   ·   滚轮缩放   ·   单击地标或双击任意地点看三维"
    _select(-1)

func _begin(title:String)->void:
    back_to_chart()
    chart.hide()
    tools.hide()
    get_node("BackToChart").show()
    caption.text=title
    caption.show()
    hint.text="拖动环视   ·   滚轮缩放"
    orbit=SCENE.new()
    C.full(self,orbit)
    orbit.mouse_filter=MOUSE_FILTER_STOP
    move_child(orbit,0)

func show_site(index:int)->void:
    var site:Dictionary=map.sites[index]
    _begin(site.city+"   /   "+site.name+"    ·    %.5f° N   %.5f° E"%[site.lat,site.lon])
    _list(true)
    _select(index)
    if not orbit.site(atlas,site):_failed()

func show_region(point:Vector2)->void:
    var geo:=atlas.geographic(point)
    _begin(UI.text("区域地形")+"    /    %.4f° N   %.4f° E"%[geo.y,geo.x])
    if not orbit.region(atlas,point,chart.network,map.airports):_failed()

func _failed()->void:
    back_to_chart()
    hint.text="地景数据读取失败"
