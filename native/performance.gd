# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Steady clean-configuration envelope using the same turbine tables and
## drag terms as the FDM. Estimates exclude transient spool and trim drag.
static var maps:Dictionary={}
const WAVE:=[[0.,0.],[.7,.0009],[.86,.004],[.97,.018],[1.06,.028],[1.2,.023],[1.5,.018],[2.,.015],[2.5,.018],[3.,.048]]
const COMPRESS:=[[0.,1.],[.52,1.01],[.9,1.085],[1.06,1.055],[1.25,.93],[1.8,.77],[2.6,.65]]
var a:Dictionary
var mass:=0.
var external:=0.
var external_fuel:=0.
var stores_cd:=-1.
var fuel:=0.
var altitude:=0.
var temperature:=288.15
var density:=1.225
var sound:=340.294
var weight:=0.
var clmax:=0.
var engines:Array=[]
var dry_ratio:=0.
var speed_limit:=0.
var best_rate:=0.

static func install(data_root:String)->void:
    var path:=data_root+"/thrust.json"
    if FileAccess.file_exists(path):maps=JSON.parse_string(FileAccess.get_file_as_string(path))

func setup(profile:Dictionary,kg:float)->void:
    a=profile
    external=kg
    external_fuel=0.
    stores_cd=-1.
    engines.clear()
    for engine in a.engines:
        if maps.has(engine.id):engines.append(maps[engine.id])
    clmax=0.
    for row in a.lift:
        if row[0]>=0. and row[0]<=40.:clmax=maxf(clmax,row[1])

func air(height:float)->void:
    altitude=height
    temperature=288.15-.0065*minf(11000.,height)
    var pressure:=101325.*pow(temperature/288.15,5.25588)
    if height>11000.:pressure*=exp(-(height-11000.)*9.80665/(287.05*temperature))
    density=pressure/(287.05*temperature)
    sound=sqrt(1.4*287.05*temperature)

static func curve(rows:Array,x:float)->float:
    for i in range(1,rows.size()):
        if rows[i][0]<x:continue
        var lo:Array=rows[i-1]
        var hi:Array=rows[i]
        return lerpf(lo[1],hi[1],clampf(inverse_lerp(lo[0],hi[0],x),0.,1.))
    return rows.back()[1]

func thrust(speed:float)->float:
    if fuel<=0.:return 0.
    var mach:=speed/sound
    var sum:=0.
    for engine in engines:
        var h:Array=engine.heights
        var rows:Array=engine.map
        var j:=clampi(h.bsearch(altitude),1,h.size()-1)
        var i:=1
        while i<rows.size()-1 and rows[i][0]<mach:i+=1
        var hf:=clampf(inverse_lerp(h[j-1],h[j],altitude),0.,1.)
        var mf:=clampf(inverse_lerp(rows[i-1][0],rows[i][0],mach),0.,1.)
        var lower:=lerpf(rows[i-1][j],rows[i-1][j+1],hf)
        var upper:=lerpf(rows[i][j],rows[i][j+1],hf)
        sum+=float(engine.thrust_n)*lerpf(lower,upper,mf)
    return sum

func stores_drag()->float:
    # The current simulation accounts for each tank's frontal and wetted
    # area separately. Old services only expose the inert payload mass.
    if stores_cd>=0.:return stores_cd
    return .000009*maxf(0.,external-external_fuel)

func point(speed:float)->Vector3:
    var q:=.5*density*speed*speed
    var mach:=speed/sound
    var cl:=weight/maxf(1.,q*a.area_m2)
    var cd:=float(a.parasite_cd)+stores_drag()+curve(WAVE,mach)+float(a.induced_factor)*cl*cl
    var drag:=q*float(a.area_m2)*cd
    var available:=thrust(speed)
    var rate:=clampf((available-drag)/maxf(weight,1.),-1.,1.)*speed
    return Vector3(available,drag,rate if cl<=clmax*curve(COMPRESS,mach) else -INF)

func update(ratio:float)->void:
    fuel=ratio*float(a.fuel_capacity_kg)
    mass=float(a.mass_empty_equipped_kg)+external+fuel
    weight=mass*9.80665
    var h:=altitude
    air(0.)
    dry_ratio=thrust(0.)/weight
    best_rate=0.
    speed_limit=0.
    if fuel>0. and not engines.is_empty():
        var previous:=false
        for k in range(30,901,5):
            var perf:=point(k)
            if perf.z>=0.:
                best_rate=maxf(best_rate,perf.z)
                previous=true
            elif previous:
                var lo:=float(k-5)
                var hi:=float(k)
                for _step in 12:
                    var mid:=(lo+hi)*.5
                    if point(mid).z>0.:lo=mid
                    else:hi=mid
                speed_limit=lo
                break
    air(h)
