# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Record the inputs actually available to the common effects for every
## installed manifest. Does not require player eligibility or a baked cockpit.
const FX=preload("res://effects.gd")
const GEO=preload("res://geo.gd")
const RIG=preload("res://rig.gd")
const FLEET:="res://components/known/aircraft/"
var data:=ProjectSettings.globalize_path("res://../data")
var api:RefCounted
var sound:RefCounted
var geo:=GEO.new()
var failed:=0

func _initialize()->void:
    call_deferred("_run")

func _run()->void:
    api=ClassDB.instantiate("FlightRuntime")
    sound=ClassDB.instantiate("FlightSound")
    if not api.open(data) or not sound.open(data):quit(3);return
    var count:=0
    for file in DirAccess.get_files_at(FLEET):
        if not file.ends_with(".json"):continue
        var manifest:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(FLEET+file))
        var model:=str(manifest.id)
        if not _fly(model):
            push_error("Missing or invalid effect input for "+model)
            failed+=1
        count+=1
    print("Effect inputs ",count," manifests, ",failed," errors")
    api.close()
    quit(1 if failed>0 or count==0 else 0)

func _fly(model:String)->bool:
    var config:={"aircraft":model,"scenario":0,"runway":0,"loadout":3,"physicsHz":480,"weather":4,
        "weatherSeed":7319,"assist":false,"assistLevel":0,"sandbox":1,"testHeight":1250.,
        "testSpeed":143.,"testPitch":2.,"hour":11.}
    var first:Dictionary=JSON.parse_string(api.exchange(JSON.stringify({"op":"start","config":config})))
    if not first.get("ok",false) or first.own.id!=model:return false
    var fx:=FX.new()
    root.add_child(fx)
    fx.open(null,0)
    var valid:=true
    sound.clear()
    var outlets:=0
    var samples:=0
    for i in 3:
        var raw:String=api.exchange('{"op":"frame","steps":8}')
        var f:Dictionary=JSON.parse_string(raw)
        if not f.get("ok",false):valid=false;break
        var p:Dictionary=f.own
        var s:Dictionary=f.state
        if not s.has_all(["wind","staticPa","soundMps","atmosphere","vapor","qbar"]) or not p.has_all(
                ["damage","velocity","motors","position","angles"]):valid=false;break
        fx.clock=float(f.tick)/float(f.hz)
        fx._atmosphere(s)
        geo.anchor_cell(p.position)
        var where:=geo.local(p.position)
        var axes:=RIG.orientation(p.angles)
        var velocity:=RIG.vec(p.velocity)
        fx._damage(p,geo,where,axes,velocity)
        fx._air(geo,null,s,p,where,axes)
        fx._finish_trails()
        outlets=p.motors.size()
        samples+=s.vapor.size()
        valid=valid and outlets>0 and fx.drift.is_finite() and fx.sound_mps>0. and fx.pressure_pa>0.
        valid=valid and sound.submit(raw,Vector3.ZERO,Vector3.RIGHT,velocity,false,false,fx.rain_mm_h)
        for track in fx.tracks.values():
            for v in track.points:
                valid=valid and geo.local(v[0]).is_finite() and is_finite(v[2]) and is_finite(v[3])
    print("Sources ",model," motors ",outlets," loaded vapour samples ",samples," rain mm/h ",fx.rain_mm_h)
    fx.free()
    return valid
