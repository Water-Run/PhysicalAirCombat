# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Availability is the intersection of runtime registration, the installed
## flight profile and real assets. The presence of a cockpit file alone does
## not grant pilot control. Historical F-5E ids remain decodable for old data.
# The restricted airframes keep the same model, physics and replay identity.
# Which ones have no pilot seat is stated in components/known, field seat.
const REG=preload("res://components/registry.gd")

# The engine array is in simulation order, which is not necessarily
# left-to-right. Installation points are [aft, starboard, up] in metres.
static func engine_name(model:String,index:int)->String:
    REG.ready()
    var engines:Array=REG.profiles.get(model,{}).get("engines",[])
    var numbered:="发动机 %d"%(index+1)
    if index<0 or index>=engines.size():return numbered
    if engines.size()==1:return "发动机"
    var point:Array=engines[index].get("point",[])
    if point.size()!=3:return numbered
    var x:=float(point[1])
    if is_zero_approx(x):
        if engines.size()==2:
            var other:Array=engines[1-index].get("point",[])
            if other.size()==3 and is_zero_approx(float(other[1])) and not is_equal_approx(float(point[2]),float(other[2])):
                return "上置发动机" if point[2]>other[2] else "下置发动机"
        return "中央发动机"
    if engines.size()<=3:return "左发动机" if x<0. else "右发动机"
    if engines.size()==4:
        var inboard:=true
        for unit in engines:
            var pos:Array=unit.get("point",[])
            if pos.size()==3 and float(pos[1])*x>0. and absf(pos[1])<absf(x):inboard=false
        if engines[index].get("drive","jet")!="jet":
            if inboard:return "左内涡桨发动机" if x<0. else "右内涡桨发动机"
            return "左外涡桨发动机" if x<0. else "右外涡桨发动机"
        if inboard:return "左内发动机" if x<0. else "右内发动机"
        return "左外发动机" if x<0. else "右外发动机"
    # Eight engines are stored in port/starboard pairs, inboard first.
    # Airframe station numbers run from the port tip to starboard.
    var ordinal:=1
    for unit in engines:
        var site:Array=unit.get("point",[])
        if site.size()!=3:return numbered
        if float(site[1])<x:ordinal+=1
    return ("左发动机" if x<0. else "右发动机")+" %d"%ordinal

static func switch_name(model:String,index:int)->String:
    REG.ready()
    var motors:Array=REG.profiles.get(model,{}).get("engines",[])
    if index<0 or index>=motors.size():return ""
    if motors.size()>=4 and index<2:return "左侧发动机" if index==0 else "右侧发动机"
    return engine_name(model,index)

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
        var exterior:=not REG.exterior(id).is_empty()
        var flight_model:=FileAccess.file_exists(data_root+"/fdm/aircraft/"+id+"/"+id+".xml")
        if not visible(id,profile,true,exterior,flight_model) or id in models:continue
        var cockpit:=not REG.cockpit(id).is_empty()
        models.append(id)
        slots[id]=not REG.ai_only(id) and selectable(profile,true,row.get("player",false),cockpit)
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
