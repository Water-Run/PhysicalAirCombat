# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## The external plan is read-only. Store explicit trial choices separately
## so a temporary runway phase, water or weather preset can mask them.
const PROFILE=preload("res://start_profile.gd")
const OBSERVATIONS=preload("res://forecast.gd").KEYS+["pressure"]
const OVERRIDES:=["trialRunway","trialPoint","trialWaterPoint","trialWeather","trialHour"]
static var WEATHER:Array=preload("res://weather_kinds.gd").NAMES
var plan:Dictionary
var runtime:RefCounted
var reason:=""
var manual_weather:=false
var weather_locked:=false
var land_only:=false
var last_point:Dictionary={}
var last_surface:Dictionary={}

static func origin(p:Dictionary)->Dictionary:
    return {"latitude":p.latitude,"longitude":p.longitude,"heading":p.get("heading",0.)}

static func runway_only(d:Dictionary)->bool:
    return not d.get("testSea",false) and int(d.get("ownPhase",0)) in [4,6]

static func check(sim:RefCounted,point:Dictionary,sea:bool,land:bool)->Dictionary:
    # Only probe the terrain here. The full initial frame is validated by
    # FlightRuntime with both aircraft before enabling the launch button.
    var cfg:={"scenario":0,"sandbox":1,"airStart":origin(point),"testSea":false}
    var site:Dictionary=JSON.parse_string(sim.exchange(JSON.stringify({"op":"departure","config":cfg},"",false,true)))
    if not site.get("ok",false):site.error="起点超出地图范围"
    elif sea and not site.water:site.error="此试验需要水面"
    elif land and site.water:site.error="此试验需要陆地"
    else:site.error=""
    return site

func sync(d:Dictionary,flags:Dictionary,land:bool)->void:
    land_only=land
    weather_locked=flags.has("weather")
    d.runway=int(d.get("trialRunway",plan.get("runway",0)))
    d.hour=float(d.get("trialHour",plan.get("hour",16.5)))
    d.weather=int(flags.get("weather",d.get("trialWeather",plan.get("weather",1))))
    d.seed=int(plan.get("seed",20))
    d.weatherSeed=int(plan.get("weatherSeed",d.seed))
    manual_weather=not weather_locked and not d.has("trialWeather")
    for k in ["date","day","environmentRate"]+OBSERVATIONS:
        if plan.has(k) and (manual_weather or not k in OBSERVATIONS):d[k]=plan[k]
        else:d.erase(k)
    if d.has("wind_east") and d.has("pressure") and not d.has("pressure_msl"):
        d.pressure_msl=d.pressure
    var p:Dictionary={}
    if d.has("trialPoint"):p=d.trialPoint
    elif not d.has("trialRunway"):
        var key:=PROFILE.selected(plan)
        p=plan.get("startPoint",{}) if key=="map" else PROFILE.STARTS.get(key,{})
        if plan.get("airStart",{}).has("latitude"):p=plan.airStart
    if d.testSea and d.has("trialWaterPoint"):p=d.trialWaterPoint
    d.erase("airStart")
    reason=""
    if runway_only(d):
        reason="进近与接地沿用跑道中线和航向"
    elif p.has("latitude"):
        var place:=origin(p)
        var probe:={"place":place,"sea":d.testSea,"land":land}
        if probe!=last_point:
            last_surface=check(runtime,place,d.testSea,land)
            last_point=probe
        if last_surface.error.is_empty():d.airStart=place
        else:reason=last_surface.error+"，已改用"+("海峡水面" if d.testSea else "参考跑道")
    if d.testSea and not d.has("airStart") and reason.is_empty():reason="此试验需要水面，默认使用台湾海峡"

func set_point(d:Dictionary,point:Dictionary)->void:
    d["trialWaterPoint" if d.testSea else "trialPoint"]=origin(point)

static func clear_overrides(d:Dictionary)->void:
    for k in OVERRIDES:d.erase(k)

static func clear_editor_fields(params:Dictionary)->void:
    for k in OVERRIDES+["startPreset","startPoint","finalDistanceM","participants","duelLayout",
            "testFuel","beforeTestFuel","ownPhase","peerPhase","entryEdited"]:
        params.erase(k)
