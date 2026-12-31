# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Compare real first-frame C++ weather with the renderer’s interpolation
## at the same aircraft location. Rows come from tests/airspace_scenery.py,
## or from starts all over the chart at several heights when none are given.
const SKY=preload("res://atmosphere.gd")
const KEYS=["base","top","cover","convection","rain"]
const TOLERANCE=[.15,.45,.0002,.0002,.012]
func _initialize()->void:
    call_deferred("check")

func _starts(data:String)->Array:
    var api:RefCounted=ClassDB.instantiate("FlightRuntime")
    if api==null or not api.open(data):return []
    var rows:=[]
    for preset in 6:
        for i in 30:
            var height:float=[1350.,2600.,5200.,9100.][i%4]
            var site:={"latitude":23.+fposmod(i*.618034,1.)*4.4,"longitude":114.6+i*.22,"heading":float((i*67)%360),"height":height,"speed":190.}
            var f:Dictionary=JSON.parse_string(api.exchange(JSON.stringify({"op":"start","config":{"aircraft":"F-15C","scenario":0,
                "runway":0,"airStart":site,"seed":7319,"weatherSeed":7319,"weather":preset,"physicsHz":240,"loadout":3,"assist":false}})))
            if not f.get("ok",false):continue
            var a:Dictionary=f.state.atmosphere
            rows.append([str(i),f.own.position[0],f.own.position[1],preset,a.base,a.top,a.cover,a.convection,a.rain,f.own.position[2]])
    api.close()
    return rows

func check()->void:
    var args:=OS.get_cmdline_user_args()
    var data:=ProjectSettings.globalize_path("res://../data")
    var rows:Array=_starts(data) if args.is_empty() else JSON.parse_string(FileAccess.get_file_as_string(args[0]))
    if rows.is_empty():quit(4);return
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
        # Rain dries up on its way down from the cloud base and never grows.
        var base_rain:=float(sky.local_column(row[2],row[1],float(rendered.base)).rain)
        if base_rain+.0001<maxf(rendered.rain,sky.local_column(row[2],row[1]).rain):failures+=1
        if sky.local_column(row[2],row[1],float(rendered.top)+50.).rain>.0001:failures+=1
    if counts.min()<24:failures+=1
    print("Weather columns ",counts," worst ",worst," errors ",failures)
    sky.free()
    quit(1 if failures else 0)
