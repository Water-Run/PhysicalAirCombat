# SPDX-License-Identifier: GPL-3.0-or-later
extends Control
## Standalone map component. The host owns only its placement and choice of package.
const ATLAS=preload("res://survey/atlas.gd")
const CHART=preload("res://survey/chart.gd")
const SCENE=preload("res://survey/scene.gd")
const C=preload("res://carbon.gd")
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

func panel(parent:Control,x:float,y:float,width:float,bottom:float)->void:
    if not loaded:return
    var span:=atlas.bounds.size/1000
    var km:=0.
    for v in map.summary.km:km+=float(v)
    var note:="%.0f × %.0f 公里     /     开发预览"%[span.x,span.y]
    C.label(parent,note,x,y+4,width,28,15,C.PALE,1).name="MapExtent"
    var facts:="道路约 %.1f 万公里    /    %d 处地标    /    暂未开放飞行"%[km/10000.,map.sites.size()]
    C.label(parent,facts,x,y+33,width,28,15,C.MUTED).name="MapFacts"
    C.label(parent,"三维地标",x,y+69,width,30,16,C.INK,1)
    scroll=ScrollContainer.new()
    scroll.name="SurveyPlaces"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(parent,scroll,x,y+101,width,maxf(24.,bottom-y-101))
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
        item.tooltip_text="%.5f° N    %.5f° E    ·    轮廓拟合"%[s.lat,s.lon]
        rows.append(item)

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
    _select(index)
    if not orbit.site(atlas,site):_failed()

func show_region(point:Vector2)->void:
    var geo:=atlas.geographic(point)
    _begin("区域地形    /    %.4f° N   %.4f° E"%[geo.y,geo.x])
    if not orbit.region(atlas,point,chart.network):_failed()

func _failed()->void:
    back_to_chart()
    hint.text="地景数据读取失败"
