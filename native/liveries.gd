# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Slot zero always uses the paint baked into the aircraft. Append new
## options to the end. Slot numbers travel in saves and recordings.
const TITLES:={
    "B737-800":["福州航空 B-1348","中国南方航空 B-5743","山东航空 B-5350","东方航空云南 B-1791"],
    "MiG-29A":["灰绿迷彩 217","朝鲜空军 555"]
}

# Retain one decoded set when the preview hands its model to the runway
# or tape player. Keep the budget independent of the number of liveries.
static var recent:Resource

static func active(id:String,settings:Dictionary)->int:
    var value:Variant=settings.get("liveries",{}).get(id,0)
    if not (value is int or value is float) or not is_finite(float(value)):return 0
    return int(value) if int(value)>=0 and int(value)<choices(id).size() else 0

static func path(id:String,index:int)->String:
    return "res://generated/%s.livery-%d.res"%[id,index]

static func choices(id:String)->Array[String]:
    var titles:Array=TITLES.get(id,["原机涂装"])
    var available:Array[String]=[titles[0]]
    for k in range(1,titles.size()):
        if not ResourceLoader.exists(path(id,k)):break
        available.append(titles[k])
    return available

static func sheets(id:String,index:int)->Dictionary:
    if index<=0 or index>=TITLES.get(id,[]).size():return {}
    var file:=path(id,index)
    if not ResourceLoader.exists(file):return {}
    var pack:Resource=recent if recent!=null and recent.resource_path==file else load(file)
    if pack==null or pack.get_meta("model","")!=id or int(pack.get_meta("slot",-1))!=index:return {}
    recent=pack
    return pack.get_meta("sheets",{})
