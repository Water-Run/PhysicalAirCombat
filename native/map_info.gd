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

static func area(map:Dictionary)->String:
    var km2:=MAPS.area_km2(map)
    if km2<=0.:return UI.text(CAPTIONS.unknown)
    return grouped(roundi(km2))+" km²"

static func grouped(number:int)->String:
    var digits:=str(number)
    var k:=digits.length()-3
    while k>0:
        digits=digits.insert(k," ")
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

static func panel(parent:Control,map:Dictionary,x:float,y:float,width:float)->void:
    var pad:=84.
    var values:=[area(map),describe(map,"climate"),describe(map,"terrain")]
    var extent:=MAPS.extent(map)
    var right:=minf(width*.51,C.font().get_string_size(extent,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+4)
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
