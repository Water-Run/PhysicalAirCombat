# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## A user-visible alias never replaces a persistent type ID.
enum Scheme { OFF, ORIGIN, NATO, WARSAW, CHINA }
const OPTIONS:=["无","跟随类别","北约","华约","中国"]
const ORIGIN:={"F-20":Scheme.NATO,"F-5A":Scheme.NATO,"F-5E":Scheme.NATO,"F-15C":Scheme.NATO,
    "MiG-29A":Scheme.WARSAW,"J-7G":Scheme.CHINA,"J-10A":Scheme.CHINA}
const NAMES:={
    Scheme.NATO:{"F-20":"Tigershark","MiG-29A":"Fulcrum-A","F-5A":"Freedom Fighter","F-5E":"Tiger II","F-15C":"Eagle",
        "J-7G":"Fishcan","J-10A":"Firebird","R-27R":"AA-10 Alamo","R-27T":"AA-10 Alamo","R-73":"AA-11 Archer","R-60M":"AA-8 Aphid",
        "AIM-9B":"Sidewinder","R-3S":"Atoll","PL-2":"霹雳-2","PL-5E":"霹雳-5E","PL-8":"霹雳-8","AIM-9L":"Sidewinder","AIM-9M":"Sidewinder","AIM-7M":"Sparrow"},
    Scheme.WARSAW:{"MiG-29A":"Изделие 9.12","R-27R":"Р-27Р","R-27T":"Р-27Т","R-73":"Р-73","R-60M":"Р-60М"},
    Scheme.CHINA:{"J-10A":"猛龙","J-7G":"歼-7G","MiG-29A":"米格-29A","F-20":"虎鲨","F-5A":"自由战士","F-5E":"虎 II","F-15C":"鹰","B737-800":"波音 737-800"}
}
const STORES:=["空挂点","机炮","AIM-9L","AIM-9M","R-60M","R-73","AIM-7M","R-27R","训练吊舱","练习弹","AIM-9B","R-3S","PL-2","PL-5E","PL-8","R-27T"]

static func alias(id:String,scheme:int)->String:
    if scheme==Scheme.ORIGIN:
        scheme=ORIGIN.get(id,Scheme.WARSAW if id.begins_with("R-") else Scheme.NATO if id.begins_with("AIM-") else Scheme.OFF)
    return str(NAMES.get(scheme,{}).get(id,""))

static func title(id:String,scheme:int)->String:
    var extra:=alias(id,scheme)
    return id+("   "+extra if not extra.is_empty() else "")
