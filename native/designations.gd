# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## A user-visible alias never replaces a persistent type ID.
const STRAIT_TITLE:="台湾海峡"
# Display the variant once. Keep stable IDs and aliases as search keys.
const HANDBOOK_NAMES:={
    "F-20":"Northrop F-20 Tigershark",
    "MiG-29A":"Mikoyan MiG-29A Fulcrum-A",
    "F-15C":"McDonnell Douglas F-15C Eagle",
    "J-7G":"Chengdu J-7G",
    "B737-800":"Boeing 737-800",
    "F-5A":"Northrop F-5A Freedom Fighter",
    "J-12":"Nanchang J-12 Revised Prototype",
    "A340-313":"Airbus A340-313"
}
const HANDBOOK_ZH:={
    "F-20":"诺斯罗普 F-20 “虎鲨”",
    "MiG-29A":"米高扬 米格-29A “支点 A”",
    "F-15C":"麦克唐纳-道格拉斯 F-15C “鹰”",
    "J-7G":"成都飞机工业 歼-7G",
    "B737-800":"波音 737-800",
    "F-5A":"诺斯罗普 F-5A “自由战士”",
    "J-12":"南昌飞机制造厂 歼-12 改进原型机",
    "A340-313":"空中客车 A340-313"
}
static func full_name(id:String,fallback:="")->String:
    if localized and locale.begins_with("zh") and id in HANDBOOK_ZH:return HANDBOOK_ZH[id]
    return HANDBOOK_NAMES.get(id,fallback if not fallback.is_empty() else id)

enum Scheme { OFF, ORIGIN, NATO, WARSAW, CHINA }
const OPTIONS:=["无","跟随类别","北约","华约","中国"]
const ORIGIN:={"F-20":Scheme.NATO,"F-5A":Scheme.NATO,"F-5E":Scheme.NATO,"F-15C":Scheme.NATO,
    "PL-2":Scheme.CHINA,"PL-5E":Scheme.CHINA,"PL-8":Scheme.CHINA,"B737-800":Scheme.NATO,
    "MiG-29A":Scheme.WARSAW,"J-7G":Scheme.CHINA,"J-12":Scheme.CHINA,"J-10A":Scheme.CHINA}
const NAMES:={
    Scheme.NATO:{"B737-800":"Boeing 737-800","F-20":"Tigershark","MiG-29A":"Fulcrum-A","F-5A":"Freedom Fighter","F-5E":"Tiger II","F-15C":"Eagle",
        "J-7G":"Fishcan","J-12":"Nanchang J-12","J-10A":"Firebird","R-27R":"AA-10 Alamo","R-27T":"AA-10 Alamo","R-73":"AA-11 Archer","R-60M":"AA-8 Aphid",
        "AIM-9B":"Sidewinder","R-3S":"Atoll","PL-2":"霹雳-2","PL-5E":"霹雳-5E","PL-8":"霹雳-8","AIM-9L":"Sidewinder","AIM-9M":"Sidewinder","AIM-7M":"Sparrow"},
    Scheme.WARSAW:{"MiG-29A":"Изделие 9.12","R-27R":"Р-27Р","R-27T":"Р-27Т","R-73":"Р-73","R-60M":"Р-60М"},
    Scheme.CHINA:{"PL-2":"霹雳-2","PL-5E":"霹雳-5E","PL-8":"霹雳-8","J-10A":"猛龙","J-7G":"歼-7G","J-12":"歼-12","MiG-29A":"米格-29A","F-20":"虎鲨","F-5A":"自由战士","F-5E":"虎 II","F-15C":"鹰","B737-800":"波音 737-800"}
}
const STORES:=["空挂点","机炮","AIM-9L","AIM-9M","R-60M","R-73","AIM-7M","R-27R","训练吊舱","练习弹","AIM-9B","R-3S","PL-2","PL-5E","PL-8","R-27T"]

# The naming scheme selects a reference name. Localization only changes
# its displayed text. Never derive a type key from a translated label.
static var localized:=false
static var locale:="zh_CN"
const ZH:={
    "Boeing 737-800":"波音 737-800","Tigershark":"虎鲨","Fulcrum-A":"支点 A","Freedom Fighter":"自由战士","Tiger II":"虎 II",
    "Eagle":"鹰","Fishcan":"鱼罐","Firebird":"火鸟","Изделие 9.12":"产品 9.12",
    "AA-10 Alamo":"AA-10 阿拉莫","AA-11 Archer":"AA-11 射手","AA-8 Aphid":"AA-8 蚜虫",
    "Sidewinder":"响尾蛇","Atoll":"环礁","Sparrow":"麻雀",
    "Р-27Р":"R-27R","Р-27Т":"R-27T","Р-73":"R-73","Р-60М":"R-60M"
}

static func alias(id:String,scheme:int)->String:
    if scheme==Scheme.ORIGIN:
        scheme=ORIGIN.get(id,Scheme.WARSAW if id.begins_with("R-") else Scheme.NATO if id.begins_with("AIM-") else Scheme.OFF)
    var source:String=NAMES.get(scheme,{}).get(id,"")
    if not localized or source.is_empty():return source
    var name_:String=ZH.get(source,source) if locale.begins_with("zh") else TranslationServer.translate(source)
    return "" if name_==id else name_

static func title(id:String,scheme:int)->String:
    var extra:=alias(id,scheme)
    return id+("   "+extra if not extra.is_empty() else "")
