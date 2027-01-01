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
    var physics:RefCounted=ClassDB.instantiate("FlightRuntime")
    for i in KINDS.NAMES.size():
        if physics.weather_grid(i,20,0).size()!=512*512*4:faults.append("no field for "+KINDS.NAMES[i])
    if not physics.weather_grid(KINDS.NAMES.size(),20,0).is_empty():faults.append("a number beyond the list has a field")
    for text in faults:push_error(text)
    print("weather kinds ",KINDS.NAMES.size()," ","ok" if faults.is_empty() else "FAILED")
    quit(0 if faults.is_empty() else 1)
