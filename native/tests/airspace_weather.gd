# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Compare real first-frame C++ weather with the renderer’s interpolation
## at the same aircraft location. Generate rows with tests/airspace_scenery.py.
const SKY=preload("res://atmosphere.gd")
const KEYS=["base","top","cover","convection","rain"]
const TOLERANCE=[.15,.45,.0002,.0002,.012]
func _initialize()->void:
    call_deferred("check")

func check()->void:
    var args:=OS.get_cmdline_user_args()
    if args.is_empty():quit(2);return
    var data:=ProjectSettings.globalize_path("res://../data")
    var rows:Array=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
    var sky:=SKY.new()
    root.add_child(sky)
    if not sky.open(data,1):quit(3);return
    var failures:=0
    var worst:=[0.,0.,0.,0.,0.]
    var previous:=-1
    var counts:=[0,0,0,0,0,0]
    for row:Array in rows:
        var current:=int(row[3])
        if current!=previous:
            sky.setup({"weather":current,"weatherSeed":7319,"runway":0,"day":20817})
            previous=current
        counts[current]+=1
        var rendered:=sky.local_column(row[2],row[1],row[9])
        for k in KEYS.size():
            var delta:=absf(float(rendered[KEYS[k]])-float(row[4+k]))
            worst[k]=maxf(worst[k],delta)
            if not is_finite(delta) or delta>TOLERANCE[k]:
                if failures<5:print(row[0]," preset ",current," ",KEYS[k]," error ",delta)
                failures+=1
        var wet:=sky.surface_wetness(row[2],row[1],row[9])
        if not is_equal_approx(wet,1.-exp(-.15*float(rendered.rain))):failures+=1
        if sky.local_column(row[2],row[1]).rain+.0001<rendered.rain:failures+=1
        if sky.local_column(row[2],row[1],float(rendered.top)+50.).rain>.0001:failures+=1
    if counts.min()<24:failures+=1
    print("Weather columns ",counts," worst ",worst," errors ",failures)
    sky.free()
    quit(1 if failures else 0)
