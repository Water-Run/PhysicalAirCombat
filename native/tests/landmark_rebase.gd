# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
const SITES=preload("res://landmarks.gd")
const GEO=preload("res://geo.gd")
const ANCHOR=[25.8599045,118.9318253,42.105]
const KEY="community_1475449906"
class TerrainStub extends MeshInstance3D:
    var detailed:Texture2D
    var origin:=Vector2(118.,25.)
    var size_m:=80

var sites:=SITES.new()
var reference:=GEO.new()
var geo:=GEO.new()
var camera:=Camera3D.new()
var air:={"night":0.,"haze":Vector3(.4,.5,.6),"extinction":.000017}
var failed:=false

func _initialize()->void:
    call_deferred("run")

func sample(mark:float,offset:float)->float:
    var arm:=Vector3(.04,.467,.887).normalized()
    var aim:=reference.geo(arm*mark,false)
    geo.anchor_cell(reference.geo(arm*offset,false))
    camera.position=geo.local(aim,false)
    var quiet:=0
    for i in 10000:
        sites.sync(geo,air)
        quiet=quiet+1 if sites.settled else 0
        if quiet>9:break
        await process_frame
    if not sites.settled or not sites.live.has(KEY):
        failed=true
        return -1.
    var active:MeshInstance3D=sites.live[KEY]
    var key:Dictionary=sites.handover.get(KEY,{})
    var weight:float=key.get("weight",1. if active.get_meta("close") else 0.)
    print("Camera ",mark," anchor sample ",offset," weight ",weight," active ",sites.handover.size())
    return weight

func run()->void:
    reference.set_origin(ANCHOR)
    var terrain:=TerrainStub.new()
    root.add_child(terrain)
    root.add_child(camera)
    camera.current=true
    root.add_child(sites)
    if not sites.open(ProjectSettings.globalize_path("res://../data"),null,false,terrain):
        quit(2);return
    var weight:float=await sample(1524.,1124.)
    if weight<=0. or weight>=1.:failed=true
    for d in [1790.,2080.,1092.,1575.]:
        var check:float=await sample(1524.,d)
        if absf(weight-check)>.001:failed=true
    for d in [2250.,2100.,1680.,1560.,1400.,1210.,930.,1120.,1510.,1710.,1820.,2410.]:
        var w:float=await sample(d,d)
        var want:=1.-smoothstep(.92*1370.,1.17*1370.,d-117.)
        if absf(w-want)>.001:failed=true
    print("Transitions verified: ",not failed)
    quit(1 if failed else 0)
