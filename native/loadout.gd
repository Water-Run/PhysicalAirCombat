# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The regular station array retains its six/eight-slot contract. Dedicated
## centre and wing tanks are separate. A tank on a normal station replaces
## only that station's store. The physical service owns compatibility/mass.
const KEYS:=["stations","centerTank","wingTanks","externalFuel"]

static func clear(plan:Dictionary)->void:
    for key in KEYS:plan.erase(key)

static func integers(values:Array)->Array:
    return values.map(func(item):return int(item))

# Only for saved templates. The native parser handles six-slot plans
# directly. An eight-slot template may also predate the rail correction.
# Move each misplaced Sparrow to a free ejector on its own side, or
# exchange with an AMRAAM. Preserve the original if there is no valid fit.
static func saved_stations(aircraft:String,stations:Array)->Array:
    if aircraft=="J-8I" and stations.size()==6:
        var updated:=stations.duplicate()
        for i in 4:
            if updated[i]==12:updated[i]=43
        return updated
    if aircraft!="F-15C" or stations.size() not in [6,8]:return stations
    var fit:=stations.duplicate()
    if fit.size()==6:fit.append_array([0,0])
    for side in 2:
        if fit[side]!=6:continue
        var destination:=-1
        for index in [6+side,4+side]:
            if fit[index]==0:
                destination=index
                break
            if destination<0 and fit[index] in [16,37,38]:destination=index
        if destination<0:return stations
        fit[side]=fit[destination]
        fit[destination]=6
    return fit

static func normalize(reply:Dictionary)->Dictionary:
    reply.stations=integers(reply.stations)
    for i in reply.options.size():reply.options[i]=integers(reply.options[i])
    reply.centerOptions=integers(reply.get("centerOptions",[0]))
    reply.centerTank=int(reply.get("centerTank",0))
    reply.wingOptions=integers(reply.get("wingOptions",[0]))
    reply.wingTanks=integers(reply.get("wingTanks",[0,0]))
    reply.externalFuel=float(reply.get("externalFuel",1.))
    return reply

static func capacity(reply:Dictionary,code:int)->float:
    var table:Array=reply.get("capacity",[])
    return float(table[code]) if code>=0 and code<table.size() else 0.

static func contents(reply:Dictionary)->Array:
    var result:Array=reply.stations.duplicate()
    for code in reply.get("wingTanks",[]):
        if code>0:result.append(code)
    if reply.get("centerTank",0)>0:result.append(reply.centerTank)
    return result

static func summary(reply:Dictionary)->Dictionary:
    var cap:=0.
    var tanks:=0
    var dry:=0.
    var empty:Array=reply.get("dryWeights",[])
    for code in contents(reply):
        var kg:=capacity(reply,code)
        if kg<=0.:continue
        cap+=kg
        tanks+=1
        if code<empty.size():dry+=float(empty[code])
    return {"capacity":cap,"fuel":cap*float(reply.get("externalFuel",1.)),"tanks":tanks,"dry":dry,
        "total":float(reply.mass[0])+float(reply.mass[1])}

static func possible(reply:Dictionary)->bool:
    if reply.centerOptions.size()>1 or reply.wingOptions.size()>1:return true
    for choices in reply.options:
        for code in choices:
            if capacity(reply,code)>0.:return true
    return false

static func compact(plan:Dictionary,reply:Dictionary)->void:
    if reply.centerTank==0:plan.erase("centerTank")
    if reply.wingTanks==[0,0]:plan.erase("wingTanks")
    if summary(reply).tanks==0:plan.erase("externalFuel")

static func valid_fields(plan:Dictionary)->bool:
    if plan.has("centerTank") and not plan.centerTank is int:return false
    if plan.has("wingTanks") and (not plan.wingTanks is Array or plan.wingTanks.size()!=2):return false
    for key in ["stations","wingTanks"]:
        if not plan.has(key):continue
        if not plan[key] is Array:return false
        for code in plan[key]:
            if not code is int or code<0:return false
    for key in ["fuel","externalFuel"]:
        if not plan.has(key):continue
        var value=plan[key]
        if not (value is int or value is float) or not is_finite(value) or value<0. or value>1.:return false
    return true

static func matches(plan:Dictionary,reply:Dictionary)->bool:
    if reply.is_empty() or not valid_fields(plan):return false
    if plan.has("stations") and plan.stations!=reply.stations:return false
    if plan.get("centerTank",0)!=reply.centerTank or plan.get("wingTanks",[0,0])!=reply.wingTanks:return false
    if reply.centerTank not in reply.centerOptions or reply.wingTanks.size()!=2:return false
    for tank in reply.wingTanks:
        if tank not in reply.wingOptions:return false
    if summary(reply).tanks>0 and not is_equal_approx(float(plan.get("externalFuel",1.)),reply.externalFuel):return false
    if plan.get("aircraft","")=="MiG-29A":
        for i in range(0,reply.stations.size(),2):
            if i+1>=reply.stations.size() or reply.stations[i]!=reply.stations[i+1]:return false
    return true
