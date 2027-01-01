# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Shared geography panel for landscape components. A pack can supply geography.climate
## and geography.terrain as text or locale dictionaries, independently of flight weather.
const C=preload("res://carbon.gd")
const UI=preload("res://ui_language.gd")
const MAPS=preload("res://map_packages.gd")
const HEIGHT:=94.
const CAPTIONS:={
    "area":"覆盖面积",
    "climate":"气候",
    "terrain":"地形",
    "unknown":"暂无资料",
    "water":"覆盖面积包含水域",
}
# Built-in descriptions also cover older installations without geography metadata.
const PROFILES:={
    "strait":{
        "climate":"亚热带季风为主，夏秋多台风",
        "terrain":"海峡、岛屿、沿海平原与山地",
    },
    "caucasus":{
        "climate":"温带大陆性、湿润亚热带与高山气候",
        "terrain":"黑海、北岸平原与高加索山脉",
    },
}

static func describe(map:Dictionary,key:String)->String:
    var data:Variant=map.get("geography")
    var value:Variant=data.get(key) if data is Dictionary else null
    if value is Dictionary:
        var lang:=UI.language
        if lang=="zh_TW" and not value.has(lang) and value.get("zh_CN") is String:
            return UI.SCRIPT.convert(value.zh_CN,lang)
        value=value.get(lang,value.get("en",value.get("zh_CN")))
    if value is String and not value.strip_edges().is_empty():return value.strip_edges()
    var profile:Dictionary=PROFILES.get(map.get("id",""),{})
    return UI.text(profile.get(key,CAPTIONS.unknown))

# The simulator selects the metric/imperial family through the active aircraft.
# Land area in an imperial map readout uses statute square miles.
static func area(map:Dictionary,aircraft:="",units:=-1)->String:
    var km2:=MAPS.area_km2(map)
    if km2<=0.:return UI.text(CAPTIONS.unknown)
    if preload("res://airspeed_units.gd").use_knots(aircraft,units):
        return grouped(roundi(km2/(1.609344*1.609344)))+" mi²"
    return grouped(roundi(km2))+" km²"

static func grouped(number:int)->String:
    var digits:=str(number)
    var k:=digits.length()-3
    while k>0:
        digits=digits.insert(k,",")
        k-=3
    return digits

static func _label(parent:Control,id:String,caption:String,x:float,y:float,width:float,ink:Color,strong:=false)->Label:
    var weight:=1 if strong else 0
    var px:=17 if strong else 15
    while px>12 and C.font(weight).get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:px-=1
    var item:=C.label(parent,caption,x,y,width,26,px,ink,weight)
    item.name=id
    item.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
    item.mouse_filter=Control.MOUSE_FILTER_PASS
    item.tooltip_text=caption
    item.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    return item

static func panel(parent:Control,map:Dictionary,x:float,y:float,width:float,aircraft:="",units:=-1)->void:
    var pad:=minf(84.,width*.19)
    var values:=[area(map,aircraft,units),describe(map,"climate"),describe(map,"terrain")]
    var extent:=MAPS.extent(map)
    var minimum:=C.font(1).get_string_size(values[0],HORIZONTAL_ALIGNMENT_LEFT,-1,12).x+9.
    var right:=minf(width-pad-minimum,C.font().get_string_size(extent,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+4)
    for i in 3:
        var key:String=["area","climate","terrain"][i]
        var name_:String=["MapArea","MapClimate","MapTerrain"][i]
        var top:=y+6.+27.*i
        _label(parent,name_+"Label",UI.text(CAPTIONS[key]),x,top,pad-6.,C.MUTED)
        var room:=width-pad-(right+6. if i==0 else 0.)
        var item:=_label(parent,name_,values[i],x+pad,top,room,C.PALE if i==0 else C.INK,i==0)
        if i==0:item.tooltip_text=values[i]+"   ·   "+UI.text(CAPTIONS.water)
    var bounds:=_label(parent,"MapExtent",extent,x+width-right,y+6.,right,C.MUTED)
    bounds.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    C.divider(parent,x,y+HEIGHT-4.,width,1.,C.RULE)

static func version(button:Button,value:String,extra:=0.)->void:
    if value.is_empty():return
    var text:="v"+value
    var width:=minf(148.,ceilf(C.font(2).get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x)+4.)
    for key in ["normal","hover","pressed","disabled","hover_pressed"]:
        var box:=button.get_theme_stylebox(key).duplicate() as StyleBox
        box.content_margin_right=width+extra+26.
        button.add_theme_stylebox_override(key,box)
    var stamp:=C.label(button,text,0,0,width,button.size.y,14,C.MUTED,2)
    stamp.name="ComponentVersion"
    stamp.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
    stamp.offset_left=-width-16.-extra
    stamp.offset_right=-16.-extra
    stamp.offset_top=0.
    stamp.offset_bottom=0.
    stamp.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    button.tooltip_text+="\n"+text

# The same controls serve flyable airfields and read-only survey references.
# Callers own camera and selection state, never the other map's runway indices.
static func airport_list(parent:Control,map:Dictionary,places:Array,x:float,y:float,w:float,bottom:float,
        current_id:String,select:Callable,tour:Callable,tip:String)->Dictionary:
    var strips:=0
    for row in places:strips+=int(row.runways)
    var facts:=["%d 个机场"%places.size(),"%d 条跑道"%strips]
    if int(map.get("regions",0))>0:facts.append("%s 个地景分区"%grouped(int(map.regions)))
    var summary:=C.label(parent,"  /  ".join(facts),x,y,w,26.,15,C.MUTED)
    summary.name="MapFacts"
    summary.tooltip_text=tip
    summary.mouse_filter=Control.MOUSE_FILTER_PASS
    y+=36.
    var heading:=C.label(parent,"图内机场",x,y,w,25,16,C.MUTED)
    heading.name="MapPlacesTitle"
    var scroll:=ScrollContainer.new()
    scroll.name="MapPlaces"
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
    C.place(parent,scroll,x,y+29.,w,maxf(24.,bottom-y-89.))
    var list:=VBoxContainer.new()
    list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    list.add_theme_constant_override("separation",2)
    scroll.add_child(list)
    var current:Button
    var rows:={}
    for row in places:
        var active:bool=current_id==row.id
        var text:String=row.title
        var room:=w-(164. if int(row.runways)>1 else 59.)
        var id_text:="   "+str(row.id)
        if C.font().get_string_size(text+id_text,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x>room:
            while text.length()>1 and C.font().get_string_size(text+"…"+id_text,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x>room:
                text=text.left(-1)
            text+="…"
        var b:=C.button(list,text+id_text,0,0,w,43.,select.bind(int(row.runway)),
            "selected" if active else "default","",16)
        b.custom_minimum_size.y=44.
        b.name="Place_"+str(row.id)
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        b.tooltip_text=row.tooltip
        rows[row.id]=b
        if active:current=b
        if int(row.runways)>1:
            var count:=C.label(b,"%d 条跑道"%int(row.runways),0.,0.,110.,43.,14,C.MUTED)
            count.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
            count.offset_left=-126.
            count.offset_right=-14.
            count.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    if current!=null:scroll.ensure_control_visible.call_deferred(current)
    var action:=C.button(parent,"巡游地图",x,bottom-46.,w,46.,tour,"secondary","map",17)
    action.name="MapPartTour"
    action.tooltip_text="从选中的机场进入巡游"
    action.disabled=current==null
    return {"scroll":scroll,"list":list,"rows":rows,"tour":action,"title":heading}
