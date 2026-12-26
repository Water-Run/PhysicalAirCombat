# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const WEATHER=preload("res://forecast.gd")
var source:=WEATHER.new()
func _initialize()->void:
    root.add_child(source)
    call_deferred("check")
func check()->void:
    var sample:=WEATHER.decode({"current":{"wind_speed_10m":4.,"wind_direction_10m":90.,"temperature_2m":19.,
        "cloud_cover":94.,"weather_code":3,"relative_humidity_2m":80,"precipitation":0.,"pressure_msl":1008.}})
    if sample.weather!=2 or absf(sample.wind_east+4.)>.01 or not WEATHER.decode({}).is_empty():
        quit(1)
        return
    if not "--live" in OS.get_cmdline_user_args():
        print("weather decoding OK")
        quit()
        return
    source.received.connect(func(id:String,data:Dictionary):
        print(id," ",data)
        quit(1 if data.is_empty() else 0))
    source.lookup({"id":"YIXU","lat":26.002,"lon":119.301})
