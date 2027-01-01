# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Every page offers the same weather, and a stored number keeps its name.
##   godot --headless --path native -s res://tests/weather_kinds.gd
const KINDS=preload("res://weather_kinds.gd")
const FIRST:=["晴空","疏云","阴天","阵雨","强对流","台风"]
const KEYS:=["clear","scattered","overcast","squall","thunder","cyclone"]

func _initialize()->void:
    var faults:=PackedStringArray()
    if KINDS.NAMES.slice(0,6)!=FIRST:faults.append("old names moved: "+str(KINDS.NAMES))
    for i in 6:
        if KINDS.LIST.data[i].key!=KEYS[i]:faults.append("old key moved: "+KEYS[i])
    for page in ["home","mission_editor","trial_environment"]:
        if load("res://%s.gd"%page).WEATHER!=KINDS.NAMES:faults.append(page+" has a list of its own")
    # A task without aircraft fails for its roster, unless its weather fails first.
    var roster:GDScript=load("res://mission_roster.gd")
    for i in [0,KINDS.last(),KINDS.last()+1]:
        var answer:String=roster.check({"scenario":4,"participants":[],"runway":0,"weather":i,"hour":9.},[],[],{},1)
        if (answer=="请检查天气与时间")!=(i>KINDS.last()):faults.append("the task sheet judges weather %d wrongly"%i)
    var tools:=FileAccess.get_file_as_string("res://dsh/dsh_tools.gd")
    for text in ["0晴空","0-5 或名称"]:
        if text in tools:faults.append("console tools name the presets themselves")
    var physics:RefCounted=ClassDB.instantiate("FlightRuntime")
    for i in KINDS.NAMES.size():
        if physics.weather_grid(i,20,0).size()!=512*512*4:faults.append("no field for "+KINDS.NAMES[i])
    if not physics.weather_grid(KINDS.NAMES.size(),20,0).is_empty():faults.append("a number beyond the list has a field")
    for text in faults:push_error(text)
    print("weather kinds ",KINDS.NAMES.size()," ","ok" if faults.is_empty() else "FAILED")
    quit(0 if faults.is_empty() else 1)
