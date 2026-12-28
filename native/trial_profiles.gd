# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Initial conditions for the existing simulator, not predicted outcomes.
## Estimate airspeed from actual wing loading and the model lift table.
const LABELS:=["自定义","刚刚起飞","离场爬升","低空平飞","进近","高空巡航"]
const KEYS:=["Speed","Pitch","Bank","Sink","Gear","Flaps","Power"]
const G:=9.80665

static func state(profile:Dictionary,phase:int,fuel:float)->Dictionary:
    if phase<=0 or phase>=LABELS.size():return {}
    var liner:bool=profile.role=="liner"
    var mass:=float(profile.mass_empty_equipped_kg)+float(profile.fuel_capacity_kg)*clampf(fuel,.0,1.)
    var wing_load:=mass*G/float(profile.area_m2)
    var cl_max:=.1
    for sample in profile.lift:
        if sample[0]>0. and sample[0]<=profile.critical_aoa_deg+2.:cl_max=maxf(cl_max,sample[1])
    var high_lift:=1.0+float(profile.full_flap_deg)*(.016 if liner else .007)
    var approach:=sqrt(2.*wing_load/(1.225*cl_max*high_lift))*1.305
    var cruise:=float(profile.speed)
    var values:Array
    match phase:
        1:values=[32.,approach*1.13,-approach*(.065 if liner else .118),10. if liner else 12.,true,.48,.96]
        2:values=[1240.,maxf(cruise*.65,approach*1.44),-cruise*(.066 if liner else .136),9.5 if liner else 13.,false,0.,.87]
        3:values=[720.,maxf(cruise*.75,approach*1.36),0.,2.2,false,0.,.54]
        4:values=[235.,approach,approach*sin(deg_to_rad(3.)),3.4 if liner else 6.,true,1.,.39]
        5:values=[clampf(roundf((cruise*42.)/100.)*100.,7700.,11000.),cruise,0.,2.6,false,0.,.68]
    return {"Height":values[0],"Speed":snappedf(values[1],.1),"Sink":snappedf(values[2],.1),
        "Pitch":values[3],"Bank":0.,"Gear":values[4],"Flaps":values[5],"Power":values[6]}

static func apply(draft:Dictionary,profiles:Dictionary,phase:int,peer:bool)->void:
    draft["peerPhase" if peer else "ownPhase"]=phase
    if phase==0:return
    var profile:Dictionary=profiles[draft.testPeer if peer else draft.aircraft]
    var values:=state(profile,phase,draft.testFuel*.01)
    var prefix:="testPeer" if peer else "test"
    for key in KEYS:draft[prefix+key]=values[key]
    # A pair shares one altitude datum. Its vertical offset stays editable.
    if not peer:
        draft.testHeight=values.Height
        draft.testCold=false
