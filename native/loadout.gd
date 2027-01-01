# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The regular station array retains its six/eight-slot contract. Dedicated
## centre and wing tanks are separate. A tank on a normal station replaces
## only that station's store. The physical service owns compatibility/mass.
const KEYS:=["stations","centerTank","wingTanks","externalFuel","gunBelts"]
const TYPES=preload("res://trial_stores.gd")
const C=preload("res://carbon.gd")

static func clear(plan:Dictionary,keep_ammunition:=false)->void:
    for key in KEYS:
        if not keep_ammunition or key!="gunBelts":plan.erase(key)

# One choice per independent feed. A fixed pair or rotating group has
# only one magazine. Neither a preset nor a trial changes gun hardware.
static func belt_fields(parent:Control,data:Dictionary,x:float,y:float,w:float,change:Callable)->float:
    var guns:Array=data.get("guns",[])
    if guns.is_empty():return y
    var width:=w*.48
    var names:Array[String]=[]
    var minimum:=0.
    for kind in TYPES.ROUNDS.size():
        var name_:=TYPES.round_name(kind)
        names.append(name_)
        minimum=maxf(minimum,C.font().get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x)
    var rounds:=0
    var kg:=0.
    for i in guns.size():
        var item:Dictionary=guns[i]
        rounds+=int(item.rounds)
        kg+=float(item.rounds)*float(item.massKg)
        var title:="%02d   %s"%[i+1,item.name]
        var label:=C.label(parent,title,x,y,w-width-8.,26.,15,C.INK,1)
        label.tooltip_text=title
        label.mouse_filter=Control.MOUSE_FILTER_PASS
        var details:="%d × %.0f g   ·   %d rpm"%[item.rounds,item.massKg*1000.,item.rpm]
        var specs:=C.label(parent,details,x,y+26.,w-width-8.,22.,13,C.MUTED,2)
        var choices:=names.duplicate()
        choices[0]=names[0]+" · "+TYPES.round_name(int(item.standardKind))
        var field:=C.field(parent,choices,int(item.belt),x+w-width,y+3.,width,41.,change.bind(i))
        field.name="GunBelt"+str(i)
        # Use the same arrangement for all choices to avoid moving the field on selection.
        var chrome:=field.get_theme_stylebox("normal").get_minimum_size().x+\
            field.get_theme_icon("arrow").get_width()+field.get_theme_constant("h_separation")+4.
        if minimum+chrome>width or C.font(2).get_string_size(details,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x>specs.size.x or \
           C.font(1).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x>label.size.x:
            label.size.x=w
            specs.size.x=w
            field.position=Vector2(x,y+50.)
            field.size.x=w
            y+=47.
        C.fit_choice(field,16,names[0] if field.selected==0 else "")
        y+=57.
    C.divider(parent,x,y,w)
    var count_text:=C.UI.text("机炮余弹")+"  %d"%rounds
    var mass_text:=C.UI.text("弹丸总质量")+"  %.2f kg"%kg
    var inventory:=count_text+"     "+mass_text
    # Keep the number and its unit together, including in the narrower roster.
    var split:=C.font(2).get_string_size(inventory,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x>w
    if split:inventory=count_text+"\n"+mass_text
    var totals:=C.label(parent,inventory,x,y+2.,w,50. if split else 27.,14,C.PALE,2)
    totals.name="BeltInventory"
    y+=3.+totals.size.y
    var note:=C.label(parent,"每组供弹单独选择模拟弹种。弹重、初速和备弹数不变。",x,y+3.,w,49.,14,C.MUTED)
    note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    note.vertical_alignment=VERTICAL_ALIGNMENT_TOP
    return y+6.+maxf(note.size.y,note.get_minimum_size().y)

static func with_belt(plan:Dictionary,data:Dictionary,kind:int,slot:int)->Dictionary:
    var next:=plan.duplicate(true)
    var picks:Array=data.guns.map(func(g):return int(g.belt))
    picks[slot]=kind
    next.gunBelts=picks
    return next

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
    if plan.has("gunBelts") and plan.gunBelts.all(func(v):return v==0):plan.erase("gunBelts")
    if reply.centerTank==0:plan.erase("centerTank")
    if reply.wingTanks==[0,0]:plan.erase("wingTanks")
    if summary(reply).tanks==0:plan.erase("externalFuel")

static func valid_fields(plan:Dictionary)->bool:
    if plan.has("centerTank") and not plan.centerTank is int:return false
    if plan.has("wingTanks") and (not plan.wingTanks is Array or plan.wingTanks.size()!=2):return false
    if plan.has("gunBelts") and (not plan.gunBelts is Array or plan.gunBelts.size()>4):return false
    for key in ["stations","wingTanks","gunBelts"]:
        if not plan.has(key):continue
        if not plan[key] is Array:return false
        for code in plan[key]:
            if not code is int or code<0:return false
            if key=="gunBelts" and code>=TYPES.ROUNDS.size():return false
    for key in ["fuel","externalFuel"]:
        if not plan.has(key):continue
        var value=plan[key]
        if not (value is int or value is float) or not is_finite(value) or value<0. or value>1.:return false
    return true

static func matches(plan:Dictionary,reply:Dictionary)->bool:
    if reply.is_empty() or not valid_fields(plan):return false
    if plan.has("stations") and plan.stations!=reply.stations:return false
    if plan.has("gunBelts"):
        var guns:Array=reply.get("guns",[])
        if plan.gunBelts.size()!=guns.size():return false
        for i in guns.size():
            if guns[i].get("belt",-1)!=plan.gunBelts[i]:return false
    if plan.get("centerTank",0)!=reply.centerTank or plan.get("wingTanks",[0,0])!=reply.wingTanks:return false
    if reply.centerTank not in reply.centerOptions or reply.wingTanks.size()!=2:return false
    for tank in reply.wingTanks:
        if tank not in reply.wingOptions:return false
    if summary(reply).tanks>0 and not is_equal_approx(float(plan.get("externalFuel",1.)),reply.externalFuel):return false
    if plan.get("aircraft","")=="MiG-29A":
        for i in range(0,reply.stations.size(),2):
            if i+1>=reply.stations.size() or reply.stations[i]!=reply.stations[i+1]:return false
    return true
