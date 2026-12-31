# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## An industrial building keeps one seed, and so one wall and roof colour,
## in every page split and with or without rooftop plant.
##   godot --headless --path native -s res://tests/works_finish.gd
const DISTRICTS:=["st5045","st0916","tw031400"]
var atlas=ClassDB.instantiate("FlightAtlas")

func _initialize()->void:
    call_deferred("run")

func read(rows:PackedFloat32Array,key:String,first:int,total:int,rooftop:bool,into:Dictionary)->int:
    var packed:PackedFloat32Array=atlas.city_batch(rows,rooftop,key,first,total,PackedInt32Array())
    var changed:=0
    for i in range(0,packed.size(),20):
        if packed[i+19]!=2.25:continue
        var at:=Vector3(packed[i+3],packed[i+7],packed[i+11])
        if into.has(at) and into[at]!=packed[i+15]:changed+=1
        into[at]=packed[i+15]
    return changed

func run()->void:
    var root_:=ProjectSettings.globalize_path("res://../data/city/")
    var works:=0
    var changed:=0
    var lost:=0
    for key:String in DISTRICTS:
        var file:=FileAccess.open(root_+key+".blocks",FileAccess.READ)
        if not file:push_error("Missing "+key);quit(1);return
        file.seek(40)
        var rows:=file.get_buffer(file.get_length()-40).to_float32_array()
        var total:=rows.size()/10
        var seeds:={}
        for page in [total,997,256]:
            for rooftop in [true,false]:
                var here:={}
                for first in range(0,total,page):
                    var last:=mini(total,first+page)
                    changed+=read(rows.slice(first*10,last*10),key,first,total,rooftop,here)
                for at in here:
                    if seeds.has(at) and seeds[at]!=here[at]:changed+=1
                if not seeds.is_empty() and here.size()!=seeds.size():lost+=1
                seeds=here
        works+=seeds.size()
    print("works %d changed %d lost %d"%[works,changed,lost])
    quit(0 if works>1000 and changed==0 and lost==0 else 1)
