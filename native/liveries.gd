# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Slot zero always uses the paint baked into the aircraft. Append new
## options to the end. Slot numbers travel in saves and recordings.
const MAX_SLOTS:=8
const TITLES:={
    "B737-800":["福州航空 B-1348","中国南方航空 B-5743","山东航空 B-5350","东方航空云南 B-1791","波兰专机 · 红白（拟制）","公务专机 · 海蓝金（虚构）"],
    "MiG-29A":["灰绿迷彩 217","朝鲜空军 555","俄罗斯 · 红星 27","乌克兰 · 数码灰 57","中国空军 · 90年代假设采购","美国 · 试评估（假设）","德国 · 29+10"],
    "J-12":["原型机 145","假设服役 · 丛林迷彩","假设服役 · 截击白","空中游击战 · 裸铝（假设）"],
    "F-20":["原型机 82-0062","ROCAF · 假设服役","ROCAF · 假设海峡迷彩"],
    "Mirage-2000-5":["ROCAF · 新竹 2046","ROCAF · 蓝尾纪念（拟制）","法国 · 5F 风格（拟制）"],
    "J-7G":["浅灰 50586","高原沙褐（拟制）","海天蓝灰（拟制）"],
    "F-15C":["蓝灰 AC 124","美国 · 深灰双鹰","美国 · 沙漠假想敌"],
    "F-5A":["银灰 015","希腊 · 爱琴海蓝","挪威 · 北地银"],
    "A340-313":["汉莎 D-AIGO","汉莎 · 经典黄徽","远洋航空（虚构）"],
    "J-10A":["浅灰 50655","试飞 · 橙白（拟制）","演训 · 蓝斑（拟制）"],
    "F-CK-1A":["ROCAF · 1435","ROCAF · 靛蓝纪念（拟制）","ROCAF · 低视度（拟制）"],
    "J-8I":["截击白 72063","试飞 · 红尾（拟制）","防空 · 云灰（拟制）"],
    "H-6N":["作战灰 55334","试飞 · 橙色识别带（拟制）","远海 · 蓝灰（拟制）"],
    "Su-15TM":["原铝色 红16","国土防空 · 灰蓝（拟制）","试飞 · 橙翼（拟制）"],
    "Lightning-F6":["英国 · XR728","英国 · 绿灰迷彩","英国 · 银色红尾"],
    "B-52H":["美国 · LA 0024","美国 · 双灰战略迷彩","美国 · 高空银白"],
    "An-22":["安东诺夫 UR-09307","极地运输（拟制）","远程运输（拟制）"],
    "Trident-1E":["中国民航 256","海岸航空（虚构）","北辰航空（虚构）"],
    "Tu-154":["阿尔罗萨 RA-85684","伏尔加快线（虚构）","极光航空（虚构）"]
}

# Retain one decoded set when the preview hands its model to the runway
# or tape player. Keep the budget independent of the number of liveries.
static var recent:Resource

static func active(id:String,settings:Dictionary)->int:
    var value:Variant=settings.get("liveries",{}).get(id,0)
    if not (value is int or value is float) or not is_finite(float(value)) or value!=int(value):return 0
    return int(value) if int(value)>=0 and int(value)<choices(id).size() else 0

# Store only active non-default AI choices at takeoff. Playback must never
# read the viewer's current preferences, including for older recordings.
static func companions(settings:Dictionary)->Dictionary:
    var paints:Dictionary={}
    for id in settings.get("liveries",{}):
        if not TITLES.has(id) or not preload("res://components/registry.gd").ai_only(id):continue
        var index:=active(id,settings)
        if index>0:paints[id]=index
    return paints

static func selected(plane:Dictionary,config:Dictionary)->int:
    if plane.has("livery"):return int(plane.livery)
    var paints:Variant=config.get("aiLiveries")
    if not paints is Dictionary:return 0
    var index:Variant=paints.get(plane.id,0)
    if not (index is float or index is int) or index<0 or index>=MAX_SLOTS or index!=int(index):return 0
    return int(index)

static func path(id:String,index:int)->String:
    return preload("res://components/registry.gd").livery(id,index)

static func choices(id:String)->Array[String]:
    var titles:Array=TITLES.get(id,["原机涂装"])
    var available:Array[String]=[titles[0]]
    for k in range(1,titles.size()):
        if path(id,k).is_empty():break
        available.append(titles[k])
    return available

static func sheets(id:String,index:int)->Dictionary:
    if index<=0 or index>=TITLES.get(id,[]).size():return {}
    var file:=path(id,index)
    if file.is_empty():return {}
    var pack:Resource=recent if recent!=null and recent.resource_path==file else load(file)
    if pack==null or pack.get_meta("model","")!=id or int(pack.get_meta("slot",-1))!=index:return {}
    recent=pack
    return pack.get_meta("sheets",{})
