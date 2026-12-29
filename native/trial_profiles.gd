# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Initial conditions for the existing simulator, not predicted outcomes.
## Estimate airspeed from actual wing loading and the model lift table.
const LABELS:=["自定义","刚刚起飞","离场爬升","低空平飞","进近","高空巡航","即将接地"]
const KEYS:=["Speed","Pitch","Bank","Sink","Gear","Flaps","Power"]
const G:=9.80665

# Representative simulator cruise points (ISA altitude in metres, Mach).
# Speeds are solved at the shared trial height. These are editable initial
# conditions, not flight manual limits or instructions for operating aircraft.
const CRUISE:={
    "Su-15TM":[10700.,.86],
    "An-22":[7000.,.515],
    "Mirage-2000-5":[10668.,.84],"Lightning-F6":[10668.,.84],"B-52H":[9754.,.77],"H-6N":[9144.,.74],"B737-800":[10668.,.785],"A340-313":[11278.,.82],"Trident-1E":[9754.,.85],"Tu-154":[10668.,.83],
    "F-20":[9754.,.79],"MiG-29A":[10000.,.8],"F-15C":[10973.,.85],"F-5A":[9144.,.73],
    "J-7G":[10000.,.78],"J-10A":[11000.,.82],"J-8I":[11000.,.84],"J-12":[8000.,.62],"F-CK-1A":[9754.,.8]}

static func incidence(profile:Dictionary,cl:float)->float:
    var last:Array=profile.lift[0]
    for row:Array in profile.lift:
        if row[0]<-12.:continue
        if last[0]<-12.:last=row
        if row[0]>profile.critical_aoa_deg+2.:break
        if row[1]>last[1] and cl<=row[1]:
            return lerpf(last[0],row[0],clampf(inverse_lerp(last[1],row[1],cl),0.,1.))
        last=row
    return float(profile.critical_aoa_deg)

static func state(profile:Dictionary,phase:int,fuel:float,id:="",shared_height:=-1.)->Dictionary:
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
    var point:Array=CRUISE.get(id,[10000.,cruise/299.46])
    var altitude:=float(point[0]) if shared_height<0. else shared_height
    var temperature:=maxf(216.65,288.15-.0065*altitude)
    var rho:=1.225*pow(temperature/288.15,4.25588)*exp(-maxf(0.,altitude-11000.)/6341.6)
    var tas:=float(point[1])*sqrt(1.4*287.05*temperature)
    var values:Array
    match phase:
        1:values=[32.,approach*1.13,-approach*(.065 if liner else .118),10. if liner else 12.,true,.48,.96]
        2:values=[1240.,maxf(cruise*.65,approach*1.44),-cruise*(.066 if liner else .136),9.5 if liner else 13.,false,0.,.87]
        3:values=[720.,maxf(cruise*.75,approach*1.36),0.,2.2,false,0.,.54]
        4:values=[235.,approach,approach*sin(deg_to_rad(3.)),3.4 if liner else 6.,true,1.,.39]
        5:values=[altitude,tas,0.,0.,false,0.,.68]
        6:values=[4.,approach*.96,1.1,0.,true,1.,.14]
    # Estimate pitch from the local lift curve, dynamic pressure and path
    # slope. Preserve the actual mass, high-lift setting and selected Mach.
    if phase!=5:
        rho=1.225*pow(1.-.0065*values[0]/288.15,4.25588)
    var gamma:float=asin(-values[2]/values[1])
    var target:float=2.*wing_load*cos(gamma)/(rho*values[1]*values[1])
    var flap_increment:float=values[5]*(high_lift-1.)*cl_max*.58
    values[3]=snappedf(incidence(profile,target-flap_increment)+rad_to_deg(gamma),.01)
    if phase==6:values[3]=clampf(values[3],2.,8.)
    return {"Height":values[0],"Speed":snappedf(values[1],.1),"Sink":snappedf(values[2],.1),
        "Pitch":values[3],"Bank":0.,"Gear":values[4],"Flaps":values[5],"Power":values[6]}

static func apply(draft:Dictionary,profiles:Dictionary,phase:int,peer:bool)->void:
    if not peer:draft.ownPhase=phase
    if phase==0:return
    var id:String=draft.testPeer if peer else draft.aircraft
    var values:=state(profiles[id],phase,draft.testFuel*.01,id,float(draft.testHeight) if peer else -1.)
    var prefix:="testPeer" if peer else "test"
    for key in KEYS:draft[prefix+key]=values[key]
    # A pair shares one altitude datum. Its vertical offset stays editable.
    if not peer:
        draft.testHeight=values.Height
        draft.testCold=false
        if draft.get("testPair",false):apply(draft,profiles,phase,true)
