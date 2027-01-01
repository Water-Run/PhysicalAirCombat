# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Exercise the district queues with a stationary aircraft, a displaced
## eye, a turn with no translation, a zoom, and an altitude-only change.
const GEO=preload("res://geo.gd")
const DISTRICT=preload("res://district.gd")
var faults:=0

func check(ok:bool,label:String)->void:
    if not ok:
        faults+=1
        push_error(label)

func _initialize()->void:
    var geo:=GEO.new()
    geo.set_origin([26.,119.,1000.])
    var zone:=DISTRICT.new()
    zone.origin=[26.,119.,0.]
    zone.east=geo.east_scale
    zone.north=geo.north_scale
    zone.started=true
    zone.materials=preload("res://urban_materials.gd").new()
    zone.unit=zone.materials.unit
    var eye:=Vector3(15000.,0.,0.)
    for z in [-5500.,4800.,8900.]:
        var point:=Vector2(eye.x,z)
        zone.pages.append({"point":point,"range":11660.,"node":null,"network":true})
        zone.block_pages.append({"center":point,"range":6450.,"extra":2322.,"band":0,
            "radius":1200.,"ceiling":100.,"object":null})
    zone.sync(geo,{},eye,Vector3.FORWARD,.8,1.,3800.)
    zone.buildings(0)
    zone.stream(eye,0)
    check(zone.need.size()==3 and zone.need.back().point.y==-5500.,"eye and cone priority")
    check(zone.pending_blocks.size()==2 and zone.pending_blocks.back().center.y==-5500.,"roof priority")
    check(zone.deck_coverage()==3070.,"priority changed actual coverage")
    zone.sync(geo,{},eye,Vector3.BACK,.8,.2,21000.)
    zone.buildings(0)
    zone.stream(eye,0)
    check(zone.need.size()==3 and zone.need.back().point.y==4800.,"stationary reverse turn")
    check(zone.pending_blocks.size()==3 and zone.pending_blocks.back().center.y==4800.,"telephoto range")
    var page:Dictionary=zone.block_pages.front()
    check(zone._block_mesh(page,5500.)==zone.unit,"resolved ridge removed")
    eye.y=10200.
    zone.sync(geo,{},eye,Vector3.DOWN,.8,1.,3800.)
    zone.buildings(0)
    check(zone.pending_blocks.size()==2 and zone._block_mesh(page,5500.)==zone.materials.flat_unit,
        "altitude removed a page or kept an unresolved ridge")
    zone.sync(geo,{},Vector3.ZERO,Vector3.FORWARD,.8)
    zone.buildings(0)
    zone.stream(Vector3.ZERO,0)
    check(zone.need.is_empty() and zone.pending_blocks.is_empty(),"stale camera queue")
    zone.free()
    print("Lens streaming checks ",faults," errors")
    quit(1 if faults else 0)
