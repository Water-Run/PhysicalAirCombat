# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Run against a baked fleet. Count every geometry node as a possible user
## of instance parameters, including hidden moving parts and equipped stores.
const SETTING:="rendering/limits/global_shader_variables/buffer_size"
const PER_INSTANCE:=16
const FORMATION:=8
const STATIONS:=11
const PREVIEWS:=2 # FlightScene._display_pool

func instances(path:String)->int:
    var scene:=ResourceLoader.load(path,"PackedScene",ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
    if not scene:return -1
    var state:=scene.get_state()
    var count:=0
    for i in state.get_node_count():
        if ClassDB.is_parent_class(state.get_node_type(i),"GeometryInstance3D"):count+=1
    return count

func _initialize()->void:
    var largest:={"body":0,"pit":0,"store":0}
    var counts:={"body":0,"pit":0,"store":0}
    for file in ResourceLoader.list_directory("res://generated"):
        if not file.ends_with(".scn"):continue
        var kind:="store" if file.begins_with("store-") else "pit" if file.ends_with(".pit.scn") else "body"
        var n:=instances("res://generated/"+file)
        if n<0:
            push_error("Cannot read "+file)
            quit(2)
            return
        counts[kind]+=1
        largest[kind]=maxi(largest[kind],n)
        print("INSTANCE ",file," ",n)
    var capacity:=int(ProjectSettings.get_setting(SETTING))/PER_INSTANCE
    var aircraft:int=largest.body+STATIONS*largest.store
    var estimate:int=FORMATION*aircraft+largest.pit+PREVIEWS*(aircraft+largest.pit)
    print("TEST instance capacity ",capacity," formation and preview estimate ",estimate," maxima ",largest," assets ",counts)
    if counts.values().has(0) or estimate>capacity:
        push_error("Missing baked scenes or inadequate instance parameter space")
        quit(1)
        return
    quit()
