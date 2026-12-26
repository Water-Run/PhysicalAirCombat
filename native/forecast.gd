# SPDX-License-Identifier: GPL-3.0-or-later
extends Node
## Only the public coordinates of the selected airfield go to Open-Meteo.
## No player identity, device location, flight log or mission is submitted.
signal received(identifier:String,weather:Dictionary)
const KEYS:=["pressure_msl","temperature","wind_east","wind_north","humidity","rain","cover","observed","weather_source"]
const QUERY:="https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&timezone=Asia%%2FShanghai&current=temperature_2m,relative_humidity_2m,precipitation,weather_code,cloud_cover,pressure_msl,wind_speed_10m,wind_direction_10m&wind_speed_unit=ms&forecast_days=1"
var transfer:HTTPRequest
var station:=""
var serial:=0

static func clear(config:Dictionary)->void:
    for k in KEYS:config.erase(k)

static func decode(entry:Dictionary)->Dictionary:
    var current:Variant=entry.get("current")
    if not current is Dictionary:return {}
    for key in ["cloud_cover","precipitation","pressure_msl","wind_speed_10m","wind_direction_10m","relative_humidity_2m","temperature_2m","weather_code"]:
        if typeof(current.get(key)) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(current[key])):return {}
    var cover:=clampf(float(current.cloud_cover)*.01,0.,1.)
    var mps:=clampf(float(current.wind_speed_10m),0.,100.)
    var angle:=deg_to_rad(float(current.wind_direction_10m))
    var wet:bool=float(current.precipitation)>.02 or current.weather_code>=51
    var preset:=3 if wet else (2 if cover>.75 else 1 if cover>.075 else 0)
    var temperature:=float(current.temperature_2m)
    var pressure:=float(current.pressure_msl)
    if pressure<820. or pressure>1100. or temperature< -80. or temperature>65.:return {}
    return {"weather":preset,"wind_east":-mps*sin(angle),"wind_north":-mps*cos(angle),
        "temperature":temperature,"pressure_msl":pressure,"humidity":current.relative_humidity_2m,
        "cover":cover,"rain":current.precipitation,"observed":str(current.get("time","")).replace("T"," ")}

func cancel()->void:
    serial+=1
    if is_instance_valid(transfer):
        transfer.cancel_request()
        transfer.queue_free()
        transfer=null

func lookup(airfield:Dictionary)->void:
    cancel()
    station=airfield.id
    var cached:=ConfigFile.new()
    cached.load("user://forecast.ini")
    var snapshot:Dictionary=cached.get_value(station,"data",{})
    var age:=Time.get_unix_time_from_system()-float(cached.get_value(station,"updated",0.))
    if not snapshot.is_empty() and age>=0. and age<600.:
        _send(snapshot,true)
        return
    transfer=HTTPRequest.new()
    transfer.timeout=6.5
    transfer.body_size_limit=262144
    add_child(transfer)
    var ticket:=serial
    var url:=QUERY%[airfield.lat,airfield.lon]
    var result:Dictionary={}
    if transfer.request(url)==OK:
        var reply:Array=await transfer.request_completed
        if not is_inside_tree() or ticket!=serial:return
        if reply[0]==HTTPRequest.RESULT_SUCCESS and reply[1]==200:
            var doc:Variant=JSON.parse_string(reply[3].get_string_from_utf8())
            if doc is Dictionary:result=decode(doc)
    if ticket!=serial:return
    transfer.queue_free()
    transfer=null
    if not result.is_empty():
        cached.set_value(station,"data",result)
        cached.set_value(station,"updated",Time.get_unix_time_from_system())
        cached.save("user://forecast.ini")
        _send(result,false)
    elif age>=0. and age<10800. and not snapshot.is_empty():
        _send(snapshot,true)
    else:received.emit(station,{})

func _send(data:Dictionary,cached:bool)->void:
    var result:=data.duplicate()
    result.weather_source="Open-Meteo · "+station+(" 缓存  " if cached else "  ")+str(result.get("observed",""))
    received.emit(station,result)
