# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
const WORDS=preload("res://components/words.gd")
## Cockpit operations accepted by the simulator, listed once. The control
## panel, the console, the agent and the online room take names and allowed
## values from here. tests/test_operations.py compares every entry point.
## key: [full name, short name, console verb, allowed values]
## Without the last column an operation is a switch, "" marks a single action.
const LIST:={
    "power":["主电源","电源","Set-Power"],
    "start":["启动或关闭发动机","启动","Set-EngineRun"],
    "engine1":["左发开关","左发","Set-LeftEngine"],
    "engine2":["右发开关","右发","Set-RightEngine"],
    "engine3":["第 3 台发动机","3 发","Set-Engine3"],
    "engine4":["第 4 台发动机","4 发","Set-Engine4"],
    "engine5":["第 5 台发动机","5 发","Set-Engine5"],
    "engine6":["第 6 台发动机","6 发","Set-Engine6"],
    "engine7":["第 7 台发动机","7 发","Set-Engine7"],
    "engine8":["第 8 台发动机","8 发","Set-Engine8"],
    "parking":["驻车制动","驻车","Set-ParkingBrake"],
    "canopy":["座舱盖","座舱盖","Set-Canopy"],
    "gear":["起落架","起落架","Set-Gear"],
    "flaps":["襟翼","襟翼","Set-Flaps","0 / 0.5 / 1"],
    "airbrake":["减速板","减速板","Set-Airbrake"],
    "trim":["俯仰配平","俯仰配平","Set-PitchTrim","-1 … 1"],
    "roll_trim":["横滚配平","横滚配平","Set-RollTrim","-1 … 1"],
    "yaw_trim":["方向舵配平","方向舵配平","Set-YawTrim","-1 … 1"],
    "vent":["座舱通风","通风","Set-Ventilation"],
    "silence":["确认当前告警","告警","Confirm-Alarm",""],
    "nav_lights":["航行灯","航行灯","Set-NavLights"],
    "irst":["红外搜索跟踪","红外搜索","Set-IRST"],
    "landing_lights":["着陆灯","着陆灯","Set-LandingLights"],
    "taxi_lights":["滑行灯","滑行灯","Set-TaxiLights"],
    "wipers":["雨刷档位","雨刷","Set-Wipers","0 / 1 / 2"],
    "window_heat":["风挡加温","风挡加温","Set-WindowHeat"],
    "panel_lights":["仪表照明","仪表照明","Set-PanelLights"],
    "lamp_test":["告警灯测试","告警灯测试","Test-Lamps",""],
    "assist":["键鼠飞行辅助","键鼠辅助","Set-Assist"],
    "augmentation":["增稳开关","增稳","Set-Augmentation"],
    "split":["左右油门差","油门差","Set-ThrottleSplit","-1 … 1"],
    "radar":["雷达开关","雷达","Set-Radar"],
    "arm":["总保险","总保险","Set-MasterArm"],
    "lock":["锁定目标","锁定","Set-TrackLock"],
    "mode":["航电主模式","主模式","Set-AvionicsMode","1 … 7"],
    "next_weapon":["切换挂载","挂载","Select-NextStore",""],
    "next_type":["切换武器类型","武器类型","Select-NextWeaponType",""],
    "default_weapon":["恢复默认武器","默认武器","Reset-WeaponSelection",""],
    "next_track":["切换航迹","航迹","Select-NextTrack",""],
    "cursor_x":["水平游标","水平游标","Set-CursorX","-1 … 1"],
    "cursor_y":["垂直游标","垂直游标","Set-CursorY","-1 … 1"],
    "level":["保持平飞","平飞","Set-LevelHold"],
    "extinguish":["发动机灭火","灭火","Invoke-Extinguisher","1 / 2"],
    "center":["倾斜操纵回中","回中","Reset-Cursor",""],
    "flare":["热焰弹","热焰弹","Invoke-Flare",""],
    "chaff":["箔条","箔条","Invoke-Chaff",""],
    "home":["返航","返航","Select-Home",""],
    "waypoint":["下一航点","航点","Select-Waypoint",""],
    "jettison":["抛弃全部外挂","抛挂","Invoke-Jettison",""],
    "jettison_tanks":["仅抛副油箱","抛副油箱","Invoke-TankJettison",""],
    "eject":["请求弹射","弹射","Invoke-Ejection",""]}
## Physical controls whose id differs from the operation they send.
const SENDS:={"store":"next_type","store_station":"next_weapon","track":"next_track","suppress1":"extinguish","suppress2":"extinguish",
    "trim_up":"trim","trim_down":"trim","reset_pitch":"trim","trim_l":"roll_trim","trim_r":"roll_trim","reset_roll":"roll_trim",
    "rudder_l":"yaw_trim","rudder_r":"yaw_trim","reset_yaw":"yaw_trim","vent_on":"vent","vent_off":"vent",
    "radar_off":"radar","unlock":"lock","afcs_off":"level","gear_up":"gear","gear_down":"gear"}

static func short(key:String)->String:
    var id:String=SENDS.get(key,key)
    return LIST[id][1] if LIST.has(id) else key

## Sentence for an operation the aircraft could not carry out.
static func refusal(event:Dictionary)->String:
    var row:Array=LIST.get(str(event.get("operation","")),[])
    var key:="refused_"+str(event.get("cause",""))
    if row.is_empty() or not WORDS.T.has(key):return ""
    return WORDS.text(key,[WORDS.UI.text(row[0])])

static func console()->Dictionary:
    var table:={}
    for key in LIST:
        var row:Array=LIST[key]
        table[key]=[row[2],row[0]]+row.slice(3)
    return table

## Left and right switches on aircraft with more than two engines act on the
## whole side. Engines are stored in left, right pairs.
static func engine_group(key:String,count:int)->Array:
    var side:=0 if key=="engine1" else 1
    if count<4 or count%2==1:return [side] if side<count else []
    return range(side,count,2)

static func engine_index(key:String)->int:
    return key.trim_prefix("engine").to_int()-1 if key.begins_with("engine") else -1
