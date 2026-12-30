# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Availability is the intersection of runtime registration, the installed
## flight profile and real assets. The presence of a cockpit file alone does
## not grant pilot control. Historical F-5E ids remain decodable for old data.
# The restricted airframes keep the same model, physics and replay identity.
# Only the current playable release omits the pilot station packages.
const AI_ONLY_RELEASE:=["H-6N","B-52H","Lightning-F6","Su-15TM","J-8I","Mirage-2000-5","B737-800"]

static func visible(id:String,profile:Dictionary,registered:bool,exterior:bool,flight_model:bool)->bool:
    return not id.is_empty() and id!="F-5E" and registered and exterior and flight_model and not profile.get("engines",[]).is_empty()

static func selectable(profile:Dictionary,visible_:bool,player:bool,cockpit:bool)->bool:
    return visible_ and player and cockpit and profile.get("player",true)

static func scan(records:Array,profiles:Dictionary,data_root:String)->Dictionary:
    var models:=[]
    var pilots:=[]
    var slots:={}
    for row in records:
        var id:=str(row.get("id",""))
        var profile:Dictionary=profiles.get(id,{})
        var exterior:=ResourceLoader.exists("res://generated/"+id+".scn","PackedScene")
        var flight_model:=FileAccess.file_exists(data_root+"/fdm/aircraft/"+id+"/"+id+".xml")
        if not visible(id,profile,true,exterior,flight_model) or id in models:continue
        var cockpit:=ResourceLoader.exists("res://generated/"+id+".pit.scn","PackedScene")
        models.append(id)
        slots[id]=id not in AI_ONLY_RELEASE and selectable(profile,true,row.get("player",false),cockpit)
        if slots[id]:pilots.append(id)
    return {"models":models,"pilots":pilots,"slots":slots}

static func station_order(id:String,stations:Array,count:int)->Array:
    # Pair numbers remain stable in templates. Only the reading order changes.
    var order:=range(0,count-1,2)
    if id=="Mirage-2000-5" and count==6:return [2,4,0]
    if id=="Su-15TM" and count==6:return [4,0,2]
    if id=="F-15C" and count==8:return [0,2,6,4]
    if id=="F-CK-1A" and count==8:return [0,2,4,6]
    if stations.size()>=count:
        order.sort_custom(func(a,b):return absf(stations[a][0])<absf(stations[b][0]))
    return order

static func tandem(id:String,slot:int)->bool:
    return id=="F-CK-1A" and slot in [6,7]

static func role_name(id:String,slot:int)->String:
    if id=="Su-15TM" and slot>=0 and slot<6:
        return ["左翼内侧","右翼内侧","左翼外侧","右翼外侧","机腹左侧","机腹右侧"][slot]
    if id=="Mirage-2000-5" and slot>=0 and slot<6:
        return ["左翼挂架","右翼挂架","机腹左前","机腹右前","机腹左后","机腹右后"][slot]
    if tandem(id,slot):return "中线前位" if slot==6 else "中线后位"
    if id=="F-15C" and slot>=8:return ["左翼箱","右翼箱","机身中线"][clampi(slot-8,0,2)]
    if id!="F-15C" and slot==6:return "机身中线"
    return "挂点 %02d"%(slot+1)
