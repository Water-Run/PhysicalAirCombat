# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Shared geography panel for landscape components. A pack can supply geography.climate
## and geography.terrain as text or locale dictionaries, independently of flight weather.
const C=preload("res://carbon.gd")
const WORDS=preload("res://components/words.gd")
const MAPS=preload("res://map_packages.gd")
const HEIGHT:=94.
const CAPTIONS:={
    "area":["覆盖面积","Area","Superficie","Fläche","面積","면적","Площадь","Superficie"],
    "climate":["气候","Climate","Climat","Klima","気候","기후","Климат","Clima"],
    "terrain":["地形","Terrain","Relief","Gelände","地形","지형","Рельеф","Relieve"],
    "unknown":["暂无资料","No data","Sans données","Keine Daten","データなし","자료 없음","Нет данных","Sin datos"],
    "water":["覆盖面积包含水域","Area includes water","Eaux comprises","Einschließlich Wasserflächen","水域を含む面積","수역 포함 면적","С учётом водоёмов","Incluye agua"],
}
# Built-in descriptions also cover older installations without geography metadata.
const PROFILES:={
    "strait":{
        "climate":["亚热带季风为主，夏秋多台风","Subtropical monsoon, seasonal typhoons","Mousson subtropicale et typhons","Subtropischer Monsun und Taifune","亜熱帯モンスーン、夏秋は台風","아열대 계절풍, 여름과 가을 태풍","Субтропические муссоны и тайфуны","Monzón subtropical y tifones"],
        "terrain":["海峡、岛屿、沿海平原与山地","Strait, islands, coastal plains and mountains","Détroit, îles, plaines côtières et montagnes","Meerenge, Inseln, Küstenebenen, Gebirge","海峡・島々・海岸平野・山地","해협, 섬, 해안 평야와 산지","Пролив, острова, равнины и горы","Estrecho, islas, llanuras costeras y montañas"],
    },
    "caucasus":{
        "climate":["温带大陆性、湿润亚热带与高山气候","Continental, humid subtropical and alpine","Continental, subtropical humide et alpin","Kontinental, feucht-subtropisch und alpin","大陸性・温暖湿潤・高山気候","대륙성, 온난 습윤 및 고산 기후","Континентальный, субтропики и горы","Continental, subtropical húmedo y alpino"],
        "terrain":["黑海、北岸平原与高加索山脉","Black Sea, northern plains and Caucasus","Mer Noire, plaines du nord et Caucase","Schwarzes Meer, Ebenen und Kaukasus","黒海・北岸の平野・コーカサス山脈","흑해, 북부 평야와 캅카스 산맥","Чёрное море, равнины и Кавказ","Mar Negro, llanuras del norte y Cáucaso"],
    },
}

static func describe(map:Dictionary,key:String)->String:
    var data:Variant=map.get("geography")
    var value:Variant=data.get(key) if data is Dictionary else null
    if value is Dictionary:
        var lang:=WORDS.UI.language
        if lang=="zh_TW" and not value.has(lang) and value.get("zh_CN") is String:
            return WORDS.UI.SCRIPT.convert(value.zh_CN,lang)
        value=value.get(lang,value.get("en",value.get("zh_CN")))
    if value is String and not value.strip_edges().is_empty():return value.strip_edges()
    var profile:Dictionary=PROFILES.get(map.get("id",""),{})
    return WORDS.pick(profile.get(key,CAPTIONS.unknown))

static func area(map:Dictionary)->String:
    var km2:=MAPS.area_km2(map)
    if km2<=0.:return WORDS.pick(CAPTIONS.unknown)
    var digits:=str(roundi(km2))
    var k:=digits.length()-3
    while k>0:
        digits=digits.insert(k," ")
        k-=3
    return digits+" km²"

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
        _label(parent,name_+"Label",WORDS.pick(CAPTIONS[key]),x,top,pad-6.,C.MUTED)
        var room:=width-pad-(right+6. if i==0 else 0.)
        var item:=_label(parent,name_,values[i],x+pad,top,room,C.PALE if i==0 else C.INK,i==0)
        if i==0:item.tooltip_text=values[i]+"   ·   "+WORDS.pick(CAPTIONS.water)
    var bounds:=_label(parent,"MapExtent",extent,x+width-right,y+6.,right,C.MUTED)
    bounds.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    C.divider(parent,x,y+HEIGHT-4.,width,1.,C.RULE)
