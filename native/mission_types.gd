# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Stable IDs shared by flight plans, mission presets and recorded flights.
## Their display order and language are independent of the saved value.
const LABELS=preload("res://designations.gd")
const FORMATION:=4
const INTERCEPT:=5
const DUEL:=8
const BVR:=9
const FORMATION_BVR:=10
const ACM:=11
const SINGLES:=[DUEL,BVR,ACM]
const PAIRS:=[INTERCEPT,FORMATION_BVR]
const EXERCISES:=[BVR,FORMATION_BVR,ACM]
const CN:=["自由飞行","冷舱启动","跑道起飞","进近着陆","编队飞行","空中拦截","对地训练","受损返航","双机对抗",
    "超视距 BVR","编队 BVR","近距 ACM"]
const TW:=["自由飛行","冷艙啟動","跑道起飛","進場降落","編隊飛行","空中攔截","對地訓練","受損返航","雙機對抗",
    "超視距 BVR","編隊 BVR","近距 ACM"]
const EN:=["Free flight","Cold start","Runway takeoff","Approach","Formation","Intercept","Range","Damaged return",
    "Duel","BVR 1 vs 1","BVR 2 vs 2","ACM 1 vs 1"]

static func text(cn:String,tw:String,en:String)->String:
    return en if LABELS.locale=="en" else tw if LABELS.locale=="zh_TW" else cn

static func names()->Array:
    return EN if LABELS.locale=="en" else TW if LABELS.locale=="zh_TW" else CN

static func name_for(id:int)->String:
    return names()[id] if id>=0 and id<CN.size() else "—"

static func resolve_name(value:String)->int:
    var query:=value.to_lower().replace(" ","")
    for variants in [CN,TW,EN]:
        for i in variants.size():
            if query==str(variants[i]).to_lower().replace(" ",""):return i
    return {"bvr":BVR,"acm":ACM,"超视距":BVR,"超視距":BVR,"formationbvr":FORMATION_BVR,
        "bvr1v1":BVR,"bvr2v2":FORMATION_BVR,"acm1v1":ACM}.get(query,-1)

static func with_peers(id:int)->bool:
    return id==FORMATION or id in SINGLES or id in PAIRS

static func roles(id:int)->Array:
    if id in PAIRS:return ["wingman","opponent","opposingWingman"]
    if id in SINGLES:return ["opponent"]
    if id==FORMATION:return ["wingman","opponent"]
    return []

static func participants(id:int,fleet:Array,profiles:Dictionary)->Array:
    if id not in EXERCISES:return fleet
    return fleet.filter(func(model):return profiles.get(model,{}).get("role","")!="liner")

static func brief(id:int)->String:
    match id:
        DUEL:return text("双机相向进入空域，初始相距约 5.8 km。可在飞行计划中更换对手。",
            "雙機相向進入空域，初始相距約 5.8 km。可在飛行計畫中更換對手。",
            "Two aircraft start about 5.8 km apart. Choose your opponent in the flight plan.")
        BVR:return text("超视距对抗，1 对 1。起始间隔约 32 km。航迹由机载设备实时生成。",
            "超視距對抗，1 對 1。起始間隔約 32 km。航跡由機載設備即時產生。",
            "Beyond visual range, 1 vs 1. Start about 32 km apart. Tracks come from onboard sensors.")
        FORMATION_BVR:return text("超视距编队对抗，2 对 2。两队长机相距约 32 km，各带一架 AI 僚机。",
            "超視距編隊對抗，2 對 2。兩隊長機相距約 32 km，各帶一架 AI 僚機。",
            "Beyond visual range, 2 vs 2. The leads start about 32 km apart, each with an AI wingman.")
        ACM:return text("近距空战机动，1 对 1。起始间隔约 1.8 km。机型、天气和挂载沿用飞行计划。",
            "近距空戰機動，1 對 1。起始間隔約 1.8 km。機型、天氣和掛載沿用飛行計畫。",
            "Air combat manoeuvring, 1 vs 1. Start about 1.8 km apart with the selected weather and loadout.")
    return ""

static func notice(id:int)->String:
    match id:
        DUEL:return text("双机对抗  ·  1 对 1","雙機對抗  ·  1 對 1","Duel  ·  1 vs 1")
        BVR:return text("超视距 BVR  ·  1 对 1","超視距 BVR  ·  1 對 1","BVR  ·  1 vs 1")
        FORMATION_BVR:return text("编队 BVR  ·  2 对 2","編隊 BVR  ·  2 對 2","BVR  ·  2 vs 2")
        ACM:return text("近距 ACM  ·  1 对 1","近距 ACM  ·  1 對 1","ACM  ·  1 vs 1")
    return ""
