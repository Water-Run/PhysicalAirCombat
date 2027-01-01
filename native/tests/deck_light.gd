# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Light below closed cloud by its optical thickness, for every kind of weather, and
## the reference in deck_light.gd against the map of the overcast preset.
##   godot --headless --path native -s res://tests/deck_light.gd
const ATM:=preload("res://atmosphere.gd")
const DECK:=preload("res://deck_light.gd")
const KINDS:=preload("res://weather_kinds.gd")
const SEEDS:=[7,20,31]

func _initialize()->void:
    call_deferred("run")

func run()->void:
    var air:=ATM.new()
    root.add_child(air)
    if not air.open(ProjectSettings.globalize_path("res://../data"),0):quit(1);return
    var good:=true
    for kind in range(1,KINDS.NAMES.size()):
        var gains:Array[float]=[]
        var deep:=0.
        for seed_ in SEEDS:
            air.setup({"weather":kind,"weatherSeed":seed_,"runway":0,"hour":12.,"day":20813})
            for y in range(0,ATM.ATLAS_EDGE,3):
                for x in range(0,ATM.ATLAS_EDGE,3):
                    var cell:=air.grid_image.get_pixel(x,y)
                    var cover:=clampf(cell.b*air.cloud_scale,0.,1.)
                    if cover<.95:continue
                    gains.append(DECK.passed(cell,cover,1.,air.wave))
                    deep+=maxf(80.,cell.g*15300.-cell.r*5100.)
        if gains.is_empty():
            print(KINDS.NAMES[kind],"  no closed cloud")
            continue
        gains.sort()
        var n:=gains.size()
        deep/=n
        print("%s  closed on %.1f%% of the map, %.0f m thick in the mean, light %.2f, from %.2f to %.2f"%[KINDS.NAMES[kind],
            n*900./(SEEDS.size()*ATM.ATLAS_EDGE*ATM.ATLAS_EDGE),deep,gains[n/2],gains[n/20],gains[n-1-n/20]])
        if kind==2:good=good and absf(gains[n/2]-1.)<=.03
    # No cloud above, nothing lost beyond what the grey sky was drawn with.
    var clear:=Color(.2,.2,1.,0.)
    good=good and is_equal_approx(DECK.passed(clear,1.,0.,1.6),DECK.DRAWN)
    # More cloud never lets more light through.
    var last:=INF
    for i in 60:
        var now:=DECK.passed(Color(.1,.05+i*.015,1.,0.),1.,1.,1.6)
        good=good and now<=last and now>0.
        last=now
    print("deck light ","ok" if good else "FAILED")
    air.free()
    quit(0 if good else 1)
